// Part of the LaTeX codec library.
part of 'latex_codec.dart';

/// The parse children of [node] that can carry a source `loc`.
///
/// Macro expansion drops `loc` on the produced node but keeps it on the
/// argument atoms. Walking these children lets a sibling without `loc` be
/// bounded by the nearest *located descendant*, instead of swallowing a later
/// construct (e.g. the `^2` after `\not=`).
List<ParseNode> _locChildren(ParseNode node) {
  if (node is OrdGroupParseNode) return node.body;
  if (node is SupSubParseNode) {
    return <ParseNode>[
      if (node.base != null) node.base!,
      if (node.sup != null) node.sup!,
      if (node.sub != null) node.sub!,
    ];
  }
  if (node is FontParseNode) return <ParseNode>[node.body];
  if (node is StylingParseNode) return node.body;
  if (node is SizingParseNode) return node.body;
  if (node is ColorParseNode) return node.body;
  if (node is GenfracParseNode) return <ParseNode>[node.numer, node.denom];
  if (node is SqrtParseNode) {
    return <ParseNode>[if (node.index != null) node.index!, node.body];
  }
  if (node is OpParseNode) return node.body ?? const <ParseNode>[];
  if (node is LeftRightParseNode) return node.body;
  if (node is AccentBaseParseNode) return <ParseNode>[node.base];
  if (node is OverlineParseNode) return <ParseNode>[node.body];
  if (node is UnderlineParseNode) return <ParseNode>[node.body];
  if (node is HorizBraceParseNode) return <ParseNode>[node.base];
  if (node is HtmlMathmlParseNode) return node.mathml;
  if (node is MclassParseNode) return node.body;
  if (node is OperatorNameParseNode) return node.body;
  if (node is EncloseParseNode) return <ParseNode>[node.body];
  if (node is RaiseBoxParseNode) return <ParseNode>[node.body];
  if (node is VcenterParseNode) return <ParseNode>[node.body];
  if (node is PmbParseNode) return node.body;
  if (node is ArrayParseNode) {
    return <ParseNode>[
      for (final row in node.body)
        for (final cell in row) cell,
    ];
  }
  // The only group-like node with a list body is `text`: the sealed parse
  // hierarchy has no subtype for upstream KaTeX's `math` group (`$…$` inside
  // text mode parses as a styling node in this fork).
  if (node is TextParseNode) return node.body;
  return const <ParseNode>[];
}

/// KaTeX assigns macro-expanded tokens a `loc` whose lexer input is the macro
/// definition, not the user's document. Such an offset is meaningless as an
/// absolute source position, so it is rejected here.
int? _firstLocStart(ParseNode node, String text) {
  final loc = node.loc;
  if (loc != null && loc.input == text) return loc.start;
  int? best;
  for (final child in _locChildren(node)) {
    final start = _firstLocStart(child, text);
    if (start != null && (best == null || start < best)) best = start;
  }
  return best;
}

int? _lastLocEnd(ParseNode node, String text) {
  final loc = node.loc;
  if (loc != null && loc.input == text) return loc.end;
  int? best;
  for (final child in _locChildren(node)) {
    final end = _lastLocEnd(child, text);
    if (end != null && (best == null || end > best)) best = end;
  }
  return best;
}

bool _isSpaceChar(String char) =>
    char == ' ' || char == '\t' || char == '\n' || char == '\r';

/// Whether [text] is a run of prime tokens only (`'`, `''`, ...).
///
/// KaTeX gives each `'` a loc-less `\prime` parse node inside one SupSubNode.
/// The decoder represents that whole run as one ScriptNode, so source-gap
/// recovery must not emit the same primes a second time as a raw atom.
/// Whether [text] is only script markers/primes, which the enclosing
/// ScriptNode already represents (`^2`, `_i`, `x'`).
bool _isScriptOnlyGap(String text) =>
    text.isNotEmpty &&
    text.codeUnits.every(
      (code) => code == 0x27 || code == 0x5E || code == 0x5F,
    );

/// Whether [text] is a prime script written either as `''` or as the
/// encoder's `^{\prime\prime}` spelling.
bool _isPrimeScriptSource(String text) {
  final trimmed = text.replaceAll(' ', '');
  if (_isScriptOnlyGap(trimmed)) return true;
  final unmarked = trimmed.startsWith('^') ? trimmed.substring(1) : trimmed;
  final inner = unmarked.startsWith('{') && unmarked.endsWith('}')
      ? unmarked.substring(1, unmarked.length - 1)
      : unmarked;
  return RegExp(r'^(\\prime)+$').hasMatch(inner);
}

/// The `'''` source of a loc-less prime-run script parse node, or null.
String? _primeRunSource(ParseNode? child) {
  if (child is! OrdGroupParseNode ||
      child.body.isEmpty ||
      !child.body.every(
        (node) => node is TextOrdParseNode && node.text == r'\prime',
      )) {
    return null;
  }
  return "'" * child.body.length;
}

/// Number of leading `\prime` atoms in a script group.
///
/// Shorthand primes have no location of their own. Decode them explicitly and
/// let the remaining atoms use their own source spans; otherwise a transparent
/// braced remainder is mistaken for an opaque raw script.
int _leadingPrimeParseCount(ParseNode? child) {
  if (child is! OrdGroupParseNode) return 0;
  var count = 0;
  for (final node in child.body) {
    if (node is! TextOrdParseNode || node.text != r'\prime') break;
    count++;
  }
  return count;
}

/// Source bounds of a leading-prime superscript beginning at or after [from].
///
/// Shorthand prime atoms have no KaTeX location. Recover both the apostrophe
/// run and its optional remainder script from the source so a braced base or
/// enclosing fraction cannot absorb the remainder.
({int start, int end})? _leadingPrimeScriptSpan(
  String text,
  int from,
  int upper,
) {
  var i = from;
  while (i < upper && _isSpaceChar(text[i])) {
    i++;
  }
  if (i >= upper) return null;
  if (text[i] == "'") {
    final start = i;
    while (i < upper && text[i] == "'") {
      i++;
    }
    var j = i;
    while (j < upper && _isSpaceChar(text[j])) {
      j++;
    }
    if (j < upper && text[j] == '^') {
      final remainder = LatexCodec._scriptAtom(text, j + 1);
      if (remainder.end > j + 1 && remainder.end <= upper) {
        return (start: start, end: remainder.end);
      }
    }
    return (start: start, end: i);
  }
  if (text[i] == '^' && i + 1 < upper && text[i + 1] == '{') {
    final end = LatexCodec._matchingBraceEnd(text, i + 1);
    if (end > i + 1 && end < upper) {
      final inner = text.substring(i + 2, end);
      if (_leadingPrimeTokenRun(inner).count > 0) {
        return (start: i, end: end + 1);
      }
    }
  }
  return null;
}

/// The source span of a prime script's remainder, recovered from the script
/// group's own slice when KaTeX dropped the remainder node's location.
///
/// Macro-expanded tokens (`\,`, `\quad`, `\mathop`, fonts) carry no `loc`, so
/// their slice cannot be narrowed. The group still has one; strip its outer
/// braces and the leading `\prime` run to bound the remainder exactly.
_SourceSpan? _verbatimScriptRemainderSpan(
  _SourceSpan? span,
  OrdGroupParseNode group,
) {
  if (span == null) return null;
  final loc = group.loc;
  if (loc == null || loc.input != span.text) return null;
  if (loc.start < span.start || loc.end > span.end) return null;
  var start = loc.start;
  var end = loc.end;
  if (start < end && span.text[start] == '{') start++;
  if (end > start && span.text[end - 1] == '}') end--;
  if (end <= start) return null;
  final run = _leadingPrimeTokenRun(span.text.substring(start, end));
  if (run.count == 0) return null;
  var remainderStart = start + run.end;
  while (remainderStart < end && _sliceIsSpace(span.text[remainderStart])) {
    remainderStart++;
  }
  while (end > remainderStart && _sliceIsSpace(span.text[end - 1])) {
    end--;
  }
  if (end <= remainderStart) return null;
  return span.narrow(remainderStart, end);
}

/// Whether [child] is a mixed prime script written as one explicit group.
bool _explicitPrimeGroupSource(ParseNode? child, _SourceSpan? span) {
  if (child is! OrdGroupParseNode || span == null) return false;
  final primes = _leadingPrimeParseCount(child);
  if (primes == 0 || primes == child.body.length) return false;
  final loc = child.loc;
  if (loc == null ||
      loc.input != span.text ||
      loc.start < span.start ||
      loc.end > span.end ||
      span.text[loc.start] != '{') {
    return false;
  }
  // `x'^{\prime\alpha}` mixes apostrophe shorthand with an explicit group.
  // Treating it as one explicit group would re-encode as `^{\prime\prime…}`
  // and change the canonical token sequence; the leading apostrophe keeps the
  // shorthand spelling authoritative.
  var i = loc.start - 1;
  while (i >= span.start &&
      (_sliceIsSpace(span.text[i]) || span.text[i] == '^')) {
    i--;
  }
  if (i >= span.start && span.text[i] == "'") return false;
  return true;
}

/// Number of primes in a script source accepted by [_isPrimeScriptSource].
int _primeRunCount(String text) {
  final trimmed = text.replaceAll(' ', '');
  if (_isScriptOnlyGap(trimmed)) {
    return trimmed.codeUnits.where((code) => code == 0x27).length;
  }
  final unmarked = trimmed.startsWith('^') ? trimmed.substring(1) : trimmed;
  final inner = unmarked.startsWith('{') && unmarked.endsWith('}')
      ? unmarked.substring(1, unmarked.length - 1)
      : unmarked;
  return RegExp(r'\\prime').allMatches(inner).length;
}

bool _isLetterChar(String char) {
  final code = char.codeUnitAt(0);
  return (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);
}
