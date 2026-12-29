/// The decimal separator a host displays and speaks.
///
/// The AST, canonical LaTeX and the export pipeline always keep the canonical
/// `.` ([dot]). A separator only changes presentation - the glyph KaTeX
/// lowering paints for the symbol registry's `decimal_point` symbol and the
/// word spoken math says - so a document edited with a comma display still
/// encodes and exports exactly as before.
library;

import 'package:meta/meta.dart';

/// A decimal separator glyph a host can display.
///
/// Only the two CLDR separators that are plain ASCII are modeled. A locale
/// whose decimal separator is something else (Arabic's U+066B, for example)
/// keeps the canonical [dot]; see [forLocaleCode].
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathDecimalSeparator {
  const MathDecimalSeparator._(this.name, this.glyph);

  /// The canonical decimal point, `.`.
  static const MathDecimalSeparator dot = MathDecimalSeparator._('dot', '.');

  /// The decimal comma used by many European and Latin American locales, `,`.
  static const MathDecimalSeparator comma = MathDecimalSeparator._(
    'comma',
    ',',
  );

  /// Every separator of this release. The list can grow.
  static const List<MathDecimalSeparator> values = <MathDecimalSeparator>[
    dot,
    comma,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  /// The character shown between a number's whole and fractional digits.
  final String glyph;

  /// The separator convention of [localeCode].
  ///
  /// [localeCode] is a BCP-47 tag in any case and with `-` or `_` between
  /// subtags (`de`, `de-CH`, `es_MX`). The answer is [comma] only when CLDR
  /// uses a comma for that locale, and [dot] otherwise - including a null,
  /// empty or unknown code, and locales such as Arabic that use a different
  /// separator glyph.
  ///
  /// The table is derived from CLDR 48: comma languages plus the region
  /// variants that override their language (`de-CH`, `it-CH`, `es-MX`,
  /// `es-US` keep the dot; `ar-DZ` and `en-ZA` use the comma).
  static MathDecimalSeparator forLocaleCode(String? localeCode) {
    if (localeCode == null || localeCode.isEmpty) return dot;
    final parts = localeCode.replaceAll('_', '-').split('-');
    final language = parts.first.toLowerCase();
    final region = parts.length > 1 && parts[1].length == 2
        ? parts[1].toUpperCase()
        : null;
    if (region != null) {
      final code = '${language}_$region';
      if (_dotRegions.contains(code)) return dot;
      if (_commaRegions.contains(code)) return comma;
    }
    return _commaLanguages.contains(language) ? comma : dot;
  }

  @override
  String toString() => 'MathDecimalSeparator.$name';

  /// Languages whose CLDR decimal separator is a comma.
  static const Set<String> _commaLanguages = <String>{
    'af',
    'az',
    'be',
    'bg',
    'br',
    'bs',
    'ca',
    'cs',
    'da',
    'de',
    'el',
    'es',
    'et',
    'eu',
    'fi',
    'fr',
    'fur',
    'gl',
    'hr',
    'hu',
    'hy',
    'id',
    'in',
    'is',
    'it',
    'ka',
    'kk',
    'ky',
    'ln',
    'lo',
    'lt',
    'lv',
    'mk',
    'nb',
    'nl',
    'no',
    'pl',
    'pt',
    'ro',
    'ru',
    'sk',
    'sl',
    'sq',
    'sr',
    'sv',
    'tr',
    'uk',
    'uz',
    'vi',
  };

  /// Region variants that use a comma although their language does not.
  static const Set<String> _commaRegions = <String>{'ar_DZ', 'en_ZA'};

  /// Region variants that keep the dot although their language uses a comma.
  static const Set<String> _dotRegions = <String>{
    'de_CH',
    'it_CH',
    'es_MX',
    'es_US',
  };
}
