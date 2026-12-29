import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';

void main() {
  final document = mathDocumentFromLatex(r'\sin x\cos x + \frac{a}{b}');
  final latex = LatexCodec.encode(document);
  final export = MathExportConverter().convertDocument(document);
  // ignore: avoid_print
  print('LaTeX: $latex');
  // ignore: avoid_print
  print('MathJSON: ${MathExportJson.toJson(export.node!)}');
}
