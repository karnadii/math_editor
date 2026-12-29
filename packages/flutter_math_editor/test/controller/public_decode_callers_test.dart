import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/input/text_input_bridge.dart';

const _crashingLatex = "y''+y=0";

void main() {
  group('public decode callers survive an unexpected decode error', () {
    test('latex= does not leak an unexpected error', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.latex = _crashingLatex;
      check(controller.document.root.isEmpty).isFalse;
    });

    test('insertLatex does not leak an unexpected error', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.insertLatex(_crashingLatex);
      check(controller.document.root.isEmpty).isFalse;
      check(
        controller.latex,
        because: 'the inserted content is still present',
      ).contains('y');
    });

    test('paste does not leak an unexpected error', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.paste(_crashingLatex);
      check(controller.document.root.isEmpty).isFalse;
    });

    test('bridge paste entry point does not leak an unexpected error', () {
      final controller = MathEditingController(initialLatex: 'x');
      final bridge = MathTextInputBridge(controller: controller);
      bridge.insertLatex(_crashingLatex);
      check(controller.document.root.isEmpty).isFalse;
    });

    test(
      'invalid LaTeX still reports LatexDecodeException from insertLatex',
      () {
        final controller = MathEditingController(initialLatex: 'x');
        check(() => controller.insertLatex(r'\frac{'))
            .throws<LatexDecodeException>();
      },
    );
  });
}
