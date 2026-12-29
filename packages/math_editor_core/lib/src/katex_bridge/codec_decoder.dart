// Part of the LaTeX codec library.
part of 'latex_codec.dart';

// ---------------------------------------------------------------------------
// Decoding: ParseNode tree → AST
// ---------------------------------------------------------------------------

/// The slice of the original source available to [span] while decoding.
///
/// KaTeX drops `loc` on nodes produced by macros and brace expansion. We keep
/// the enclosing source bounds so those nodes can still be sliced verbatim
/// instead of reconstructed from parse-node fields.
final class _SourceSpan {
  const _SourceSpan(this.text, this.start, this.end, this.chemistry);

  final String text;
  final int start;
  final int end;

  /// Length-preserving chemistry preparation for the whole source document.
  final PreparedChemistry chemistry;

  /// The exact source substring this span covers, with every fully contained
  /// chemistry placeholder restored to its original command.
  ///
  /// [text] is always the *whole* prepared document; only [start]/[end] are
  /// narrowed as decoding descends. Its offsets match the original source.
  /// Every fallback must slice by these bounds — emitting [text] directly
  /// duplicates the enclosing expression.
  String get slice {
    var slice = text.substring(start, end);
    for (final entry in chemistry.sources.entries) {
      final commandEnd = entry.key + entry.value.latex.length;
      if (entry.key < start || commandEnd > end) continue;
      slice = slice.replaceRange(
        entry.key - start,
        commandEnd - start,
        entry.value.latex,
      );
    }
    return slice;
  }

  _SourceSpan narrow(int newStart, int newEnd) =>
      _SourceSpan(text, newStart, newEnd, chemistry);
}

/// The original chemistry command represented by this exact parse-node span.
///
/// The opaque placeholder has the same length as `\ce`, so a recovered span
/// beginning at a mapped offset and ending at that command's length identifies
/// the atom without depending on macro-expanded locations.
ChemistrySource? _mappedChemistry(_SourceSpan span) {
  final source = span.chemistry.sources[span.start];
  if (source == null || span.end != span.start + source.latex.length) {
    return null;
  }
  return source;
}

/// Source for an opaque multi-atom braced base and its located script tail.
///
/// The enclosing span may also include a parent argument's closing brace. End at
/// the actual script location, then use [_SourceSpan.slice] to restore any
/// contained chemistry placeholders.
String _scriptedGroupSource(
  SupSubParseNode node,
  _SourceSpan baseSpan,
  _SourceSpan span,
) {
  final supEnd = node.sup == null ? null : _lastLocEnd(node.sup!, span.text);
  final subEnd = node.sub == null ? null : _lastLocEnd(node.sub!, span.text);
  final ends = <int>[?supEnd, ?subEnd];
  final end = ends.isEmpty
      ? span.end
      : math.max(baseSpan.end, ends.reduce(math.max));
  return span.narrow(baseSpan.start, end).slice;
}

/// Creates a raw node, rejecting an empty source.
/// Reads an explicit limit modifier from a big operator's source slice.
bool? _limitsModifier(String? source) {
  if (source == null) return null;
  if (source.contains(r'\nolimits')) return false;
  if (source.contains(r'\limits')) return true;
  return null;
}

RawLatexNode _rawNode(String source, IdGenerator ids) {
  assert(source.trim().isNotEmpty, 'RawLatexNode must carry its source');
  return RawLatexNode(id: ids.next(), latex: source);
}

List<MathNode> _decodeNode(
  ParseNode node,
  IdGenerator ids, {
  required bool textMode,
  _SourceSpan? span,
  String? source,
  required Map<String, String> sources,
  bool preserveExplicitGroup = true,
}) {
  final chemistry = span == null ? null : _mappedChemistry(span);
  if (chemistry != null) {
    final MathNode atom;
    if (chemistry.supported) {
      atom = ChemistryNode(id: ids.next(), latex: chemistry.latex);
    } else {
      atom = _rawNode(chemistry.latex, ids);
    }
    sources[atom.id] = chemistry.latex;
    return <MathNode>[atom];
  }
  final matrixEnvironment = _matrixEnvironment(node);
  if (matrixEnvironment != null) {
    return <MathNode>[
      _decodeMatrix(
        node,
        matrixEnvironment,
        ids,
        textMode: textMode,
        span: span,
        sources: sources,
      ),
    ];
  }
  final varGreek = node is FontParseNode ? _upperVarGreekCommand(node) : null;
  if (varGreek != null) {
    return <MathNode>[
      SymbolNode(id: ids.next(), value: varGreek, kind: SymbolKind.variable),
    ];
  }
  // `\cdots` is typed through the shared classifier, which reports
  // `variable`. KaTeX expands it to the internal `\@cdots` atom; publishing
  // the public command with the typed kind keeps the two paths in agreement.
  // The verbatim `\@cdots` spelling still maps to punctuation.
  if (!textMode &&
      (node is TextOrdParseNode || node is AtomParseNode) &&
      (node as SymbolParseNode).text == r'\@cdots' &&
      source != null &&
      source.trim().startsWith(r'\cdots')) {
    return <MathNode>[
      SymbolNode(id: ids.next(), value: r'\cdots', kind: SymbolKind.variable),
    ];
  }
  // KaTeX expands the context-sensitive `\dots` macro to `\ldots` (or
  // `\cdots` next to a relation) and drops the original spelling. Keep the
  // public `\dots` so lowering can re-resolve it in context.
  if (!textMode &&
      (node is TextOrdParseNode || node is AtomParseNode) &&
      (node as SymbolParseNode).text == r'\ldots' &&
      source != null &&
      source.trim().startsWith(r'\dots')) {
    return <MathNode>[
      SymbolNode(id: ids.next(), value: r'\dots', kind: SymbolKind.variable),
    ];
  }
  if (node is MathOrdParseNode || node is TextOrdParseNode) {
    if (node is TextOrdParseNode &&
        !textMode &&
        node.loc == null &&
        source != null &&
        source.startsWith('\\')) {
      return <MathNode>[_rawNode(source, ids)];
    }
    return <MathNode>[
      SymbolNode(
        id: ids.next(),
        value: textMode
            ? unescapeLatexText((node as SymbolParseNode).text)
            : (node as SymbolParseNode).text,
        kind: textMode ? SymbolKind.text : _ordKind(node.text),
      ),
    ];
  }
  if (node is AtomParseNode) {
    if (textMode && node.text.startsWith('\\')) {
      // KaTeX parses a math-style command embedded in text (e.g. `\dots`
      // inside `\text{…}`) as an atom whose `text` is the command it expanded
      // to (`\ldots`). Keep that command verbatim: re-escaping it as literal
      // text changes the rendered glyph and makes verification degrade the
      // whole text group to a raw fallback.
      return <MathNode>[_rawNode(node.text, ids)];
    }
    return <MathNode>[
      SymbolNode(
        id: ids.next(),
        value: textMode ? unescapeLatexText(node.text) : node.text,
        kind: textMode ? SymbolKind.text : _atomKind(node.family),
      ),
    ];
  }
  if (textMode && node is AccentParseNode && source != null) {
    // KaTeX reads `é` as an accent over an `e`; it is one letter of the text.
    // `\'e` stays a command, so that it is written back the same way.
    final letter = source.trim();
    if (!letter.contains('\\') && isOneLetter(letter)) {
      return <MathNode>[
        SymbolNode(id: ids.next(), value: letter, kind: SymbolKind.text),
      ];
    }
  }
  if (node is SpacingParseNode) {
    if (textMode) {
      return <MathNode>[
        SymbolNode(
          id: ids.next(),
          value: unescapeLatexText(node.text),
          kind: SymbolKind.text,
        ),
      ];
    }
    // A spacing node's `loc` can swallow the whitespace that terminates its
    // control word; `text` is the clean command (e.g. `\nobreakspace`).
    // Its own reconstructed source is always precise, so never widen it with
    // a sibling-derived span.
    // A control space may be reported as a bare `\`; publishing that would
    // glue onto the next control word and change the LaTeX.
    final text = node.text == r'\' ? r'\ ' : node.text;
    return <MathNode>[_rawNode(text, ids)];
  }
  if (node.type == 'kern') {
    if (textMode) {
      return <MathNode>[
        SymbolNode(id: ids.next(), value: ' ', kind: SymbolKind.text),
      ];
    }
    return <MathNode>[_rawNode(_source(node), ids)];
  }
  if (node is HtmlMathmlParseNode) {
    final character = _mathmlCharacter(node);
    if (character == '\u2260') {
      return <MathNode>[
        SymbolNode(id: ids.next(), value: r'\neq', kind: SymbolKind.relation),
      ];
    }
    if (character == '\u2209') {
      return <MathNode>[
        SymbolNode(id: ids.next(), value: r'\notin', kind: SymbolKind.relation),
      ];
    }
    return <MathNode>[_rawNode(source ?? _source(node), ids)];
  }
  if (node is OperatorNameParseNode) {
    // `\operatorname*`/`\operatornamewithlimits` carry a limits policy that
    // FunctionNode cannot represent; keep the whole source verbatim.
    if (node.alwaysHandleSupSub) {
      return <MathNode>[_rawNode(source ?? _source(node), ids)];
    }
    // An explicit `\limits`/`\nolimits` modifier is also a limits policy.
    // FunctionNode has no field for it, so a structured decode would drop the
    // modifier and render a literal `\limits` sibling.
    if (source != null &&
        (source.contains(r'\limits') || source.contains(r'\nolimits'))) {
      return <MathNode>[_rawNode(source, ids)];
    }
    final name = _operatorName(node, source: source);
    if (name == null) {
      return <MathNode>[_rawNode(source ?? _source(node), ids)];
    }
    return <MathNode>[FunctionNode(id: ids.next(), name: name)];
  }
  if (node is OpParseNode) {
    if (node.body != null) {
      return <MathNode>[_rawNode(source ?? _source(node), ids)];
    }
    final name = node.name ?? '';
    if (node.symbol || node.limits) {
      return <MathNode>[
        BigOpNode(
          id: ids.next(),
          operator: name,
          limits: _limitsModifier(source),
        ),
      ];
    }
    return <MathNode>[FunctionNode(id: ids.next(), name: _functionName(name))];
  }
  if (node is OrdGroupParseNode) {
    // An explicit brace group is a grouping construct, not just a sequence
    // of atoms: `{ab}` and `ab` render differently around scripts and
    // operators. Keep its verbatim source as one opaque node so the encoder
    // and the box-signature verifier see the same grouping.
    if (!textMode &&
        preserveExplicitGroup &&
        node.loc != null &&
        source != null &&
        source.startsWith('{') &&
        source.endsWith('}')) {
      return <MathNode>[_rawNode(source, ids)];
    }
    // `{a\atop b}`: the braces delimit an infix fraction's arguments, so a
    // verbatim copy of it needs them.
    final isInfixFraction =
        node.body.length == 1 && node.body.first is GenfracParseNode;
    return _decodeNodes(
      node.body,
      ids,
      textMode: textMode,
      span: span == null || isInfixFraction ? span : _groupBodySpan(span),
      sources: sources,
    );
  }
  if (node is GenfracParseNode) {
    if (node.hasBarLine && node.leftDelim == null && node.rightDelim == null) {
      return <MathNode>[
        FractionNode(
          id: ids.next(),
          numerator: MathSlot(
            _decodeNodes(
              <ParseNode>[node.numer],
              ids,
              textMode: textMode,
              span: span,
              sources: sources,
              preserveExplicitGroup: false,
            ),
          ),
          denominator: MathSlot(
            _decodeNodes(
              <ParseNode>[node.denom],
              ids,
              textMode: textMode,
              span: span,
              sources: sources,
              preserveExplicitGroup: false,
            ),
          ),
        ),
      ];
    }
    return <MathNode>[_rawNode(source ?? _source(node), ids)];
  }
  if (node is SqrtParseNode) {
    return <MathNode>[
      RadicalNode(
        id: ids.next(),
        index: node.index == null
            ? null
            : MathSlot(
                _decodeNodes(
                  <ParseNode>[node.index!],
                  ids,
                  textMode: textMode,
                  span: span,
                  sources: sources,
                  preserveExplicitGroup: false,
                ),
              ),
        radicand: MathSlot(
          _decodeNodes(
            <ParseNode>[node.body],
            ids,
            textMode: textMode,
            span: span,
            sources: sources,
            preserveExplicitGroup: false,
          ),
        ),
      ),
    ];
  }
  if (node is SupSubParseNode) {
    return _decodeSupSub(
      node,
      ids,
      textMode: textMode,
      span: span,
      source: source,
      sources: sources,
    );
  }
  if (node is LeftRightParseNode) {
    if (node.body.length == 1 && node.body.first is ArrayParseNode) {
      return <MathNode>[_rawNode(source ?? _source(node), ids)];
    }
    return <MathNode>[
      DelimiterNode(
        id: ids.next(),
        left: node.left,
        right: node.right,
        body: MathSlot(
          _decodeNodes(
            node.body,
            ids,
            textMode: textMode,
            span: span == null ? null : _delimiterBodySpan(span),
            sources: sources,
          ),
        ),
      ),
    ];
  }
  if (node is TextParseNode) {
    final body = node.body;
    // A `$…$` group inside text switches KaTeX to math mode; representing it
    // as literal text changes the rendering. Keep the whole group raw.
    // `child.type == 'math'` is unreachable with this fork: no ParseNode
    // reports `math` (`$…$` parses as a styling node).
    if (body.any(
      (child) => child is StylingParseNode || child.type == 'math',
    )) {
      return <MathNode>[_rawNode(source ?? _source(node), ids)];
    }
    final decoded = _decodeNodes(
      body,
      ids,
      textMode: true,
      span: span,
      sources: sources,
    );
    // If KaTeX built a construct we cannot represent as text atoms,
    // keep the whole group verbatim instead of emitting an empty raw node.
    if (decoded.any(
      (child) => child is RawLatexNode && child.latex.trim().isEmpty,
    )) {
      return <MathNode>[_rawNode(source ?? _source(node), ids)];
    }
    return <MathNode>[
      // KaTeX parses one code point at a time.
      TextNode(id: ids.next(), body: MathSlot(joinLetters(decoded))),
    ];
  }
  if (textMode && node is StylingParseNode && node.body.length == 1) {
    // KaTeX wraps the math group produced by `$…$` inside `\text{}` in a
    // styling node. Keep the dollar signs as literal text.
    return <MathNode>[
      SymbolNode(id: ids.next(), value: r'$', kind: SymbolKind.text),
      ..._decodeNodes(
        node.body,
        ids,
        textMode: true,
        span: span,
        sources: sources,
      ),
      SymbolNode(id: ids.next(), value: r'$', kind: SymbolKind.text),
    ];
  }
  if (node.type == 'math') {
    // `$…$` inside text mode: keep the dollar signs as literal text so the
    // construct survives an encode/decode cycle. Unreachable with
    // this fork: no ParseNode reports `math` (`$…$` parses as a styling node),
    // so the upstream discriminant has no typed body to read.
    final body = switch (node) {
      TextParseNode() => node.body,
      _ => null,
    };
    if (body != null) {
      return <MathNode>[
        SymbolNode(id: ids.next(), value: r'$', kind: SymbolKind.text),
        ..._decodeNodes(
          body,
          ids,
          textMode: true,
          span: span,
          sources: sources,
        ),
        SymbolNode(id: ids.next(), value: r'$', kind: SymbolKind.text),
      ];
    }
  }
  if (node.type == 'cr' && textMode) {
    return <MathNode>[
      SymbolNode(id: ids.next(), value: '\n', kind: SymbolKind.text),
    ];
  }
  return <MathNode>[_rawNode(source ?? _source(node), ids)];
}
