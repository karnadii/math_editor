// Part of the LaTeX codec library.
part of 'latex_codec.dart';

List<MathNode> _decodeNodes(
  List<ParseNode> nodes,
  IdGenerator ids, {
  required bool textMode,
  _SourceSpan? span,
  bool recoverDropped = false,
  required Map<String, String> sources,
  bool preserveExplicitGroup = true,
  bool preserveSingleGroup = false,
}) {
  // A single, unsupported node spanning the whole input keeps the exact
  // source verbatim. This guarantees both lossless properties for raw
  // fallbacks without reconstructing the command from parse-node fields.
  // The slice is bounded by the span, never the whole document.
  if (!textMode && span != null && nodes.length == 1) {
    if (_isWholeSourceFallback(nodes.first)) {
      final nodeSpan = _nodeSpan(nodes, 0, span);
      // Mapped chemistry must reach `_decodeNode`, which restores the exact
      // original command instead of publishing its opaque placeholder.
      if (_mappedChemistry(nodeSpan) == null) {
        final slice = nodeSpan.slice;
        final raw = _rawNode(slice, ids);
        sources[raw.id] = slice;
        return <MathNode>[raw];
      }
    }
  }
  var result = <MathNode>[];
  var cursor = span?.start ?? 0;
  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i];
    // Each node receives its own span, derived from KaTeX's locations. This
    // keeps a raw base from capturing the scripts that follow it.
    final nodeSpan = span == null ? null : _nodeSpan(nodes, i, span);
    if (recoverDropped && nodeSpan != null && span != null) {
      if (nodeSpan.start > cursor) {
        final dropped = span.text.substring(cursor, nodeSpan.start).trim();
        // A prime's source token has no `loc`; it must not be published again
        // as raw after the ScriptNode that already decoded it. Multi-prime
        // runs (`''`, `'''`) are one script construct too.
        if (dropped.isNotEmpty && !_isScriptOnlyGap(dropped)) {
          final raw = _rawNode(dropped, ids);
          sources[raw.id] = dropped;
          result.add(raw);
        }
      }
      if (nodeSpan.end > cursor) cursor = nodeSpan.end;
    }
    String? source;
    if (nodeSpan != null) {
      source = nodeSpan.slice.trim();
      if (source.isEmpty) source = null;
    }
    final nodeChildren = _decodeNode(
      node,
      ids,
      textMode: textMode,
      span: nodeSpan,
      source: source,
      sources: sources,
      // A group that is the only node in its slot, or an argument of a
      // structural slot that re-adds braces on encode, stays transparent.
      preserveExplicitGroup:
          preserveExplicitGroup && (nodes.length > 1 || preserveSingleGroup),
    );
    // Remember the original slice for every node produced from this parse
    // node. The safety net uses it to verify the subtree against where it
    // actually came from instead of its own re-encoding.
    if (source != null) {
      final slice = source;
      for (final child in nodeChildren) {
        // A nested decode already recorded this node's own, tighter slice.
        // An enclosing group's span (e.g. `{a}`) must not overwrite it.
        sources.putIfAbsent(child.id, () => slice);
      }
    }
    result.addAll(nodeChildren);
  }
  result = _deduplicateMacroRaw(result, sources);
  // KaTeX expands some commands (e.g. `\gdef\t{1}`) into no parse
  // node at all. Keep that source verbatim instead of silently erasing it.
  if (recoverDropped && span != null && cursor < span.end) {
    final dropped = span.text.substring(cursor, span.end).trim();
    // A prime (`f'`) is parsed into a ScriptNode whose source token has no
    // `loc`; the gap recovery must not publish it a second time as raw. The
    // same holds for multi-prime runs (`f''`, `f'''`).
    if (dropped.isNotEmpty && !_isScriptOnlyGap(dropped)) {
      final raw = _rawNode(dropped, ids);
      sources[raw.id] = dropped;
      result.add(raw);
    }
  }
  return textMode ? result : _joinSplitRaw(result, sources);
}

/// Joins neighbouring raw atoms that are only valid LaTeX together.
///
/// KaTeX drops the location of some constructs, so one of them can come back
/// as two raw atoms (`\tfrac` and `12`, `\genfrac(){0pt}{}` and `{a}{b}`).
/// Each atom is deleted on its own, and what was left behind did not decode
/// again. Atoms that parse on their own are never touched.
List<MathNode> _joinSplitRaw(
  List<MathNode> nodes,
  Map<String, String> sources,
) {
  final joined = <MathNode>[];
  var i = 0;
  while (i < nodes.length) {
    final first = nodes[i];
    var end = i + 1;
    while (first is RawLatexNode &&
        end < nodes.length &&
        nodes[end] is RawLatexNode) {
      end++;
    }
    if (first is! RawLatexNode ||
        end - i < 2 ||
        nodes
            .sublist(i, end)
            .every((node) => _parsesAlone((node as RawLatexNode).latex))) {
      joined.addAll(nodes.sublist(i, end));
      i = end;
      continue;
    }
    final run = nodes.sublist(i, end).cast<RawLatexNode>();
    i = end;
    var start = 0;
    while (start < run.length) {
      var stop = start + 1;
      if (!_parsesAlone(run[start].latex) ||
          (stop < run.length && !_parsesAlone(run[stop].latex))) {
        for (var to = start + 2; to <= run.length; to++) {
          final source = run.sublist(start, to).map((raw) => raw.latex).join();
          if (_parsesAlone(source) &&
              (to == run.length || _parsesAlone(run[to].latex))) {
            stop = to;
            break;
          }
        }
      }
      if (stop == start + 1) {
        joined.add(run[start]);
      } else {
        final latex = run.sublist(start, stop).map((raw) => raw.latex).join();
        joined.add(RawLatexNode(id: run[start].id, latex: latex));
        sources[run[start].id] = latex;
      }
      start = stop;
    }
  }
  return joined;
}

/// Whether [latex] is a complete formula rather than a fragment of one.
bool _parsesAlone(String latex) {
  try {
    parseToNodes(
      ChemistryPreprocessor.prepare(latex).latex,
      options: const KatexOptions(preserveInlineTags: true),
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Removes raw fallbacks that duplicate source already represented by a
/// structured sibling.
///
/// KaTeX expands macros such as `\vdots` into a group containing one glyph and
/// an unmapped helper node (`\rule`). The helper inherits the macro's `loc`,
/// so decoding it emitted a second raw atom with the *same* source, which
/// duplicated the glyph on re-encode. `\xrightarrow{x}\ln` similarly gave the
/// unmapped arrow node a span that swallowed the following `\ln`. Trimming
/// those artefacts keeps every verified sibling editable.
/// Index of [pattern] in [text] outside braced groups, or -1.
///
/// A command inside `{…}` belongs to a raw atom's own argument (e.g. `\cup`
/// inside `\overline{A\cup B}`); only a top-level occurrence can be a
/// swallowed sibling such as the `\ln` after `\xrightarrow{x}`.
int _indexOutsideBraces(String text, String pattern) {
  var depth = 0;
  for (var i = 0; i + pattern.length <= text.length; i++) {
    if (depth == 0 && text.startsWith(pattern, i)) return i;
    if (text[i] == r'\' && i + 1 < text.length) {
      if (text[i + 1] == '{' || text[i + 1] == '}') i++;
      continue;
    }
    if (text[i] == '{') depth++;
    if (text[i] == '}') depth--;
  }
  return -1;
}

List<MathNode> _deduplicateMacroRaw(
  List<MathNode> nodes,
  Map<String, String> sources,
) {
  const aliases = <String, String>{
    r'\varvdots': r'\vdots',
    r'\cdots': r'\@cdots',
  };
  final cleaned = <MathNode>[];
  var emittedVdotsPrimeRun = false;
  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i];
    if (node is! RawLatexNode) {
      cleaned.add(node);
      continue;
    }
    if (cleaned.isNotEmpty && cleaned.last is SymbolNode) {
      final invocation = aliases[(cleaned.last as SymbolNode).value];
      if (invocation != null && node.latex.trim().startsWith(invocation)) {
        final remainder = node.latex.trim().substring(invocation.length).trim();
        // A macro-expanded helper (`\rule` in `\vdots`, the `\@cdots` glyph)
        // can inherit a source that starts with the invocation. What follows
        // it (e.g. primes) is already a structured sibling.
        if (remainder.isEmpty || _isPrimeScriptSource(remainder)) {
          // Publish the macro spelling, not the internal `\varvdots` glyph:
          // `\vdots` has a taller box (the descender rule) than `\varvdots`.
          if (invocation == r'\vdots') {
            final symbol = cleaned.last as SymbolNode;
            cleaned[cleaned.length - 1] = RawLatexNode(
              id: symbol.id,
              latex: r'\vdots',
            );
          }
          continue;
        }
      }
    }
    // `\vdots` expands to a glyph plus an unmapped `\rule`; the helper's
    // inherited span can swallow the glyph's own primes. Restore the glyph
    // as a symbol and leave the primes to the following ScriptNode.
    final trimmed = node.latex.trim();
    if (trimmed.startsWith(r'\vdots')) {
      final remainder = trimmed.substring(r'\vdots'.length).trim();
      if (remainder.isEmpty || _isPrimeScriptSource(remainder)) {
        // A repeated macro artefact lives in a script slot whose base already
        // carries the glyph; keep only the primes there.
        final repeated =
            nodes
                .where(
                  (other) =>
                      other is RawLatexNode &&
                      other.latex.trim().startsWith(r'\vdots'),
                )
                .length >
            1;
        if (!repeated) {
          cleaned.add(RawLatexNode(id: node.id, latex: r'\vdots'));
        } else {
          if (!emittedVdotsPrimeRun) {
            emittedVdotsPrimeRun = true;
            for (var i = 0; i < _primeRunCount(remainder); i++) {
              cleaned.add(
                SymbolNode(
                  id: '${node.id}-$i',
                  value: r'\prime',
                  kind: SymbolKind.variable,
                ),
              );
            }
          }
        }
        continue;
      }
    }
    // `~` and `\nobreakspace` are two spellings of the same spacing atom;
    // KaTeX's macro expands the former and gap recovery emits both.
    if (node.latex == r'\nobreakspace' &&
        cleaned.isNotEmpty &&
        cleaned.last is RawLatexNode &&
        (cleaned.last as RawLatexNode).latex == '~') {
      cleaned.removeLast();
    }
    var latex = node.latex;
    for (var j = i + 1; j < nodes.length && latex.isNotEmpty; j++) {
      final other = nodes[j];
      // Two verbatim neighbours can legitimately share a token (`\ `, `\,`).
      if (other is RawLatexNode) continue;
      // Macro-expanded successors often carry the *same* inherited source as
      // the raw fallback; their own encoding (`\ln`, not `\xrightarrow{x}\ln`)
      // is the suffix that reveals the swallowed part.
      for (final otherSource in <String>{
        sources[other.id] ?? '',
        _encodeNode(other),
      }) {
        // Only a swallowed control word can be a macro-expansion artefact;
        // a script source such as `^2` belongs to the raw node itself.
        if (!otherSource.startsWith('\\')) continue;
        final at = _indexOutsideBraces(latex, otherSource);
        // `at == 0` means the raw token and the sibling merely start alike;
        // only a later occurrence is a swallowed sibling.
        if (at <= 0) continue;
        latex = latex.substring(0, at).trimRight();
      }
    }
    if (latex.isEmpty) continue;
    if (latex != node.latex) {
      cleaned.add(RawLatexNode(id: node.id, latex: latex));
      sources[node.id] = latex;
    } else {
      cleaned.add(node);
    }
  }
  return cleaned;
}
