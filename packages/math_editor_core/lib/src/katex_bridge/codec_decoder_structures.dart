// Part of the LaTeX codec library.
part of 'latex_codec.dart';

bool _isWholeSourceFallback(ParseNode node) {
  if (node is HtmlMathmlParseNode) return false;
  if ((node is FontParseNode && _upperVarGreekCommand(node) == null) ||
      node is StylingParseNode ||
      node is SizingParseNode ||
      node is ColorParseNode ||
      node is AccentBaseParseNode ||
      node is OverlineParseNode ||
      node is UnderlineParseNode ||
      node is HorizBraceParseNode ||
      node is HtmlParseNode ||
      node is HrefParseNode ||
      node is PhantomParseNode ||
      node is SmashParseNode ||
      node is LapParseNode ||
      node is EncloseParseNode ||
      node is RaiseBoxParseNode ||
      node is VcenterParseNode ||
      node is PmbParseNode ||
      node is MathChoiceParseNode ||
      node is IncludegraphicsParseNode ||
      node is VerbParseNode) {
    return true;
  }
  if (node is GenfracParseNode) {
    return !node.hasBarLine ||
        node.leftDelim != null ||
        node.rightDelim != null;
  }
  if (node is LeftRightParseNode) {
    return node.body.length == 1 &&
        node.body.first is ArrayParseNode &&
        _matrixEnvironment(node) == null;
  }
  if (node is ArrayParseNode) return _matrixEnvironment(node) == null;
  if (node.type == 'kern' || node is SpacingParseNode) return true;
  return false;
}

/// Returns the `\varΓ`…`\varΩ` command KaTeX encoded as [node], or null.
///
/// KaTeX expands `\varGamma` into `\mathit{\Gamma}` and drops the original
/// command name, so detection uses the font plus the body's Greek capital
/// command. These are letters, not a generic font command.
String? _upperVarGreekCommand(FontParseNode node) {
  if (node.font != 'mathit') return null;
  final body = node.body;
  if (body is! TextOrdParseNode) return null;
  final text = body.text;
  if (text.length < 2 || !text.startsWith('\\')) return null;
  final capital = text.codeUnitAt(1);
  if (capital < 0x41 || capital > 0x5A) return null;
  for (var i = 2; i < text.length; i++) {
    final code = text.codeUnitAt(i);
    if (code < 0x61 || code > 0x7A) return null;
  }
  return '\\var${text.substring(1)}';
}

/// Returns the structured matrix environment for [node], or null when the
/// node is an unsupported array construct that must stay a raw fallback.
///
/// KaTeX parses `matrix`/`aligned` as a bare [ArrayParseNode] and the delimited
/// matrix family as a [LeftRightParseNode] wrapping one. The layout flags let us
/// tell our matrix environments apart from `\begin{array}` (which keeps
/// `hskipBeforeAndAfter == true`) and from plain `\left(…\right)` groups.
String? _matrixEnvironment(ParseNode node) {
  if (node is ArrayParseNode) {
    if (node.colSeparationType == ColumnSeparationType.align) return 'aligned';
    if (node.hskipBeforeAndAfter == false && node.colSeparationType == null) {
      return 'matrix';
    }
    return null;
  }
  if (node is LeftRightParseNode &&
      node.body.length == 1 &&
      node.body.first is ArrayParseNode) {
    final array = node.body.first as ArrayParseNode;
    // Explicit \left(…\right) around an \begin{array} or an aligned/at
    // environment stays verbatim; only plain matrices map to the delimited
    // family.
    if (array.hskipBeforeAndAfter == true || array.colSeparationType != null) {
      return null;
    }
    final left = node.left;
    final right = node.right;
    if (left == '(' && right == ')') return 'pmatrix';
    if (left == '[' && right == ']') return 'bmatrix';
    if (left == r'\{' && right == '.') return 'cases';
    if (left == '|' && right == '|') return 'vmatrix';
    if (left == r'\Vert' && right == r'\Vert') return 'Vmatrix';
  }
  return null;
}

/// Converts a KaTeX array parse tree into a row-major [MatrixNode].
///
/// [node] is either a bare [ArrayParseNode] (`matrix`, `aligned`) or a
/// [LeftRightParseNode] wrapping one (the delimited family). Each KaTeX cell is a
/// `StylingNode(OrdGroupNode(body))`; only [inner] body atoms become editable
/// children, so the styling wrapper is transparent to the AST.
MathNode _decodeMatrix(
  ParseNode node,
  String environment,
  IdGenerator ids, {
  required bool textMode,
  _SourceSpan? span,
  required Map<String, String> sources,
}) {
  final array = node is LeftRightParseNode
      ? node.body.first as ArrayParseNode
      : node as ArrayParseNode;
  // KaTeX accepts an empty environment, but MatrixNode requires at least one
  // editable cell. Model the empty grid as one empty cell so it
  // stays a structured, editable node and decoding never throws.
  if (array.body.isEmpty || array.body.any((row) => row.isEmpty)) {
    return MatrixNode(
      id: ids.next(),
      environment: environment,
      rows: <List<MathSlot>>[
        <MathSlot>[MathSlot.empty],
      ],
    );
  }
  final rows = <List<MathSlot>>[];
  for (final row in array.body) {
    rows.add(<MathSlot>[
      for (final cell in row)
        MathSlot(
          _decodeMatrixCell(
            cell,
            ids,
            textMode: textMode,
            span: span,
            sources: sources,
          ),
        ),
    ]);
  }
  return MatrixNode(id: ids.next(), environment: environment, rows: rows);
}

List<MathNode> _decodeMatrixCell(
  ParseNode cell,
  IdGenerator ids, {
  required bool textMode,
  _SourceSpan? span,
  required Map<String, String> sources,
}) {
  ParseNode inner = cell;
  if (inner is StylingParseNode) {
    inner = inner.body.length == 1 ? inner.body.first : inner;
  }
  if (inner is OrdGroupParseNode) {
    // Aligned environments insert an empty group before odd cells; decoding
    // it yields no atoms, so it can be left in place harmlessly.
    return _decodeNodes(
      inner.body,
      ids,
      textMode: textMode,
      span: span,
      sources: sources,
      preserveExplicitGroup: false,
    );
  }
  return _decodeNodes(
    <ParseNode>[inner],
    ids,
    textMode: textMode,
    span: span,
    sources: sources,
    preserveExplicitGroup: false,
  );
}
