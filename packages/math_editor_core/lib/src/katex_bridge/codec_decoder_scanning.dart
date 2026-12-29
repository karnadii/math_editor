// Part of the LaTeX codec library.
part of 'latex_codec.dart';

/// Expands a child's start backwards over the braces and control word that
/// introduced it, so a macro-generated node's span includes its command.
///
/// Raw spans are absolute indices into the full source; at every nesting depth
/// the enclosing span is only a search bound, never the node's own extent.
int _expandCommandStart(String text, int lower, int childStart) {
  var i = childStart - 1;
  while (i >= lower) {
    final char = text[i];
    if (char == '{' ||
        char == '}' ||
        char == '^' ||
        char == '_' ||
        char == '*' ||
        _isSpaceChar(char)) {
      i--;
      continue;
    }
    if (char == r'\') {
      // A control symbol such as `\^` has no letter run to scan back over;
      // the backslash itself introduces this node's source.
      return i;
    }
    if (_isLetterChar(char)) {
      while (i >= lower && _isLetterChar(text[i])) {
        i--;
      }
      if (i >= lower && text[i] == '\\') {
        // `\limits`/`\nolimits` belong to the operator before them; keep
        // scanning back so `\sum\limits_i^n` starts at `\sum`.
        if (text.startsWith(r'\limits', i) ||
            text.startsWith(r'\nolimits', i)) {
          i--;
          continue;
        }
        return i;
      }
      // A letter run that is not a control word is an argument body (e.g.
      // `{red}` in `\color{red}{x}`); keep scanning back to the real command.
      i--;
      continue;
    }
    break;
  }
  // No introducing control word found: the first brace belongs to an
  // enclosing group, so the child itself is the tightest correct start.
  return childStart;
}

/// Skips a `\begin{env}`, `\end{env}` or `\\` token at [i].
int _skipSeparator(String text, int i, int upper) {
  if (i + 1 < upper && text[i + 1] == '\\') return i + 2;
  var j = i + 1;
  while (j < upper && _isLetterChar(text[j])) {
    j++;
  }
  if (j < upper && text[j] == '{') {
    j++;
    while (j < upper && text[j] != '}') {
      j++;
    }
    if (j < upper) j++;
  }
  return j;
}

/// Finds a control word that starts at or after [from] (e.g. the `\not` in
/// `\mathbb{R}\not=`, whose parse node has no located descendant at all).
/// Environment markers, `&` and row separators are skipped: a matrix cell's
/// first content is not the `\begin{pmatrix}` that introduced the table.
int _expandStartForward(String text, int from, int upper) {
  var i = from;
  while (i < upper) {
    if (text[i] == '\\') {
      if (text.startsWith(r'\begin', i) ||
          text.startsWith(r'\end', i) ||
          text.startsWith(r'\limits', i) ||
          text.startsWith(r'\nolimits', i) ||
          (i + 1 < upper && text[i + 1] == '\\')) {
        i = _skipSeparator(text, i, upper);
        continue;
      }
      return i;
    }
    i++;
  }
  return from;
}

/// Expands a descendant's end over the single `}` that closes its argument.
/// An [OrdGroupParseNode] descendant already carries its closing brace in `loc`,
/// so a second `}` here would belong to an enclosing group.
int _expandGroupEnd(String text, int childEnd, int upper) {
  if (childEnd > 0 && text[childEnd - 1] == '}') {
    // `\}` (an escaped brace) and `{}` (an empty group) are atoms whose own
    // closing `}` does not close the enclosing argument. Keep scanning for the
    // real closer: `\text{\{x\}}` and `\text{\foo{}}` would otherwise leak
    // their last `}` as a separate raw node.
    if (childEnd < 2) return childEnd;
    final before = text[childEnd - 2];
    if (before != '\\' && before != '{') return childEnd;
  }
  var i = childEnd;
  while (i < upper && _isSpaceChar(text[i])) {
    i++;
  }
  return i < upper && text[i] == '}' ? i + 1 : i;
}

/// Whether the command at [start] introduces a braced argument before
/// [upper]. `\limits` and other modifiers do not, and belong to the preceding
/// construct: the backward wrapper scan must stop at them.
bool _commandHasBracedArgument(String text, int start, int upper) {
  var j = start + 1;
  // Only control *words* introduce braced arguments. `\{` is one escaped-brace
  // atom: the brace after the backslash is part of the token, not an argument.
  if (j >= upper || !_isLetterChar(text[j])) return false;
  while (j < upper && _isLetterChar(text[j])) {
    j++;
  }
  // `\operatorname*` is one command with a starred form; the star sits between
  // the word and its argument.
  if (j < upper && text[j] == '*') j++;
  while (j < upper && _isSpaceChar(text[j])) {
    j++;
  }
  return j <= upper && j < text.length && text[j] == '{';
}

/// The start of the outermost wrapper command that introduced the located
/// descendant at [childStart], without crossing [lower] (the previous
/// sibling's end).
///
/// KaTeX drops `loc` on macro-generated wrappers (`\mathrm{…}`, `\hat{…}`,
/// nested `\text{…}`), so the only located node is an inner atom. Walking
/// backwards over commands and braces finds the command that owns the whole
/// construct instead of the innermost one; otherwise `\text{\text{x}}`
/// starts at the inner command and the outer `\text{` leaks as a raw gap.
/// Only commands with a braced argument are crossed, so a preceding
/// `\mathop{a}\limits` keeps its modifier.
int _outerWrapperStart(String text, int lower, int childStart) {
  var start = lower;
  var i = childStart - 1;
  while (i >= lower) {
    final char = text[i];
    if (_isSpaceChar(char) || char == '{' || char == '}') {
      i--;
      continue;
    }
    // A starred command (`\operatorname*{…}`) carries the star between the
    // command word and its argument; it belongs to the wrapper.
    if (char == '*') {
      i--;
      continue;
    }
    if (char == r'\') {
      if (!_commandHasBracedArgument(text, i, childStart)) break;
      start = i;
      i--;
      continue;
    }
    if (_isLetterChar(char)) {
      while (i >= lower && _isLetterChar(text[i])) {
        i--;
      }
      if (i >= lower && text[i] == r'\') {
        if (!_commandHasBracedArgument(text, i, childStart)) break;
        start = i;
        i--;
        continue;
      }
    }
    break;
  }
  return start;
}

/// End of the brace-balanced argument group(s) of the command at
/// [commandStart], bounded by [upper].
///
/// A wrapper's last located descendant can end inside its argument (e.g. the
/// `2` in `\mathrm{b^{2}}`), so expanding by a single brace leaves the outer
/// `}` as a separate raw fragment. Scanning from the command to the matching
/// closer keeps the wrapper one construct with balanced delimiters.
int _braceBalancedEnd(String text, int commandStart, int upper) {
  var i = commandStart;
  if (i < upper && text[i] == r'\') {
    i++;
    if (i < upper && _isLetterChar(text[i])) {
      while (i < upper && _isLetterChar(text[i])) {
        i++;
      }
      // Include the starred form (`\operatorname*{…}`) before its argument.
      if (i < upper && text[i] == '*') i++;
    } else if (i < upper) {
      i++;
    }
  }
  var end = i;
  while (true) {
    while (end < upper && _isSpaceChar(text[end])) {
      end++;
    }
    if (end >= upper || text[end] != '{') break;
    var depth = 0;
    var j = end;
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
          end = j + 1;
          break;
        }
      }
      j++;
    }
    if (depth != 0) break;
  }
  return end;
}

/// End of a `\verb`/`\verb*` literal beginning at or after [start].
///
/// A verbatim region is terminated by its own delimiter character, not by a
/// braced argument. Bounding it with [_braceBalancedEnd] left the body as a
/// second raw fragment, so the lowered box differed from a direct KaTeX
/// render.
int _verbLiteralEnd(String text, int start, int upper) {
  var i = start;
  while (i < upper && _isSpaceChar(text[i])) {
    i++;
  }
  if (!text.startsWith(r'\verb', i)) return start;
  var j = i + r'\verb'.length;
  if (j < upper && text[j] == '*') j++;
  if (j >= upper || _isLetterChar(text[j])) return start;
  final delimiter = text[j];
  final close = text.indexOf(delimiter, j + 1);
  return close >= j + 1 && close < upper ? close + 1 : start;
}

/// Whether [node] owns one command with braced argument(s) that KaTeX cannot
/// lower into structured atoms. These wrappers must keep their whole source in
/// one node; a span bounded by an inner located descendant emits unbalanced
/// raw fragments. `\left…\right`, environments, fractions, spacing and kerns
/// have their own span logic and are excluded.
bool _isSimpleOpaqueWrapper(ParseNode node) {
  if (node is LeftRightParseNode ||
      node is ArrayParseNode ||
      node is GenfracParseNode ||
      node is SpacingParseNode ||
      node.type == 'kern') {
    return false;
  }
  // `\operatorname{...}` now decodes to a FunctionNode, so it is not a raw
  // fallback, but its source span still has to cover the command and its
  // balanced argument. Without this, an empty or nested body inherits the
  // enclosing span and the raw fallback swallows (or splits) the construct.
  if (node is OperatorNameParseNode) return true;
  // `math` is unreachable with this fork: no ParseNode reports it (`$…$`
  // parses as a styling node), but the check is kept for upstream parity.
  if (node.type == 'text' || node.type == 'math') return true;
  return _isWholeSourceFallback(node);
}

/// End of the closing delimiter that terminates the construct in
/// `[from, upper)`, or null when it has no explicit closer in range.
///
/// Environments end with `\end{name}` and `\left…\right` groups end with
/// `\right` plus a delimiter. The *last* closer in the window is the outermost
/// one, so nested environments/delimiters do not shorten the slice. Bounding a
/// loc-less environment by this token (instead of the first located atom of a
/// following sibling, which can start mid-command) keeps that sibling's source
/// out of the environment's slice.
int? _closingDelimiterEnd(String text, int from, int upper) {
  var end = -1;
  for (
    var i = text.indexOf(r'\end{', from);
    i >= 0 && i < upper;
    i = text.indexOf(r'\end{', i + 5)
  ) {
    final close = text.indexOf('}', i + 5);
    if (close >= 0 && close + 1 <= upper && close + 1 > end) {
      end = close + 1;
    }
  }
  for (
    var i = text.indexOf(r'\right', from);
    i >= 0 && i < upper;
    i = text.indexOf(r'\right', i + 6)
  ) {
    var j = i + 6;
    while (j < upper && _isSpaceChar(text[j])) {
      j++;
    }
    if (j < upper && text[j] == '\\') {
      j++;
      if (j < upper && _isLetterChar(text[j])) {
        while (j < upper && _isLetterChar(text[j])) {
          j++;
        }
      } else if (j < upper) {
        // Control symbol such as `\{` or `\|` (one character after the slash).
        j++;
      }
    } else if (j < upper) {
      j++;
    }
    if (j <= upper && j > end) end = j;
  }
  return end < 0 ? null : end;
}
