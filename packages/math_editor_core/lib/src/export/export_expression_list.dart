/// Declared graphing functions across expression rows.
///
/// A graphing host usually keeps one `MathDocument` per expression row:
/// one row defines `f(x) = x^2` and another row calls `f(2)`. The
/// single-document [MathExportConverter] can only honour that when the
/// host already knows the defined names and passes them through
/// [MathExportOptions.userFunctionNames]. [MathExpressionListExporter]
/// removes that bookkeeping: every call scans all rows first for
/// `name(parameters) = body` headers, then converts every row with the
/// discovered names added (see [MathExportOptions.withDeclaredFunctions]).
/// Because the scan runs on each call over the documents it is given,
/// forward references resolve, and editing a definition's name or
/// parameters — or removing its row — is reflected by the next export.
///
/// Typical host use (one result per row, aligned by index):
///
/// ```dart
/// final exporter = MathExpressionListExporter();
/// final result = exporter.exportDocuments(documents);
/// for (var row = 0; row < documents.length; row++) {
///   final converted = result.rows[row];
///   if (converted.isSuccess) {
///     evaluate(converted.node!);
///   } else {
///     markErrors(converted.errors); // node ids belong to row `row`
///   }
/// }
/// for (final diagnostic in result.diagnostics) {
///   report(diagnostic); // duplicate definitions and arity mismatches
/// }
/// ```
///
/// Recognition is deliberately the converter's own: only a header the
/// converter can read as a call (a plain symbol such as `f`, or a
/// `\operatorname{...}` name) followed by one parenthesized group and `=`
/// declares a function. A name that is never declared stays a variable,
/// so `x(x+1)` remains the implicit product `x * (x + 1)` and `2(x+1)`
/// stays numeric multiplication. Built-in names (`\sin`, `\log`, ...)
/// never declare over their built-in meaning.
library;

import 'package:meta/meta.dart';

import '../model/ast.dart';
import '../model/math_document.dart';
import '../model/symbol_registry.dart';
import 'export_function_names.dart';
import 'export_options.dart';
import 'export_tree.dart' show MathFunctionKind;
import 'math_export_converter.dart';

/// One syntactic `name(parameters) = body` header found in an expression
/// row.
///
/// A declaration is a header candidate: conversion of its row may still
/// fail (an empty body, a parameter that is not a plain variable), in
/// which case the row's [MathExportResult.errors] say why. Names callable
/// from other rows come from these headers whether or not the defining
/// row converted cleanly, so a row being typed (`f(x) =` with no body yet)
/// already makes `f` callable elsewhere.
///
/// [parameters] holds the exported name of each plain-variable parameter,
/// in order. The empty string marks a parameter segment that is not a
/// plain variable; the converter reports it on the defining row.
@immutable
final class MathDeclaredFunction {
  /// Creates a declaration found in row [rowIndex].
  ///
  /// [nodeId] is the id of the head symbol (or function node) that carries
  /// [name]; hosts use it to mark the definition in the editor.
  MathDeclaredFunction({
    required this.name,
    required List<String> parameters,
    required this.rowIndex,
    required this.nodeId,
  }) : parameters = List<String>.unmodifiable(parameters);

  /// The declared function name, without a leading backslash.
  final String name;

  /// Parameter names in declaration order (see the class doc for the
  /// empty-string marker).
  final List<String> parameters;

  /// Zero-based index of the row that carries this header.
  final int rowIndex;

  /// Id of the AST node that starts the header.
  final String nodeId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathDeclaredFunction &&
          other.name == name &&
          other.rowIndex == rowIndex &&
          other.nodeId == nodeId &&
          _stringsEqual(other.parameters, parameters);

  @override
  int get hashCode =>
      Object.hash(name, rowIndex, nodeId, Object.hashAll(parameters));

  @override
  String toString() =>
      'MathDeclaredFunction($name(${parameters.join(', ')}), '
      'row: $rowIndex, node: $nodeId)';
}

/// Why an expression-list export produced a list-level diagnostic.
///
/// Row-local conversion failures stay in [MathExportResult.errors]; these
/// codes cover facts that only make sense across rows.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathExpressionListDiagnosticCode {
  const MathExpressionListDiagnosticCode._(this.name);

  /// The same function name is defined by more than one row.
  static const MathExpressionListDiagnosticCode duplicateFunction =
      MathExpressionListDiagnosticCode._('duplicateFunction');

  /// A call passes a different number of arguments than the (first,
  /// unambiguous) declaration of that function.
  static const MathExpressionListDiagnosticCode functionArityMismatch =
      MathExpressionListDiagnosticCode._('functionArityMismatch');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathExpressionListDiagnosticCode.$name';
}

/// A cross-row problem in an expression list, such as a duplicate
/// definition or a call with the wrong number of arguments.
@immutable
final class MathExpressionListDiagnostic {
  /// Creates a diagnostic in row [rowIndex] about [functionName].
  const MathExpressionListDiagnostic({
    required this.code,
    required this.message,
    required this.rowIndex,
    required this.functionName,
    this.nodeId,
  });

  /// The failure category.
  final MathExpressionListDiagnosticCode code;

  /// A human-readable description naming the expected shape.
  final String message;

  /// Zero-based index of the row carrying the offending node.
  final int rowIndex;

  /// The function the diagnostic is about.
  final String functionName;

  /// Id of the AST node that caused it (the later definition head, or the
  /// call head), when one exists.
  final String? nodeId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathExpressionListDiagnostic &&
          other.code == code &&
          other.message == message &&
          other.rowIndex == rowIndex &&
          other.functionName == functionName &&
          other.nodeId == nodeId;

  @override
  int get hashCode =>
      Object.hash(code, message, rowIndex, functionName, nodeId);

  @override
  String toString() =>
      'MathExpressionListDiagnostic($code, row: $rowIndex, '
      'node: $nodeId, $message)';
}

/// The outcome of exporting a list of expression rows together.
@immutable
final class MathExpressionListExportResult {
  /// Creates a result from per-row conversions, declarations and
  /// list-level diagnostics. All lists are copied unmodifiable.
  MathExpressionListExportResult({
    required List<MathExportResult> rows,
    required List<MathDeclaredFunction> declarations,
    required List<MathExpressionListDiagnostic> diagnostics,
  }) : rows = List<MathExportResult>.unmodifiable(rows),
       declarations = List<MathDeclaredFunction>.unmodifiable(declarations),
       diagnostics = List<MathExpressionListDiagnostic>.unmodifiable(
         diagnostics,
       );

  /// The empty result, for a host that has no rows yet.
  const MathExpressionListExportResult.empty()
    : rows = const <MathExportResult>[],
      declarations = const <MathDeclaredFunction>[],
      diagnostics = const <MathExpressionListDiagnostic>[];

  /// One conversion result per input row, aligned by index. A failed row
  /// has a null node and its own errors; it never suppresses other rows.
  final List<MathExportResult> rows;

  /// Every syntactic definition header found, in row order (see
  /// [MathDeclaredFunction]).
  final List<MathDeclaredFunction> declarations;

  /// Duplicate-definition and arity diagnostics across rows.
  final List<MathExpressionListDiagnostic> diagnostics;

  /// The distinct declared function names.
  Set<String> get declaredFunctionNames =>
      Set<String>.unmodifiable(<String>{for (final d in declarations) d.name});

  /// Whether any row failed to convert.
  bool get hasRowErrors => rows.any((row) => row.errors.isNotEmpty);

  /// Whether every row converted and no diagnostics were produced.
  bool get isSuccess =>
      diagnostics.isEmpty && rows.every((row) => row.isSuccess);

  /// The conversion result for [rowIndex]. Throws a [RangeError] when the
  /// index is outside the exported rows.
  MathExportResult resultAt(int rowIndex) => rows[rowIndex];
}

/// Exports a list of expression rows, resolving functions declared in any
/// row (including later rows) in every other row.
///
/// The exporter is stateless between calls: [declaredFunctionsIn] and
/// [exportDocuments] re-scan the documents they are given, so edits and
/// row removals take effect on the next call with no invalidation step.
/// Construction snapshots [options] exactly like [MathExportConverter], so
/// mutating a caller-owned name set afterwards cannot leak into a later
/// export; build a new exporter to pick up new host names.
final class MathExpressionListExporter {
  /// Creates an exporter using [registry] (defaults to the shipped table)
  /// and host [options].
  MathExpressionListExporter({
    MathSymbolRegistry? registry,
    this.options = const MathExportOptions(),
  }) : registry = registry ?? MathSymbolRegistry.standard,
       _snapshot = options.copyWith();

  /// The symbol identity table.
  final MathSymbolRegistry registry;

  /// Original host options. Exports use the construction-time snapshot.
  final MathExportOptions options;
  final MathExportOptions _snapshot;

  /// Scans [documents] for `name(parameters) = body` headers without
  /// converting anything, in row order.
  List<MathDeclaredFunction> declaredFunctionsIn(List<MathDocument> documents) {
    final found = <MathDeclaredFunction>[];
    for (var row = 0; row < documents.length; row++) {
      final declaration = _scanDefinition(documents[row], row);
      if (declaration != null) found.add(declaration);
    }
    return List<MathDeclaredFunction>.unmodifiable(found);
  }

  /// Converts every row in [documents] with the functions declared across
  /// the list added to the host options.
  ///
  /// Row results align with the input by index and fail independently.
  /// [MathExpressionListExportResult.diagnostics] additionally reports
  /// duplicate definitions and, for unambiguous declarations, calls whose
  /// argument count differs from the declaration.
  MathExpressionListExportResult exportDocuments(List<MathDocument> documents) {
    final declarations = declaredFunctionsIn(documents);
    final names = <String>{
      for (final declaration in declarations) declaration.name,
    };
    final converter = MathExportConverter(
      registry: registry,
      options: _snapshot.withDeclaredFunctions(names),
    );
    final rows = <MathExportResult>[
      for (final document in documents) converter.convertDocument(document),
    ];
    final diagnostics = <MathExpressionListDiagnostic>[
      ..._duplicateDiagnostics(declarations),
      ..._arityDiagnostics(documents, declarations),
    ];
    return MathExpressionListExportResult(
      rows: rows,
      declarations: declarations,
      diagnostics: diagnostics,
    );
  }

  // ---------------------------------------------------------------------
  // Definition scanning
  // ---------------------------------------------------------------------

  /// Names the converter would never read as a host call head, mirroring
  /// the semantic and specially handled names in
  /// `export_expression_calls.dart`. The converter stays authoritative:
  /// excluding a name here only affects whether it is reported as
  /// declared, never how a row converts.
  late final Set<String> _nonDeclarableNames = <String>{
    ...registry.builtInFunctionNames,
    for (final kind in MathFunctionKind.values) kind.name,
    ...semanticFunctions.keys,
    'log',
    'ln',
    'exp',
    'mod',
    'root',
    'sqrt',
    'factorial',
  };

  String _canonical(String value) => registry.canonicalize(value);

  static bool _isOpenValue(String value) =>
      value == '(' ||
      value == '[' ||
      value == r'\{' ||
      value == r'\lbrace' ||
      value == r'\langle' ||
      value == r'\lceil' ||
      value == r'\lfloor';

  static bool _isCloseValue(String value) =>
      value == ')' ||
      value == ']' ||
      value == r'\}' ||
      value == r'\rbrace' ||
      value == r'\rangle' ||
      value == r'\rceil' ||
      value == r'\rfloor';

  static String? _matchingClose(String open) => switch (open) {
    '(' => ')',
    '[' => ']',
    r'\{' => r'\}',
    r'\lbrace' => r'\rbrace',
    r'\langle' => r'\rangle',
    r'\lceil' => r'\rceil',
    r'\lfloor' => r'\rfloor',
    _ => null,
  };

  /// The exported call name for a plain symbol head, or null when the
  /// converter could not read it as a call name.
  String? _declaredSymbolName(SymbolNode node) {
    if (node.kind != SymbolKind.variable) return null;
    final canonical = _canonical(node.value);
    if (canonical.isEmpty || canonical.startsWith(r'\')) return null;
    if (canonical == '.' || isNumericSymbolText(canonical)) return null;
    final definition = registry.lookup(canonical);
    if (definition != null &&
        definition.category != MathSymbolCategory.variable) {
      return null;
    }
    if (_nonDeclarableNames.contains(canonical)) return null;
    return canonical;
  }

  /// A stable host-facing variable name, mirroring the converter's.
  String _variableName(String canonical) {
    final definition = registry.lookup(canonical);
    if (definition != null && definition.typedNames.isNotEmpty) {
      return definition.typedNames.first;
    }
    if (canonical.startsWith(r'\')) return canonical.substring(1);
    return canonical;
  }

  MathDeclaredFunction? _scanDefinition(MathDocument document, int rowIndex) {
    final children = document.root.children;
    var depth = 0;
    int? equalsIndex;
    for (var i = 0; i < children.length; i++) {
      final node = children[i];
      if (node is! SymbolNode) continue;
      final value = _canonical(node.value);
      if (_isOpenValue(value)) {
        depth++;
      } else if (_isCloseValue(value)) {
        if (depth > 0) depth--;
      } else if (depth == 0 && value == '=') {
        equalsIndex = i;
        break;
      }
    }
    if (equalsIndex == null || equalsIndex == 0) return null;
    final left = children.sublist(0, equalsIndex);
    final head = left.first;
    final String name;
    if (head is SymbolNode) {
      final declared = _declaredSymbolName(head);
      if (declared == null) return null;
      name = declared;
    } else if (head is FunctionNode) {
      if (_nonDeclarableNames.contains(head.name)) return null;
      name = head.name;
    } else {
      return null;
    }
    if (left.length < 2) return null;
    final parameters = _headerParameters(left);
    if (parameters == null) return null;
    return MathDeclaredFunction(
      name: name,
      parameters: parameters,
      rowIndex: rowIndex,
      nodeId: head.id,
    );
  }

  /// The parameter names of the parenthesized group at `left[1]`, or null
  /// when that group does not end the header's left side exactly (a script
  /// or trailing factor after the group makes it an expression, not a
  /// definition).
  List<String>? _headerParameters(List<MathNode> left) {
    final group = left[1];
    if (group is DelimiterNode) {
      if (left.length != 2 || group.left != '(' || group.right != ')') {
        return null;
      }
      return _parameterNames(group.body.children);
    }
    if (group is SymbolNode && _canonical(group.value) == '(') {
      final close = _matchingCloseIndex(left, 1);
      if (close == null || close != left.length - 1) return null;
      return _parameterNames(left.sublist(2, close));
    }
    return null;
  }

  /// The index of the closer matching the opener at [openIndex], honouring
  /// nested flat delimiters, or null when there is none.
  int? _matchingCloseIndex(List<MathNode> nodes, int openIndex) {
    final stack = <String>[];
    for (var i = openIndex; i < nodes.length; i++) {
      final node = nodes[i];
      if (node is! SymbolNode) continue;
      final value = _canonical(node.value);
      final close = _matchingClose(value);
      if (close != null) {
        stack.add(close);
      } else if (_isCloseValue(value)) {
        if (stack.isEmpty || stack.last != value) return null;
        stack.removeLast();
        if (stack.isEmpty) return i;
      }
    }
    return null;
  }

  List<String> _parameterNames(List<MathNode> nodes) {
    if (nodes.isEmpty) return const <String>[];
    return <String>[
      for (final segment in _splitTopLevel(nodes)) _plainVariableName(segment),
    ];
  }

  /// The variable name of a segment that is exactly one variable symbol,
  /// or the empty-string marker for any other segment.
  String _plainVariableName(List<MathNode> segment) {
    if (segment.length != 1) return '';
    final node = segment.single;
    if (node is! SymbolNode || node.kind != SymbolKind.variable) return '';
    final canonical = _canonical(node.value);
    if (canonical.isEmpty || canonical == '.') return '';
    return _variableName(canonical);
  }

  /// Splits [nodes] on top-level commas, skipping the separators. Nested
  /// flat delimiters keep their commas inside the current segment.
  List<List<MathNode>> _splitTopLevel(List<MathNode> nodes) {
    final segments = <List<MathNode>>[<MathNode>[]];
    var depth = 0;
    for (final node in nodes) {
      if (node is SymbolNode) {
        final value = _canonical(node.value);
        if (_isOpenValue(value)) depth++;
        if (value == ',' && depth == 0) {
          segments.add(<MathNode>[]);
          continue;
        }
        if (_isCloseValue(value) && depth > 0) depth--;
      }
      segments.last.add(node);
    }
    return segments;
  }

  // ---------------------------------------------------------------------
  // Diagnostics
  // ---------------------------------------------------------------------

  List<MathExpressionListDiagnostic> _duplicateDiagnostics(
    List<MathDeclaredFunction> declarations,
  ) {
    final firstByName = <String, MathDeclaredFunction>{};
    final diagnostics = <MathExpressionListDiagnostic>[];
    for (final declaration in declarations) {
      final first = firstByName[declaration.name];
      if (first == null) {
        firstByName[declaration.name] = declaration;
        continue;
      }
      diagnostics.add(
        MathExpressionListDiagnostic(
          code: MathExpressionListDiagnosticCode.duplicateFunction,
          message:
              'Function "${declaration.name}" is defined more than once '
              '(first definition in row ${first.rowIndex + 1})',
          rowIndex: declaration.rowIndex,
          functionName: declaration.name,
          nodeId: declaration.nodeId,
        ),
      );
    }
    return diagnostics;
  }

  List<MathExpressionListDiagnostic> _arityDiagnostics(
    List<MathDocument> documents,
    List<MathDeclaredFunction> declarations,
  ) {
    final signatures = <String, MathDeclaredFunction>{};
    final ambiguous = <String>{};
    for (final declaration in declarations) {
      final existing = signatures[declaration.name];
      if (existing == null) {
        signatures[declaration.name] = declaration;
      } else if (!_stringsEqual(existing.parameters, declaration.parameters)) {
        ambiguous.add(declaration.name);
      }
    }
    for (final name in ambiguous) {
      signatures.remove(name);
    }
    if (signatures.isEmpty) return const <MathExpressionListDiagnostic>[];
    final diagnostics = <MathExpressionListDiagnostic>[];
    final headByRow = {
      for (final declaration in declarations)
        declaration.rowIndex: declaration.nodeId,
    };
    for (var row = 0; row < documents.length; row++) {
      _visitSlot(
        documents[row].root,
        row,
        signatures,
        diagnostics,
        skipHeadId: headByRow[row],
      );
    }
    return diagnostics;
  }

  /// Walks every slot of a row looking for `name(...)` call heads whose
  /// name has an unambiguous declaration. A scripted head (`f^2(x)`) is
  /// not recognised: its script node sits between the head and the group.
  void _visitSlot(
    MathSlot slot,
    int rowIndex,
    Map<String, MathDeclaredFunction> signatures,
    List<MathExpressionListDiagnostic> diagnostics, {
    String? skipHeadId,
  }) {
    final children = slot.children;
    for (var i = 0; i < children.length; i++) {
      final node = children[i];
      if (skipHeadId != node.id) {
        _checkCallAt(children, i, rowIndex, signatures, diagnostics);
      }
      for (final childSlot in node.slots) {
        _visitSlot(childSlot, rowIndex, signatures, diagnostics);
      }
    }
  }

  void _checkCallAt(
    List<MathNode> children,
    int index,
    int rowIndex,
    Map<String, MathDeclaredFunction> signatures,
    List<MathExpressionListDiagnostic> diagnostics,
  ) {
    final head = children[index];
    final String? name;
    if (head is SymbolNode) {
      name = _declaredSymbolName(head);
    } else if (head is FunctionNode) {
      name = head.name;
    } else {
      return;
    }
    if (name == null) return;
    final signature = signatures[name];
    if (signature == null || index + 1 >= children.length) return;
    final group = children[index + 1];
    final int argumentCount;
    if (group is DelimiterNode && group.left == '(' && group.right == ')') {
      argumentCount = group.body.isEmpty
          ? 0
          : _splitTopLevel(group.body.children).length;
    } else if (group is SymbolNode && _canonical(group.value) == '(') {
      final close = _matchingCloseIndex(children, index + 1);
      if (close == null) return;
      final inner = children.sublist(index + 2, close);
      argumentCount = inner.isEmpty ? 0 : _splitTopLevel(inner).length;
    } else {
      return;
    }
    final expected = signature.parameters.length;
    if (argumentCount == expected) return;
    diagnostics.add(
      MathExpressionListDiagnostic(
        code: MathExpressionListDiagnosticCode.functionArityMismatch,
        message:
            'Function "$name" takes $expected argument(s) but this call '
            'has $argumentCount',
        rowIndex: rowIndex,
        functionName: name,
        nodeId: head.id,
      ),
    );
  }
}

bool _stringsEqual(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}
