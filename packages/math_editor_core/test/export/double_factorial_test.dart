import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

// Adjacent `!!` is the double factorial, while a grouped `(3!)!`
// keeps its grouping as a factorial of a factorial. The distinction has
// to be made here, while the postfix items are still adjacent; once both
// spellings became nested FactorialExpression nodes it would be lost.

MathExportResult _export(
  String latex, {
  MathExportOptions options = const MathExportOptions(),
}) {
  final document = LatexCodec.decode(latex);
  return MathExportConverter(
    options: options.copyWith(entryPoint: MathExportEntryPoint.expression),
  ).convertDocument(document);
}

MathExpression _expression(String latex) {
  final result = _export(latex);
  check(result.errors, because: latex).isEmpty;
  return result.node! as MathExpression;
}

T _as<T extends MathExportNode>(Object? node) {
  check(node).isA<T>();
  return node as T;
}

void main() {
  group('adjacent double factorial', () {
    test('`3!!` is a double factorial of 3, not a repeated factorial', () {
      final factorial = _as<DoubleFactorialExpression>(_expression('3!!'));
      check(_as<NumberExpression>(factorial.operand).value).equals(3);

      final variable = _as<DoubleFactorialExpression>(_expression('x!!'));
      check(_as<VariableExpression>(variable.operand).name).equals('x');
    });

    test('a grouped `(3!)!` stays a factorial of a factorial', () {
      final outer = _as<FactorialExpression>(_expression('(3!)!'));
      final inner = _as<FactorialExpression>(outer.operand);
      check(_as<NumberExpression>(inner.operand).value).equals(3);
    });

    test('a grouped `(3!!)!` applies factorial to the double factorial', () {
      final outer = _as<FactorialExpression>(_expression('(3!!)!'));
      final inner = _as<DoubleFactorialExpression>(outer.operand);
      check(_as<NumberExpression>(inner.operand).value).equals(3);
    });

    test('a single `!` is still a plain factorial', () {
      final factorial = _as<FactorialExpression>(_expression('3!'));
      check(_as<NumberExpression>(factorial.operand).value).equals(3);
    });

    test('the double factorial carries its own JSON form', () {
      final node = _expression('3!!');
      final json = MathExportJson.toJson(node);
      check(json as List<Object?>).deepEquals(<Object?>['DoubleFactorial', 3]);
      check(MathExportJson.fromJson(json).equalsIgnoringIds(node)).isTrue;

      final grouped = _expression('(3!)!');
      check(MathExportJson.toJson(grouped) as List<Object?>).deepEquals(
        <Object?>[
          'Factorial',
          <Object?>['Factorial', 3],
        ],
      );
    });

    test('a script after `!!` applies to the double factorial value', () {
      final power = _as<BinaryExpression>(_expression('3!!^2'));
      check(power.operator).equals(MathBinaryOperator.power);
      check(power.left).isA<DoubleFactorialExpression>();
      check(_as<NumberExpression>(power.right).value).equals(2);
    });

    test('a script between factorials breaks adjacency', () {
      // `3!^2!` applies the last `!` to `3!^2`; it is not `(3!!)^2`.
      final outer = _as<FactorialExpression>(_expression('3!^2!'));
      final power = _as<BinaryExpression>(outer.operand);
      check(power.operator).equals(MathBinaryOperator.power);
      check(power.left).isA<FactorialExpression>();
      check(_as<NumberExpression>(power.right).value).equals(2);
    });

    test('three adjacent `!!!` are an ambiguous export error', () {
      final result = _export('x!!!');
      check(result.node).isNull;
      check(result.errors).length.equals(1);
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.unsupportedConstruct);
      check(result.errors.single.message.contains('ambiguous')).isTrue;
      check(result.errors.single.nodeId).isNotNull();
    });
  });
}
