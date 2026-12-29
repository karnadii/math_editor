/// Plain calculator text on the clipboard keeps its meaning.
library;

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// Pastes [text] as the controller does.
String _paste(String text) =>
    MathPasteNormalizer.looksLikeCalculatorPayload(text)
    ? MathPasteNormalizer.normalize(text).expressions.single
    : MathPasteNormalizer.canonicalizePastedParens(text);

/// What [latex] exports as, or the error codes.
String _meaning(String latex) {
  final result = MathExportConverter().convertDocument(
    LatexCodec.decode(latex),
  );
  final node = result.node;
  return node == null
      ? result.errors.map((error) => error.code.name).join(',')
      : jsonEncode(MathExportJson.toJson(node));
}

void main() {
  group('pasted text means the same as the LaTeX beside it', () {
    const same = <String, Map<String, String>>{
      'a signed exponent': <String, String>{
        'x^-1': 'x^{-1}',
        'x^−1': 'x^{-1}',
        'x^+2': 'x^{2}',
        '10^-3': '10^{-3}',
        'x^-0.5': 'x^{-0.5}',
        '2^-n': '2^{-n}',
        'x^-2y': 'x^{-2}y',
        'x^-1/2': r'x^{-1}/2',
        '1/x^-1': '1/x^{-1}',
        'x^-(n+1)': r'x^{-(n+1)}',
        'f(x)=x^-2+1': r'f\left(x\right)=x^{-2}+1',
        r'sin^-1(x)': r'\arcsin(x)',
        r'cos^-1 0.5': r'\arccos 0.5',
        'a_-1': 'a_{-1}',
      },
      'a power of a power': <String, String>{
        '2^3^2': '2^{3^2}',
        'e^-x^2': 'e^{-x^2}',
        'y=e^-x^2/2': 'y=e^{-x^2}/2',
        'x^2^-1': 'x^{2^{-1}}',
        'x^(a+b)^2': 'x^{(a+b)^2}',
        'x_1^2': 'x_1^2',
      },
      'a name in an exponent': <String, String>{
        'e^pi': r'e^{\pi}',
        'e^-pi': r'e^{-\pi}',
        '2^sqrt(4)': r'2^{\sqrt{4}}',
        'e^sin(x)': r'e^{\sin(x)}',
        'e^-sin(x)': r'e^{-\sin(x)}',
        'e^abs(x)': r'e^{|x|}',
        '2^pi(x)': r'2^{\pi}(x)',
      },
      'a relation of two characters': <String, String>{
        'x>=1': r'x\ge 1',
        'x<=1': r'x\le 1',
        '|x|>=2': r'|x|\ge 2',
        '0<=x<=1': r'0\le x\le 1',
        'x->0': r'x\to 0',
      },
      'a function': <String, String>{
        'log10(5)': r'\log_{10}(5)',
        'log2(8)': r'\log_2(8)',
        '2^log2(8)': r'2^{\log_2(8)}',
        'abs(x-1)^2': r'|x-1|^2',
        'floor(x)': r'\operatorname{floor}(x)',
        'ceil(x)': r'\operatorname{ceil}(x)',
        'round(2.5)': r'\operatorname{round}(2.5)',
        'mod(5,2)': r'\operatorname{mod}(5,2)',
        'asin(1)': r'\arcsin(1)',
        'acosh(2)': r'\operatorname{arccosh}(2)',
      },
      'a fraction in one character': <String, String>{
        '½': r'\frac{1}{2}',
        'x+¾': r'x+\frac{3}{4}',
        'x^½': r'x^{\frac{1}{2}}',
        '3½': r'3\frac{1}{2}',
        '3 ½': r'3\frac{1}{2}',
      },
      'a mixed number': <String, String>{
        '3 1/2': r'3\frac{1}{2}',
        '-3 1/2': r'-3\frac{1}{2}',
        '3  1 / 2': r'3\frac{1}{2}',
        '3\u00a01/2': r'3\frac{1}{2}',
        '12 3/16': r'12\frac{3}{16}',
        '1 1/2 + 2 1/4': r'1\frac{1}{2}+2\frac{1}{4}',
        'y = 1 1/2x': r'y=1\frac{1}{2}x',
        '(3 1/2)^2': r'(3\frac{1}{2})^2',
        '(1, 2 1/2)': r'(1,2\frac{1}{2})',
        '3 1/2/7': r'3\frac{1}{2}/7',
        '7/3 1/2': r'7/3\frac{1}{2}',
        '1 000 1/2': r'1000\frac{1}{2}',
      },
      'no mixed number': <String, String>{
        '1 500/2000': '1500/2000',
        '12 500 / 1000': '12500/1000',
        '3 5/2': '35/2',
        '3-1/2': '3-1/2',
        '3*1/2': r'3\cdot 1/2',
        'x 1/2': 'x1/2',
        '2.5 1/2': '2.51/2',
        '3 1/2^2': '31/2^2',
        '3 1/2!': '31/2!',
        '3 1/2.5': '31/2.5',
      },
    };
    for (final MapEntry(key: group, value: cases) in same.entries) {
      for (final MapEntry(key: text, value: latex) in cases.entries) {
        test('$group: $text', () {
          final expected = _meaning(latex);
          check(expected).startsWith('[');
          check(_meaning(_paste(text)), because: _paste(text)).equals(expected);
        });
      }
    }
  });

  test('a percent sign does not swallow the rest', () {
    for (final (text, latex) in <(String, String)>[
      ('50%', r'50\%'),
      ('5%2', r'5\%2'),
      ('20% of 50', r'20\%of50'),
      ('x% + 1', r'x\%+1'),
    ]) {
      check(
        LatexCodec.encode(LatexCodec.decode(_paste(text))),
        because: text,
      ).equals(latex);
    }
  });

  test('a factorial before an equals sign is still one', () {
    for (final text in <String>['3!=6', 'n!=1']) {
      check(_paste(text)).equals(text);
      check(_meaning(_paste(text))).startsWith('["Equal",["Factorial"');
    }
  });

  test('text without a reading of its own is left alone', () {
    for (final text in <String>[
      'x+1',
      '2x-3=0',
      'a>b',
      'x!',
      '1/2',
      'asin',
      '3 5/2',
      '1 500/2000',
    ]) {
      check(MathPasteNormalizer.looksLikeCalculatorPayload(text)).isFalse;
      check(
        MathPasteNormalizer.normalize(text).expressions.single,
        because: text,
      ).equals(text);
    }
  });

  group('special spaces and invisible characters', () {
    test('mean no more than a plain space', () {
      for (final code in <int>[
        0x00a0, 0x2002, 0x2009, 0x200a, 0x200b, 0x200e, 0x200f, 0x202a, //
        0x202c, 0x202d, 0x202f, 0x205f, 0x2060, 0x2066, 0x2069, 0x3000, 0xfeff,
      ]) {
        final space = String.fromCharCode(code);
        for (final (text, latex) in <(String, String)>[
          ('x$space+${space}1', 'x+1'),
          ('${space}x=2$space', 'x=2'),
          ('sin${space}x', r'\sin x'),
          ('2${space}000', '2000'),
          ('\\frac{1}{2}$space+x', r'\frac{1}{2}+x'),
          ('\\alpha${space}x', r'\alpha x'),
        ]) {
          final because = '${code.toRadixString(16)} in $text';
          final expected = _meaning(latex);
          check(expected, because: latex).startsWith('[');
          check(_meaning(_paste(text)), because: because).equals(expected);
        }
      }
    });

    test('the invisible operators of MathML keep their meaning', () {
      for (final (text, latex) in <(String, String)>[
        ('sin\u2061x', r'\sin x'),
        ('sin\u2061(x)', r'\sin(x)'),
        ('a\u2062x+b', 'ax+b'),
        ('2\u2062x', '2x'),
        ('2\u20623', r'2\cdot 3'),
        ('𝟐\u2062𝟑', r'2\cdot 3'),
        ('2\u2062(3)', '2(3)'),
      ]) {
        check(_meaning(_paste(text)), because: text).equals(_meaning(latex));
      }
    });

    test('stay in the words of a text', () {
      check(_paste('x\u00a0\\text{a\u00a0b}')).equals('x \\text{a\u00a0b}');
    });

    test('are recorded, and left alone when repairs are off', () {
      final repaired = MathPasteNormalizer.normalize('x\u00a0+1');
      check(repaired.repairs.single).equals(
        const MathPasteRepair(
          kind: MathPasteRepairKind.unicodeMath,
          before: '\u00a0',
          after: ' ',
        ),
      );
      check(
        MathPasteNormalizer.normalize(
          'x\u00a0+1',
          policy: const MathConstructPolicy(repairPaste: false),
        ).expressions.single,
      ).equals('x\u00a0+1');
    });
  });

  test('LaTeX keeps the TeX rules', () {
    for (final latex in <String>[
      r'\alpha^-1',
      r'\frac{1}{2}x^23',
      r'\sqrt{x}+e^-x',
    ]) {
      check(
        MathPasteNormalizer.normalize(latex).expressions.single,
      ).equals(latex);
    }
  });

  test('an unfinished exponent is not guessed', () {
    for (final text in <String>['x^-', 'x^--1', 'x^(1']) {
      check(
        MathPasteNormalizer.normalize(text).expressions.single,
      ).equals(text);
    }
  });
}
