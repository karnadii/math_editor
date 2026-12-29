import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/input/raw_latex_editing.dart';
import 'package:flutter_math_editor/src/input/text_input_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        MathDocument,
        MathPosition,
        MathSelection,
        MathSlot,
        RawLatexNode,
        SlotSegment,
        TextNode;

TextEditingValue _value(
  String text, {
  int? caret,
  TextRange composing = TextRange.empty,
}) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: caret ?? text.length),
  composing: composing,
);

Future<void> _pumpSystemField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
}

Future<void> _caretEndOfText(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final text = controller.document.root.children.whereType<TextNode>().single;
  controller.selection = MathSelection.collapsed(
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
      offset: text.body.length,
    ),
  );
  await tester.pump();
}

/// Commits [committed] into a `\text{caf}` field at the body end through a
/// composing preview followed by the collapse, exactly as Gboard reports a
/// dead-key/long-press accent.
Future<void> _commitAccented(
  WidgetTester tester,
  MathEditingController controller,
  String committed, {
  required TextRange previewRange,
}) async {
  tester.testTextInput.updateEditingValue(
    _value(committed, caret: committed.length, composing: previewRange),
  );
  await tester.pump();
  check(controller.latex).equals(r'\text{caf}');

  tester.testTextInput.updateEditingValue(
    _value(committed, caret: committed.length),
  );
  await tester.pump();
}

void main() {
  group('composing backspace deletes committed text', () {
    testWidgets('NFC e-acute: composing Backspace after commit deletes it', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{caf}');
      await _pumpSystemField(tester, controller);
      await _caretEndOfText(tester, controller);
      await _commitAccented(
        tester,
        controller,
        'café',
        previewRange: const TextRange(start: 3, end: 4),
      );
      check(controller.latex).equals(r'\text{café}');

      // Backspace while Gboard still reports a composing range over the
      // word: the platform buffer loses the accented grapheme.
      tester.testTextInput.updateEditingValue(
        _value('caf', caret: 3, composing: const TextRange(start: 0, end: 3)),
      );
      await tester.pump();

      check(controller.latex).equals(r'\text{caf}');
    });

    testWidgets('NFD e-acute grapheme: composing Backspace deletes it', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{caf}');
      await _pumpSystemField(tester, controller);
      await _caretEndOfText(tester, controller);
      await _commitAccented(
        tester,
        controller,
        'cafe\u0301',
        previewRange: const TextRange(start: 3, end: 5),
      );

      tester.testTextInput.updateEditingValue(
        _value('caf', caret: 3, composing: const TextRange(start: 0, end: 3)),
      );
      await tester.pump();

      check(controller.latex).equals(r'\text{caf}');
    });

    testWidgets('ASCII: composing Backspace after commit deletes', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{caf}');
      await _pumpSystemField(tester, controller);
      await _caretEndOfText(tester, controller);
      await _commitAccented(
        tester,
        controller,
        'cafe',
        previewRange: const TextRange(start: 3, end: 4),
      );
      check(controller.latex).equals(r'\text{cafe}');

      tester.testTextInput.updateEditingValue(
        _value('caf', caret: 3, composing: const TextRange(start: 0, end: 3)),
      );
      await tester.pump();

      check(controller.latex).equals(r'\text{caf}');
    });

    testWidgets('end-anchored composing deletion deletes the last grapheme', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{café}');
      await _pumpSystemField(tester, controller);
      await _caretEndOfText(tester, controller);

      // The scoped plain-body mirror loses its last grapheme directly.
      tester.testTextInput.updateEditingValue(
        _value('caf', caret: 3, composing: const TextRange(start: 0, end: 3)),
      );
      await tester.pump();

      check(controller.latex).equals(r'\text{caf}');
    });

    testWidgets('Backspace of an uncommitted preview changes nothing', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{caf}');
      await _pumpSystemField(tester, controller);
      await _caretEndOfText(tester, controller);

      tester.testTextInput.updateEditingValue(
        _value('café', caret: 4, composing: const TextRange(start: 3, end: 4)),
      );
      await tester.pump();
      check(controller.latex).equals(r'\text{caf}');

      // Deletes only the preview grapheme; nothing committed is touched.
      tester.testTextInput.updateEditingValue(
        _value('caf', caret: 3, composing: const TextRange(start: 0, end: 3)),
      );
      await tester.pump();

      check(controller.latex).equals(r'\text{caf}');
    });

    testWidgets('a composing replacement preview is still deferred', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{cafe}');
      await _pumpSystemField(tester, controller);
      await _caretEndOfText(tester, controller);

      // Candidate replaces the committed `e` with `é`: not a pure deletion,
      // so the preview must not land until the composition collapses.
      tester.testTextInput.updateEditingValue(
        _value('café', caret: 4, composing: const TextRange(start: 3, end: 4)),
      );
      await tester.pump();
      check(controller.latex).equals(r'\text{cafe}');

      tester.testTextInput.updateEditingValue(_value('café', caret: 4));
      await tester.pump();
      check(controller.latex).equals(r'\text{café}');
    });
  });

  test('raw source: composing Backspace deletes committed source', () {
    const source = 'e\u0301+👩‍💻';
    final controller = MathEditingController();
    final raw = RawLatexNode(id: 'raw', latex: source);
    controller.value = EditorState(
      document: MathDocument(root: MathSlot([raw])),
      selection: MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      ),
    );
    final session = RawLatexEditSession.start(
      state: controller.value,
      nodeId: raw.id,
      ids: controller.ids,
    )!;
    check(
      ControllerHostBinding.of(controller)
          .beginTransientEdit(session.transientState),
    ).isTrue;
    controller.selection = MathSelection.collapsed(
      MathPosition(slotPath: session.textPath, offset: 1),
    );
    final bridge = MathTextInputBridge(
      controller: controller,
      rawSession: () => session,
    );
    bridge.syncPlatformState();

    // A preview insertion is still ignored.
    bridge.updateEditingValue(
      TextEditingValue(
        text: '${source}x',
        selection: TextSelection.collapsed(offset: source.length + 1),
        composing: TextRange(start: source.length, end: source.length + 1),
      ),
    );
    check(session.sourceIn(controller.value)).equals(source);

    // A Backspace reported mid-composition deletes the committed grapheme.
    bridge.updateEditingValue(
      TextEditingValue(
        text: '+👩‍💻',
        selection: const TextSelection.collapsed(offset: 0),
        composing: const TextRange(start: 0, end: 1),
      ),
    );
    check(session.sourceIn(controller.value)).equals('+👩‍💻');
    check(bridge.composing).equals(TextRange.empty);
  });
}
