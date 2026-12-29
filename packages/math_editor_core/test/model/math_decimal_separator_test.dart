/// The host-injected decimal separator.
///
/// Only the presentation glyph and the locale convention are modeled here;
/// the AST, canonical LaTeX and export keep the canonical `.`.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void main() {
  group('glyphs', () {
    test('dot is the canonical decimal point', () {
      check(MathDecimalSeparator.dot.glyph).equals('.');
    });

    test('comma is the comma decimal separator', () {
      check(MathDecimalSeparator.comma.glyph).equals(',');
    });
  });

  group('locale convention', () {
    test('English and East Asian locales keep the dot', () {
      for (final code in <String>['en', 'en-US', 'ja', 'zh_CN', 'ko', 'hi']) {
        check(
          MathDecimalSeparator.forLocaleCode(code),
          because: code,
        ).equals(MathDecimalSeparator.dot);
      }
    });

    test('European and Latin American languages use the comma', () {
      for (final code in <String>[
        'de',
        'de-DE',
        'es',
        'fr',
        'it',
        'pt-BR',
        'ru',
        'tr',
        'id',
        'vi',
      ]) {
        check(
          MathDecimalSeparator.forLocaleCode(code),
          because: code,
        ).equals(MathDecimalSeparator.comma);
      }
    });

    test('region variants override their language', () {
      // CLDR: German Switzerland and Italian Switzerland use the dot, while
      // Mexican and US Spanish do too; Algerian Arabic and South African
      // English use the comma.
      check(
        MathDecimalSeparator.forLocaleCode('de-CH'),
      ).equals(MathDecimalSeparator.dot);
      check(
        MathDecimalSeparator.forLocaleCode('it-CH'),
      ).equals(MathDecimalSeparator.dot);
      check(
        MathDecimalSeparator.forLocaleCode('es-MX'),
      ).equals(MathDecimalSeparator.dot);
      check(
        MathDecimalSeparator.forLocaleCode('es-US'),
      ).equals(MathDecimalSeparator.dot);
      check(
        MathDecimalSeparator.forLocaleCode('ar-DZ'),
      ).equals(MathDecimalSeparator.comma);
      check(
        MathDecimalSeparator.forLocaleCode('en-ZA'),
      ).equals(MathDecimalSeparator.comma);
    });

    test('underscore, hyphen and case variants agree', () {
      for (final code in <String>['de_CH', 'de-ch', 'DE-CH']) {
        check(
          MathDecimalSeparator.forLocaleCode(code),
          because: code,
        ).equals(MathDecimalSeparator.dot);
      }
    });

    test('a missing or unknown locale keeps the dot', () {
      for (final code in <String?>[null, '', 'xx', 'xx-YY']) {
        check(
          MathDecimalSeparator.forLocaleCode(code),
          because: '$code',
        ).equals(MathDecimalSeparator.dot);
      }
    });

    test('a locale with another separator keeps the dot', () {
      // Arabic (Egypt) uses U+066B, which is not modeled: only dot and comma
      // exist, and the rule is comma only when CLDR says comma.
      check(
        MathDecimalSeparator.forLocaleCode('ar-EG'),
      ).equals(MathDecimalSeparator.dot);
    });
  });
}
