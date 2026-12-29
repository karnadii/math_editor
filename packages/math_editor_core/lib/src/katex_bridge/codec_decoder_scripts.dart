// Part of the LaTeX codec library.
part of 'latex_codec.dart';

List<MathNode> _decodeSupSub(
  SupSubParseNode node,
  IdGenerator ids, {
  required bool textMode,
  _SourceSpan? span,
  String? source,
  required Map<String, String> sources,
}) {
  final explicitPrimeGroup = _explicitPrimeGroupSource(node.sup, span);
  MathSlot? scriptSlot(ParseNode? child) {
    if (child == null) return null;
    // Shorthand primes have no `loc`. Decode the leading run explicitly and
    // decode only the remainder from its own parse nodes/source spans. This
    // keeps `x'^{\alpha}` and `x^{\prime\alpha}` in one structured ScriptNode
    // instead of degrading the transparent braced remainder to raw source.
    final primeCount = _leadingPrimeParseCount(child);
    if (primeCount > 0) {
      final primes = <MathNode>[
        for (var i = 0; i < primeCount; i++)
          SymbolNode(
            id: ids.next(),
            value: r'\prime',
            kind: SymbolKind.variable,
          ),
      ];
      final group = child as OrdGroupParseNode;
      var remainder = group.body.skip(primeCount).toList();
      // Shorthand parsing adds a loc-less outer group around the explicit
      // `^{...}` payload, and a remainder may itself be a braced group. Unwrap
      // those groups here so the same remainder decodes identically in both
      // spellings and re-encodes idempotently. A remainder that
      // starts with another prime stays one verbatim group: merging it into
      // the leading run changed the canonical token order and detached the
      // whole script.
      bool primeLeading(ParseNode? node) {
        if (node is! OrdGroupParseNode || node.body.isEmpty) return false;
        final first = node.body.first;
        return first is TextOrdParseNode && first.text == r'\prime';
      }

      // Only located symbol atoms re-encode without their braces. Macro-built
      // nodes (kerns, operators, fonts, accents) have no `loc`, so unwrapping
      // their group produced a raw slice that swallowed the whole script and
      // detached it from the base. Nested groups of plain atoms
      // stay transparent; a nested prime-leading group does not, because its
      // braces order the canonical token run.
      bool transparent(ParseNode node) {
        // A fraction's arguments are recovered from their own locations, so it
        // stays structured without swallowing the script (round 6 contract).
        if (node is GenfracParseNode) return true;
        if (node is OrdGroupParseNode) {
          if (node.body.isEmpty || primeLeading(node) || node.loc == null) {
            return false;
          }
          return node.body.every(transparent);
        }
        return node is SymbolParseNode && node.loc != null;
      }

      var preservePrimeGroup = false;
      while (remainder.length == 1 && remainder.first is OrdGroupParseNode) {
        final nested = remainder.first as OrdGroupParseNode;
        // A located group that starts with another prime is the explicit
        // `^{...}` payload written as one braced remainder; a loc-less wrapper
        // belongs to the shorthand parser. Keep either verbatim so the
        // canonical token order is unchanged.
        if (primeLeading(nested) && group.loc != null) {
          preservePrimeGroup = true;
          break;
        }
        // The shorthand wrapper around `^{...}` is transparent, but only while
        // unwrapping cannot split its loc-less leading prime run or a macro
        // node apart. Keep the wrapper as one verbatim atom when it would
        // (reviews 11 and 12).
        final body = group.loc == null
            ? nested.body.skip(1).toList(growable: false)
            : nested.body;
        if (nested.body.isEmpty ||
            (body.isNotEmpty && !body.every(transparent))) {
          preservePrimeGroup = true;
          break;
        }
        remainder = nested.body;
      }
      if (remainder.isEmpty) return MathSlot(primes);
      // A macro-expanded token (spacing, kern, operator, font) has no `loc`,
      // so its source slice is unavailable and decoding it against the whole
      // script span produced a raw atom that swallowed the script and detached
      // it from the base. Narrow the span to the remainder's own source,
      // recovered from the script group, so the token decodes in place.
      if (remainder.any((node) => node.loc == null)) {
        final remainderSpan = _verbatimScriptRemainderSpan(span, group);
        if (remainderSpan != null) {
          return MathSlot(<MathNode>[
            ...primes,
            // Keep an explicit braced remainder group verbatim. Dropping its
            // braces let the encoder publish `^{\prime\,x}`, whose canonical
            // tokens glue `\prime` to the letter after the removed thin space
            // and failed verification, so the whole script degraded to raw
            // and lost the base's italic correction.
            ..._decodeNodes(
              remainder,
              ids,
              textMode: textMode,
              span: remainderSpan,
              sources: sources,
              preserveExplicitGroup: true,
              preserveSingleGroup: true,
            ),
          ]);
        }
      }
      // A nested group that starts with another prime anywhere in the
      // remainder keeps its braces verbatim; merging it into the leading run
      // changes the canonical token order.
      preservePrimeGroup = preservePrimeGroup || remainder.any(primeLeading);
      return MathSlot(<MathNode>[
        ...primes,
        ..._decodeNodes(
          remainder,
          ids,
          textMode: textMode,
          span: span,
          sources: sources,
          preserveExplicitGroup: preservePrimeGroup,
          preserveSingleGroup: preservePrimeGroup,
        ),
      ]);
    }
    return MathSlot(
      _decodeNodes(
        <ParseNode>[child],
        ids,
        textMode: textMode,
        span: span,
        sources: sources,
        preserveExplicitGroup: false,
      ),
    );
  }

  // A composite `\mathop{…}` has no structured AST representation. Keep the
  // whole scripted construct verbatim, including a leading command that the
  // located base span cannot recover (`\mathop{` has no loc of its own).
  // Splitting it into `\mathop{` + `\sum}` siblings made the lowered box
  // differ from direct KaTeX.
  final mathopBase = node.base;
  if (!textMode &&
      mathopBase is OpParseNode &&
      mathopBase.body != null &&
      mathopBase.body!.any((child) => child is OpParseNode)) {
    return <MathNode>[_rawNode(span?.slice ?? source ?? _source(node), ids)];
  }

  // The script atoms are decoded separately into the ScriptNode, so the base
  // must not capture their source. Derive the base span from KaTeX's
  // own locations: the `^`/`_` marker sits just before the script's `loc`,
  // and a located base ends at its own `loc`. No regex/indexOf on the source
  // — that is what duplicated the base in the first place.
  var baseSpan = span;
  if (span != null) {
    // An operatorname base has a command span that KaTeX's `loc` may only
    // partly cover; derive its exact extent before the generic loc logic.
    final exactBase = node.base == null
        ? null
        : _operatorNameSpan(node.base!, span);
    if (exactBase != null) {
      baseSpan = exactBase;
    } else {
      // `_i^n` and `^n_i` are both legal; the base ends at whichever script
      // marker appears first in the source. Shorthand primes have no `loc`, so
      // include their source-aware marker and remainder bounds as well.
      final baseLoc = node.base?.loc;
      final primeSpan = baseLoc != null && baseLoc.input == span.text
          ? _leadingPrimeScriptSpan(span.text, baseLoc.end, span.end)
          : null;
      final scriptStarts = <int>[
        if (node.sup?.loc?.input == span.text) node.sup!.loc!.start,
        if (node.sub?.loc?.input == span.text) node.sub!.loc!.start,
        if (primeSpan != null) primeSpan.start,
      ];
      final firstScript = scriptStarts.isEmpty
          ? null
          : scriptStarts.reduce(math.min);
      final marker = firstScript == null
          ? null
          : _scriptMarker(span.text, span.start, firstScript);
      final start = baseLoc?.start ?? span.start;
      final end = marker ?? baseLoc?.end;
      if (end != null &&
          end >= start &&
          start >= span.start &&
          end <= span.end) {
        baseSpan = span.narrow(start, end);
      }
    }
  }

  // An operatorname with an explicit limits modifier has no FunctionNode
  // representation. Keep the whole scripted construct verbatim so `\limits`
  // is not emitted as a literal sibling and the limit placement survives.
  // Only the direct operatorname base qualifies: a composite base such as
  // `\mathop{…\sum\limits}` owns its own modifier and must stay structured.
  final baseSource = node.base is OperatorNameParseNode
      ? baseSpan?.slice ?? ''
      : '';
  if (baseSource.contains(r'\limits') || baseSource.contains(r'\nolimits')) {
    return <MathNode>[_rawNode(span?.slice ?? source ?? _source(node), ids)];
  }

  // A ScriptNode encodes only its markers and script atoms (`^T`, `_i`), so
  // its own source slice is the part after the base. Recording the whole
  // `base^T` span would make the script look unprovable and degrade it to raw.
  void rememberScriptSource(MathNode script) {
    if (span == null || baseSpan == null) return;
    // KaTeX gives each `'` a loc-less `\prime` token, so the enclosing span
    // can be the whole matrix cell. The prime run's own source is exactly one
    // apostrophe per token.
    final primes = _primeRunSource(node.sup);
    if (primes != null && node.sub == null) {
      sources[script.id] = primes;
      return;
    }
    if (baseSpan.end >= span.end) return;
    final scriptSource = span.text.substring(baseSpan.end, span.end).trim();
    if (scriptSource.isNotEmpty) sources[script.id] = scriptSource;
  }

  final base = node.base;
  final chemistryBaseSpan = baseSpan;
  final mappedBase = base is OrdGroupParseNode && chemistryBaseSpan != null
      ? chemistryBaseSpan.chemistry.sources[chemistryBaseSpan.start]
      : null;
  if (mappedBase != null &&
      base is OrdGroupParseNode &&
      chemistryBaseSpan != null) {
    // Separator whitespace can widen [baseSpan] to the script marker, and
    // primes have no location of their own. The source map plus recorded command
    // length, not [baseSpan.end], defines the chemistry base precisely.
    final commandEnd = chemistryBaseSpan.start + mappedBase.latex.length;
    final commandSpan = chemistryBaseSpan.narrow(
      chemistryBaseSpan.start,
      commandEnd,
    );
    final baseNodes = _decodeNode(
      base,
      ids,
      textMode: textMode,
      span: commandSpan,
      source: commandSpan.slice.trim(),
      sources: sources,
    );
    if (span == null || span.end <= commandEnd) return baseNodes;
    final tailSpan = span.narrow(commandEnd, span.end);
    final tailSource = tailSpan.slice.trim();
    final scripts = _decodeNode(
      SupSubParseNode(
        mode: node.mode,
        base: null,
        sup: node.sup,
        sub: node.sub,
      ),
      ids,
      textMode: textMode,
      span: tailSpan,
      source: tailSource,
      sources: sources,
    );
    for (final script in scripts) {
      if (script is ScriptNode) sources[script.id] = tailSource;
    }
    return <MathNode>[...baseNodes, ...scripts];
  }
  // A composite `\mathop{…}` operator has a body; treating it as an empty
  // BigOpNode would erase the base. Let it fall through to the
  // raw-base path so its source is kept verbatim.
  if (base is OpParseNode &&
      base.body == null &&
      (base.limits || base.symbol)) {
    return <MathNode>[
      BigOpNode(
        id: ids.next(),
        operator: base.name ?? '',
        lower: scriptSlot(node.sub),
        upper: scriptSlot(node.sup),
        limits: _limitsModifier(source),
      ),
    ];
  }
  if (base is OrdGroupParseNode && base.body.isNotEmpty) {
    // A braced base changes italic-correction/script placement even for one
    // atom. Keep the braces verbatim with the scripts instead of losing them.
    // A multi-atom braced base is one opaque construct: keep it
    // and its scripts as a single verbatim node. A single-atom braced base
    // stays editable as a raw base plus ScriptNode, but must retain its
    // braces so KaTeX's italic correction is unchanged.
    if (base.body.length > 1) {
      // A prime script stays a structured, editable sibling: absorbing it
      // into the raw base made `{ab}'` collapse to one atom and could swallow
      // the following sibling. Other scripts keep the opaque
      // multi-atom base verbatim as one construct.
      final primeScript = _leadingPrimeParseCount(node.sup) > 0;
      if (primeScript) {
        final rawSource = baseSpan?.slice ?? source ?? _source(node);
        // The base span can inherit loc-less prime tokens from KaTeX's macro
        // expansion; keep only the source before the complete prime script.
        final primeSpan = _leadingPrimeScriptSpan(
          rawSource,
          0,
          rawSource.length,
        );
        final raw = primeSpan == null
            ? rawSource
            : rawSource.substring(0, primeSpan.start).trimRight();
        final primeNode = ScriptNode(
          id: ids.next(),
          superscript: scriptSlot(node.sup),
          subscript: scriptSlot(node.sub),
          explicitPrimeGroup: explicitPrimeGroup,
        );
        rememberScriptSource(primeNode);
        return <MathNode>[_rawNode(raw, ids), primeNode];
      }
      final whole = span == null || baseSpan == null
          ? source ?? _source(node)
          : _scriptedGroupSource(node, baseSpan, span);
      return <MathNode>[_rawNode(whole, ids)];
    }
    final raw = baseSpan?.slice ?? source ?? _source(node);
    final script = ScriptNode(
      id: ids.next(),
      superscript: scriptSlot(node.sup),
      subscript: scriptSlot(node.sub),
      explicitPrimeGroup: explicitPrimeGroup,
    );
    rememberScriptSource(script);
    return <MathNode>[_rawNode(raw, ids), script];
  }
  // `{}^2` renders differently from `^2`, so record the explicit
  // empty base on the ScriptNode instead of losing the distinction.
  final explicitBase = base is OrdGroupParseNode && base.body.isEmpty;
  // The empty base is encoded by `ScriptNode.explicitBase`; decoding it as
  // a verbatim `{}` raw atom would emit `{}` twice.
  final baseNodes = base == null || explicitBase
      ? <MathNode>[]
      : _decodeNodes(
          <ParseNode>[base],
          ids,
          textMode: textMode,
          span: baseSpan,
          sources: sources,
          preserveExplicitGroup: false,
        );
  final script = ScriptNode(
    id: ids.next(),
    superscript: scriptSlot(node.sup),
    subscript: scriptSlot(node.sub),
    explicitBase: explicitBase,
    explicitPrimeGroup: explicitPrimeGroup,
  );
  rememberScriptSource(script);
  return <MathNode>[...baseNodes, script];
}
