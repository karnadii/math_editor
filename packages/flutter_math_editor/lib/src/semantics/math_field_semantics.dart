/// Text-field semantics and debounced caret announcements for `MathField`.
///
/// The caret's enclosing slot is spoken when the caret moves.
library;

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/semantics.dart'
    show
        CustomSemanticsAction,
        SemanticsConfiguration,
        SemanticsService,
        SetSelectionHandler,
        TextDirection;
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/widgets.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathDocument, MathPosition, MathSelection, MathSlot, SlotSegment;

import 'spoken_math.dart' show SpokenMath;

/// Delay between a caret move and its spoken announcement.
const Duration kCaretAnnouncementDebounce = Duration(milliseconds: 300);

/// Hint announced while a raw LaTeX node is edited as source.
const String kRawLatexEditingHint = 'Editing raw LaTeX source';

/// Label of the semantics custom action that selects the editable value.
const String kMathSelectAllLabel = 'Select all';

/// Label of the custom action that speaks the caret's block.
const String kMathSpeakCurrentBlockLabel = 'Speak current block';

/// Label of the custom action that speaks the enclosing construct.
const String kMathSpeakParentBlockLabel = 'Speak parent block';

/// Label of the custom action that speaks the selection.
const String kMathSpeakSelectionLabel = 'Speak selection';

/// Announces the caret's enclosing slot, debounced.
///
/// Rapid moves (arrow-key repeats) collapse into one announcement for the
/// final position. Repeating the same slot is not announced twice, so typing
/// inside a slot stays quiet, and losing focus cancels anything pending.
class CaretAnnouncer {
  /// Creates an announcer that emits through [announce].
  CaretAnnouncer({
    this.debounce = kCaretAnnouncementDebounce,
    this.announce = _sendAnnouncement,
  });

  /// Delay before a changed message is emitted.
  final Duration debounce;

  /// Emits a single spoken message.
  ///
  /// Defaults to the platform accessibility channel through
  /// [SemanticsService.sendAnnouncement]; tests can inject a recorder.
  final ValueChanged<String> announce;

  Timer? _timer;
  String? _lastMessage;

  /// Requests that [message] be spoken after the debounce window.
  ///
  /// A null [message] cancels a pending announcement. Passing the same message
  /// twice is a no-op and leaves any pending timer untouched.
  void announceIfChanged(String? message) {
    if (message == _lastMessage) return;
    _lastMessage = message;
    _timer?.cancel();
    _timer = null;
    if (message == null) return;
    _timer = Timer(debounce, () {
      _timer = null;
      announce(message);
    });
  }

  /// Speaks [message] immediately, even when it repeats the last one.
  ///
  /// Explicit speak commands must re-announce on every invocation;
  /// the debounced [announceIfChanged] path suppresses repeats by design.
  void announceNow(String message) {
    _timer?.cancel();
    _timer = null;
    _lastMessage = message;
    announce(message);
  }

  /// Cancels any pending announcement and forgets the last message.
  void cancel() {
    _timer?.cancel();
    _timer = null;
    _lastMessage = null;
  }

  /// Releases the pending timer.
  void dispose() => cancel();

  static void _sendAnnouncement(String message) {
    final view = PlatformDispatcher.instance.implicitView;
    if (view == null) return;
    SemanticsService.sendAnnouncement(view, message, TextDirection.ltr);
  }
}

/// Returns every caret position of [document] in linear traversal order.
///
/// Mirrors core's internal `allCaretPositions` without reaching into a private
/// library. Offsets into this list are the coordinates used by the text-field
/// semantics node and its `setSelection` action.
List<MathPosition> _caretPositions(MathDocument document) {
  final result = <MathPosition>[];

  void collectSlot(MathSlot slot, List<SlotSegment> path) {
    for (var offset = 0; offset <= slot.length; offset++) {
      result.add(MathPosition(slotPath: path, offset: offset));
      if (offset == slot.length) continue;
      final child = slot.children[offset];
      final childSlots = child.slots;
      for (var i = 0; i < childSlots.length; i++) {
        collectSlot(childSlots[i], <SlotSegment>[
          ...path,
          SlotSegment(child.id, i),
        ]);
      }
    }
  }

  collectSlot(document.root, const <SlotSegment>[]);
  return result;
}

/// Maps an editor selection to offsets into the spoken text-field value.
///
/// The outgoing text-field range uses the selection's normalized effective
/// endpoints; the editor keeps its raw base and extent unchanged. [value] is
/// the same string exposed as the field's semantics value, and [spoken] is the
/// verbalizer that produced it. The offsets are positions in that string,
/// never indices into the linear caret list. Callers
/// that rebuild often may pass a cached [anchors] map so the spoken pass is
/// not repeated for a document that has not changed.
TextSelection toTextSelection(
  MathDocument document,
  MathSelection selection,
  String value, {
  SpokenMath? spoken,
  Map<MathPosition, int>? anchors,
}) {
  final effective = selection.normalized(document);
  final offsetMap =
      anchors ?? (spoken ?? const SpokenMath()).caretOffsets(document, value);
  int offsetOf(MathPosition position) => offsetMap[position] ?? 0;
  return TextSelection(
    baseOffset: offsetOf(effective.base).clamp(0, value.length),
    extentOffset: offsetOf(effective.extent).clamp(0, value.length),
  );
}

/// Maps text-field offsets back to a raw editor selection.
///
/// An offset resolves to the last caret position whose spoken anchor is not
/// past it, preferring the deepest position when several share an offset. This
/// is the inverse of [toTextSelection]'s deterministic anchor mapping.
MathSelection fromTextSelection(
  MathDocument document,
  TextSelection selection, {
  required String value,
  SpokenMath? spoken,
  Map<MathPosition, int>? anchors,
}) {
  final offsetMap =
      anchors ?? (spoken ?? const SpokenMath()).caretOffsets(document, value);
  final positions = _caretPositions(document);
  MathPosition at(int offset) {
    var best = positions.first;
    var bestOffset = -1;
    for (final position in positions) {
      final candidate = offsetMap[position] ?? 0;
      if (candidate <= offset && candidate >= bestOffset) {
        best = position;
        bestOffset = candidate;
      }
    }
    return best;
  }

  return MathSelection(
    base: at(selection.baseOffset),
    extent: at(selection.extentOffset),
  );
}

/// Annotates [child] with the text-field semantics of a math field.
///
/// The node exposes the spoken document as its value, the current focus and
/// selection state, and a `setSelection` action always. Cut, copy and paste
/// actions are present only when they can do work (see `onCopy`, `onCut` and
/// `onPaste`), giving assistive technology a state-correct action set.
class MathFieldSemantics extends SingleChildRenderObjectWidget {
  /// Creates a text-field semantics wrapper around [child].
  const MathFieldSemantics({
    super.key,
    required this.focused,
    required this.enabled,
    required this.readOnly,
    required this.label,
    required this.textDirection,
    this.hint,
    this.rawSourceEditing = false,
    this.isTextField = true,
    required this.value,
    required this.selection,
    required this.onSetSelection,
    this.onTap,
    this.onCopy,
    this.onCut,
    this.onPaste,
    this.onSelectAll,
    this.onSpeakCurrentBlock,
    this.onSpeakParentBlock,
    this.onSpeakSelection,
    super.child,
  });

  /// Whether the field currently owns keyboard focus.
  final bool focused;

  /// Whether the field can receive focus and user input.
  final bool enabled;

  /// Whether document edits are disabled.
  final bool readOnly;

  /// The field's accessible name.
  final String label;

  /// Reading direction for the label, hint, and spoken value.
  final TextDirection textDirection;

  /// Validation or helper text announced with the field.
  final String? hint;

  /// Whether the field is currently editing one raw LaTeX node as source.
  final bool rawSourceEditing;

  /// Only claim text-field semantics when the OS text input is
  /// active; pairing `isTextField` with `TextInputType.none` asserts on web.
  final bool isTextField;

  /// The spoken document exposed as the text field's value.
  final String value;

  /// The caret or normalized effective selection as spoken-value offsets.
  final TextSelection selection;

  /// Changes the editor selection from a text-field selection.
  final SetSelectionHandler onSetSelection;

  /// Focuses the field without moving the caret.
  ///
  /// Without this boundary action a screen-reader tap propagates to the
  /// gesture detector's tap-down handler, which places the caret at the tap
  /// point and silently moves it.
  final VoidCallback? onTap;

  /// Copies the selection, or null when nothing is selected.
  final VoidCallback? onCopy;

  /// Cuts the selection, or null when nothing can be cut.
  final VoidCallback? onCut;

  /// Pastes the clipboard, or null when nothing can be pasted.
  final VoidCallback? onPaste;

  /// Selects the editable value, exposed as a custom semantics action.
  final VoidCallback? onSelectAll;

  /// Speaks the block containing the caret, or null when absent.
  final VoidCallback? onSpeakCurrentBlock;

  /// Speaks the construct enclosing the caret, or null when absent.
  final VoidCallback? onSpeakParentBlock;

  /// Speaks the selection, or null when absent.
  final VoidCallback? onSpeakSelection;

  @override
  RenderMathFieldSemantics createRenderObject(BuildContext context) =>
      RenderMathFieldSemantics(
        focused: focused,
        enabled: enabled,
        readOnly: readOnly,
        label: label,
        hint: hint,
        rawSourceEditing: rawSourceEditing,
        textDirection: textDirection,
        isTextField: isTextField,
        value: value,
        selection: selection,
        onSetSelection: onSetSelection,
        onTap: onTap,
        onCopy: onCopy,
        onCut: onCut,
        onPaste: onPaste,
        onSelectAll: onSelectAll,
        onSpeakCurrentBlock: onSpeakCurrentBlock,
        onSpeakParentBlock: onSpeakParentBlock,
        onSpeakSelection: onSpeakSelection,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMathFieldSemantics renderObject,
  ) {
    renderObject
      ..focused = focused
      ..enabled = enabled
      ..readOnly = readOnly
      ..label = label
      ..hint = hint
      ..rawSourceEditing = rawSourceEditing
      ..textDirection = textDirection
      ..isTextField = isTextField
      ..value = value
      ..selection = selection
      ..onSetSelection = onSetSelection
      ..onTap = onTap
      ..onCopy = onCopy
      ..onCut = onCut
      ..onPaste = onPaste
      ..onSelectAll = onSelectAll
      ..onSpeakCurrentBlock = onSpeakCurrentBlock
      ..onSpeakParentBlock = onSpeakParentBlock
      ..onSpeakSelection = onSpeakSelection;
  }
}

/// The render object behind [MathFieldSemantics].
class RenderMathFieldSemantics extends RenderProxyBox {
  /// Creates a text-field semantics render box.
  RenderMathFieldSemantics({
    required this._focused,
    required this._enabled,
    required this._readOnly,
    required this._label,
    required this._textDirection,
    this._hint,
    this._rawSourceEditing = false,
    required this._isTextField,
    required this._value,
    required this._selection,
    required this._onSetSelection,
    this._onTap,
    this._onCopy,
    this._onCut,
    this._onPaste,
    this._onSelectAll,
    this._onSpeakCurrentBlock,
    this._onSpeakParentBlock,
    this._onSpeakSelection,
  });

  bool _isTextField;

  /// Whether this node exposes text-field semantics.
  bool get isTextField => _isTextField;

  set isTextField(bool value) {
    if (value == _isTextField) return;
    _isTextField = value;
    markNeedsSemanticsUpdate();
  }

  bool _focused;

  /// Whether the field owns keyboard focus.
  bool get focused => _focused;

  set focused(bool value) {
    if (value == _focused) return;
    _focused = value;
    markNeedsSemanticsUpdate();
  }

  bool _enabled;

  /// Whether the field can receive focus and user input.
  bool get enabled => _enabled;

  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    markNeedsSemanticsUpdate();
  }

  bool _readOnly;

  /// Whether document edits are disabled.
  bool get readOnly => _readOnly;

  set readOnly(bool value) {
    if (value == _readOnly) return;
    _readOnly = value;
    markNeedsSemanticsUpdate();
  }

  String _label;

  /// The field's accessible name.
  String get label => _label;

  set label(String value) {
    if (value == _label) return;
    _label = value;
    markNeedsSemanticsUpdate();
  }

  String? _hint;

  /// Validation or helper text announced with the field.
  String? get hint => _hint;

  set hint(String? value) {
    if (value == _hint) return;
    _hint = value;
    markNeedsSemanticsUpdate();
  }

  bool _rawSourceEditing;

  /// Whether the field is editing raw LaTeX source.
  bool get rawSourceEditing => _rawSourceEditing;

  set rawSourceEditing(bool value) {
    if (value == _rawSourceEditing) return;
    _rawSourceEditing = value;
    markNeedsSemanticsUpdate();
  }

  TextDirection _textDirection;

  /// Reading direction for the label, hint, and spoken value.
  TextDirection get textDirection => _textDirection;

  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsSemanticsUpdate();
  }

  String _value;

  /// The spoken value of the field.
  String get value => _value;

  set value(String value) {
    if (value == _value) return;
    _value = value;
    markNeedsSemanticsUpdate();
  }

  TextSelection _selection;

  /// The current text selection in spoken-value offsets.
  TextSelection get selection => _selection;

  set selection(TextSelection value) {
    if (value == _selection) return;
    _selection = value;
    markNeedsSemanticsUpdate();
  }

  SetSelectionHandler _onSetSelection;

  /// The handler for the `setSelection` action.
  SetSelectionHandler get onSetSelection => _onSetSelection;

  set onSetSelection(SetSelectionHandler value) {
    _onSetSelection = value;
    markNeedsSemanticsUpdate();
  }

  VoidCallback? _onTap;

  /// The handler for the `tap` action.
  VoidCallback? get onTap => _onTap;

  set onTap(VoidCallback? value) {
    if (identical(value, _onTap)) return;
    _onTap = value;
    markNeedsSemanticsUpdate();
  }

  VoidCallback? _onCopy;

  /// The handler for `copy`, or null when copying cannot do work.
  VoidCallback? get onCopy => _onCopy;

  set onCopy(VoidCallback? value) {
    if (identical(value, _onCopy)) return;
    _onCopy = value;
    markNeedsSemanticsUpdate();
  }

  VoidCallback? _onCut;

  /// The handler for `cut`, or null when cutting cannot do work.
  VoidCallback? get onCut => _onCut;

  set onCut(VoidCallback? value) {
    if (identical(value, _onCut)) return;
    _onCut = value;
    markNeedsSemanticsUpdate();
  }

  VoidCallback? _onPaste;

  /// The handler for `paste`, or null when pasting cannot do work.
  VoidCallback? get onPaste => _onPaste;

  set onPaste(VoidCallback? value) {
    if (identical(value, _onPaste)) return;
    _onPaste = value;
    markNeedsSemanticsUpdate();
  }

  VoidCallback? _onSelectAll;

  /// The handler for the select-all custom action, or null when unavailable.
  VoidCallback? get onSelectAll => _onSelectAll;

  set onSelectAll(VoidCallback? value) {
    if (identical(value, _onSelectAll)) return;
    _onSelectAll = value;
    markNeedsSemanticsUpdate();
  }

  VoidCallback? _onSpeakCurrentBlock;

  /// The handler for the speak-current-block action, or null.
  VoidCallback? get onSpeakCurrentBlock => _onSpeakCurrentBlock;

  set onSpeakCurrentBlock(VoidCallback? value) {
    if (identical(value, _onSpeakCurrentBlock)) return;
    _onSpeakCurrentBlock = value;
    markNeedsSemanticsUpdate();
  }

  VoidCallback? _onSpeakParentBlock;

  /// The handler for the speak-parent-block action, or null.
  VoidCallback? get onSpeakParentBlock => _onSpeakParentBlock;

  set onSpeakParentBlock(VoidCallback? value) {
    if (identical(value, _onSpeakParentBlock)) return;
    _onSpeakParentBlock = value;
    markNeedsSemanticsUpdate();
  }

  VoidCallback? _onSpeakSelection;

  /// The handler for the speak-selection action, or null.
  VoidCallback? get onSpeakSelection => _onSpeakSelection;

  set onSpeakSelection(VoidCallback? value) {
    if (identical(value, _onSpeakSelection)) return;
    _onSpeakSelection = value;
    markNeedsSemanticsUpdate();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..isTextField = _isTextField
      ..textDirection = _textDirection
      ..isFocused = _focused
      ..isEnabled = _enabled
      ..isReadOnly = _readOnly
      ..label = _label
      ..value = _value
      ..textSelection = _selection;
    final hint = _hint;
    if (hint != null) config.hint = hint;
    if (_rawSourceEditing) {
      config.hint = hint == null || hint.isEmpty
          ? kRawLatexEditingHint
          : '$hint, $kRawLatexEditingHint';
    }
    if (_enabled) config.onSetSelection = _onSetSelection;
    if (_enabled) {
      final actions = <CustomSemanticsAction, VoidCallback>{};
      final onSelectAll = _onSelectAll;
      if (onSelectAll != null) {
        actions[const CustomSemanticsAction(label: kMathSelectAllLabel)] =
            onSelectAll;
      }
      final onSpeakCurrent = _onSpeakCurrentBlock;
      if (onSpeakCurrent != null) {
        actions[const CustomSemanticsAction(
              label: kMathSpeakCurrentBlockLabel,
            )] =
            onSpeakCurrent;
      }
      final onSpeakParent = _onSpeakParentBlock;
      if (onSpeakParent != null) {
        actions[const CustomSemanticsAction(
              label: kMathSpeakParentBlockLabel,
            )] =
            onSpeakParent;
      }
      final onSpeakSelection = _onSpeakSelection;
      if (onSpeakSelection != null) {
        actions[const CustomSemanticsAction(label: kMathSpeakSelectionLabel)] =
            onSpeakSelection;
      }
      if (actions.isNotEmpty) config.customSemanticsActions = actions;
    }
    final onTap = _onTap;
    if (onTap != null) config.onTap = onTap;
    final onCopy = _onCopy;
    if (onCopy != null) config.onCopy = onCopy;
    final onCut = _onCut;
    if (onCut != null) config.onCut = onCut;
    final onPaste = _onPaste;
    if (onPaste != null) config.onPaste = onPaste;
  }
}
