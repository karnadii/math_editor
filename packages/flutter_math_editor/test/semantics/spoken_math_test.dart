import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

/// Verbalizes [latex] with the default English strings.
String speak(String latex) =>
    const SpokenMath().verbalize(LatexCodec.decode(latex));

/// The first child of type [T] in the document's root slot.
T firstNode<T extends MathNode>(MathDocument document) =>
    document.root.children.whereType<T>().first;

/// A caret at the start of slot [slotIndex] on the node [nodeId].
MathPosition inSlot(MathDocument document, String nodeId, int slotIndex) =>
    MathPosition(slotPath: [SlotSegment(nodeId, slotIndex)], offset: 0);

Widget _field(
  MathEditingController controller, {
  SpokenMathConfig? spokenMath,
}) => MaterialApp(
  home: Scaffold(
    body: MathField(
      key: const Key('field'),
      controller: controller,
      spokenMath: spokenMath,
    ),
  ),
);

final class _CustomStrings extends SpokenMathStrings {
  const _CustomStrings();

  @override
  String get empty => 'vide';

  @override
  String simpleFraction(String numerator, String denominator) =>
      '$numerator sur $denominator';

  @override
  String get inNumerator => 'dans le numerateur';
}

final class _A11yStrings extends SpokenMathStrings {
  const _A11yStrings();

  @override
  String absoluteValue(String body) => 'ABS $body END';
}

void main() {
  group('spoken math table', () {
    test('x^2 is "x squared"', () {
      check(speak('x^2')).equals('x squared');
    });

    test('x^3 is "x cubed"', () {
      check(speak('x^3')).equals('x cubed');
    });

    test('x^n is "x to the power n, end power"', () {
      check(speak('x^n')).equals('x to the power n, end power');
    });

    test(r'90^{\circ} is "90 degrees"', () {
      check(speak(r'90^{\circ}')).equals('90 degrees');
    });

    test('x_i is "x sub i"', () {
      check(speak('x_i')).equals('x sub i');
    });

    test(r'\frac{a}{b} is "a over b"', () {
      check(speak(r'\frac{a}{b}')).equals('a over b');
    });

    test(r'\frac{a+1}{b} is "fraction, a plus 1, over b, end fraction"', () {
      check(speak(r'\frac{a+1}{b}'))
          .equals('fraction, a plus 1, over b, end fraction');
    });

    test(r'\sqrt{x} is "square root of x, end root"', () {
      check(speak(r'\sqrt{x}')).equals('square root of x, end root');
    });

    test(r'\sqrt[3]{x} is "cube root of x, end root"', () {
      check(speak(r'\sqrt[3]{x}')).equals('cube root of x, end root');
    });

    test(r'\sum_{i=1}^{n} is "sum from i equals 1 to n of"', () {
      check(speak(r'\sum_{i=1}^{n}')).equals('sum from i equals 1 to n of');
    });

    test('empty slot is "empty"', () {
      check(const SpokenMath().verbalize(const MathDocument())).equals('empty');
      check(speak(r'\frac{}{b}'))
          .equals('fraction, empty, over b, end fraction');
    });
  });

  group('caret announcements', () {
    const spoken = SpokenMath();

    test('root has no announcement', () {
      final document = LatexCodec.decode(r'\frac{a}{b}');
      check(spoken.caretAnnouncement(document, MathPosition(offset: 0))).isNull;
    });

    test('fraction numerator announces "in numerator"', () {
      final document = LatexCodec.decode(r'\frac{a}{b}');
      final fraction = firstNode<FractionNode>(document);
      check(
        spoken.caretAnnouncement(document, inSlot(document, fraction.id, 0)),
      ).equals('in numerator, start of container');
    });

    test('fraction denominator announces "in denominator"', () {
      final document = LatexCodec.decode(r'\frac{a}{b}');
      final fraction = firstNode<FractionNode>(document);
      check(
        spoken.caretAnnouncement(document, inSlot(document, fraction.id, 1)),
      ).equals('in denominator, start of container');
    });

    test('superscript announces "in exponent"', () {
      final document = LatexCodec.decode('x^2');
      final script = firstNode<ScriptNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(document, script.id, 0)))
          .equals('in exponent, start of container');
    });

    test('subscript announces "in subscript"', () {
      final document = LatexCodec.decode('x_i');
      final script = firstNode<ScriptNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(document, script.id, 0)))
          .equals('in subscript, start of container');
    });

    test('upper limit announces "in upper limit"', () {
      final document = LatexCodec.decode(r'\sum_{i=1}^{n}');
      final bigOp = firstNode<BigOpNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(document, bigOp.id, 1)))
          .equals('in upper limit, start of container');
    });

    test('lower limit announces "in lower limit"', () {
      final document = LatexCodec.decode(r'\sum_{i=1}^{n}');
      final bigOp = firstNode<BigOpNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(document, bigOp.id, 0)))
          .equals('in lower limit, start of container');
    });

    test('matrix cell announces "in matrix cell"', () {
      final document = LatexCodec.decode(
        r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      final matrix = firstNode<MatrixNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(document, matrix.id, 0)))
          .equals('in matrix cell, start of container');
      check(spoken.caretAnnouncement(document, inSlot(document, matrix.id, 3)))
          .equals('in matrix cell, start of container');
    });

    test('radicand announces "in radicand"', () {
      final document = LatexCodec.decode(r'\sqrt{x}');
      final radical = firstNode<RadicalNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(document, radical.id, 0)))
          .equals('in radicand, start of container');
    });

    test('root index announces "in root index"', () {
      final document = LatexCodec.decode(r'\sqrt[3]{x}');
      final radical = firstNode<RadicalNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(document, radical.id, 0)))
          .equals('in root index, start of container');
      check(spoken.caretAnnouncement(document, inSlot(document, radical.id, 1)))
          .equals('in radicand, start of container');
    });

    test('other node slots announce their container', () {
      final delimiter = LatexCodec.decode(r'\left(a\right)');
      final left = firstNode<DelimiterNode>(delimiter);
      check(spoken.caretAnnouncement(delimiter, inSlot(delimiter, left.id, 0)))
          .equals('in delimiter, start of container');

      final text = LatexCodec.decode(r'\text{hi}');
      final textNode = firstNode<TextNode>(text);
      check(spoken.caretAnnouncement(text, inSlot(text, textNode.id, 0)))
          .equals('in text, start of container');
    });

    test('a stale position has no announcement', () {
      final document = LatexCodec.decode('x');
      check(
        spoken.caretAnnouncement(
          document,
          MathPosition(slotPath: const [SlotSegment('missing', 0)], offset: 0),
        ),
      ).isNull;
    });
  });

  test('strings can be overridden through SpokenMathStrings', () {
    const verbalizer = SpokenMath(strings: _CustomStrings());
    final fraction = LatexCodec.decode(r'\frac{a}{b}');
    check(verbalizer.verbalize(fraction)).equals('a sur b');
    check(verbalizer.verbalize(const MathDocument())).equals('vide');
    final node = firstNode<FractionNode>(fraction);
    check(verbalizer.caretAnnouncement(fraction, inSlot(fraction, node.id, 0)))
        .equals('dans le numerateur, start of container');
  });

  testWidgets('MathField exposes the spoken label via Semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await tester.pumpWidget(_field(controller));

    final data = tester.getSemantics(find.byType(RenderMathEditable));
    check(data.label).equals('a over b');
    handle.dispose();
  });

  testWidgets(
    'caret announcement is exposed when the caret moves into a slot',
    (tester) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      await tester.pumpWidget(_field(controller));
      await tester.tap(find.byType(RenderMathEditable));
      await tester.pump();

      final fraction = firstNode<FractionNode>(controller.document);
      controller.selection = MathSelection.collapsed(
        inSlot(controller.document, fraction.id, 0),
      );
      await tester.pump();

      final data = tester.getSemantics(find.byType(RenderMathEditable));
      check(data.label).equals('a over b');
      check(data.value).equals('in numerator, start of container');
      handle.dispose();
    },
  );

  testWidgets('a custom string override reaches the Semantics node', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await tester.pumpWidget(
      _field(
        controller,
        spokenMath: const SpokenMathConfig(strings: _CustomStrings()),
      ),
    );

    final data = tester.getSemantics(find.byType(RenderMathEditable));
    check(data.label).equals('a sur b');
    handle.dispose();
  });

  group('spoken math fidelity', () {
    const spoken = SpokenMath();

    test('multi-digit numbers are spoken as one number', () {
      check(spoken.verbalize(mathDocumentFromLatex('12'))).equals('12');
    });

    test('combined scripts do not repeat the base', () {
      final text = spoken.verbalize(mathDocumentFromLatex(r'x_i^2'));
      check(text.contains('x sub i')).isTrue;
      check(text.contains('x x')).isFalse;
    });

    test('delimiters are spoken', () {
      final absolute = spoken.verbalize(mathDocumentFromLatex('|x|'));
      check(absolute.contains('absolute value of x')).isTrue;
      final parens = spoken.verbalize(mathDocumentFromLatex('2(a+b)'));
      check(parens.contains('open parenthesis')).isTrue;
    });

    test('symbol names and empty big-op limits are spoken', () {
      check(spoken.verbalize(mathDocumentFromLatex(r'\infty')))
          .equals('infinity');
      check(spoken.verbalize(mathDocumentFromLatex(r'x \leq y')))
          .equals('x less than or equal to y');
      final sum = spoken.verbalize(mathDocumentFromLatex(r'\sum^n'));
      check(sum.contains('to n of')).isTrue;
      check(sum.contains('from  to')).isFalse;
    });

    test('matrices are announced as matrices', () {
      final text = spoken.verbalize(
        mathDocumentFromLatex(r'\begin{pmatrix}a&b\\c&d\end{pmatrix}'),
      );
      check(text.startsWith('pmatrix,')).isFalse;
    });

    test('new strings are overridable', () {
      const custom = SpokenMath(strings: _A11yStrings());
      check(custom.verbalize(mathDocumentFromLatex('|x|'))).equals('ABS x END');
    });
  });
}
