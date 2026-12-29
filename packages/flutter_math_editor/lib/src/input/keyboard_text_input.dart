/// Regular text typing for a keyboard over a bare controller.
///
/// A field supplies its own [MathKeyboardTextInput]; a standalone keyboard has
/// no field, so it edits the controller through this adapter.
library;

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/services.dart' show TextEditingValue;

import '../controller/math_editing_controller.dart' show MathEditingController;
import '../foundation/keyboard_text_port.dart'
    show MathKeyboardInputMode, MathKeyboardTextInput;
import 'text_input_bridge.dart' show MathTextInputBridge;
import 'text_mode_input.dart' show TextModeEditingX, leaveTextMode;

/// A [MathKeyboardTextInput] over a bare [MathEditingController].
///
/// It knows `\text{}` bodies only: raw LaTeX source and command mode belong to
/// a field. Call [dispose] when the keyboard goes away.
final class ControllerTextInput implements MathKeyboardTextInput {
  /// Creates an adapter for [controller].
  ControllerTextInput(this.controller)
    : _bridge = MathTextInputBridge(controller: controller) {
    _syncMode();
    controller.addListener(_syncMode);
    controller.repaintNotifier.addListener(_syncMode);
  }

  /// The controller this adapter edits.
  final MathEditingController controller;

  final MathTextInputBridge _bridge;
  final ValueNotifier<MathKeyboardInputMode> _mode =
      ValueNotifier<MathKeyboardInputMode>(MathKeyboardInputMode.math);

  void _syncMode() {
    _mode.value = controller.isInTextMode
        ? MathKeyboardInputMode.text
        : MathKeyboardInputMode.math;
  }

  @override
  ValueListenable<MathKeyboardInputMode> get inputMode => _mode;

  @override
  bool get canEnterText =>
      !controller.readOnly && controller.constructPolicy.allowTextNodes;

  @override
  TextEditingValue get textEditingValue => controller.isInTextMode
      ? _bridge.currentTextEditingValue
      : TextEditingValue.empty;

  @override
  void updateTextEditingValue(TextEditingValue value) =>
      _bridge.applyLiteralValue(value);

  @override
  void enterText() {
    if (canEnterText && !controller.isInTextMode) controller.insertTextNode();
  }

  @override
  void leaveText() {
    final next = leaveTextMode(controller.value);
    if (next != null && next != controller.value) {
      controller.applyEdit(next);
    }
  }

  /// Stops following the controller.
  void dispose() {
    controller.removeListener(_syncMode);
    controller.repaintNotifier.removeListener(_syncMode);
    _mode.dispose();
  }
}
