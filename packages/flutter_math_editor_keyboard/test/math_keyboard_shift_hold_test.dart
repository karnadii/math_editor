/// Shift under a finger: a slow tap, a long hold, typing meanwhile and sliding
/// to a letter.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/keyboard_pages.dart';
import 'support/timed_touch.dart';

Widget _keyboard(MathEditingController controller) => MaterialApp(
  home: Scaffold(body: MathKeyboard(controller: controller)),
);

void main() {
  testWidgets(
    'holding Shift for 400 ms then tapping a letter types uppercase',
    (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_keyboard(controller));
      await showPage(tester, 'abc', settles: false);
      await tester.pump();

      // Keys keep a stable finder key even when Shift changes their label.
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('math-key-abc.shift')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('math-key-abc.q')));
      await tester.pump();
      check(
        controller.latex,
        because: 'the held Shift must have latched uppercase',
      ).equals('Q');
    },
  );

  testWidgets('a quick tap of Shift still types uppercase', (tester) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_keyboard(controller));
    await showPage(tester, 'abc', settles: false);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('math-key-abc.shift')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('math-key-abc.q')));
    await tester.pump();
    check(controller.latex).equals('Q');
  });

  Future<MathEditingController> openLetters(WidgetTester tester) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_keyboard(controller));
    await showPage(tester, 'abc', settles: false);
    await tester.pumpAndSettle();
    return controller;
  }

  Finder key(String id) => find.byKey(ValueKey<String>('math-key-abc.$id'));

  Future<void> tapKey(WidgetTester tester, String id, {int? pointer}) async {
    await tester.tap(key(id), pointer: pointer);
    await tester.pumpAndSettle();
  }

  testWidgets('Shift is for one letter', (tester) async {
    final controller = await openLetters(tester);
    await tapKey(tester, 'shift');
    await tapKey(tester, 'q');
    await tapKey(tester, 'w');
    check(controller.latex).equals('Qw');
  });

  testWidgets('two quick taps lock capitals until the next tap', (
    tester,
  ) async {
    final controller = await openLetters(tester);
    await touchAt(tester, key('shift'), at: 5000);
    await touchAt(tester, key('shift'), at: 5090);
    await tester.pumpAndSettle();
    await tapKey(tester, 'q');
    await tapKey(tester, 'w');
    await tapKey(tester, 'shift');
    await tapKey(tester, 'e');
    check(controller.latex).equals('QWe');
  });

  testWidgets('letters typed while Shift is held are capitals', (tester) async {
    final controller = await openLetters(tester);
    final held = await tester.startGesture(tester.getCenter(key('shift')));
    await tester.pump(const Duration(milliseconds: 100));
    await tapKey(tester, 'q', pointer: 101);
    await tapKey(tester, 'w', pointer: 102);
    await held.up();
    await tester.pumpAndSettle();
    await tapKey(tester, 'e');
    check(controller.latex).equals('QWe');
  });

  testWidgets('sliding from Shift to a letter types its capital', (
    tester,
  ) async {
    final controller = await openLetters(tester);
    final gesture = await tester.startGesture(tester.getCenter(key('shift')));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(key('d')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await tapKey(tester, 'w');
    check(controller.latex).equals('Dw');
  });
}
