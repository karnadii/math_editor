/// LaTeX ↔ AST codec.
///
/// This is the only file in `math_editor_core` that imports `katex_layout`.
/// [LatexCodec.decode] runs KaTeX's public `parseToNodes` and maps the parse
/// tree onto the editable AST; [LatexCodec.encode] emits a canonical LaTeX
/// form that is stable under another decode.
library;

import 'dart:math' as math;

// `TextNode` exists in both the parse tree and our AST. The AST one is used
// throughout this file; the KaTeX one is handled by its `type` discriminant
// or through the `katex` prefix below.
import 'package:katex_layout/katex_layout.dart';

// The parse tree's own `TextNode`, reachable despite the `hide` above.
import 'package:meta/meta.dart';

import 'chemistry.dart';
import 'katex_lowering.dart';
import 'latex_text_escape.dart';

import '../model/ast.dart';
import '../model/id_generator.dart' show IdGenerator, NamespacedIdGenerator;
import '../model/math_document.dart';
import '../model/text_letters.dart';
import '../model/symbol_registry.dart'
    show MathSymbolRegistry, isValidFunctionName, kBuiltInFunctionNames;

part 'codec_helpers.dart';
part 'codec_command_table.dart';
part 'codec_encoder.dart';
part 'codec_decoder.dart';
part 'codec_decoder_locations.dart';
part 'codec_decoder_scanning.dart';
part 'codec_decoder_spans.dart';
part 'codec_decoder_sequence.dart';
part 'codec_decoder_structures.dart';
part 'codec_decoder_scripts.dart';
part 'codec_source.dart';
part 'codec_slices.dart';

/// Converts between canonical LaTeX and the immutable math AST.
///
/// It has two lossless properties:
///
/// 1. `decode(encode(d))` equals `d`, ignoring node ids.
/// 2. `renderToBox(encode(decode(s)))` renders identically to `renderToBox(s)`.
abstract final class LatexCodec {
  /// Encodes [document] to canonical LaTeX.
  ///
  /// Canonical form uses `\frac`, `\sqrt`, braced multi-atom scripts,
  /// `\left … \right` for delimiters, and verbatim [RawLatexNode] source.
  static String encode(MathDocument document) => _encodeSlot(document.root);

  /// Maximum source length [decode] accepts, in UTF-16 code units.
  ///
  /// One million characters is far beyond any single editable field (a
  /// whole worksheet of fractions is a few tens of thousands), so legitimate
  /// large documents keep decoding; the bound only stops a hostile or
  /// accidental megabyte paste from tying up the recursive parse and the
  /// repeat verification passes behind it. The tighter paste limit lives
  /// in `MathPasteNormalizer.maxPasteLength`.
  static const int maxInputLength = 1048576;

  /// Maximum lexical nesting depth [decode] accepts.
  ///
  /// Depth counts simultaneously open groups (`{`, `[`, `(`), environments
  /// (`\begin{…}`) and `\left…\right` pairs, so `\left(` counts twice.
  /// 512 is far past the controller's construct-depth
  /// policy (64 in the calculator preset); it exists to reject a
  /// stack-threatening `{{{…` run in one iterative pass, before KaTeX or
  /// any decoder recursion sees it.
  static const int maxNestingDepth = 512;

  /// Iterative preflight for the input limits, without parsing.
  ///
  /// One left-to-right pass over [latex] returns the first bound it breaks
  /// as an [InputLimitDiagnostic], or `null` when the input is within
  /// bounds. Backslash-escaped characters (`\{`, `\\`, `\%`) are never
  /// structural and `%` comments run to end-of-line, matching the parse
  /// that follows. Runs in O(n) time and O(1) extra space and never
  /// recurses, so it is safe to run on the very inputs that would
  /// overflow a recursive parser. [maxLength]/[maxDepth] override
  /// [maxInputLength]/[maxNestingDepth] (the paste layer passes its
  /// tighter bounds).
  static InputLimitDiagnostic? checkInputLimits(
    String latex, {
    int? maxLength,
    int? maxDepth,
    bool allowComments = true,
  }) {
    final lengthLimit = maxLength ?? maxInputLength;
    final depthLimit = maxDepth ?? maxNestingDepth;
    if (latex.length > lengthLimit) {
      return InputLimitDiagnostic(
        kind: InputLimitKind.tooLong,
        limit: lengthLimit,
        actual: latex.length,
      );
    }
    var braces = 0;
    var brackets = 0;
    var prefixCommands = 0;
    var environments = 0;
    var delimiters = 0;
    InputLimitDiagnostic? tooDeep(int offset) {
      final depth =
          braces + brackets + environments + delimiters + prefixCommands;
      if (depth <= depthLimit) return null;
      return InputLimitDiagnostic(
        kind: InputLimitKind.tooDeep,
        limit: depthLimit,
        actual: depth,
        offset: offset,
      );
    }

    var i = 0;
    while (i < latex.length) {
      final unit = latex.codeUnitAt(i);
      if (unit == 0x5c) {
        // Backslash: a control word may open/close a tracked structure;
        // anything else is an escaped character and never structural.
        final start = i;
        i++;
        if (i < latex.length && _isAsciiLetter(latex.codeUnitAt(i))) {
          while (i < latex.length && _isAsciiLetter(latex.codeUnitAt(i))) {
            i++;
          }
          final word = latex.substring(start + 1, i);
          // Repeated unbraced commands recurse even without opening braces.
          if (const {
            'sqrt',
            'frac',
            'dfrac',
            'tfrac',
            'overline',
            'underline',
            'hat',
            'bar',
            'vec',
            'dot',
            'ddot',
            'tilde',
            'boxed',
            'phantom',
            'mathrm',
            'mathbf',
            'mathit',
            'mathcal',
            'mathbb',
          }.contains(word)) {
            prefixCommands++;
          } else {
            prefixCommands = 0;
          }
          if (word == 'begin') {
            environments++;
          } else if (word == 'end') {
            if (environments > 0) environments--;
          } else if (word == 'left') {
            delimiters++;
          } else if (word == 'right') {
            if (delimiters > 0) delimiters--;
          }
          final over = tooDeep(start);
          if (over != null) return over;
          continue;
        }
        i++; // Escaped character (or a trailing backslash: loop ends).
        continue;
      }
      if (allowComments && unit == 0x25) {
        // `%` comment: braces inside it do not nest.
        while (i < latex.length && latex.codeUnitAt(i) != 0x0a) {
          i++;
        }
        continue;
      }
      if (unit > 0x20) prefixCommands = 0;
      if (unit == 0x7b || unit == 0x5b || unit == 0x28) {
        // A plain ')' must not cancel an open TeX group.
        if (unit == 0x7b) {
          braces++;
        } else {
          brackets++;
        }
        final over = tooDeep(i);
        if (over != null) return over;
      } else if (unit == 0x7d) {
        if (braces > 0) braces--;
      } else if (unit == 0x5d || unit == 0x29) {
        if (brackets > 0) brackets--;
      }
      i++;
    }
    return null;
  }

  /// Decodes [latex] into a document, assigning ids from [ids].
  ///
  /// Parses through KaTeX's public `parseToNodes`. Throws
  /// [LatexDecodeException] with the source offset on invalid input.
  ///
  /// Before any parsing, [checkInputLimits] bounds the source: input over
  /// [maxInputLength] characters or nested deeper than [maxNestingDepth]
  /// is rejected with a [LatexDecodeException] whose `limitDiagnostic` is
  /// set (`isInputLimit`), so an oversized paste cannot reach the
  /// recursive decoder at all.
  static MathDocument decode(String latex, {IdGenerator? ids}) {
    final limit = checkInputLimits(latex);
    if (limit != null) {
      throw LatexDecodeException(
        limit.message,
        limit.offset,
        limitDiagnostic: limit,
      );
    }
    try {
      return _decodeImpl(latex, ids);
    } on LatexDecodeException {
      rethrow;
    } catch (error) {
      // Even a bug in verification or slice repair must
      // surface through the documented exception type, never as a RangeError
      // or a cast error reaching the app.
      throw LatexDecodeException('Failed to decode LaTeX: $error', null);
    }
  }

  static MathDocument _decodeImpl(String latex, IdGenerator? ids) {
    final generator = ids ?? NamespacedIdGenerator('auto');
    if (latex.trim().isEmpty) {
      return MathDocument(root: MathSlot(const <MathNode>[]));
    }
    // Decoding builds the AST (and keeps raw nodes' verbatim source). Repair
    // slices are deliberately NOT taken from decoder productions: deriving a
    // span inside each production repeatedly produced overlapping slices that
    // collapsed whole documents to one raw atom. Instead, once verification
    // fails, `_locateSlices` locates each node's own canonical encoding in the
    // source with a left-to-right greedy cursor.
    final decoderSources = <String, String>{};
    // Ordinary `%` comments are KaTeX-ignored text, not math content. Strip
    // them while copying mapped chemistry commands verbatim: their opaque
    // bodies may intentionally contain comments, newlines, or escaped percent
    // signs. The effective source keeps every remaining span offset-aligned.
    final effective = _stripComments(latex);
    final document = _decodeUnverified(effective, generator, decoderSources);
    // Structural safety net: degrade the smallest offending subtree, keeping
    // every verifiable sibling structured.
    if (_verify(effective, document)) return document;
    // The decoder can emit two adjacent raw nodes for one construct (e.g. the
    // literal `~` from gap recovery and the canonical `\nobreakspace` from the
    // spacing node). They encode to the same canonical token, so keeping both
    // duplicates that token on re-encode. Keep the first (verbatim) one.
    final target = _dropDuplicateRawNodes(document) ?? document;
    final sources = _locateSlices(effective, target, decoderSources);
    final repaired = _repairDocument(target, generator, sources);
    // A repaired document contains verbatim raw nodes. Re-decoding its
    // encoding re-parses that verbatim source into structured nodes, which
    // normalises away exactly the content the raw node exists to preserve
    // (`[2pt]` row spacing, `\gdef`). Idempotence is therefore not a meaningful
    // requirement here; only fidelity to the original source is.
    if (repaired != null &&
        _verify(effective, repaired, checkIdempotence: false)) {
      return repaired;
    }
    // Nothing could be repaired: keep the exact source verbatim as one atom.
    return MathDocument(
      root: MathSlot(<MathNode>[_rawNode(effective, generator)]),
    );
  }

  /// Drops adjacent raw nodes whose canonical token sequences are identical.
  ///
  /// Two neighbouring raw fallbacks with the same canonical content are a
  /// decoder artefact, not two source atoms: re-encoding both would duplicate
  /// that content. The first (verbatim) node is kept.
  static MathDocument? _dropDuplicateRawNodes(MathDocument document) {
    var changed = false;
    MathSlot drop(MathSlot slot) {
      final kept = <MathNode>[];
      for (final node in slot.children) {
        if (node is RawLatexNode &&
            kept.isNotEmpty &&
            kept.last is RawLatexNode &&
            _canonicalTokens(
                  (kept.last as RawLatexNode).latex,
                ).join('\u0000') ==
                _canonicalTokens(node.latex).join('\u0000')) {
          changed = true;
          continue;
        }
        var rebuilt = node;
        for (var i = 0; i < node.slots.length; i++) {
          final pruned = drop(node.slots[i]);
          if (!identical(pruned, node.slots[i])) {
            rebuilt = rebuilt.withSlot(i, pruned);
            changed = true;
          }
        }
        kept.add(rebuilt);
      }
      return MathSlot(kept);
    }

    final root = drop(document.root);
    return changed ? MathDocument(root: root) : null;
  }

  /// Repairs whichever top-level children fail their own verification.
  static MathDocument? _repairDocument(
    MathDocument document,
    IdGenerator ids,
    Map<String, String> sources,
  ) {
    var changed = false;
    final budget = _RepairBudget(_repairVerifyCharBudget);
    final children = <MathNode>[];
    for (final child in document.root.children) {
      final repaired = _repairNode(child, ids, sources, budget);
      if (!identical(repaired, child)) changed = true;
      children.add(repaired);
    }
    return changed ? MathDocument(root: MathSlot(children)) : null;
  }

  /// Repairs the smallest node whose own encode/decode is unprovable, then
  /// re-checks the parent before accepting the repair.
  ///
  /// [sources] maps a node id to its exact source substring as located by
  /// `_locateSlices`. A subtree is only questionable when its encoding
  /// disagrees with *that* source; comparing against its own re-encoding would
  /// always short-circuit `_verify` to true and leave the repair code dead.
  ///
  /// [budget] bounds the source characters re-verified while locating the
  /// unprovable subtree. Repair walks every ancestor of a bad leaf and verifies
  /// each ancestor twice, so a single unsupported leaf at depth `d` costs
  /// O(d²) verification work. When the budget is exhausted before a subtree is
  /// examined, that subtree is kept verbatim as a [RawLatexNode] — the same
  /// lossless fallback used for an unprovable node. When it is exhausted after
  /// descendants were repaired, the rebuilt ancestor is accepted and the
  /// document-level `_verify` remains the final authority. Either way
  /// fidelity is preserved while pathological foreign pastes cannot stall the
  /// decode.
  static MathNode _repairNode(
    MathNode node,
    IdGenerator ids,
    Map<String, String> sources,
    _RepairBudget budget,
  ) {
    // Source-atomic nodes already carry their exact source verbatim; there is
    // nothing to prove and they are themselves the smallest possible fallback.
    if (node is RawLatexNode || node is ChemistryNode) return node;
    final source = sources[node.id];
    // Without an original slice we cannot disprove the decode, so keep the
    // structured node rather than degrading speculatively.
    if (source == null) return node;
    if (!budget.tryCharge(source)) {
      return _verbatimFallback(source, ids, sources);
    }
    if (_verify(
      source,
      MathDocument(root: MathSlot(<MathNode>[node])),
      checkIdempotence: false,
    )) {
      return node;
    }
    var changed = false;
    var rebuilt = node;
    for (var i = 0; i < node.slots.length; i++) {
      var slotChanged = false;
      final newChildren = <MathNode>[];
      for (final child in node.slots[i].children) {
        final repaired = _repairNode(child, ids, sources, budget);
        if (!identical(repaired, child)) slotChanged = true;
        newChildren.add(repaired);
      }
      if (slotChanged) {
        rebuilt = rebuilt.withSlot(i, MathSlot(newChildren));
        changed = true;
      }
    }
    if (changed) {
      if (!budget.tryCharge(source)) {
        // Descendants are already repaired; skip only this ancestor's proof.
        // The document-level `_verify` in `_decodeImpl` is the final authority:
        // it accepts the rebuilt encoding or keeps the whole source verbatim,
        // so accepting optimistically here never weakens fidelity.
        return rebuilt;
      }
      final candidate = MathDocument(root: MathSlot(<MathNode>[rebuilt]));
      // [candidate] already contains the raw nodes created above; re-decoding
      // its encoding would re-normalise them and reject a correct repair.
      if (_verify(source, candidate, checkIdempotence: false)) return rebuilt;
    }
    // This subtree is genuinely unprovable. Degrade only it, preserving the
    // ORIGINAL source (not the lossy re-encoding) so no content is erased and
    // every provable sibling stays editable.
    return _verbatimFallback(source, ids, sources);
  }

  /// Keeps [source] exactly as one raw atom, registering its own slice.
  static MathNode _verbatimFallback(
    String source,
    IdGenerator ids,
    Map<String, String> sources,
  ) {
    final raw = _rawNode(source, ids);
    sources[raw.id] = source;
    return raw;
  }

  static MathDocument _decodeUnverified(
    String latex,
    IdGenerator generator,
    Map<String, String> sources, {
    int? spanEnd,
  }) {
    final prepared = ChemistryPreprocessor.prepare(latex);
    final List<ParseNode> nodes;
    try {
      // Keep documents that use inline `\tag` loadable: the parser
      // leaves the formula untouched and `recoverDropped` preserves the tag
      // as verbatim raw source. KaTeX's public default still rejects it.
      nodes = parseToNodes(
        prepared.latex,
        options: const KatexOptions(preserveInlineTags: true),
      );
    } on KatexParseException catch (error) {
      throw LatexDecodeException(error.message, error.position);
    } catch (error) {
      // Never leak KaTeX's internal errors from a public API.
      throw LatexDecodeException('Failed to parse LaTeX: $error', null);
    }
    try {
      final children = _decodeNodes(
        nodes,
        generator,
        textMode: false,
        span: _SourceSpan(
          prepared.latex,
          0,
          spanEnd ?? prepared.latex.length,
          prepared,
        ),
        recoverDropped: true,
        sources: sources,
      );
      return MathDocument(root: MathSlot(children));
    } on LatexDecodeException {
      rethrow;
    } catch (error) {
      // Malformed sentinels, deep nesting and unexpected cast errors
      // all surface through the documented exception type.
      throw LatexDecodeException('Failed to decode LaTeX: $error', null);
    }
  }

  /// All prime spellings map to the same token sequence.
  ///
  /// KaTeX parses `f''` as one SupSubNode with two loc-less `\prime` atoms;
  /// the encoder publishes leading-prime shorthand followed by a separate
  /// remainder script. Parse braced script atoms with balanced delimiters so
  /// fractions, explicit groups, nested scripts, text and commands remain in
  /// that remainder instead of making verification fall back to raw source.
  static String _normalizePrimeTokens(String text) {
    // A sentinel keeps `\prime` from gluing to a following letter in the
    // tokenizer (`u'v` becomes `u`, `\prime`, `v`, not `u`, `\primev`).
    const prime = '\u0002';
    final out = StringBuffer();
    var i = 0;
    while (i < text.length) {
      final char = text[i];
      if (char == '^' && i + 1 < text.length && text[i + 1] == '{') {
        final end = _matchingBraceEnd(text, i + 1);
        if (end > i + 1) {
          final inner = text.substring(i + 2, end);
          final run = _leadingPrimeTokenRun(inner);
          if (run.count > 0) {
            out.write(prime * run.count);
            final remainder = inner.substring(run.end);
            if (remainder.trim().isNotEmpty) {
              out
                ..write('^')
                ..write(_normalizePrimeTokens(remainder));
            }
            i = end + 1;
            continue;
          }
        }
      }
      if (char == '{') {
        final end = _matchingBraceEnd(text, i);
        if (end > i) {
          final inner = text.substring(i + 1, end);
          final run = _leadingPrimeTokenRun(inner);
          if (run.count > 0 && inner.substring(run.end).trim().isEmpty) {
            out.write(prime * run.count);
          } else {
            out
              ..write('{')
              ..write(_normalizePrimeTokens(inner))
              ..write('}');
          }
          i = end + 1;
          continue;
        }
      }
      if (text.startsWith(r'\prime', i)) {
        final end = i + r'\prime'.length;
        if (end == text.length || !_isAsciiLetter(text.codeUnitAt(end))) {
          out.write(prime);
          i = end;
          continue;
        }
      }
      if (char == "'") {
        out.write(prime);
        i++;
        continue;
      }
      out.write(char);
      i++;
    }
    return out.toString().replaceAllMapped(
      RegExp(r'\^(\u0002+)'),
      (match) => match[1]!,
    );
  }

  /// End of the brace group opened at [open], or -1 when unbalanced.
  static int _matchingBraceEnd(String text, int open) {
    var depth = 0;
    for (var i = open; i < text.length; i++) {
      if (text[i] == r'\' && i + 1 < text.length) {
        i++;
        continue;
      }
      if (text[i] == '{') depth++;
      if (text[i] == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  /// The script atom (braced group, control word or one character) at [from].
  static ({String text, int end}) _scriptAtom(String text, int from) {
    if (from >= text.length) return (text: '', end: from);
    if (text[from] == '{') {
      final end = _matchingBraceEnd(text, from);
      if (end > from) {
        return (text: text.substring(from, end + 1), end: end + 1);
      }
    }
    if (text[from] == r'\') {
      var i = from + 1;
      if (i >= text.length) return (text: text.substring(from, i), end: i);
      if (_isAsciiLetter(text.codeUnitAt(i))) {
        while (i < text.length && _isAsciiLetter(text.codeUnitAt(i))) {
          i++;
        }
      } else {
        i++;
      }
      return (text: text.substring(from, i), end: i);
    }
    return (text: text[from], end: from + 1);
  }

  /// Puts every `_X^Y` pair into the encoder's `^Y_X` order at *every* brace
  /// level. The old single-level regex rejected nested scripts such as
  /// `x_{x_a^b}^c` and forced a whole-document raw fallback.
  static String _normalizeScriptOrder(String text) {
    final buffer = StringBuffer();
    ({String text, int end}) atomAt(int from) {
      if (from < text.length && text[from] == "'") {
        var i = from;
        while (i < text.length && text[i] == "'") {
          i++;
        }
        var j = i;
        while (j < text.length && _sliceIsSpace(text[j])) {
          j++;
        }
        if (j < text.length && text[j] == '^') {
          final remainder = _scriptAtom(text, j + 1);
          if (remainder.end > j + 1) {
            return (
              text: text.substring(from, remainder.end),
              end: remainder.end,
            );
          }
        }
        return (text: text.substring(from, i), end: i);
      }
      return _scriptAtom(text, from);
    }

    var i = 0;
    while (i < text.length) {
      final char = text[i];
      if (char == '{') {
        final end = _matchingBraceEnd(text, i);
        if (end > i) {
          buffer
            ..write('{')
            ..write(_normalizeScriptOrder(text.substring(i + 1, end)))
            ..write('}');
          i = end + 1;
          continue;
        }
      }
      if (char == '^' || char == '_') {
        final first = atomAt(i + 1);
        if (first.end > i + 1) {
          var j = first.end;
          while (j < text.length && _sliceIsSpace(text[j])) {
            j++;
          }
          final opposite = char == '^' ? '_' : '^';
          final implicitPrimeSuperscript =
              char == '_' && j < text.length && text[j] == "'";
          if (j < text.length &&
              (text[j] == opposite || implicitPrimeSuperscript)) {
            final second = atomAt(implicitPrimeSuperscript ? j : j + 1);
            if (second.end > (implicitPrimeSuperscript ? j : j + 1)) {
              final superscript = _normalizeScriptOrder(
                char == '^' ? first.text : second.text,
              );
              final subscript = _normalizeScriptOrder(
                char == '^' ? second.text : first.text,
              );
              if (superscript.startsWith("'")) {
                buffer.write(superscript);
              } else {
                buffer
                  ..write('^')
                  ..write(superscript);
              }
              buffer
                ..write('_')
                ..write(subscript);
              i = second.end;
              continue;
            }
          }
          buffer
            ..write(char)
            ..write(_normalizeScriptOrder(first.text));
          i = first.end;
          continue;
        }
      }
      buffer.write(char);
      i++;
    }
    return buffer.toString();
  }

  /// Collapses the context-dependent ellipsis commands to one token.
  ///
  /// KaTeX's `\dots` macro picks `\dotso`, `\dotsc`, `\dotsb` or `\dotsi`
  /// from the *expanded* following token (its `dotsByToken` table plus the
  /// bin/rel group of any math symbol), and those (like `\dotsm`, `\dotsx`)
  /// render as `\ldots` or `\cdots` with optional thin/negative-thin kerns. Re-deriving that
  /// choice here would duplicate macro expansion and symbol-group lookup
  /// that `katex_layout` does not export, and every gap in such a copy (`!`,
  /// `\int`) made verification reject a correct structured decode.
  ///
  /// The token sequence therefore only records *that* a baseline/centred
  /// ellipsis stands at this position. Which glyph KaTeX resolves it to,
  /// and any `\!`/`\,` kern the macro adds, is enforced by the box
  /// signature in [_verify], which compares glyph code points (U+2026 vs
  /// U+22EF), fonts, kerns and positions of the source and encoded renders.
  /// `\ddots`, `\vdots` and the Unicode characters are not context
  /// dependent and keep their own tokens.
  static String _normalizeDotsAliases(String text) => text.replaceAll(
    RegExp(r'\\(?:dots[obcimx]?|ldots|cdots)(?![A-Za-z])'),
    r'\dots',
  );

  /// An order-preserving canonical token sequence. Both sides get the
  /// encoder's documented rewrites: `\text` spaces (`\ ` ↔ literal space),
  /// primes (`'` ↔ `^{\prime}`), `~` ↔ `\nobreakspace`, `\ne` ↔ `\neq`,
  /// `\@name` ↔ `\name`, script ordering and brace removal. Unlike a
  /// multiset, this detects permutations such as `\frac{1}{2}` vs
  /// `\frac{2}{1}`.
  static List<String> _canonicalTokens(String text) {
    var normalized = text.replaceAll(r'\ ', '\u0001');
    normalized = normalized.replaceAllMapped(
      RegExp(r'\\text\{([^{}]*)\}'),
      (match) => '\\text{${match[1]!.replaceAll(' ', '\u0001')}}',
    );
    normalized = normalized
        .replaceAll(r'\@', r'\')
        .replaceAll(r'\varvdots', r'\vdots')
        .replaceAll('~', r'\nobreakspace')
        .replaceAllMapped(RegExp(r'\\ne(?![A-Za-z])'), (_) => r'\neq');
    normalized = _normalizeDotsAliases(normalized);
    // Ellipsis macros insert thin/negative-thin spacing (`\cdots,`, `\dotsi`)
    // by expansion. The box-signature check below is the authority for
    // spacing, so canonical tokens ignore explicit thin spaces on both sides.
    normalized = normalized.replaceAll(r'\,', '').replaceAll(r'\!', '');
    // Order explicit scripts before expanding leading-prime shorthand. Then
    // `_i^{\prime\alpha}` and `'^{\alpha}_i` reach the same token order.
    normalized = _normalizeScriptOrder(normalized);
    normalized = _normalizePrimeTokens(normalized);
    normalized = normalized
        .replaceAll(RegExp(r'\s'), '')
        .replaceAll('{', '')
        .replaceAll('}', '');

    final tokens = <String>[];
    final buffer = StringBuffer();
    void flush() {
      if (buffer.isNotEmpty) {
        tokens.add(buffer.toString());
        buffer.clear();
      }
    }

    for (var i = 0; i < normalized.length; i++) {
      final char = normalized[i];
      if (char == '\u0001') {
        flush();
        tokens.add(' ');
      } else if (char == '\u0002') {
        flush();
        tokens.add(r'\prime');
      } else if (char == '\\') {
        flush();
        buffer.write(char);
        i++;
        if (i < normalized.length && _isAsciiLetter(normalized.codeUnitAt(i))) {
          buffer.write(normalized[i]);
          while (i + 1 < normalized.length &&
              _isAsciiLetter(normalized.codeUnitAt(i + 1))) {
            i++;
            buffer.write(normalized[i]);
          }
        }
        tokens.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }
    flush();
    return tokens;
  }

  /// Structural signature of a box tree: glyph characters with font/size,
  /// nesting, kerns and resolved VListNode positions. Outer dimensions alone
  /// cannot distinguish permuted fractions, sums or matrix cells.
  static String _boxSignature(BoxNode box) {
    final out = StringBuffer();
    void visit(BoxNode node, int depth, {bool inScriptBox = false}) {
      if (depth > 24) return;
      // A single-child group wrapper has no layout effect; flatten it so
      // `{n}` and `n` render to the same signature. Inside a VListNode position
      // (scripts, fractions, radicals) a multi-child group wrapper is also
      // layout-neutral: `x^{\prime{\alpha\beta}}` and `x^{\prime\alpha\beta}`
      // share dimensions and glyph placement. Braces at the top level can
      // change atom spacing, so they stay significant there.
      if (node is HBoxNode && (inScriptBox || node.children.length == 1)) {
        for (final child in node.children) {
          visit(child, depth, inScriptBox: inScriptBox);
        }
        return;
      }
      if (node is SpanNode && (inScriptBox || node.children.length == 1)) {
        for (final child in node.children) {
          visit(child, depth, inScriptBox: inScriptBox);
        }
        return;
      }
      out.write('(');
      switch (node) {
        case GlyphNode(:final text, :final font, :final size):
          out.write(
            'G:${text.codeUnits.join(',')}|${font.fontName}|'
            '${size.toStringAsFixed(3)}',
          );
        case HBoxNode(:final children):
        case SpanNode(:final children):
          out.write('H');
          for (final child in children) {
            visit(child, depth + 1, inScriptBox: inScriptBox);
          }
        case VListNode(:final positions):
          out.write('V');
          for (final position in positions) {
            out.write('@${position.shift.toStringAsFixed(3)}');
            visit(position.box, depth + 1, inScriptBox: true);
          }
        case EncloseNode(:final child):
          out.write('E');
          visit(child, depth + 1);
        case KernNode(:final width):
          out.write('K:${width.toStringAsFixed(3)}');
        case RuleNode():
          out.write('R');
        case SvgPathNode():
          out.write('P');
        case ImageNode():
          out.write('I');
        case TextRunNode(:final text, :final size, :final rtl):
          out.write(
            'T:${text.codeUnits.join(',')}|${size.toStringAsFixed(3)}|$rtl',
          );
        case _:
          // A node of a later katex_layout. Equal to nothing, so what cannot be
          // compared is kept as raw source instead of being taken for the same.
          out.write('?${identityHashCode(node)}');
      }
      out.write(')');
    }

    visit(box, 0);
    return out.toString();
  }

  /// Verifies that [document] faithfully reproduces [source].
  ///
  /// [checkIdempotence] guards the first property (`decode(encode(d)) == d`)
  /// for unmodified decodes, where re-parsing the canonical encoding is a
  /// meaningful stability check. Repaired documents pass `false`: their raw
  /// nodes hold verbatim source that a re-parse would re-normalise (a `[2pt]`
  /// matrix becomes a structured MatrixNode that drops the spacing, `\gdef`
  /// disappears), making the round-trip check reject a correct repair. The
  /// canonical-token sequence and the box signature against [source] are the
  /// authoritative fidelity checks; `renderToBox` still rejects malformed
  /// encodings, and the `encoded == source` fast path is preserved.
  static bool _verify(
    String source,
    MathDocument document, {
    bool checkIdempotence = true,
  }) {
    try {
      final encoded = _encodeSlot(document.root);
      // The common case publishes the source unchanged: decode is
      // deterministic, so every verification property holds trivially.
      if (encoded == source) return true;
      if (checkIdempotence) {
        final redecoded = _decodeUnverified(
          encoded,
          NamespacedIdGenerator('auto'),
          <String, String>{},
        );
        if (_encodeSlot(MathSlot(redecoded.root.children)) != encoded) {
          return false;
        }
      }
      final expected = _canonicalTokens(source);
      final actual = _canonicalTokens(encoded);
      if (expected.length != actual.length) return false;
      for (var i = 0; i < expected.length; i++) {
        if (expected[i] != actual[i]) return false;
      }
      final hasChemistry = ChemistryPreprocessor.prepare(source).hasSources;
      if (hasChemistry) {
        // Compare the actual AST with a fresh decode of the original source.
        // Lowering is the authority for chemistry scripts, translator output,
        // and literal raw fallback; direct KaTeX cannot parse `\ce`.
        final expectedDocument = _decodeUnverified(
          source,
          NamespacedIdGenerator('auto'),
          <String, String>{},
        );
        final actualBox = _boxSignature(
          renderNodesToBox(KatexLowering.lower(document)),
        );
        final expectedBox = _boxSignature(
          renderNodesToBox(KatexLowering.lower(expectedDocument)),
        );
        if (actualBox != expectedBox) return false;
      } else {
        const lossless = KatexOptions(preserveInlineTags: true);
        final actualBox = _boxSignature(
          renderToBox(encoded, options: lossless),
        );
        final expectedBox = _boxSignature(
          renderToBox(source, options: lossless),
        );
        if (actualBox != expectedBox) return false;
      }
      return true;
    } catch (error) {
      return false;
    }
  }
}

/// Upper bound on the source characters `_repairNode` may re-verify.
///
/// Repair locates a bad leaf by verifying every ancestor before and after its
/// children change, so one unsupported construct nested at depth `d` costs
/// O(d²) source characters. The bound keeps large foreign pastes predictable:
/// when it is exhausted the remaining subtree becomes a verbatim raw atom
/// (the same fallback used when a repair cannot be proven), so the original
/// source is still reproduced exactly. Every realistic document stays far
/// under this budget; only adversarial deep nesting reaches it.
const int _repairVerifyCharBudget = 50000;

/// Mutable per-decode allowance for [_LatexCodec._repairNode] verification.
class _RepairBudget {
  _RepairBudget(this.remaining);

  int remaining;

  /// Charges [source] against the budget; `false` means it is exhausted.
  bool tryCharge(String source) {
    remaining -= source.length;
    return remaining >= 0;
  }
}

/// The leading run of complete `\prime` control words in [text].
///
/// The returned end includes intervening whitespace, so the remainder can be
/// normalized independently without accidentally gluing a command to a
/// following letter.
({int count, int end}) _leadingPrimeTokenRun(String text) {
  var count = 0;
  var i = 0;
  while (i < text.length) {
    while (i < text.length && _sliceIsSpace(text[i])) {
      i++;
    }
    if (!text.startsWith(r'\prime', i)) break;
    final end = i + r'\prime'.length;
    if (end < text.length && _isAsciiLetter(text.codeUnitAt(end))) break;
    count++;
    i = end;
  }
  return (count: count, end: i);
}

/// Removes unescaped `% … end-of-line` comments outside mapped chemistry.
///
/// Chemistry commands are copied verbatim, including comments, newlines, and
/// escaped percent signs in their opaque bodies. A malformed braced `\ce`
/// candidate protects itself and the entire remainder so KaTeX rejects the
/// original source. Ordinary comments retain the existing KaTeX behavior: the
/// newline is kept and following math survives.
String _stripComments(String latex) {
  final prepared = ChemistryPreprocessor.prepare(latex);
  final commands = prepared.sources.entries.toList();
  final buffer = StringBuffer();
  var commandIndex = 0;
  for (var i = 0; i < latex.length; i++) {
    while (commandIndex < commands.length &&
        commands[commandIndex].key +
                commands[commandIndex].value.latex.length <=
            i) {
      commandIndex++;
    }
    if (commandIndex < commands.length && commands[commandIndex].key == i) {
      final command = commands[commandIndex].value.latex;
      buffer.write(command);
      i += command.length - 1;
      commandIndex++;
      continue;
    }
    final verbEnd = ChemistryCandidateScanner.verbatimEnd(latex, i);
    if (verbEnd != null) {
      buffer.write(latex.substring(i, verbEnd));
      i = verbEnd - 1;
      continue;
    }
    if (_isMalformedBracedChemistry(latex, i, prepared)) {
      buffer.write(latex.substring(i));
      break;
    }
    if (latex.codeUnitAt(i) == 0x25 /* % */ && !_isEscapedPercent(latex, i)) {
      while (i < latex.length && latex.codeUnitAt(i) != 0x0A /* \n */ ) {
        i++;
      }
      // Leave the newline for the next loop iteration.
      i--;
      continue;
    }
    buffer.write(latex[i]);
  }
  return buffer.toString();
}

/// Whether [index] starts an unescaped, braced `\ce` candidate whose outer
/// braces did not match and therefore has no mapped [ChemistrySource].
bool _isMalformedBracedChemistry(
  String latex,
  int index,
  PreparedChemistry prepared,
) {
  final candidate = ChemistryCandidateScanner.scan(latex, index);
  return candidate != null &&
      candidate.close == null &&
      !prepared.sources.containsKey(index);
}

/// Whether the `%` at [index] is escaped by an odd run of backslashes.
///
/// `\%` is the literal-percent command, but `\\%` is a line break followed by
/// a comment: only an *odd* number of preceding backslashes escapes the `%`.
bool _isEscapedPercent(String text, int index) {
  var backslashes = 0;
  for (var i = index - 1; i >= 0 && text.codeUnitAt(i) == 0x5C; i--) {
    backslashes++;
  }
  return backslashes.isOdd;
}

/// LaTeX conveniences for [MathDocument], kept out of `src/model/`
/// because the model does not depend on the LaTeX code.
extension MathDocumentLatexX on MathDocument {
  /// Encodes this document to canonical LaTeX.
  String toLatex() => LatexCodec.encode(this);
}

/// Decodes [latex] into a [MathDocument] using [ids] for node identity.
///
/// A convenience wrapper for [LatexCodec.decode], kept out of `src/model/`
/// because the model does not depend on the LaTeX code.
MathDocument mathDocumentFromLatex(String latex, {IdGenerator? ids}) =>
    LatexCodec.decode(latex, ids: ids);
