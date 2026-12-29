part of 'export_tree.dart';

/// The role of a relation in a statement.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathRelationKind {
  const MathRelationKind._(this.name);

  /// `=`.
  static const MathRelationKind equal = MathRelationKind._('equal');

  /// `\ne` (or `\neq`).
  static const MathRelationKind notEqual = MathRelationKind._('notEqual');

  /// `<`.
  static const MathRelationKind lessThan = MathRelationKind._('lessThan');

  /// `\le` (or `\leq`).
  static const MathRelationKind lessThanOrEqual = MathRelationKind._(
    'lessThanOrEqual',
  );

  /// `>`.
  static const MathRelationKind greaterThan = MathRelationKind._('greaterThan');

  /// `\ge` (or `\geq`).
  static const MathRelationKind greaterThanOrEqual = MathRelationKind._(
    'greaterThanOrEqual',
  );

  /// `\approx`.
  static const MathRelationKind approximately = MathRelationKind._(
    'approximately',
  );

  /// `\sim`.
  static const MathRelationKind similar = MathRelationKind._('similar');

  /// `\equiv`.
  static const MathRelationKind equivalent = MathRelationKind._('equivalent');

  /// `\to`.
  static const MathRelationKind approaches = MathRelationKind._('approaches');

  /// `\propto`.
  static const MathRelationKind proportional = MathRelationKind._(
    'proportional',
  );

  /// A registry relation with no numeric comparison meaning (for example
  /// `\in`). The canonical LaTeX is kept in [MathRelation.latex].
  static const MathRelationKind other = MathRelationKind._('other');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathRelationKind.$name';
}

/// A relation symbol and its semantic kind.
@immutable
final class MathRelation {
  /// Creates a relation with a canonical [latex] spelling and a [kind].
  const MathRelation(this.latex, this.kind);

  /// `=`.
  static const MathRelation equal = MathRelation('=', MathRelationKind.equal);

  /// `\ne`.
  static const MathRelation notEqual = MathRelation(
    r'\ne',
    MathRelationKind.notEqual,
  );

  /// `<`.
  static const MathRelation lessThan = MathRelation(
    '<',
    MathRelationKind.lessThan,
  );

  /// `\le`.
  static const MathRelation lessThanOrEqual = MathRelation(
    r'\le',
    MathRelationKind.lessThanOrEqual,
  );

  /// `>`.
  static const MathRelation greaterThan = MathRelation(
    '>',
    MathRelationKind.greaterThan,
  );

  /// `\ge`.
  static const MathRelation greaterThanOrEqual = MathRelation(
    r'\ge',
    MathRelationKind.greaterThanOrEqual,
  );

  /// `\approx`.
  static const MathRelation approximately = MathRelation(
    r'\approx',
    MathRelationKind.approximately,
  );

  /// `\sim`.
  static const MathRelation similar = MathRelation(
    r'\sim',
    MathRelationKind.similar,
  );

  /// `\equiv`.
  static const MathRelation equivalent = MathRelation(
    r'\equiv',
    MathRelationKind.equivalent,
  );

  /// `\to`.
  static const MathRelation approaches = MathRelation(
    r'\to',
    MathRelationKind.approaches,
  );

  /// `\propto`.
  static const MathRelation proportional = MathRelation(
    r'\propto',
    MathRelationKind.proportional,
  );

  /// The canonical LaTeX spelling.
  final String latex;

  /// The semantic relation.
  final MathRelationKind kind;

  /// Resolves [latex] (including the `\leq`/`\geq`/`\neq` aliases) to a
  /// relation. Unknown relations keep their spelling as [MathRelationKind.other].
  factory MathRelation.fromLatex(String latex) {
    return switch (latex) {
      '=' => equal,
      r'\ne' || r'\neq' || '≠' => notEqual,
      '<' => lessThan,
      r'\le' || r'\leq' || '≤' => lessThanOrEqual,
      '>' => greaterThan,
      r'\ge' || r'\geq' || '≥' => greaterThanOrEqual,
      r'\approx' || '≈' => approximately,
      r'\sim' || '∼' => similar,
      r'\equiv' || '≡' => equivalent,
      r'\to' => approaches,
      r'\propto' => proportional,
      _ => MathRelation(latex, MathRelationKind.other),
    };
  }

  /// The MathJSON operation name for a known two-operand relation, or null.
  String? get jsonOperation => switch (kind) {
    MathRelationKind.equal => 'Equal',
    MathRelationKind.notEqual => 'NotEqual',
    MathRelationKind.lessThan => 'Less',
    MathRelationKind.lessThanOrEqual => 'LessEqual',
    MathRelationKind.greaterThan => 'Greater',
    MathRelationKind.greaterThanOrEqual => 'GreaterEqual',
    MathRelationKind.approximately => 'Approximate',
    MathRelationKind.similar => 'Similar',
    MathRelationKind.equivalent => 'Equivalent',
    MathRelationKind.approaches => 'Approaches',
    MathRelationKind.proportional => 'Proportional',
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathRelation && other.latex == latex && other.kind == kind;

  @override
  int get hashCode => Object.hash(latex, kind);

  @override
  String toString() => 'MathRelation($latex, $kind)';
}

/// A statement exported from a document.
///
/// Later releases add statements, so a `switch` over this type outside this
/// package needs a `_` case, like one over [MathExpression].
@immutable
sealed class MathStatement extends MathExportNode {
  /// Creates a statement with an optional source [nodeId].
  const MathStatement({super.nodeId});
}

/// Never created; see [FutureMathExportNode].
abstract final class FutureMathStatement extends MathStatement {}

/// A bare expression used as a statement.
@immutable
final class ExpressionStatement extends MathStatement {
  /// Creates a statement around [expression].
  const ExpressionStatement(this.expression, {super.nodeId});

  /// The expression.
  final MathExpression expression;

  @override
  Object? toJson() => <Object?>['Expression', expression.toJson()];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExpressionStatement &&
          other.expression == expression &&
          other.nodeId == nodeId;

  @override
  int get hashCode => Object.hash(expression, nodeId);

  @override
  String toString() => 'ExpressionStatement($expression)';
}

/// An equation, inequality or relation chain.
@immutable
final class RelationStatement extends MathStatement {
  /// Creates a statement with `relations.length + 1` [operands].
  ///
  /// Throws [ArgumentError] when the counts do not match.
  RelationStatement({
    required List<MathExpression> operands,
    required List<MathRelation> relations,
    super.nodeId,
  }) : operands = List<MathExpression>.unmodifiable(operands),
       relations = List<MathRelation>.unmodifiable(relations) {
    if (this.relations.length + 1 != this.operands.length) {
      throw ArgumentError(
        'A relation statement needs one more operand than relations',
      );
    }
    if (this.relations.isEmpty) {
      throw ArgumentError('A relation statement needs at least one relation');
    }
  }

  /// The operands, left to right.
  final List<MathExpression> operands;

  /// The relations between consecutive operands.
  final List<MathRelation> relations;

  @override
  Object? toJson() {
    if (relations.length == 1) {
      final operation = relations.single.jsonOperation;
      if (operation != null) {
        return <Object?>[operation, operands[0].toJson(), operands[1].toJson()];
      }
      return <Object?>[
        'Relation',
        relations.single.latex,
        operands[0].toJson(),
        operands[1].toJson(),
      ];
    }
    return <Object?>[
      'RelationChain',
      <Object?>[for (final relation in relations) relation.latex],
      <Object?>[for (final operand in operands) operand.toJson()],
    ];
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RelationStatement &&
          other.nodeId == nodeId &&
          _deepEquality.equals(other.operands, operands) &&
          _deepEquality.equals(other.relations, relations);

  @override
  int get hashCode =>
      Object.hash(nodeId, _listHash(operands), _listHash(relations));

  @override
  String toString() => 'RelationStatement($operands, $relations)';
}

/// A host-defined function definition such as `f(x) = x^2`.
@immutable
final class FunctionDefinitionStatement extends MathStatement {
  /// Creates a definition of [name] with [parameters] and a [body].
  FunctionDefinitionStatement({
    required this.name,
    required List<String> parameters,
    required this.body,
    super.nodeId,
  }) : parameters = List<String>.unmodifiable(parameters);

  /// The function name.
  final String name;

  /// The parameter names.
  final List<String> parameters;

  /// The body expression.
  final MathExpression body;

  @override
  Object? toJson() => <Object?>[
    'Function',
    name,
    <Object?>[for (final parameter in parameters) parameter],
    body.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FunctionDefinitionStatement &&
          other.name == name &&
          other.body == body &&
          other.nodeId == nodeId &&
          _deepEquality.equals(other.parameters, parameters);

  @override
  int get hashCode => Object.hash(name, nodeId, _listHash(parameters), body);

  @override
  String toString() => 'FunctionDefinitionStatement($name, $parameters)';
}

/// A point statement such as `(1, 2)`.
@immutable
final class PointStatement extends MathStatement {
  /// Creates a point from its [coordinates].
  PointStatement(List<MathExpression> coordinates, {super.nodeId})
    : coordinates = List<MathExpression>.unmodifiable(coordinates);

  /// The coordinates.
  final List<MathExpression> coordinates;

  @override
  Object? toJson() => <Object?>[
    'Point',
    for (final coordinate in coordinates) coordinate.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PointStatement &&
          other.nodeId == nodeId &&
          _deepEquality.equals(other.coordinates, coordinates);

  @override
  int get hashCode => Object.hash(nodeId, _listHash(coordinates));

  @override
  String toString() => 'PointStatement($coordinates)';
}

/// A list statement such as `[1, 2, 3]`.
@immutable
final class ListStatement extends MathStatement {
  /// Creates a list from [elements].
  ListStatement(List<MathExpression> elements, {super.nodeId})
    : elements = List<MathExpression>.unmodifiable(elements);

  /// The elements.
  final List<MathExpression> elements;

  @override
  Object? toJson() => <Object?>[
    'List',
    for (final element in elements) element.toJson(),
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListStatement &&
          other.nodeId == nodeId &&
          _deepEquality.equals(other.elements, elements);

  @override
  int get hashCode => Object.hash(nodeId, _listHash(elements));

  @override
  String toString() => 'ListStatement($elements)';
}

/// One branch of a piecewise function.
@immutable
final class MathPiecewiseBranch {
  /// Creates a branch with [value] and an optional [condition].
  ///
  /// A null condition is the "otherwise" branch.
  const MathPiecewiseBranch({required this.value, this.condition});

  /// The branch value.
  final MathExpression value;

  /// The branch condition, or null for "otherwise".
  final MathStatement? condition;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathPiecewiseBranch &&
          other.value == value &&
          other.condition == condition;

  @override
  int get hashCode => Object.hash(value, condition);

  @override
  String toString() => 'MathPiecewiseBranch($value, $condition)';
}

/// A piecewise function written with `cases`.
@immutable
final class PiecewiseStatement extends MathStatement {
  /// Creates a piecewise statement from [branches].
  PiecewiseStatement(List<MathPiecewiseBranch> branches, {super.nodeId})
    : branches = List<MathPiecewiseBranch>.unmodifiable(branches) {
    if (this.branches.isEmpty) {
      throw ArgumentError('A piecewise statement needs at least one branch');
    }
  }

  /// The branches.
  final List<MathPiecewiseBranch> branches;

  @override
  Object? toJson() => <Object?>[
    'Piecewise',
    for (final branch in branches)
      <Object?>['Branch', branch.value.toJson(), branch.condition?.toJson()],
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PiecewiseStatement &&
          other.nodeId == nodeId &&
          _deepEquality.equals(other.branches, branches);

  @override
  int get hashCode => Object.hash(nodeId, _listHash(branches));

  @override
  String toString() => 'PiecewiseStatement($branches)';
}
