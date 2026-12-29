/// Clipboard normalization for calculator hosts.
///
/// Desmos copies LaTeX; GeoGebra copies labelled plain text (native) or a
/// private XML flavor (web only). Word and LLM/chat output add their own
/// dialect quirks. This file turns every form into canonical LaTeX
/// expressions that [LatexCodec.decode] understands, without adding a second
/// parser or an HTML path: [MathPasteRepair] is a pure stage ahead of the
/// existing conversion that records each change on [MathPasteDocument].
library;

import 'dart:convert';

import 'package:meta/meta.dart';

// DOCUMENTED ONE-WAY PORT: brace balancing may only run after a
// strict decode already failed, so the repair stage must ask the codec. The
// bridge never imports `editing/`, so this is a strict one-way edge. The
// architecture guard in `test/architecture/boundaries_test.dart` allows
// exactly `command_mode.dart` and this file.
import '../katex_bridge/latex_codec.dart' show InputLimitDiagnostic, LatexCodec;
import '../model/construct_policy.dart' show MathConstructPolicy;
import '../model/symbol_registry.dart'
    show MathSymbolCategory, MathSymbolRegistry;
import 'command_mode.dart' show defaultCommandCatalogue;

part 'math_paste_repair_engine.dart';

/// Where a normalized clipboard payload came from.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathPasteSource {
  const MathPasteSource._(this.name);

  /// LaTeX, as copied by Desmos or a LaTeX editor.
  static const MathPasteSource latex = MathPasteSource._('latex');

  /// GeoGebra's `label: value` plain text, or unlabelled display math.
  static const MathPasteSource geogebraPlainText = MathPasteSource._(
    'geogebraPlainText',
  );

  /// GeoGebra's web-only `web text/ggb` XML payload.
  static const MathPasteSource geogebraXml = MathPasteSource._('geogebraXml');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathPasteSource.$name';
}

/// A normalized clipboard payload, split into one expression per row.
@immutable
final class MathPasteDocument {
  /// Creates a normalized payload.
  ///
  /// [repairs] lists every change [MathPasteRepair.apply] made, in order; an
  /// untouched payload has none and [wasRepaired] is false.
  MathPasteDocument({
    required this.source,
    required List<String> expressions,
    List<MathPasteRepair> repairs = const <MathPasteRepair>[],
    this.diagnostic,
  }) : expressions = List<String>.unmodifiable(expressions),
       repairs = List<MathPasteRepair>.unmodifiable(repairs);

  /// The detected clipboard flavor.
  final MathPasteSource source;

  /// Canonical LaTeX expressions, one per source row.
  ///
  /// Empty when [diagnostic] rejected the payload before conversion.
  final List<String> expressions;

  /// Every repair applied to this payload, in application order.
  final List<MathPasteRepair> repairs;

  /// Why the input-limit preflight rejected this payload, or null
  /// when the payload was accepted for conversion.
  final InputLimitDiagnostic? diagnostic;

  /// Whether at least one repair changed this payload.
  bool get wasRepaired => repairs.isNotEmpty;

  /// Whether the input-limit preflight rejected this payload.
  ///
  /// A rejected document carries no expressions to insert; the host shows
  /// [InputLimitDiagnostic.message] (or its own wording from the bare
  /// fields) and keeps its current document and selection.
  bool get wasRejected => diagnostic != null;
}

/// The kind of change [MathPasteRepair.apply] made to one pasted expression.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathPasteRepairKind {
  const MathPasteRepairKind._(this.name);

  /// A doubled backslash before a command (`\\frac`) became one (`\frac`).
  static const MathPasteRepairKind doubledBackslash = MathPasteRepairKind._(
    'doubledBackslash',
  );

  /// Arabic-Indic or extended Arabic-Indic digits became ASCII digits.
  static const MathPasteRepairKind digits = MathPasteRepairKind._('digits');

  /// A Unicode math character became its ASCII or LaTeX spelling.
  static const MathPasteRepairKind unicodeMath = MathPasteRepairKind._(
    'unicodeMath',
  );

  /// A run of single-character `\text{…}` groups became math.
  static const MathPasteRepairKind textRun = MathPasteRepairKind._('textRun');

  /// Unbalanced braces were closed after strict decode had already failed.
  static const MathPasteRepairKind braceBalance = MathPasteRepairKind._(
    'braceBalance',
  );

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathPasteRepairKind.$name';
}

/// One recorded change made by [MathPasteRepair.apply].
@immutable
final class MathPasteRepair {
  /// Creates a repair record.
  const MathPasteRepair({
    required this.kind,
    required this.before,
    required this.after,
    this.expressionIndex = 0,
  });

  /// The kind of change.
  final MathPasteRepairKind kind;

  /// The exact text that was removed.
  final String before;

  /// The exact text that replaced [before].
  final String after;

  /// Index of the repaired expression in [MathPasteDocument.expressions].
  final int expressionIndex;

  /// Repairs a foreign clipboard payload and records every change.
  ///
  /// The stage is pure and policy-gated ([MathConstructPolicy.repairPaste]):
  /// it returns [document] unchanged when the host disabled it or when the
  /// payload is already clean. Each expression is repaired in this order:
  ///
  /// 1. doubled backslashes before a known command (`\\frac` -> `\frac`),
  ///    never a `\\` row separator inside an environment or a top-level line
  ///    break;
  /// 2. runs of single-character `\text{…}` groups, unwrapped to math;
  /// 3. Arabic-Indic and extended Arabic-Indic digits (`٢` -> `2`);
  /// 4. Unicode math outside `\text{…}` (math-italic `𝑥` -> `x`, `≤` ->
  ///    `\le`), and the special spaces and invisible characters of web pages
  ///    and Word, which become plain spaces;
  /// 5. brace balancing, only when the braces are unbalanced *and* a strict
  ///    [LatexCodec.decode] already failed. A payload the codec accepts is
  ///    never rewritten.
  ///
  /// An expression over the paste input limits is not repaired at
  /// all: the returned document keeps its expressions and carries the
  /// [InputLimitDiagnostic] that rejected it.
  static MathPasteDocument apply(
    MathPasteDocument document, {
    MathConstructPolicy policy = MathConstructPolicy.all,
  }) {
    if (!policy.repairPaste || document.expressions.isEmpty) return document;
    if (document.diagnostic != null) return document;
    // The repair passes (and the strict decode behind brace
    // balancing) are only safe on bounded input. An over-limit expression
    // keeps the document's expressions untouched and only records why.
    for (final expression in document.expressions) {
      final diagnostic = MathPasteNormalizer.checkLimits(expression);
      if (diagnostic != null) {
        return MathPasteDocument(
          source: document.source,
          expressions: document.expressions,
          repairs: document.repairs,
          diagnostic: diagnostic,
        );
      }
    }
    final repairs = <MathPasteRepair>[];
    final expressions = <String>[];
    for (var index = 0; index < document.expressions.length; index++) {
      expressions.add(
        _repairExpression(document.expressions[index], index, repairs),
      );
    }
    if (repairs.isEmpty) return document;
    return MathPasteDocument(
      source: document.source,
      expressions: expressions,
      repairs: <MathPasteRepair>[...document.repairs, ...repairs],
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathPasteRepair &&
          other.kind == kind &&
          other.before == before &&
          other.after == after &&
          other.expressionIndex == expressionIndex;

  @override
  int get hashCode => Object.hash(kind, before, after, expressionIndex);

  @override
  String toString() =>
      'MathPasteRepair($kind, [$before] -> [$after], '
      'expression: $expressionIndex)';
}

/// Normalizes Desmos LaTeX and GeoGebra plain text into canonical LaTeX.
abstract final class MathPasteNormalizer {
  /// Maximum raw paste length accepted, in UTF-16 code units.
  ///
  /// 100k characters holds a multi-row GeoGebra worksheet paste many
  /// times over, while still bounding every normalizer pass (splitting,
  /// repair scans, the recursive plain conversion and the decode behind
  /// it) before any of them runs. A host feeding a whole-workbook payload
  /// through [fromGeoGebraClipboard]/[normalize] should chunk it per row
  /// above this size.
  static const int maxPasteLength = 100000;

  /// Maximum lexical nesting depth accepted from one paste.
  ///
  /// Measured exactly like `LatexCodec.maxNestingDepth` (simultaneously
  /// open groups, environments and `\left…\right` pairs). 128 is twice
  /// the calculator preset's construct-depth policy (64) and far past
  /// real calculator output, yet small enough that the recursive plain
  /// converter and the codec stay comfortably on the stack.
  static const int maxPasteNestingDepth = 128;

  /// Iterative preflight for the paste limits, without converting.
  ///
  /// Delegates to `LatexCodec.checkInputLimits` with [maxPasteLength] /
  /// [maxPasteNestingDepth]. Returns `null` when [text] may proceed to
  /// detection, repair and conversion. Controllers run this before
  /// anything else so a rejected paste leaves the document and selection
  /// exactly as they were.
  static InputLimitDiagnostic? checkLimits(String text) =>
      LatexCodec.checkInputLimits(
        text,
        maxLength: maxPasteLength,
        maxDepth: maxPasteNestingDepth,
        // Plain calculator input can contain a literal percent sign.
        allowComments: false,
      );

  /// Normalizes one pasted `text/plain` string.
  ///
  /// Labelled lines are GeoGebra rows with their labels stripped. A payload
  /// containing LaTeX markers is kept as LaTeX. Unicode superscripts,
  /// subscripts and calculator symbols are canonicalized for plain display
  /// math. Balanced plain parentheses become `\left…\right`; an unbalanced
  /// payload is left flat.
  ///
  /// [MathPasteRepair.apply] runs first on every row, so a foreign payload is
  /// repaired before it is converted, and [policy] can disable that stage
  /// ([MathConstructPolicy.repairPaste]) or narrow the other constructs.
  /// Every recorded repair travels on the returned [MathPasteDocument].
  ///
  /// The raw payload is preflighted against [checkLimits] before any
  /// splitting or conversion: an oversized or over-nested paste
  /// returns a document with no expressions and the rejecting
  /// [MathPasteDocument.diagnostic] set, so the host can keep its current
  /// document and selection and surface the diagnostic instead.
  static MathPasteDocument normalize(
    String plainText, {
    MathConstructPolicy policy = MathConstructPolicy.all,
  }) {
    final text = plainText.trim();
    if (text.isEmpty && plainText.length <= maxPasteLength) {
      return MathPasteDocument(
        source: MathPasteSource.latex,
        expressions: const <String>[],
      );
    }
    final diagnostic = checkLimits(plainText);
    if (diagnostic != null) {
      return MathPasteDocument(
        source: MathPasteSource.latex,
        expressions: const <String>[],
        diagnostic: diagnostic,
      );
    }
    if (text.startsWith('ggbpastedata') || text.contains('<expression')) {
      return fromGeoGebraClipboard(text, policy: policy);
    }

    final lines = text
        .split(RegExp(r'\r\n|\r|\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    final geogebraRows = <String>[];
    var allLabelled = lines.isNotEmpty;
    for (final line in lines) {
      final match = _kLabelPrefix.firstMatch(line);
      if (match == null) {
        allLabelled = false;
        break;
      }
      geogebraRows.add(match.group(1)!);
    }
    if (allLabelled) {
      return _normalizedDocument(
        source: MathPasteSource.geogebraPlainText,
        rows: geogebraRows,
        policy: policy,
      );
    }

    if (_looksLikeLatex(text)) {
      return _normalizedDocument(
        source: MathPasteSource.latex,
        rows: <String>[text],
        policy: policy,
      );
    }

    return _normalizedDocument(
      source: MathPasteSource.geogebraPlainText,
      rows: <String>[text],
      policy: policy,
    );
  }

  /// Applies [MathPasteRepair] to [rows], then the existing row conversion.
  ///
  /// GeoGebra's plain-text export is display math, but a host can put LaTeX on
  /// the clipboard under the same `label: value` shape. A LaTeX-looking row is
  /// kept verbatim instead of escaping its backslashes.
  static MathPasteDocument _normalizedDocument({
    required MathPasteSource source,
    required List<String> rows,
    required MathConstructPolicy policy,
  }) {
    // Per-row preflight: GeoGebra rows arrive here decoded from a
    // base64/XML payload, so the whole-payload check in [normalize] never
    // saw them. One over-limit row rejects the payload (no expressions)
    // rather than converting a prefix the host never asked for.
    for (final row in rows) {
      final diagnostic = checkLimits(row);
      if (diagnostic != null) {
        return MathPasteDocument(
          source: source,
          expressions: const <String>[],
          diagnostic: diagnostic,
        );
      }
    }
    // Classify BEFORE repair: repair turns π/≤ into `\pi`/`\le`,
    // and classifying the repaired row would then skip plain conversion for
    // the rest of the row (`sin(π/2)` kept `sin` as variables, `x²≤4` kept
    // `²` as a variable). Rows that were LaTeX originally stay literal;
    // originally plain rows are converted once, with the plain converter
    // passing the repaired commands through verbatim.
    final wasLatex = <bool>[for (final row in rows) _looksLikeLatex(row)];
    final repaired = MathPasteRepair.apply(
      MathPasteDocument(source: source, expressions: rows),
      policy: policy,
    );
    final repairDiagnostic = repaired.diagnostic;
    if (repairDiagnostic != null) {
      return MathPasteDocument(
        source: source,
        expressions: const <String>[],
        diagnostic: repairDiagnostic,
      );
    }
    return MathPasteDocument(
      source: source,
      expressions: <String>[
        for (var i = 0; i < repaired.expressions.length; i++)
          _canonicalizeParens(
            wasLatex[i]
                ? _convertScriptCharsOutsideProtected(
                    _replaceControlSpaces(repaired.expressions[i]),
                  )
                : _plainToLatex(repaired.expressions[i]),
          ),
      ],
      repairs: repaired.repairs,
    );
  }

  /// Canonicalizes balanced plain parentheses in [source] to `\left…\right`.
  ///
  /// Unbalanced input is returned unchanged. Parentheses inside `\text`,
  /// `\operatorname` and `\mathrm` groups are left alone.
  static String canonicalizePastedParens(String source) =>
      _canonicalizeParens(source);

  /// Whether [plainText] looks like calculator output, not a plain math
  /// fragment.
  ///
  /// True for the Desmos LaTeX corpus, the GeoGebra `label: value` corpus,
  /// the web `ggbpastedata` payload, Unicode superscripts/subscripts,
  /// calculator symbols such as `√` and `π`, and any payload
  /// [MathPasteRepair] would change (Word's Unicode math, doubled
  /// backslashes, Arabic-Indic digits).
  ///
  /// Also true for the plain-calculator spellings whose normalizer reading
  /// differs from literal TeX: a maximal letter run that is a
  /// typed calculator name or `sqrt` (`sin(x)`, `sqrt(16)`, `pi`), a call such
  /// as `abs(x)` or `log10(x)`, a `^`/`_` script carrying a sign, a
  /// parenthesised or multi-character plain token or another power (`x^-1`,
  /// `x^12`, `x^(2)`, `2^3^2`), a mixed number (`3 1/2`), `>=`, `<=`, `->` and
  /// a percent sign. Single-character scripts (`x^2`, `a_b`) and plain
  /// groupings (`(x+1)`) read the same under either policy, so they stay
  /// plain fragments on the normal paste path. LaTeX-marked payloads return
  /// true here (so the controller routes them through [normalize]) but stay
  /// literal inside it: braces and backslashes are the literal-TeX side of
  /// the policy, their absence is the plain-calculator side.
  ///
  /// An over-limit payload also returns true: it must travel the
  /// [normalize] path where the preflight rejects it with a diagnostic,
  /// never the literal-insert path that would feed it to the decoder.
  static bool looksLikeCalculatorPayload(String plainText) {
    final text = plainText.trim();
    if (text.isEmpty) return false;
    if (checkLimits(plainText) != null) return true;
    if (text.startsWith('ggbpastedata') || text.contains('<expression')) {
      return true;
    }
    if (text.contains(r'\') || text.contains('^{') || text.contains('_{')) {
      return true;
    }
    final rows = text
        .split(RegExp(r'\r\n|\r|\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (rows.isNotEmpty && rows.every(_kLabelPrefix.hasMatch)) return true;
    for (final rune in text.runes) {
      final character = String.fromCharCode(rune);
      if (_kSuperscripts.containsKey(character) ||
          _kSubscripts.containsKey(character) ||
          _kVulgarFractions.containsKey(character) ||
          character == '√') {
        return true;
      }
      if (rune > 0x7f &&
          MathSymbolRegistry.standard.canonicalize(character) != character) {
        return true;
      }
    }
    // Plain-calculator tokens `_plainToLatex` rewrites differently from
    // literal TeX: maximal letter runs are read whole there, so
    // only a whole run equal to `sqrt` or a typed name counts (`sinx` stays
    // variables under both readings).
    for (final match in RegExp(r'[A-Za-z]+').allMatches(text)) {
      final name = match.group(0)!;
      if (name == 'sqrt' ||
          MathSymbolRegistry.standard.typedName(name) != null ||
          _plainCall(text, name, match.end) != null) {
        return true;
      }
    }
    if (RegExp(
      r'(?:\^|_)\s*(?:[-−+]|\([^()]*\)|[A-Za-z0-9]{2,}|[0-9]*\.[0-9]+|\w\^)',
    ).hasMatch(text)) {
      return true;
    }
    for (final match in _kPlainMixedNumber.allMatches(text)) {
      if (_plainMixedNumber(text, match.start) != null) return true;
    }
    // TeX drops everything after a percent sign and has no two-character
    // relations.
    if (text.contains('%') || _kPlainRelations.keys.any(text.contains)) {
      return true;
    }
    // Word and chat exports often carry math-italic letters or per-character
    // text runs that only the repair stage understands; ask it directly so
    // the detection table cannot drift from the repairs. It gets the untrimmed
    // text, because a special space at either end needs the repair too.
    return MathPasteRepair.apply(
      MathPasteDocument(
        source: MathPasteSource.latex,
        expressions: <String>[plainText],
      ),
    ).wasRepaired;
  }

  /// Reads GeoGebra's `web text/ggb` payload and keeps only `<expression exp>`.
  ///
  /// The payload may be the raw XML or the `ggbpastedata` + base64 +
  /// percent-encoded form. `<element>`, colours, matrices and other graphics
  /// XML are ignored. `exp` is normally GeoGebra display syntax; a host that
  /// puts LaTeX there keeps it, matching the labelled text/plain path.
  static MathPasteDocument fromGeoGebraClipboard(
    String payload, {
    MathConstructPolicy policy = MathConstructPolicy.all,
  }) {
    // Bound the raw payload before the base64/XML decode expands
    // it; the decoded rows are re-checked per row in _normalizedDocument.
    final diagnostic = checkLimits(payload);
    if (diagnostic != null) {
      return MathPasteDocument(
        source: MathPasteSource.geogebraXml,
        expressions: const <String>[],
        diagnostic: diagnostic,
      );
    }
    final xml = _decodeGgbPayload(payload);
    // Only the `exp` attribute of an `<expression …>` start tag (finding
    // 15): an `<element exp="999"/>` earlier in the payload must not win.
    // `[^>]*?` keeps the match inside one tag, and the lookbehind keeps
    // `data-exp`-style attribute names from counting as `exp`.
    final exp = RegExp(r'''<expression(?=\s)[^>]*?\sexp\s*=\s*"([^"]*)"''');
    final values = <String>[];
    for (final match in exp.allMatches(xml)) {
      final raw = _stripLabel(_unescapeXml(match.group(1)!));
      if (raw.isEmpty) continue;
      values.add(raw);
    }
    return _normalizedDocument(
      source: MathPasteSource.geogebraXml,
      rows: values,
      policy: policy,
    );
  }
}

String _decodeGgbPayload(String payload) {
  var data = payload.trim();
  if (!data.startsWith('ggbpastedata')) return data;
  data = data.substring('ggbpastedata'.length).replaceAll(RegExp(r'\s'), '');
  try {
    final decoded = utf8.decode(base64.decode(data));
    return Uri.decodeComponent(decoded);
  } catch (_) {
    return payload;
  }
}

String _unescapeXml(String value) => value
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&');

final RegExp _kLabelPrefix = RegExp(r'^[A-Za-z][A-Za-z0-9_]*\s*:\s*(.+)$');

String _stripLabel(String value) =>
    _kLabelPrefix.firstMatch(value)?.group(1) ?? value;

/// Replaces a LaTeX control space with a normal space.
///
/// A row separator is `\\` followed by whitespace; its second backslash must
/// survive, otherwise `a \\ b` would collapse into one row (`a \ b`). Only a
/// single backslash that is not preceded by another backslash is a control
/// space.
String _replaceControlSpaces(String value) =>
    value.replaceAll(RegExp(r'(?<!\\)\\ '), ' ');

bool _looksLikeLatex(String value) =>
    value.contains(r'\') ||
    value.contains('^{') ||
    value.contains('_{') ||
    value.contains(r'\left') ||
    value.contains(r'\right');

/// Canonicalizes calculator display math into LaTeX.
String _plainToLatex(String value) {
  final buffer = StringBuffer();
  var index = 0;
  while (index < value.length) {
    final rune = value.codeUnitAt(index);
    final character = String.fromCharCode(rune);
    if (character == '^' || character == '_') {
      final script = _plainScript(value, index + 1, power: character == '^');
      if (script != null) {
        buffer.write('$character{${script.latex}}');
        index = script.end;
        continue;
      }
    }
    if (index + 1 < value.length) {
      final relation = _kPlainRelations[value.substring(index, index + 2)];
      if (relation != null) {
        buffer.write('$relation ');
        index += 2;
        continue;
      }
    }
    final mixed = _plainMixedNumber(value, index);
    if (mixed != null) {
      buffer.write(mixed.latex);
      index = mixed.end;
      continue;
    }
    final fraction = _kVulgarFractions[character];
    if (fraction != null) {
      buffer.write(fraction);
      index++;
      continue;
    }
    final superscript = _kSuperscripts[character];
    if (superscript != null) {
      final digits = StringBuffer();
      while (index < value.length) {
        final next = _kSuperscripts[value[index]];
        if (next == null) break;
        digits.write(next);
        index++;
      }
      buffer.write('^{$digits}');
      continue;
    }
    final subscript = _kSubscripts[character];
    if (subscript != null) {
      final digits = StringBuffer();
      while (index < value.length) {
        final next = _kSubscripts[value[index]];
        if (next == null) break;
        digits.write(next);
        index++;
      }
      buffer.write('_{$digits}');
      continue;
    }
    if (character == r'\') {
      // A repaired plain row already carries commands (`\pi`, `\le`); copy
      // each command and its braced/bracketed groups verbatim so the rest
      // of the row still gets plain conversion exactly once
      // and protected text such as `\text{km}` is never rewritten.
      index = _copyLatexCommand(value, index, buffer);
      continue;
    }
    if (_isAsciiLetter(rune)) {
      var end = index + 1;
      while (end < value.length && _isAsciiLetter(value.codeUnitAt(end))) {
        end++;
      }
      final name = value.substring(index, end);
      final call = _plainCall(value, name, end);
      if (call != null) {
        buffer.write(call.latex);
        index = call.end;
        continue;
      }
      final canonical = MathSymbolRegistry.standard.typedName(name);
      if (canonical != null) {
        buffer.write(_nameLatex(canonical));
        buffer.write(' ');
        index = end;
        continue;
      }
      if (name == 'sqrt') {
        var next = end;
        while (next < value.length &&
            (value[next] == ' ' || value[next] == '\t')) {
          next++;
        }
        final radicand = _plainRadicand(value, next);
        if (radicand != null) {
          buffer.write(r'\sqrt{');
          buffer.write(radicand.radicand);
          buffer.write('}');
          index = radicand.end;
          continue;
        }
        buffer.write(r'\sqrt{}');
        index = end;
        continue;
      }
      buffer.write(name);
      index = end;
      continue;
    }
    final canonical = MathSymbolRegistry.standard.canonicalize(character);
    if (canonical != character) {
      buffer.write(canonical);
      if (canonical.startsWith(r'\')) buffer.write(' ');
    } else if (character == '√') {
      // `√(x+1)` is the calculator spelling of the same radical as `√x+1`;
      // the parenthesized group becomes the radicand instead of `\sqrt (…)`.
      // A numeric radicand is consumed whole: bare `\sqrt 16`
      // would read as `\sqrt{1}6` in TeX, multiplying the root by six.
      var next = index + 1;
      while (next < value.length &&
          (value[next] == ' ' || value[next] == '\t')) {
        next++;
      }
      final radicand = _plainRadicand(value, next);
      if (radicand != null) {
        buffer.write(r'\sqrt{');
        buffer.write(radicand.radicand);
        buffer.write('}');
        index = radicand.end;
        continue;
      }
      buffer.write(r'\sqrt');
      buffer.write(' ');
    } else {
      buffer.write(character);
    }
    index++;
  }
  return buffer.toString();
}

/// A whole number, a space and a fraction, with nothing around them that makes
/// them something else. Three digits after a space are a group of thousands:
/// `1 500/2000` is 1500/2000.
final RegExp _kPlainMixedNumber = RegExp(
  r'(?<![0-9A-Za-z.])([0-9]+)\s+'
  r'(?![0-9]{3}\s*/)([0-9]{1,15})\s*/\s*([0-9]{1,15})'
  r'(?!\.?[0-9]|\s*[\^_!⁰¹²³⁴⁵⁶⁷⁸⁹⁻])',
);

/// Reads the mixed number `3 1/2` at [start], or returns null.
///
/// Spaces have no meaning in a formula, so without this it would become 31/2.
({String latex, int end})? _plainMixedNumber(String value, int start) {
  final match = _kPlainMixedNumber.matchAsPrefix(value, start);
  if (match == null) return null;
  final numerator = int.parse(match[2]!);
  if (numerator == 0 || numerator >= int.parse(match[3]!)) return null;
  return (latex: '${match[1]}\\frac{${match[2]}}{${match[3]}}', end: match.end);
}

/// Two-character relations of plain text, spelled as typing completes them.
///
/// `!=` is missing on purpose. `3!=6` is a factorial and an equals sign as
/// often as it is a "not equal", so pasted text keeps what it says.
const Map<String, String> _kPlainRelations = <String, String>{
  '>=': r'\ge',
  '<=': r'\le',
  '->': r'\to',
};

const Map<String, String> _kVulgarFractions = <String, String>{
  '½': r'\frac{1}{2}',
  '⅓': r'\frac{1}{3}',
  '⅔': r'\frac{2}{3}',
  '¼': r'\frac{1}{4}',
  '¾': r'\frac{3}{4}',
  '⅕': r'\frac{1}{5}',
  '⅖': r'\frac{2}{5}',
  '⅗': r'\frac{3}{5}',
  '⅘': r'\frac{4}{5}',
  '⅙': r'\frac{1}{6}',
  '⅚': r'\frac{5}{6}',
  '⅐': r'\frac{1}{7}',
  '⅛': r'\frac{1}{8}',
  '⅜': r'\frac{3}{8}',
  '⅝': r'\frac{5}{8}',
  '⅞': r'\frac{7}{8}',
  '⅑': r'\frac{1}{9}',
  '⅒': r'\frac{1}{10}',
};

/// Function names that are read only as a call, `asin(x)`: without the
/// parenthesis they are just letters. The names that typing converts are in
/// the symbol registry.
const Map<String, String> _kPlainCalls = <String, String>{
  'asin': r'\arcsin',
  'acos': r'\arccos',
  'atan': r'\arctan',
  'sgn': r'\operatorname{sgn}',
  'arcsec': r'\operatorname{arcsec}',
  'asec': r'\operatorname{arcsec}',
  'arccsc': r'\operatorname{arccsc}',
  'acsc': r'\operatorname{arccsc}',
  'arccot': r'\operatorname{arccot}',
  'acot': r'\operatorname{arccot}',
  'arsinh': r'\operatorname{arsinh}',
  'arcsinh': r'\operatorname{arcsinh}',
  'asinh': r'\operatorname{arcsinh}',
  'arcosh': r'\operatorname{arcosh}',
  'arccosh': r'\operatorname{arccosh}',
  'acosh': r'\operatorname{arccosh}',
  'artanh': r'\operatorname{artanh}',
  'arctanh': r'\operatorname{arctanh}',
  'atanh': r'\operatorname{arctanh}',
  'arcoth': r'\operatorname{arcoth}',
  'arccoth': r'\operatorname{arccoth}',
  'acoth': r'\operatorname{arccoth}',
};

/// The LaTeX of a typed name's [canonical] spelling. The calculator functions
/// `\floor`, `\ceil`, `\round` and `\mod` are names of the registry, not
/// commands of KaTeX.
String _nameLatex(String canonical) => switch (canonical) {
  r'\floor' ||
  r'\ceil' ||
  r'\round' ||
  r'\mod' => '\\operatorname{${canonical.substring(1)}}',
  _ => canonical,
};

/// Reads the calls that only plain text spells this way: `abs(x)`, `asin(x)`
/// and `log10(x)`, where the base is part of the name. [end] is the index just
/// past [name].
({String latex, int end})? _plainCall(String value, String name, int end) {
  if (name == 'log') {
    var digits = end;
    while (digits < value.length && _isAsciiDigit(value.codeUnitAt(digits))) {
      digits++;
    }
    if (digits > end && digits < value.length && value[digits] == '(') {
      return (latex: '\\log_{${value.substring(end, digits)}}', end: digits);
    }
    return null;
  }
  if (end >= value.length || value[end] != '(') return null;
  if (name == 'abs') {
    final close = _matchingParen(value, end);
    if (close == null) return null;
    final body = _plainToLatex(value.substring(end + 1, close));
    return (latex: '\\left|$body\\right|', end: close + 1);
  }
  final function = _kPlainCalls[name];
  return function == null ? null : (latex: function, end: end);
}

/// The script that starts at [start], just past its `^` or `_`: an optional
/// sign and then a parenthesised group, a number, a name or letters.
///
/// A calculator reads `x^-1` as one exponent, while TeX takes the minus alone.
/// Powers nest to the right, so `e^-x^2` is `e^{-x^{2}}` ([power] is false
/// after `_`, where a following `^` belongs to the base).
({String latex, int end})? _plainScript(
  String value,
  int start, {
  required bool power,
}) {
  var index = start;
  var sign = '';
  if (index < value.length &&
      const <String>{'-', '−', '+'}.contains(value[index])) {
    sign = value[index] == '+' ? '+' : '-';
    index++;
  }
  if (index >= value.length) return null;

  final String core;
  final int end;
  var grouped = false;
  final numericEnd = _numericTokenEnd(value, index);
  if (value[index] == '(') {
    final close = _matchingParen(value, index);
    if (close == null) return null;
    core = _plainToLatex(value.substring(index + 1, close));
    end = close + 1;
    grouped = true;
  } else if (numericEnd != null) {
    core = value.substring(index, numericEnd);
    end = numericEnd;
  } else if (_kVulgarFractions[value[index]] case final fraction?) {
    core = fraction;
    end = index + 1;
  } else if (_isAsciiLetter(value.codeUnitAt(index))) {
    final name = _plainScriptName(value, index);
    core = name.latex;
    end = name.end;
  } else {
    return null;
  }

  if (power && end < value.length && value[end] == '^') {
    final next = _plainScript(value, end + 1, power: true);
    if (next != null) {
      final base = grouped ? '($core)' : core;
      return (latex: '$sign$base^{${next.latex}}', end: next.end);
    }
  }
  return (
    latex: grouped && sign.isNotEmpty ? '$sign($core)' : '$sign$core',
    end: end,
  );
}

/// The letters of a script: a name such as `pi` or `sqrt(2)`, or a run of
/// letters and digits that is taken as it stands.
({String latex, int end}) _plainScriptName(String value, int start) {
  var end = start + 1;
  while (end < value.length && _isAsciiLetter(value.codeUnitAt(end))) {
    end++;
  }
  final name = value.substring(start, end);
  if (name == 'sqrt') {
    final radicand = _plainRadicand(value, end);
    if (radicand != null) {
      return (latex: '\\sqrt{${radicand.radicand}}', end: radicand.end);
    }
  }
  final registry = MathSymbolRegistry.standard;
  final canonical = registry.typedName(name);
  final call =
      _plainCall(value, name, end) ??
      (canonical == null ? null : (latex: _nameLatex(canonical), end: end));
  if (call != null) {
    final takesArgument =
        canonical == null ||
        registry.lookup(canonical)?.category == MathSymbolCategory.function;
    // `e^sin(x)`: the argument belongs to the function, not to the base.
    // `abs(x)` brought its own.
    final open = call.end;
    if (takesArgument &&
        name != 'abs' &&
        open < value.length &&
        value[open] == '(') {
      final close = _matchingParen(value, open);
      if (close != null) {
        final body = _plainToLatex(value.substring(open + 1, close));
        return (latex: '${call.latex}($body)', end: close + 1);
      }
    }
    return call;
  }
  while (end < value.length &&
      (_isAsciiLetter(value.codeUnitAt(end)) ||
          _isAsciiDigit(value.codeUnitAt(end)))) {
    end++;
  }
  return (latex: value.substring(start, end), end: end);
}

/// Copies the LaTeX command at [start] (a backslash) into [buffer]
/// verbatim, together with any immediately following `[…]` and `{…}` groups
/// (`\sqrt[3]{x}`, `\frac{1}{2}`), and returns the index just past it.
///
/// Used by [_plainToLatex] on repaired plain rows: the commands there came
/// from [MathPasteRepair] (`\pi`, `\le`) or from a TeX segment of a mixed
/// row, and their braced content is TeX (or protected text), never plain
/// tokens to rewrite.
int _copyLatexCommand(String value, int start, StringBuffer buffer) {
  var index = start + 1;
  if (index >= value.length) {
    buffer.write(r'\');
    return index;
  }
  if (!_isAsciiLetter(value.codeUnitAt(index))) {
    buffer.write(value.substring(start, index + 1));
    return index + 1;
  }
  while (index < value.length && _isAsciiLetter(value.codeUnitAt(index))) {
    index++;
  }
  buffer.write(value.substring(start, index));
  var groups = 0;
  while (index < value.length &&
      (value[index] == '{' || (groups == 0 && value[index] == '['))) {
    final close = value[index] == '{'
        ? _matchingBrace(value, index)
        : _matchingSquareBracket(value, index);
    if (close == null) break;
    buffer.write(value.substring(index, close + 1));
    index = close + 1;
    groups++;
  }
  return index;
}

int? _matchingSquareBracket(String value, int open) {
  var depth = 0;
  for (var i = open; i < value.length; i++) {
    if (_isEscaped(value, i)) continue;
    if (value[i] == '[') depth++;
    if (value[i] == ']') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return null;
}

/// The plain radicand starting at [next]: a parenthesised group, a complete
/// numeric token (`16`, `0.25`), a single letter, or a Greek/typed name
/// (`pi`). Returns the converted radicand text and the index just past it,
/// or null when no radicand token follows.
({String radicand, int end})? _plainRadicand(String value, int next) {
  if (next >= value.length) return null;
  if (value[next] == '(') {
    final close = _matchingParen(value, next);
    if (close != null) {
      return (
        radicand: _plainToLatex(value.substring(next + 1, close)),
        end: close + 1,
      );
    }
    return null;
  }
  final numericEnd = _numericTokenEnd(value, next);
  if (numericEnd != null) {
    return (radicand: value.substring(next, numericEnd), end: numericEnd);
  }
  if (_isAsciiLetter(value.codeUnitAt(next))) {
    var end = next + 1;
    while (end < value.length && _isAsciiLetter(value.codeUnitAt(end))) {
      end++;
    }
    final name = value.substring(next, end);
    if (name.length == 1) return (radicand: name, end: end);
    final canonical = MathSymbolRegistry.standard.typedName(name);
    if (canonical != null) {
      return (radicand: canonical.trim(), end: end);
    }
  }
  return null;
}

/// The end of the complete numeric token at [start], including
/// one decimal part, or null when no number starts there.
int? _numericTokenEnd(String value, int start) {
  var index = start;
  final leadingDot = index < value.length && value[index] == '.';
  if (leadingDot) {
    if (index + 1 >= value.length ||
        !_isAsciiDigit(value.codeUnitAt(index + 1))) {
      return null;
    }
    index++;
  }
  if (index >= value.length || !_isAsciiDigit(value.codeUnitAt(index))) {
    return null;
  }
  while (index < value.length && _isAsciiDigit(value.codeUnitAt(index))) {
    index++;
  }
  if (!leadingDot &&
      index + 1 < value.length &&
      value[index] == '.' &&
      _isAsciiDigit(value.codeUnitAt(index + 1))) {
    index++;
    while (index < value.length && _isAsciiDigit(value.codeUnitAt(index))) {
      index++;
    }
  }
  return index;
}

/// Converts Unicode superscript/subscript runs to `^{…}`/`_{…}` outside the
/// protected groups of [_protectedChars].
///
/// Applied to originally-LaTeX rows only, so literal TeX scripts (`x^12`,
/// `x^{12}`) are untouched while a Unicode `²` sitting next to TeX still
/// becomes a script instead of a stray variable; `\text{…}` content (and
/// the other protected font groups) is preserved verbatim.
String _convertScriptCharsOutsideProtected(String value) {
  final protected = _protectedChars(value);
  final buffer = StringBuffer();
  var index = 0;
  while (index < value.length) {
    if (protected[index]) {
      buffer.write(value[index]);
      index++;
      continue;
    }
    final superscript = _kSuperscripts[value[index]];
    final subscript = superscript == null ? _kSubscripts[value[index]] : null;
    if (superscript == null && subscript == null) {
      buffer.write(value[index]);
      index++;
      continue;
    }
    final digits = StringBuffer();
    while (index < value.length && !protected[index]) {
      final next = superscript != null
          ? _kSuperscripts[value[index]]
          : _kSubscripts[value[index]];
      if (next == null) break;
      digits.write(next);
      index++;
    }
    buffer.write(superscript != null ? '^{$digits}' : '_{$digits}');
  }
  return buffer.toString();
}

bool _isAsciiLetter(int rune) =>
    (rune >= 0x41 && rune <= 0x5a) || (rune >= 0x61 && rune <= 0x7a);

bool _isAsciiDigit(int rune) => rune >= 0x30 && rune <= 0x39;

int? _matchingParen(String value, int open) {
  var depth = 0;
  for (var i = open; i < value.length; i++) {
    if (value[i] == '(') depth++;
    if (value[i] == ')') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return null;
}

String _canonicalizeParens(String source) {
  final protected = _protectedChars(source);
  final stack = <int>[];
  final pairs = <(int, int)>[];
  var unmatched = false;
  for (var i = 0; i < source.length; i++) {
    final character = source[i];
    if (character != '(' && character != ')') continue;
    if (protected[i] || _isEscaped(source, i)) continue;
    // A sized delimiter is already a complete pair; inserting \left/\right
    // beside \bigl, \Bigr and friends would make the source invalid.
    if (_isSizedDelimiter(source, i)) continue;
    if (character == '(') {
      stack.add(i);
    } else if (stack.isEmpty) {
      unmatched = true;
    } else {
      pairs.add((stack.removeLast(), i));
    }
  }
  if (unmatched || stack.isNotEmpty) return source;

  final needsLeft = <int>{for (final pair in pairs) pair.$1};
  final needsRight = <int>{for (final pair in pairs) pair.$2};
  final buffer = StringBuffer();
  for (var i = 0; i < source.length; i++) {
    if (needsLeft.contains(i) && !_wrappedOpen(source, i)) {
      buffer.write(r'\left');
    }
    if (needsRight.contains(i) && !_wrappedClose(source, i)) {
      buffer.write(r'\right');
    }
    buffer.write(source[i]);
  }
  return buffer.toString();
}

List<bool> _protectedChars(String source) {
  final skip = List<bool>.filled(source.length, false);
  for (final command in const <String>[
    'text',
    'textnormal',
    'textbf',
    'textit',
    'texttt',
    'textsf',
    'textrm',
    'mbox',
    'operatorname',
    'mathrm',
    'mathbf',
    'mathit',
    'mathsf',
    'mathtt',
    'mathcal',
    'mathbb',
    'mathfrak',
    'ce',
  ]) {
    final pattern = RegExp('\\\\$command\\s*\\{');
    for (final match in pattern.allMatches(source)) {
      final open = match.end - 1;
      final close = _matchingBrace(source, open);
      if (close == null) continue;
      for (var i = open; i <= close; i++) {
        skip[i] = true;
      }
    }
  }
  return skip;
}

int? _matchingBrace(String value, int open) {
  var depth = 0;
  for (var i = open; i < value.length; i++) {
    if (_isEscaped(value, i)) continue;
    if (value[i] == '{') depth++;
    if (value[i] == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return null;
}

bool _isEscaped(String source, int index) {
  var backslashes = 0;
  for (var i = index - 1; i >= 0 && source[i] == '\\'; i--) {
    backslashes++;
  }
  return backslashes.isOdd;
}

bool _isSizedDelimiter(String source, int index) =>
    RegExp(
      r'\\(?:big|Big|bigg|Bigg)[lrm]?\s*$',
    ).hasMatch(source.substring(0, index)) ||
    RegExp(r'\\middle\s*$').hasMatch(source.substring(0, index));

bool _wrappedOpen(String source, int index) =>
    RegExp(r'\\left\s*$').hasMatch(source.substring(0, index));

bool _wrappedClose(String source, int index) =>
    RegExp(r'\\right\s*$').hasMatch(source.substring(0, index));

const Map<String, String> _kSuperscripts = <String, String>{
  '⁰': '0',
  '¹': '1',
  '²': '2',
  '³': '3',
  '⁴': '4',
  '⁵': '5',
  '⁶': '6',
  '⁷': '7',
  '⁸': '8',
  '⁹': '9',
  '⁺': '+',
  '⁻': '-',
  '⁼': '=',
  '⁽': '(',
  '⁾': ')',
  'ⁿ': 'n',
};

const Map<String, String> _kSubscripts = <String, String>{
  '₀': '0',
  '₁': '1',
  '₂': '2',
  '₃': '3',
  '₄': '4',
  '₅': '5',
  '₆': '6',
  '₇': '7',
  '₈': '8',
  '₉': '9',
  '₊': '+',
  '₋': '-',
  '₌': '=',
  '₍': '(',
  '₎': ')',
  'ₐ': 'a',
  'ₑ': 'e',
  'ₒ': 'o',
  'ₓ': 'x',
  'ₕ': 'h',
  'ₖ': 'k',
  'ₗ': 'l',
  'ₘ': 'm',
  'ₙ': 'n',
  'ₚ': 'p',
  'ₛ': 's',
  'ₜ': 't',
};
