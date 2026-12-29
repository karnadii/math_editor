// Part of the LaTeX codec library.
part of 'latex_codec.dart';

/// The exact source span of an `\operatorname{...}` / `\operatorname*{...}`
/// command, including its balanced argument.
///
/// KaTeX's `loc` for the operatorname node can cover only part of the command
/// (or the body), so trusting it split `\operatorname*{argmax}_x` into
/// `\operatorname*{`, `argmax}` and a script. Search the enclosing span for the
/// outermost command that owns this node and use its own argument, including
/// an unbraced argument and a trailing `\limits`/`\nolimits`. Returns null when
/// the node is not an operatorname or the command is not present in [span].
_SourceSpan? _operatorNameSpan(
  ParseNode node,
  _SourceSpan span, {
  int? lower,
  int? upper,
}) {
  if (node is! OperatorNameParseNode) return null;
  final text = span.text;
  final loc = node.loc;
  final from = lower ?? span.start;
  final limit = upper ?? span.end;
  final candidates = <_SourceSpan>[];
  // Longer command first: `\operatornamewithlimits` starts with
  // `\operatorname`, and the boundary check below would skip the prefix.
  for (final command in <String>[
    r'\operatornamewithlimits',
    r'\operatorname',
  ]) {
    var at = text.indexOf(command, from);
    while (at >= 0 && at + command.length <= limit) {
      final after = at + command.length;
      if (after >= limit || !_isLetterChar(text[after])) {
        final end = _operatorNameEnd(text, at, limit);
        if (end > after &&
            (loc == null || (loc.start >= at && loc.start <= end))) {
          candidates.add(span.narrow(at, end));
        }
      }
      at = text.indexOf(command, at + 1);
    }
  }
  if (candidates.isEmpty) return null;
  // A nested `\operatorname{\operatornamewithlimits{a}}` yields candidates
  // for both commands; the outermost start owns the whole construct. At the
  // same start the longer command wins, so sort by start then by width.
  candidates.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    return byStart != 0 ? byStart : b.end.compareTo(a.end);
  });
  return candidates.first;
}

/// End of an `\operatorname` command and its argument, bounded by [upper].
///
/// KaTeX accepts a braced argument, a single control word/symbol, or one
/// unbraced character. A trailing `\limits`/`\nolimits` belongs to the
/// operator. Returning only the command name (the old `_braceBalancedEnd`
/// result for an unbraced argument) split `\operatorname a` into an incomplete
/// command and a sibling atom, which rendered as an error box.
int _operatorNameEnd(String text, int commandStart, int upper) {
  var i = commandStart;
  if (i < upper && text[i] == r'\') {
    i++;
    if (i < upper && _isLetterChar(text[i])) {
      while (i < upper && _isLetterChar(text[i])) {
        i++;
      }
      if (i < upper && text[i] == '*') i++;
    } else if (i < upper) {
      i++;
    }
  }
  while (i < upper && _isSpaceChar(text[i])) {
    i++;
  }
  if (i >= upper) return i;
  if (text[i] == '{') {
    var depth = 0;
    var j = i;
    while (j < upper) {
      final char = text[j];
      if (char == r'\' && j + 1 < upper) {
        j += 2;
        continue;
      }
      if (char == '{') depth++;
      if (char == '}') {
        depth--;
        if (depth == 0) {
          i = j + 1;
          break;
        }
      }
      j++;
    }
    if (depth != 0) return commandStart;
  } else if (text[i] == r'\') {
    i++;
    if (i < upper && _isLetterChar(text[i])) {
      while (i < upper && _isLetterChar(text[i])) {
        i++;
      }
    } else if (i < upper) {
      i++;
    }
  } else {
    final unit = text.codeUnitAt(i);
    final astral =
        unit >= 0xD800 &&
        unit <= 0xDBFF &&
        i + 1 < upper &&
        text.codeUnitAt(i + 1) >= 0xDC00 &&
        text.codeUnitAt(i + 1) <= 0xDFFF;
    i += astral ? 2 : 1;
  }
  var modifier = i;
  while (modifier < upper && _isSpaceChar(text[modifier])) {
    modifier++;
  }
  if (text.startsWith(r'\limits', modifier)) {
    return modifier + r'\limits'.length;
  }
  if (text.startsWith(r'\nolimits', modifier)) {
    return modifier + r'\nolimits'.length;
  }
  return i;
}

/// The *absolute* source span of [nodes[index]].
///
/// KaTeX drops `loc` on macro-generated nodes at every nesting depth (fonts,
/// accents, environments, ord groups...). Their real extent is recovered from
/// their nearest located descendants, expanded over the introducing command
/// and braces, then bounded by the nearest located siblings. The
/// enclosing span is not the node's own extent.
_SourceSpan _nodeSpan(List<ParseNode> nodes, int index, _SourceSpan span) {
  var from = span.start;
  for (var j = index - 1; j >= 0; j--) {
    final previous = _lastLocEnd(nodes[j], span.text);
    if (previous != null && previous >= span.start && previous <= span.end) {
      from = previous;
      break;
    }
  }
  final lowerBound = from;
  var to = span.end;
  int? siblingStart;
  for (var j = index + 1; j < nodes.length; j++) {
    final next = _firstLocStart(nodes[j], span.text);
    if (next != null && next >= span.start && next <= span.end) {
      siblingStart = next;
      to = next;
      break;
    }
  }
  final operatorName = _operatorNameSpan(
    nodes[index],
    span,
    lower: from,
    upper: siblingStart ?? span.end,
  );
  if (operatorName != null) return operatorName;
  final loc = nodes[index].loc;
  if (loc != null &&
      loc.input == span.text &&
      loc.start >= span.start &&
      loc.end <= span.end &&
      loc.end > loc.start) {
    return span.narrow(loc.start, loc.end);
  }
  final siblingTo = to;
  final node = nodes[index];
  // A command wrapper KaTeX cannot lower (`\mathrm{…}`, `\hat{…}`, nested
  // `\text{…}`, …) owns its command and braces. Recover its span from the
  // outermost command to the matching closer, bounded by the next sibling so
  // a following construct is never swallowed. Without this, the inner located
  // descendant bounds the span and the outer `\cmd{` / `}` become separate
  // raw atoms whose rendered dimensions do not match KaTeX.
  if (node is VerbParseNode) {
    final end = _verbLiteralEnd(span.text, from, siblingStart ?? span.end);
    if (end > from) return span.narrow(from, end);
  }
  if (_isSimpleOpaqueWrapper(node)) {
    final wrapperChildStart = _firstLocStart(node, span.text);
    if (wrapperChildStart != null &&
        wrapperChildStart > from &&
        wrapperChildStart <= to) {
      final outer = _outerWrapperStart(span.text, from, wrapperChildStart);
      if (outer >= from && outer < wrapperChildStart) from = outer;
    }
    final upper = siblingStart ?? span.end;
    final end = _braceBalancedEnd(span.text, from, upper);
    if (end > from && end <= upper) {
      return span.narrow(from, end);
    }
  }
  // `\left…\right` owns its delimiters and an environment owns its
  // `\begin{…}` / `\end{…}` wrapper; descendant expansion would bound either
  // node to its content and leak the wrapper as separate raw nodes.
  final base = node is SupSubParseNode ? node.base : null;
  if (node is LeftRightParseNode ||
      node is ArrayParseNode ||
      base is LeftRightParseNode ||
      base is ArrayParseNode) {
    // An environment or `\left…\right` group (including a delimited matrix)
    // owns its closing delimiter. End the slice there instead of at a
    // following sibling's first located atom, which can start mid-command
    // (e.g. the `i` in `\sum_i^n`) and leave part of that sibling in our slice.
    // Fall back to expanding over the sibling's command when the construct has
    // no explicit closer in range (bare `\begin{aligned}`).
    // A SupSubNode wrapping an environment owns the script that follows the
    // closer (`^T`, `_i`); clamping to the closer would drop it, so only clamp
    // when the node itself is the environment/delimiter group.
    final isScripted =
        node is SupSubParseNode &&
        (node.base is LeftRightParseNode || node.base is ArrayParseNode);
    final closeEnd = isScripted
        ? null
        : _closingDelimiterEnd(span.text, from, siblingTo);
    final end =
        closeEnd ??
        (node is ArrayParseNode && siblingStart != null
            ? _expandCommandStart(span.text, from, siblingStart)
            : to);
    return end > from ? span.narrow(from, end) : span;
  }

  final childStart = _firstLocStart(nodes[index], span.text);
  final childEnd = _lastLocEnd(nodes[index], span.text);
  // A script with no base (`^2`, `_i`, `{}^2`) owns its `^`/`_` marker and
  // empty base. Without this, gap recovery emitted the marker as a separate
  // raw atom and the script no longer rendered like direct KaTeX.
  if (node is SupSubParseNode && node.base == null && childStart != null) {
    var i = childStart;
    while (i > from &&
        (span.text[i - 1] == '^' ||
            span.text[i - 1] == '_' ||
            span.text[i - 1] == '{' ||
            span.text[i - 1] == '}' ||
            _isSpaceChar(span.text[i - 1]))) {
      i--;
    }
    if (i < childStart) from = i;
  }
  if (childStart == null && childEnd == null) {
    // A macro whose parse node carries no located descendant (e.g. `\not`).
    from = _expandStartForward(span.text, from, to);
  } else {
    if (childStart != null && childStart > from && childStart <= to) {
      from = _expandCommandStart(span.text, from, childStart);
    }
    if (childEnd != null && childEnd > from && childEnd <= to) {
      final expanded = _expandGroupEnd(span.text, childEnd, to);
      if (expanded > from && expanded <= to) to = expanded;
    }
  }
  // A composite `\mathop{…}` base has no loc, so a located script bounds the
  // SupSub start inside the wrapper. Expand over the introducing command so
  // the whole scripted operator stays one verbatim atom.
  if (node is SupSubParseNode) {
    final base = node.base;
    if (base is OpParseNode &&
        base.body != null &&
        base.body!.any((child) => child is OpParseNode)) {
      final outer = _outerWrapperStart(span.text, lowerBound, from);
      if (outer < from) from = outer;
    }
  }
  // Prime tokens have no `loc`. Recover the complete leading-prime script
  // (including an optional remainder) from the source so it reaches
  // `_decodeSupSub` instead of being dropped or absorbed by a located base.
  if (node is SupSubParseNode) {
    final baseLoc = node.base?.loc;
    final primeFrom = baseLoc != null && baseLoc.input == span.text
        ? baseLoc.end
        : to;
    final primeSpan = _leadingPrimeScriptSpan(span.text, primeFrom, siblingTo);
    if (primeSpan != null && primeSpan.end > to) to = primeSpan.end;
  }
  // `\mathop{a}\limits` has no located node for the modifier; keep it with
  // its operator instead of dropping it (or emitting it as a separate atom).
  for (final modifier in <String>[r'\nolimits', r'\limits']) {
    if (span.text.startsWith(modifier, to) &&
        to + modifier.length <= siblingTo) {
      to += modifier.length;
      break;
    }
  }
  return to > from ? span.narrow(from, to) : span;
}

/// Narrows a `{…}` group span to the source between its own braces.
///
/// An atom without a `loc` starts at its enclosing span. While that span still
/// held the braces of a transparent group, `\frac{\substack{a\\b}^2}{2}`
/// decoded into the raw atoms `{\substack{a\\b}` and `^2}`: deleting either
/// one left an unbalanced brace that could not be decoded again.
///
/// Returns [span] unchanged unless one balanced group covers all of it.
_SourceSpan _groupBodySpan(_SourceSpan span) {
  final text = span.text;
  var start = span.start;
  var end = span.end;
  while (start < end && _isSpaceChar(text[start])) {
    start++;
  }
  while (end > start && _isSpaceChar(text[end - 1])) {
    end--;
  }
  if (!_isBracedGroupSource(text.substring(start, end))) return span;
  // An empty group keeps its braces: there is no body source to narrow to.
  return end - start > 2 ? span.narrow(start + 1, end - 1) : span;
}

/// Narrows a `\left…\right` span to the source between its delimiters so a
/// loc-less body atom cannot swallow `\left(` or `\right)`.
_SourceSpan _delimiterBodySpan(_SourceSpan span) {
  final text = span.text;
  final left = text.indexOf(r'\left', span.start);
  if (left < span.start || left >= span.end) return span;
  var start = left + 5;
  while (start < span.end && _isSpaceChar(text[start])) {
    start++;
  }
  if (start < span.end && text[start] == '\\') {
    start++;
    while (start < span.end && _isLetterChar(text[start])) {
      start++;
    }
  } else if (start < span.end) {
    start++;
  }
  while (start < span.end && _isSpaceChar(text[start])) {
    start++;
  }
  final right = text.indexOf(r'\right', start);
  final end = right >= start && right < span.end ? right : span.end;
  return end > start ? span.narrow(start, end) : span;
}

/// Returns the offset of the `^`/`_` marker that introduces the script whose
/// located node starts at [scriptStart], or null when it cannot be found.
int? _scriptMarker(String text, int from, int scriptStart) {
  var i = scriptStart - 1;
  while (i >= from && (text[i] == ' ' || text[i] == '{' || text[i] == '}')) {
    i--;
  }
  if (i >= from && (text[i] == '^' || text[i] == '_')) return i;
  return null;
}
