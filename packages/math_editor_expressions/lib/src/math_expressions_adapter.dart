import 'dart:math' as math;

import 'package:math_editor_core/export.dart';
import 'package:math_expressions/math_expressions.dart' as mx;

/// The angle unit a [MathExpressionsAdapter] uses for circular trig.
///
/// [radians] is the default and preserves the original behaviour:
/// `sin`/`cos`/`tan`/`sec`/`csc`/`cot` take radians and
/// `asin`/`acos`/`atan`/`asec`/`acsc`/`acot` return radians. [degrees]
/// interprets those arguments as degrees and reports inverse results in
/// degrees.
/// Hyperbolic functions are unitless and never change in either mode.
///
/// An argument that already carries an explicit degree (`90\degree` or
/// `90^{\circ}`, which the converter exports as a multiplication by the
/// `degree` variable) uses the selected unit before arithmetic, so compound
/// arguments such as `30° + 60°` are converted exactly once.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
final class MathAngleMode {
  const MathAngleMode._(this.name);

  /// Circular trig arguments and inverse results are radians.
  static const MathAngleMode radians = MathAngleMode._('radians');

  /// Circular trig arguments are degrees; inverse results are degrees.
  static const MathAngleMode degrees = MathAngleMode._('degrees');

  /// Every mode of this release. The list can grow.
  static const List<MathAngleMode> values = <MathAngleMode>[radians, degrees];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathAngleMode.$name';
}

/// Builds `math_expressions` objects from the neutral export tree.
///
/// The adapter never parses a string. It walks [MathExportNode] values, builds
/// the matching `math_expressions` object, and records the neutral `nodeId` of
/// every built expression so a host can mark the exact node.
final class MathExpressionsAdapter {
  /// Creates an adapter.
  ///
  /// [hostFunctions] supplies numeric handlers for `HostFunctionExpression`
  /// names. [constants] maps variable names to numeric values; the defaults
  /// cover the calculator constants (`pi`, `e`, `degree`, `infinity`). Pass an
  /// empty map to keep those names as ordinary variables. [angleMode]
  /// selects radians (the default) or degrees for circular trig; see
  /// [MathAngleMode].
  MathExpressionsAdapter({
    Map<String, double Function(List<double>)> hostFunctions = const {},
    Map<String, num> constants = const <String, num>{
      'pi': math.pi,
      'e': math.e,
      'degree': math.pi / 180,
      'infinity': double.infinity,
    },
    this.angleMode = MathAngleMode.radians,
  }) : hostFunctions = Map.unmodifiable(hostFunctions),
       constants = Map.unmodifiable(constants);

  /// Host-provided numeric handlers, keyed by function name.
  final Map<String, double Function(List<double>)> hostFunctions;

  /// Numeric values for named constants.
  final Map<String, num> constants;

  /// The angle unit for circular trig. Defaults to
  /// [MathAngleMode.radians], which preserves the original behaviour.
  final MathAngleMode angleMode;

  /// Builds [node].
  MathExpressionsResult build(MathExportNode node) {
    final conversion = _AdapterConversion(this);
    final expression = conversion.buildNode(node);
    return MathExpressionsResult(
      expression: expression,
      nodeIds: conversion.nodeIds,
      errors: conversion.errors,
    );
  }
}

/// Why an adapter build failed.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
final class MathExpressionsErrorCode {
  const MathExpressionsErrorCode._(this.name);

  /// A relation, function definition or piecewise statement is not an
  /// `Expression`.
  static const MathExpressionsErrorCode unsupportedStatement =
      MathExpressionsErrorCode._('unsupportedStatement');

  /// A CAS-only node (sum, product, integral, limit, derivative or subscript).
  static const MathExpressionsErrorCode needsCas = MathExpressionsErrorCode._(
    'needsCas',
  );

  /// A `HostFunctionExpression` has no handler in [MathExpressionsAdapter].
  static const MathExpressionsErrorCode unknownHostFunction =
      MathExpressionsErrorCode._('unknownHostFunction');

  /// A node the adapter does not know how to build.
  static const MathExpressionsErrorCode unsupportedExpression =
      MathExpressionsErrorCode._('unsupportedExpression');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathExpressionsErrorCode.$name';
}

/// A positioned adapter failure.
final class MathExpressionsError {
  /// Creates an error for [nodeId].
  const MathExpressionsError({
    required this.code,
    required this.message,
    this.nodeId,
  });

  /// The failure category.
  final MathExpressionsErrorCode code;

  /// A human-readable description.
  final String message;

  /// The neutral tree node that caused the failure.
  final String? nodeId;

  @override
  String toString() => 'MathExpressionsError($code, node: $nodeId, $message)';
}

/// The result of [MathExpressionsAdapter.build].
final class MathExpressionsResult {
  /// Creates a result.
  MathExpressionsResult({
    this.expression,
    Map<mx.Expression, String> nodeIds = const <mx.Expression, String>{},
    List<MathExpressionsError> errors = const <MathExpressionsError>[],
  }) : nodeIds = Map<mx.Expression, String>.unmodifiable(nodeIds),
       errors = List<MathExpressionsError>.unmodifiable(errors);

  /// The built expression, or null when [errors] is not empty.
  final mx.Expression? expression;

  /// Identity map from each built expression to its neutral `nodeId`.
  final Map<mx.Expression, String> nodeIds;

  /// The collected failures.
  final List<MathExpressionsError> errors;

  /// Whether a value was built with no errors.
  bool get isSuccess => errors.isEmpty && expression != null;

  /// Every variable name referenced by the built expression.
  ///
  /// Constants substituted by the adapter (by default `pi`, `e`, `degree` and
  /// `infinity`) become numeric values, so they never appear here. The set is
  /// unmodifiable and keeps document order.
  Set<String> get variables {
    final built = expression;
    if (built == null) return const <String>{};
    return Set<String>.unmodifiable(mx.VariableCollector().evaluate(built));
  }

  /// The neutral node ids of every occurrence of the variable [name].
  ///
  /// The ids are returned in document order so a host can mark every
  /// occurrence, not just the first. The list is empty when [name] does not
  /// appear or when the tree was decoded from JSON (which drops node ids).
  List<String> nodeIdsForVariable(String name) {
    final ids = <String>[];
    for (final entry in nodeIds.entries) {
      final expression = entry.key;
      if (expression is mx.Variable && expression.name == name) {
        ids.add(entry.value);
      }
    }
    return List<String>.unmodifiable(ids);
  }

  /// The neutral node id of the first built variable named [name], if any.
  ///
  /// Hosts that only need one position should prefer
  /// [nodeIdsForVariable], which reports every occurrence.
  String? nodeIdForVariable(String name) {
    final ids = nodeIdsForVariable(name);
    return ids.isEmpty ? null : ids.first;
  }

  /// The names in [variables] that are missing from [boundNames].
  ///
  /// The returned set is unmodifiable and keeps the document order of
  /// [variables].
  Set<String> unboundVariables(Set<String> boundNames) {
    final unbound = <String>{};
    for (final name in variables) {
      if (!boundNames.contains(name)) unbound.add(name);
    }
    return Set<String>.unmodifiable(unbound);
  }

  /// Evaluates the built expression without throwing.
  ///
  /// [variables] binds variable names to values. The result carries either the
  /// finite scalar [MathExpressionsEvaluation.value] or typed
  /// [MathExpressionsEvaluation.errors] with every offending `nodeId`.
  ///
  /// Evaluation is a single scalar pass that validates every operation before
  /// a parent can hide an invalid intermediate (division by zero, a logarithm
  /// of a non-positive value, a fractional or huge factorial, a trig pole and
  /// so on). Host callbacks therefore run exactly once per occurrence, and a
  /// failure names the nearest attributable neutral node instead of only the
  /// final scalar. Adjacent postfix factorials are the double factorial
  /// (`3!!` is 3), while a grouped `(3!)!` applies the factorial twice
  /// (720).
  ///
  /// Build errors are reported as
  /// [MathExpressionsEvaluationErrorCode.conversionFailed]. An unbound
  /// variable is reported before evaluation runs, so the host never has to
  /// parse `math_expressions` exception messages. Exceptions and non-finite
  /// scalars become [MathExpressionsEvaluationErrorCode.evaluationFailed].
  MathExpressionsEvaluation tryEvaluate({
    Map<String, num> variables = const <String, num>{},
  }) {
    final built = expression;
    if (errors.isNotEmpty || built == null) {
      if (errors.isEmpty) {
        return MathExpressionsEvaluation._(
          errors: <MathExpressionsEvaluationError>[
            MathExpressionsEvaluationError(
              code: MathExpressionsEvaluationErrorCode.noExpression,
              message: 'No expression was built',
            ),
          ],
        );
      }
      return MathExpressionsEvaluation._(
        errors: <MathExpressionsEvaluationError>[
          for (final error in errors)
            MathExpressionsEvaluationError(
              code: MathExpressionsEvaluationErrorCode.conversionFailed,
              message: error.message,
              nodeIds: <String>[if (error.nodeId != null) error.nodeId!],
            ),
        ],
      );
    }

    final unbound = unboundVariables(variables.keys.toSet());
    if (unbound.isNotEmpty) {
      return MathExpressionsEvaluation._(
        errors: <MathExpressionsEvaluationError>[
          for (final name in unbound)
            MathExpressionsEvaluationError(
              code: MathExpressionsEvaluationErrorCode.unboundVariable,
              message: 'Variable not bound: $name',
              nodeIds: nodeIdsForVariable(name),
            ),
        ],
      );
    }

    try {
      final scalar = _ScalarEvaluator(
        variables: _scalarBindings(variables),
        nodeIds: nodeIds,
      ).evaluate(built);
      if (!scalar.isFinite) {
        return _evaluationFailure(
          'Evaluation produced a non-finite value',
          nodeIds: _rootNodeIds(built),
        );
      }
      return MathExpressionsEvaluation._(value: scalar);
    } on _ScalarEvaluationError catch (error) {
      return _evaluationFailure(
        error.message,
        nodeIds: error.nodeIds.isEmpty ? _rootNodeIds(built) : error.nodeIds,
      );
    } on Object catch (error) {
      return _evaluationFailure(
        'Evaluation failed: $error',
        nodeIds: _rootNodeIds(built),
      );
    }
  }

  static Map<String, double> _scalarBindings(Map<String, num> variables) {
    return <String, double>{
      for (final entry in variables.entries) entry.key: entry.value.toDouble(),
    };
  }

  List<String> _rootNodeIds(mx.Expression expression) {
    final unwrapped = _unwrapBound(expression);
    final id = nodeIds[unwrapped];
    return id == null ? const <String>[] : <String>[id];
  }

  static mx.Expression _unwrapBound(mx.Expression expression) {
    var current = expression;
    while (current is mx.BoundVariable && current.value is mx.Expression) {
      current = current.value as mx.Expression;
    }
    return current;
  }

  /// Evaluates the built expression in the real domain.
  ///
  /// [variables] binds extra variable names. Throws [StateError] when there is
  /// no expression (for example after a build error), when the expression uses
  /// a name that is neither a constant nor bound in [variables], when a
  /// point/list vector is not a scalar real value, or when any operation is
  /// outside its real domain (division by zero, a fractional or overflowing
  /// factorial, a trig pole, and so on). A host callback exception propagates
  /// unchanged. Prefer [tryEvaluate] in hosts that must not throw.
  num evaluate({Map<String, num> variables = const <String, num>{}}) {
    final built = expression;
    if (built == null) {
      throw StateError(
        'Cannot evaluate an adapter result without an expression',
      );
    }
    try {
      return _ScalarEvaluator(
        variables: _scalarBindings(variables),
        nodeIds: nodeIds,
      ).evaluate(built);
    } on _ScalarEvaluationError catch (error, stackTrace) {
      final cause = error.cause;
      if (cause != null) Error.throwWithStackTrace(cause, stackTrace);
      throw StateError(error.message);
    }
  }

  static MathExpressionsEvaluation _evaluationFailure(
    String message, {
    List<String> nodeIds = const <String>[],
  }) {
    return MathExpressionsEvaluation._(
      errors: <MathExpressionsEvaluationError>[
        MathExpressionsEvaluationError(
          code: MathExpressionsEvaluationErrorCode.evaluationFailed,
          message: message,
          nodeIds: nodeIds,
        ),
      ],
    );
  }
}

/// Why [MathExpressionsResult.tryEvaluate] failed.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
final class MathExpressionsEvaluationErrorCode {
  const MathExpressionsEvaluationErrorCode._(this.name);

  /// The adapter build failed; [MathExpressionsResult.errors] has details.
  static const MathExpressionsEvaluationErrorCode conversionFailed =
      MathExpressionsEvaluationErrorCode._('conversionFailed');

  /// No expression was built and no build error was reported.
  static const MathExpressionsEvaluationErrorCode noExpression =
      MathExpressionsEvaluationErrorCode._('noExpression');

  /// A referenced variable has no binding.
  static const MathExpressionsEvaluationErrorCode unboundVariable =
      MathExpressionsEvaluationErrorCode._('unboundVariable');

  /// Evaluation threw or produced a non-finite/non-scalar value.
  static const MathExpressionsEvaluationErrorCode evaluationFailed =
      MathExpressionsEvaluationErrorCode._('evaluationFailed');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathExpressionsEvaluationErrorCode.$name';
}

/// A positioned evaluation failure.
final class MathExpressionsEvaluationError {
  /// Creates an error pointing at every neutral node in [nodeIds].
  MathExpressionsEvaluationError({
    required this.code,
    required this.message,
    Iterable<String> nodeIds = const <String>[],
  }) : nodeIds = List<String>.unmodifiable(nodeIds);

  /// The failure category.
  final MathExpressionsEvaluationErrorCode code;

  /// A human-readable description.
  final String message;

  /// Every neutral tree node that caused the failure, in document order.
  final List<String> nodeIds;

  @override
  String toString() =>
      'MathExpressionsEvaluationError($code, nodes: $nodeIds, $message)';
}

/// The typed outcome of [MathExpressionsResult.tryEvaluate].
final class MathExpressionsEvaluation {
  MathExpressionsEvaluation._({
    this.value,
    List<MathExpressionsEvaluationError> errors =
        const <MathExpressionsEvaluationError>[],
  }) : errors = List<MathExpressionsEvaluationError>.unmodifiable(errors);

  /// The finite scalar value on success, or null when [isSuccess] is false.
  final double? value;

  /// The collected failures.
  final List<MathExpressionsEvaluationError> errors;

  /// Whether evaluation produced a finite scalar value with no errors.
  bool get isSuccess => errors.isEmpty && value != null;

  /// Every neutral node id named by [errors], in first-seen order.
  Set<String> get errorNodeIds {
    final ids = <String>{};
    for (final error in errors) {
      ids.addAll(error.nodeIds);
    }
    return Set<String>.unmodifiable(ids);
  }
}

final class _AdapterConversion {
  _AdapterConversion(this.adapter);

  final MathExpressionsAdapter adapter;
  final Map<mx.Expression, String> nodeIds = <mx.Expression, String>{};
  final List<MathExpressionsError> errors = <MathExpressionsError>[];

  mx.Expression? buildNode(MathExportNode node) {
    if (node is ExpressionStatement) return buildExpression(node.expression);
    if (node is MathExpression) return buildExpression(node);
    if (node is PointStatement) {
      final coordinates = buildAll(node.coordinates);
      if (coordinates == null) return null;
      final vector = mx.Vector(coordinates);
      _record(node, vector);
      return vector;
    }
    if (node is ListStatement) {
      final elements = buildAll(node.elements);
      if (elements == null) return null;
      final vector = mx.Vector(elements);
      _record(node, vector);
      return vector;
    }
    _error(
      MathExpressionsErrorCode.unsupportedStatement,
      '${node.runtimeType} is not a math_expressions expression',
      node.nodeId,
    );
    return null;
  }

  mx.Expression? buildExpression(
    MathExpression node, {
    bool degreeArgument = false,
  }) {
    final expression = _build(node, degreeArgument: degreeArgument);
    if (expression != null) _record(node, expression);
    return expression;
  }

  void _record(MathExportNode node, mx.Expression expression) {
    final nodeId = node.nodeId;
    if (nodeId != null) nodeIds[expression] = nodeId;
  }

  /// Builds every child, collecting all failures instead of stopping at the
  /// first one.
  List<mx.Expression>? buildAll(List<MathExpression> nodes) {
    final expressions = <mx.Expression>[];
    var complete = true;
    for (final node in nodes) {
      final expression = buildExpression(node);
      if (expression == null) {
        complete = false;
        continue;
      }
      expressions.add(expression);
    }
    return complete ? expressions : null;
  }

  mx.Expression? _build(MathExpression node, {required bool degreeArgument}) {
    switch (node) {
      case NumberExpression():
        return mx.Number(node.value);
      case VariableExpression():
        final constant = adapter.constants[node.name];
        // Within a DEG argument the degree unit already has magnitude 1.
        // Resolve it before arithmetic so 30° + 60° and 180° / 2 work too.
        // Other functions build their own arguments in their native unit.
        if (degreeArgument &&
            node.name == 'degree' &&
            constant == math.pi / 180) {
          return mx.Number(1);
        }
        return constant == null ? mx.Variable(node.name) : mx.Number(constant);
      case NegateExpression():
        final operand = buildExpression(
          node.operand,
          degreeArgument: degreeArgument,
        );
        if (operand == null) return null;
        return mx.UnaryMinus(operand);
      case BinaryExpression():
        // Build both operands so a failed side never hides an error on the
        // other side.
        final left = buildExpression(node.left, degreeArgument: degreeArgument);
        final right = buildExpression(
          node.right,
          degreeArgument: degreeArgument,
        );
        if (left == null || right == null) return null;
        return switch (node.operator) {
          MathBinaryOperator.add => mx.Plus(left, right),
          MathBinaryOperator.subtract => mx.Minus(left, right),
          MathBinaryOperator.multiply => mx.Times(left, right),
          MathBinaryOperator.divide => mx.Divide(left, right),
          MathBinaryOperator.modulo => mx.Modulo(left, right),
          MathBinaryOperator.power => mx.Power(left, right),
          _ => _unsupported(node, 'The operator ${node.operator.name}'),
        };
      case FactorialExpression():
        final operand = buildExpression(node.operand);
        if (operand == null) return null;
        return mx.Factorial(operand);
      case DoubleFactorialExpression():
        final operand = buildExpression(node.operand);
        if (operand == null) return null;
        // `math_expressions` has no double factorial class, so the node
        // builds an algorithmic function whose handler enforces the same
        // domain rules as scalar factorial evaluation.
        return mx.AlgorithmicFunction('doubleFactorial', <mx.Expression>[
          operand,
        ], _doubleFactorial);
      case FunctionExpression():
        final preservesDegreeUnit = switch (node.function) {
          MathFunctionKind.abs ||
          MathFunctionKind.floor ||
          MathFunctionKind.ceil ||
          MathFunctionKind.round => true,
          _ => false,
        };
        final argument = buildExpression(
          node.argument,
          degreeArgument:
              (degreeArgument && preservesDegreeUnit) ||
              (adapter.angleMode == MathAngleMode.degrees &&
                  _isCircularTrig(node.function)),
        );
        if (argument == null) return null;
        final function = _function(node.function, argument);
        return function ??
            _unsupported(node, 'The function ${node.function.name}');
      case ExponentialExpression():
        final argument = buildExpression(node.argument);
        if (argument == null) return null;
        return mx.Exponential(argument);
      case LogExpression():
        final base = buildExpression(node.base);
        final argument = buildExpression(node.argument);
        if (base == null || argument == null) return null;
        return mx.Log(base, argument);
      case RootExpression():
        final radicand = buildExpression(
          node.radicand,
          degreeArgument: degreeArgument,
        );
        final indexNode = node.index;
        final index = indexNode == null ? null : buildExpression(indexNode);
        if (radicand == null || (indexNode != null && index == null)) {
          return null;
        }
        return index == null ? mx.Sqrt(radicand) : mx.Root(index, radicand);
      case VectorExpression():
        final elements = buildAll(node.elements);
        if (elements == null) return null;
        return mx.Vector(elements);
      case PointExpression():
        final coordinates = buildAll(node.coordinates);
        if (coordinates == null) return null;
        return mx.Vector(coordinates);
      case HostFunctionExpression():
        final handler = adapter.hostFunctions[node.name];
        if (handler == null) {
          _error(
            MathExpressionsErrorCode.unknownHostFunction,
            'No handler for host function "${node.name}"',
            node.nodeId,
          );
          return null;
        }
        final arguments = buildAll(node.arguments);
        if (arguments == null) return null;
        return mx.AlgorithmicFunction(node.name, arguments, handler);
      case SubscriptExpression():
        return _needsCas(node, 'An indexed variable');
      case SumExpression():
        return _needsCas(node, 'A sum');
      case ProductExpression():
        return _needsCas(node, 'A product');
      case IntegralExpression():
        return _needsCas(node, 'An integral');
      case LimitExpression():
        return _needsCas(node, 'A limit');
      case DerivativeExpression():
        return _needsCas(node, 'A derivative');
      default:
        // An expression this adapter does not know yet.
        return _unsupported(node, 'This expression');
    }
  }

  mx.Expression? _unsupported(MathExpression node, String what) {
    _error(
      MathExpressionsErrorCode.unsupportedExpression,
      '$what is not supported by math_expressions',
      node.nodeId,
    );
    return null;
  }

  mx.Expression? _needsCas(MathExpression node, String what) {
    _error(
      MathExpressionsErrorCode.needsCas,
      '$what needs a CAS bridge',
      node.nodeId,
    );
    return null;
  }

  mx.Expression? _function(MathFunctionKind function, mx.Expression argument) {
    var effectiveArgument = argument;
    final degrees = adapter.angleMode == MathAngleMode.degrees;
    if (degrees && _isCircularTrig(function)) {
      effectiveArgument = _degreesToRadians(argument);
    }
    mx.Expression? result = switch (function) {
      MathFunctionKind.sin => mx.Sin(effectiveArgument),
      MathFunctionKind.cos => mx.Cos(effectiveArgument),
      MathFunctionKind.tan => mx.Tan(effectiveArgument),
      MathFunctionKind.asin => mx.Asin(effectiveArgument),
      MathFunctionKind.acos => mx.Acos(effectiveArgument),
      MathFunctionKind.atan => mx.Atan(effectiveArgument),
      MathFunctionKind.abs => mx.Abs(effectiveArgument),
      MathFunctionKind.ceil => mx.Ceil(effectiveArgument),
      MathFunctionKind.floor => mx.Floor(effectiveArgument),
      MathFunctionKind.round => mx.AlgorithmicFunction(
        'round',
        <mx.Expression>[effectiveArgument],
        // Dart rounds halfway cases away from zero, matching the calculator.
        (args) => args.single.roundToDouble(),
      ),
      MathFunctionKind.sgn => mx.Sgn(effectiveArgument),
      MathFunctionKind.ln => mx.Ln(effectiveArgument),
      MathFunctionKind.sec => mx.AlgorithmicFunction(
        'sec',
        <mx.Expression>[effectiveArgument],
        (args) {
          final value = args.single;
          if (_isOddPiOver2Multiple(value)) {
            throw _ScalarEvaluationError(
              'sec is undefined at odd multiples of pi/2',
            );
          }
          return 1 / math.cos(value);
        },
      ),
      MathFunctionKind.csc => mx.AlgorithmicFunction(
        'csc',
        <mx.Expression>[effectiveArgument],
        (args) {
          final value = args.single;
          if (_isPiMultiple(value)) {
            throw _ScalarEvaluationError('csc is undefined at multiples of pi');
          }
          return 1 / math.sin(value);
        },
      ),
      MathFunctionKind.cot => mx.AlgorithmicFunction(
        'cot',
        <mx.Expression>[effectiveArgument],
        (args) {
          final value = args.single;
          if (_isPiMultiple(value)) {
            throw _ScalarEvaluationError('cot is undefined at multiples of pi');
          }
          return math.cos(value) / math.sin(value);
        },
      ),
      MathFunctionKind.sinh => mx.AlgorithmicFunction('sinh', <mx.Expression>[
        effectiveArgument,
      ], (args) => _sinh(args.single)),
      MathFunctionKind.cosh => mx.AlgorithmicFunction('cosh', <mx.Expression>[
        effectiveArgument,
      ], (args) => _cosh(args.single)),
      MathFunctionKind.tanh => mx.AlgorithmicFunction('tanh', <mx.Expression>[
        effectiveArgument,
      ], (args) => _tanh(args.single)),
      MathFunctionKind.coth => mx.AlgorithmicFunction('coth', <mx.Expression>[
        effectiveArgument,
      ], (args) => _coth(args.single)),
      MathFunctionKind.asec => mx.AlgorithmicFunction('asec', <mx.Expression>[
        effectiveArgument,
      ], (args) => math.acos(1 / _outsideUnit('arcsec', args.single))),
      MathFunctionKind.acsc => mx.AlgorithmicFunction('acsc', <mx.Expression>[
        effectiveArgument,
      ], (args) => math.asin(1 / _outsideUnit('arccsc', args.single))),
      // Between 0 and pi: that branch is continuous, and the usual one in
      // calculus.
      MathFunctionKind.acot => mx.AlgorithmicFunction('acot', <mx.Expression>[
        effectiveArgument,
      ], (args) => math.atan2(1, args.single)),
      MathFunctionKind.asinh => mx.AlgorithmicFunction('asinh', <mx.Expression>[
        effectiveArgument,
      ], (args) => _asinh(args.single)),
      MathFunctionKind.acosh => mx.AlgorithmicFunction('acosh', <mx.Expression>[
        effectiveArgument,
      ], (args) => _acosh(args.single)),
      MathFunctionKind.atanh => mx.AlgorithmicFunction('atanh', <mx.Expression>[
        effectiveArgument,
      ], (args) => _atanh(args.single)),
      MathFunctionKind.acoth => mx.AlgorithmicFunction('acoth', <mx.Expression>[
        effectiveArgument,
      ], (args) => _acoth(args.single)),
      _ => null,
    };
    if (result == null) return null;
    if (degrees && _isInverseTrig(function)) {
      result = _radiansToDegrees(result);
    }
    return result;
  }

  static bool _isCircularTrig(MathFunctionKind function) => switch (function) {
    MathFunctionKind.sin ||
    MathFunctionKind.cos ||
    MathFunctionKind.tan ||
    MathFunctionKind.sec ||
    MathFunctionKind.csc ||
    MathFunctionKind.cot => true,
    _ => false,
  };

  static bool _isInverseTrig(MathFunctionKind function) => switch (function) {
    MathFunctionKind.asin ||
    MathFunctionKind.acos ||
    MathFunctionKind.atan ||
    MathFunctionKind.asec ||
    MathFunctionKind.acsc ||
    MathFunctionKind.acot => true,
    _ => false,
  };

  static mx.Expression _degreesToRadians(mx.Expression value) =>
      mx.Times(mx.Divide(value, mx.Number(180)), mx.Number(math.pi));

  static mx.Expression _radiansToDegrees(mx.Expression value) =>
      mx.Times(mx.Divide(value, mx.Number(math.pi)), mx.Number(180));

  /// The double factorial handler: `n * (n-2) * ...` down to 1 or 2 by
  /// parity, with 0!! and 1!! equal to 1.
  ///
  /// Factors ascend, so the product reaches the overflow bound within a
  /// few hundred steps whatever the operand; the first non-finite
  /// product throws instead of looping towards a huge literal.
  static double _doubleFactorial(List<double> args) {
    final value = args.single;
    if (value < 0) {
      throw _ScalarEvaluationError('Double factorial of a negative number');
    }
    if (!_isIntegerValued(value)) {
      throw _ScalarEvaluationError(
        'Double factorial requires an integer operand',
      );
    }
    final firstFactor = value % 2 == 0 ? 2.0 : 1.0;
    var product = 1.0;
    for (var factor = firstFactor; factor <= value; factor += 2) {
      product *= factor;
      if (!product.isFinite) {
        throw _ScalarEvaluationError(
          'Double factorial overflow: result exceeds the double range',
        );
      }
    }
    return product;
  }

  static double _sinh(double value) {
    if (value == 0) return 0;
    final magnitude = value.abs();
    if (magnitude < 0.5) {
      // Series expansion: the direct exp difference cancels to zero for
      // tiny arguments such as 1e-17.
      final squared = value * value;
      var series = 1 / 1307674368000; // 1/15!
      series = series * squared + 1 / 6227020800; // 1/13!
      series = series * squared + 1 / 39916800; // 1/11!
      series = series * squared + 1 / 362880; // 1/9!
      series = series * squared + 1 / 5040; // 1/7!
      series = series * squared + 1 / 120; // 1/5!
      series = series * squared + 1 / 6; // 1/3!
      series = series * squared + 1;
      return value * series;
    }
    final result =
        math.exp(magnitude - math.log(2)) * (1 - math.exp(-2 * magnitude));
    return value < 0 ? -result : result;
  }

  static double _cosh(double value) {
    final magnitude = value.abs();
    if (magnitude < 0.5) {
      final squared = value * value;
      var series = 1 / 87178291200; // 1/14!
      series = series * squared + 1 / 479001600; // 1/12!
      series = series * squared + 1 / 3628800; // 1/10!
      series = series * squared + 1 / 40320; // 1/8!
      series = series * squared + 1 / 720; // 1/6!
      series = series * squared + 1 / 24; // 1/4!
      series = series * squared + 1 / 2; // 1/2!
      series = series * squared + 1;
      return series;
    }
    return math.exp(magnitude - math.log(2)) * (1 + math.exp(-2 * magnitude));
  }

  static double _tanh(double value) {
    if (value == 0) return 0;
    final magnitude = value.abs();
    if (magnitude < 0.5) return _sinh(value) / _cosh(value);
    // exp(-2|x|) underflows to zero for large arguments, yielding exactly
    // the signed limit instead of infinity/infinity.
    final scaled = math.exp(-2 * magnitude);
    final result = (1 - scaled) / (1 + scaled);
    return value < 0 ? -result : result;
  }

  static double _coth(double value) {
    final magnitude = value.abs();
    if (magnitude < 0.5) return _cosh(value) / _sinh(value);
    final scaled = math.exp(-2 * magnitude);
    final result = (1 + scaled) / (1 - scaled);
    return value < 0 ? -result : result;
  }

  /// [value], or a domain error when `1 / value` is not a sine or cosine.
  static double _outsideUnit(String name, double value) {
    if (value.abs() < 1) {
      throw _ScalarEvaluationError(
        '$name argument must not be between -1 and 1',
      );
    }
    return value;
  }

  static double _asinh(double value) {
    final magnitude = value.abs();
    // The square overflows for large arguments, where asinh x is ln 2x.
    final result = magnitude > 1e8
        ? math.log(magnitude) + math.ln2
        : _log1p(
            magnitude +
                magnitude *
                    magnitude /
                    (1 + math.sqrt(1 + magnitude * magnitude)),
          );
    return value < 0 ? -result : result;
  }

  static double _acosh(double value) {
    if (value < 1) {
      throw _ScalarEvaluationError('arcosh argument must be at least 1');
    }
    if (value > 1e8) return math.log(value) + math.ln2;
    final excess = value - 1;
    return _log1p(excess + math.sqrt(excess * (value + 1)));
  }

  static double _atanh(double value) {
    if (value <= -1 || value >= 1) {
      throw _ScalarEvaluationError('artanh argument must be between -1 and 1');
    }
    final magnitude = value.abs();
    final result = _log1p(2 * magnitude / (1 - magnitude)) / 2;
    return value < 0 ? -result : result;
  }

  static double _acoth(double value) {
    if (value >= -1 && value <= 1) {
      throw _ScalarEvaluationError(
        'arcoth argument must not be between -1 and 1',
      );
    }
    final result = _log1p(2 / (value.abs() - 1)) / 2;
    return value < 0 ? -result : result;
  }

  /// `ln(1 + value)` that keeps its digits for a [value] near zero, where
  /// `1 + value` drops them. The division undoes that rounding.
  static double _log1p(double value) {
    final sum = 1 + value;
    if (sum == 1) return value;
    return math.log(sum) * value / (sum - 1);
  }

  void _error(MathExpressionsErrorCode code, String message, String? nodeId) {
    errors.add(
      MathExpressionsError(code: code, message: message, nodeId: nodeId),
    );
  }
}

/// Whether [value] is finite and has no fractional part.
bool _isIntegerValued(double value) =>
    value.isFinite && value == value.truncateToDouble();

/// Whether [value] is an odd integer.
bool _isOddInteger(double value) =>
    _isIntegerValued(value) && value.abs() % 2 == 1;

/// Greatest common divisor of two non-negative integers.
int _gcdInt(int a, int b) {
  var x = a;
  var y = b;
  while (y != 0) {
    final remainder = x % y;
    x = y;
    y = remainder;
  }
  return x;
}

/// Snap only representable multiples. A fixed tolerance turns tiny nonzero
/// angles into zeros, and large quotients can lose all their fractional bits.
bool _isPiMultiple(double value) {
  final turns = (value / math.pi).roundToDouble();
  return turns.abs() < 4503599627370496 && value == turns * math.pi;
}

bool _isOddPiOver2Multiple(double value) {
  final halves = (value / (math.pi / 2)).roundToDouble();
  return halves.abs() < 4503599627370496 &&
      halves.abs() % 2 == 1 &&
      value == halves * (math.pi / 2);
}

/// A scalar-evaluation failure carrying its nearest attributable node ids.
///
/// [cause] is set only when a host callback (or a delegated fallback subtree)
/// threw; `evaluate` rethrows it unchanged while `tryEvaluate` reports it.
final class _ScalarEvaluationError implements Exception {
  const _ScalarEvaluationError(
    this.message, {
    this.nodeIds = const <String>[],
    this.cause,
  });

  final String message;
  final List<String> nodeIds;
  final Object? cause;

  @override
  String toString() => '_ScalarEvaluationError($message, nodes: $nodeIds)';
}

/// Single-pass real-domain scalar evaluator for adapter-built expressions.
///
/// Every node is evaluated exactly once and checked before its result feeds a
/// parent, so an invalid intermediate cannot be hidden by a later operation
/// (for example `1/(1/0)` or `sgn(sqrt(-1))`). Vectors are rejected at any
/// depth. Unknown/manual subtrees fall back to `math_expressions` once.
final class _ScalarEvaluator {
  _ScalarEvaluator({required this.variables, required this.nodeIds});

  final Map<String, double> variables;
  final Map<mx.Expression, String> nodeIds;

  double evaluate(mx.Expression expression) => _eval(expression);

  List<String> _idsFor(mx.Expression expression) {
    final id = nodeIds[MathExpressionsResult._unwrapBound(expression)];
    return id == null ? const <String>[] : <String>[id];
  }

  _ScalarEvaluationError _domain(mx.Expression expression, String message) {
    return _ScalarEvaluationError(message, nodeIds: _idsFor(expression));
  }

  double _finite(mx.Expression expression, double value, String what) {
    if (!value.isFinite) {
      throw _domain(expression, '$what produced a non-finite value');
    }
    return value;
  }

  double _eval(mx.Expression expression) {
    if (expression is mx.BoundVariable) {
      final value = expression.value;
      if (value is mx.Expression) return _eval(value);
      throw _domain(expression, 'Bound expression is not evaluable');
    }
    if (expression is mx.Number) {
      final raw = expression.value;
      if (raw is num) {
        final value = raw.toDouble();
        if (!value.isFinite) {
          throw _domain(expression, 'Number is not finite');
        }
        return value;
      }
      throw _domain(expression, 'Number is not a scalar value');
    }
    if (expression is mx.Variable) {
      final value = variables[expression.name];
      if (value == null) {
        throw _domain(expression, 'Variable not bound: ${expression.name}');
      }
      if (!value.isFinite) {
        throw _domain(expression, 'Variable value is not finite');
      }
      return value;
    }
    if (expression is mx.Vector) {
      throw _domain(expression, 'Vector, point or list is not a scalar value');
    }
    if (expression is mx.IntervalLiteral) {
      throw _domain(expression, 'Interval is not a scalar value');
    }
    if (expression is mx.UnaryMinus) {
      return -_eval(expression.exp);
    }
    if (expression is mx.UnaryPlus) {
      return _eval(expression.exp);
    }
    if (expression is mx.Plus) {
      return _finite(
        expression,
        _eval(expression.first) + _eval(expression.second),
        'Addition',
      );
    }
    if (expression is mx.Minus) {
      return _finite(
        expression,
        _eval(expression.first) - _eval(expression.second),
        'Subtraction',
      );
    }
    if (expression is mx.Times) {
      return _finite(
        expression,
        _eval(expression.first) * _eval(expression.second),
        'Multiplication',
      );
    }
    if (expression is mx.Divide) {
      final dividend = _eval(expression.first);
      final divisor = _eval(expression.second);
      if (divisor == 0) {
        throw _domain(expression, 'Division by zero');
      }
      return _finite(expression, dividend / divisor, 'Division');
    }
    if (expression is mx.Modulo) {
      final dividend = _eval(expression.first);
      final divisor = _eval(expression.second);
      if (divisor == 0) {
        throw _domain(expression, 'Modulo by zero');
      }
      return _finite(expression, dividend % divisor, 'Modulo');
    }
    if (expression is mx.Power) return _power(expression);
    if (expression is mx.Factorial) return _factorial(expression);
    if (expression is mx.Ln) {
      final value = _eval(expression.arg);
      if (value <= 0) {
        throw _domain(expression, 'Logarithm argument must be positive');
      }
      return _finite(expression, math.log(value), 'Logarithm');
    }
    if (expression is mx.Log) {
      final base = _eval(expression.base);
      final argument = _eval(expression.arg);
      if (argument <= 0) {
        throw _domain(expression, 'Logarithm argument must be positive');
      }
      if (base <= 0 || base == 1) {
        throw _domain(
          expression,
          'Logarithm base must be positive and not equal to 1',
        );
      }
      return _finite(
        expression,
        math.log(argument) / math.log(base),
        'Logarithm',
      );
    }
    if (expression is mx.Sqrt) {
      final value = _eval(expression.arg);
      if (value < 0) {
        throw _domain(expression, 'Square root of a negative number');
      }
      return math.sqrt(value);
    }
    if (expression is mx.Root) return _root(expression);
    if (expression is mx.Exponential) {
      return _finite(
        expression,
        math.exp(_eval(expression.exp)),
        'Exponential',
      );
    }
    if (expression is mx.Sin) {
      final value = _eval(expression.arg);
      if (_isPiMultiple(value)) return 0;
      return math.sin(value);
    }
    if (expression is mx.Cos) {
      final value = _eval(expression.arg);
      if (_isOddPiOver2Multiple(value)) return 0;
      return math.cos(value);
    }
    if (expression is mx.Tan) {
      final value = _eval(expression.arg);
      if (_isOddPiOver2Multiple(value)) {
        throw _domain(expression, 'tan is undefined at odd multiples of pi/2');
      }
      if (_isPiMultiple(value)) return 0;
      return _finite(expression, math.tan(value), 'tan');
    }
    if (expression is mx.Asin) {
      final value = _eval(expression.arg);
      if (value < -1 || value > 1) {
        throw _domain(expression, 'arcsin argument must be between -1 and 1');
      }
      return math.asin(value);
    }
    if (expression is mx.Acos) {
      final value = _eval(expression.arg);
      if (value < -1 || value > 1) {
        throw _domain(expression, 'arccos argument must be between -1 and 1');
      }
      return math.acos(value);
    }
    if (expression is mx.Atan) {
      return math.atan(_eval(expression.arg));
    }
    if (expression is mx.Abs) {
      return _eval(expression.arg).abs();
    }
    if (expression is mx.Ceil) {
      return _eval(expression.arg).ceilToDouble();
    }
    if (expression is mx.Floor) {
      return _eval(expression.arg).floorToDouble();
    }
    if (expression is mx.Sgn) {
      final value = _eval(expression.arg);
      return value == 0 ? 0.0 : (value < 0 ? -1.0 : 1.0);
    }
    if (expression is mx.AlgorithmicFunction) {
      return _algorithmic(expression);
    }
    return _fallback(expression);
  }

  double _power(mx.Power expression) {
    final base = _eval(expression.first);
    final exponentExpression = expression.second;
    var sign = 1.0;
    var inner = exponentExpression;
    if (inner is mx.UnaryMinus) {
      sign = -1;
      inner = inner.exp;
    }
    if (base < 0 && inner is mx.Divide) {
      // Evaluate numerator and denominator once (never the whole exponent a
      // second time) so a rational exponent with an odd denominator keeps
      // its real value, e.g. (-8)^(1/3) is -2.
      final numerator = _eval(inner.first);
      final denominator = _eval(inner.second);
      if (denominator == 0) {
        throw _domain(inner, 'Division by zero');
      }
      final exponent = sign * (numerator / denominator);
      if (!exponent.isFinite) {
        throw _domain(expression, 'Power produced a non-finite value');
      }
      if (_isIntegerValued(exponent)) {
        return _finite(
          expression,
          math.pow(base, exponent).toDouble(),
          'Power',
        );
      }
      if (_isIntegerValued(numerator) && _isIntegerValued(denominator)) {
        var effectiveNumerator = numerator;
        var effectiveDenominator = denominator;
        const safeInteger = 9007199254740991; // 2^53 - 1
        if (numerator.abs() <= safeInteger &&
            denominator.abs() <= safeInteger) {
          final common = _gcdInt(
            numerator.abs().toInt(),
            denominator.abs().toInt(),
          );
          if (common > 0) {
            effectiveNumerator = numerator / common;
            effectiveDenominator = denominator / common;
          }
          if (effectiveDenominator < 0) {
            effectiveDenominator = -effectiveDenominator;
            effectiveNumerator = -effectiveNumerator;
          }
        }
        if (_isOddInteger(effectiveDenominator)) {
          final magnitude = math.pow(-base, exponent).toDouble();
          _finite(expression, magnitude, 'Power');
          return _isOddInteger(effectiveNumerator) ? -magnitude : magnitude;
        }
      }
      throw _domain(expression, 'Negative base with a non-integer exponent');
    }
    final exponent = _eval(exponentExpression);
    if (base == 0) {
      if (exponent == 0) {
        throw _domain(expression, '0^0 is undefined');
      }
      if (exponent < 0) {
        throw _domain(
          expression,
          'Zero raised to a negative power is undefined',
        );
      }
      return 0;
    }
    if (base < 0 && !_isIntegerValued(exponent)) {
      throw _domain(expression, 'Negative base with a non-integer exponent');
    }
    return _finite(expression, math.pow(base, exponent).toDouble(), 'Power');
  }

  double _factorial(mx.Factorial expression) {
    final value = _eval(expression.arg);
    if (value < 0) {
      throw _domain(expression, 'Factorial of a negative number');
    }
    if (!_isIntegerValued(value)) {
      throw _domain(expression, 'Factorial requires an integer operand');
    }
    if (value > 170) {
      throw _domain(
        expression,
        'Factorial overflow: result exceeds the double range',
      );
    }
    var product = 1.0;
    for (var factor = 2; factor <= value.toInt(); factor++) {
      product *= factor;
    }
    return product;
  }

  double _root(mx.Root expression) {
    final index = _eval(expression.n);
    final radicand = _eval(expression.arg);
    if (index == 0) {
      throw _domain(expression, 'Root index must not be zero');
    }
    if (radicand < 0) {
      if (!_isOddInteger(index)) {
        throw _domain(
          expression,
          'Negative radicand needs an odd integer root index',
        );
      }
      final magnitude = math.pow(-radicand, 1 / index).toDouble();
      _finite(expression, magnitude, 'Root');
      return -magnitude;
    }
    if (radicand == 0 && index < 0) {
      throw _domain(
        expression,
        'Zero radicand with a negative root index is undefined',
      );
    }
    return _finite(
      expression,
      math.pow(radicand, 1 / index).toDouble(),
      'Root',
    );
  }

  double _algorithmic(mx.AlgorithmicFunction expression) {
    final values = <double>[
      for (final argument in expression.args) _eval(argument),
    ];
    // The built-in handlers check their own domains. A host may use the
    // same name for a different operation, so never dispatch by name here.
    final double result;
    try {
      result = expression.handler(values);
    } on _ScalarEvaluationError catch (error) {
      throw _domain(expression, error.message);
    } on Object catch (error) {
      throw _ScalarEvaluationError(
        'Evaluation failed: $error',
        nodeIds: _idsFor(expression),
        cause: error,
      );
    }
    return _finite(expression, result, 'Function ${expression.name}');
  }

  double _fallback(mx.Expression expression) {
    final context = mx.ContextModel();
    for (final entry in variables.entries) {
      context.bindVariableName(entry.key, mx.Number(entry.value));
    }
    final num result;
    try {
      result = mx.RealEvaluator(context).evaluate(expression);
    } on Object catch (error) {
      throw _ScalarEvaluationError(
        'Evaluation failed: $error',
        nodeIds: _idsFor(expression),
        cause: error,
      );
    }
    return _finite(expression, result.toDouble(), 'Evaluation');
  }
}
