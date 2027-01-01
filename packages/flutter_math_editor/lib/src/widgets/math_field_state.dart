/// State and orchestration for `MathField`.
///
/// Extracted from `math_field.dart`. The input connection, overlay,
/// scroll/caret-visibility and keyboard-sync concerns live in dedicated helper
/// objects; this file keeps the widget lifecycle and wires those helpers
/// together. Re-exported from `math_field.dart` to preserve the public API.
library;

import 'dart:async' show Timer;

import 'package:flutter/foundation.dart'
    show ValueListenable, kIsWeb, setEquals;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kPrimaryButton, kSecondaryButton, kTouchSlop;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart'
    show BrowserContextMenu, TextEditingValue, TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:katex_layout/katex_layout.dart'
    show BoxNode, KatexOptions, TextRunMeasurer;
import 'package:material_ui/material_ui.dart' show InputDecoration;
import 'package:math_editor_core/math_editor_core.dart'
    show
        MathConstructPolicy,
        MathDecimalSeparator,
        MathDocument,
        MathPosition,
        MathSelection,
        mathDocumentFromLatex;

import '../caching/cached_katex_lowering.dart' show CachedKatexLowering;
import '../controller/math_editing_controller.dart';
import '../foundation/keyboard_field_port.dart'
    show MathKeyboardFieldPort, MathKeyboardFieldScope;
import '../foundation/keyboard_host_port.dart'
    show MathKeyboardHostScope, MathKeyboardOccupancy;
import '../foundation/math_clipboard.dart'
    show MathClipboard, SystemMathClipboard, mathClipboardHasPlainText;
import '../foundation/keyboard_text_port.dart'
    show MathKeyboardInputMode, MathKeyboardTextInput;
import '../foundation/math_key_input.dart' show MathKeyboardInput;
import '../foundation/math_keyboard_type.dart' show MathKeyboardType;
import '../input/command_mode_controller.dart'
    show CommandModeController, RawLatexInputDelegate;
import '../input/raw_latex_editing.dart'
    show RawLatexEditSession, RawLatexSourceSelection;
import '../input/text_input_bridge.dart' show MathTextInputBridge;
import '../input/text_mode_input.dart'
    show TextModeEditingX, exitTextMode, leaveTextMode;
import '../render/math_render_style.dart';
import '../render/render_math_editable.dart';
import '../semantics/math_field_semantics.dart'
    show CaretAnnouncer, MathFieldSemantics, fromTextSelection, toTextSelection;
import '../semantics/spoken_math.dart'
    show SpokenMath, SpokenMathStrings, SpokenMathVerbosity;
import 'benchmark_frame_timing.dart' show BenchmarkFrameTiming;
import '../overlays/selection_overlay.dart' show MathContextMenuBuilder;
import 'editable_math.dart'
    show
        EditableMathScope,
        MathFieldDecorationDetails,
        editableMathDefaultContextMenuBuilder;
import 'math_field.dart' show MathField;
import 'math_field_decoration.dart' show MathFieldDecoration;
import 'math_field_gestures.dart' show MathFieldGestures;
import 'math_field_input_connection.dart'
    show MathFieldInputActions, MathFieldInputConnection;
import 'math_field_keyboard_sync.dart' show MathFieldKeyboardSync;
import 'math_field_overlays.dart' show MathFieldOverlays;
import 'math_field_scroll.dart' show MathFieldScroll;
import 'math_field_style.dart';
import 'math_field_web_behavior.dart' show MathFieldWebBehavior;
import 'text_run_fonts.dart' show TextRunFonts;

/// Caret margin as a fraction of the resolved font size.
const double _kScrollMarginFontFactor = 0.6;

/// Disabled selection-toolbar callback for a read-only field.
void _noop() {}

/// A pointer that went down in the field's blank area and may still place the
/// caret when it comes back up.
///
/// Only such pointers are candidates: a pointer that went down over the
/// formula belongs to `MathFieldGestures`, whose selection and double-tap
/// recognizers must keep ownership of the gesture.
class _BlankAreaPointer {
  _BlankAreaPointer(this.down);

  /// Global position of the pointer-down.
  final Offset down;

  /// Set once the pointer travels at least [kTouchSlop] from [down].
  bool moved = false;
}

/// State for [MathField], exposing the render box to later input phases.
///
/// `EditableMath` reuses this state unchanged by mounting the
/// field under an `EditableMathScope`; the private helpers below read that
/// scope to swap the Material-only pieces — `InputDecoration` painting, the
/// Material scrollbar and the adaptive selection toolbar — for their
/// widgets-only counterparts, leaving every other path shared verbatim.
class MathFieldState extends State<MathField>
    with TickerProviderStateMixin, TextRunFonts
    implements MathKeyboardFieldPort, MathFieldGeometry {
  late MathEditingController _controller;
  late ControllerHostBinding _hostBinding;
  late FocusNode _focusNode;
  late MathClipboard _clipboard;
  bool _ownsController = false;
  bool _ownsFocusNode = false;
  bool _isHovering = false;
  MathDocument? _loweredDocument;
  bool? _loweredSoftWrap;
  MathDecimalSeparator? _loweredDecimalSeparator;
  bool? _loweredGroupDigits;
  bool? _loweredVisualCasesComma;
  TextRunMeasurer? _loweredMeasurer;
  // Preserve the formula element/render object when softWrap changes the
  // surrounding scroll subtree. The controller attachment and input connection
  // must keep addressing the live box across in-place mode toggles.
  final GlobalKey _formulaKey = GlobalKey();
  BoxNode? _boxTree;
  RenderMathEditableBox? _renderBox;
  late CommandModeController _commandMode;
  RawLatexEditSession? _rawSession;
  late SpokenMath _spokenMath;

  /// The separator this field displays and speaks.
  ///
  /// Starts at the canonical dot and is resolved from the explicit widget
  /// override or the ambient locale in [didChangeDependencies].
  MathDecimalSeparator _decimalSeparator = MathDecimalSeparator.dot;

  SpokenMath _buildSpokenMath() {
    final config = widget.spokenMath;
    return SpokenMath(
      strings: config?.strings ?? SpokenMathStrings.english(),
      decimalSeparator: _decimalSeparator,
      verbosity: config?.verbosity ?? SpokenMathVerbosity.normal,
      pronunciations: config?.pronunciations ?? const <String, String>{},
    );
  }

  /// Announces an explicit speak-command result immediately.
  void _announceSpoken(String? text) {
    if (text == null || text.isEmpty) return;
    _caretAnnouncer.announceNow(text);
  }

  /// Resolves the host override or the ambient locale's separator.
  ///
  /// Reading the locale registers a dependency, so a locale change reaches
  /// [didChangeDependencies] and re-lowers and re-verbalizes with the new
  /// separator.
  void _syncDecimalSeparator() {
    final separator =
        widget.decimalSeparator ??
        MathDecimalSeparator.forLocaleCode(
          Localizations.maybeLocaleOf(context)?.toLanguageTag(),
        );
    if (separator == _decimalSeparator) return;
    _decimalSeparator = separator;
    _spokenMath = _buildSpokenMath();
  }

  final CachedKatexLowering _loweringCache = CachedKatexLowering(
    forEditing: true,
  );
  final CaretAnnouncer _caretAnnouncer = CaretAnnouncer();
  final CaretAnnouncer _errorAnnouncer = CaretAnnouncer();
  Set<String> _lastErrorNodeIds = const <String>{};
  // Identity-based group so this field's tap-outside detection does
  // not treat taps in another MathField (or in a different field's popover)
  // as taps inside itself. The virtual keyboard joins this group while the
  // field is focused.
  final Object _tapRegionGroup = Object();

  /// Whether a deferred tap-outside unfocus is waiting for the frame.
  bool _tapOutsideUnfocusPending = false;

  /// Blank-area pointer-downs still eligible to place the caret, by pointer id.
  final Map<int, _BlankAreaPointer> _blankAreaPointers = {};

  /// Secondary-click pointer-downs in the blank area still eligible to open
  /// the context menu, by pointer id. Kept apart from [_blankAreaPointers]:
  /// a secondary click never places the caret, it only asks for the menu.
  final Map<int, Offset> _blankSecondaryPointers = {};

  /// Token identifying this field as the owner of the controller's render box.
  /// Two fields sharing a controller must not detach one another.
  final Object _attachmentOwner = Object();

  /// Invalidates asynchronous Paste on a change of field/input ownership.
  int _pasteOwnerGeneration = 0;

  bool _useWebClipboard = kIsWeb;
  bool _platformClipboardHasText = false;
  int _clipboardProbeGeneration = 0;
  bool _temporarilyDisabledBrowserContextMenu = false;
  Timer? _browserContextMenuRestoreTimer;

  /// Number of [setState] calls issued by this state (diagnostic).
  @visibleForTesting
  int debugSetStateCalls = 0;

  /// Enables the additive widget-build clock used by benchmarks. Off in production: no `Stopwatch` runs in the normal build.
  @visibleForTesting
  bool debugFrameTimingEnabled = false;

  /// Cumulative microseconds spent in the field's widget build while timing
  /// is enabled. Includes verbalisation and the semantics widget construction.
  @visibleForTesting
  int debugBuildMicros = 0;

  /// Whether this field currently owns focus (benchmark precondition).
  @visibleForTesting
  bool get debugHasFocus => _focusNode.hasFocus;

  /// Current ambient direction, used by the scroll helper for RTL carets.
  TextDirection _textDirection = TextDirection.ltr;

  MathDocument? _verbalizedDocument;
  SpokenMath? _verbalizedBy;
  String _spokenValue = '';

  /// Caret anchors for the last verbalized document. Deriving
  /// them walks the spoken spans again, so they are cached alongside the
  /// verbalization and reused by focus/selection/style-only rebuilds.
  MathDocument? _anchoredDocument;
  SpokenMath? _anchoredBy;
  String _anchoredValue = '';
  Map<MathPosition, int>? _caretAnchors;

  /// Whether the document listener has already scheduled a rebuild for the
  /// notification currently in flight.
  bool _editRebuildScheduled = false;

  late MathFieldInputConnection _input;
  late MathFieldInputActions _inputActions;
  late MathFieldKeyboardSync _keyboardSync;
  late MathFieldOverlays _overlays;
  late MathFieldScroll _scroll;

  /// The effective controller, whether supplied or internally created.
  @override
  MathEditingController get effectiveController => _controller;

  /// The construct policy in force for this field.
  ///
  /// An explicit widget policy overrides the controller's; otherwise the
  /// controller's policy applies.
  MathConstructPolicy get _constructPolicy =>
      widget.constructPolicy ?? _controller.constructPolicy;

  /// Applies an explicit widget policy to this field's controller.
  ///
  /// The controller is the single gate every input path flows through, so the
  /// field pushes its policy there once rather than re-checking it per path.
  void _applyConstructPolicy() {
    if (widget.controller == null) {
      // An owned controller follows the widget exactly, including reverting to
      // the permissive default when the explicit policy is removed.
      _controller.constructPolicy =
          widget.constructPolicy ?? MathConstructPolicy.all;
      return;
    }
    final policy = widget.constructPolicy;
    if (policy != null) _controller.constructPolicy = policy;
  }

  /// Builds the command-mode controller for the current configuration.
  CommandModeController _buildCommandMode() => CommandModeController(
    _controller,
    enabled: widget.enableCommandMode && _constructPolicy.allowCommandMode,
    ids: _controller.ids,
    catalogue: widget.commandCatalogue ?? _controller.commandCatalogue,
    policy: _constructPolicy,
  );

  ({String source, RawLatexSourceSelection selection})?
  get _rawSourceSelection {
    final session = _rawSession;
    if (session == null ||
        !_hostBinding.hasTransientEdit ||
        !session.isValid(_controller.value)) {
      return null;
    }
    final source = session.sourceIn(_controller.value);
    if (source == null) return null;
    final length = source.characters.length;
    final selection =
        session.sourceSelectionIn(_controller.value) ??
        RawLatexSourceSelection(base: length, extent: length);
    return (source: source, selection: selection);
  }

  /// The keyboard mode requested by the field.
  @override
  MathKeyboardType get keyboardType => widget.keyboardType;

  /// Read-only fields keep focus and selection but never open an editing
  /// keyboard.
  @override
  bool get isEditingEnabled => !_readOnly;

  @override
  bool get isPrivate => widget.isPrivate;

  /// The widgets-only mode scope when this field is hosted by
  /// `EditableMath`, else null (a plain Material `MathField`).
  ///
  /// Read without registering a dependency: every lifecycle method that
  /// consults it runs while the field itself rebuilds, so a scope change
  /// always arrives with a rebuild.
  EditableMathScope? get _widgetsScope =>
      context.getInheritedWidgetOfExactType<EditableMathScope>();

  /// Whether focus and input are allowed by both the widget and decoration.
  ///
  /// `EditableMath` has no decoration, so only its own [enabled] applies.
  bool get _enabled =>
      widget.enabled &&
      (_widgetsScope != null || (widget.decoration?.enabled ?? true));

  /// Disabled fields are necessarily non-editable; read-only fields remain so.
  bool get _readOnly => widget.readOnly || !_enabled;

  InputDecoration get _effectiveDecoration =>
      (widget.decoration ?? const InputDecoration()).copyWith(
        enabled: _enabled,
      );

  /// The context-menu builder handed to the selection overlay.
  ///
  /// A host-supplied builder always wins. A plain `MathField` then forwards
  /// null so the overlay shows the Material adaptive toolbar exactly as
  /// before; `EditableMath` falls back to the widgets-only menu, which
  /// needs no `MaterialLocalizations`.
  MathContextMenuBuilder? get _effectiveContextMenuBuilder =>
      widget.contextMenuBuilder ??
      (_widgetsScope != null ? editableMathDefaultContextMenuBuilder : null);

  String get _semanticLabel => _widgetsScope != null
      ? (widget.semanticLabel ?? 'Math expression')
      : (widget.semanticLabel ??
            widget.decoration?.labelText ??
            'Math expression');

  String? get _semanticHint {
    final base = _widgetsScope != null
        ? null
        : (widget.decoration?.errorText ?? widget.decoration?.helperText);
    final errors = _errorHint;
    if (errors.isEmpty) return base;
    return base == null || base.isEmpty ? errors : '$base, $errors';
  }

  MathDocument? _errorHintDocument;
  Set<String> _errorHintIds = const <String>{};
  String _errorHintValue = '';

  /// The spoken errors for the host's current error marks, cached per document.
  String get _errorHint {
    final ids = _controller.errorNodeIds;
    if (ids.isEmpty) {
      _errorHintDocument = null;
      _errorHintIds = const <String>{};
      _errorHintValue = '';
      return '';
    }
    final document = _controller.document;
    if (identical(document, _errorHintDocument) &&
        setEquals(ids, _errorHintIds)) {
      return _errorHintValue;
    }
    _errorHintDocument = document;
    _errorHintIds = Set<String>.unmodifiable(ids);
    _errorHintValue = _spokenMath.errorAnnouncement(document, ids);
    return _errorHintValue;
  }

  /// This field's unique tap-region group.
  @override
  Object get tapRegionGroupId => _tapRegionGroup;

  /// The attached render box, or null before the render object is created.
  @visibleForTesting
  RenderMathEditableBox? get renderBox => _renderBox;

  /// Horizontal padding kept in front of a revealed caret.
  ///
  /// Derived from the resolved font size (which already includes the ambient
  /// text scaler), so accessibility text sizes get a proportionally larger
  /// margin than the old constant 12 px.
  @visibleForTesting
  double get scrollMargin => _scroll.margin;

  /// Counts [setState] calls so regressions can assert edit coalescing.
  @visibleForTesting
  @override
  void setState(VoidCallback fn) {
    debugSetStateCalls++;
    super.setState(fn);
  }

  /// Virtual-key sink that reuses the hardware input pipeline.
  ///
  /// The hosted `MathKeyboard` calls this instead of mutating the controller
  /// directly, so command mode, text mode and submit/backspace behave the same
  /// for both input devices.
  @override
  late final MathKeyboardInput keyboardInput;

  /// What the caret is in, for a hosted keyboard that follows it.
  ///
  /// Not disposed: the keyboard outlives the field by its exit animation and
  /// may still hold it.
  final ValueNotifier<MathKeyboardInputMode> _keyboardInputMode =
      ValueNotifier<MathKeyboardInputMode>(MathKeyboardInputMode.math);

  void _syncKeyboardInputMode() {
    _keyboardInputMode.value = _rawSession != null
        ? MathKeyboardInputMode.latexSource
        : _commandMode.isActive
        ? MathKeyboardInputMode.command
        : _controller.isInTextMode
        ? MathKeyboardInputMode.text
        : MathKeyboardInputMode.math;
  }

  MathTextInputBridge _createBridge() => MathTextInputBridge(
    controller: _controller,
    onSubmit: submit,
    onCommittedCharacter: (character) =>
        _commandMode.handleCharacter(character),
    onBackspace: _commandMode.handleBackspace,
    onMirrorResync: () => _input.refreshEditingState(),
    onPaste: _handleNativePaste,
    rawSession: () => _rawSession,
    onRawCommit: _commitRawEdit,
  );

  void _handleNativePaste(String text) {
    if (!mounted || _readOnly || text.isEmpty) return;
    _clipboard.write(text);
    _createDelegate().pasteText(text);
  }

  RawLatexInputDelegate _createDelegate() {
    final controller = _controller;
    final clipboard = _clipboard;
    final generation = _pasteOwnerGeneration;
    return RawLatexInputDelegate(
      controller: controller,
      clipboard: clipboard,
      // Blur invalidates the generation even if focus later returns. An
      // accessibility Paste may originate on an unfocused field, so it may
      // still complete while that field's ownership remains unchanged.
      pasteOwnerIsCurrent: () =>
          mounted &&
          generation == _pasteOwnerGeneration &&
          identical(_controller, controller) &&
          identical(_clipboard, clipboard) &&
          !_readOnly,
      // When neither callback is set, Enter falls through to ancestor
      // Shortcuts. Command and raw-source modes still handle their own commits.
      onSubmit: widget.onSubmitted == null && widget.onEditingComplete == null
          ? null
          : submit,
      onBoundary: widget.onBoundary,
      commandMode: _commandMode,
      getSession: () => _rawSession,
      onCommit: _commitRawEdit,
      onCancel: _cancelRawEdit,
    );
  }

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ??
        MathEditingController(
          commandCatalogue: widget.commandCatalogue,
          constructPolicy: widget.constructPolicy ?? MathConstructPolicy.all,
        );
    _hostBinding = ControllerHostBinding.of(_controller);
    _applyConstructPolicy();
    // Read-only is per field. A shared controller must not take its
    // effective value from whichever field wrote it last. Only a controller
    // this field owns uses the public base value; shared controllers use the
    // per-field registration below.
    if (widget.controller == null) {
      _controller.readOnly = _readOnly;
    }
    _hostBinding.registerField(_attachmentOwner, readOnly: _readOnly);
    _ownsController = widget.controller == null;
    _focusNode = widget.focusNode ?? FocusNode();
    _ownsFocusNode = widget.focusNode == null;
    if (!_enabled && _focusNode.hasFocus) {
      _focusNode.unfocus();
    }
    _clipboard = widget.clipboard ?? _controller.clipboard;
    _commandMode = _buildCommandMode();
    _spokenMath = _buildSpokenMath();
    _input = MathFieldInputConnection(
      createBridge: _createBridge,
      getTextInputAction: () => widget.textInputAction ?? TextInputAction.done,
      showDomInputOnWeb: () => _useWebClipboard,
    );
    _inputActions = MathFieldInputActions(
      getDelegate: _createDelegate,
      getCommandMode: () => _commandMode,
      commitRawBeforeMatrixAction: _commitRawEdit,
      useWebNativePaste: () =>
          _useWebClipboard && _clipboard is SystemMathClipboard,
      onArmNativePaste: _input.armNativePaste,
    );
    _keyboardSync = MathFieldKeyboardSync(
      getRequestedType: () => widget.keyboardType,
      getContext: () => context,
      input: _input,
      isFocused: () => _focusNode.hasFocus,
      isDeviceKeyboardRequested: () =>
          MathKeyboardHostScope.maybeOf(context)
              ?.isDeviceKeyboardForcedFor(this) ??
          false,
    );
    _overlays = MathFieldOverlays(
      getRenderBox: () => _renderBox,
      getCaret: () => _controller.selection.extent,
      getFieldRect: _fieldRect,
    );
    _scroll = MathFieldScroll(
      getRenderBox: () => _renderBox,
      getController: () => _controller,
      getTextDirection: () => _textDirection,
      isFocused: () => _focusNode.hasFocus,
      isMounted: () => mounted,
      externalController: widget.scrollController,
      // MathField keeps the Material Scrollbar (pixel-identical
      // goldens); EditableMath uses the widgets-only RawScrollbar.
      useMaterialScrollbar: _widgetsScope == null,
    );
    _commandMode.addListener(_handleCommandModeChange);
    _controller.addListener(_handleEdit);
    _controller.repaintNotifier.addListener(_handleCaretChange);
    _focusNode.addListener(_handleFocusChange);
    _overlays.show();
    keyboardInput = _FieldKeyboardInput(this);
    if (_focusNode.hasFocus) {
      // This field replaces another one under a focus node that kept its
      // focus, so no focus change follows. Take the input over by hand.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_focusNode.hasFocus) return;
        _handleFocusChange();
        _keyboardSync.resyncHost();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _useWebClipboard = MathFieldWebBehavior.of(context);
    _syncDecimalSeparator();
    // Only benchmarks install this scope. It only ever starts the
    // clocks: a later dependency change must not stop clocks a harness set.
    if (BenchmarkFrameTiming.of(context)) debugFrameTimingEnabled = true;
  }

  @override
  void didUpdateWidget(covariant MathField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller ||
        widget.focusNode != oldWidget.focusNode ||
        widget.clipboard != oldWidget.clipboard) {
      _pasteOwnerGeneration++;
    }
    if (widget.controller != oldWidget.controller) {
      // Restore the old controller's exact transaction baseline before any
      // detachment. Clearing the field session first makes the cancel
      // notification expose the whole-document mirror and prevents a reentrant
      // replacement from being adopted by the old session.
      final previousSession = _rawSession;
      _rawSession = null;
      if (previousSession != null) {
        _hostBinding.cancelTransientEdit();
      }
      // Hand the render box over instead of leaving it attached to
      // the old controller and never attaching the new one. Only this field
      // may detach the old controller's geometry.
      final hadRenderBox = _renderBox != null;
      final previousBinding = _hostBinding;
      previousBinding
        ..detachGeometry(_attachmentOwner)
        ..unregisterField(_attachmentOwner);
      // The old controller must not keep claiming this field's tap
      // region after the field has moved to the new binding.
      _syncTapRegionGroupAfterFrame(previousBinding, focused: false);
      _input.discard();
      _controller.removeListener(_handleEdit);
      _controller.repaintNotifier.removeListener(_handleCaretChange);
      if (_ownsController) _controller.dispose();
      _controller =
          widget.controller ??
          MathEditingController(
            commandCatalogue: widget.commandCatalogue,
            constructPolicy: widget.constructPolicy ?? MathConstructPolicy.all,
          );
      _hostBinding = ControllerHostBinding.of(_controller);
      _applyConstructPolicy();
      _ownsController = widget.controller == null;
      _hostBinding.registerField(_attachmentOwner, readOnly: _readOnly);
      // A focused field owns focus and the tap-region group on
      // the new binding too. Without this the new controller sees no focused
      // owner (so its read-only gate is open) and loses the field's group.
      if (_focusNode.hasFocus) {
        _hostBinding.setFieldFocus(_attachmentOwner, focused: true);
        _syncTapRegionGroupAfterFrame(_hostBinding, focused: true);
      }
      // A controller swap must also adopt the new controller's clipboard.
      _clipboard = widget.clipboard ?? _controller.clipboard;
      _clipboardProbeGeneration++;
      _platformClipboardHasText = false;
      if (hadRenderBox) {
        _hostBinding.attachGeometry(_attachmentOwner, this);
        _syncViewState();
        _scroll.scheduleEnsureCaretVisible();
      }
      _commandMode.removeListener(_handleCommandModeChange);
      _commandMode.dispose();
      _commandMode = _buildCommandMode();
      _commandMode.addListener(_handleCommandModeChange);
      _controller.addListener(_handleEdit);
      _controller.repaintNotifier.addListener(_handleCaretChange);
      _loweredDocument = null;
      _loweredSoftWrap = null;
      _loweredDecimalSeparator = null;
      _loweredGroupDigits = null;
      _loweredVisualCasesComma = null;
    }
    // Per-field registration, never a write to a shared controller.
    final wasReadOnly =
        oldWidget.readOnly ||
        !oldWidget.enabled ||
        oldWidget.decoration?.enabled == false;
    if (_readOnly != wasReadOnly) _pasteOwnerGeneration++;
    // Cancelling a command buffer or raw-source edit notifies the
    // controller's listeners and `onChanged`, which must not run during build.
    // Input cannot arrive before the post-frame callback, so registering the
    // read-only value there leaves no editable window.
    final hasTransient = _commandMode.isActive || _rawSession != null;
    if (_readOnly && !wasReadOnly && hasTransient) {
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => _enterReadOnlyAfterFrame(),
      );
    } else {
      _hostBinding.updateFieldReadOnly(_attachmentOwner, _readOnly);
      if (widget.controller == null && _readOnly != wasReadOnly) {
        _controller.readOnly = _readOnly;
      }
    }
    if (_readOnly != wasReadOnly) _keyboardSync.resyncHost();
    if (widget.focusNode != oldWidget.focusNode) {
      // Detaching the old Focus widget can unfocus it after this listener is
      // removed. Cancel explicitly while the focused-to-unfocused swap is still
      // observable, rather than retaining a draft with no focused host.
      final hadFocus = _focusNode.hasFocus;
      _cancelRawEdit();
      _focusNode.removeListener(_handleFocusChange);
      // The removed listener can no longer report the old node's blur, so
      // release its binding ownership here instead of leaving a stale owner.
      if (hadFocus) {
        _hostBinding.setFieldFocus(_attachmentOwner, focused: false);
        _syncTapRegionGroupAfterFrame(_hostBinding, focused: false);
      }
      if (_ownsFocusNode) _focusNode.dispose();
      _focusNode = widget.focusNode ?? FocusNode();
      _ownsFocusNode = widget.focusNode == null;
      _focusNode.addListener(_handleFocusChange);
      if (_focusNode.hasFocus) {
        _hostBinding.setFieldFocus(_attachmentOwner, focused: true);
        _syncTapRegionGroupAfterFrame(_hostBinding, focused: true);
      }
    }
    if (!_enabled && _focusNode.hasFocus) {
      _focusNode.unfocus();
    }
    if (widget.clipboard != oldWidget.clipboard) {
      _clipboard = widget.clipboard ?? _controller.clipboard;
      _clipboardProbeGeneration++;
      _platformClipboardHasText = false;
    }
    if (widget.enableCommandMode != oldWidget.enableCommandMode) {
      _commandMode.enabled =
          widget.enableCommandMode && _constructPolicy.allowCommandMode;
    }
    // The catalogue and policy are final on CommandModeController, so a new
    // one is built when either changes without a controller change.
    if (widget.constructPolicy != oldWidget.constructPolicy &&
        widget.controller == oldWidget.controller) {
      _applyConstructPolicy();
      _commandMode.removeListener(_handleCommandModeChange);
      _commandMode.dispose();
      _commandMode = _buildCommandMode();
      _commandMode.addListener(_handleCommandModeChange);
    } else if (widget.commandCatalogue != oldWidget.commandCatalogue &&
        widget.controller == oldWidget.controller) {
      _commandMode.removeListener(_handleCommandModeChange);
      _commandMode.dispose();
      _commandMode = _buildCommandMode();
      _commandMode.addListener(_handleCommandModeChange);
    }
    // SpokenMathConfig equality compares pronunciation map contents, so
    // an equal-but-new map literal does not rebuild the verbalizer.
    if (widget.spokenMath != oldWidget.spokenMath) {
      _spokenMath = _buildSpokenMath();
    }
    if (widget.scrollController != oldWidget.scrollController) {
      _scroll.updateExternalController(widget.scrollController);
    }
    // An explicit separator change arrives here; a locale change arrives
    // through didChangeDependencies instead.
    if (widget.decimalSeparator != oldWidget.decimalSeparator) {
      _syncDecimalSeparator();
    }
    if (_focusNode.hasFocus) _keyboardSync.openInput();
    _keyboardSync.sync();
    // A textInputAction change while focused updates the live
    // connection in place; a change while unfocused is picked up by
    // the next open.
    _input.syncInputAction();
    // A controller swap changes the controller the hosted keyboard addresses
    // (header undo/redo, tap group). The host follows primary focus, which did
    // not change, so ask it to re-evaluate the focused field explicitly.
    if (widget.controller != oldWidget.controller && _focusNode.hasFocus) {
      _keyboardSync.resyncHost();
    }
  }

  /// Whether the field is in the tree, so its inherited widgets are in reach.
  bool _isActive = true;

  @override
  void deactivate() {
    _isActive = false;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _isActive = true;
  }

  @override
  void dispose() {
    _restoreBrowserContextMenu();
    _pasteOwnerGeneration++;
    _clipboardProbeGeneration++;
    final rawSession = _rawSession;
    _rawSession = null;
    _blankAreaPointers.clear();
    _blankSecondaryPointers.clear();
    _input.close();
    _controller.removeListener(_handleEdit);
    _controller.repaintNotifier.removeListener(_handleCaretChange);
    if (rawSession != null) _hostBinding.cancelTransientEdit();
    _focusNode.removeListener(_handleFocusChange);
    _hostBinding
      ..detachGeometry(_attachmentOwner)
      ..unregisterField(_attachmentOwner);
    // Do not clear the tap-region group here. A field can be unmounted
    // while still focused (for example a host rebuilds it to toggle softWrap),
    // and notifying the keyboard's ValueListenableBuilder during
    // `finalizeTree` would call setState on a locked tree. The next focused
    // field overwrites the group, and a stale id on a controller with no
    // fields has no live tap region to affect.
    _commandMode.removeListener(_handleCommandModeChange);
    _commandMode.dispose();
    if (_ownsController) _controller.dispose();
    if (_ownsFocusNode) _focusNode.dispose();
    _scroll.dispose();
    _caretAnnouncer.dispose();
    _errorAnnouncer.dispose();
    super.dispose();
  }

  /// Fires [MathField.onEditingComplete] and [MathField.onSubmitted].
  ///
  /// The input pipeline calls this on a submit key; it is exposed
  /// now so callbacks have a defined entry point.
  @override
  void submit() {
    if (!_readOnly && _rawSession == null) _controller.commitTypedName();
    widget.onEditingComplete?.call();
    final onSubmitted = widget.onSubmitted;
    if (onSubmitted != null) onSubmitted(_controller.latex);
  }

  @override
  void syncKeyboardMode() {
    if (!mounted) return;
    _keyboardSync.sync();
  }

  @override
  Widget build(BuildContext context) {
    if (!debugFrameTimingEnabled) return _build(context);
    final watch = Stopwatch()..start();
    final widget = _build(context);
    watch.stop();
    debugBuildMicros += watch.elapsedMicroseconds;
    return widget;
  }

  Widget _build(BuildContext context) {
    _editRebuildScheduled = false;
    _textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final document = _controller.document;
    if (!identical(document, _loweredDocument) ||
        widget.softWrap != _loweredSoftWrap ||
        _decimalSeparator != _loweredDecimalSeparator ||
        _constructPolicy.groupDigits != _loweredGroupDigits ||
        _constructPolicy.visualCasesComma != _loweredVisualCasesComma ||
        !identical(measureTextRun, _loweredMeasurer)) {
      _boxTree = _loweringCache.render(
        document,
        softWrap: widget.softWrap,
        decimalSeparator: _decimalSeparator,
        groupDigits: _constructPolicy.groupDigits,
        visualCasesComma: _constructPolicy.visualCasesComma,
        options: KatexOptions(measureTextRun: measureTextRun),
      );
      _loweredDocument = document;
      _loweredSoftWrap = widget.softWrap;
      _loweredDecimalSeparator = _decimalSeparator;
      _loweredGroupDigits = _constructPolicy.groupDigits;
      _loweredVisualCasesComma = _constructPolicy.visualCasesComma;
      _loweredMeasurer = measureTextRun;
    }
    final style = (widget.style ?? const MathFieldStyle()).resolve(context);
    // The resolved font size already includes the ambient text scaler.
    _scroll.margin = style.fontSize! * _kScrollMarginFontFactor;
    // Verbalize once per document edit; the semantics node and the
    // render object share this value instead of each running an O(n) pass.
    final spokenValue = _spokenFor(document);
    final formula = _overlays.wrapFormula(
      RenderMathEditable(
        key: _formulaKey,
        root: _boxTree!,
        document: document,
        style: _renderStyle(style),
        tickerProvider: this,
        caretBlinkEnabled: _focusNode.hasFocus,
        spokenMath: _spokenMath,
        spokenValue: _spokenFor(document),
        devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
        softWrap: widget.softWrap,
        softWrapBreakPenalties: widget.softWrapBreakPenalties,
        fontFamilyFallback: fontFamilyFallback,
        onRenderObjectCreated: _handleRenderObject,
      ),
    );
    // The gesture detector sits inside the horizontal scroll view. Ordinary
    // touch drags therefore reach the scrollable, while long-press drags and
    // mouse drags select through the formula's own recognizers. Pointer
    // selection never mutates the document, so it stays live under readOnly;
    // document mutations are gated centrally on the controller.
    final interactiveFormula = MathFieldGestures(
      getRenderBox: () => _renderBox,
      onSelectionChanged: _handleSelectionFromGesture,
      onInteractionStart: _handleInteractionStart,
      onDoubleTap: _handleDoubleTap,
      onLongPress: _handleLongPress,
      onSecondaryTapUp: _handleSecondaryTapUp,
      child: formula,
    );
    final delegate = _createDelegate();
    final rawSource = _rawSourceSelection;
    final hasSelection = delegate.hasSelection;
    final canPaste =
        !_readOnly &&
        (_useWebClipboard ||
            _platformClipboardHasText ||
            (_clipboard.read()?.isNotEmpty ?? false));
    // Expose this field to the keyboard host through a port scope so
    // `keyboard/` never has to import `widgets/`.
    return MathKeyboardFieldScope(
      field: this,
      child: _overlays.build(
        controller: _controller,
        focusNode: _focusNode,
        tapRegionGroupId: _tapRegionGroup,
        clipboard: _clipboard,
        // The popover renders in the app Overlay above the keyboard
        // host, so forward the host's live geometry explicitly.
        keyboardOccupancy: MathKeyboardOccupancy.maybeOf(context),
        copy: delegate.hasTransientInput ? delegate.copy : null,
        cut: _readOnly
            ? _noop
            : (delegate.hasTransientInput ? delegate.cut : null),
        paste: _readOnly
            ? _noop
            : (delegate.hasTransientInput ? delegate.paste : null),
        readOnly: _readOnly,
        onSelectionChanged: _handleSelectionFromGesture,
        selectAll: delegate.selectAll,
        commandMode: _commandMode,
        ghostFontSize: style.fontSize ?? 20,
        contextMenuBuilder: _effectiveContextMenuBuilder,
        probeClipboard: !_useWebClipboard,
        child: Shortcuts(
          shortcuts: _inputActions.shortcuts,
          child: Actions(
            actions: _inputActions.actions,
            child: Focus(
              autofocus: widget.autofocus && _enabled,
              canRequestFocus: _enabled,
              skipTraversal: !_enabled,
              focusNode: _focusNode,
              onKeyEvent: _enabled ? _input.handleKeyEvent : null,
              // Tapping outside the field unfocuses it. The
              // virtual keyboard joins this field's unique group, so a key tap
              // is "inside" and never blurs the focused field.
              child: TapRegion(
                groupId: _tapRegionGroup,
                onTapOutside: _handleTapOutside,
                child: Stack(
                  children: <Widget>[
                    // The whole decorated field is a focus target,
                    // not just the formula glyphs. A raw Listener (rather
                    // than a GestureDetector) makes padding and empty areas
                    // focusable without competing with the formula's tap,
                    // double-tap and drag recognizers for the gesture arena.
                    MouseRegion(
                      cursor:
                          widget.mouseCursor ??
                          (_readOnly
                              ? SystemMouseCursors.basic
                              : SystemMouseCursors.text),
                      onEnter: (_) {
                        if (!_isHovering) setState(() => _isHovering = true);
                      },
                      onExit: (_) {
                        if (_isHovering) setState(() => _isHovering = false);
                      },
                      child: IgnorePointer(
                        ignoring: !_enabled,
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: _handlePointerDown,
                          onPointerMove: _handlePointerMove,
                          onPointerCancel: _handlePointerCancel,
                          // The formula's own gesture detector only
                          // covers the glyphs. A tap in padding or blank area
                          // still places the caret, clamped to the nearest end
                          // of the formula. Only a pointer that also went down
                          // in the blank area, barely moved and used the primary
                          // button counts; pointer-ups over the glyphs and
                          // secondary over the glyphs belong to
                          // `MathFieldGestures`, while a barely-moved secondary
                          // click from padding opens the context menu instead.
                          onPointerUp: _handlePointerUp,
                          child: _decorate(
                            style,
                            MathFieldSemantics(
                              key: const ValueKey<String>(
                                'math-field-semantics',
                              ),
                              focused: _focusNode.hasFocus,
                              enabled: _enabled,
                              readOnly: _readOnly,
                              label: _semanticLabel,
                              hint: _semanticHint,
                              rawSourceEditing: delegate.hasTransientInput,
                              textDirection: _textDirection,
                              // On web, a text-field semantics node paired
                              // with TextInputType.none asserts in the engine.
                              isTextField: _keyboardSync.isSystem,
                              value: rawSource?.source ?? spokenValue,
                              selection: rawSource != null
                                  ? rawSource.selection
                                        .normalized(
                                          rawSource.source.characters.length,
                                        )
                                        .toTextSelection(rawSource.source)
                                  : toTextSelection(
                                      document,
                                      _controller.selection,
                                      spokenValue,
                                      spoken: _spokenMath,
                                      anchors: _anchorsFor(
                                        document,
                                        spokenValue,
                                      ),
                                    ),
                              onSetSelection: (selection) {
                                final active = _rawSourceSelection;
                                if (active != null) {
                                  final sourceSelection =
                                      RawLatexSourceSelection.fromTextSelection(
                                        active.source,
                                        selection,
                                      );
                                  if (sourceSelection == null) return;
                                  _controller.selection = MathSelection(
                                    base: MathPosition(
                                      slotPath: _rawSession!.textPath,
                                      offset: sourceSelection.base,
                                    ),
                                    extent: MathPosition(
                                      slotPath: _rawSession!.textPath,
                                      offset: sourceSelection.extent,
                                    ),
                                  );
                                  return;
                                }
                                _controller.selection = fromTextSelection(
                                  document,
                                  selection,
                                  value: spokenValue,
                                  spoken: _spokenMath,
                                  anchors: _anchorsFor(document, spokenValue),
                                );
                              },
                              // A screen-reader tap focuses without moving
                              // the caret. The gesture detector's tap-down would
                              // otherwise place the caret at Offset.zero.
                              onTap: _enabled ? _focusNode.requestFocus : null,
                              onCopy: hasSelection ? delegate.copy : null,
                              onCut: hasSelection && !_readOnly
                                  ? delegate.cut
                                  : null,
                              onPaste: canPaste ? delegate.paste : null,
                              onSelectAll: delegate.selectAll,
                              onSpeakCurrentBlock: () => _announceSpoken(
                                _spokenMath.currentBlockText(
                                  _controller.document,
                                  _controller.selection.extent,
                                ),
                              ),
                              onSpeakParentBlock: () => _announceSpoken(
                                _spokenMath.parentBlockText(
                                  _controller.document,
                                  _controller.selection.extent,
                                ),
                              ),
                              onSpeakSelection: () => _announceSpoken(
                                _spokenMath.selectionText(
                                  _controller.document,
                                  _controller.selection,
                                ),
                              ),
                              child: interactiveFormula,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The global rect of this field, used to flip the command popover.
  Rect? _fieldRect() {
    final object = context.findRenderObject();
    if (object is! RenderBox || !object.hasSize) return null;
    return object.localToGlobal(Offset.zero) & object.size;
  }

  /// Verbalizes [document] at most once per identity/verbalizer pair.
  ///
  /// Rebuilds triggered by focus, selection or style changes must not redo the
  /// O(n) spoken-math pass.
  String _spokenFor(MathDocument document) {
    if (!identical(document, _verbalizedDocument) ||
        !identical(_spokenMath, _verbalizedBy)) {
      _spokenValue = _spokenMath.verbalize(document);
      _verbalizedDocument = document;
      _verbalizedBy = _spokenMath;
    }
    return _spokenValue;
  }

  /// Returns caret anchors matching [value], computing them once per document.
  Map<MathPosition, int> _anchorsFor(MathDocument document, String value) {
    if (!identical(document, _anchoredDocument) ||
        !identical(_spokenMath, _anchoredBy) ||
        value != _anchoredValue) {
      _caretAnchors = _spokenMath.caretOffsets(document, value);
      _anchoredDocument = document;
      _anchoredBy = _spokenMath;
      _anchoredValue = value;
    }
    return _caretAnchors!;
  }

  void _handleCommandModeChange() {
    _syncKeyboardInputMode();
    if (mounted) setState(() {});
  }

  Widget _decorate(MathFieldStyle style, Widget child) {
    final scrollChild = _scroll.wrap(context, child, softWrap: widget.softWrap);
    final scope = _widgetsScope;
    if (scope != null) {
      // EditableMath: the host's decoration builder receives the
      // live flags around the already scroll-wrapped formula; without one
      // the field is the bare padded formula. No Material is painted.
      final decorationBuilder = scope.decorationBuilder;
      if (decorationBuilder != null) {
        return decorationBuilder(
          context,
          MathFieldDecorationDetails(
            child: scrollChild,
            isFocused: _focusNode.hasFocus,
            isHovering: _isHovering,
            isEmpty: _controller.document.root.isEmpty,
            enabled: _enabled,
          ),
        );
      }
      return Padding(padding: style.contentPadding!, child: scrollChild);
    }
    // Hand the whole decoration to InputDecorator. It resolves every
    // null property (label, hint, helper/error, prefix/suffix, fill and all
    // border states) from the ambient theme; the field supplies the effective
    // enabled state and content-padding fallback.
    return MathFieldDecoration(
      decoration: _effectiveDecoration,
      contentPadding: style.contentPadding!,
      isFocused: _focusNode.hasFocus,
      isHovering: _isHovering,
      isEmpty: _controller.document.root.isEmpty,
      child: scrollChild,
    );
  }

  // `style` is always the resolved style, so every colour is theme-derived
  // (MathFieldStyle.resolve) and no literal colour is needed here.
  // The placeholder stroke reads the same ambient text scaler as the resolved
  // style, so an empty field's outline grows with accessibility text size.
  MathRenderStyle _renderStyle(MathFieldStyle style) => MathRenderStyle(
    fontSize: style.fontSize!,
    color: style.color!,
    placeholderColor: style.placeholderColor!,
    placeholderBorderColor: style.placeholderBorderColor!,
    placeholderBorderWidth:
        MediaQuery.maybeTextScalerOf(context)?.scale(1.0) ?? 1.0,
    cursorColor: style.cursorColor!,
    cursorWidth: style.cursorWidth!,
    selectionColor: style.selectionColor!,
    errorColor: style.errorColor!,
  );

  void _handleRenderObject(RenderMathEditableBox? box) {
    _renderBox = box;
    if (box == null) {
      _hostBinding.detachGeometry(_attachmentOwner);
      return;
    }
    // Same-package internal caller of the test-facing clock flag; the
    // benchmark turns it on before the field mounts.
    // ignore: invalid_use_of_visible_for_testing_member
    box.debugFrameTimingEnabled = debugFrameTimingEnabled;
    _hostBinding.attachGeometry(_attachmentOwner, this);
    _syncViewState();
    _scroll.scheduleEnsureCaretVisible();
  }

  /// Writes the field-owned caret, selection and error marks to the render
  /// box.
  ///
  /// This is the only production write path for those properties:
  /// the controller no longer reaches into the render object and the scroll
  /// helper only reads its hit map.
  void _syncViewState() {
    final box = _renderBox;
    if (box == null) return;
    final selection = _controller.selection;
    box.applyViewState(
      caretPosition: _focusNode.hasFocus ? selection.extent : null,
      selection: selection.isCollapsed ? null : selection,
      errorNodeIds: _controller.errorNodeIds,
    );
  }

  @override
  bool canMoveVertically(MathPosition from, {required bool up}) =>
      _renderBox?.hitMap.canMoveVertically(from, up: up) ?? false;

  @override
  MathPosition? resolveVerticalMove(MathPosition from, {required bool up}) =>
      _renderBox?.hitMap.resolveVerticalMove(from, up: up);

  void _handleSelectionFromGesture(MathSelection selection) {
    final session = _rawSession;
    if (session != null) {
      if (!session.isValid(_controller.value)) {
        _rawSession = null;
        return;
      }
      // Pointer release after the double-tap-down may report the newly lowered
      // TextNode as a whole structure. Raw editing owns a source-only selection,
      // so ignore any gesture that would escape the transient body.
      if (!session.isSelectionValid(_controller.value, selection)) return;
    }
    // A pointer move is a name boundary when it leaves the letters typed
    // before the caret. A tap inside the run keeps them
    // pending; a tap before the run converts them first so the tapped offset
    // stays valid. A read-only field never mutates the document, even when it
    // is not the focused field.
    if (!_readOnly) _hostBinding.commitTypedNameOnPointer(selection);
    _controller.selection = selection;
  }

  /// A long-press may leave the caret collapsed (empty field); ask the
  /// selection overlay to offer Paste at the caret when the clipboard has
  /// text. The overlay probes the platform clipboard itself.
  void _handleLongPress() => _overlays.requestCollapsedToolbar();

  /// A right-click over the formula asks the overlay for its desktop/web
  /// context menu at the clicked position. Unlike a primary interaction it
  /// never dismisses that menu, moves the caret, or changes the selection:
  /// focus is only ensured so the menu can show for the current selection.
  void _handleSecondaryTapUp(Offset globalPosition) {
    _focusNode.requestFocus();
    _overlays.requestContextMenu(globalPosition);
  }

  /// Any primary gesture interaction dismisses the collapsed-caret Paste
  /// toolbar and the right-click context menu. This cannot ride the
  /// selection-change path alone: a tap reproducing the current collapsed
  /// selection fires no repaint.
  /// Long-press order is interaction-start, selection, then the long-press
  /// request, so the request still wins for that gesture.
  void _handleInteractionStart() {
    _focusNode.requestFocus();
    _overlays.dismissCollapsedToolbar();
    _overlays.dismissContextMenu();
  }

  void _handleDoubleTap(MathSelection selection) {
    if (!_enabled ||
        _readOnly ||
        !_constructPolicy.allowRawLatexEditing ||
        _rawSession != null ||
        _commandMode.isActive ||
        _hostBinding.hasTransientEdit) {
      return;
    }
    final controller = _controller;
    final session = RawLatexEditSession.startForSelection(
      state: controller.value,
      ids: controller.ids,
    );
    if (session == null) return;
    // Assign before the transaction notification so bridge/semantics readers and
    // onChanged observe the source mirror during synchronous entry callbacks.
    _rawSession = session;
    if (!_hostBinding.beginTransientEdit(session.transientState)) {
      if (identical(_rawSession, session)) _rawSession = null;
      return;
    }
    // onChanged may synchronously install a replacement document or swap input
    // state. Never commit or cancel over that newer work.
    if (!identical(_rawSession, session)) return;
    if (!session.isValid(controller.value) || !_hostBinding.hasTransientEdit) {
      _rawSession = null;
      if (_hostBinding.hasTransientEdit) _hostBinding.cancelTransientEdit();
    }
  }

  void _commitRawEdit() {
    final session = _rawSession;
    if (session == null) return;
    final controller = _controller;
    final committed = session.commit(controller.value, ids: controller.ids);
    // Clear before notifying so the bridge and semantics immediately expose the
    // committed whole document. A reentrant callback may start a new session.
    _rawSession = null;
    if (committed == null) {
      if (_hostBinding.hasTransientEdit) _hostBinding.cancelTransientEdit();
      return;
    }
    if (!_hostBinding.commitTransientEdit(committed.state) &&
        _hostBinding.hasTransientEdit) {
      _hostBinding.cancelTransientEdit();
    }
  }

  void _cancelRawEdit() {
    final session = _rawSession;
    if (session == null) return;
    _rawSession = null;
    if (_hostBinding.hasTransientEdit) _hostBinding.cancelTransientEdit();
  }

  /// Handles a pointer-down outside this field.
  ///
  /// A host-supplied [MathField.onTapOutside] replaces the default
  /// unfocus entirely (matching `TextField.onTapOutside`): it is called
  /// with the event while the field has focus and the field does not
  /// schedule an unfocus. Like Flutter's text fields, it is not called
  /// while the field is unfocused.
  ///
  /// The default path calls `unfocus()`, which defaults to clearing the
  /// enclosing scope. The same pointer down that leaves this field may
  /// also request focus for another math field, so unfocusing now would
  /// clear that request in the same focus update and leave no field
  /// focused (one tap then closes the keyboard and a second tap is
  /// needed). Wait for the frame, after the other field's request has
  /// been applied, and only unfocus if this field is still focused.
  void _handleTapOutside(PointerDownEvent event) {
    final onTapOutside = widget.onTapOutside;
    if (onTapOutside != null) {
      if (_focusNode.hasFocus) onTapOutside(event);
      return;
    }
    if (!_focusNode.hasFocus || _tapOutsideUnfocusPending) return;
    _tapOutsideUnfocusPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _tapOutsideUnfocusPending = false;
      if (!mounted || !_focusNode.hasFocus) return;
      _focusNode.unfocus();
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  void _suppressBrowserContextMenuForSecondaryPress() {
    if (!kIsWeb) return;
    _browserContextMenuRestoreTimer?.cancel();
    _browserContextMenuRestoreTimer = null;
    if (BrowserContextMenu.enabled) {
      _temporarilyDisabledBrowserContextMenu = true;
      BrowserContextMenu.disableContextMenu().ignore();
    }
  }

  void _scheduleRestoreBrowserContextMenu() {
    if (!_temporarilyDisabledBrowserContextMenu) return;
    _browserContextMenuRestoreTimer?.cancel();
    _browserContextMenuRestoreTimer = Timer(
      const Duration(milliseconds: 100),
      _restoreBrowserContextMenu,
    );
  }

  void _restoreBrowserContextMenu() {
    _browserContextMenuRestoreTimer?.cancel();
    _browserContextMenuRestoreTimer = null;
    if (!_temporarilyDisabledBrowserContextMenu) return;
    _temporarilyDisabledBrowserContextMenu = false;
    if (kIsWeb) BrowserContextMenu.enableContextMenu().ignore();
  }

  /// Records a pointer-down that began in the blank area.
  ///
  /// A pointer that went down over the formula is never recorded: it belongs
  /// to [MathFieldGestures], so a drag that ends outside the render box must
  /// keep the selection the drag produced. Only a primary press qualifies
  /// for caret placement (mouse primary, touch contact or stylus tip). A
  /// secondary press in the blank area is recorded separately so its tap-up
  /// can open the context menu there instead; focusing on its pointer-down
  /// never moves the caret or clears the selection the menu will act on.
  /// Touch waits for an accepted formula gesture or qualified blank-area tap:
  /// a scroll or cancelled touch must not acquire focus or open the keyboard
  /// before the gesture recognizer decides what the user actually did.
  void _handlePointerDown(PointerDownEvent event) {
    if (!_enabled) return;
    if (event.buttons == kSecondaryButton) {
      _suppressBrowserContextMenuForSecondaryPress();
    }
    if (event.kind != PointerDeviceKind.touch) _focusNode.requestFocus();
    final box = _renderBox;
    if (box == null || !box.hasSize) return;
    if ((Offset.zero & box.size).contains(box.globalToLocal(event.position))) {
      return;
    }
    if (event.buttons == kSecondaryButton) {
      _blankSecondaryPointers[event.pointer] = event.position;
      return;
    }
    if (event.buttons != kPrimaryButton) return;
    _blankAreaPointers[event.pointer] = _BlankAreaPointer(event.position);
  }

  /// Marks a tracked pointer as moved once it travels [kTouchSlop] or more.
  void _handlePointerMove(PointerMoveEvent event) {
    final pointer = _blankAreaPointers[event.pointer];
    if (pointer == null || pointer.moved) return;
    if ((event.position - pointer.down).distance >= kTouchSlop) {
      pointer.moved = true;
    }
  }

  /// Forgets a pointer the platform cancelled, so it cannot place the caret
  /// or open the context menu.
  void _handlePointerCancel(PointerCancelEvent event) {
    _scheduleRestoreBrowserContextMenu();
    _blankAreaPointers.remove(event.pointer);
    _blankSecondaryPointers.remove(event.pointer);
  }

  /// Dispatches a pointer-up to the blank-area tap and context-menu paths.
  ///
  /// A pointer is only ever in one of the two side tables (its down button
  /// was primary or secondary), so at most one path acts.
  void _handlePointerUp(PointerUpEvent event) {
    _scheduleRestoreBrowserContextMenu();
    if (!mounted) return;
    _handleSecondaryBlankTap(event);
    _handleBlankAreaTap(event);
  }

  /// Opens the context menu for a secondary click that went down in the
  /// blank padding and barely moved.
  ///
  /// Secondary over the glyphs never reaches here: [_handlePointerDown]
  /// only records presses outside the render box, and the formula's own
  /// secondary-tap callback handles those.
  void _handleSecondaryBlankTap(PointerUpEvent event) {
    final down = _blankSecondaryPointers.remove(event.pointer);
    if (down == null) return;
    if ((event.position - down).distance >= kTouchSlop) return;
    _focusNode.requestFocus();
    _overlays.requestContextMenu(event.position);
  }

  /// Places the caret for a tap outside the formula's render box.
  ///
  /// Only a pointer recorded by [_handlePointerDown] that stayed within
  /// [kTouchSlop] and released every button qualifies. The point is clamped
  /// into the box before resolving, so a tap to the right lands on the last
  /// caret and a tap to the left on the first. Pointer-ups over the glyphs
  /// are ignored here because [MathFieldGestures] already handles them.
  void _handleBlankAreaTap(PointerUpEvent event) {
    final pointer = _blankAreaPointers.remove(event.pointer);
    if (!_enabled || pointer == null || pointer.moved || event.buttons != 0) {
      return;
    }
    if ((event.position - pointer.down).distance >= kTouchSlop) return;
    final box = _renderBox;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(event.position);
    if ((Offset.zero & box.size).contains(local)) return;
    if (event.kind == PointerDeviceKind.touch) _focusNode.requestFocus();
    final clamped = Offset(
      local.dx.clamp(0.0, box.size.width),
      local.dy.clamp(0.0, box.size.height),
    );
    _overlays.dismissCollapsedToolbar();
    _overlays.dismissContextMenu();
    _handleSelectionFromGesture(
      MathSelection.collapsed(box.hitMap.resolveTap(clamped)),
    );
  }

  void _handleEdit() {
    final session = _rawSession;
    final before = _controller.value;
    // Refresh first so synchronous onChanged observers see the authoritative
    // source mirror on raw entry, rather than the previous platform value.
    _input.refreshEditingState();
    widget.onChanged?.call(_controller.latex);
    if (session != null &&
        identical(_rawSession, session) &&
        (!session.isValid(_controller.value) ||
            !_hostBinding.hasTransientEdit)) {
      _rawSession = null;
    }
    // A synchronous programmatic replacement supersedes the value just mirrored.
    if (_controller.value != before) _input.refreshEditingState();
    _syncKeyboardInputMode();
    // `_notifyAll` also fires the repaint notifier; suppress its rebuild so a
    // keystroke schedules exactly one.
    _editRebuildScheduled = true;
    if (mounted) setState(() {});
  }

  /// Announces a newly marked or cleared error set.
  ///
  /// Error marks are presentation state, so the controller uses its repaint
  /// path; this listener is where the live announcement is emitted.
  void _announceErrorsIfChanged() {
    final ids = _controller.errorNodeIds;
    if (setEquals(ids, _lastErrorNodeIds)) return;
    _lastErrorNodeIds = Set<String>.unmodifiable(ids);
    if (ids.isEmpty) {
      _errorAnnouncer.announceIfChanged(null);
      return;
    }
    // A shared controller can mark errors while another field owns focus;
    // only the focused field speaks, so the announcement is not duplicated.
    if (!_focusNode.hasFocus) {
      _errorAnnouncer.announceIfChanged(null);
      return;
    }
    final announcement = _spokenMath.errorAnnouncement(
      _controller.document,
      ids,
    );
    _errorAnnouncer.announceIfChanged(
      announcement.isEmpty ? null : announcement,
    );
  }

  void _handleCaretChange() {
    if (!mounted) return;
    _announceErrorsIfChanged();
    if (_rawSession != null && !_editRebuildScheduled) {
      _input.refreshEditingState();
    }
    _input.syncTextMode();
    _syncKeyboardInputMode();
    _syncViewState();
    _keyboardSync.sync();
    _scroll.scheduleEnsureCaretVisible();
    if (_editRebuildScheduled) {
      // The document listener already scheduled this rebuild. The render box
      // reads the new caret/selection directly, so no second pass is needed.
      _editRebuildScheduled = false;
      return;
    }
    // Rebuild so the semantics node's focus/selection-dependent actions and
    // its selection offsets track the caret.
    setState(() {});
    // Announce the active raw extent, not the normalized effective range.
    _caretAnnouncer.announceIfChanged(
      _focusNode.hasFocus
          ? _spokenMath.caretAnnouncement(
              _controller.document,
              _controller.selection.extent,
            )
          : null,
    );
  }

  /// Cancels transient editing while the field still permits it, then
  /// registers the read-only value.
  void _enterReadOnlyAfterFrame() {
    if (!mounted) return;
    _commandMode.cancel();
    _cancelRawEdit();
    _hostBinding.updateFieldReadOnly(_attachmentOwner, _readOnly);
    if (widget.controller == null) _controller.readOnly = _readOnly;
    _keyboardSync.resyncHost();
  }

  /// Publishes or clears this field's tap-region group on [binding] after the
  /// current frame.
  ///
  /// `didUpdateWidget` runs during build, and a standalone or hosted keyboard
  /// may listen to [ControllerHostBinding.focusedTapRegionGroup]; notifying it
  /// then would mark that widget dirty mid-build.
  void _syncTapRegionGroupAfterFrame(
    ControllerHostBinding binding, {
    required bool focused,
  }) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (focused) {
        if (!identical(_hostBinding, binding) || !_focusNode.hasFocus) return;
        binding.setFocusedTapRegionGroup(_tapRegionGroup);
        return;
      }
      // A later focus change or a swap back to [binding] owns the group now.
      if (identical(_hostBinding, binding) && _focusNode.hasFocus) return;
      if (identical(binding.focusedTapRegionGroup.value, _tapRegionGroup)) {
        binding.setFocusedTapRegionGroup(null);
      }
    });
  }

  void _handleFocusChange() {
    if (!mounted) return;
    // The focused field owns the controller's effective read-only
    // value and its active render geometry.
    _hostBinding.setFieldFocus(_attachmentOwner, focused: _focusNode.hasFocus);
    // A standalone keyboard reads this to join the focused field's
    // group; a hosted one receives the group from the view-insets host.
    if (_focusNode.hasFocus) {
      _hostBinding.setFocusedTapRegionGroup(_tapRegionGroup);
    } else if (identical(
      _hostBinding.focusedTapRegionGroup.value,
      _tapRegionGroup,
    )) {
      _hostBinding.setFocusedTapRegionGroup(null);
    }
    if (_focusNode.hasFocus) {
      _keyboardSync.openInput();
      _scroll.scheduleEnsureCaretVisible();
      if (!_useWebClipboard) {
        // Probe clipboard availability without reading its text so iOS 16+
        // and Android 12+ do not show a paste prompt or toast on focus.
        final clipboard = _clipboard;
        final generation = ++_clipboardProbeGeneration;
        mathClipboardHasPlainText(clipboard)
            .then((hasText) {
              if (!mounted ||
                  generation != _clipboardProbeGeneration ||
                  !identical(_clipboard, clipboard)) {
                return;
              }
              _platformClipboardHasText = hasText;
              if (!hasText) clipboard.clear();
              setState(() {});
            })
            .catchError((Object _) {});
      }
    } else {
      _pasteOwnerGeneration++;
      _clipboardProbeGeneration++;
      _errorAnnouncer.announceIfChanged(null);
      if (!_readOnly && _rawSession == null) _controller.commitTypedName();
      // Raw source editing is transient editor state. Blur restores the exact
      // pre-edit document and selection before closing the platform connection.
      _cancelRawEdit();
      // An open command buffer is transient editor state. Cancel it
      // on blur so it never leaks into `latex`, `onChanged` or form values.
      _commandMode.cancel();
      _input.close();
    }
    setState(() {});
    _syncViewState();
  }
}

/// Forwards a hosted keyboard's key actions to the hardware input objects.
final class _FieldKeyboardInput extends MathKeyboardInput
    implements MathKeyboardTextInput {
  _FieldKeyboardInput(this._field);

  final MathFieldState _field;

  @override
  MathEditingController get controller => _field.effectiveController;

  void _commitRawBeforeStructuralAction() {
    if (_field._rawSession != null) _field._commitRawEdit();
  }

  /// Leaves a `\text{}` body before a command or structure key.
  ///
  /// The key then applies to math after the text instead of nesting a structure
  /// inside the text body. Character keys never call this: they stay literal.
  void _leaveTextBeforeStructure() {
    final controller = _field.effectiveController;
    if (!controller.isInTextMode) return;
    final next = exitTextMode(controller.value);
    if (next != null && next != controller.value) {
      controller.applyEdit(next);
    }
  }

  @override
  ValueListenable<MathKeyboardInputMode> get inputMode =>
      _field._keyboardInputMode;

  @override
  bool get canEnterText =>
      // A host can rebuild its keyboard in the frame that takes this field out
      // of the tree, when the field's inherited widgets are out of reach.
      _field._isActive &&
      !_field._readOnly &&
      _field._constructPolicy.allowTextNodes;

  @override
  TextEditingValue get textEditingValue => switch (inputMode.value) {
    MathKeyboardInputMode.text || MathKeyboardInputMode.latexSource =>
      _field._input.textEditingValue ?? TextEditingValue.empty,
    MathKeyboardInputMode.math ||
    MathKeyboardInputMode.command => TextEditingValue.empty,
  };

  @override
  void updateTextEditingValue(TextEditingValue value) {
    if (_field._readOnly) return;
    _field._input.applyLiteralValue(value);
  }

  @override
  void enterText() {
    if (!canEnterText || _field._rawSession != null) return;
    if (_field.effectiveController.isInTextMode) return;
    insertTextNode();
  }

  @override
  void leaveText() {
    if (_field._rawSession != null) {
      _field._commitRawEdit();
      return;
    }
    final controller = _field.effectiveController;
    final next = leaveTextMode(controller.value);
    if (next != null && next != controller.value) {
      controller.applyEdit(next);
    }
  }

  @override
  void typeCharacter(String character) {
    if (_field._readOnly) return;
    _field._input.insertCharacterFromKey(character);
  }

  @override
  void submit() {
    // Exactly the hardware Enter path: an open buffer is committed
    // and the key is consumed; with no buffer the delegate fires onSubmitted.
    // A read-only field never commits its buffer, but its submit callbacks
    // still run.
    if (_field._readOnly) {
      _field.submit();
      return;
    }
    _field._createDelegate().submit();
  }

  @override
  void backspace() {
    if (_field._readOnly) return;
    _field._createDelegate().backspace();
  }

  @override
  void tab() {
    final delegate = _field._createDelegate();
    if (!delegate.tab()) {
      FocusScope.of(_field.context).nextFocus();
    }
  }

  @override
  void move(TraversalDirection direction, {bool extend = false}) {
    // Hardware arrows cancel an open buffer on horizontal moves and move the
    // suggestion highlight on Up/Down (CommandModeInputDelegate.move).
    _field._createDelegate().move(direction, extend: extend);
  }

  @override
  void moveToStart({bool extend = false}) =>
      _field._createDelegate().moveToDocumentStart(extend: extend);

  @override
  void moveToEnd({bool extend = false}) =>
      _field._createDelegate().moveToDocumentEnd(extend: extend);

  @override
  void selectAll() => _field._createDelegate().selectAll();

  @override
  void copy() => _field._createDelegate().copy();

  @override
  void cut() {
    if (_field._readOnly) return;
    _field._createDelegate().cut();
  }

  @override
  void paste() {
    if (_field._readOnly) return;
    _field._createDelegate().paste();
  }

  @override
  void insertLatex(String latex, {bool cancelBuffer = true}) {
    if (_field._readOnly && _field._rawSession == null) return;
    if (_field._rawSession != null) {
      // Command-style and paste-style keys are literal source input, not
      // structural actions. Keep the raw transaction active.
      typeCharacter(latex);
      return;
    }
    _leaveTextBeforeStructure();
    // A command key is the virtual equivalent of typing `\name `, which
    // cancels an open buffer; a paste key inserts at the caret and leaves it.
    if (cancelBuffer) _field._commandMode.cancel();
    _field.effectiveController.insertLatex(latex);
  }

  @override
  void insertSymbol(String symbol) {
    if (_field._readOnly && _field._rawSession == null) return;
    if (_field._rawSession != null) {
      typeCharacter(symbol);
      return;
    }
    // A printable symbol is a character key inside a text body, not a math
    // atom nested in the text.
    if (_field.effectiveController.isInTextMode) {
      typeCharacter(symbol);
      return;
    }
    // Command-style keys cancel an open buffer before inserting, matching the
    // hardware `\name ` command that restarts the buffer at the caret.
    _field._commandMode.cancel();
    _field.effectiveController.insertSymbol(symbol);
  }

  @override
  void insertFraction() {
    if (_field._readOnly) return;
    if (_field._rawSession != null) {
      _commitRawBeforeStructuralAction();
    } else if (_field.effectiveController.isInTextMode) {
      // In a text body the fraction key is the literal `/` character.
      typeCharacter('/');
      return;
    }
    // Preserve the Fraction key's hardware `/` behavior, including grabbing
    // the preceding atom, after raw source has become structured.
    _field._createDelegate().insertCharacter('/');
  }

  @override
  void insertRadical() {
    if (_field._readOnly) return;
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    _field._commandMode.cancel();
    _field.effectiveController.insertRadical();
  }

  @override
  void insertScript({required bool superscript}) {
    if (_field._readOnly) return;
    final character = superscript ? '^' : '_';
    if (_field.effectiveController.isInTextMode) {
      typeCharacter(character);
      return;
    }
    // Hardware `^` / `_` are printable keys: the command-mode delegate
    // commits any open buffer before applying the smart script rule.
    _field._createDelegate().insertCharacter(character);
  }

  @override
  void insertTextNode() {
    if (_field._readOnly) return;
    if (!_field._constructPolicy.allowTextNodes) return;
    _commitRawBeforeStructuralAction();
    // The key toggles: inside a text body it leaves text mode instead of
    // nesting another `\text{}`.
    if (_field.effectiveController.isInTextMode) {
      _leaveTextBeforeStructure();
      return;
    }
    _field._commandMode.cancel();
    _field.effectiveController.insertTextNode();
  }

  @override
  void beginCommand() {
    if (_field._readOnly && _field._rawSession == null) return;
    // A printable backslash is literal source while raw editing is active.
    if (_field._rawSession != null) {
      typeCharacter(r'\');
      return;
    }
    // In a text body the backslash is a literal text character, not the
    // start of a math command.
    if (_field.effectiveController.isInTextMode) {
      typeCharacter(r'\');
      return;
    }
    _field._commandMode.handleCharacter(r'\');
  }

  @override
  void insertTemplate(String latex) {
    if (_field._readOnly) return;
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    final node = mathDocumentFromLatex(
      latex,
      ids: _field.effectiveController.ids,
    ).root.children.single;
    _field.effectiveController.insertStructure(node);
  }

  @override
  void insertMatrix(String environment, {int rows = 2, int cols = 2}) {
    if (_field._readOnly) return;
    if (!_field._constructPolicy.allowsMatrixEnvironment(environment)) return;
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    _field.effectiveController.insertMatrix(
      environment,
      rows: rows,
      cols: cols,
    );
  }

  @override
  void previousMatrixCell() {
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    _field.effectiveController.previousMatrixCell();
  }

  @override
  void nextMatrixCell() {
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    _field.effectiveController.nextMatrixCell();
  }

  @override
  void removeMatrixRow() {
    if (_field._readOnly) return;
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    _field.effectiveController.removeMatrixRow();
  }

  @override
  void removeMatrixColumn() {
    if (_field._readOnly) return;
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    _field.effectiveController.removeMatrixColumn();
  }

  @override
  void insertSquare() {
    if (_field._readOnly) return;
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    _field._commandMode.cancel();
    _field.effectiveController.insertSquare();
  }

  @override
  void insertCalculatorFunction(String name, {required bool binary}) {
    if (_field._readOnly) return;
    _commitRawBeforeStructuralAction();
    _leaveTextBeforeStructure();
    _field._commandMode.cancel();
    _field.effectiveController.insertCalculatorFunction(name, binary: binary);
  }
}
