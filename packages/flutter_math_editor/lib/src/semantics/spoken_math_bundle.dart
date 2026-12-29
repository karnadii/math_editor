/// Bundle-backed localized spoken math.
///
/// [LocalizedSpokenMathStrings] turns a plain string map — decoded JSON,
/// an ARB file's entries, or a hand-written constant — into a
/// [SpokenMathStrings] whose phrases come from templates. Missing keys
/// fall back to the built-in English wording, so a bundle only carries
/// the phrases a locale actually changes, and additional locales ship as
/// data without touching library code. The core stays localization-free
///: bundles live and load entirely in the Flutter package.
library;

import 'dart:convert';

import 'spoken_math.dart';

/// Collapses whitespace runs, mirroring the verbalizer's tidy pass.
String _tidyBundle(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Fills `{placeholder}` slots of [template] from [params] in one pass.
///
/// Unknown placeholders are left untouched so a mistyped bundle key is
/// visible in tests instead of silently swallowing words.
String _fillBundle(String template, Map<String, String> params) =>
    template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (match) {
      return params[match.group(1)] ?? match.group(0)!;
    });

/// Normalizes a locale code for bundle lookup (`de_de` -> `de-DE`,
/// `zh_hans_cn` -> `zh-Hans-CN`).
///
/// The language subtag is lower-cased; a following 4-letter script is
/// title-cased and a 2-letter region upper-cased, so three-part tags
/// stay distinct instead of colliding on the second subtag.
String _normalizeLocaleCode(String code) {
  final parts = code.trim().replaceAll('_', '-').split('-');
  if (parts.isEmpty || parts.first.isEmpty) return '';
  final buffer = StringBuffer(parts.first.toLowerCase());
  for (final part in parts.skip(1)) {
    if (part.isEmpty) continue;
    buffer.write('-');
    if (part.length == 4) {
      buffer
        ..write(part[0].toUpperCase())
        ..write(part.substring(1).toLowerCase());
    } else if (part.length == 2) {
      buffer.write(part.toUpperCase());
    } else {
      buffer.write(part.toLowerCase());
    }
  }
  return buffer.toString();
}

/// A [SpokenMathStrings] driven by a translation [bundle] of templates.
///
/// Keys are the [SpokenMathStrings] member names (`squared`,
/// `simpleFraction`, `inNumerator`, `decimalComma`, …) except:
///
/// - `symbol:<value>` localizes one symbol name (`symbol:+`,
///   `symbol:\pm`); `operator:<latex>` one big-operator name
///   (`operator:\sum`).
/// - `matrix` (`{environment}`, `{cells}`) overrides the whole matrix
///   announcement when present; otherwise `matrix_row` (`{n}`,
///   `{cells}`), `matrix_cell_sep`, `matrix_first_sep`,
///   `matrix_row_sep` and `matrix_end` shape the row-aware layout, and
///   missing fragments reproduce the English default exactly.
///   `matrix_env_<name>` keys the environment word by its *spoken*
///   (already mapped) name: `matrix_env_matrix`, `matrix_env_cases`,
///   `matrix_env_aligned`.
/// - `prime` is the repeated prime word.
/// - `floor` / `ceiling` (`{body}`) are the floor/ceiling fence phrases;
///   `symbol:\lfloor`-style keys localize the individual fence words of
///   any delimiter pair.
/// - `brief.<key>` / `verbose.<key>` override the verbosity variants
///   of the same-named phrase (`brief.toThePower`, `verbose.squared`, …);
///   omitted variants fall back to the built-in English brief/verbose
///   wording.
///
/// Method templates take `{placeholder}` parameters named after the
/// method arguments (`{base}`, `{power}`, `{numerator}`, `{whole}`,
/// `{digits}` for the spaced fraction digits, `{token}`, …). An empty
/// or partial bundle speaks exactly the built-in English for the keys
/// it omits.
///
/// Typical host wiring: decode the app's locale bundle (ARB/JSON) once
/// and pass it through the existing `MathField.spokenMath`
/// injection point, or pick per-locale with [resolve].
final class LocalizedSpokenMathStrings extends SpokenMathStrings {
  /// Creates strings from [bundle], keeping only string entries whose
  /// key does not start with `@` (ARB metadata keys are ignored).
  LocalizedSpokenMathStrings(Map<String, Object?> bundle)
    : _bundle = Map<String, String>.unmodifiable(<String, String>{
        for (final entry in bundle.entries)
          if (!entry.key.startsWith('@') && entry.value is String)
            entry.key: entry.value! as String,
      });

  /// Creates strings from a JSON [source] object.
  ///
  /// A source that does not decode to a JSON object yields the empty
  /// (all-English) bundle rather than throwing into a build.
  factory LocalizedSpokenMathStrings.fromJson(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, Object?>) {
        return LocalizedSpokenMathStrings(decoded);
      }
    } on FormatException {
      // Fall through to the empty bundle below.
    }
    return LocalizedSpokenMathStrings(const <String, Object?>{});
  }

  /// Resolves the bundle for [localeCode] from [bundles] by locale tag.
  ///
  /// Lookup order: the exact normalized tag (`de-DE`), progressively
  /// truncated tags (`zh-Hans-CN` → `zh-Hans` → `zh`), then the exact
  /// `en` bundle, then the lexicographically first `en-*` bundle, then
  /// the empty all-English bundle. Bundle keys are normalized the same
  /// way (language lower-cased, script title-cased, region
  /// upper-cased), so `de_DE` and `de-DE` both match.
  static LocalizedSpokenMathStrings resolve(
    String localeCode,
    Map<String, Map<String, Object?>> bundles,
  ) {
    final normalized = <String, Map<String, Object?>>{
      for (final entry in bundles.entries)
        _normalizeLocaleCode(entry.key): entry.value,
    };
    var candidate = _normalizeLocaleCode(localeCode);
    while (candidate.isNotEmpty) {
      final bundle = normalized[candidate];
      if (bundle != null) return LocalizedSpokenMathStrings(bundle);
      final cut = candidate.lastIndexOf('-');
      if (cut < 0) break;
      candidate = candidate.substring(0, cut);
    }
    // Deterministic English fallback: exact `en` first, then the
    // lexicographically first `en-*` bundle (map order must not win).
    final english = normalized['en'];
    if (english != null) return LocalizedSpokenMathStrings(english);
    final enVariants =
        normalized.keys.where((key) => key.startsWith('en-')).toList()..sort();
    if (enVariants.isNotEmpty) {
      return LocalizedSpokenMathStrings(normalized[enVariants.first]!);
    }
    return LocalizedSpokenMathStrings(const <String, Object?>{});
  }

  final Map<String, String> _bundle;

  /// Built-in English verbosity variants, the fallback for omitted
  /// `brief.*`/`verbose.*` keys.
  static final SpokenMathStrings _englishVariants = SpokenMathStrings.english();

  /// The effective template map (string entries only, `@` keys removed).
  Map<String, String> get bundle => _bundle;

  String? _template(String key, [Map<String, String> params = const {}]) {
    final template = _bundle[key];
    if (template == null) return null;
    return _fillBundle(template, params);
  }

  String _envWord(String environment) =>
      _bundle['matrix_env_$environment'] ?? environment;

  @override
  String get empty => _bundle['empty'] ?? super.empty;

  @override
  String squared(String base) =>
      _template('squared', {'base': base}) ?? super.squared(base);

  @override
  String cubed(String base) =>
      _template('cubed', {'base': base}) ?? super.cubed(base);

  @override
  String toThePower(String base, String power) =>
      _template('toThePower', {'base': base, 'power': power}) ??
      super.toThePower(base, power);

  @override
  String sub(String base, String index) =>
      _template('sub', {'base': base, 'index': index}) ??
      super.sub(base, index);

  @override
  String simpleFraction(String numerator, String denominator) =>
      _template('simpleFraction', {
        'numerator': numerator,
        'denominator': denominator,
      }) ??
      super.simpleFraction(numerator, denominator);

  @override
  String complexFraction(String numerator, String denominator) =>
      _template('complexFraction', {
        'numerator': numerator,
        'denominator': denominator,
      }) ??
      super.complexFraction(numerator, denominator);

  @override
  String squareRoot(String radicand) =>
      _template('squareRoot', {'radicand': radicand}) ??
      super.squareRoot(radicand);

  @override
  String cubeRoot(String radicand) =>
      _template('cubeRoot', {'radicand': radicand}) ?? super.cubeRoot(radicand);

  @override
  String nthRoot(String index, String radicand) =>
      _template('nthRoot', {'index': index, 'radicand': radicand}) ??
      super.nthRoot(index, radicand);

  @override
  String bigOperator(String name, String lower, String upper) =>
      _template('bigOperator', {
        'name': name,
        'lower': lower,
        'upper': upper,
      }) ??
      super.bigOperator(name, lower, upper);

  @override
  String bigOperatorLowerOnly(String name, String lower) =>
      _template('bigOperatorLowerOnly', {'name': name, 'lower': lower}) ??
      super.bigOperatorLowerOnly(name, lower);

  @override
  String bigOperatorUpperOnly(String name, String upper) =>
      _template('bigOperatorUpperOnly', {'name': name, 'upper': upper}) ??
      super.bigOperatorUpperOnly(name, upper);

  @override
  String limitApproaches(String variable, String target) =>
      _template('limitApproaches', {'variable': variable, 'target': target}) ??
      super.limitApproaches(variable, target);

  @override
  String limitFromRight(String target) =>
      _template('limitFromRight', {'target': target}) ??
      super.limitFromRight(target);

  @override
  String limitFromLeft(String target) =>
      _template('limitFromLeft', {'target': target}) ??
      super.limitFromLeft(target);

  @override
  String limitApproachesToUpper(String variable, String target, String upper) =>
      _template('limitApproachesToUpper', {
        'variable': variable,
        'target': target,
        'upper': upper,
      }) ??
      super.limitApproachesToUpper(variable, target, upper);

  @override
  String decimal(String whole, String fraction) =>
      _template('decimal', {
        'whole': whole,
        'digits': fraction.split('').join(' '),
      }) ??
      super.decimal(whole, fraction);

  @override
  String decimalComma(String whole, String fraction) =>
      _template('decimalComma', {
        'whole': whole,
        'digits': fraction.split('').join(' '),
      }) ??
      super.decimalComma(whole, fraction);

  @override
  String matrix(String environment, List<List<String>> rows) {
    // A whole-announcement `matrix` template wins over the row fragments.
    final whole = _template('matrix', {
      'environment': _envWord(environment),
      'cells': [
        for (final row in rows) row.join(_bundle['matrix_cell_sep'] ?? ', '),
      ].join(_bundle['matrix_cell_sep'] ?? ', '),
    });
    if (whole != null) return _tidyBundle(whole);
    final cellSep = _bundle['matrix_cell_sep'] ?? ', ';
    final firstSep = _bundle['matrix_first_sep'] ?? ', ';
    final rowSep = _bundle['matrix_row_sep'] ?? ' ';
    final rowTemplate = _bundle['matrix_row'] ?? 'row {n}: {cells};';
    final buffer = StringBuffer(_envWord(environment));
    for (var i = 0; i < rows.length; i++) {
      buffer.write(i == 0 ? firstSep : rowSep);
      buffer.write(
        _fillBundle(rowTemplate, {
          'n': '${i + 1}',
          'cells': rows[i].join(cellSep),
        }),
      );
    }
    buffer.write(' ${_bundle['matrix_end'] ?? 'end matrix'}');
    return _tidyBundle(buffer.toString());
  }

  @override
  String get inNumerator => _bundle['inNumerator'] ?? super.inNumerator;

  @override
  String get inDenominator => _bundle['inDenominator'] ?? super.inDenominator;

  @override
  String get inExponent => _bundle['inExponent'] ?? super.inExponent;

  @override
  String get inSubscript => _bundle['inSubscript'] ?? super.inSubscript;

  @override
  String get inUpperLimit => _bundle['inUpperLimit'] ?? super.inUpperLimit;

  @override
  String get inLowerLimit => _bundle['inLowerLimit'] ?? super.inLowerLimit;

  @override
  String get inMatrixCell => _bundle['inMatrixCell'] ?? super.inMatrixCell;

  @override
  String get inRadicand => _bundle['inRadicand'] ?? super.inRadicand;

  @override
  String get inRootIndex => _bundle['inRootIndex'] ?? super.inRootIndex;

  @override
  String get inDelimiter => _bundle['inDelimiter'] ?? super.inDelimiter;

  @override
  String get inText => _bundle['inText'] ?? super.inText;

  @override
  String get startOfContainer =>
      _bundle['startOfContainer'] ?? super.startOfContainer;

  @override
  String get endOfContainer =>
      _bundle['endOfContainer'] ?? super.endOfContainer;

  @override
  String beforeToken(String token) =>
      _template('beforeToken', {'token': token}) ?? super.beforeToken(token);

  @override
  String absoluteValue(String body) =>
      _template('absoluteValue', {'body': body}) ?? super.absoluteValue(body);

  @override
  String parentheses(String body) =>
      _template('parentheses', {'body': body}) ?? super.parentheses(body);

  @override
  String floor(String body) =>
      _template('floor', {'body': body}) ?? 'floor of $body, end floor';

  @override
  String ceiling(String body) =>
      _template('ceiling', {'body': body}) ?? 'ceiling of $body, end ceiling';

  @override
  String errorIn(String expression) =>
      _template('errorIn', {'expression': expression}) ??
      super.errorIn(expression);

  @override
  String degrees(String base) =>
      _template('degrees', {'base': base}) ??
      (base.trim().isEmpty ? 'degrees' : '$base degrees');

  @override
  String get prime => _bundle['prime'] ?? 'prime';

  // Verbosity variants: `brief.<key>` / `verbose.<key>` bundle
  // templates (same `{placeholder}` params as the normal keys) override
  // the built-in English brief/verbose wording; omitted keys fall back
  // to it exactly like omitted normal keys fall back to English.

  @override
  String briefToThePower(String base, String power) =>
      _template('brief.toThePower', {'base': base, 'power': power}) ??
      _englishVariants.briefToThePower(base, power);

  @override
  String briefComplexFraction(String numerator, String denominator) =>
      _template('brief.complexFraction', {
        'numerator': numerator,
        'denominator': denominator,
      }) ??
      _englishVariants.briefComplexFraction(numerator, denominator);

  @override
  String verboseSimpleFraction(String numerator, String denominator) =>
      _template('verbose.simpleFraction', {
        'numerator': numerator,
        'denominator': denominator,
      }) ??
      _englishVariants.verboseSimpleFraction(numerator, denominator);

  @override
  String briefSquareRoot(String radicand) =>
      _template('brief.squareRoot', {'radicand': radicand}) ??
      _englishVariants.briefSquareRoot(radicand);

  @override
  String verboseSquareRoot(String radicand) =>
      _template('verbose.squareRoot', {'radicand': radicand}) ??
      _englishVariants.verboseSquareRoot(radicand);

  @override
  String briefCubeRoot(String radicand) =>
      _template('brief.cubeRoot', {'radicand': radicand}) ??
      _englishVariants.briefCubeRoot(radicand);

  @override
  String verboseCubeRoot(String radicand) =>
      _template('verbose.cubeRoot', {'radicand': radicand}) ??
      _englishVariants.verboseCubeRoot(radicand);

  @override
  String briefNthRoot(String index, String radicand) =>
      _template('brief.nthRoot', {'index': index, 'radicand': radicand}) ??
      _englishVariants.briefNthRoot(index, radicand);

  @override
  String briefAbsoluteValue(String body) =>
      _template('brief.absoluteValue', {'body': body}) ??
      _englishVariants.briefAbsoluteValue(body);

  @override
  String briefParentheses(String body) =>
      _template('brief.parentheses', {'body': body}) ??
      _englishVariants.briefParentheses(body);

  @override
  String verboseSquared(String base) =>
      _template('verbose.squared', {'base': base}) ??
      _englishVariants.verboseSquared(base);

  @override
  String verboseCubed(String base) =>
      _template('verbose.cubed', {'base': base}) ??
      _englishVariants.verboseCubed(base);

  @override
  String symbolName(String value, String fallback) =>
      _bundle['symbol:$value'] ?? fallback;

  @override
  String operatorName(String operator, String fallback) =>
      _bundle['operator:$operator'] ?? fallback;
}
