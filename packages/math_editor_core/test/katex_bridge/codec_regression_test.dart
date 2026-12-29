import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import 'katex_lowering_test.dart' as lowering_test show checkSameDimensions;
import 'latex_codec_test.dart' as codec_test show checkSameRendering;

/// A multiset of every non-whitespace code unit in [text].
///
/// The canonical encoder may drop formatting whitespace and may put a
/// superscript before a subscript, but it must never add or lose a content
/// character. This is the "no duplication" assertion.
Map<String, int> _contentCounts(String text) {
  final counts = <String, int>{};
  for (final codeUnit in text.codeUnits) {
    if (codeUnit == 0x20 || codeUnit == 0x09 || codeUnit == 0x0a) continue;
    final char = String.fromCharCode(codeUnit);
    counts[char] = (counts[char] ?? 0) + 1;
  }
  return counts;
}

void _checkRoundTrip(String source) {
  final document = LatexCodec.decode(source);
  final encoded = LatexCodec.encode(document);

  // The canonical form must itself be accepted by decode and be stable.
  final redecoded = LatexCodec.decode(encoded);
  final reencoded = LatexCodec.encode(redecoded);
  check(
    reencoded,
    because: 'encode(decode(encode(decode(s)))) is idempotent',
  ).equals(encoded);

  // No source token may be duplicated or lost (ignoring formatting space and
  // the canonical sup-before-sub ordering).
  check(
    _contentCounts(encoded),
    because: 'encoded content keeps every token',
  ).deepEquals(_contentCounts(source));

  // Rendered glyphs and the lowered editor box match the
  // original source.
  codec_test.checkSameRendering(source, encoded);
  lowering_test.checkSameDimensions(document, source);
}

void main() {
  group('scripts after a raw base are not duplicated', () {
    const repros = <String>[
      r'\mathbb{R}^n',
      r'a+\hat{x}^2',
      r'\vec{v}_i w',
      r'\hat{x}^2 y',
      r'\mathrm{a}_b c',
      r'\underbrace{a}_b c',
      r'\operatorname{foo}_x y',
      r'\not=^2 x',
      r'{a\atop b}^2 c',
    ];
    for (final source in repros) {
      test('round-trip keeps base and script exactly once: $source', () {
        _checkRoundTrip(source);
      });
    }
  });

  group('\\mathop{a}\\limits_i b keeps its base', () {
    test('the \\mathop base and the \\limits modifier survive', () {
      const source = r'\mathop{a}\limits_i b';
      final encoded = LatexCodec.encode(LatexCodec.decode(source));
      check(
        encoded,
        because: 'the \\mathop{a} base must not be erased',
      ).contains(r'\mathop{a}');
      check(
        encoded,
        because: 'the explicit \\limits modifier must survive',
      ).contains(r'\limits');
      check(encoded, because: 'the trailing atom must survive').contains('b');
      _checkRoundTrip(source);
    });
  });

  group('\\tag keeps its content', () {
    test(r'\tag{1} does not encode to the empty string', () {
      final encoded = LatexCodec.encode(LatexCodec.decode(r'\tag{1}'));
      check(
        encoded,
        because: r'\tag{1} must be published verbatim',
      ).equals(r'\tag{1}');
    });

    test(r'a\tag{1} does not drop the tag', () {
      const source = r'a\tag{1}';
      final encoded = LatexCodec.encode(LatexCodec.decode(source));
      check(
        encoded,
        because: r'the \tag{1} content must survive',
      ).equals(source);
      _checkRoundTrip(source);
    });

    test(r'a\gdef\t{1} does not drop the macro', () {
      const source = r'a\gdef\t{1}';
      final encoded = LatexCodec.encode(LatexCodec.decode(source));
      check(
        encoded,
        because: r'the \gdef\t{1} content must survive',
      ).equals(source);
      _checkRoundTrip(source);
    });
  });

  group('generated corpus: raw base × script × neighbours', () {
    const bases = <String>[
      r'\mathbb{R}',
      r'\hat{x}',
      r'\vec{v}',
      r'\mathrm{a}',
      r'\operatorname{foo}',
      r'\underbrace{a}',
      r'\not=',
      r'{a\atop b}',
      r'\mathop{a}',
      r'\mathop{a}\limits',
    ];
    const scripts = <String>[r'^n', r'_i', r'^n_i', r'_i^n'];
    const tails = <String>['', ' x'];
    const heads = <String>['', 'a+'];

    for (final base in bases) {
      for (final script in scripts) {
        for (final tail in tails) {
          for (final head in heads) {
            final source = '$head$base$script$tail';
            test('corpus: $source', () {
              _checkRoundTrip(source);
            });
          }
        }
      }
    }
  });
}
