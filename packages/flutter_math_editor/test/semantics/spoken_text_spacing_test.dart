import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

String speak(String latex) =>
    const SpokenMath().verbalize(LatexCodec.decode(latex));

Widget _field(String latex, {SpokenMathConfig? spokenMath}) => MaterialApp(
  home: Scaffold(
    body: MathField(
      controller: MathEditingController(initialLatex: latex),
      spokenMath: spokenMath,
    ),
  ),
);

final class _EmptyOverride extends SpokenMathStrings {
  const _EmptyOverride();

  @override
  String get empty => 'vide';
}

void main() {
  group('spoken text', () {
    test(r'\text{hello world} is spoken as two words', () {
      check(speak(r'\text{hello world}')).equals('hello world');
    });

    test(r'\text{a b c} keeps every space', () {
      check(speak(r'\text{a b c}')).equals('a b c');
    });

    test(r'\text{} is still an empty slot', () {
      check(speak(r'\text{}')).equals('empty');
    });

    test(r'x+\text{hello world} keeps math and text separated', () {
      check(speak(r'x+\text{hello world}')).equals('x plus hello world');
    });
  });

  group('spacing commands are silent', () {
    for (final command in [
      r'\,',
      r'\;',
      r'\:',
      r'\!',
      r'\quad',
      r'\qquad',
      r'\ ',
      '~',
    ]) {
      test('$command alone is spoken as nothing', () {
        check(speak(command)).equals('');
      });
    }

    test(r'x\,y keeps its two variables', () {
      check(speak(r'x\,y')).equals('x y');
    });

    test(r'a\quad b keeps its two variables', () {
      check(speak(r'a\quad b')).equals('a b');
    });
  });

  group('field-level semantics', () {
    testWidgets(r'\text{hello world} reaches the Semantics label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_field(r'\text{hello world}'));
      final data = tester.getSemantics(find.byType(RenderMathEditable));
      check(data.label).equals('hello world');
      handle.dispose();
    });

    testWidgets('spacing commands are absent from the Semantics label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_field(r'x\,y'));
      final data = tester.getSemantics(find.byType(RenderMathEditable));
      check(data.label).equals('x y');
      handle.dispose();
    });

    testWidgets('SpokenMathStrings overrides keep working for text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _field(
          r'\text{}',
          spokenMath: const SpokenMathConfig(strings: _EmptyOverride()),
        ),
      );
      final data = tester.getSemantics(find.byType(RenderMathEditable));
      check(data.label).equals('vide');
      handle.dispose();
    });
  });
}
