/// ReadOnly is per field and the attached
/// render box follows the focused field when two fields share a controller.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/editor_internals.dart';

Future<void> _pumpTwoFields(
  WidgetTester tester,
  MathEditingController controller, {
  required FocusNode first,
  required FocusNode second,
  bool readOnlyFieldLast = false,
}) async {
  final fieldA = MathField(
    key: const Key('field-a'),
    controller: controller,
    focusNode: first,
    readOnly: !readOnlyFieldLast,
    keyboardType: MathKeyboardType.none,
  );
  final fieldB = MathField(
    key: const Key('field-b'),
    controller: controller,
    focusNode: second,
    readOnly: readOnlyFieldLast,
    keyboardType: MathKeyboardType.none,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: <Widget>[
            SizedBox(height: 120, child: fieldA),
            SizedBox(height: 120, child: fieldB),
          ],
        ),
      ),
    ),
  );
}

void main() {
  group('shared controller', () {
    testWidgets('the editable field stays editable after the read-only field '
        'is built', (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final first = FocusNode();
      final second = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await _pumpTwoFields(tester, controller, first: first, second: second);

      // Focus the editable field (field B) and type a real hardware key.
      second.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();

      check(controller.latex).equals('x');
    });

    testWidgets('a read-only field built last cannot freeze the editable '
        'field', (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final first = FocusNode();
      final second = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await _pumpTwoFields(
        tester,
        controller,
        first: first,
        second: second,
        readOnlyFieldLast: true,
      );

      // Field A is editable but the read-only field B wrote the shared
      // controller last; focusing A must still allow typing.
      first.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();

      check(controller.latex).equals('x');
    });

    testWidgets('active render geometry follows the focused field', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'ab');
      addTearDown(controller.dispose);
      final first = FocusNode();
      final second = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await _pumpTwoFields(tester, controller, first: first, second: second);

      final boxA = tester.renderObject<RenderMathEditableBox>(
        find.descendant(
          of: find.byKey(const Key('field-a')),
          matching: find.byType(RenderMathEditable),
        ),
      );
      final boxB = tester.renderObject<RenderMathEditableBox>(
        find.descendant(
          of: find.byKey(const Key('field-b')),
          matching: find.byType(RenderMathEditable),
        ),
      );
      check(identical(boxA, boxB)).isFalse;
      final stateA = tester.state<MathFieldState>(
        find.byKey(const Key('field-a')),
      );
      final stateB = tester.state<MathFieldState>(
        find.byKey(const Key('field-b')),
      );
      final binding = ControllerHostBinding.of(controller);
      check(binding.attachedFieldCount).equals(2);

      first.requestFocus();
      await tester.pump();
      check(identical(binding.activeGeometry, stateA)).isTrue;

      second.requestFocus();
      await tester.pump();
      check(identical(binding.activeGeometry, stateB)).isTrue;
    });
  });

  group('field lifecycle', () {
    testWidgets('focus moves between two fields sharing one controller', (
      tester,
    ) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final first = FocusNode();
      final second = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                SizedBox(
                  height: 120,
                  child: MathField(
                    key: const Key('field-a'),
                    controller: controller,
                    focusNode: first,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
                SizedBox(
                  height: 120,
                  child: MathField(
                    key: const Key('field-b'),
                    controller: controller,
                    focusNode: second,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      first.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      second.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
      await tester.pump();

      check(controller.latex).equals('xy');
    });

    testWidgets('unmounting the first shared field keeps the second editable', (
      tester,
    ) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final focusA = FocusNode();
      final focusB = FocusNode();
      addTearDown(focusA.dispose);
      addTearDown(focusB.dispose);

      Widget build({required bool showFirst}) => MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              if (showFirst)
                SizedBox(
                  height: 80,
                  child: MathField(
                    key: const Key('field-a'),
                    controller: controller,
                    focusNode: focusA,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
              SizedBox(
                height: 80,
                child: MathField(
                  key: const Key('field-b'),
                  controller: controller,
                  focusNode: focusB,
                  keyboardType: MathKeyboardType.none,
                ),
              ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(build(showFirst: true));
      await tester.pumpWidget(build(showFirst: false));
      await tester.pump();
      focusB.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      check(controller.latex).equals('x');
    });

    testWidgets('unmounting the second shared field keeps the first editable', (
      tester,
    ) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final focusA = FocusNode();
      final focusB = FocusNode();
      addTearDown(focusA.dispose);
      addTearDown(focusB.dispose);

      Widget build({required bool showSecond}) => MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              SizedBox(
                height: 80,
                child: MathField(
                  key: const Key('field-a'),
                  controller: controller,
                  focusNode: focusA,
                  keyboardType: MathKeyboardType.none,
                ),
              ),
              if (showSecond)
                SizedBox(
                  height: 80,
                  child: MathField(
                    key: const Key('field-b'),
                    controller: controller,
                    focusNode: focusB,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(build(showSecond: true));
      await tester.pumpWidget(build(showSecond: false));
      await tester.pump();
      focusA.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      check(controller.latex).equals('x');
    });

    testWidgets('swapping one field controller leaves the other working', (
      tester,
    ) async {
      final shared = MathEditingController();
      final replacement = MathEditingController();
      addTearDown(shared.dispose);
      addTearDown(replacement.dispose);
      final first = FocusNode();
      final second = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      Widget build({required MathEditingController secondController}) =>
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  SizedBox(
                    height: 80,
                    child: MathField(
                      key: const Key('field-a'),
                      controller: shared,
                      focusNode: first,
                      keyboardType: MathKeyboardType.none,
                    ),
                  ),
                  SizedBox(
                    height: 80,
                    child: MathField(
                      key: const Key('field-b'),
                      controller: secondController,
                      focusNode: second,
                      keyboardType: MathKeyboardType.none,
                    ),
                  ),
                ],
              ),
            ),
          );

      await tester.pumpWidget(build(secondController: shared));
      await tester.pumpWidget(build(secondController: replacement));
      await tester.pump();

      first.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      second.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
      await tester.pump();

      check(shared.latex).equals('x');
      check(replacement.latex).equals('y');
    });

    testWidgets('a standalone keyboard joins the focused tap region', (
      tester,
    ) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                SizedBox(
                  height: 100,
                  child: MathField(
                    controller: controller,
                    focusNode: focus,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
                MathKeyboard(controller: controller),
              ],
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();

      await tester.tap(find.text('7').first);
      await tester.pump();

      check(focus.hasFocus, because: 'keyboard tap must stay inside').isTrue;
      check(controller.latex).equals('7');
    });

    testWidgets('disposing the controller before the field is safe', (
      tester,
    ) async {
      final controller = MathEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MathField(controller: controller)),
        ),
      );
      controller.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });

    testWidgets('disposing the controller after the field is safe', (
      tester,
    ) async {
      final controller = MathEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MathField(controller: controller)),
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      expect(tester.takeException(), isNull);
    });
  });

  group('tap groups', () {
    testWidgets('tapping field B counts as outside field A', (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final first = FocusNode();
      final second = FocusNode(canRequestFocus: false);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                SizedBox(
                  height: 80,
                  child: MathField(
                    key: const Key('field-a'),
                    controller: controller,
                    focusNode: first,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
                SizedBox(
                  height: 80,
                  child: MathField(
                    key: const Key('field-b'),
                    controller: MathEditingController(),
                    focusNode: second,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      first.requestFocus();
      await tester.pump();
      check(first.hasFocus).isTrue;

      await tester.tap(find.byKey(const Key('field-b')));
      await tester.pump();
      await tester.pump();
      check(first.hasFocus).isFalse;
    });

    testWidgets('no field or keyboard uses the legacy tap group', (
      tester,
    ) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MathKeyboardViewInsets(
            child: Scaffold(
              body: Column(
                children: <Widget>[
                  SizedBox(
                    height: 120,
                    child: MathField(
                      controller: controller,
                      keyboardType: MathKeyboardType.custom,
                      autofocus: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final legacy = tester
          .widgetList<TapRegion>(find.byType(TapRegion))
          .where((region) => region.groupId == 'math-field')
          .toList();
      check(legacy, because: 'legacy math-field TapRegion').isEmpty;
    });
  });
}
