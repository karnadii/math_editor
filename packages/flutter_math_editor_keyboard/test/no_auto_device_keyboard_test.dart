/// The device keyboard is never raised implicitly in `custom` mode.
///
/// A caret inside a `\text{}` body and an active raw-LaTeX source session both
/// used to resolve to the system keyboard, which hid the hosted math keyboard
/// and called `TextInput.show()`. The math keyboard now stays visible and its
/// keys edit the text body / source buffer instead.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor/editor_internals.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show ChemistryNode, MathPosition, MathSelection, SlotSegment, TextNode;

import 'input/raw_latex_test_support.dart'
    show doubleTapRaw, firstRaw, sourceOf;
import 'support/keyboard_pages.dart';

/// Pumps a hosted custom field, focuses it and lets the keyboard slide in.
Future<MathEditingController> _pumpHosted(
  WidgetTester tester, {
  String initialLatex = '',
  MathKeyboardType keyboardType = MathKeyboardType.custom,
  bool allowDeviceKeyboard = true,
  bool allowTextKeyboard = true,
  FocusNode? focusNode,
}) async {
  final controller = MathEditingController(initialLatex: initialLatex);
  final focus = focusNode ?? FocusNode();
  if (focusNode == null) addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        allowDeviceKeyboard: allowDeviceKeyboard,
        allowTextKeyboard: allowTextKeyboard,
        child: Scaffold(
          body: MathField(
            controller: controller,
            focusNode: focus,
            keyboardType: keyboardType,
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return controller;
}

/// The semantics node of one engine key, by its spoken label.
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

Future<void> _tapTab(WidgetTester tester, String tabId) async {
  await showPage(tester, tabId, settles: false);
  await tester.pump();
}

Future<void> _tapKey(WidgetTester tester, String label) async {
  await tester.tap(_key(label));
  await tester.pump();
}

/// A caret position inside the first text node's body.
MathPosition _caretInsideFirstText(
  MathEditingController controller, {
  int offset = 1,
}) {
  final text = controller.document.root.children.whereType<TextNode>().single;
  return MathPosition(
    slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
    offset: offset,
  );
}

void main() {
  testWidgets(r'a caret in \text{} keeps the hosted keyboard and no system '
      'keyboard', (tester) async {
    final controller = await _pumpHosted(tester, initialLatex: r'\text{hi}+1');
    controller.selection = MathSelection.collapsed(
      _caretInsideFirstText(controller),
    );
    await tester.pump();

    check(tester.testTextInput.isVisible).equals(false);
    final inputType =
        tester.testTextInput.setClientArgs!['inputType']
            as Map<String, dynamic>;
    check(inputType['name']).equals('TextInputType.none');
    expect(find.byType(MathKeyboard), findsOneWidget);
  });

  testWidgets('double-tapping a raw node keeps the hosted keyboard and no '
      'system keyboard', (tester) async {
    final controller = await _pumpHosted(tester, initialLatex: r'\mathbb{R}');
    final raw = firstRaw(controller);
    await doubleTapRaw(tester, raw);

    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
    check(tester.testTextInput.isVisible).equals(false);
    expect(find.byType(MathKeyboard), findsOneWidget);
  });

  testWidgets('virtual keys insert literal text into a text body', (
    tester,
  ) async {
    final controller = await _pumpHosted(
      tester,
      initialLatex: r'\text{hi}+1',
      allowTextKeyboard: false,
    );
    controller.selection = MathSelection.collapsed(
      _caretInsideFirstText(controller),
    );
    await tester.pump();

    await _tapTab(tester, 'abc');
    await _tapKey(tester, 'x');
    check(controller.latex).equals(r'\text{hxi}+1');
    check(controller.selection.extent.offset).equals(2);

    await _tapTab(tester, '123');
    await _tapKey(tester, '7');
    check(controller.latex).equals(r'\text{hx7i}+1');
  });

  testWidgets('virtual keys edit a raw source session and Enter commits', (
    tester,
  ) async {
    final controller = await _pumpHosted(tester, initialLatex: r'\mathbb{R}');
    final raw = firstRaw(controller);
    await doubleTapRaw(tester, raw);

    await _tapTab(tester, 'abc');
    // The whole source starts selected, so the first key replaces it.
    await _tapKey(tester, 'x');
    check(sourceOf(controller, raw.id)).equals('x');
    await _tapKey(tester, 'y');
    check(sourceOf(controller, raw.id)).equals('xy');
    await _tapKey(tester, 'Backspace');
    check(sourceOf(controller, raw.id)).equals('x');

    await _tapKey(tester, 'Enter');
    check(ControllerHostBinding.of(controller).hasTransientEdit).equals(false);
    check(controller.latex).equals('x');
  });

  testWidgets('double-tapping a chemistry node keeps the hosted keyboard and '
      'no system keyboard', (tester) async {
    final controller = await _pumpHosted(
      tester,
      initialLatex: r'\ce{2H2 + O2 -> 2H2O}',
    );
    final chemistry = controller.document.root.children.single as ChemistryNode;
    final box = tester.renderObject<RenderMathEditableBox>(
      find
          .descendant(
            of: find.byType(MathField),
            matching: find.byType(RenderMathEditable),
          )
          .first,
    );
    final hits = box.hitMap.hitBoxes.where(
      (hit) => hit.ref.nodeId == chemistry.id && !hit.ref.isRoot,
    );
    final point = box.localToGlobal(
      hits.isEmpty
          ? Offset(box.size.width / 2, box.size.height / 2)
          : hits.first.rect.center,
    );
    await tester.tapAt(point);
    await tester.pump();
    await tester.tapAt(point);
    await tester.pump();
    await tester.pump();

    check(ControllerHostBinding.of(controller).hasTransientEdit).equals(true);
    check(tester.testTextInput.isVisible).equals(false);
    expect(find.byType(MathKeyboard), findsOneWidget);
  });

  testWidgets('virtual keys edit at a mid-body caret in a lone text node', (
    tester,
  ) async {
    final controller = await _pumpHosted(
      tester,
      initialLatex: r'\text{hi}',
      allowTextKeyboard: false,
    );
    controller.selection = MathSelection.collapsed(
      _caretInsideFirstText(controller),
    );
    await tester.pump();

    await _tapTab(tester, 'abc');
    await _tapKey(tester, 'x');
    // The caret stays between h and i; the edit is not moved to the mirror end.
    check(controller.latex).equals(r'\text{hxi}');
    check(controller.selection.extent.offset).equals(2);

    await _tapKey(tester, 'Backspace');
    check(controller.latex).equals(r'\text{hi}');
    check(controller.selection.extent.offset).equals(1);
  });

  testWidgets('a structure key leaves the text body before inserting', (
    tester,
  ) async {
    final controller = await _pumpHosted(tester, initialLatex: r'\text{hi}');
    controller.selection = MathSelection.collapsed(
      _caretInsideFirstText(controller),
    );
    await tester.pump();

    await _tapTab(tester, '123');
    await _tapKey(tester, 'Square root, long-press for Nth root');

    check(controller.latex).equals(r'\text{hi}\sqrt{}');
    check(controller.isInTextMode).equals(false);
    expect(find.byType(MathKeyboard), findsOneWidget);
  });

  testWidgets('character-like structure keys stay literal in a text body', (
    tester,
  ) async {
    final controller = await _pumpHosted(
      tester,
      initialLatex: r'\text{hi}',
      allowTextKeyboard: false,
    );
    controller.selection = MathSelection.collapsed(
      _caretInsideFirstText(controller),
    );
    await tester.pump();

    await _tapTab(tester, '123');
    await _tapKey(tester, 'Fraction');
    check(controller.latex).equals(r'\text{h/i}');
    check(controller.isInTextMode).equals(true);

    // `^` is special in LaTeX text, so the codec escapes it; it stays one
    // literal text symbol rather than opening a script.
    await _tapKey(tester, 'Power, long-press for Subscript');
    check(controller.latex).equals(r'\text{h/\textasciicircum{}i}');
    check(controller.isInTextMode).equals(true);
  });

  testWidgets('a command key leaves the text body before inserting', (
    tester,
  ) async {
    final controller = await _pumpHosted(tester, initialLatex: r'\text{hi}');
    controller.selection = MathSelection.collapsed(
      _caretInsideFirstText(controller),
    );
    await tester.pump();

    await _tapTab(tester, '123');
    await _tapKey(tester, 'pi');

    check(controller.latex).equals(r'\text{hi}\pi');
    check(controller.isInTextMode).equals(false);
    expect(find.byType(MathKeyboard), findsOneWidget);
  });

  testWidgets('the header button switches to the device keyboard and the '
      'strip restores the math keyboard', (tester) async {
    await _pumpHosted(tester);
    expect(find.byType(MathKeyboard), findsOneWidget);
    check(tester.testTextInput.isVisible).equals(false);

    await tester.tap(
      find.byKey(const ValueKey<String>('math-keyboard-device')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    check(tester.testTextInput.isVisible).equals(true);
    final inputType =
        tester.testTextInput.setClientArgs!['inputType']
            as Map<String, dynamic>;
    check(inputType['name']).equals('TextInputType.text');
    expect(find.byType(MathKeyboard), findsNothing);
    final back = find.byKey(
      const ValueKey<String>('math-keyboard-device-back'),
    );
    expect(back, findsOneWidget);

    await tester.tap(back);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    check(tester.testTextInput.isVisible).equals(false);
    expect(find.byType(MathKeyboard), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('math-keyboard-device-back')),
      findsNothing,
    );
  });

  testWidgets('allowDeviceKeyboard: false hides the switch button', (
    tester,
  ) async {
    await _pumpHosted(tester, allowDeviceKeyboard: false);
    expect(
      find.byKey(const ValueKey<String>('math-keyboard-device')),
      findsNothing,
    );
    expect(find.byType(MathKeyboard), findsOneWidget);
  });

  testWidgets('an explicit MathKeyboardType.system field keeps the device '
      'keyboard', (tester) async {
    final controller = await _pumpHosted(
      tester,
      initialLatex: r'\text{hi}+1',
      keyboardType: MathKeyboardType.system,
    );

    check(tester.testTextInput.isVisible).equals(true);
    expect(find.byType(MathKeyboard), findsNothing);

    controller.selection = MathSelection.collapsed(
      _caretInsideFirstText(controller),
    );
    await tester.pump();
    check(tester.testTextInput.isVisible).equals(true);
    expect(find.byType(MathKeyboard), findsNothing);
  });

  testWidgets('the device keyboard stays the choice for the next focus', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await _pumpHosted(tester, focusNode: focus);
    await tester.tap(
      find.byKey(const ValueKey<String>('math-keyboard-device')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    check(tester.testTextInput.isVisible).equals(true);

    final back = find.byKey(
      const ValueKey<String>('math-keyboard-device-back'),
    );
    focus.unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(back, findsNothing);

    focus.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MathKeyboard), findsNothing);
    check(tester.testTextInput.isVisible).equals(true);

    // The strip above it leads back, and that stays too.
    await tester.tap(back);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MathKeyboard), findsOneWidget);
    check(tester.testTextInput.isVisible).equals(false);
    focus.unfocus();
    await tester.pump(const Duration(milliseconds: 300));
    focus.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MathKeyboard), findsOneWidget);
  });
}
