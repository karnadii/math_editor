import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';
import 'package:test/test.dart';

void main() {
  test('explicit degrees in compound arguments are converted exactly once', () {
    final adapter = MathExpressionsAdapter(angleMode: MathAngleMode.degrees);
    for (final latex in [
      r'\sin(30\degree+60\degree)',
      r'\sin(30+60^{\circ})',
      r'\sin(180\degree/2)',
      r'\sin(2*45\degree)',
      r'\sin(30\degree+\arcsin(0.5)+30)',
    ]) {
      final exported = MathExportConverter().convertDocument(
        LatexCodec.decode(latex),
      );
      check(exported.errors, because: latex).isEmpty;
      final result = adapter.build(exported.node!).evaluate();
      check((result - 1).abs(), because: latex).isLessThan(1e-12);
    }
  });
}
