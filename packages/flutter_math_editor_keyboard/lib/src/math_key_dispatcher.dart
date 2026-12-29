/// Translates virtual-keyboard events into the shipped math-key semantics.
///
/// The dispatcher is the single place that reproduces
/// `_MathKeyState._runKey` and the keyboard's action row, so a later widget
/// change cannot silently alter what a tap does.
library;

import 'package:flutter/widgets.dart'
    show TraversalDirection, ValueChanged, VoidCallback;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        ArrowDownAction,
        ArrowLeftAction,
        ArrowRightAction,
        ArrowUpAction,
        BackspaceAction,
        EnterAction,
        KeyboardAction,
        LayeredKeyboardEvent,
        LayeredKeyboardEventType,
        NamedCustomAction;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, MathKeyboardInput;
import 'package:flutter_math_editor/editor_internals.dart'
    show ControllerHostBinding;

import 'controller_keyboard_input.dart' show ControllerKeyboardInput;
import 'math_key_action.dart'
    show executeResolvedMathKeyAction, resolveMathKeyAction;
import 'math_key_config.dart' show MathKeyBehavior, MathKeyConfig;

/// One translation-time dispatch target.
///
/// Primary targets may select [MathKeyConfig.shifted] when the event reports
/// Shift/Caps Lock. Alternate targets always run their own config.
typedef MathKeyDispatchTarget = ({
  MathKeyConfig config,
  bool shiftable,
  bool isAlternate,
});

/// Runs virtual-keyboard events through a translation's dispatch table.
///
/// Instances are created by `translateMathLayout`. Custom actions carry their
/// stable id in [NamedCustomAction.data]; this dispatcher never parses layout
/// coordinates or consults the source layout at event time.
final class MathKeyDispatcher {
  /// Creates a dispatcher over an immutable snapshot of [targets].
  MathKeyDispatcher(Map<String, MathKeyDispatchTarget> targets)
    : _targets = Map<String, MathKeyDispatchTarget>.unmodifiable(targets);

  /// The [NamedCustomAction.data] key containing a stable dispatch id.
  static const String dispatchIdDataKey = 'mathKeyId';

  final Map<String, MathKeyDispatchTarget> _targets;

  /// The key config [event] would run, or null for an event of a plain engine
  /// action such as Backspace.
  MathKeyConfig? configFor(LayeredKeyboardEvent event) {
    final action = event.effectiveAction;
    if (action is! NamedCustomAction) return null;
    final id = action.data?[dispatchIdDataKey];
    return id is String ? _targets[id]?.config : null;
  }

  /// Handles [event] with the same semantics as a shipped keyboard tap.
  ///
  /// Taps act and Backspace/arrow repeats act once per event. A long press acts
  /// like a tap for a primary custom key or submits once for Enter, unless the
  /// key declares a template group and [onTemplateLongPress] is supplied: then
  /// the long press opens the template picker for that group instead. Arrow and
  /// Backspace long presses are ignored, so release cannot add an extra action.
  /// Down/up events, stray long-presses for alternate ids, and every other
  /// repeated action are ignored. Unknown or missing dispatch ids are ignored.
  void handle(
    LayeredKeyboardEvent event, {
    required MathEditingController controller,
    MathKeyboardInput? input,
    VoidCallback? onSubmit,
    ValueChanged<String>? onTemplateLongPress,
  }) {
    final type = event.type;
    if (type != LayeredKeyboardEventType.keyTap &&
        type != LayeredKeyboardEventType.keyRepeat &&
        type != LayeredKeyboardEventType.keyLongPress) {
      return;
    }
    // A standalone keyboard has no raw-aware sink. Never let it mutate or submit
    // the controller's transient draft; the focused field owns that lifecycle.
    if (input == null &&
        ControllerHostBinding.of(controller).hasTransientEdit) {
      return;
    }
    final action = event.effectiveAction;
    if (action is BackspaceAction) {
      // Backspace repeat is owned by the engine; it never emits longPress.
      // Ignore one defensively so a hold-release cannot delete twice.
      if (type == LayeredKeyboardEventType.keyLongPress) return;
      if (input case final sink?) {
        sink.backspace();
      } else {
        controller.deleteBackward();
      }
      return;
    }

    final direction = _directionOf(action);
    if (direction != null) {
      // Native arrow actions repeat, but their release longPress is not a tap.
      if (type == LayeredKeyboardEventType.keyLongPress) return;
      _move(direction, controller: controller, input: input);
      return;
    }

    if (type == LayeredKeyboardEventType.keyRepeat) return;
    if (action is EnterAction) {
      if (input case final sink?) {
        sink.submit();
      } else {
        onSubmit?.call();
      }
      return;
    }
    if (action is! NamedCustomAction) return;
    _handleCustom(
      action,
      event,
      controller: controller,
      input: input,
      onSubmit: onSubmit,
      onTemplateLongPress: onTemplateLongPress,
    );
  }

  void _handleCustom(
    NamedCustomAction action,
    LayeredKeyboardEvent event, {
    required MathEditingController controller,
    MathKeyboardInput? input,
    VoidCallback? onSubmit,
    ValueChanged<String>? onTemplateLongPress,
  }) {
    final id = action.data?[dispatchIdDataKey];
    if (id is! String) return;
    final target = _targets[id];
    if (target == null) return;

    var selected = target.config;
    if (selected.behavior == MathKeyBehavior.gap ||
        selected.behavior == MathKeyBehavior.shift) {
      return;
    }
    if (target.isAlternate) {
      // Alternate selection always arrives as a keyTap carrying `alternate`.
      // A longPress for an alternate id would duplicate that selection.
      if (event.type == LayeredKeyboardEventType.keyLongPress) return;
      _run(selected, controller: controller, input: input, onSubmit: onSubmit);
      return;
    }

    // A structure key's long press opens the template picker instead of
    // running the key. Keys with alternates never reach this branch:
    // the engine opens their alternates popup instead of a long press.
    final templateGroup = selected.templateGroup;
    if (event.type == LayeredKeyboardEventType.keyLongPress &&
        templateGroup != null &&
        onTemplateLongPress != null) {
      onTemplateLongPress(templateGroup);
      return;
    }

    if (target.shiftable && (event.isShifted || event.isCapsLocked)) {
      final shifted = selected.shifted;
      if (shifted != null) {
        selected = shifted;
      } else {
        if (selected.alternates.isEmpty) return;
        selected = selected.alternates.first;
      }
    }
    _run(selected, controller: controller, input: input, onSubmit: onSubmit);
  }

  TraversalDirection? _directionOf(KeyboardAction action) => switch (action) {
    ArrowLeftAction() => TraversalDirection.left,
    ArrowRightAction() => TraversalDirection.right,
    ArrowUpAction() => TraversalDirection.up,
    ArrowDownAction() => TraversalDirection.down,
    _ => null,
  };

  void _move(
    TraversalDirection direction, {
    required MathEditingController controller,
    MathKeyboardInput? input,
  }) {
    if (input case final sink?) {
      sink.move(direction);
    } else {
      controller.moveCursor(direction);
    }
  }

  void _run(
    MathKeyConfig config, {
    required MathEditingController controller,
    MathKeyboardInput? input,
    VoidCallback? onSubmit,
  }) {
    // Resolve the public declaration once, then run the internal action. A
    // standalone keyboard gets a controller-backed sink so both modes share
    // the same executor.
    final action = resolveMathKeyAction(config, hosted: input != null);
    executeResolvedMathKeyAction(
      action,
      controller: controller,
      input: input ?? ControllerKeyboardInput(controller, onSubmit: onSubmit),
    );
  }
}
