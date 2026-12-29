/// A [MathKeyboardInput] over a bare [MathEditingController].
///
/// A standalone [MathKeyboard] has no field to supply a sink. The dispatcher
/// wraps its controller in this adapter so standalone and hosted keyboards run
/// exactly the same action executor. A hosted field keeps
/// using its own raw-aware sink.
library;

import 'package:flutter/widgets.dart' show TraversalDirection, VoidCallback;
import 'package:math_editor_core/math_editor_core.dart'
    show mathDocumentFromLatex;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, TextModeEditingX, MathKeyboardInput;

/// Inserts an empty template decoded from [latex] and enters its first slot.
///
/// Shared by [ControllerKeyboardInput] and the preset template action so the
/// decode/id rule has one implementation.
void insertTemplateFromLatex(MathEditingController controller, String latex) {
  final node = mathDocumentFromLatex(
    latex,
    ids: controller.ids,
  ).root.children.single;
  controller.insertStructure(node);
}

/// Runs math-key actions directly against [controller].
///
/// [onSubmit] is the standalone Enter behaviour; a hosted field supplies its
/// own sink instead.
final class ControllerKeyboardInput extends MathKeyboardInput {
  /// Creates an adapter for [controller].
  ControllerKeyboardInput(this.controller, {this.onSubmit});

  @override
  final MathEditingController controller;

  /// Called by [submit], matching the standalone Enter key's old handler.
  final VoidCallback? onSubmit;

  @override
  void typeCharacter(String character) => controller.typeTextAware(character);

  @override
  void submit() => onSubmit?.call();

  @override
  void backspace() => controller.deleteBackward();

  @override
  void tab() {
    controller.smartTab();
  }

  @override
  void move(TraversalDirection direction, {bool extend = false}) =>
      controller.moveCursor(direction, extend: extend);

  @override
  void insertLatex(String latex, {bool cancelBuffer = true}) =>
      controller.insertLatex(latex);

  @override
  void insertSymbol(String symbol) => controller.insertSymbol(symbol);

  @override
  void insertFraction() => controller.typeCharacter('/');

  @override
  void insertRadical() => controller.insertRadical();

  @override
  void insertScript({required bool superscript}) =>
      controller.insertScript(superscript: superscript);

  @override
  void insertTextNode() => controller.insertTextNode();

  @override
  void beginCommand() => controller.beginCommand();

  @override
  void previousMatrixCell() => controller.previousMatrixCell();

  @override
  void nextMatrixCell() => controller.nextMatrixCell();

  @override
  void removeMatrixRow() => controller.removeMatrixRow();

  @override
  void removeMatrixColumn() => controller.removeMatrixColumn();

  @override
  void insertTemplate(String latex) =>
      insertTemplateFromLatex(controller, latex);

  @override
  void insertMatrix(String environment, {int rows = 2, int cols = 2}) =>
      controller.insertMatrix(environment, rows: rows, cols: cols);

  @override
  void insertSquare() => controller.insertSquare();

  @override
  void insertCalculatorFunction(String name, {required bool binary}) =>
      controller.insertCalculatorFunction(name, binary: binary);
}
