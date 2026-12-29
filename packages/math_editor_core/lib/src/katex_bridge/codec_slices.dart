// Part of the LaTeX codec library.
part of 'latex_codec.dart';

// ---------------------------------------------------------------------------
// Source slice derivation for the decode safety net.
//
// The decoder builds the AST and keeps raw nodes' verbatim source. It does NOT
// decide which source span repairs a node: deriving that span inside every
// decoder production repeatedly produced overlapping slices (a matrix closer
// duplicated into its sibling, group braces leaking into adjacent nodes) and
// collapsed whole documents to a single raw atom.
//
// Instead, this pass locates each node's *own canonical encoding* in the source
// with a left-to-right greedy cursor. A node's encoding is almost always a
// verbatim substring of the input; the tokenizer below absorbs the few encoder
// rewrites that are allowed (row spacing `[2pt]`, `\@name`, `'`↔`^{\prime}`,
// `~`↔`\nobreakspace`, `\ne`↔`\neq`, text spacing) so the alignment stays
// offset-exact. Children are located recursively inside their parent's slice,
// which keeps scripts, group braces and `\left…\right` delimiters in the right
// node without any per-production bookkeeping.
// ---------------------------------------------------------------------------

/// An offset-annotated token used to align an encoding with its source.
final class _SliceToken {
  const _SliceToken(this.text, this.start, this.end);

  /// Normalized token text (control words published, prime unified).
  final String text;
  final int start;
  final int end;
}

bool _sliceIsLetter(String char) {
  final code = char.codeUnitAt(0);
  return (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);
}

bool _sliceIsSpace(String char) =>
    char == ' ' || char == '\t' || char == '\n' || char == '\r';

/// Splits [text] into normalized, offset-annotated tokens.
///
/// Whitespace is skipped; `\\[2pt]` is one token whose end includes the optional
/// row-spacing argument, so the encoder's `\\` aligns with the source's
/// `\\[2pt]` and the spacing stays inside the node's slice. The other rewrites
/// mirror the encoder/canonical-token normalizations.
List<_SliceToken> _sliceTokens(String text) {
  final tokens = <_SliceToken>[];
  var i = 0;
  void emit(String value, int start, int end) =>
      tokens.add(_SliceToken(value, start, end));

  while (i < text.length) {
    final char = text[i];
    if (_sliceIsSpace(char)) {
      i++;
      continue;
    }
    if (char == r'\') {
      final start = i;
      i++;
      if (i >= text.length) {
        emit(r'\', start, i);
        break;
      }
      if (text[i] == r'\') {
        i++;
        emit(r'\\', start, i);
        // A row separator may carry an optional `[...]` spacing argument that
        // the encoder drops. Consume it as part of this token so it is neither
        // a gap nor a separate node.
        if (i < text.length && text[i] == '[') {
          final close = text.indexOf(']', i + 1);
          if (close >= 0 && close - i <= 12) i = close + 1;
        }
        continue;
      }
      if (text[i] == '@') {
        // KaTeX's internal `\@name` and the public `\name` are one token.
        i++;
        while (i < text.length && _sliceIsLetter(text[i])) {
          i++;
        }
        emit('\\${text.substring(start + 2, i)}', start, i);
        continue;
      }
      if (_sliceIsLetter(text[i])) {
        while (i < text.length && _sliceIsLetter(text[i])) {
          i++;
        }
        var word = text.substring(start, i);
        if (word == r'\ne') word = r'\neq';
        emit(word, start, i);
        continue;
      }
      // Control symbol (`\{`, `\,`, `\)`, ...).
      i++;
      emit(text.substring(start, i), start, i);
      continue;
    }
    // Prime: the encoder emits `^{\prime}`; the source may use `'`. Both become
    // one token so the two sides align without a length mismatch.
    if (char == "'") {
      emit("'", i, i + 1);
      i++;
      continue;
    }
    if ((char == '^' && text.startsWith(r'^{\prime}', i)) ||
        (char == '{' && text.startsWith(r'{\prime}', i))) {
      final length = char == '^' ? r'^{\prime}'.length : r'{\prime}'.length;
      // `^{\prime}` also carries a `^` before the brace; consuming from `^`
      // already covers it, so only emit the prime token once.
      emit("'", i, i + length);
      i += length;
      continue;
    }
    if (char == '~') {
      emit(r'\nobreakspace', i, i + 1);
      i++;
      continue;
    }
    emit(char, i, i + 1);
    i++;
  }
  return tokens;
}

/// The token range a node's encoding matched in the source.
final class _SliceMatch {
  const _SliceMatch(this.start, this.end);

  /// Index of the first matched source token.
  final int start;

  /// Index just past the last matched source token.
  final int end;
}

/// Finds [pattern] inside `source[from, upper)` with a greedy cursor.
///
/// Source tokens that the encoder dropped (whitespace is already gone, plus
/// dropped macros such as `\gdef\t{1}` and their `{…}` arguments) are skipped as
/// gaps. Two rules keep the resulting slice balanced and correctly bounded:
///
/// * A match starts on the pattern's *own first token*, never on an enclosing
///   group brace — that brace belongs to the parent, not to this node. This is
///   what stops a node's slice from swallowing a preceding `{`.
/// * Skipped braces are tracked as a nesting depth, so the pattern's closing
///   `}` matches the closer at the *same* depth. Without this, `\sqrt{}`
///   matched against `\sqrt{\gdef\t{1}}` stopped at `\gdef`'s inner `}` and
///   produced the unbalanced slice `\sqrt{\gdef\t{1}`.
///
/// AST order equals source order, so the earliest acceptable match is the
/// right one: preferring a later exact match would assign a repeated encoding
/// to the wrong node (e.g. the second `\sqrt{x}` in `\sqrt{\gdef\t{1}x}\sqrt{x}`).
_SliceMatch? _findSlice(
  List<_SliceToken> pattern,
  List<_SliceToken> source,
  int from,
  int upper,
) {
  const maxGaps = 12;
  if (pattern.isEmpty || from >= upper) return null;
  final first = pattern.first.text;
  for (var s = from; s < upper && s < source.length; s++) {
    if (source[s].text != first) continue;
    var p = 0;
    var q = s;
    var gaps = 0;
    var depth = 0; // nesting of brace groups skipped as gaps
    while (p < pattern.length && q < upper && q < source.length) {
      final token = source[q].text;
      if (pattern[p].text == token && (token != '}' || depth == 0)) {
        p++;
        q++;
      } else if (gaps < maxGaps) {
        // Only braces skipped *after* the match began are dropped groups; a
        // brace before the first token is the parent's group, not a gap.
        if (p > 0) {
          if (token == '{') depth++;
          if (token == '}' && depth > 0) depth--;
        }
        q++;
        gaps++;
      } else {
        break;
      }
    }
    if (p == pattern.length) return _SliceMatch(s, q);
  }
  return null;
}

/// Whether [text] has balanced, non-escaped braces and never closes more than
/// it opens. An unbalanced source slice must never be published as a raw node.
bool _balancedBraces(String text) {
  var depth = 0;
  for (var i = 0; i < text.length; i++) {
    if (text[i] == r'\' && i + 1 < text.length) {
      final next = text[i + 1];
      if (next == '{' || next == '}') {
        i++; // escaped brace is a literal, not a group delimiter
        continue;
      }
    }
    if (text[i] == '{') depth++;
    if (text[i] == '}') {
      depth--;
      if (depth < 0) return false;
    }
  }
  return depth == 0;
}

/// Control words present in [source] but absent from [encoded] — commands the
/// encoder dropped (e.g. `\gdef`). A decoder slice carrying one of these holds
/// original source that the locator's encoding-based slice cannot reproduce.
Set<String> _sourceOnlyCommands(String source, String encoded) {
  final encodedWords = <String>{};
  for (final token in _sliceTokens(encoded)) {
    if (token.text.startsWith('\\') && token.text.length > 1) {
      encodedWords.add(token.text);
    }
  }
  final dropped = <String>{};
  for (final token in _sliceTokens(source)) {
    if (token.text.startsWith('\\') &&
        token.text.length > 1 &&
        !encodedWords.contains(token.text)) {
      dropped.add(token.text);
    }
  }
  return dropped;
}

bool _containsCommand(String text, Set<String> commands) {
  for (final token in _sliceTokens(text)) {
    if (commands.contains(token.text)) return true;
  }
  return false;
}

void _flattenNodes(MathNode node, List<MathNode> into) {
  into.add(node);
  for (final slot in node.slots) {
    for (final child in slot.children) {
      _flattenNodes(child, into);
    }
  }
}

/// Derives the exact source slice for every node by locating its own canonical
/// encoding in [source]. The result maps node id → verbatim source substring.
Map<String, String> _locateSlices(
  String source,
  MathDocument document,
  Map<String, String> decoderSources,
) {
  final tokens = _sliceTokens(source);
  // The decoder keeps a source slice for constructs whose canonical encoding
  // is normalised away from the input (e.g. `\left(\begin{matrix}…\end{matrix}
  // \right)` is emitted as `\begin{pmatrix}…\end{pmatrix}`, or `\tag` is
  // dropped entirely). Those are the only nodes the greedy locator cannot
  // match on its own; start from that fallback and let every successfully
  // located node overwrite it.
  final result = <String, String>{...decoderSources};
  var cursor = 0;
  for (final child in document.root.children) {
    cursor = _locateNodeSlice(
      child,
      source,
      tokens,
      cursor,
      tokens.length,
      result,
    );
  }

  // Reconcile the two candidates. A decoder slice that carries source text the
  // encoder dropped (e.g. `\tag{1}` before a `\left…\right` group) is the one
  // that preserves the document: repairing with a shorter "exact" slice would
  // silently erase that text and force a whole-document fallback. Reject
  // decoder slices that are unbalanced (a truncated `\sqrt{\tag{1}`) or that
  // would overlap a sibling by containing its closer.
  final dropped = _sourceOnlyCommands(source, _encodeSlot(document.root));
  if (dropped.isNotEmpty) {
    final nodes = <MathNode>[];
    for (final child in document.root.children) {
      _flattenNodes(child, nodes);
    }
    for (final node in nodes) {
      final decoder = decoderSources[node.id];
      final located = result[node.id];
      if (decoder == null || located == null || decoder == located) continue;
      // The dropped command must be at the *start* of the decoder slice: only
      // then does it belong to this node rather than to the following sibling
      // (whose delimiter or environment opener it may merely precede).
      final decoderTokens = _sliceTokens(decoder);
      if (_balancedBraces(decoder) &&
          decoderTokens.isNotEmpty &&
          dropped.contains(decoderTokens.first.text) &&
          !_containsCommand(located, dropped)) {
        result[node.id] = decoder;
      }
    }
  }

  // Finally enforce non-overlap within each sibling group. A decoder fallback
  // can start at the nearest *located* token; when the preceding sibling has no
  // `loc` (a prime, a dropped `\tag`), that pulls the start back over it. Since
  // the locator could not match this node's own encoding (`\left(\begin{matrix}
  // …` is emitted as `\begin{pmatrix}…`), the fallback kept the prefix and
  // re-encode duplicated it. Trim to the sibling boundary, keeping the closer.
  _reconcileNonOverlap(
    document.root.children,
    source,
    result,
    0,
    source.length,
  );
  return result;
}

void _reconcileNonOverlap(
  List<MathNode> siblings,
  String text,
  Map<String, String> result,
  int lower,
  int upper,
) {
  // A malformed slice derived from a raw fallback can end past the source.
  // Clamp both bounds before `String.indexOf`/`substring`: an out-of-range
  // cursor used to escape `decode` as a RangeError.
  final boundedLower = lower.clamp(0, text.length);
  final boundedUpper = upper.clamp(0, text.length);
  var cursor = boundedLower;
  for (final node in siblings) {
    var slice = result[node.id];
    var start = slice == null ? -1 : text.indexOf(slice, cursor);
    if (slice != null && (start < 0 || start + slice.length > boundedUpper)) {
      final earlier = text.indexOf(slice, boundedLower);
      if (earlier >= boundedLower &&
          earlier + slice.length <= boundedUpper &&
          earlier + slice.length > cursor) {
        final end = earlier + slice.length;
        final trimmed = text.substring(cursor, end);
        if (trimmed.isNotEmpty && _balancedBraces(trimmed)) {
          result[node.id] = trimmed;
          slice = trimmed;
          start = cursor;
        }
      }
    }
    final nodeStart = start >= cursor && start >= boundedLower ? start : cursor;
    var nodeEnd = slice == null ? nodeStart : nodeStart + slice.length;
    if (nodeEnd > boundedUpper) nodeEnd = boundedUpper;
    if (nodeEnd < nodeStart) nodeEnd = nodeStart;
    _reconcileNonOverlap(
      <MathNode>[for (final slot in node.slots) ...slot.children],
      text,
      result,
      nodeStart,
      nodeEnd,
    );
    if (nodeEnd > cursor) cursor = nodeEnd;
  }
}

int _locateNodeSlice(
  MathNode node,
  String text,
  List<_SliceToken> source,
  int from,
  int upper,
  Map<String, String> result,
) {
  final pattern = _sliceTokens(_encodeNode(node));
  final match = _findSlice(pattern, source, from, upper);
  if (match == null) return from;

  final slice = text.substring(
    source[match.start].start,
    source[match.end - 1].end,
  );
  // Never publish an unbalanced slice: it would make the repaired raw node
  // emit malformed LaTeX and collapse the whole document.
  if (!_balancedBraces(slice)) return from;
  result[node.id] = slice;

  // Children live inside the parent's matched range. Locate them in slot order
  // with a cursor that advances past each one, so scripts after a matrix, a
  // delimiter's content and a group's braces stay with their own nodes.
  var childCursor = match.start;
  for (final slot in node.slots) {
    for (final child in slot.children) {
      childCursor = _locateNodeSlice(
        child,
        text,
        source,
        childCursor,
        match.end,
        result,
      );
    }
  }
  return match.end;
}
