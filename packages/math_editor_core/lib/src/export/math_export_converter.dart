import '../model/ast.dart';
import '../model/math_document.dart';
import '../model/symbol_registry.dart';
import 'export_function_names.dart';
import 'export_options.dart';
import 'export_tree.dart';

part 'export_bigop_parser.dart';
part 'export_conversion_items.dart';
part 'export_expression_calls.dart';
part 'export_expression_parser.dart';
part 'export_expression_structures.dart';
part 'export_statement_parser.dart';

/// Converts a visual [MathDocument] into the neutral export tree.
///
/// The converter never re-parses LaTeX. It reads the structured AST and the
/// [MathSymbolRegistry] to recover operator identities, precedence, relations,
/// scripts and argument runs. Every failure carries the id of the AST node that
/// caused it.
final class MathExportConverter {
  /// Creates a converter using [registry] (defaults to the shipped table).
  ///
  /// The converter snapshots host names so later mutations cannot change
  /// the interpretation of an existing document.
  MathExportConverter({
    MathSymbolRegistry? registry,
    this.options = const MathExportOptions(),
  }) : registry = registry ?? MathSymbolRegistry.standard,
       _snapshot = options.copyWith();

  /// The symbol identity table.
  final MathSymbolRegistry registry;

  /// Original host options. Conversion uses the construction-time snapshot.
  final MathExportOptions options;
  final MathExportOptions _snapshot;

  /// Converts [document] according to [options.entryPoint].
  MathExportResult convertDocument(MathDocument document) =>
      _Conversion(this).convertDocument(document);

  /// Converts a single root [slot].
  MathExportResult convertSlot(MathSlot slot) =>
      _Conversion(this).convertSlot(slot);

  /// Converts a single [node] as a value.
  MathExportResult convertNode(MathNode node) =>
      _Conversion(this).convertSlot(MathSlot(<MathNode>[node]));
}

final class _Conversion {
  _Conversion(this.converter)
    : registry = converter.registry,
      options = converter._snapshot;

  final MathExportConverter converter;
  final MathSymbolRegistry registry;
  final MathExportOptions options;
  final List<MathExportError> errors = <MathExportError>[];

  /// By node id: a construct that is read twice is one ambiguity.
  final Map<String?, MathExportAmbiguity> _ambiguities =
      <String?, MathExportAmbiguity>{};

  void ambiguity(MathExportAmbiguity ambiguity) =>
      _ambiguities[ambiguity.nodeId] = ambiguity;

  MathExportResult convertDocument(MathDocument document) =>
      convertSlot(document.root);

  MathExportResult convertSlot(MathSlot slot) {
    final items = _readItems(slot.children);
    if (errors.isNotEmpty) return MathExportResult(errors: errors);
    MathExportNode? node;
    switch (options.entryPoint) {
      case MathExportEntryPoint.expression:
        node = _convertExpression(items);
      case MathExportEntryPoint.statement:
      case MathExportEntryPoint.auto:
        node = _convertStatement(items);
    }
    if (errors.isEmpty && node == null) {
      error(
        MathExportErrorCode.unsupportedConstruct,
        'The converter produced no node',
      );
    }
    if (errors.isNotEmpty) return MathExportResult(errors: errors);
    return MathExportResult(
      node: node,
      ambiguities: _ambiguities.values.toList(),
    );
  }

  void error(
    MathExportErrorCode code,
    String message, {
    String? nodeId,
    String? slotOwnerId,
    int? slotIndex,
  }) {
    errors.add(
      MathExportError(
        code: code,
        message: message,
        nodeId: nodeId,
        slotOwnerId: slotOwnerId,
        slotIndex: slotIndex,
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Expressions
  // ---------------------------------------------------------------------

  MathExpression? _convertExpression(List<_Item> items) {
    if (items.isEmpty) {
      if (errors.isEmpty) {
        error(
          MathExportErrorCode.emptySlot,
          'The document is empty',
          slotOwnerId: null,
        );
      }
      return null;
    }
    for (final item in items) {
      if (item is _RelationItem) {
        error(
          MathExportErrorCode.statementInExpression,
          'A relation needs statement entry',
          nodeId: item.nodeId,
        );
        return null;
      }
    }
    final parser = _ExpressionParser(this, items);
    final expression = parser.parseExpression();
    if (expression == null) return null;
    if (!parser.isAtEnd) {
      final leftover = parser.peek!;
      error(
        MathExportErrorCode.unexpectedToken,
        'Unexpected "${leftover.label}"',
        nodeId: leftover.nodeId,
      );
      return null;
    }
    return expression;
  }

  MathExpression? _parseSlot(MathSlot slot, String ownerId, int slotIndex) {
    if (slot.isEmpty) {
      if (errors.isEmpty) {
        error(
          MathExportErrorCode.emptySlot,
          'Required slot $slotIndex is empty',
          nodeId: ownerId,
          slotOwnerId: ownerId,
          slotIndex: slotIndex,
        );
      }
      return null;
    }
    final items = _readItems(slot.children);
    if (items.isEmpty) {
      if (errors.isEmpty) {
        error(
          MathExportErrorCode.emptySlot,
          'Required slot $slotIndex is empty',
          nodeId: ownerId,
          slotOwnerId: ownerId,
          slotIndex: slotIndex,
        );
      }
      return null;
    }
    final parser = _ExpressionParser(this, items);
    final expression = parser.parseExpression();
    if (expression == null) return null;
    if (!parser.isAtEnd) {
      final leftover = parser.peek!;
      error(
        MathExportErrorCode.unexpectedToken,
        'Unexpected "${leftover.label}" in slot $slotIndex',
        nodeId: leftover.nodeId,
        slotOwnerId: ownerId,
        slotIndex: slotIndex,
      );
      return null;
    }
    return expression;
  }

  MathExpression? _parseItemExpression(
    List<_Item> items, {
    required String nodeId,
  }) {
    if (items.isEmpty) {
      if (errors.isEmpty) {
        error(
          MathExportErrorCode.emptySlot,
          'An expression is empty',
          nodeId: nodeId,
        );
      }
      return null;
    }
    final parser = _ExpressionParser(this, items);
    final expression = parser.parseExpression();
    if (expression == null) return null;
    if (!parser.isAtEnd) {
      final leftover = parser.peek!;
      error(
        MathExportErrorCode.unexpectedToken,
        'Unexpected "${leftover.label}"',
        nodeId: leftover.nodeId,
      );
      return null;
    }
    return expression;
  }

  static bool _isBinaryOperator(String value) =>
      value == '+' ||
      value == '-' ||
      value == '*' ||
      value == '/' ||
      value == r'\times' ||
      value == r'\cdot' ||
      value == r'\div';

  // ---------------------------------------------------------------------
  // Boundary value
  // ---------------------------------------------------------------------

  /// The registry canonical LaTeX for [value].
  String canonical(String value) => registry.canonicalize(value);

  /// A stable host-facing variable name.
  String variableName(String value) {
    final canonical = registry.canonicalize(value);
    final definition = registry.lookup(canonical);
    if (definition != null && definition.typedNames.isNotEmpty) {
      return definition.typedNames.first;
    }
    if (canonical.startsWith(r'\')) return canonical.substring(1);
    return canonical;
  }
}
