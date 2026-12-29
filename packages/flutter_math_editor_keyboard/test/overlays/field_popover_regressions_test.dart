import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_math_editor/editor_internals.dart';
import 'package:math_editor_core/editor_internals.dart';

void main() {
  group('each field owns its tap group', () {
    testWidgets('tapping a second field unfocuses the first', (tester) async {
      final first = FocusNode();
      // The second field cannot take focus, so the only way field A can lose
      // focus is its TapRegion.onTapOutside firing for a tap inside field B.
      final second = FocusNode(canRequestFocus: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                SizedBox(height: 40, child: MathField(focusNode: first)),
                SizedBox(height: 40, child: MathField(focusNode: second)),
              ],
            ),
          ),
        ),
      );
      first.requestFocus();
      await tester.pump();
      check(first.hasFocus).isTrue;

      await tester.tap(find.byType(MathField).at(1));
      await tester.pump();
      check(first.hasFocus).isFalse;

      // Ignore the focused field's compatibility region that reuses the
      // keyboard's legacy 'math-field' group.
      final regions = tester
          .widgetList<TapRegion>(
            find.descendant(
              of: find.byType(MathField),
              matching: find.byType(TapRegion),
            ),
          )
          .where(
            (region) =>
                region.groupId != 'math-field' && region.groupId != null,
          )
          .toList();
      check(regions.length).equals(2);
      check(identical(regions.first.groupId, regions.last.groupId)).isFalse;
    });

    testWidgets('switching fields cancels the first buffer and a virtual key '
        'keeps the second', (tester) async {
      final firstController = MathEditingController();
      final secondController = MathEditingController();
      final first = FocusNode();
      final second = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                SizedBox(
                  height: 40,
                  child: MathField(
                    key: const Key('field-a'),
                    controller: firstController,
                    focusNode: first,
                    keyboardType: MathKeyboardType.system,
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: MathField(
                    key: const Key('field-b'),
                    controller: secondController,
                    focusNode: second,
                    keyboardType: MathKeyboardType.system,
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: MathKeyboard(controller: secondController),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Tap A and type an open command buffer.
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('field-a')),
          matching: find.byType(RenderMathEditable),
        ),
      );
      await tester.pump();
      check(first.hasFocus).isTrue;
      for (final key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.backslash,
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyL,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      check(findCommandBuffer(firstController.value)?.buffer).equals('al');

      // Tap B: A loses focus and its transient buffer is cancelled.
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('field-b')),
          matching: find.byType(RenderMathEditable),
        ),
      );
      await tester.pump();
      await tester.pump();
      check(second.hasFocus).isTrue;
      check(first.hasFocus).isFalse;
      check(findCommandBuffer(firstController.value)).isNull;

      // Open a buffer in B, then tap a virtual key; the field keeps focus and
      // the buffer survives (the keyboard's legacy tap group is bridged).
      for (final key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.backslash,
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyL,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      check(findCommandBuffer(secondController.value)?.buffer).equals('al');

      // A virtual key tap must not blur B (which would cancel its buffer).
      // The Up-arrow key leaves the buffer intact; the keyboard is aligned to
      // the bottom so the suggestion popover does not cover it.
      final upKey = find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is KeyedSubtree &&
              widget.key is ValueKey<String> &&
              (widget.key as ValueKey<String>).value.startsWith('math-key-'),
        ),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics && widget.properties.label == 'Up arrow',
        ),
      );
      await tester.tap(upKey);
      await tester.pump();
      await tester.pump();
      check(second.hasFocus).isTrue;
      check(findCommandBuffer(secondController.value)?.buffer).equals('al');
    });
  });

  group('popover height follows its content', () {
    Future<Rect> openPopover(
      WidgetTester tester,
      List<LogicalKeyboardKey> letters,
    ) async {
      final focus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(
              focusNode: focus,
              keyboardType: MathKeyboardType.system,
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
      await tester.pump();
      for (final key in letters) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      return tester.getRect(find.byType(CommandPopover));
    }

    testWidgets('a short suggestion list gives a short popover', (
      tester,
    ) async {
      final rect = await openPopover(tester, const <LogicalKeyboardKey>[
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyL,
        LogicalKeyboardKey.keyP,
        LogicalKeyboardKey.keyH,
        LogicalKeyboardKey.keyA,
      ]);
      check(rect.height).isLessThan(120);
    });

    testWidgets('a long suggestion list is capped at 240', (tester) async {
      final rect = await openPopover(tester, const <LogicalKeyboardKey>[
        LogicalKeyboardKey.keyS,
      ]);
      check(rect.height <= 240).isTrue;
      check(rect.height).equals(240);
    });

    testWidgets('a short popover near the bottom stays below the caret', (
      tester,
    ) async {
      final focus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 100),
                child: SizedBox(
                  height: 40,
                  child: MathField(
                    focusNode: focus,
                    keyboardType: MathKeyboardType.system,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
      await tester.pump();
      for (final key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyL,
        LogicalKeyboardKey.keyP,
        LogicalKeyboardKey.keyH,
        LogicalKeyboardKey.keyA,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }

      final field = tester.getRect(find.byType(MathField));
      final popover = tester.getRect(find.byType(CommandPopover));
      // The popover is only ~34 px tall, so it fits below the caret near the
      // bottom of the screen; it must not flip above and cover the field.
      check(popover.top >= field.bottom).isTrue;
    });

    testWidgets('a control below the popover receives a tap', (tester) async {
      var taps = 0;
      final focus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  height: 40,
                  child: MathField(
                    focusNode: focus,
                    keyboardType: MathKeyboardType.system,
                  ),
                ),
                SizedBox(height: 48),
                ElevatedButton(
                  onPressed: () => taps++,
                  child: const Text('below'),
                ),
              ],
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
      await tester.pump();
      for (final key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyL,
        LogicalKeyboardKey.keyP,
        LogicalKeyboardKey.keyH,
        LogicalKeyboardKey.keyA,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      final popover = tester.getRect(find.byType(CommandPopover));
      final button = tester.getRect(find.text('below'));
      check(popover.bottom).isLessThan(button.top);

      await tester.tap(find.text('below'));
      await tester.pump();
      check(taps).equals(1);
    });
  });
}
