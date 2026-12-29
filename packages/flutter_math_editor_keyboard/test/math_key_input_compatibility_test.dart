/// Source-compatibility coverage for external `implements MathKeyboardInput`
/// sinks that do not opt into structural virtual-key methods.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/editor_internals.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        FractionNode,
        MathPosition,
        MathSelection,
        MatrixNode,
        RawLatexNode,
        TextNode;

/// Deliberately implements only the long-standing public sink contract.
final class _ImplementsOnlyInput extends MathKeyboardInput {
  _ImplementsOnlyInput(this.controller);

  @override
  final MathEditingController controller;

  @override
  void backspace() {}

  @override
  void beginCommand() {}

  @override
  void insertFraction() {}

  @override
  void insertLatex(String latex, {bool cancelBuffer = true}) {}

  @override
  void insertRadical() {}

  @override
  void insertScript({required bool superscript}) {}

  @override
  void insertSymbol(String symbol) {}

  @override
  void insertTextNode() {}

  @override
  void move(TraversalDirection direction, {bool extend = false}) {}

  @override
  void nextMatrixCell() {}

  @override
  void previousMatrixCell() {}

  @override
  void removeMatrixColumn() {}

  @override
  void removeMatrixRow() {}

  @override
  void submit() {}

  @override
  void tab() {}

  @override
  void typeCharacter(String character) {}
}

void main() {
  test('an implements-only sink compiles and receives preset fallbacks', () {
    final templateController = MathEditingController();
    final templateInput = _ImplementsOnlyInput(templateController);

    presetTemplate(r'\frac{a}{b}').onInput(templateInput);

    check(templateController.document.root.children.single).isA<FractionNode>();

    final matrixController = MathEditingController();
    final matrixInput = _ImplementsOnlyInput(matrixController);

    presetMatrix('pmatrix').onInput(matrixInput);

    check(matrixController.document.root.children.single).isA<MatrixNode>();
  });

  test('implements-only structural fallbacks ignore an active raw draft', () {
    void verify(void Function(MathKeyboardInput input) action) {
      const source = r'\mathbb{R}';
      final controller = MathEditingController(initialLatex: source);
      final raw = controller.document.root.children.single as RawLatexNode;
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      );
      final baseline = controller.value;
      final session = RawLatexEditSession.start(
        state: controller.value,
        nodeId: raw.id,
        ids: controller.ids,
      )!;
      check(
        ControllerHostBinding.of(controller)
            .beginTransientEdit(session.transientState),
      ).isTrue;
      final input = _ImplementsOnlyInput(controller);

      action(input);

      check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
      check(session.sourceIn(controller.value)).equals(source);
      check(controller.document.root.children.single).isA<TextNode>();
      check(ControllerHostBinding.of(controller).cancelTransientEdit()).isTrue;
      check(controller.value).equals(baseline);
    }

    verify((input) => presetTemplate(r'\frac{a}{b}').onInput(input));
    verify((input) => presetMatrix('pmatrix').onInput(input));
  });
}
