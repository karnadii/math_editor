import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_example/main.dart';

const _fieldKey = Key('math-field');

Future<void> _openPlayground(WidgetTester tester) async {
  await tester.pumpWidget(const MathEditorPlayground());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 320));
}

void main() {
  for (final action in <Key>[
    const Key('load-sample-button'),
    const Key('load-chemistry-button'),
  ]) {
    testWidgets('$action loads an example as a single undoable edit', (
      tester,
    ) async {
      await _openPlayground(tester);
      final controller = playgroundController!;
      await tester.tap(find.byKey(const Key('math-key-123.digit-7')));
      await tester.pump();
      check(controller.latex).equals('7');
      final originalSelection = controller.selection;

      await tester.tap(find.byKey(action));
      await tester.pump();
      check(controller.latex == '7').isFalse;
      check(controller.canUndo).isTrue;

      controller.undo();
      await tester.pump();
      check(controller.latex).equals('7');
      check(controller.selection).equals(originalSelection);
    });
  }

  for (final scale in <double>[1, 2]) {
    testWidgets(
      '360dp playground keeps math and controls visible at ${scale}x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _openPlayground(tester);
        playgroundController!.latex = r'\frac{1+\sqrt{9}}{2^2}';
        await tester.pump();

        check(tester.takeException()).isNull;
        expect(find.byKey(_fieldKey).hitTestable(), findsOneWidget);
        final evaluate = find.byKey(const Key('evaluate-button'));
        await tester.ensureVisible(evaluate);
        await tester.pump();
        expect(evaluate.hitTestable(), findsOneWidget);
        await tester.tap(evaluate);
        await tester.pump();
        final result = tester.widget<Text>(
          find.byKey(const Key('evaluation-readout')),
        );
        check(result.data).isNotNull().startsWith('= 1');
        for (final key in <String>[
          'load-sample-button',
          'clear-button',
          'read-only-toggle',
          'soft-wrap-toggle',
          'debug-toggle',
          'load-chemistry-button',
        ]) {
          final control = find.byKey(Key(key));
          await tester.ensureVisible(control);
          await tester.pump();
          expect(control.hitTestable(), findsOneWidget);
        }
        check(tester.takeException()).isNull;
      },
    );
  }
}
