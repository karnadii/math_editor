import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:test/test.dart';

void main() {
  test('JSON nesting limit accepts the boundary and rejects deeper input', () {
    Object value = 1;
    for (var i = 0; i < 128; i++) {
      value = <Object>['Negate', value];
    }
    check(MathExportJson.fromJson(value)).isA<NegateExpression>();
    check(
      () => MathExportJson.fromJson(<Object>['Negate', value]),
    ).throws<FormatException>();
  });

  test('cyclic and very wide lists fail before decoding operands', () {
    final cycle = <Object>['Negate'];
    cycle.add(cycle);
    check(() => MathExportJson.fromJson(cycle)).throws<FormatException>();
    final vector = List<Object>.filled(100000, 1)..first = 'Vector';
    check(() => MathExportJson.fromJson(vector)).throws<FormatException>();
    check(MathExportJson.fromJson(42)).isA<NumberExpression>();
  });
}
