part of 'export_tree.dart';

const DeepCollectionEquality _deepEquality = DeepCollectionEquality();

int _listHash(List<Object?> values) => Object.hashAll(values);

/// The binary operations `math_expressions` models directly.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathBinaryOperator {
  const MathBinaryOperator._(this.name);

  /// `a + b`.
  static const MathBinaryOperator add = MathBinaryOperator._('add');

  /// `a - b`.
  static const MathBinaryOperator subtract = MathBinaryOperator._('subtract');

  /// `a · b`, including implicit multiplication.
  static const MathBinaryOperator multiply = MathBinaryOperator._('multiply');

  /// `a / b`.
  static const MathBinaryOperator divide = MathBinaryOperator._('divide');

  /// `a mod b`.
  static const MathBinaryOperator modulo = MathBinaryOperator._('modulo');

  /// `a ^ b`.
  static const MathBinaryOperator power = MathBinaryOperator._('power');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathBinaryOperator.$name';
}

/// The unary numeric functions with a direct `math_expressions` class.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathFunctionKind {
  const MathFunctionKind._(this.name);

  /// Every function this release exports.
  static const List<MathFunctionKind> values = <MathFunctionKind>[
    sin, cos, tan, asin, acos, atan, abs, ceil, floor, round, sgn, ln, //
    sec, csc, cot, sinh, cosh, tanh, coth, //
    asec, acsc, acot, asinh, acosh, atanh, acoth,
  ];

  /// Sine.
  static const MathFunctionKind sin = MathFunctionKind._('sin');

  /// Cosine.
  static const MathFunctionKind cos = MathFunctionKind._('cos');

  /// Tangent.
  static const MathFunctionKind tan = MathFunctionKind._('tan');

  /// Inverse sine.
  static const MathFunctionKind asin = MathFunctionKind._('asin');

  /// Inverse cosine.
  static const MathFunctionKind acos = MathFunctionKind._('acos');

  /// Inverse tangent.
  static const MathFunctionKind atan = MathFunctionKind._('atan');

  /// Absolute value.
  static const MathFunctionKind abs = MathFunctionKind._('abs');

  /// Ceiling.
  static const MathFunctionKind ceil = MathFunctionKind._('ceil');

  /// Floor.
  static const MathFunctionKind floor = MathFunctionKind._('floor');

  /// Round to the nearest integer, halfway cases away from zero.
  static const MathFunctionKind round = MathFunctionKind._('round');

  /// Sign.
  static const MathFunctionKind sgn = MathFunctionKind._('sgn');

  /// Natural logarithm.
  static const MathFunctionKind ln = MathFunctionKind._('ln');

  /// Secant; numeric, not a `math_expressions` class.
  static const MathFunctionKind sec = MathFunctionKind._('sec');

  /// Cosecant; numeric, not a `math_expressions` class.
  static const MathFunctionKind csc = MathFunctionKind._('csc');

  /// Cotangent; numeric, not a `math_expressions` class.
  static const MathFunctionKind cot = MathFunctionKind._('cot');

  /// Hyperbolic sine; numeric, not a `math_expressions` class.
  static const MathFunctionKind sinh = MathFunctionKind._('sinh');

  /// Hyperbolic cosine; numeric, not a `math_expressions` class.
  static const MathFunctionKind cosh = MathFunctionKind._('cosh');

  /// Hyperbolic tangent; numeric, not a `math_expressions` class.
  static const MathFunctionKind tanh = MathFunctionKind._('tanh');

  /// Hyperbolic cotangent; numeric, not a `math_expressions` class.
  static const MathFunctionKind coth = MathFunctionKind._('coth');

  /// Inverse secant, between 0 and π; numeric, not a `math_expressions` class.
  static const MathFunctionKind asec = MathFunctionKind._('asec');

  /// Inverse cosecant, between −π/2 and π/2; numeric, not a
  /// `math_expressions` class.
  static const MathFunctionKind acsc = MathFunctionKind._('acsc');

  /// Inverse cotangent, between 0 and π; numeric, not a `math_expressions`
  /// class.
  static const MathFunctionKind acot = MathFunctionKind._('acot');

  /// Inverse hyperbolic sine; numeric, not a `math_expressions` class.
  static const MathFunctionKind asinh = MathFunctionKind._('asinh');

  /// Inverse hyperbolic cosine; numeric, not a `math_expressions` class.
  static const MathFunctionKind acosh = MathFunctionKind._('acosh');

  /// Inverse hyperbolic tangent; numeric, not a `math_expressions` class.
  static const MathFunctionKind atanh = MathFunctionKind._('atanh');

  /// Inverse hyperbolic cotangent; numeric, not a `math_expressions` class.
  static const MathFunctionKind acoth = MathFunctionKind._('acoth');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathFunctionKind.$name';
}

/// A numeric literal such as `2`, `1.5` or `0.25`.
///
/// [source] preserves the digits as typed for hosts that want to show them;
/// the JSON form carries only [value].
@immutable
final class NumberExpression extends MathExpression {
  /// Creates a number with [value] and an optional [source] spelling.
  const NumberExpression(this.value, {this.source, super.nodeId});

  /// The numeric value.
  final num value;

  /// The source digits, e.g. `1.50`, when known.
  final String? source;

  @override
  Object? toJson() => value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NumberExpression &&
          other.value == value &&
          other.source == source &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(value, source, nodeId);

  @override
  String toString() => 'NumberExpression($value)';
}

/// A variable, Greek letter or named constant such as `x`, `alpha`, `pi`.
@immutable
final class VariableExpression extends MathExpression {
  /// Creates a variable with a stable [name].
  const VariableExpression(this.name, {super.nodeId});

  /// The host-facing name, without a leading backslash.
  final String name;

  @override
  Object? toJson() => name;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VariableExpression &&
          other.name == name &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(name, nodeId);

  @override
  String toString() => 'VariableExpression($name)';
}

/// Unary minus.
@immutable
final class NegateExpression extends MathExpression {
  /// Creates a negation of [operand].
  const NegateExpression(this.operand, {super.nodeId});

  /// The negated expression.
  final MathExpression operand;

  @override
  Object? toJson() => <Object?>['Negate', operand.toJson()];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NegateExpression &&
          other.operand == operand &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(operand, nodeId);

  @override
  String toString() => 'NegateExpression($operand)';
}

/// A binary arithmetic operation.
@immutable
final class BinaryExpression extends MathExpression {
  /// Creates [operator] applied to [left] and [right].
  const BinaryExpression(this.operator, this.left, this.right, {super.nodeId});

  /// The operation.
  final MathBinaryOperator operator;

  /// The left operand.
  final MathExpression left;

  /// The right operand.
  final MathExpression right;

  @override
  Object? toJson() => <Object?>[
    _operationName(operator.name),
    left.toJson(),
    right.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BinaryExpression &&
          other.operator == operator &&
          other.left == left &&
          other.right == right &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(operator, left, right, nodeId);

  @override
  String toString() => 'BinaryExpression($operator, $left, $right)';
}

/// Postfix factorial.
@immutable
final class FactorialExpression extends MathExpression {
  /// Creates a factorial of [operand].
  const FactorialExpression(this.operand, {super.nodeId});

  /// The operand.
  final MathExpression operand;

  @override
  Object? toJson() => <Object?>['Factorial', operand.toJson()];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FactorialExpression &&
          other.operand == operand &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(operand, nodeId);

  @override
  String toString() => 'FactorialExpression($operand)';
}

/// Postfix double factorial: `n!!` is `n * (n-2) * (n-4) * ...` down to
/// 1 or 2 by parity, so `3!!` is 3 and `0!!` is 1.
///
/// This is a distinct node from nested [FactorialExpression]: the
/// converter creates it only for two adjacent, unscripted postfix `!`
/// items, while a grouped `(3!)!` keeps the inner factorial inside the
/// group and exports as a factorial of a factorial. Three adjacent `!`
/// items (`!!!`) have no unambiguous grouping and are an export error.
@immutable
final class DoubleFactorialExpression extends MathExpression {
  /// Creates a double factorial of [operand].
  const DoubleFactorialExpression(this.operand, {super.nodeId});

  /// The operand.
  final MathExpression operand;

  @override
  Object? toJson() => <Object?>['DoubleFactorial', operand.toJson()];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DoubleFactorialExpression &&
          other.operand == operand &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(operand, nodeId);

  @override
  String toString() => 'DoubleFactorialExpression($operand)';
}

/// A unary named function such as `sin`, `abs`, `sec` or `sinh`.
@immutable
final class FunctionExpression extends MathExpression {
  /// Creates [function] applied to [argument].
  const FunctionExpression(this.function, this.argument, {super.nodeId});

  /// The function identity.
  final MathFunctionKind function;

  /// The single argument.
  final MathExpression argument;

  @override
  Object? toJson() => <Object?>[
    _operationName(function.name),
    argument.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FunctionExpression &&
          other.function == function &&
          other.argument == argument &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(function, argument, nodeId);

  @override
  String toString() => 'FunctionExpression($function, $argument)';
}

/// The exponential function `e^x` (`\exp`).
@immutable
final class ExponentialExpression extends MathExpression {
  /// Creates the exponential of [argument].
  const ExponentialExpression(this.argument, {super.nodeId});

  /// The exponent.
  final MathExpression argument;

  @override
  Object? toJson() => <Object?>['Exp', argument.toJson()];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExponentialExpression &&
          other.argument == argument &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(argument, nodeId);

  @override
  String toString() => 'ExponentialExpression($argument)';
}

/// A logarithm with an explicit base.
@immutable
final class LogExpression extends MathExpression {
  /// Creates `log_[base]([argument])`.
  const LogExpression({
    required this.base,
    required this.argument,
    super.nodeId,
  });

  /// The base.
  final MathExpression base;

  /// The argument.
  final MathExpression argument;

  @override
  Object? toJson() => <Object?>['Log', base.toJson(), argument.toJson()];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LogExpression &&
          other.base == base &&
          other.argument == argument &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(base, argument, nodeId);

  @override
  String toString() => 'LogExpression($base, $argument)';
}

/// A square or nth root.
///
/// A null [index] is a square root (`Sqrt` in `math_expressions`); a present
/// index is an nth root (`Root`).
@immutable
final class RootExpression extends MathExpression {
  /// Creates a root of [radicand], optionally with an [index].
  const RootExpression({required this.radicand, this.index, super.nodeId});

  /// The root index; null for a square root.
  final MathExpression? index;

  /// The radicand.
  final MathExpression radicand;

  @override
  Object? toJson() => index == null
      ? <Object?>['Sqrt', radicand.toJson()]
      : <Object?>['Root', index!.toJson(), radicand.toJson()];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RootExpression &&
          other.index == index &&
          other.radicand == radicand &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(index, radicand, nodeId);

  @override
  String toString() => 'RootExpression($index, $radicand)';
}

/// A bracketed list used as a vector expression.
@immutable
final class VectorExpression extends MathExpression {
  /// Creates a vector from [elements].
  VectorExpression(List<MathExpression> elements, {super.nodeId})
    : elements = List<MathExpression>.unmodifiable(elements);

  /// The elements.
  final List<MathExpression> elements;

  @override
  Object? toJson() => <Object?>[
    'Vector',
    for (final element in elements) element.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VectorExpression &&
          other.nodeId == nodeId &&
          _deepEquality.equals(other.elements, elements);

  @override
  int get hashCode => Object.hash(nodeId, _listHash(elements));

  @override
  String toString() => 'VectorExpression($elements)';
}

/// A parenthesized comma list (a point).
@immutable
final class PointExpression extends MathExpression {
  /// Creates a point from [coordinates].
  PointExpression(List<MathExpression> coordinates, {super.nodeId})
    : coordinates = List<MathExpression>.unmodifiable(coordinates);

  /// The coordinates.
  final List<MathExpression> coordinates;

  @override
  Object? toJson() => <Object?>[
    'PointExpression',
    for (final coordinate in coordinates) coordinate.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PointExpression &&
          other.nodeId == nodeId &&
          _deepEquality.equals(other.coordinates, coordinates);

  @override
  int get hashCode => Object.hash(nodeId, _listHash(coordinates));

  @override
  String toString() => 'PointExpression($coordinates)';
}

/// A subscripted value such as `x_i`.
///
/// This is a CAS-only node: `math_expressions` has no indexed variable.
@immutable
final class SubscriptExpression extends MathExpression {
  /// Creates a subscript of [base] with [index].
  const SubscriptExpression(this.base, this.index, {super.nodeId});

  /// The subscripted base.
  final MathExpression base;

  /// The index.
  final MathExpression index;

  @override
  Object? toJson() => <Object?>['Subscript', base.toJson(), index.toJson()];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SubscriptExpression &&
          other.base == base &&
          other.index == index &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(base, index, nodeId);

  @override
  String toString() => 'SubscriptExpression($base, $index)';
}

/// A sum with a bound variable and optional bounds.
///
/// CAS-only: `math_expressions` has no summation node.
@immutable
final class SumExpression extends MathExpression {
  /// Creates a sum of [body] over [variable].
  const SumExpression({
    required this.variable,
    required this.body,
    this.lower,
    this.upper,
    super.nodeId,
  });

  /// The bound variable name.
  final String variable;

  /// The summed expression.
  final MathExpression body;

  /// The optional lower bound.
  final MathExpression? lower;

  /// The optional upper bound.
  final MathExpression? upper;

  @override
  Object? toJson() => <Object?>[
    'Sum',
    body.toJson(),
    variable,
    lower?.toJson(),
    upper?.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SumExpression &&
          other.variable == variable &&
          other.body == body &&
          other.lower == lower &&
          other.upper == upper &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(variable, body, lower, upper, nodeId);

  @override
  String toString() => 'SumExpression($variable, $body)';
}

/// A product with a bound variable and optional bounds.
///
/// CAS-only: `math_expressions` has no product node.
@immutable
final class ProductExpression extends MathExpression {
  /// Creates a product of [body] over [variable].
  const ProductExpression({
    required this.variable,
    required this.body,
    this.lower,
    this.upper,
    super.nodeId,
  });

  /// The bound variable name.
  final String variable;

  /// The multiplied expression.
  final MathExpression body;

  /// The optional lower bound.
  final MathExpression? lower;

  /// The optional upper bound.
  final MathExpression? upper;

  @override
  Object? toJson() => <Object?>[
    'Product',
    body.toJson(),
    variable,
    lower?.toJson(),
    upper?.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProductExpression &&
          other.variable == variable &&
          other.body == body &&
          other.lower == lower &&
          other.upper == upper &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(variable, body, lower, upper, nodeId);

  @override
  String toString() => 'ProductExpression($variable, $body)';
}

/// A definite or indefinite integral.
///
/// CAS-only: `math_expressions` has no integral node. [variable] is set when a
/// trailing `d` + variable differential was present.
@immutable
final class IntegralExpression extends MathExpression {
  /// Creates an integral of [body].
  const IntegralExpression({
    required this.body,
    this.variable,
    this.lower,
    this.upper,
    super.nodeId,
  });

  /// The integrand.
  final MathExpression body;

  /// The integration variable, when written as a differential.
  final String? variable;

  /// The optional lower bound.
  final MathExpression? lower;

  /// The optional upper bound.
  final MathExpression? upper;

  @override
  Object? toJson() => <Object?>[
    'Integral',
    body.toJson(),
    variable,
    lower?.toJson(),
    upper?.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IntegralExpression &&
          other.body == body &&
          other.variable == variable &&
          other.lower == lower &&
          other.upper == upper &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(body, variable, lower, upper, nodeId);

  @override
  String toString() => 'IntegralExpression($variable, $body)';
}

/// A limit.
///
/// The side from which a limit approaches its target.
enum MathLimitDirection {
  /// No side was written.
  both,

  /// `0^-`.
  left,

  /// `0^+`.
  right,
}

/// CAS-only: `math_expressions` has no limit node.
@immutable
final class LimitExpression extends MathExpression {
  /// Creates a limit of [body] as [variable] approaches [target].
  const LimitExpression({
    required this.variable,
    required this.target,
    required this.body,
    this.direction = MathLimitDirection.both,
    super.nodeId,
  });

  /// The variable.
  final String variable;

  /// The target value.
  final MathExpression target;

  /// The limited expression.
  final MathExpression body;

  /// The approach side, or [MathLimitDirection.both] when none was written.
  final MathLimitDirection direction;

  @override
  Object? toJson() => <Object?>[
    'Limit',
    body.toJson(),
    variable,
    target.toJson(),
    direction.name,
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LimitExpression &&
          other.variable == variable &&
          other.target == target &&
          other.body == body &&
          other.direction == direction &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(variable, target, body, direction, nodeId);

  @override
  String toString() =>
      'LimitExpression($variable, $target, $body, ${direction.name})';
}

/// A first-order derivative.
///
/// The editor AST has no derivative node; this tree node exists for CAS
/// bridges. The converter produces it only from the exact `\frac{d}{dx}` prefix
/// shape with a following body.
@immutable
final class DerivativeExpression extends MathExpression {
  /// Creates the derivative of [body] with respect to [variable].
  const DerivativeExpression({
    required this.variable,
    required this.body,
    super.nodeId,
  });

  /// The differentiation variable.
  final String variable;

  /// The differentiated expression.
  final MathExpression body;

  @override
  Object? toJson() => <Object?>['Derivative', body.toJson(), variable];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DerivativeExpression &&
          other.variable == variable &&
          other.body == body &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(variable, body, nodeId);

  @override
  String toString() => 'DerivativeExpression($variable, $body)';
}

/// A call to a host-defined function.
///
/// The adapter builds an `AlgorithmicFunction` only when the host supplies a
/// handler for [name]; otherwise it reports the node.
@immutable
final class HostFunctionExpression extends MathExpression {
  /// Creates a call to [name] with [arguments].
  HostFunctionExpression(
    this.name,
    List<MathExpression> arguments, {
    super.nodeId,
  }) : arguments = List<MathExpression>.unmodifiable(arguments);

  /// The function name, without a leading backslash.
  final String name;

  /// The arguments.
  final List<MathExpression> arguments;

  @override
  Object? toJson() => <Object?>[
    'Call',
    name,
    for (final argument in arguments) argument.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HostFunctionExpression &&
          other.name == name &&
          other.nodeId == nodeId &&
          _deepEquality.equals(other.arguments, arguments);

  @override
  int get hashCode => Object.hash(name, nodeId, _listHash(arguments));

  @override
  String toString() => 'HostFunctionExpression($name, $arguments)';
}
