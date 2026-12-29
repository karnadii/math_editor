import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Key, Size, Text;
import 'package:flutter_math_editor/flutter_math_editor.dart' show MathField;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show IconButton, SwitchListTile;
import 'package:math_editor_example/main.dart';

const Key _mathFieldKey = Key('math-field');
const Key _softWrapToggleKey = Key('soft-wrap-toggle');

/// A button of the app takes the focus, and the keyboard goes with it.
Future<void> _focusField(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(_mathFieldKey));
  await tester.pump();
  await tester.tap(find.byKey(_mathFieldKey));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('hosts a math field and mirrors its LaTeX into a readout', (
    tester,
  ) async {
    await tester.pumpWidget(const MathEditorPlayground());

    expect(find.byKey(const Key('math-field')), findsOneWidget);
    expect(find.byKey(const Key('latex-readout')), findsNothing);
    expect(find.byKey(const Key('caret-readout')), findsNothing);
    expect(find.byKey(const Key('selection-readout')), findsNothing);

    await tester.tap(find.byKey(const Key('debug-toggle')));
    await tester.pump();

    expect(find.byKey(const Key('latex-readout')), findsOneWidget);
    expect(find.byKey(const Key('caret-readout')), findsOneWidget);
    expect(find.byKey(const Key('selection-readout')), findsOneWidget);
    expect(find.byKey(const Key('spoken-readout')), findsOneWidget);
    expect(find.byKey(const Key('caret-context-readout')), findsOneWidget);
  });

  testWidgets('the spoken readout mirrors the controller API', (tester) async {
    await tester.pumpWidget(const MathEditorPlayground());
    await tester.tap(find.byKey(const Key('debug-toggle')));
    await tester.pump();

    Text spoken() =>
        tester.widget<Text>(find.byKey(const Key('spoken-readout')));
    check(spoken().data).equals('empty');

    playgroundController!.latex = r'\frac{a}{b}';
    await tester.pump();
    check(spoken().data).equals('a over b');
  });

  testWidgets('load chemistry button installs the reaction readout', (
    tester,
  ) async {
    const reaction = r'\ce{2H2 + O2 -> 2H2O}';
    await tester.pumpWidget(const MathEditorPlayground());
    await tester.tap(find.byKey(const Key('debug-toggle')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('load-chemistry-button')));
    await tester.pump();

    final readout = tester.widget<Text>(find.byKey(const Key('latex-readout')));
    check(readout.data).equals(reaction);
    check(playgroundController!.latex).equals(reaction);
  });

  testWidgets('incomplete and invalid math gets feedback only on request', (
    tester,
  ) async {
    await tester.pumpWidget(const MathEditorPlayground());
    for (final entry in {
      r'\frac{1}{}': 'Fill in the empty box',
      r'\frac{1}{0}': 'Cannot divide by zero',
      r'\sqrt{-4}': 'No real square root',
    }.entries) {
      playgroundController!.latex = entry.key;
      await tester.pump();
      String message() => tester
          .widget<Text>(find.byKey(const Key('evaluation-readout')))
          .data!;
      check(message()).isEmpty;
      await tester.tap(find.byKey(const Key('evaluate-button')));
      await tester.pump();
      check(message()).contains(entry.value);
      check(playgroundController!.errorNodeIds).isNotEmpty;
    }
  });

  testWidgets('angle mode is visible and invalidates a previous result', (
    tester,
  ) async {
    await tester.pumpWidget(const MathEditorPlayground());
    playgroundController!.latex = r'\sin(90)';
    await tester.pump();
    String message() =>
        tester.widget<Text>(find.byKey(const Key('evaluation-readout'))).data!;
    await tester.tap(find.byKey(const Key('evaluate-button')));
    await tester.pump();
    check(message()).startsWith('= 0.89');
    await tester.tap(find.byKey(const Key('angle-mode')));
    await tester.pump();
    check(message()).isEmpty;
    check(find.text('Angles in degrees (DEG)').evaluate()).isNotEmpty;
    await tester.tap(find.byKey(const Key('evaluate-button')));
    await tester.pump();
    check(message()).equals('= 1');
  });

  testWidgets('paste limit feedback preserves work and clears on retry', (
    tester,
  ) async {
    await tester.pumpWidget(const MathEditorPlayground());
    final controller = playgroundController!..latex = '7';
    controller.paste('(' * 1000);
    await tester.pump();
    check(controller.latex).equals('7');
    check(find.textContaining('nested too deeply').evaluate()).isNotEmpty;
    controller.paste('2');
    await tester.pump();
    check(find.textContaining('nested too deeply').evaluate()).isEmpty;
  });

  testWidgets('Evaluate uses current row definitions and rejects cycles', (
    tester,
  ) async {
    await tester.pumpWidget(const MathEditorPlayground());
    final definition = tester
        .widget<MathField>(find.byKey(const Key('expression-row-0')))
        .controller!;
    playgroundController!.latex = 'f(3)';
    Future<String> evaluateWith(String latex) async {
      definition.latex = latex;
      await tester.pump();
      await tester.tap(find.byKey(const Key('evaluate-button')));
      await tester.pump();
      return tester
          .widget<Text>(find.byKey(const Key('evaluation-readout')))
          .data!;
    }

    check(await evaluateWith('f(x)=x^2')).equals('= 9');
    check(await evaluateWith('f(x)=x+1')).equals('= 4');
    check(await evaluateWith('f(x)=f(x)')).contains('circular definition');
    check(await evaluateWith('')).contains('Variable not bound');
  });

  testWidgets('evaluate marks every unbound variable occurrence', (
    tester,
  ) async {
    await tester.pumpWidget(const MathEditorPlayground());
    playgroundController!.latex = 'x + x^2';
    await tester.pump();

    await tester.tap(find.byKey(const Key('evaluate-button')));
    await tester.pump();

    final readout = tester.widget<Text>(
      find.byKey(const Key('evaluation-readout')),
    );
    check(readout.data ?? '').contains('Variable not bound');
    check(playgroundController!.errorNodeIds).length.equals(2);
  });

  testWidgets('editing clears the evaluation marks and readout', (
    tester,
  ) async {
    await tester.pumpWidget(const MathEditorPlayground());
    playgroundController!.latex = 'x + x^2';
    await tester.pump();

    await tester.tap(find.byKey(const Key('evaluate-button')));
    await tester.pump();
    check(playgroundController!.errorNodeIds).isNotEmpty;

    await tester.tap(find.byKey(_mathFieldKey));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();

    // The default `clearOnEdit: true` cleared the marks, and the field's
    // `onChanged` cleared the stale result text.
    check(playgroundController!.errorNodeIds).isEmpty;
    final readout = tester.widget<Text>(
      find.byKey(const Key('evaluation-readout')),
    );
    check(readout.data ?? '').isEmpty;
  });

  testWidgets(
    'soft wrap defaults off and the toolbar toggle rebuilds the field',
    (tester) async {
      await tester.pumpWidget(const MathEditorPlayground());

      MathField field() => tester.widget<MathField>(find.byKey(_mathFieldKey));
      IconButton toggle() =>
          tester.widget<IconButton>(find.byKey(_softWrapToggleKey));

      check(field().softWrap).isFalse;
      check(toggle().tooltip).equals('Enable soft wrap');

      await tester.tap(find.byKey(_softWrapToggleKey));
      await tester.pump();

      check(field().softWrap).isTrue;
      check(toggle().tooltip).equals('Disable soft wrap');

      await tester.tap(find.byKey(_softWrapToggleKey));
      await tester.pump();

      check(field().softWrap).isFalse;
      check(toggle().tooltip).equals('Enable soft wrap');
    },
  );

  testWidgets('the stick and the menu switch on in the app and on the '
      'keyboard', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MathEditorPlayground());
    await tester.pump(const Duration(milliseconds: 500));

    final appSwitch = find.byKey(const Key('pointing-stick-switch'));
    await tester.ensureVisible(appSwitch);
    await tester.pump();
    await tester.tap(appSwitch);
    await tester.pump(const Duration(milliseconds: 300));
    await _focusField(tester);
    expect(find.bySemanticsLabel('Pointing stick'), findsOneWidget);

    Future<void> press(String key) async {
      final button = find.byKey(Key(key));
      await tester.ensureVisible(button);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 300));
    }

    await press('math-keyboard-options');
    await press('math-keyboard-option-controls');
    await press('math-keyboard-controls-menu');
    await press('math-keyboard-controls-back');
    check(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('radial-menu-switch')))
          .value,
    ).isTrue;
  });

  testWidgets('a formula that was evaluated is one of the past formulas', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MathEditorPlayground());
    await tester.pump(const Duration(milliseconds: 500));
    playgroundController!.latex = '1+2';
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('evaluate-button')));
    await tester.tap(find.byKey(const Key('evaluate-button')));
    await tester.pump();
    playgroundController!.latex = '';
    await tester.pump();

    await _focusField(tester);
    await tester.tap(find.byKey(const Key('math-keyboard-search')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('math-keyboard-formula-0')));
    await tester.pump(const Duration(milliseconds: 300));
    check(playgroundController!.latex).equals('1+2');
  });
}
