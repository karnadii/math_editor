import 'package:meta/meta.dart';

import 'export_tree.dart';

/// Which shape a document is exported as.
enum MathExportEntryPoint {
  /// A top-level relation, point, list or piecewise function is a statement;
  /// anything else is wrapped in an [ExpressionStatement].
  auto,

  /// Force an expression result. A top-level relation is an error.
  expression,

  /// Force a statement result. A bare expression is wrapped in an
  /// [ExpressionStatement].
  statement,
}

/// How `\sin^{-1}x` is read: a superscript of exactly −1 on the name of a
/// trigonometric or hyperbolic function.
///
/// Both readings are in use, and they give different results. Calculators and
/// most textbooks mean the inverse function. A result reports each place in
/// [MathExportResult.ambiguities], whichever reading is chosen here.
///
/// Nothing else changes: `\sin(x)^{-1}` and `(\sin x)^{-1}` are always the
/// reciprocal, `\sin^{2}x` and `\sin^{-2}x` are always powers, and
/// `\arcsin x` is always the inverse.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathInverseNotation {
  const MathInverseNotation._(this.name);

  /// `\sin^{-1}x` is `\arcsin x`.
  static const MathInverseNotation inverseFunction = MathInverseNotation._(
    'inverseFunction',
  );

  /// `\sin^{-1}x` is `1 / \sin x`.
  static const MathInverseNotation reciprocal = MathInverseNotation._(
    'reciprocal',
  );

  /// Every reading of this release. The list can grow.
  static const List<MathInverseNotation> values = <MathInverseNotation>[
    inverseFunction,
    reciprocal,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathInverseNotation.$name';
}

/// How `3\frac{1}{2}` is read: a whole number right before a proper fraction
/// of two whole numbers.
///
/// It looks the same as the product of the two, and the values differ: 3.5 or
/// 1.5. People read a mixed number. A result reports each place in
/// [MathExportResult.ambiguities], whichever reading is chosen here.
///
/// Nothing else changes: `3\cdot\frac{1}{2}`, `3(\frac{1}{2})`,
/// `3\frac{5}{2}`, `3\frac{x}{2}` and `x\frac{1}{2}` are always products.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathMixedNumberNotation {
  const MathMixedNumberNotation._(this.name);

  /// `3\frac{1}{2}` is 3 + 1/2.
  static const MathMixedNumberNotation mixedNumber = MathMixedNumberNotation._(
    'mixedNumber',
  );

  /// `3\frac{1}{2}` is 3 · 1/2.
  static const MathMixedNumberNotation product = MathMixedNumberNotation._(
    'product',
  );

  /// Every reading of this release. The list can grow.
  static const List<MathMixedNumberNotation> values = <MathMixedNumberNotation>[
    mixedNumber,
    product,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathMixedNumberNotation.$name';
}

/// Host options for [MathExportConverter].
///
/// The constructor is `const` for API compatibility, so it necessarily keeps
/// the supplied set references. Copying happens at the public boundaries
/// that consume the names: [MathExportConverter] snapshots both sets when it
/// is constructed, and [copyWith] snapshots the sets it returns. Mutating a
/// caller-owned set afterwards therefore cannot change an existing converter
/// or a copied options object; build a new converter (or copy) to pick up
/// new names.
///
/// A single document cannot declare a function for another document. Hosts
/// that keep one row per document use the expression-list exporter in
/// `export_expression_list.dart` instead: it scans every row for
/// `name(parameters) = body` headers (including rows after their first use)
/// and converts all rows with the discovered names added through
/// [withDeclaredFunctions].
@immutable
final class MathExportOptions {
  /// Creates export options.
  ///
  /// [knownFunctions] and [userFunctionNames] are host-defined names without a
  /// leading backslash. A name in [userFunctionNames] is also callable.
  const MathExportOptions({
    this.knownFunctions = const <String>{},
    this.userFunctionNames = const <String>{},
    this.implicitMultiplication = true,
    this.entryPoint = MathExportEntryPoint.auto,
    this.inverseNotation = MathInverseNotation.inverseFunction,
    this.mixedNumberNotation = MathMixedNumberNotation.mixedNumber,
  });

  /// Extra host-defined function names accepted as calls.
  final Set<String> knownFunctions;

  /// Names that may appear on the left of a function definition.
  final Set<String> userFunctionNames;

  /// Whether adjacent value atoms multiply (`2x`, `x(x+1)`).
  final bool implicitMultiplication;

  /// Which shape the converter produces.
  final MathExportEntryPoint entryPoint;

  /// How `\sin^{-1}x` is read.
  final MathInverseNotation inverseNotation;

  /// How `3\frac{1}{2}` is read.
  final MathMixedNumberNotation mixedNumberNotation;

  /// Returns a copy with the given fields replaced.
  ///
  /// The returned options snapshot both name sets as unmodifiable copies, so
  /// later mutation of a caller-owned set does not leak into the copy.
  MathExportOptions copyWith({
    Set<String>? knownFunctions,
    Set<String>? userFunctionNames,
    bool? implicitMultiplication,
    MathExportEntryPoint? entryPoint,
    MathInverseNotation? inverseNotation,
    MathMixedNumberNotation? mixedNumberNotation,
  }) {
    return MathExportOptions(
      knownFunctions: Set<String>.unmodifiable(
        knownFunctions ?? this.knownFunctions,
      ),
      userFunctionNames: Set<String>.unmodifiable(
        userFunctionNames ?? this.userFunctionNames,
      ),
      implicitMultiplication:
          implicitMultiplication ?? this.implicitMultiplication,
      entryPoint: entryPoint ?? this.entryPoint,
      inverseNotation: inverseNotation ?? this.inverseNotation,
      mixedNumberNotation: mixedNumberNotation ?? this.mixedNumberNotation,
    );
  }

  /// Returns a copy that also treats every name in [names] as a host-defined
  /// callable function that may be defined on the left of
  /// `name(parameters) = body`.
  ///
  /// The names are unioned into both [knownFunctions] and
  /// [userFunctionNames] (a declared name is callable and definable), and
  /// the returned sets are unmodifiable snapshots, as in [copyWith]. Names
  /// that are already built in keep their built-in meaning in the converter
  /// regardless of this union. This is the union the expression-list
  /// exporter applies for the names declared across its rows; hosts driving
  /// one [MathExportConverter] per row can apply the same union themselves.
  MathExportOptions withDeclaredFunctions(Set<String> names) {
    if (names.isEmpty) return copyWith();
    return copyWith(
      knownFunctions: <String>{...knownFunctions, ...names},
      userFunctionNames: <String>{...userFunctionNames, ...names},
    );
  }
}

/// Why an export failed.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathExportErrorCode {
  const MathExportErrorCode._(this.name);

  /// A raw-LaTeX node, chemistry node, text node, matrix (other than `cases`)
  /// or other construct the neutral tree does not represent.
  static const MathExportErrorCode unsupportedConstruct = MathExportErrorCode._(
    'unsupportedConstruct',
  );

  /// A transient [CommandBufferNode] was still open.
  static const MathExportErrorCode incompleteCommand = MathExportErrorCode._(
    'incompleteCommand',
  );

  /// A call to a name that is neither built in nor declared by the host.
  static const MathExportErrorCode unknownFunction = MathExportErrorCode._(
    'unknownFunction',
  );

  /// A function had no following argument.
  static const MathExportErrorCode missingFunctionArgument =
      MathExportErrorCode._('missingFunctionArgument');

  /// A function was given the wrong number of arguments.
  static const MathExportErrorCode invalidFunctionArgument =
      MathExportErrorCode._('invalidFunctionArgument');

  /// An operator or relation had no operand.
  static const MathExportErrorCode missingOperand = MathExportErrorCode._(
    'missingOperand',
  );

  /// A sum, product, integral, limit, derivative or piecewise branch had no
  /// body.
  static const MathExportErrorCode missingBody = MathExportErrorCode._(
    'missingBody',
  );

  /// A number run was malformed (a lone decimal point or two points).
  static const MathExportErrorCode malformedNumber = MathExportErrorCode._(
    'malformedNumber',
  );

  /// A script had no base or an invalid script slot.
  static const MathExportErrorCode malformedScript = MathExportErrorCode._(
    'malformedScript',
  );

  /// A big operator's bound slot did not have the expected shape.
  static const MathExportErrorCode malformedBounds = MathExportErrorCode._(
    'malformedBounds',
  );

  /// A relation had no operand or relations were adjacent.
  static const MathExportErrorCode malformedRelation = MathExportErrorCode._(
    'malformedRelation',
  );

  /// A function definition's parameters were not plain variables.
  static const MathExportErrorCode invalidFunctionParameters =
      MathExportErrorCode._('invalidFunctionParameters');

  /// A closing delimiter had no opener, or an opener had no closer.
  static const MathExportErrorCode unmatchedDelimiter = MathExportErrorCode._(
    'unmatchedDelimiter',
  );

  /// Items were left over after an expression or statement was parsed.
  static const MathExportErrorCode unexpectedToken = MathExportErrorCode._(
    'unexpectedToken',
  );

  /// A required slot was empty.
  static const MathExportErrorCode emptySlot = MathExportErrorCode._(
    'emptySlot',
  );

  /// A relation appeared where an expression was required.
  static const MathExportErrorCode statementInExpression =
      MathExportErrorCode._('statementInExpression');

  /// A `cases` matrix appeared inside an expression.
  static const MathExportErrorCode piecewiseInExpression =
      MathExportErrorCode._('piecewiseInExpression');

  /// The `\frac{d}{dx}` prefix had no body.
  static const MathExportErrorCode missingDerivativeBody =
      MathExportErrorCode._('missingDerivativeBody');

  /// An operator the neutral tree does not represent (for example `\pm`).
  static const MathExportErrorCode unsupportedOperator = MathExportErrorCode._(
    'unsupportedOperator',
  );

  /// Adjacent values appeared while implicit multiplication was disabled.
  static const MathExportErrorCode implicitMultiplicationDisabled =
      MathExportErrorCode._('implicitMultiplicationDisabled');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathExportErrorCode.$name';
}

/// A positioned export failure.
@immutable
final class MathExportError {
  /// Creates an error.
  const MathExportError({
    required this.code,
    required this.message,
    this.nodeId,
    this.slotOwnerId,
    this.slotIndex,
  });

  /// The failure category.
  final MathExportErrorCode code;

  /// A human-readable description.
  final String message;

  /// The id of the AST node that caused the failure, when one exists.
  final String? nodeId;

  /// The owning node when [slotIndex] identifies an empty or invalid slot.
  final String? slotOwnerId;

  /// The zero-based slot index for a slot-level failure.
  final int? slotIndex;

  @override
  String toString() =>
      'MathExportError($code, node: ${nodeId ?? slotOwnerId}, '
      'slot: $slotIndex, $message)';
}

/// Which notation has more than one accepted reading.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathExportAmbiguityKind {
  const MathExportAmbiguityKind._(this.name);

  /// `\sin^{-1}x`: the inverse function or the reciprocal. See
  /// [MathInverseNotation].
  static const MathExportAmbiguityKind inverseNotation =
      MathExportAmbiguityKind._('inverseNotation');

  /// `3\frac{1}{2}`: a mixed number or a product. See
  /// [MathMixedNumberNotation].
  static const MathExportAmbiguityKind mixedNumber = MathExportAmbiguityKind._(
    'mixedNumber',
  );

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathExportAmbiguityKind.$name';
}

/// A place that was exported in one accepted reading, and has another.
///
/// This is not an error: the export succeeded. A host can ignore it, show which
/// reading it used, or ask the user and export again with other options.
@immutable
final class MathExportAmbiguity {
  /// Creates an ambiguity. [alternatives] is copied unmodifiable.
  MathExportAmbiguity({
    required this.kind,
    required this.reading,
    required List<MathExpression> alternatives,
    this.nodeId,
  }) : alternatives = List<MathExpression>.unmodifiable(alternatives);

  /// Which notation it is.
  final MathExportAmbiguityKind kind;

  /// The reading that [MathExportResult.node] uses.
  final MathExpression reading;

  /// The other accepted readings of the same place, most common first.
  final List<MathExpression> alternatives;

  /// The id of the AST node that is ambiguous, when one exists. For
  /// [MathExportAmbiguityKind.inverseNotation] that is the superscript, and for
  /// [MathExportAmbiguityKind.mixedNumber] the fraction.
  final String? nodeId;

  @override
  String toString() =>
      'MathExportAmbiguity($kind, node: $nodeId, read as: $reading, '
      'alternatives: $alternatives)';
}

/// The result of a conversion.
@immutable
final class MathExportResult {
  /// Creates a result with an optional [node], any [errors] and any
  /// [ambiguities].
  MathExportResult({
    this.node,
    List<MathExportError> errors = const <MathExportError>[],
    List<MathExportAmbiguity> ambiguities = const <MathExportAmbiguity>[],
  }) : errors = List<MathExportError>.unmodifiable(errors),
       ambiguities = List<MathExportAmbiguity>.unmodifiable(ambiguities);

  /// The exported statement or expression, or null when [errors] is not empty.
  final MathExportNode? node;

  /// The collected failures.
  final List<MathExportError> errors;

  /// The places that have more than one accepted reading, an inner one before
  /// the one around it. Empty when the conversion failed.
  final List<MathExportAmbiguity> ambiguities;

  /// Whether the conversion produced a node with no errors.
  bool get isSuccess => errors.isEmpty && node != null;
}
