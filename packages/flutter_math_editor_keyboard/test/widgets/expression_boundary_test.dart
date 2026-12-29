/// Host expression-list boundary hooks and three-field focus transfer.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/keyboard_pages.dart';

const List<Key> _rowKeys = <Key>[
  Key('p22-row-0'),
  Key('p22-row-1'),
  Key('p22-row-2'),
];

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

Future<void> _pumpKeyboard(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
}

void main() {
  testWidgets('Up, Down and Backspace report their boundary events', (
    tester,
  ) async {
    final controllers = <MathEditingController>[
      for (var i = 0; i < 3; i++) MathEditingController(),
    ];
    final focus = <FocusNode>[for (var i = 0; i < 3; i++) FocusNode()];
    addTearDown(() {
      for (final controller in controllers) {
        controller.dispose();
      }
      for (final node in focus) {
        node.dispose();
      }
    });
    final events = <String>[];
    final submitted = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              for (var i = 0; i < 3; i++)
                MathField(
                  key: _rowKeys[i],
                  controller: controllers[i],
                  focusNode: focus[i],
                  onSubmitted: submitted.add,
                  onBoundary: (event) {
                    events.add('$i:${event.name}');
                    switch (event) {
                      case MathFieldBoundaryEvent.upAtTop:
                        if (i > 0) focus[i - 1].requestFocus();
                      case MathFieldBoundaryEvent.downAtBottom:
                        if (i < 2) focus[i + 1].requestFocus();
                      case MathFieldBoundaryEvent.backspaceAtStart:
                        break;
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(_rowKeys[1]));
    await tester.pump();
    check(focus[1].hasFocus).isTrue;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    check(events).deepEquals(<String>['1:upAtTop']);
    check(focus[0].hasFocus).isTrue;

    await tester.tap(find.byKey(_rowKeys[0]));
    await tester.pump();
    check(focus[0].hasFocus).isTrue;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    check(events).deepEquals(<String>['1:upAtTop', '0:downAtBottom']);
    check(focus[1].hasFocus).isTrue;

    await tester.tap(find.byKey(_rowKeys[0]));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    check(
      events,
    ).deepEquals(<String>['1:upAtTop', '0:downAtBottom', '0:backspaceAtStart']);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    check(submitted).deepEquals(<String>['']);
    check(events.length).equals(3);
  });

  testWidgets('three expression rows keep the hosted keyboard open', (
    tester,
  ) async {
    final controllers = <MathEditingController>[
      for (var i = 0; i < 3; i++) MathEditingController(),
    ];
    final focus = <FocusNode>[for (var i = 0; i < 3; i++) FocusNode()];
    addTearDown(() {
      for (final controller in controllers) {
        controller.dispose();
      }
      for (final node in focus) {
        node.dispose();
      }
    });

    await tester.pumpWidget(
      MaterialApp(
        home: MathKeyboardViewInsets(
          child: Scaffold(
            body: Column(
              children: <Widget>[
                for (var i = 0; i < 3; i++)
                  MathField(
                    key: _rowKeys[i],
                    controller: controllers[i],
                    focusNode: focus[i],
                    keyboardType: MathKeyboardType.custom,
                    onBoundary: (event) {
                      if (event == MathFieldBoundaryEvent.downAtBottom &&
                          i < 2) {
                        focus[i + 1].requestFocus();
                      }
                      if (event == MathFieldBoundaryEvent.upAtTop && i > 0) {
                        focus[i - 1].requestFocus();
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    focus[0].requestFocus();
    await _pumpKeyboard(tester);
    await showPage(tester, 'abc', settles: false);
    await tester.pump();
    check(_key('a').evaluate()).isNotEmpty;

    await tester.tap(find.byKey(_rowKeys[1]));
    await _pumpKeyboard(tester);
    check(focus[1].hasFocus).isTrue;
    expect(find.byType(MathKeyboard), findsOneWidget);
    check(_key('a').evaluate()).isNotEmpty;

    await tester.tap(find.byKey(_rowKeys[2]));
    await _pumpKeyboard(tester);
    check(focus[2].hasFocus).isTrue;
    expect(find.byType(MathKeyboard), findsOneWidget);

    await tester.tap(_key('a'));
    await tester.pump();
    check(controllers[2].latex).equals('a');
    check(controllers[0].latex).equals('');
    check(controllers[1].latex).equals('');
  });
}
