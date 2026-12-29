import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, SlotSegment;

class _AncestorIntent extends Intent {
  const _AncestorIntent(this.key);

  final String key;
}

/// Pumps [field] under an ancestor Shortlets/Actions pair that counts each
/// forwarded key. Returns the counter map and the field's focus node.
Future<(Map<String, int>, FocusNode)> _pumpWithAncestor(
  WidgetTester tester, {
  required MathField field,
  required FocusNode focus,
}) async {
  final counts = <String, int>{
    'enter': 0,
    'up': 0,
    'down': 0,
    'escape': 0,
    'undo': 0,
  };
  final keys = <String, LogicalKeyboardKey>{
    'enter': LogicalKeyboardKey.enter,
    'up': LogicalKeyboardKey.arrowUp,
    'down': LogicalKeyboardKey.arrowDown,
    'escape': LogicalKeyboardKey.escape,
    'undo': LogicalKeyboardKey.keyZ,
  };
  final shortcuts = <LogicalKeySet, Intent>{};
  final actions = <Type, Action<Intent>>{};
  for (final entry in counts.entries) {
    final intent = _AncestorIntent(entry.key);
    final key = keys[entry.key]!;
    if (entry.key == 'undo') {
      shortcuts[LogicalKeySet(LogicalKeyboardKey.controlLeft, key)] = intent;
    } else {
      shortcuts[LogicalKeySet(key)] = intent;
    }
    actions[_AncestorIntent] = CallbackAction<_AncestorIntent>(
      onInvoke: (invoked) => counts[invoked.key] = counts[invoked.key]! + 1,
    );
  }
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Shortcuts(
          shortcuts: shortcuts,
          child: Actions(actions: actions, child: field),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return (counts, focus);
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

void main() {
  group('unhandled keys reach ancestor Shortcuts', () {
    testWidgets('Enter without onSubmitted reaches the ancestor', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      final (counts, _) = await _pumpWithAncestor(
        tester,
        field: MathField(controller: controller, focusNode: focus),
        focus: focus,
      );

      await _press(tester, LogicalKeyboardKey.enter);

      check(counts['enter']).equals(1);
      check(controller.latex).equals('x');
    });

    testWidgets('Up at the top edge reaches the ancestor', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      final (counts, _) = await _pumpWithAncestor(
        tester,
        field: MathField(controller: controller, focusNode: focus),
        focus: focus,
      );

      await _press(tester, LogicalKeyboardKey.arrowUp);

      check(counts['up']).equals(1);
      check(controller.selection.extent).equals(MathPosition(offset: 1));
    });

    testWidgets('Down at the bottom edge reaches the ancestor', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      final (counts, _) = await _pumpWithAncestor(
        tester,
        field: MathField(controller: controller, focusNode: focus),
        focus: focus,
      );

      await _press(tester, LogicalKeyboardKey.arrowDown);

      check(counts['down']).equals(1);
      check(controller.selection.extent).equals(MathPosition(offset: 1));
    });

    testWidgets('Escape with no buffer still reaches the ancestor', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      final (counts, _) = await _pumpWithAncestor(
        tester,
        field: MathField(controller: controller, focusNode: focus),
        focus: focus,
      );

      await _press(tester, LogicalKeyboardKey.escape);

      check(counts['escape']).equals(1);
    });

    testWidgets('Ctrl+Z with an empty undo stack reaches the ancestor', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      final (counts, _) = await _pumpWithAncestor(
        tester,
        field: MathField(controller: controller, focusNode: focus),
        focus: focus,
      );

      await _press(
        tester,
        LogicalKeyboardKey.keyZ,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      check(counts['undo']).equals(1);
    });

    testWidgets('Enter with onSubmitted is handled by the field', (
      tester,
    ) async {
      final submitted = <String>[];
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      final (counts, _) = await _pumpWithAncestor(
        tester,
        field: MathField(
          controller: controller,
          focusNode: focus,
          onSubmitted: submitted.add,
        ),
        focus: focus,
      );

      await _press(tester, LogicalKeyboardKey.enter);

      check(counts['enter']).equals(0);
      check(submitted).deepEquals(<String>['x']);
    });

    testWidgets('Enter with an open command buffer commits, not submits', (
      tester,
    ) async {
      final submitted = <String>[];
      final controller = MathEditingController();
      final focus = FocusNode();
      final (counts, _) = await _pumpWithAncestor(
        tester,
        field: MathField(
          controller: controller,
          focusNode: focus,
          onSubmitted: submitted.add,
        ),
        focus: focus,
      );

      await _press(tester, LogicalKeyboardKey.backslash);
      await _press(tester, LogicalKeyboardKey.keyS);
      await _press(tester, LogicalKeyboardKey.keyI);
      await _press(tester, LogicalKeyboardKey.keyN);
      await _press(tester, LogicalKeyboardKey.enter);

      check(counts['enter']).equals(0);
      check(submitted).isEmpty;
      check(controller.latex).equals(r'\sin');
    });

    testWidgets('Down with a real target moves the caret, no ancestor', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      final focus = FocusNode();
      final (counts, _) = await _pumpWithAncestor(
        tester,
        field: MathField(controller: controller, focusNode: focus),
        focus: focus,
      );
      // Put the caret inside the numerator.
      final fraction = controller.document.root.children.single;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 0,
        ),
      );
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.arrowDown);

      check(counts['down']).equals(0);
      check(controller.selection.extent.slotPath.last.slotIndex).equals(1);
    });
  });
}
