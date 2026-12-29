import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/keyboard_pages.dart';

const Key _firstKey = Key('p0-4-first');
const Key _secondKey = Key('p0-4-second');

/// The key's finder sits on a `KeyedSubtree`; the label lives on the
/// engine's single semantics node beneath it.
Finder _key(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is KeyedSubtree &&
        widget.key is ValueKey<String> &&
        (widget.key as ValueKey<String>).value.startsWith('math-key-'),
  ),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

Widget _twoFields({
  required MathEditingController first,
  required MathEditingController second,
  required FocusNode firstFocus,
  required FocusNode secondFocus,
  bool reducedMotion = false,
}) {
  final content = MathKeyboardViewInsets(
    child: Scaffold(
      body: Column(
        children: <Widget>[
          MathField(
            key: _firstKey,
            controller: first,
            focusNode: firstFocus,
            keyboardType: MathKeyboardType.custom,
          ),
          MathField(
            key: _secondKey,
            controller: second,
            focusNode: secondFocus,
            keyboardType: MathKeyboardType.custom,
          ),
        ],
      ),
    ),
  );
  return MaterialApp(
    home: reducedMotion
        ? Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: content,
            ),
          )
        : content,
  );
}

Future<void> _pumpKeyboard(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
}

Future<void> _checkOneTapTransfer(
  WidgetTester tester, {
  required bool reducedMotion,
}) async {
  final first = MathEditingController();
  final second = MathEditingController();
  final firstFocus = FocusNode();
  final secondFocus = FocusNode();
  addTearDown(first.dispose);
  addTearDown(second.dispose);
  addTearDown(firstFocus.dispose);
  addTearDown(secondFocus.dispose);

  await tester.pumpWidget(
    _twoFields(
      first: first,
      second: second,
      firstFocus: firstFocus,
      secondFocus: secondFocus,
      reducedMotion: reducedMotion,
    ),
  );

  firstFocus.requestFocus();
  await _pumpKeyboard(tester);
  check(firstFocus.hasFocus).isTrue;
  check(secondFocus.hasFocus).isFalse;
  expect(find.byType(MathKeyboard), findsOneWidget);

  // The active tab must survive the focus move, not reset to `123`.
  await showPage(tester, 'abc', settles: false);
  await tester.pump();
  check(_key('a').evaluate()).isNotEmpty;

  // One tap on the second field: B must win focus and A must blur without
  // clearing the scope (the old `unfocus()` path cleared B as well).
  await tester.tap(find.byKey(_secondKey));
  await tester.pump();
  check(secondFocus.hasFocus).isTrue;
  check(firstFocus.hasFocus).isFalse;

  await _pumpKeyboard(tester);
  expect(find.byType(MathKeyboard), findsOneWidget);
  check(_key('a').evaluate(), because: 'active tab').isNotEmpty;

  // The keyboard still targets the field with primary focus.
  await tester.tap(_key('a'));
  await tester.pump();
  check(second.latex).equals('a');
  check(first.latex).equals('');
}

void main() {
  testWidgets('one tap on field B focuses it and keeps the keyboard open', (
    tester,
  ) async {
    await _checkOneTapTransfer(tester, reducedMotion: false);
  });

  testWidgets('one tap transfers focus with reduced motion', (tester) async {
    await _checkOneTapTransfer(tester, reducedMotion: true);
  });

  testWidgets('tapping truly outside still unfocuses the field', (
    tester,
  ) async {
    final controller = MathEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: MathKeyboardViewInsets(
          child: Scaffold(
            body: Column(
              children: <Widget>[
                MathField(
                  key: _firstKey,
                  controller: controller,
                  focusNode: focus,
                  keyboardType: MathKeyboardType.custom,
                ),
                const Text('outside'),
              ],
            ),
          ),
        ),
      ),
    );

    focus.requestFocus();
    await _pumpKeyboard(tester);
    check(focus.hasFocus).isTrue;

    await tester.tap(find.text('outside'));
    await tester.pump();
    check(focus.hasFocus).isFalse;

    await _pumpKeyboard(tester);
    expect(find.byType(MathKeyboard), findsNothing);
  });
}
