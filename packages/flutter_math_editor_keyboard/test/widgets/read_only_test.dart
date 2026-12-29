/// `readOnly` blocks every document-mutating input path while caret movement,
/// selection and copy keep working.
///
/// Every blocked path below is driven through real user input -- key events,
/// platform text-input messages or virtual-keyboard taps. The action under test
/// is never a direct controller mutation.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextRange, TextSelection;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor/editor_internals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart' show MatrixEditing;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, RawLatexNode, SlotSegment;

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  MathClipboard? clipboard,
  MathKeyboardType keyboardType = MathKeyboardType.platformDefault,
}) async {
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          readOnly: true,
          clipboard: clipboard,
          keyboardType: keyboardType,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  bool shift = false,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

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

RenderMathEditableBox _boxOf(WidgetTester tester, Key fieldKey) =>
    tester.renderObject<RenderMathEditableBox>(
      find.descendant(
        of: find.byKey(fieldKey),
        matching: find.byType(RenderMathEditable),
      ),
    );

/// Pumps an editable and an unfocusable read-only field sharing [controller],
/// with focus on the editable one.
Future<void> _pumpSharedFields(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final editable = FocusNode();
  final readOnly = FocusNode(canRequestFocus: false);
  addTearDown(editable.dispose);
  addTearDown(readOnly.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: <Widget>[
            SizedBox(
              height: 100,
              child: MathField(
                key: const Key('editable'),
                controller: controller,
                focusNode: editable,
                keyboardType: MathKeyboardType.none,
              ),
            ),
            SizedBox(
              height: 100,
              child: MathField(
                key: const Key('read-only'),
                controller: controller,
                focusNode: readOnly,
                readOnly: true,
                keyboardType: MathKeyboardType.none,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  editable.requestFocus();
  await tester.pump();
}

void main() {
  group('readOnly blocks mutation paths', () {
    testWidgets('hardware delete shortcuts', (tester) async {
      final controller = MathEditingController(initialLatex: 'x+1');
      await _pumpField(tester, controller);
      await tester.pump();
      controller.selection = MathSelection.collapsed(MathPosition(offset: 1));
      await tester.pump();
      final before = controller.latex;

      await _press(tester, LogicalKeyboardKey.backspace);
      await _press(tester, LogicalKeyboardKey.delete);

      check(controller.latex).equals(before);
    });

    testWidgets('typing printable characters', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      await _pumpField(tester, controller);

      await _press(tester, LogicalKeyboardKey.keyA);
      await _press(tester, LogicalKeyboardKey.digit5);

      check(controller.latex).equals('x');
    });

    testWidgets('IME composition and commit', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      await _pumpField(
        tester,
        controller,
        keyboardType: MathKeyboardType.system,
      );

      // A composing preview is ignored by the bridge.
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: 'xy',
          selection: TextSelection.collapsed(offset: 2),
          composing: const TextRange(start: 1, end: 2),
        ),
      );
      await tester.pump();
      check(controller.latex).equals('x');

      // The final committed text would insert 'y'.
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: 'xy',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      await tester.pump();
      check(controller.latex).equals('x');
    });

    testWidgets('cut and paste shortcuts', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      final clipboard = InMemoryMathClipboard(initialText: r'\frac{1}{2}');
      await _pumpField(tester, controller, clipboard: clipboard);

      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.selectedLatex).equals('x');

      await _press(
        tester,
        LogicalKeyboardKey.keyX,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.latex).equals('x');

      await _press(
        tester,
        LogicalKeyboardKey.keyV,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      await tester.pump();
      check(controller.latex).equals('x');
    });

    testWidgets('virtual keyboard key taps', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                MathField(
                  controller: controller,
                  focusNode: focus,
                  readOnly: true,
                ),
                MathKeyboard(controller: controller),
              ],
            ),
          ),
        ),
      );
      // A standalone keyboard follows the focused field's tap region and
      // read-only gate; an unfocused field no longer gates it globally.
      focus.requestFocus();
      await tester.pump();

      await tester.tap(_key('7'));
      await tester.pump();
      await tester.tap(_key('Fraction'));
      await tester.pump();
      await tester.tap(_key('Backspace'));
      await tester.pump();

      check(controller.latex).equals('x');
    });

    testWidgets('command mode commit', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      await _pumpField(tester, controller);

      for (final key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.backslash,
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyL,
        LogicalKeyboardKey.keyP,
        LogicalKeyboardKey.keyH,
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.space,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }

      check(controller.latex).equals('x');
      expect(find.byType(CommandPopover), findsNothing);
    });

    testWidgets('matrix row and column shortcuts', (tester) async {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      await _pumpField(tester, controller);
      final matrix = controller.document.root.children.single;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
          offset: 0,
        ),
      );
      await tester.pump();
      check(MatrixEditing.locate(controller.value)).isNotNull;
      final before = controller.latex;

      await _press(
        tester,
        LogicalKeyboardKey.enter,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      await _press(
        tester,
        LogicalKeyboardKey.comma,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      check(controller.latex).equals(before);
    });

    testWidgets('undo and redo shortcuts', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      // Build an undo history while the field is editable.
      await tester.pumpWidget(const SizedBox.shrink());
      final editableFocus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(controller: controller, focusNode: editableFocus),
          ),
        ),
      );
      editableFocus.requestFocus();
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.keyX);
      check(controller.latex).equals('x');
      check(controller.canUndo).isTrue;

      // Re-attach the same controller as read-only.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpField(tester, controller);
      final before = controller.latex;

      await _press(
        tester,
        LogicalKeyboardKey.keyZ,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      await _press(
        tester,
        LogicalKeyboardKey.keyY,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      await _press(
        tester,
        LogicalKeyboardKey.keyZ,
        modifier: LogicalKeyboardKey.controlLeft,
        shift: true,
      );

      check(controller.latex).equals(before);
    });

    testWidgets('toggling readOnly updates the gate at runtime', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();

      Widget build(bool readOnly) => MaterialApp(
        home: Scaffold(
          body: MathField(
            controller: controller,
            focusNode: focus,
            readOnly: readOnly,
          ),
        ),
      );

      await tester.pumpWidget(build(false));
      focus.requestFocus();
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.keyA);
      check(controller.latex).equals('xa');

      await tester.pumpWidget(build(true));
      await _press(tester, LogicalKeyboardKey.keyB);
      check(controller.latex).equals('xa');
    });
  });

  group('readOnly keeps non-mutating input', () {
    testWidgets('caret movement, selection and copy still work', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'ab');
      final clipboard = InMemoryMathClipboard();
      await _pumpField(tester, controller, clipboard: clipboard);
      final before = controller.latex;

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      check(controller.selection.extent.offset).equals(1);

      await _press(tester, LogicalKeyboardKey.arrowLeft, shift: true);
      check(controller.selection.isCollapsed).isFalse;
      check(controller.selection.base.offset).equals(1);
      check(controller.selection.extent.offset).equals(0);

      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.selectedLatex).equals('ab');

      await _press(
        tester,
        LogicalKeyboardKey.keyC,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(clipboard.read()).equals('ab');
      check(controller.latex).equals(before);
    });

    testWidgets('Home, End and structural Tab still move the caret', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      await _pumpField(tester, controller);
      final fraction = controller.document.root.children.single;
      final before = controller.latex;

      await _press(tester, LogicalKeyboardKey.home);
      check(controller.selection.extent).equals(MathPosition(offset: 0));
      await _press(tester, LogicalKeyboardKey.end);
      check(controller.selection.extent).equals(MathPosition(offset: 1));

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      check(controller.selection.extent.slotPath)
          .deepEquals(<SlotSegment>[SlotSegment(fraction.id, 1)]);
      check(controller.selection.extent.offset).equals(1);
      await _press(tester, LogicalKeyboardKey.tab);
      check(controller.selection.extent).equals(MathPosition(offset: 1));

      await _press(tester, LogicalKeyboardKey.home);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      check(controller.selection.extent.slotPath)
          .deepEquals(<SlotSegment>[SlotSegment(fraction.id, 0)]);
      check(controller.selection.extent.offset).equals(0);
      await _press(tester, LogicalKeyboardKey.end);
      check(controller.selection.extent.offset).equals(1);
      await _press(tester, LogicalKeyboardKey.end);
      check(controller.selection.extent).equals(MathPosition(offset: 1));
      check(controller.latex).equals(before);
    });

    testWidgets('pointer tap and drag selection still work', (tester) async {
      final controller = MathEditingController(initialLatex: 'ab');
      await _pumpField(tester, controller);
      final box = tester.renderObject<RenderMathEditableBox>(
        find.byType(RenderMathEditable),
      );
      final before = controller.latex;

      final atoms = box.hitMap.hitBoxes
          .where((hit) => !hit.ref.isRoot && hit.ref.slotIndex == null)
          .toList();
      final start = box.localToGlobal(
        Offset(atoms.first.rect.left + 1, atoms.first.rect.center.dy),
      );
      await tester.tapAt(start);
      await tester.pump();
      check(controller.selection.isCollapsed).isTrue;

      final target = box.localToGlobal(
        Offset(atoms.last.rect.right - 1, atoms.last.rect.center.dy),
      );
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(start + (target - start) * 0.5);
      await tester.pump();
      await gesture.moveTo(target);
      await gesture.up();
      await tester.pump();
      check(controller.selection.isCollapsed).isFalse;
      check(controller.latex).equals(before);
    });
  });

  group('shared controller read-only field', () {
    testWidgets('standalone keyboard obeys the focused read-only field', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'x');
      final editable = FocusNode();
      final readOnly = FocusNode();
      addTearDown(editable.dispose);
      addTearDown(readOnly.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                SizedBox(
                  height: 80,
                  child: MathField(
                    controller: controller,
                    focusNode: editable,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
                SizedBox(
                  height: 80,
                  child: MathField(
                    controller: controller,
                    focusNode: readOnly,
                    readOnly: true,
                    keyboardType: MathKeyboardType.none,
                  ),
                ),
                MathKeyboard(controller: controller),
              ],
            ),
          ),
        ),
      );
      editable.requestFocus();
      await tester.pump();
      readOnly.requestFocus();
      await tester.pump();

      await tester.tap(_key('7'));
      await tester.pump();

      check(controller.latex).equals('x');
    });

    testWidgets('double-tap raw editing is blocked in a read-only field', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\mathbf{x}');
      addTearDown(controller.dispose);
      await _pumpSharedFields(tester, controller);
      final raw = controller.document.root.children.single as RawLatexNode;
      final box = _boxOf(tester, const Key('read-only'));
      final hits = box.hitMap.hitBoxes.where((hit) => hit.ref.nodeId == raw.id);
      final point = hits.isEmpty
          ? box.localToGlobal(box.size.center(Offset.zero))
          : box.localToGlobal(hits.first.rect.center);

      await tester.tapAt(point);
      await tester.pump();
      await tester.tapAt(point);
      await tester.pump();
      await tester.pump();

      check(controller.document.root.children.single).isA<RawLatexNode>();
    });

    testWidgets('read-only semantics expose no cut or paste', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: 'x');
      addTearDown(controller.dispose);
      await _pumpSharedFields(tester, controller);

      final node = tester.getSemantics(
        find.descendant(
          of: find.byKey(const Key('read-only')),
          matching: find.byKey(const ValueKey<String>('math-field-semantics')),
        ),
      );
      final data = node.getSemanticsData();
      check(data.hasAction(SemanticsAction.cut)).isFalse;
      check(data.hasAction(SemanticsAction.paste)).isFalse;
      handle.dispose();
    });
  });

  group('read-only blur never mutates', () {
    testWidgets('blurring a read-only field does not commit a typed name', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'sin');
      addTearDown(controller.dispose);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var changes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                MathField(
                  controller: controller,
                  focusNode: focus,
                  readOnly: true,
                  keyboardType: MathKeyboardType.none,
                  onChanged: (_) => changes++,
                ),
                const TextField(),
              ],
            ),
          ),
        ),
      );
      check(controller.latex).equals('sin');

      await tester.tap(find.byType(MathField));
      await tester.pump();
      check(focus.hasFocus).isTrue;

      await tester.tap(find.byType(TextField));
      await tester.pump();

      check(focus.hasFocus).isFalse;
      check(controller.latex).equals('sin');
      check(changes).equals(0);
    });

    testWidgets(
      'moving focus from a read-only to an editable field does not commit',
      (tester) async {
        final controller = MathEditingController(initialLatex: 'sin');
        addTearDown(controller.dispose);
        final readOnlyFocus = FocusNode();
        final editableFocus = FocusNode();
        addTearDown(readOnlyFocus.dispose);
        addTearDown(editableFocus.dispose);
        var changes = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  MathField(
                    key: const Key('read-only'),
                    controller: controller,
                    focusNode: readOnlyFocus,
                    readOnly: true,
                    keyboardType: MathKeyboardType.none,
                    onChanged: (_) => changes++,
                  ),
                  MathField(
                    key: const Key('editable'),
                    controller: controller,
                    focusNode: editableFocus,
                    keyboardType: MathKeyboardType.none,
                    onChanged: (_) => changes++,
                  ),
                ],
              ),
            ),
          ),
        );

        final readOnlyBox = _boxOf(tester, const Key('read-only'));
        final caret = readOnlyBox.hitMap.caretRect(controller.selection.extent);
        await tester.tapAt(readOnlyBox.localToGlobal(caret.center));
        await tester.pump();
        check(readOnlyFocus.hasFocus).isTrue;

        final editableBox = _boxOf(tester, const Key('editable'));
        final editableCaret = editableBox.hitMap.caretRect(
          controller.selection.extent,
        );
        await tester.tapAt(editableBox.localToGlobal(editableCaret.center));
        await tester.pump();

        check(editableFocus.hasFocus).isTrue;
        check(controller.latex).equals('sin');
        check(changes).equals(0);
      },
    );
  });
}
