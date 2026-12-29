import 'export_tree.dart';

/// MathJSON-style JSON encode/decode for the neutral export tree.
///
/// Editor node ids are not part of the JSON form. [MathExportJson.fromJson]
/// produces nodes with a null `nodeId`, so a round trip is structural.
abstract final class MathExportJson {
  /// Encodes [node] as JSON-compatible objects.
  static Object? toJson(MathExportNode node) => node.toJson();

  /// Decodes a MathJSON-style value into a neutral node.
  ///
  /// Throws [FormatException] for invalid input, more than 128 nested lists
  /// or more than 100,000 values (including operation names and lists).
  static MathExportNode fromJson(Object? json) {
    // Check before allocating argument copies or recursing through decoders.
    // A caller can also pass a cyclic Dart list rather than parsed JSON.
    var remaining = 100000;
    void validate(Object? value, int depth) {
      if (--remaining < 0) {
        throw const FormatException('Expression exceeds 100,000 values');
      }
      if (value is! List) return;
      if (depth >= 128) {
        throw const FormatException('Expression exceeds 128 nested lists');
      }
      for (final child in value) {
        validate(child, depth + 1);
      }
    }

    validate(json, 0);
    final node = _decode(json);
    if (node == null) {
      throw const FormatException('Expected an export node');
    }
    return node;
  }

  static MathExportNode? _decode(Object? json) {
    if (json is num) {
      if (json is double && !json.isFinite) {
        throw FormatException('A number must be finite', json);
      }
      return NumberExpression(json, source: '$json');
    }
    if (json is String) {
      return VariableExpression(json);
    }
    if (json is! List || json.isEmpty) {
      throw FormatException(
        'Expected a number, string or operation list',
        json,
      );
    }
    final head = json.first;
    if (head is! String) {
      throw FormatException('An operation head must be a string', head);
    }
    final args = json.sublist(1);
    _requireArity(head, args, json);
    final function = _functions[head];
    if (function != null) {
      return FunctionExpression(function, _expressionArg(args, 0));
    }
    switch (head) {
      case 'Negate':
        return NegateExpression(_expressionArg(args, 0));
      case 'Add':
        return BinaryExpression(
          MathBinaryOperator.add,
          _expressionArg(args, 0),
          _expressionArg(args, 1),
        );
      case 'Subtract':
        return BinaryExpression(
          MathBinaryOperator.subtract,
          _expressionArg(args, 0),
          _expressionArg(args, 1),
        );
      case 'Multiply':
        return BinaryExpression(
          MathBinaryOperator.multiply,
          _expressionArg(args, 0),
          _expressionArg(args, 1),
        );
      case 'Divide':
        return BinaryExpression(
          MathBinaryOperator.divide,
          _expressionArg(args, 0),
          _expressionArg(args, 1),
        );
      case 'Modulo':
        return BinaryExpression(
          MathBinaryOperator.modulo,
          _expressionArg(args, 0),
          _expressionArg(args, 1),
        );
      case 'Power':
        return BinaryExpression(
          MathBinaryOperator.power,
          _expressionArg(args, 0),
          _expressionArg(args, 1),
        );
      case 'Factorial':
        return FactorialExpression(_expressionArg(args, 0));
      case 'DoubleFactorial':
        return DoubleFactorialExpression(_expressionArg(args, 0));
      case 'Exp':
        return ExponentialExpression(_expressionArg(args, 0));
      case 'Log':
        return LogExpression(
          base: _expressionArg(args, 0),
          argument: _expressionArg(args, 1),
        );
      case 'Sqrt':
        return RootExpression(radicand: _expressionArg(args, 0));
      case 'Root':
        return RootExpression(
          index: _expressionArg(args, 0),
          radicand: _expressionArg(args, 1),
        );
      case 'Vector':
        return VectorExpression(_expressions(args));
      case 'PointExpression':
        _requireAtLeast(args, 2, 'A point needs two coordinates', json);
        return PointExpression(_expressions(args));
      case 'Point':
        _requireAtLeast(args, 2, 'A point needs two coordinates', json);
        return PointStatement(_expressions(args));
      case 'List':
        _requireAtLeast(args, 1, 'A list needs an element', json);
        return ListStatement(_expressions(args));
      case 'Subscript':
        return SubscriptExpression(
          _expressionArg(args, 0),
          _expressionArg(args, 1),
        );
      case 'Sum':
        return SumExpression(
          body: _expressionArg(args, 0),
          variable: _stringArg(args, 1),
          lower: _optionalExpression(args, 2),
          upper: _optionalExpression(args, 3),
        );
      case 'Product':
        return ProductExpression(
          body: _expressionArg(args, 0),
          variable: _stringArg(args, 1),
          lower: _optionalExpression(args, 2),
          upper: _optionalExpression(args, 3),
        );
      case 'Integral':
        return IntegralExpression(
          body: _expressionArg(args, 0),
          variable: _optionalString(args, 1),
          lower: _optionalExpression(args, 2),
          upper: _optionalExpression(args, 3),
        );
      case 'Limit':
        return LimitExpression(
          body: _expressionArg(args, 0),
          variable: _stringArg(args, 1),
          target: _expressionArg(args, 2),
          direction: _limitDirection(args, 3),
        );
      case 'Derivative':
        return DerivativeExpression(
          body: _expressionArg(args, 0),
          variable: _stringArg(args, 1),
        );
      case 'Call':
        return HostFunctionExpression(
          _stringArg(args, 0),
          _expressions(args.sublist(1)),
        );
      case 'Expression':
        return ExpressionStatement(_expressionArg(args, 0));
      case 'Equal':
        return _relationStatement(MathRelation.equal, args);
      case 'NotEqual':
        return _relationStatement(MathRelation.notEqual, args);
      case 'Less':
        return _relationStatement(MathRelation.lessThan, args);
      case 'LessEqual':
        return _relationStatement(MathRelation.lessThanOrEqual, args);
      case 'Greater':
        return _relationStatement(MathRelation.greaterThan, args);
      case 'GreaterEqual':
        return _relationStatement(MathRelation.greaterThanOrEqual, args);
      case 'Approximate':
        return _relationStatement(MathRelation.approximately, args);
      case 'Similar':
        return _relationStatement(MathRelation.similar, args);
      case 'Equivalent':
        return _relationStatement(MathRelation.equivalent, args);
      case 'Approaches':
        return _relationStatement(MathRelation.approaches, args);
      case 'Proportional':
        return _relationStatement(MathRelation.proportional, args);
      case 'Relation':
        return RelationStatement(
          operands: <MathExpression>[
            _expressionArg(args, 1),
            _expressionArg(args, 2),
          ],
          relations: <MathRelation>[
            MathRelation.fromLatex(_stringArg(args, 0)),
          ],
        );
      case 'RelationChain':
        final relations = _stringList(
          args,
          0,
        ).map(MathRelation.fromLatex).toList(growable: false);
        final operands = _expressions(_listArg(args, 1));
        if (relations.isEmpty || relations.length + 1 != operands.length) {
          throw FormatException(
            'A relation chain needs one more operand than relations',
            json,
          );
        }
        return RelationStatement(operands: operands, relations: relations);
      case 'Function':
        return FunctionDefinitionStatement(
          name: _stringArg(args, 0),
          parameters: _stringList(args, 1),
          body: _expressionArg(args, 2),
        );
      case 'Piecewise':
        if (args.isEmpty) {
          throw FormatException('A piecewise statement needs a branch', json);
        }
        return PiecewiseStatement(<MathPiecewiseBranch>[
          for (final branch in args) _branch(branch),
        ]);
      default:
        throw FormatException('Unknown export operation "$head"', json);
    }
  }

  static RelationStatement _relationStatement(
    MathRelation relation,
    List<Object?> args,
  ) {
    return RelationStatement(
      operands: <MathExpression>[
        _expressionArg(args, 0),
        _expressionArg(args, 1),
      ],
      relations: <MathRelation>[relation],
    );
  }

  static MathPiecewiseBranch _branch(Object? json) {
    final list = _listArg(<Object?>[json], 0);
    if (list.length != 3 || list.first != 'Branch') {
      throw FormatException('Expected a piecewise branch', json);
    }
    return MathPiecewiseBranch(
      value: _expressionArg(list.sublist(1), 0),
      condition: list[2] == null ? null : _statementOrNull(_decode(list[2])),
    );
  }

  static MathStatement? _statementOrNull(MathExportNode? node) {
    if (node == null) return null;
    if (node is MathStatement) return node;
    throw FormatException('Expected a statement', node);
  }

  static List<MathExpression> _expressions(List<Object?> args) {
    final expressions = <MathExpression>[];
    for (final arg in args) {
      expressions.add(_expressionArg(<Object?>[arg], 0));
    }
    return expressions;
  }

  static MathExpression _expressionArg(List<Object?> args, int index) {
    if (index >= args.length) {
      throw FormatException('Missing argument $index', args);
    }
    final node = _decode(args[index]);
    if (node is MathExpression) return node;
    throw FormatException('Expected an expression at $index', args[index]);
  }

  static MathExpression? _optionalExpression(List<Object?> args, int index) {
    if (index >= args.length || args[index] == null) return null;
    return _expressionArg(args, index);
  }

  static List<Object?> _listArg(List<Object?> args, int index) {
    if (index >= args.length || args[index] is! List) {
      throw FormatException('Expected a list at $index', args);
    }
    return args[index]! as List<Object?>;
  }

  static String _stringArg(List<Object?> args, int index) {
    if (index >= args.length || args[index] is! String) {
      throw FormatException('Expected a string at $index', args);
    }
    return args[index]! as String;
  }

  static void _requireAtLeast(
    List<Object?> args,
    int count,
    String message,
    Object? json,
  ) {
    if (args.length < count) throw FormatException(message, json);
  }

  /// Every [MathFunctionKind] by its operation name, so a kind that can be
  /// written can also be read.
  static final Map<String, MathFunctionKind> _functions =
      <String, MathFunctionKind>{
        for (final function in MathFunctionKind.values)
          functionOperationName(function): function,
      };

  /// Fixed argument counts for operations whose JSON form is not variadic.
  ///
  /// Extra operands are rejected rather than silently dropped:
  /// `["Add", 1, 2, 3]` is malformed, not a three-way sum.
  static const Map<String, int> _fixedArity = <String, int>{
    'Negate': 1,
    'Add': 2,
    'Subtract': 2,
    'Multiply': 2,
    'Divide': 2,
    'Modulo': 2,
    'Power': 2,
    'Factorial': 1,
    'DoubleFactorial': 1,
    'Exp': 1,
    'Log': 2,
    'Sqrt': 1,
    'Root': 2,
    'Subscript': 2,
    'Derivative': 2,
    'Expression': 1,
    'Equal': 2,
    'NotEqual': 2,
    'Less': 2,
    'LessEqual': 2,
    'Greater': 2,
    'GreaterEqual': 2,
    'Approximate': 2,
    'Similar': 2,
    'Equivalent': 2,
    'Approaches': 2,
    'Proportional': 2,
    'Relation': 3,
    'RelationChain': 2,
    'Function': 3,
  };

  /// Inclusive `(min, max)` counts for operations with trailing optional
  /// arguments (the encoder always emits the max, decoders may omit them).
  static const Map<String, (int, int)> _rangedArity = <String, (int, int)>{
    'Sum': (2, 4),
    'Product': (2, 4),
    'Integral': (1, 4),
    'Limit': (3, 4),
  };

  static void _requireArity(String head, List<Object?> args, Object? json) {
    final fixed = _functions.containsKey(head) ? 1 : _fixedArity[head];
    if (fixed != null) {
      if (args.length != fixed) {
        throw FormatException(
          'Operation "$head" takes $fixed argument(s)',
          json,
        );
      }
      return;
    }
    final ranged = _rangedArity[head];
    if (ranged != null) {
      if (args.length < ranged.$1 || args.length > ranged.$2) {
        throw FormatException(
          'Operation "$head" takes between ${ranged.$1} and '
          '${ranged.$2} argument(s)',
          json,
        );
      }
      return;
    }
    switch (head) {
      case 'Point' || 'PointExpression':
        _requireAtLeast(args, 2, 'A point needs two coordinates', json);
      case 'List':
        _requireAtLeast(args, 1, 'A list needs an element', json);
      case 'Call':
        _requireAtLeast(args, 1, 'A call needs a name', json);
      case 'Piecewise':
        if (args.isEmpty) {
          throw FormatException('A piecewise statement needs a branch', json);
        }
      default:
        break;
    }
  }

  static MathLimitDirection _limitDirection(List<Object?> args, int index) {
    if (index >= args.length || args[index] == null) {
      return MathLimitDirection.both;
    }
    return switch (_stringArg(args, index)) {
      'both' => MathLimitDirection.both,
      'left' => MathLimitDirection.left,
      'right' => MathLimitDirection.right,
      final name => throw FormatException('Unknown limit direction "$name"'),
    };
  }

  static String? _optionalString(List<Object?> args, int index) {
    if (index >= args.length || args[index] == null) return null;
    return _stringArg(args, index);
  }

  static List<String> _stringList(List<Object?> args, int index) {
    final list = _listArg(args, index);
    if (list.any((value) => value is! String)) {
      throw FormatException('Expected a list of strings at $index', list);
    }
    return <String>[for (final value in list) value! as String];
  }
}
