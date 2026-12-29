import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';

void main() {
  final document = mathDocumentFromLatex(
    r'\sin(30^{\circ}) + \cos(60^{\circ})',
  );
  final exported = MathExportConverter().convertDocument(document);
  final built = MathExpressionsAdapter(
    angleMode: MathAngleMode.degrees,
  ).build(exported.node!);
  final value = built.tryEvaluate().value;
  // ignore: avoid_print
  print('Value: $value');
}
