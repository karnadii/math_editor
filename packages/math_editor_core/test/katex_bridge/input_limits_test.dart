/// Oversized/over-nested decode and paste input is bounded by an
/// iterative preflight with recoverable diagnostics, while legitimate
/// large documents keep working.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

LatexDecodeException _decodeError(String latex) {
  try {
    LatexCodec.decode(latex);
  } on LatexDecodeException catch (error) {
    return error;
  }
  fail('expected LatexCodec.decode to reject the input');
}

void main() {
  group('LatexCodec input limits', () {
    test('length past the limit throws a limit diagnostic before parsing', () {
      final source = 'x' * (LatexCodec.maxInputLength + 1);
      final error = _decodeError(source);
      check(error.isInputLimit).isTrue;
      check(error.limitDiagnostic!.kind).equals(InputLimitKind.tooLong);
      check(error.limitDiagnostic!.limit).equals(LatexCodec.maxInputLength);
      check(error.limitDiagnostic!.actual).equals(source.length);
      // A length rejection has no single offending token.
      check(error.limitDiagnostic!.offset == null).isTrue;
      check(error.message).contains('too large');
    });

    test('nesting past the limit throws with the offending offset', () {
      final source =
          '${'{' * (LatexCodec.maxNestingDepth + 1)}x${'}' * (LatexCodec.maxNestingDepth + 1)}';
      final error = _decodeError(source);
      check(error.isInputLimit).isTrue;
      check(error.limitDiagnostic!.kind).equals(InputLimitKind.tooDeep);
      check(error.limitDiagnostic!.limit).equals(LatexCodec.maxNestingDepth);
      check(
        error.limitDiagnostic!.actual,
      ).equals(LatexCodec.maxNestingDepth + 1);
      check(error.limitDiagnostic!.offset).equals(LatexCodec.maxNestingDepth);
      check(error.offset).equals(LatexCodec.maxNestingDepth);
    });

    test('nested environments count toward the depth bound', () {
      final source = r'\begin{matrix}' * (LatexCodec.maxNestingDepth + 1);
      final diagnostic = LatexCodec.checkInputLimits(source);
      check(diagnostic == null).isFalse;
      check(diagnostic!.kind).equals(InputLimitKind.tooDeep);
      check(diagnostic.actual > diagnostic.limit).isTrue;
    });

    test('the boundary itself is accepted by the preflight', () {
      final atLimit =
          '${'{' * LatexCodec.maxNestingDepth}x${'}' * LatexCodec.maxNestingDepth}';
      check(LatexCodec.checkInputLimits(atLimit) == null).isTrue;
      check(
        LatexCodec.checkInputLimits('x' * LatexCodec.maxInputLength) == null,
      ).isTrue;
    });

    test('escaped braces and comment contents never nest', () {
      check(LatexCodec.checkInputLimits(r'\{' * 600) == null).isTrue;
      final commented = '%${'{' * 600}\nx';
      check(LatexCodec.checkInputLimits(commented) == null).isTrue;
      final escapedPercent = '\\%${'{' * 600}';
      final diagnostic = LatexCodec.checkInputLimits(escapedPercent);
      check(diagnostic == null).isFalse;
      check(diagnostic!.kind).equals(InputLimitKind.tooDeep);
    });

    test('a legitimate large flat document still decodes', () {
      final source = 'x' * 5000;
      final document = LatexCodec.decode(source);
      check(document.root.children.length).equals(5000);
      check(LatexCodec.encode(document)).equals(source);
    });

    test('custom bounds override the codec defaults', () {
      final diagnostic = LatexCodec.checkInputLimits('x' * 11, maxLength: 10);
      check(diagnostic == null).isFalse;
      check(diagnostic!.kind).equals(InputLimitKind.tooLong);
      check(diagnostic.limit).equals(10);
      check(diagnostic.actual).equals(11);
    });
  });

  test('plain percent, padding and unbraced commands cannot hide nesting', () {
    check(
      MathPasteNormalizer.checkLimits('50%${'(' * 129}')?.kind,
    ).equals(InputLimitKind.tooDeep);
    check(MathPasteNormalizer.normalize('${' ' * 100000}x').wasRejected).isTrue;
    check(
      LatexCodec.checkInputLimits(r'\sqrt ' * 513)?.kind,
    ).equals(InputLimitKind.tooDeep);
    check(
      LatexCodec.checkInputLimits('{)' * 513)?.kind,
    ).equals(InputLimitKind.tooDeep);
  });

  group('paste input limits', () {
    test('checkLimits reports both bounds without converting', () {
      check(MathPasteNormalizer.checkLimits('x+1') == null).isTrue;
      final tooLong = MathPasteNormalizer.checkLimits(
        'x' * (MathPasteNormalizer.maxPasteLength + 1),
      );
      check(tooLong == null).isFalse;
      check(tooLong!.kind).equals(InputLimitKind.tooLong);
      check(tooLong.limit).equals(MathPasteNormalizer.maxPasteLength);

      final deep = MathPasteNormalizer.checkLimits(
        '(' * (MathPasteNormalizer.maxPasteNestingDepth + 1),
      );
      check(deep == null).isFalse;
      check(deep!.kind).equals(InputLimitKind.tooDeep);
      check(deep.limit).equals(MathPasteNormalizer.maxPasteNestingDepth);
    });

    test('normalize rejects an oversized payload with no expressions', () {
      final source = 'x' * (MathPasteNormalizer.maxPasteLength + 1);
      final document = MathPasteNormalizer.normalize(source);
      check(document.wasRejected).isTrue;
      check(document.expressions).isEmpty;
      check(document.diagnostic!.kind).equals(InputLimitKind.tooLong);
      check(document.diagnostic!.actual).equals(source.length);
      check(document.diagnostic!.message).contains('too large');
    });

    test('normalize rejects a deeply nested payload', () {
      final depth = MathPasteNormalizer.maxPasteNestingDepth + 1;
      final source = '${'(' * depth}x${')' * depth}';
      final document = MathPasteNormalizer.normalize(source);
      check(document.wasRejected).isTrue;
      check(document.expressions).isEmpty;
      check(document.diagnostic!.kind).equals(InputLimitKind.tooDeep);
    });

    test('legitimate large and moderately nested pastes still convert', () {
      final flat = 'x+' * 25000;
      final flatDocument = MathPasteNormalizer.normalize(flat);
      check(flatDocument.wasRejected).isFalse;
      check(flatDocument.expressions.length).equals(1);
      check(flatDocument.expressions.single.startsWith('x+x+')).isTrue;

      final nested = '${'{' * 100}x${'}' * 100}';
      final nestedDocument = MathPasteNormalizer.normalize(nested);
      check(nestedDocument.wasRejected).isFalse;
      check(nestedDocument.expressions.length).equals(1);
    });

    test('an oversized GeoGebra payload is rejected before decoding', () {
      final payload =
          '<expression exp="'
          '${'x' * (MathPasteNormalizer.maxPasteLength + 1)}"/>';
      final document = MathPasteNormalizer.fromGeoGebraClipboard(payload);
      check(document.wasRejected).isTrue;
      check(document.source).equals(MathPasteSource.geogebraXml);
      check(document.expressions).isEmpty;
      check(document.diagnostic!.kind).equals(InputLimitKind.tooLong);
    });

    test('a decoded GeoGebra row over the depth bound is rejected', () {
      final depth = MathPasteNormalizer.maxPasteNestingDepth + 1;
      final payload = '<expression exp="${'{' * depth}x${'}' * depth}"/>';
      final document = MathPasteNormalizer.fromGeoGebraClipboard(payload);
      check(document.wasRejected).isTrue;
      check(document.source).equals(MathPasteSource.geogebraXml);
      check(document.expressions).isEmpty;
      check(document.diagnostic!.kind).equals(InputLimitKind.tooDeep);
    });

    test('repair keeps an over-limit expression untouched', () {
      final deep = '{' * (MathPasteNormalizer.maxPasteNestingDepth + 1);
      final document = MathPasteRepair.apply(
        MathPasteDocument(
          source: MathPasteSource.latex,
          expressions: <String>[deep],
        ),
      );
      check(document.wasRejected).isTrue;
      check(document.diagnostic!.kind).equals(InputLimitKind.tooDeep);
      // The pure stage records why; it does not destroy the input.
      check(document.expressions).deepEquals(<String>[deep]);
      check(document.wasRepaired).isFalse;
    });

    test('oversized payloads route through the normalizer path', () {
      final source = 'x' * (MathPasteNormalizer.maxPasteLength + 1);
      check(MathPasteNormalizer.looksLikeCalculatorPayload(source)).isTrue;
    });
  });
}
