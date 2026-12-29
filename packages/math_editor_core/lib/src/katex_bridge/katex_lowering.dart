/// Lowers the editable AST directly to KaTeX parse nodes.
///
/// No LaTeX string is built or re-lexed for the document: each [MathNode] is
/// mapped to its [ParseNode] counterpart, and every atom and empty slot is
/// tagged so the patch marks the result with `SpanNode.sourceId`.
/// Constructs whose parse tree is inherently verbatim LaTeX — `RawLatexNode`
/// and the two relation symbols KaTeX builds as `HtmlMathmlNode`s — carry the
/// tag on a representative inner leaf when an outer wrapper would change
/// spacing. The empty-slot `\phantom{0}` placeholder is lexed once and cached.
library;

import 'package:katex_layout/katex_layout.dart';

import 'latex_text_escape.dart';

// The parse-level TextNode shares its name with the AST TextNode. Import it
// under a prefix so both can be used in the same lowering switch.

import '../model/ast.dart';
import '../model/math_decimal_separator.dart';
import '../model/math_document.dart';
import '../model/symbol_registry.dart'
    show MathSymbolRegistry, kBuiltInFunctionNames;
import 'chemistry.dart';
import 'soft_wrap_marker.dart';
import 'source_ref.dart';

/// Parser options for lossless lowering. Inline `\tag` input is tolerated so a
/// raw fallback node renders as it did before the fork gained tag support,
/// rather than degrading to literal text.
const KatexOptions _losslessParseOptions = KatexOptions(
  preserveInlineTags: true,
);

/// Whether shorthand prime lowering must retain a nested remainder group.
///
/// This mirrors the encoder's bare-script rule: one ASCII letter or digit is
/// emitted flat; commands, structures and multi-atom remainders stay braced.
bool _primeRemainderNeedsGroup(MathSlot slot) {
  if (slot.length != 1) return true;
  final child = slot.children.single;
  if (child is! SymbolNode || child.value.length != 1) return true;
  final code = child.value.codeUnitAt(0);
  return !((code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A));
}

/// Builds a KaTeX parse tree from a [MathDocument].
///
/// The returned nodes can be handed straight to `renderNodesToBox`. Wrapping
/// each editable atom in an `HtmlNode` with a [SourceRef] id leaves all
/// dimensions unchanged while letting consumers locate the atom or
/// placeholder that produced each span.
abstract final class KatexLowering {
  /// Lowers [document] to a list of KaTeX parse nodes.
  ///
  /// The lowering session is created per call: its caches are instance state,
  /// never process-wide mutable globals.
  ///
  /// When [forEditing] is true, editor-specific spacing adjustments are made,
  /// such as keeping binary spacing after a trailing binary operator.
  ///
  /// When [softWrap] is true, reserved zero-width `\allowbreak` markers are
  /// inserted only between safe root layout groups. Scripts stay
  /// attached to their base, raw and structured nodes stay atomic, and nested
  /// slots never gain markers. The AST, public LaTeX, editable source refs, and
  /// KaTeX dimensions are unchanged. The default is the original single-line
  /// lowering.
  ///
  /// [decimalSeparator] changes only the glyph painted for the symbol
  /// registry's `decimal_point` symbol. The AST, public LaTeX and
  /// export stay canonical `.`; the default is [MathDecimalSeparator.dot].
  ///
  /// [groupDigits] paints a thin space every three digits in a
  /// number's whole part and [visualCasesComma] paints a comma
  /// between a `cases` row's value and condition cells. Both are display
  /// only: neither changes the AST, the public LaTeX or any source ref.
  static List<ParseNode> lower(
    MathDocument document, {
    bool forEditing = false,
    bool softWrap = false,
    MathDecimalSeparator decimalSeparator = MathDecimalSeparator.dot,
    bool groupDigits = false,
    bool visualCasesComma = false,
    bool literalRaw = false,
  }) => _KatexLoweringSession(
    literalRaw: literalRaw,
    forEditing: forEditing,
    softWrap: softWrap,
    decimalSeparator: decimalSeparator,
    groupDigits: groupDigits,
    visualCasesComma: visualCasesComma,
  ).lower(document);

  /// Child indices of [slot] before which digit grouping paints a thin
  /// space.
  ///
  /// A numeric run is a maximal run of number symbols (digits and the
  /// decimal point), with scripts transparent. Runs containing a space
  /// symbol or more than one decimal point are never grouped, and only
  /// the whole part (before the single decimal point, or the whole run)
  /// groups, every three digits from the right. The cached lowering uses
  /// this at root-group assembly, where a run spans several groups.
  static Set<int> digitGroupingBoundaries(MathSlot slot) =>
      _KatexLoweringSession.digitGroupingBoundaries(slot);

  /// The untagged parse nodes painted for one digit-grouping thin space.
  ///
  /// Companion caches that assemble root groups themselves (the Flutter
  /// package's cached lowering) splice these between groups exactly as
  /// [lower] does, so both paths paint identical trees.
  static List<ParseNode> thinSpaceNodes() =>
      _KatexLoweringSession.thinSpaceNodes();

  /// Returns whether [slot] ends with a trailing binary operator that should
  /// receive trailing spacing when editing.
  static bool isTrailingBin(MathSlot slot) =>
      _KatexLoweringSession.isTrailingBin(slot);

  /// Builds the tagged empty [OrdGroupParseNode] appended after a trailing binary
  /// operator during editing.
  static ParseNode trailingBinNode(String atomId) =>
      _KatexLoweringSession.trailingBinNode(atomId);
}

/// Per-call lowering session. All caches live on the instance so they cannot
/// leak between documents or depend on call order.
class _KatexLoweringSession {
  final bool literalRaw;

  _KatexLoweringSession({
    this.literalRaw = false,
    this.forEditing = false,
    this.softWrap = false,
    this.decimalSeparator = MathDecimalSeparator.dot,
    this.groupDigits = false,
    this.visualCasesComma = false,
  });

  /// Whether editor-specific adjustments (e.g. trailing binary spacing) apply.
  final bool forEditing;

  /// Whether this root-only lowering emits reserved soft-wrap markers.
  final bool softWrap;

  /// The glyph shown for the registry's decimal point.
  final MathDecimalSeparator decimalSeparator;

  /// Whether numbers paint digit-grouping thin spaces.
  final bool groupDigits;

  /// Whether `cases` rows paint a comma before the condition.
  final bool visualCasesComma;

  /// Child indices of [slot] that follow a digit-grouping thin space.
  ///
  /// See [KatexLowering.digitGroupingBoundaries] for the run rules.
  static Set<int> digitGroupingBoundaries(MathSlot slot) {
    final result = <int>{};
    // (childIndex, isDecimalPoint) for digit/point bases of the open run;
    // scripts are transparent, a space symbol poisons the run.
    final run = <(int, bool)>[];
    var poisoned = false;

    void flush() {
      if (run.isEmpty || poisoned) {
        run.clear();
        poisoned = false;
        return;
      }
      final dotCount = run.where((entry) => entry.$2).length;
      if (dotCount > 1) {
        run.clear();
        return;
      }
      final whole = <int>[];
      for (final entry in run) {
        if (entry.$2) break;
        whole.add(entry.$1);
      }
      final wholeLength = whole.length;
      for (var k = 1; k < wholeLength; k++) {
        if ((wholeLength - k) % 3 == 0) result.add(whole[k]);
      }
      run.clear();
    }

    final children = slot.children;
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      if (child is ScriptNode) continue;
      if (child is SymbolNode && child.value == ' ') {
        poisoned = true;
        continue;
      }
      if (child is SymbolNode &&
          child.kind == SymbolKind.number &&
          child.value.length == 1 &&
          child.value.codeUnitAt(0) >= 0x30 &&
          child.value.codeUnitAt(0) <= 0x39) {
        run.add((i, false));
        continue;
      }
      if (child is SymbolNode &&
          child.kind == SymbolKind.number &&
          child.value == '.') {
        run.add((i, true));
        continue;
      }
      flush();
    }
    flush();
    return result;
  }

  /// Lowers [document] to a list of KaTeX parse nodes.
  List<ParseNode> lower(MathDocument document) {
    if (!softWrap) {
      return _lowerSlot(
        document.root,
        emptyRef: SourceRef.root.format(),
        textMode: false,
      );
    }
    return _lowerRoot(document);
  }

  /// Lowers the root one atomic layout group at a time, inserting markers only
  /// at the boundaries between those groups. Nested slots continue through the
  /// ordinary [_lowerSlot] path and therefore never receive wrap markers.
  List<ParseNode> _lowerRoot(MathDocument document) {
    if (document.root.isEmpty) {
      return _lowerSlot(
        document.root,
        emptyRef: SourceRef.root.format(),
        textMode: false,
      );
    }

    final result = <ParseNode>[];
    final groups = SoftWrapMarker.rootLayoutGroups(document.root);
    // A digit run spans root groups, so grouping is assembled here
    // between groups (after the wrap marker, keeping the space with the
    // following segment) instead of inside [_lowerSlot].
    final groupingBoundaries = groupDigits
        ? digitGroupingBoundaries(document.root)
        : const <int>{};
    var boundaryIndex = 0;
    for (var i = 0; i < groups.length; i++) {
      if (i > 0) {
        result.add(
          SoftWrapMarker.parseNode(
            boundaryIndex,
            penalty: SoftWrapMarker.breakPenaltyBetween(
              groups[i - 1],
              groups[i],
            ),
          ),
        );
      }
      if (groupingBoundaries.contains(boundaryIndex)) {
        result.addAll(_thinSpaceNodes);
      }
      result.addAll(
        _lowerSlot(
          MathSlot(groups[i]),
          emptyRef: SourceRef.root.format(),
          textMode: false,
        ),
      );
      boundaryIndex += groups[i].length;
    }
    if (forEditing && isTrailingBin(document.root)) {
      result.add(trailingBinNode(document.root.children.last.id));
    }
    return result;
  }

  // The empty-slot placeholder is lexed exactly once. Both tables
  // are process-wide constants: deriving them per lowering instance repeated
  // the symbol-table work for every field and every rebuild.
  static final List<ParseNode> _phantomNodes = List<ParseNode>.unmodifiable(
    parseToNodes(r'\phantom{0}', options: _losslessParseOptions),
  );

  // Display-only paint: a grouping thin space and the `cases`
  // condition comma, parsed once exactly as KaTeX parses them and spliced
  // in untagged (no source ref, so hit-testing skips them like markers).
  static final List<ParseNode> _thinSpaceNodes = List<ParseNode>.unmodifiable(
    parseToNodes(r'\thinspace', options: _losslessParseOptions),
  );

  /// The shared grouping paint, exposed for companion-cache assembly.
  static List<ParseNode> thinSpaceNodes() => _thinSpaceNodes;

  static final List<ParseNode> _casesCommaNodes = List<ParseNode>.unmodifiable(
    parseToNodes(',', options: _losslessParseOptions),
  );

  // KaTeX builds a few relation symbols as nested HtmlMathmlNodes rather than
  // simple AtomNodes. The AST retains only their source, so recover their
  // parse tree from KaTeX's own lexer once per distinct symbol.
  final Map<String, List<ParseNode>> _symbolCache = {};

  // Host-defined function names lower through `\operatorname{...}` so the box
  // matches the public LaTeX. `OpNode('\name')` only works for KaTeX's
  // built-ins; `\sgn` or `\operatorname{∑}` rendered as an error or vanished.
  final Map<String, List<ParseNode>> _functionNameCache = {};

  // KaTeX's symbol table is the authority for which symbols parse to
  // `textord`. The codec deliberately folds both `mathord` and `textord` into
  // [SymbolKind.variable], so lowering has to recover the distinction from
  // KaTeX itself. Deriving the set from the table (instead of a hand-written
  // list) keeps every math-mode textord — including `\nexists`, `/` and the
  // AMS glyphs — on the `TextOrdNode` path, so a lowered document renders with
  // the same font metrics and dimensions as direct KaTeX.
  static final Set<String> _textOrdSymbols = symbolsInGroup(
    ParseMode.math,
    SymbolGroup.textord,
  );

  // The one canonical identity the symbol registry marks as the decimal
  // point. Derived from the registry instead of hard-coding '.', so lowering
  // substitutes exactly the symbol the brief names.
  static final String _decimalPointLatex = MathSymbolRegistry
      .standard
      .definitions
      .firstWhere((definition) => definition.spokenKey == 'decimal_point')
      .canonicalLatex;

  // KaTeX's binary operators (Group.bin). When `forEditing` is true and a slot's
  // last child is a binary operator, an empty `OrdGroupNode` is appended to keep
  // full binary spacing after it.
  static final Set<String> _binSymbols = Set<String>.unmodifiable(
    symbolsInGroup(ParseMode.math, SymbolGroup.bin),
  );

  static bool _isBinSymbol(MathNode node) {
    if (node is! SymbolNode) return false;
    if (_textOrdSymbols.contains(node.value)) return false;
    final group = symbolGroup(ParseMode.math, node.value);
    return _binSymbols.contains(node.value) ||
        (node.kind == SymbolKind.operator &&
            group != SymbolGroup.rel &&
            group != SymbolGroup.open &&
            group != SymbolGroup.close);
  }

  static bool isTrailingBin(MathSlot slot) {
    if (slot.children.length < 2) return false;
    final last = slot.children.last;
    if (!_isBinSymbol(last)) return false;
    final prev = slot.children[slot.children.length - 2];
    if (_isBinSymbol(prev)) return false;
    if (prev is SymbolNode) {
      final grp = symbolGroup(ParseMode.math, prev.value);
      if (grp == SymbolGroup.open ||
          grp == SymbolGroup.rel ||
          prev.kind == SymbolKind.open ||
          prev.kind == SymbolKind.relation) {
        return false;
      }
    }
    return true;
  }

  static ParseNode trailingBinNode(String atomId) => HtmlParseNode(
    mode: ParseMode.math,
    attributes: <String, String>{'id': SourceRef.atom(atomId).format()},
    body: const <ParseNode>[
      OrdGroupParseNode(mode: ParseMode.math, body: <ParseNode>[]),
    ],
  );

  // KaTeX parses the whole ellipsis family as `inner` atoms. Lowering them as
  // `punct` atoms loses the inner-atom side spacing, which makes an embedded
  // `\cdots` measurably narrower than a direct KaTeX render.
  final Set<String> _innerSymbols = <String>{
    r'\ldots',
    r'\@cdots',
    r'\cdots',
    r'\ddots',
    r'\mathellipsis',
    '…',
    '⋯',
    '⋱',
  };

  /// The symbol-table spelling for a public ellipsis value. `\cdots` is an
  /// editor-facing alias for KaTeX's internal `\@cdots` glyph.
  String _innerSymbolText(String value) =>
      value == r'\cdots' ? r'\@cdots' : value;

  // Operators whose scripts sit to the side instead of stacking as limits.
  final Set<String> _noLimitsOperators = <String>{
    r'\int',
    r'\oint',
    r'\iint',
    r'\iiint',
    r'\iiiint',
    r'\idotsint',
    r'\smallint',
  };

  // Named operators that are built from glyphs rather than a single symbol.
  final Set<String> _namedOperators = <String>{
    r'\lim',
    r'\limsup',
    r'\liminf',
    r'\max',
    r'\min',
    r'\sup',
    r'\inf',
    r'\det',
    r'\gcd',
    r'\Pr',
    r'\arg',
  };

  // The only Relation symbols that KaTeX parses to HtmlMathmlNode (and which
  // the codec therefore maps back to SymbolNode instead of RawLatexNode).
  final Set<String> _htmlMathmlSymbols = <String>{r'\neq', r'\notin'};

  // `\vdots` is a KaTeX macro that expands to this glyph plus a rule; the
  // codec keeps the glyph as `\varvdots`. Lower it from the public command so
  // the edited document renders exactly like a direct `\vdots`.
  final Map<String, String> _macroSourceSymbols = <String, String>{
    r'\varvdots': r'\vdots',
    // `\dots` picks `\dotso`/`\dotsc`/`\dotsb`/`\dotsi` from its context;
    // lower the public command verbatim so KaTeX resolves it again.
    r'\dots': r'\dots',
  };

  // ---------------------------------------------------------------------------
  // Slots
  // ---------------------------------------------------------------------------

  List<ParseNode> _lowerSlot(
    MathSlot slot, {
    required String emptyRef,
    required bool textMode,
  }) {
    if (slot.isEmpty) {
      return <ParseNode>[_tag(emptyRef, _phantomNodes, ParseMode.math)];
    }

    final result = <ParseNode>[];
    // Digit grouping is display-only paint between number symbols.
    final groupingBoundaries = groupDigits && !textMode
        ? digitGroupingBoundaries(slot)
        : const <int>{};
    RawLatexNode? previousRaw;
    for (var index = 0; index < slot.children.length; index++) {
      if (groupingBoundaries.contains(index)) {
        result.addAll(_thinSpaceNodes);
      }
      final child = slot.children[index];
      if (child is ChemistryNode) {
        final translated = _chemistryTranslation(child.latex);
        if (translated != null) {
          final body = _rawBody(translated);
          final scripted =
              index + 1 < slot.children.length &&
              slot.children[index + 1] is ScriptNode;
          if (scripted) {
            // Scripts on chemistry apply to the whole formula/reaction. Keep
            // the translated braced group untagged so KaTeX uses its direct
            // group rules, and put the editable source id on the transparent
            // outer wrapper instead of perturbing an inner atom.
            result.add(
              _tag(SourceRef.atom(child.id).format(), <ParseNode>[
                OrdGroupParseNode(mode: ParseMode.math, body: body),
              ], ParseMode.math),
            );
            previousRaw = null;
            continue;
          }
          if (body.length > 1) {
            // Preserve KaTeX's original top-level atom classes, just as for a
            // multi-atom raw node. The AST child remains one soft-wrap group.
            result.addAll(_tagRawAtoms(child.id, body));
            previousRaw = null;
            continue;
          }
        }
      }
      // A verbatim fallback that expanded to several parse nodes must be
      // spliced in directly: wrapping them in any single node changes spacing
      // and would break the property-2 guarantee of the safety net.
      // Tag one representative inner leaf instead, so the raw child still has
      // exact hit geometry without changing the surrounding atom classes.
      if (child is RawLatexNode) {
        final verbatim = _rawBody(child.latex, textMode: textMode);
        if (verbatim.length > 1) {
          result.addAll(_tagRawAtoms(child.id, verbatim));
          previousRaw = null;
          continue;
        }
      }
      if (child is ScriptNode) {
        // Scripts are siblings: attach to the preceding lowered
        // node, or use an empty base when first in the slot.
        final base = result.isEmpty
            ? OrdGroupParseNode(mode: ParseMode.math, body: const <ParseNode>[])
            : result.removeLast();
        result.add(
          _lowerScript(
            child,
            base: previousRaw == null
                ? base
                : _rawScriptBase(previousRaw, base),
            textMode: textMode,
          ),
        );
      } else {
        result.add(_lowerNode(child, textMode: textMode));
      }
      previousRaw = child is RawLatexNode ? child : null;
    }
    if (forEditing && !textMode && isTrailingBin(slot)) {
      result.add(trailingBinNode(slot.children.last.id));
    }
    return result;
  }

  /// Keeps a raw base's concrete parse-node type visible to KaTeX's supsub
  /// builder when a script attaches to it.
  ///
  /// KaTeX delegates scripts on accents, horizontal braces and operators to
  /// specialised builders that branch on the *runtime type* of the base. An
  /// id-carrying [HtmlParseNode] wrapper hides that type, so a script on
  /// `\hat{x}`, `\underbrace{a}` or `\mathop{a}\limits` would be placed by the
  /// generic path and render at a different size. For
  /// those constructs, move the id to an inner atom — the same technique
  /// [_verbatim] uses for `HtmlMathmlNode` — so the outer type survives.
  ParseNode _rawScriptBase(RawLatexNode node, ParseNode tagged) {
    final body = _rawBody(node.latex);
    if (body.length != 1) return tagged;
    final root = body.single;
    if (root is! AccentParseNode &&
        root is! AccentUnderParseNode &&
        root is! HorizBraceParseNode &&
        root is! OpParseNode &&
        root is! OperatorNameParseNode) {
      return tagged;
    }
    final id = SourceRef.atom(node.id).format();
    return _injectIdInLeaf(root, id) ?? tagged;
  }

  /// Tags the first leaf in [body] that can be rebuilt without changing its
  /// parse-node shape or atom class.
  ///
  /// Multi-atom raw LaTeX cannot carry an id on a wrapper around the whole
  /// fragment: KaTeX's spacing pass would see one atom instead of the original
  /// sequence. Reusing [_injectIdInLeaf] leaves every outer node intact and
  /// gives the renderer one exact caret/hit box for the raw child.
  List<ParseNode> _tagRawAtoms(String id, List<ParseNode> body) {
    final ref = SourceRef.atom(id).format();
    for (var i = 0; i < body.length; i++) {
      final tagged = _injectIdInLeaf(body[i], ref);
      if (tagged == null) continue;
      return <ParseNode>[
        for (var j = 0; j < body.length; j++)
          if (j == i) tagged else body[j],
      ];
    }
    return body;
  }

  /// Rebuilds [node] with the source id injected into its first leaf atom,
  /// or returns null when the node shape is not one we can rewrite safely.
  ParseNode? _injectIdInLeaf(ParseNode node, String id) {
    if (node is ColorParseNode) {
      final body = node.body;
      if (body.isEmpty) return null;
      final inner = _injectIdInLeaf(body.first, id);
      if (inner == null) return null;
      return ColorParseNode(
        mode: node.mode,
        color: node.color,
        body: <ParseNode>[inner, ...body.skip(1)],
        loc: node.loc,
      );
    }
    if (node is SizingParseNode) {
      final body = node.body;
      if (body.isEmpty) return null;
      final inner = _injectIdInLeaf(body.first, id);
      if (inner == null) return null;
      return SizingParseNode(
        mode: node.mode,
        size: node.size,
        body: <ParseNode>[inner, ...body.skip(1)],
        loc: node.loc,
      );
    }
    if (node is SupSubParseNode && node.base != null) {
      final inner = _injectIdInLeaf(node.base!, id);
      if (inner == null) return null;
      return SupSubParseNode(
        mode: node.mode,
        base: inner,
        sup: node.sup,
        sub: node.sub,
        loc: node.loc,
      );
    }
    if (node is AccentParseNode) {
      final inner = _injectIdInLeaf(node.base, id);
      if (inner == null) return null;
      return AccentParseNode(
        mode: node.mode,
        label: node.label,
        base: inner,
        loc: node.loc,
        isStretchy: node.isStretchy,
        isShifty: node.isShifty,
      );
    }
    if (node is AccentUnderParseNode) {
      final inner = _injectIdInLeaf(node.base, id);
      if (inner == null) return null;
      return AccentUnderParseNode(
        mode: node.mode,
        label: node.label,
        base: inner,
        loc: node.loc,
        isStretchy: node.isStretchy,
        isShifty: node.isShifty,
      );
    }
    if (node is HorizBraceParseNode) {
      final inner = _injectIdInLeaf(node.base, id);
      if (inner == null) return null;
      return HorizBraceParseNode(
        mode: node.mode,
        label: node.label,
        isOver: node.isOver,
        base: inner,
        loc: node.loc,
      );
    }
    if (node is OpParseNode && node.body != null && node.body!.isNotEmpty) {
      final body = node.body!;
      final inner = _injectIdInLeaf(body.first, id);
      if (inner == null) return null;
      return node.copyWith(body: <ParseNode>[inner, ...body.skip(1)]);
    }
    if (node is OperatorNameParseNode && node.body.isNotEmpty) {
      final body = node.body;
      final inner = _injectIdInLeaf(body.first, id);
      if (inner == null) return null;
      return node.copyWith(body: <ParseNode>[inner, ...body.skip(1)]);
    }
    if (node is LeftRightParseNode) {
      final body = node.body;
      for (var i = 0; i < body.length; i++) {
        final inner = _injectIdInLeaf(body[i], id);
        if (inner == null) continue;
        return LeftRightParseNode(
          mode: node.mode,
          left: node.left,
          right: node.right,
          rightColor: node.rightColor,
          body: <ParseNode>[
            for (var j = 0; j < body.length; j++)
              if (j == i) inner else body[j],
          ],
          loc: node.loc,
        );
      }
      return null;
    }
    if (node is OrdGroupParseNode && node.body.isNotEmpty) {
      final body = node.body;
      final inner = _injectIdInLeaf(body.first, id);
      if (inner == null) return null;
      return OrdGroupParseNode(
        mode: node.mode,
        body: <ParseNode>[inner, ...body.skip(1)],
        semisimple: node.semisimple,
        loc: node.loc,
      );
    }
    if (node is FontParseNode) {
      final inner = _injectIdInLeaf(node.body, id);
      if (inner == null) return null;
      return FontParseNode(
        mode: node.mode,
        font: node.font,
        body: inner,
        loc: node.loc,
      );
    }
    // A leaf atom: tag just this span so hit-testing still finds the raw base.
    if (node is MathOrdParseNode ||
        node is TextOrdParseNode ||
        node is AtomParseNode ||
        node is SpacingParseNode) {
      return _tag(id, <ParseNode>[node], node.mode);
    }
    return null;
  }

  /// Lowers a script slot the way the codec's `_encodeScriptSlot` does: a
  /// single child is emitted bare, several children form an [OrdGroupParseNode],
  /// and an empty slot gets its own placeholder.
  ParseNode _lowerScriptSlot(
    MathSlot slot, {
    required String emptyRef,
    required bool textMode,
    bool explicitPrimeGroup = false,
  }) {
    // KaTeX parses leading primes as plain `\prime` TextOrdNodes, including
    // mixed scripts such as `x''^2`. Tagging those atoms changes kerning, so
    // keep the prime run untagged and lower only the remaining script normally.
    var primeCount = 0;
    for (final child in slot.children) {
      if (child is! SymbolNode || child.value != r'\prime') break;
      primeCount++;
    }
    if (primeCount > 0) {
      final remainder = MathSlot(slot.children.skip(primeCount).toList());
      final body = <ParseNode>[
        for (var i = 0; i < primeCount; i++)
          TextOrdParseNode(mode: ParseMode.math, text: r'\prime'),
      ];
      if (!remainder.isEmpty) {
        final lowered = _lowerSlot(
          remainder,
          emptyRef: emptyRef,
          textMode: textMode,
        );
        if (explicitPrimeGroup || !_primeRemainderNeedsGroup(remainder)) {
          // `^{\prime...}` parses as one flat explicit group.
          body.addAll(lowered);
        } else {
          // `'^{...}` parses as primes plus a nested remainder group, while
          // `''^2` keeps its single bare atom flat.
          body.add(OrdGroupParseNode(mode: ParseMode.math, body: lowered));
        }
      }
      return OrdGroupParseNode(mode: ParseMode.math, body: body);
    }
    if (slot.children.length > 1) {
      return OrdGroupParseNode(
        mode: ParseMode.math,
        body: _lowerSlot(slot, emptyRef: emptyRef, textMode: textMode),
      );
    }
    if (slot.isEmpty) {
      // An explicit `{}` script in decoded LaTeX renders as no box in KaTeX;
      // a visible phantom square would widen the lowered document.
      return _tag(emptyRef, <ParseNode>[
        OrdGroupParseNode(mode: ParseMode.math, body: const <ParseNode>[]),
      ], ParseMode.math);
    }
    final child = slot.children.first;
    // The encoder braces a structural script (`^{\frac{}{}}`); KaTeX parses
    // those braces into an OrdGroup. Emitting a bare Fraction/Radical here
    // changes the script's sizing and box dimensions.
    if (child is FractionNode &&
        child.numerator.isEmpty &&
        child.denominator.isEmpty) {
      // An empty editable fraction slot lowers to a phantom placeholder,
      // which is wider than KaTeX's empty `{}` argument. In a script the
      // encoded form is `\frac{}{}`, so use KaTeX's own parse.
      return OrdGroupParseNode(
        mode: ParseMode.math,
        body: _rawBody(r'\frac{}{}'),
      );
    }
    if (child is FractionNode ||
        child is RadicalNode ||
        child is MatrixNode ||
        child is DelimiterNode ||
        child is BigOpNode) {
      return OrdGroupParseNode(
        mode: ParseMode.math,
        body: _lowerSlot(slot, emptyRef: emptyRef, textMode: textMode),
      );
    }
    return _lowerNode(child, textMode: textMode);
  }

  // ---------------------------------------------------------------------------
  // Nodes
  // ---------------------------------------------------------------------------

  ParseNode _lowerNode(MathNode node, {required bool textMode}) {
    return switch (node) {
      FutureMathNode() => throw StateError('Unknown node ${node.id}'),
      SymbolNode() => _lowerSymbol(node, textMode: textMode),
      CommandBufferNode(:final id, :final buffer) => _tag(
        SourceRef.atom(id).format(),
        _literalText('\\$buffer'),
        ParseMode.math,
      ),
      ChemistryNode(:final id, :final latex) => _lowerChemistry(id, latex),
      RawLatexNode(:final id, :final latex) => _lowerRaw(
        id,
        latex,
        textMode: textMode,
      ),
      FunctionNode(:final id, :final name) => _tag(
        SourceRef.atom(id).format(),
        kBuiltInFunctionNames.contains(name)
            ? <ParseNode>[
                OpParseNode(
                  mode: ParseMode.math,
                  limits: false,
                  parentIsSupSub: false,
                  symbol: false,
                  name: '\\$name',
                ),
              ]
            : _functionNameCache.putIfAbsent(
                name,
                () => parseToNodes(
                  '\\operatorname{$name}',
                  options: _losslessParseOptions,
                ),
              ),
        ParseMode.math,
      ),
      FractionNode(:final numerator, :final denominator) => GenfracParseNode(
        mode: ParseMode.math,
        numer: _group(numerator, node.id, 0, textMode),
        denom: _group(denominator, node.id, 1, textMode),
        hasBarLine: true,
        continued: false,
      ),
      RadicalNode(:final id, :final index, :final radicand) => SqrtParseNode(
        mode: ParseMode.math,
        index: index == null ? null : _group(index, id, 0, textMode),
        body: _group(radicand, id, index == null ? 0 : 1, textMode),
      ),
      DelimiterNode(:final id, :final left, :final right, :final body) =>
        LeftRightParseNode(
          mode: ParseMode.math,
          left: left,
          right: right,
          body: _lowerSlot(
            body,
            emptyRef: SourceRef.slot(id, 0).format(),
            textMode: textMode,
          ),
        ),
      BigOpNode(
        :final id,
        :final operator,
        :final lower,
        :final upper,
        :final limits,
      ) =>
        _lowerBigOp(id, operator, lower, upper, textMode, limits),
      TextNode(:final id, :final body) => TextParseNode(
        mode: ParseMode.math,
        font: r'\text',
        body: _lowerSlot(
          body,
          emptyRef: SourceRef.slot(id, 0).format(),
          textMode: true,
        ),
      ),
      MatrixNode() => _lowerMatrix(node, textMode: textMode),
      ScriptNode() => _lowerScript(
        node,
        base: OrdGroupParseNode(
          mode: ParseMode.math,
          body: const <ParseNode>[],
        ),
        textMode: textMode,
      ),
    };
  }

  /// Lowers one source-atomic chemistry command through the bounded translator.
  ///
  /// Manually constructed or unsupported nodes retain their literal source via
  /// the ordinary raw fallback instead of reaching KaTeX's undefined `\ce`.
  ParseNode _lowerChemistry(String id, String latex) {
    final translated = _chemistryTranslation(latex);
    return _lowerRaw(id, translated ?? '\\text{${escapeLatexText(latex)}}');
  }

  String? _chemistryTranslation(String latex) {
    try {
      final prepared = ChemistryPreprocessor.prepare(latex);
      final source = prepared.sources[0];
      if (prepared.sources.length != 1 ||
          source == null ||
          source.latex != latex ||
          !source.supported) {
        return null;
      }
      return ChemistryTranslator.translateBody(source.body);
    } on FormatException {
      return null;
    }
  }

  /// Lowers a verbatim raw node.
  ///
  /// KaTeX builds a few relations (notably `\not`) as `HtmlMathmlNode`s. An
  /// outer id-carrying `HtmlNode` would make the spacing pass treat the
  /// construct as a full atom on both sides, changing the width when
  /// it follows a binary operator. Tag an inner glyph instead, the same way
  /// [_verbatim] handles `\neq`/`\notin`.
  ParseNode _lowerRaw(String id, String latex, {bool textMode = false}) {
    final ref = SourceRef.atom(id).format();
    final body = _rawBody(latex, textMode: textMode);
    if (body.isEmpty) {
      // KaTeX parses a verbatim node that holds only a `%` comment tail (or
      // any other zero-atom source) to nothing. Tagging it as an id-carrying
      // HtmlNode would add a phantom spacing atom: after a binary operator it
      // makes KaTeX apply binary spacing, widening the lowered render (e.g.
      // `a+%`: direct 1.3064, lowered 1.5286). A semisimple empty group is a
      // fragment, so it contributes no atom to the spacing pass and lowered
      // dimensions stay identical to a direct KaTeX render. The raw node is
      // still encoded verbatim, preserving source fidelity.
      return OrdGroupParseNode(
        mode: ParseMode.math,
        body: const <ParseNode>[],
        semisimple: true,
      );
    }
    if (body.length == 1) {
      if (body.single is HtmlMathmlParseNode) {
        final tagged = _injectIdInMathml(body.single, ref);
        if (tagged != null) return tagged;
      }
      // Only these wrappers change spacing when tagged as a whole; every
      // other single-node body keeps the id-carrying HtmlNode used by the
      // rest of lowering (and by the existing dimension corpus).
      if (body.single is ColorParseNode || body.single is SizingParseNode) {
        final inner = _injectIdInLeaf(body.single, ref);
        if (inner != null) return inner;
      }
    }
    if (body.length > 1) {
      // A single id-carrying HtmlNode around several atoms changes the
      // spacing pass's atom classes, so a whole-document verbatim fallback
      // would not render identically. Keep the atoms spliced and tag only one
      // representative inner leaf; the raw node remains a single editable
      // child while double-tap hit-testing retains an exact source position.
      return OrdGroupParseNode(
        mode: ParseMode.math,
        body: _tagRawAtoms(id, body),
      );
    }
    return _tag(ref, body, ParseMode.math);
  }

  ParseNode? _injectIdInMathml(ParseNode node, String id) {
    if (node is HtmlMathmlParseNode) {
      var injected = false;
      final html = node.html.map((child) {
        final result = _injectIdInMathml(child, id);
        if (result != null) injected = true;
        return result ?? child;
      }).toList();
      final mathml = node.mathml.map((child) {
        final result = _injectIdInMathml(child, id);
        if (result != null) injected = true;
        return result ?? child;
      }).toList();
      if (!injected) return null;
      return HtmlMathmlParseNode(mode: node.mode, html: html, mathml: mathml);
    }
    if (node is MclassParseNode) {
      var injected = false;
      final body = node.body.map((child) {
        final result = _injectIdInMathml(child, id);
        if (result != null) injected = true;
        return result ?? child;
      }).toList();
      if (!injected) return null;
      return MclassParseNode(
        mode: node.mode,
        mclass: node.mclass,
        body: body,
        isCharacterBox: node.isCharacterBox,
      );
    }
    if (node is OrdGroupParseNode) {
      var injected = false;
      final body = node.body.map((child) {
        final result = _injectIdInMathml(child, id);
        if (result != null) injected = true;
        return result ?? child;
      }).toList();
      if (!injected) return null;
      return OrdGroupParseNode(
        mode: node.mode,
        body: body,
        semisimple: node.semisimple,
      );
    }
    if (node is MathOrdParseNode ||
        node is TextOrdParseNode ||
        node is AtomParseNode) {
      return _tag(id, <ParseNode>[node], node.mode);
    }
    return null;
  }

  /// Fences used by the delimited matrix environments. `matrix` and `aligned`
  /// are absent and lower to a bare [ArrayParseNode].
  final Map<String, List<String>> _matrixDelimiters = <String, List<String>>{
    'pmatrix': <String>['(', ')'],
    'bmatrix': <String>['[', ']'],
    'cases': <String>[r'\{', '.'],
    'vmatrix': <String>['|', '|'],
    'Vmatrix': <String>[r'\Vert', r'\Vert'],
  };

  /// Lowers a [MatrixNode] to KaTeX's `array` parse tree.
  ///
  /// The [ArrayParseNode] fields mirror what KaTeX's own environment parser emits
  /// for each environment (column specs, stretch, jot, separation, tags), so a
  /// lowered document renders with the same dimensions as its canonical LaTeX. Each cell is lowered through [_lowerSlot], so its atoms and any
  /// empty-slot placeholder carry the ids the painter needs.
  ParseNode _lowerMatrix(MatrixNode node, {required bool textMode}) {
    final env = node.environment;
    // An empty environment has no editable cell to tag; KaTeX's own parse of
    // the verbatim source gives the exact dimensions. Lowering the
    // placeholder cell would add the phantom square and change the box.
    if (node.rows.length == 1 &&
        node.rows.first.length == 1 &&
        node.rows.first.first.isEmpty) {
      final parsed = _rawBody('\\begin{$env}\\end{$env}');
      if (parsed.isNotEmpty) return parsed.single;
    }
    final isAligned = env == 'aligned';
    final style = isAligned ? MathStyle.display : MathStyle.text;
    final rowCount = node.rows.length;
    final body = <List<ParseNode>>[];
    var cellIndex = 0;
    for (final row in node.rows) {
      final cells = <ParseNode>[];
      for (var c = 0; c < row.length; c++) {
        var cellBody = _lowerSlot(
          row[c],
          emptyRef: SourceRef.slot(node.id, cellIndex).format(),
          textMode: textMode,
        );
        if (visualCasesComma &&
            env == 'cases' &&
            c == 0 &&
            row.length >= 2 &&
            !row[c].isEmpty) {
          // Paint the separator comma before the condition cell.
          // Lowering only — the AST and LaTeX never carry it.
          cellBody = <ParseNode>[...cellBody, ..._casesCommaNodes];
        }
        if (isAligned && c.isOdd) {
          // KaTeX inserts an empty group before odd `aligned` cells.
          cellBody = <ParseNode>[
            OrdGroupParseNode(mode: ParseMode.math, body: const <ParseNode>[]),
            ...cellBody,
          ];
        }
        cells.add(
          StylingParseNode(
            mode: ParseMode.math,
            style: style,
            resetFont: true,
            body: <ParseNode>[
              OrdGroupParseNode(mode: ParseMode.math, body: cellBody),
            ],
          ),
        );
        cellIndex++;
      }
      body.add(cells);
    }

    final maxCols = node.rows.fold<int>(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    final array = ArrayParseNode(
      mode: ParseMode.math,
      body: body,
      rowGaps: List<Measurement?>.filled(rowCount > 0 ? rowCount - 1 : 0, null),
      hLinesBeforeRow: List<List<bool>>.generate(rowCount + 1, (_) => <bool>[]),
      arraystretch: env == 'cases' ? 1.2 : 1.0,
      addJot: isAligned ? true : null,
      hskipBeforeAndAfter: isAligned || env == 'cases' ? null : false,
      colSeparationType: isAligned ? ColumnSeparationType.align : null,
      cols: _matrixColumns(env, maxCols),
      tags: isAligned
          ? List<ArrayRowTag>.filled(rowCount, ArrayRowTag.none)
          : null,
      leqno: isAligned ? false : null,
    );

    final delimiters = _matrixDelimiters[env];
    if (delimiters == null) return array;
    return LeftRightParseNode(
      mode: ParseMode.math,
      left: delimiters.first,
      right: delimiters.last,
      body: <ParseNode>[array],
    );
  }

  /// Builds the column specs KaTeX uses for [env].
  List<AlignSpec> _matrixColumns(String env, int maxCols) {
    switch (env) {
      case 'cases':
        return const <AlignSpec>[
          AlignSpec.align(ColumnAlignment.left, pregap: 0, postgap: 1),
          AlignSpec.align(ColumnAlignment.left, pregap: 0, postgap: 0),
        ];
      case 'aligned':
        return List<AlignSpec>.generate(maxCols, (i) {
          return AlignSpec.align(
            i.isOdd ? ColumnAlignment.left : ColumnAlignment.right,
            pregap: 0,
            postgap: 0,
          );
        });
      default:
        return List<AlignSpec>.generate(
          maxCols,
          (_) => const AlignSpec.align(ColumnAlignment.center),
        );
    }
  }

  ParseNode _lowerBigOp(
    String id,
    String operator,
    MathSlot? lower,
    MathSlot? upper,
    bool textMode,
    bool? limits,
  ) {
    final op = OpParseNode(
      mode: ParseMode.math,
      limits: limits ?? !_noLimitsOperators.contains(operator),
      parentIsSupSub: false,
      symbol: !_namedOperators.contains(operator),
      name: operator,
      // KaTeX sets this for an explicit `\limits`/`\nolimits`. Without it the
      // supsub builder skips the op-specific placement path and renders the
      // scripts at a completely different size.
      alwaysHandleSupSub: limits == null ? null : true,
    );
    if (lower == null && upper == null) return op;
    final upperIndex = lower != null ? 1 : 0;
    return SupSubParseNode(
      mode: ParseMode.math,
      base: op,
      sup: upper == null
          ? null
          : _lowerLimitSlot(
              upper,
              emptyRef: SourceRef.slot(id, upperIndex).format(),
              textMode: textMode,
            ),
      sub: lower == null
          ? null
          : _lowerLimitSlot(
              lower,
              emptyRef: SourceRef.slot(id, 0).format(),
              textMode: textMode,
            ),
    );
  }

  ParseNode _lowerLimitSlot(
    MathSlot slot, {
    required String emptyRef,
    required bool textMode,
  }) {
    if (slot.isEmpty) {
      return _tag(emptyRef, _phantomNodes, ParseMode.math);
    }
    if (slot.children.length > 1) {
      return OrdGroupParseNode(
        mode: ParseMode.math,
        body: _lowerSlot(slot, emptyRef: emptyRef, textMode: textMode),
      );
    }
    final child = slot.children.first;
    if (child is FractionNode ||
        child is RadicalNode ||
        child is MatrixNode ||
        child is DelimiterNode ||
        child is BigOpNode) {
      return OrdGroupParseNode(
        mode: ParseMode.math,
        body: _lowerSlot(slot, emptyRef: emptyRef, textMode: textMode),
      );
    }
    return _lowerNode(child, textMode: textMode);
  }

  ParseNode _lowerScript(
    ScriptNode node, {
    required ParseNode base,
    required bool textMode,
  }) {
    final subscriptIndex = node.superscript != null ? 1 : 0;
    return SupSubParseNode(
      mode: ParseMode.math,
      base: base,
      sup: node.superscript == null
          ? null
          : _lowerScriptSlot(
              node.superscript!,
              emptyRef: SourceRef.slot(node.id, 0).format(),
              textMode: textMode,
              explicitPrimeGroup: node.explicitPrimeGroup,
            ),
      sub: node.subscript == null
          ? null
          : _lowerScriptSlot(
              node.subscript!,
              emptyRef: SourceRef.slot(node.id, subscriptIndex).format(),
              textMode: textMode,
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  OrdGroupParseNode _group(
    MathSlot slot,
    String ownerId,
    int slotIndex,
    bool textMode,
  ) {
    return OrdGroupParseNode(
      mode: ParseMode.math,
      body: _lowerSlot(
        slot,
        emptyRef: SourceRef.slot(ownerId, slotIndex).format(),
        textMode: textMode,
      ),
    );
  }

  HtmlParseNode _tag(String id, List<ParseNode> body, ParseMode mode) {
    return HtmlParseNode(
      mode: mode,
      attributes: <String, String>{'id': id},
      body: body,
    );
  }

  /// Parses verbatim LaTeX, falling back to literal text when KaTeX cannot
  /// parse it (an unknown or still-incomplete command from inline command mode). Both branches produce one tagged atom.
  ///
  /// With [textMode] the source is read as part of a `\text{}` body, where
  /// `\c{s}` is a letter with a cedilla and not math.
  List<ParseNode> _rawBody(String latex, {bool textMode = false}) {
    if (literalRaw) return _literalText(latex);
    if (textMode) {
      if (_textBody(latex) case final body?) return body;
    }
    // A raw fallback may wrap chemistry that is not itself a `ChemistryNode`
    // (e.g. `\mathrm{\ce{H2O}}`, `\boxed{\ce{H2O}}`). KaTeX has no `\ce`, so
    // substitute the translated command first; otherwise the raw body shows
    // the command name as literal text.
    final substituted = substituteChemistryCommands(latex);
    if (substituted != latex) {
      try {
        return parseToNodes(substituted, options: _losslessParseOptions);
      } on KatexParseException {
        // Text mode cannot host the translated math. Show the unmarked
        // chemistry body so the formula stays readable.
        final readable = substituteChemistryAsText(latex);
        if (readable != latex) {
          try {
            return parseToNodes(readable, options: _losslessParseOptions);
          } on KatexParseException {
            // Fall back to the original source below.
          }
        }
      }
    }
    try {
      return parseToNodes(latex, options: _losslessParseOptions);
    } on KatexParseException {
      return _literalText(latex);
    }
  }

  /// The nodes KaTeX builds for [latex] inside `\text{}`, or null when it
  /// rejects them there.
  static List<ParseNode>? _textBody(String latex) {
    try {
      final nodes = parseToNodes(
        '\\text{$latex}',
        options: _losslessParseOptions,
      );
      return switch (nodes) {
        [TextParseNode(:final body)] => body,
        _ => null,
      };
    } on KatexParseException {
      return null;
    }
  }

  /// The letters beyond ASCII that were lowered before, by mode and value.
  final Map<(String, bool), ParseNode> _letterCache = {};

  /// Lowers a letter KaTeX's symbol table does not know, as its parser does.
  ///
  /// KaTeX takes `é` apart and puts an accent over its own `e`. It has no
  /// glyph for `é` itself, so without this the letter had no width and lay on
  /// top of the next one.
  ParseNode? _lowerLetter(String value, {required bool textMode}) {
    if (value.runes.every((rune) => rune < 0x80)) return null;
    if (symbolGroup(textMode ? ParseMode.text : ParseMode.math, value) !=
        null) {
      return null;
    }
    return _letterCache.putIfAbsent((value, textMode), () {
      List<ParseNode>? body;
      try {
        body = textMode
            ? _textBody(value)
            : parseToNodes(value, options: _losslessParseOptions);
      } on KatexParseException {
        // KaTeX does not know the accent; the letter is drawn as it is.
      }
      return switch (body) {
        [final AccentParseNode letter] => letter,
        _ => TextOrdParseNode(mode: ParseMode.text, text: value),
      };
    });
  }

  /// Builds parse nodes that show [source] literally in a text group.
  ///
  /// Used for the transient command buffer, which may be an undefined control
  /// sequence such as `\al` while the user is still typing, and as the
  /// fallback for raw LaTeX KaTeX cannot parse.
  List<ParseNode> _literalText(String source) => parseToNodes(
    '\\text{${escapeLatexText(source)}}',
    options: _losslessParseOptions,
  );

  /// Lexes verbatim LaTeX (the only place lowering needs KaTeX's lexer) and
  /// tags its rendered atom with [id].
  ///
  /// For the two relation symbols KaTeX builds as `HtmlMathmlNode`s, an outer
  /// `HtmlNode` cannot preserve spacing: the patch turns it into a
  /// normal `SpanNode`, which the spacing pass treats as a real atom on both
  /// sides instead of a partial group that only spaces on the left. Wrapping
  /// the single inner glyph atom instead keeps the box tree — and hence every
  /// dimension — identical while still tagging exactly one span.
  /// KaTeX builds `\varΓ`…`\varΩ` as a font node; the codec keeps them as
  /// structured symbols, so lowering must recover that parse tree rather than
  /// treating the command name as a literal glyph.
  final Set<String> _varGreekSymbols = <String>{
    r'\varGamma',
    r'\varDelta',
    r'\varTheta',
    r'\varLambda',
    r'\varXi',
    r'\varPi',
    r'\varSigma',
    r'\varUpsilon',
    r'\varPhi',
    r'\varPsi',
    r'\varOmega',
  };

  List<ParseNode> _verbatim(String latex, String id) {
    if (!_htmlMathmlSymbols.contains(latex)) {
      return parseToNodes(latex, options: _losslessParseOptions);
    }
    final cached = _symbolCache.putIfAbsent(
      latex,
      () => parseToNodes(latex, options: _losslessParseOptions),
    );
    var injected = false;

    ParseNode visit(ParseNode node) {
      if (injected) return node;
      if (node is AtomParseNode) {
        injected = true;
        return HtmlParseNode(
          mode: node.mode,
          attributes: <String, String>{'id': id},
          body: <ParseNode>[node],
        );
      }
      if (node is HtmlMathmlParseNode) {
        return HtmlMathmlParseNode(
          mode: node.mode,
          html: node.html.map(visit).toList(),
          mathml: node.mathml,
        );
      }
      if (node is MclassParseNode) {
        return MclassParseNode(
          mode: node.mode,
          mclass: node.mclass,
          body: node.body.map(visit).toList(),
          isCharacterBox: node.isCharacterBox,
        );
      }
      if (node is OrdGroupParseNode) {
        return OrdGroupParseNode(
          mode: node.mode,
          body: node.body.map(visit).toList(),
          semisimple: node.semisimple,
        );
      }
      return node;
    }

    final result = cached.map(visit).toList();
    if (!injected) {
      // Defensive fallback for an unexpected KaTeX parse shape.
      return <ParseNode>[_tag(id, cached, ParseMode.math)];
    }
    return result;
  }

  ParseNode _lowerSymbol(SymbolNode node, {required bool textMode}) {
    final ref = SourceRef.atom(node.id).format();
    final macroSource = _macroSourceSymbols[node.value];
    if (!textMode &&
        (_htmlMathmlSymbols.contains(node.value) ||
            _varGreekSymbols.contains(node.value) ||
            node.value == r'\prime' ||
            macroSource != null)) {
      if (macroSource != null) {
        return _tag(ref, _rawBody(macroSource), ParseMode.math);
      }
      if (_varGreekSymbols.contains(node.value) || node.value == r'\prime') {
        return _tag(ref, _rawBody(node.value), ParseMode.math);
      }
      return _verbatim(node.value, ref).single;
    }
    return _tag(ref, <ParseNode>[
      _symbolNode(node, textMode: textMode),
    ], textMode ? ParseMode.text : ParseMode.math);
  }

  ParseNode _symbolNode(SymbolNode node, {required bool textMode}) {
    final value = node.value;
    if (_lowerLetter(value, textMode: textMode) case final letter?) {
      return letter;
    }
    if (textMode) {
      return value == ' '
          ? SpacingParseNode(mode: ParseMode.text, text: ' ')
          : TextOrdParseNode(mode: ParseMode.text, text: value);
    }

    // The registry's decimal_point symbol is the only symbol whose
    // painted glyph follows the host's separator. It keeps its number/textord
    // atom class, so the substituted comma adds no punctuation spacing.
    if (node.kind == SymbolKind.number && value == _decimalPointLatex) {
      return TextOrdParseNode(
        mode: ParseMode.math,
        text: decimalSeparator.glyph,
      );
    }

    // The model stores the public `\cdots` with the typed `variable` kind, but
    // KaTeX still gives it inner-atom spacing. The value is authoritative for
    // the parse family, independently of the editing kind.
    if (_innerSymbols.contains(value)) {
      return AtomParseNode(
        mode: ParseMode.math,
        text: _innerSymbolText(value),
        family: SymbolGroup.inner,
      );
    }
    return switch (node.kind) {
      SymbolKind.number => TextOrdParseNode(mode: ParseMode.math, text: value),
      SymbolKind.variable =>
        _textOrdSymbols.contains(value)
            ? TextOrdParseNode(mode: ParseMode.math, text: value)
            : MathOrdParseNode(mode: ParseMode.math, text: value),
      SymbolKind.operator =>
        _textOrdSymbols.contains(value)
            ? TextOrdParseNode(mode: ParseMode.math, text: value)
            : AtomParseNode(
                mode: ParseMode.math,
                text: value,
                family: SymbolGroup.bin,
              ),
      SymbolKind.relation => AtomParseNode(
        mode: ParseMode.math,
        text: value,
        family: SymbolGroup.rel,
      ),
      SymbolKind.open => AtomParseNode(
        mode: ParseMode.math,
        text: value,
        family: SymbolGroup.open,
      ),
      SymbolKind.close => AtomParseNode(
        mode: ParseMode.math,
        text: value,
        family: SymbolGroup.close,
      ),
      SymbolKind.punctuation => AtomParseNode(
        mode: ParseMode.math,
        text: value,
        family: _innerSymbols.contains(value)
            ? SymbolGroup.inner
            : SymbolGroup.punct,
      ),
      SymbolKind.text => TextOrdParseNode(mode: ParseMode.text, text: value),
      _ => throw StateError('No lowering for ${node.kind}'),
    };
  }
}
