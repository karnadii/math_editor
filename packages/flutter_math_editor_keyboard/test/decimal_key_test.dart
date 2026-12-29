/// The virtual decimal key shows the separator and types the dot.
///
/// The face follows the host's separator (explicit or locale-derived); the
/// action stays `MathKeyCharacterAction('.')`, so the AST and LaTeX stay
/// canonical.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

/// The decimal key of the `123` tab.
MathKeyConfig _decimalKey(MathKeyboardLayout layout) => layout.tabs
    .firstWhere((tab) => tab.id == '123')
    .rows
    .expand((row) => row)
    .firstWhere((key) => key.id == 'dot');

Widget _keyboard(
  MathEditingController controller, {
  MathDecimalSeparator? separator,
  Locale? locale,
}) => MaterialApp(
  home: Builder(
    builder: (context) => Localizations.override(
      context: context,
      locale: locale,
      child: Scaffold(
        body: MathKeyboard(controller: controller, decimalSeparator: separator),
      ),
    ),
  ),
);

void main() {
  group('layout', () {
    test('the comma only changes the decimal key face', () {
      final layout = MathKeyboardLayout.standard.withDecimalSeparator(
        MathDecimalSeparator.comma,
      );
      final key = _decimalKey(layout);
      check(key.face).equals(const TextFace(','));
      final action = key.action! as MathKeyCharacterAction;
      check(action.character).equals('.');
    });

    test('the shipped preset is not mutated', () {
      MathKeyboardLayout.standard.withDecimalSeparator(
        MathDecimalSeparator.comma,
      );
      check(_decimalKey(MathKeyboardLayout.standard).face)
          .equals(const TextFace('.'));
    });

    test('the dot separator returns the same layout', () {
      check(
        identical(
          MathKeyboardLayout.standard.withDecimalSeparator(
            MathDecimalSeparator.dot,
          ),
          MathKeyboardLayout.standard,
        ),
      ).isTrue;
    });
  });

  group('widget', () {
    testWidgets('a comma key still inserts the canonical dot', (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _keyboard(controller, separator: MathDecimalSeparator.comma),
      );
      await tester.pump();

      final key = find.byKey(const ValueKey<String>('math-key-123.dot'));
      check(key.evaluate().length).equals(1);
      check(
        find
            .descendant(of: key, matching: find.text(','))
            .evaluate()
            .isNotEmpty,
      ).isTrue;

      await tester.tap(key);
      await tester.pump();
      check(controller.latex).equals('.');
    });

    testWidgets('a comma locale shows the comma by default', (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _keyboard(controller, locale: const Locale('de')),
      );
      await tester.pump();

      final key = find.byKey(const ValueKey<String>('math-key-123.dot'));
      check(
        find
            .descendant(of: key, matching: find.text(','))
            .evaluate()
            .isNotEmpty,
      ).isTrue;
    });

    testWidgets('an explicit dot wins over the locale', (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _keyboard(
          controller,
          separator: MathDecimalSeparator.dot,
          locale: const Locale('de'),
        ),
      );
      await tester.pump();

      final key = find.byKey(const ValueKey<String>('math-key-123.dot'));
      check(
        find
            .descendant(of: key, matching: find.text('.'))
            .evaluate()
            .isNotEmpty,
      ).isTrue;
    });
  });
}
