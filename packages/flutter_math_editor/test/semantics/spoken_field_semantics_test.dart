import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, SlotSegment;

Future<String> _spokenValue(WidgetTester tester, String latex) async {
  final controller = MathEditingController(initialLatex: latex);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          key: const Key('spoken_field'),
          controller: controller,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
  return tester
      .getSemantics(find.byKey(const ValueKey<String>('math-field-semantics')))
      .getSemanticsData()
      .value;
}

Future<String?> _announceAt(
  WidgetTester tester,
  MathEditingController controller,
  String nodeId,
  int slotIndex,
) async {
  controller.selection = MathSelection.collapsed(
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(nodeId, slotIndex)],
      offset: 0,
    ),
  );
  await tester.pump();
  return tester
      .getSemantics(find.byType(RenderMathEditable))
      .getSemanticsData()
      .value;
}

void main() {
  group('rows reach MathField semantics', () {
    final rows = <(String, String)>[
      ('x^2', 'x squared'),
      ('x^3', 'x cubed'),
      ('x^n', 'x to the power n, end power'),
      ('x_i', 'x sub i'),
      (r'\frac{a}{b}', 'a over b'),
      (r'\frac{a+1}{b}', 'fraction, a plus 1, over b, end fraction'),
      (r'\sqrt{x}', 'square root of x, end root'),
      (r'\sqrt[3]{x}', 'cube root of x, end root'),
      (r'\sum_{i=1}^{n}', 'sum from i equals 1 to n of'),
    ];

    for (final row in rows) {
      testWidgets('${row.$1} is spoken "${row.$2}"', (tester) async {
        final handle = tester.ensureSemantics();
        final value = await _spokenValue(tester, row.$1);
        check(value).equals(row.$2);
        handle.dispose();
      });
    }

    testWidgets('an empty document is spoken "empty"', (tester) async {
      final handle = tester.ensureSemantics();
      check(await _spokenValue(tester, '')).equals('empty');
      handle.dispose();
    });

    testWidgets('an empty fraction slot is spoken "empty"', (tester) async {
      final handle = tester.ensureSemantics();
      check(await _spokenValue(tester, r'\frac{}{b}'))
          .equals('fraction, empty, over b, end fraction');
      handle.dispose();
    });
  });

  group('caret announcements reach MathField semantics', () {
    testWidgets('in numerator, in denominator and in exponent', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(
              controller: controller,
              keyboardType: MathKeyboardType.system,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(RenderMathEditable));
      await tester.pump();
      final fraction = controller.document.root.children.single;
      check(await _announceAt(tester, controller, fraction.id, 0))
          .equals('in numerator, start of container');
      check(await _announceAt(tester, controller, fraction.id, 1))
          .equals('in denominator, start of container');

      final scriptController = MathEditingController(initialLatex: 'x^2');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(
              controller: scriptController,
              keyboardType: MathKeyboardType.system,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(RenderMathEditable));
      await tester.pump();
      final script = scriptController.document.root.children.last;
      check(await _announceAt(tester, scriptController, script.id, 0))
          .equals('in exponent, start of container');
      handle.dispose();
    });
  });

  group('sweep fidelity cases reach MathField semantics', () {
    testWidgets('multi-digit numbers stay one number', (tester) async {
      final handle = tester.ensureSemantics();
      check(await _spokenValue(tester, '12')).equals('12');
      handle.dispose();
    });

    testWidgets('x_i^2 does not repeat the base', (tester) async {
      final handle = tester.ensureSemantics();
      check(await _spokenValue(tester, r'x_i^2')).equals('x sub i, squared');
      handle.dispose();
    });

    testWidgets('delimiters and absolute value are spoken', (tester) async {
      final handle = tester.ensureSemantics();
      check(await _spokenValue(tester, '|x|'))
          .equals('absolute value of x, end absolute value');
      check(await _spokenValue(tester, '2(a+b)'))
          .equals('2 open parenthesis a plus b close parenthesis');
      handle.dispose();
    });

    testWidgets(r'\infty and \leq use their names', (tester) async {
      final handle = tester.ensureSemantics();
      check(await _spokenValue(tester, r'\infty')).equals('infinity');
      check(await _spokenValue(tester, r'x \leq y'))
          .equals('x less than or equal to y');
      handle.dispose();
    });

    testWidgets('an empty lower limit is not spoken', (tester) async {
      final handle = tester.ensureSemantics();
      final value = await _spokenValue(tester, r'\sum^n');
      check(value.contains('to n of')).isTrue;
      check(value.contains('from  to')).isFalse;
      handle.dispose();
    });

    testWidgets('matrices are announced as matrices', (tester) async {
      final handle = tester.ensureSemantics();
      final value = await _spokenValue(
        tester,
        r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      check(value.startsWith('pmatrix,')).isFalse;
      check(value.startsWith('matrix,')).isTrue;
      handle.dispose();
    });
  });
}
