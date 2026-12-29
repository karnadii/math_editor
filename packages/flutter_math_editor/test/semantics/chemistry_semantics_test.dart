/// Spoken semantics for source-atomic chemistry formulas and reactions.
library;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show
        ChemistryNode,
        LatexCodec,
        MathPosition,
        ScriptNode,
        SymbolNode,
        TextNode;

const _reaction = r'\ce{2H2 + O2 -> 2H2O}';

String _speak(String latex) =>
    const SpokenMath().verbalize(LatexCodec.decode(latex));

Future<void> _doubleTapChemistry(
  WidgetTester tester,
  ChemistryNode chemistry,
) async {
  final box = tester.renderObject<RenderMathEditableBox>(
    find.byType(RenderMathEditable),
  );
  final hit = box.hitMap.hitBoxes.firstWhere(
    (candidate) =>
        candidate.ref.nodeId == chemistry.id && !candidate.ref.isRoot,
  );
  final point = box.localToGlobal(hit.rect.center);
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

void main() {
  test('water speaks element symbols and subscripts without source syntax', () {
    check(_speak(r'\ce{H2O}')).equals('H 2 O');
  });

  test('a reaction speaks coefficients, plus and yields', () {
    check(_speak(_reaction)).equals('2 H 2 plus O 2 yields 2 H 2 O');
  });

  test('adjacent chemistry commands keep a later script structured', () {
    const source = r'\ce{H2O}\ce{O2}^2';
    final document = LatexCodec.decode(source);
    check(document.root.children.length).equals(3);
    check(document.root.children[0]).isA<ChemistryNode>();
    check(document.root.children[1]).isA<ChemistryNode>();
    check(document.root.children[2]).isA<ScriptNode>();
    final spoken = _speak(source);
    check(spoken).equals('H 2 O O 2 squared');
    check(spoken.contains('^')).isFalse;
  });

  test('whitespace before an external chemistry script stays structured', () {
    const source = r'\ce{H2O} ^2';
    final document = LatexCodec.decode(source);
    check(document.root.children.length).equals(2);
    check(document.root.children[0]).isA<ChemistryNode>();
    check(document.root.children[1]).isA<ScriptNode>();
    check(_speak(source)).equals('H 2 O squared');
  });

  test('prime scripts on chemistry stay structured and spoken', () {
    const source = r"\ce{H2O}'";
    final document = LatexCodec.decode(source);
    check(document.root.children.length).equals(2);
    check(document.root.children[0]).isA<ChemistryNode>();
    check(document.root.children[1]).isA<ScriptNode>();
    final spoken = _speak(source);
    check(spoken.contains(r'\ce')).isFalse;
    check(spoken.contains('prime')).isTrue;
  });

  test('inter-argument comment text is never spoken', () {
    check(_speak('\\ce %{IGNORED(}\n{H2O}')).equals('H 2 O');
    check(_speak('\\ce %{IGNORED 123 + H2O}\n{H2O}')).equals('H 2 O');
  });

  for (final entry in <(String, String)>[
    (r"\ce{H2O}'^2", 'H 2 O prime, squared'),
    (r"\ce{H2O}''^2", 'H 2 O prime prime, squared'),
    (r"\ce{H2O}'''^2", 'H 2 O prime prime prime, squared'),
    (
      r"\ce{2H2 + O2 -> 2H2O}''^2",
      '2 H 2 plus O 2 yields 2 H 2 O prime prime, squared',
    ),
    (
      r"\ce{H2O}'^2\ce{O2}''^2\ce{NaCl}'''^2",
      'H 2 O prime, squared O 2 prime prime, squared '
          'Na Cl prime prime prime, squared',
    ),
  ]) {
    test('mixed prime/superscript speech: ${entry.$1}', () {
      final document = LatexCodec.decode(entry.$1);
      check(document.root.children.whereType<ChemistryNode>()).isNotEmpty;
      check(document.root.children.whereType<ScriptNode>()).isNotEmpty;
      check(_speak(entry.$1)).equals(entry.$2);
    });
  }

  group('leading-prime remainder speech', () {
    for (final entry in <(String, String)>[
      (r'x^{\prime\alpha}', 'x prime, to the power alpha, end power'),
      (r"x'^{\alpha}", 'x prime, to the power alpha, end power'),
      (r'x^{\prime{2}}', 'x prime, squared'),
      (r"x'^{2}", 'x prime, squared'),
      (r'x^{\prime\frac{1}{2}}', 'x prime, to the power 1 over 2, end power'),
      (r'x^{\prime x_i}', 'x prime, to the power x sub i, end power'),
      (r'x^{\prime\text{hi}}', 'x prime, to the power hi, end power'),
      (
        r'\ce{H2O}^{\prime\alpha}',
        'H 2 O prime, to the power alpha, end power',
      ),
      (r"\ce{H2O}'^{\alpha}", 'H 2 O prime, to the power alpha, end power'),
      (r'\ce{H2O}^{\prime{2}}', 'H 2 O prime, squared'),
      (r"\ce{H2O}'^{2}", 'H 2 O prime, squared'),
      (
        r'\ce{H2O}^{\prime\frac{1}{2}}',
        'H 2 O prime, to the power 1 over 2, end power',
      ),
      (
        r'\ce{H2O}_i^{\prime\frac{1}{2}}',
        'H 2 O sub i, prime, to the power 1 over 2, end power',
      ),
    ]) {
      test('structured speech: ${entry.$1}', () {
        final spoken = _speak(entry.$1);
        check(spoken).equals(entry.$2);
        for (final raw in <String>[r'\ce', r'\prime', '^', '{', '}']) {
          check(spoken.contains(raw), because: entry.$1).isFalse;
        }
      });
    }
  });

  group('subscript-before-prime speech', () {
    for (final entry in <(String, String)>[
      (r"x_i'", 'x sub i, prime'),
      (r"x_i'^2", 'x sub i, prime, squared'),
      (r"\ce{H2O}_i'", 'H 2 O sub i, prime'),
      (r"\ce{H2O}_i'^2", 'H 2 O sub i, prime, squared'),
      (
        r"\ce{2H2 + O2 -> 2H2O}_i'",
        '2 H 2 plus O 2 yields 2 H 2 O sub i, prime',
      ),
      (
        r"\ce{2H2 + O2 -> 2H2O}_i'^2",
        '2 H 2 plus O 2 yields 2 H 2 O sub i, prime, squared',
      ),
    ]) {
      test('structured speech: ${entry.$1}', () {
        final spoken = _speak(entry.$1);
        check(spoken).equals(entry.$2);
        for (final raw in <String>[r'\ce', r'\prime', '^', '_', '{', '}']) {
          check(spoken.contains(raw), because: entry.$1).isFalse;
        }
      });
    }
  });

  group('mixed-prime geometry speech', () {
    for (final remainder in <String>[
      r'\sin x',
      r'\sum_{i=1}^n',
      r'\left(x_i\right)',
      r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
    ]) {
      test('explicit and shorthand remain equivalent: $remainder', () {
        final explicit = _speak('x^{\\prime$remainder}');
        final shorthand = _speak("x'^{$remainder}");
        check(shorthand).equals(explicit);
        for (final raw in <String>[r'\prime', '^', '{', '}']) {
          check(explicit.contains(raw), because: remainder).isFalse;
          check(shorthand.contains(raw), because: remainder).isFalse;
        }
      });
    }
  });

  test('mixed math and scripted chemistry never degrade to raw speech', () {
    const source = r'x_i^2+\ce{H2O2}_n';
    final document = LatexCodec.decode(source);
    check(document.root.children.length).equals(5);
    check(document.root.children[0]).isA<SymbolNode>();
    check(document.root.children[1]).isA<ScriptNode>();
    check(document.root.children[2]).isA<SymbolNode>();
    check(document.root.children[3]).isA<ChemistryNode>();
    check(document.root.children[4]).isA<ScriptNode>();
    final spoken = _speak(source);
    check(spoken.contains(r'\ce')).isFalse;
    check(spoken.contains('H 2 O')).isTrue;
    check(spoken.contains('sub n')).isTrue;
  });

  test('an iron charge speaks its magnitude and sign', () {
    check(_speak(r'\ce{Fe^{3+}}')).equals('Fe 3 plus');
  });

  test('common charge forms are deterministic', () {
    check(_speak(r'\ce{H^+}')).equals('H plus');
    check(_speak(r'\ce{SO4^{2-}}')).equals('S O 4 2 minus');
    check(_speak(r'\ce{H^{+2}}')).equals('H 2 plus');
    check(_speak(r'\ce{Fe^{1+}(aq)}')).equals('Fe plus aqueous');
  });

  test('physical states use names rather than abbreviations', () {
    check(_speak(r'\ce{NaCl(s)}')).equals('Na Cl solid');
    check(_speak(r'\ce{H2O(l)}')).equals('H 2 O liquid');
    check(_speak(r'\ce{CO2(g)}')).equals('C O 2 gas');
    check(_speak(r'\ce{OH^-(aq)}')).equals('O H minus aqueous');
  });

  test('all supported reaction arrow spellings have stable phrases', () {
    const cases = <(String, String)>[
      ('->', 'yields'),
      ('→', 'yields'),
      (r'\rightarrow', 'yields'),
      ('<->', 'reversibly yields'),
      ('↔', 'reversibly yields'),
      (r'\leftrightarrow', 'reversibly yields'),
      ('<=>', 'is in equilibrium with'),
      ('⇌', 'is in equilibrium with'),
      (r'\rightleftharpoons', 'is in equilibrium with'),
    ];
    for (final (arrow, phrase) in cases) {
      check(_speak('\\ce{H2O $arrow H2O}')).equals('H 2 O $phrase H 2 O');
    }
  });

  test('bonds, hydrate dots and parenthesized groups are spoken', () {
    check(_speak(r'\ce{H-O-H}')).equals('H single bond O single bond H');
    check(_speak(r'\ce{O=C=O}')).equals('O double bond C double bond O');
    check(_speak(r'\ce{C#N}')).equals('C triple bond N');
    check(_speak(r'\ce{H:O}')).equals('H dative bond O');
    check(_speak(r'\ce{CuSO4.5H2O}')).equals('Cu S O 4 hydrate 5 H 2 O');
    check(_speak(r'\ce{Ca(OH)2}'))
        .equals('Ca open parenthesis O H close parenthesis 2');
    check(_speak(r'\ce{((CH3)2CH)2O}')).equals(
      'open parenthesis open parenthesis C H 3 close parenthesis 2 C H '
      'close parenthesis 2 O',
    );
  });

  test('chemistry speech never exposes the command or charge braces', () {
    for (final latex in <String>[
      r'\ce{H2O}',
      _reaction,
      r'\ce{Fe^{3+}}',
      r'\ce{CuSO4·5H2O}',
    ]) {
      final spoken = _speak(latex);
      check(spoken.contains(r'\ce')).isFalse;
      check(spoken.contains('{')).isFalse;
      check(spoken.contains('}')).isFalse;
    }
  });

  test('unsupported chemistry remains verbatim raw fallback semantics', () {
    check(_speak(r'\ce{H2O(solid)}')).equals(r'\ce{H2O(solid)}');
  });

  test('atomic chemistry carets anchor at the spoken span boundaries', () {
    final document = LatexCodec.decode(_reaction);
    final chemistry = document.root.children.single as ChemistryNode;
    final value = const SpokenMath().verbalize(document);
    final offsets = const SpokenMath().caretOffsets(document, value);

    check(offsets[MathPosition(offset: 0)]).equals(0);
    check(offsets[MathPosition(offset: 1)]).equals(value.length);
    check(offsets.length).equals(2);
    check(chemistry.slots).isEmpty;
  });

  testWidgets('MathField exposes reaction speech and source-mode text', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: _reaction);
    final chemistry = controller.document.root.children.single as ChemistryNode;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MathField(controller: controller)),
      ),
    );

    SemanticsData data() => tester
        .getSemantics(
          find.byKey(const ValueKey<String>('math-field-semantics')),
        )
        .getSemanticsData();
    check(data().value).equals('2 H 2 plus O 2 yields 2 H 2 O');

    await _doubleTapChemistry(tester, chemistry);

    check(controller.document.root.children.single).isA<TextNode>();
    check(data().value).equals(_reaction);
    check(data().hint.toLowerCase().contains('raw')).isTrue;
    handle.dispose();
  });
}
