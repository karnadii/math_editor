/// While the caret is inside a `\text{…}` body — in any
/// surrounding document, not only a single-`\text{…}` one — the platform
/// mirror is that body's plain text with the real selection mapped onto it,
/// and granular text deltas land at their exact reported offsets. Crossing
/// the text boundary switches the platform buffer (config + editing state)
/// between the plain body and the whole-document math mirror.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show
        SystemChannels,
        TextEditingDeltaDeletion,
        TextEditingDeltaInsertion,
        TextEditingDeltaNonTextUpdate,
        TextEditingDeltaReplacement,
        TextRange,
        TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/input/command_mode_controller.dart'
    show CommandModeController;
import 'package:flutter_math_editor/src/input/raw_latex_editing.dart'
    show RawLatexEditSession;
import 'package:flutter_math_editor/src/input/text_input_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart' show findCommandBuffer;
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

typedef _LocatedTextNode = ({TextNode node, List<SlotSegment> path});

/// Every text node in [document], with the slot path of its body.
List<_LocatedTextNode> _textNodes(MathDocument document) {
  final found = <_LocatedTextNode>[];
  void visit(MathSlot slot, List<SlotSegment> path) {
    for (final child in slot.children) {
      if (child is TextNode) {
        found.add((
          node: child,
          path: <SlotSegment>[...path, SlotSegment(child.id, 0)],
        ));
      }
      for (var i = 0; i < child.slots.length; i++) {
        visit(child.slots[i], <SlotSegment>[...path, SlotSegment(child.id, i)]);
      }
    }
  }

  visit(document.root, const <SlotSegment>[]);
  return found;
}

Future<void> _pumpSystemField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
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

Future<void> _moveCaret(
  MathEditingController controller,
  _LocatedTextNode located,
  int offset,
) async {
  controller.selection = MathSelection.collapsed(
    MathPosition(slotPath: located.path, offset: offset),
  );
}

String _platformText(WidgetTester tester) =>
    tester.testTextInput.editingState!['text']! as String;

(int, int) _platformSelection(WidgetTester tester) {
  final state = tester.testTextInput.editingState!;
  return (state['selectionBase']! as int, state['selectionExtent']! as int);
}

/// A direct bridge whose diff baseline is the scoped plain body.
MathTextInputBridge _bridgeInText(
  MathEditingController controller,
  _LocatedTextNode located, {
  int offset = 0,
}) {
  controller.selection = MathSelection.collapsed(
    MathPosition(slotPath: located.path, offset: offset),
  );
  return MathTextInputBridge(controller: controller)..syncPlatformState();
}

void main() {
  group('mode-scoped \\text{} mirror', () {
    testWidgets('mixed document mirrors only the text body', (tester) async {
      final controller = MathEditingController(initialLatex: r'x+\text{hello}');
      await _pumpSystemField(tester, controller);
      final located = _textNodes(controller.document).single;

      await _moveCaret(controller, located, 2);
      await tester.pump();

      check(_platformText(tester)).equals('hello');
      check(_platformSelection(tester)).equals((2, 2));

      // Leaving the body switches back to the whole-document mirror.
      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await tester.pump();
      check(_platformText(tester)).equals(r'x+\text{hello}');
    });

    testWidgets('nested fraction mirrors only the numerator text', (
      tester,
    ) async {
      final controller = MathEditingController(
        initialLatex: r'\frac{\text{hi}}{2}',
      );
      await _pumpSystemField(tester, controller);
      final located = _textNodes(controller.document).single;

      await _moveCaret(controller, located, 1);
      await tester.pump();

      check(_platformText(tester)).equals('hi');
      check(_platformSelection(tester)).equals((1, 1));
    });

    test('a real selection inside the body maps to UTF-16 offsets', () {
      final controller = MathEditingController(initialLatex: r'x+\text{hello}');
      final located = _textNodes(controller.document).single;
      controller.selection = MathSelection(
        base: MathPosition(slotPath: located.path, offset: 1),
        extent: MathPosition(slotPath: located.path, offset: 4),
      );
      final bridge = MathTextInputBridge(controller: controller);

      final value = bridge.currentTextEditingValue;
      check(value.text).equals('hello');
      check(value.selection.baseOffset).equals(1);
      check(value.selection.extentOffset).equals(4);
    });

    test('emoji graphemes map by UTF-16 code units, never split', () {
      const body = 'a👩‍💻b';
      final controller = MathEditingController(initialLatex: 'x+\\text{$body}');
      final located = _textNodes(controller.document).single;
      final bridge = MathTextInputBridge(controller: controller);

      controller.selection = MathSelection.collapsed(
        MathPosition(slotPath: located.path, offset: 1),
      );
      check(bridge.currentTextEditingValue.text).equals(body);
      check(bridge.currentTextEditingValue.selection.extentOffset).equals(1);
      controller.selection = MathSelection.collapsed(
        MathPosition(slotPath: located.path, offset: located.node.body.length),
      );
      check(bridge.currentTextEditingValue.selection.extentOffset)
          .equals(body.length);
    });
  });

  group('delta insertions and replacements in a text body', () {
    test('an ambiguous `a` inserted into `aaa` lands at offset 1', () {
      final controller = MathEditingController(initialLatex: r'x+\text{aaa}');
      final located = _textNodes(controller.document).single;
      final bridge = _bridgeInText(controller, located, offset: 1);

      bridge.updateEditingValueWithDeltas(<TextEditingDeltaInsertion>[
        const TextEditingDeltaInsertion(
          oldText: 'aaa',
          textInserted: 'a',
          insertionOffset: 1,
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange.empty,
        ),
      ]);

      check(controller.latex).equals(r'x+\text{aaaa}');
      check(controller.selection.extent.slotPath).deepEquals(located.path);
      check(controller.selection.extent.offset).equals(2);
    });

    test('a Gboard suggestion replacement rewrites the body range', () {
      final controller = MathEditingController(initialLatex: r'x+\text{teh}');
      final located = _textNodes(controller.document).single;
      final bridge = _bridgeInText(controller, located, offset: 3);

      bridge.updateEditingValueWithDeltas(<TextEditingDeltaReplacement>[
        const TextEditingDeltaReplacement(
          oldText: 'teh',
          replacementText: 'the',
          replacedRange: TextRange(start: 0, end: 3),
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange.empty,
        ),
      ]);

      check(controller.latex).equals(r'x+\text{the}');
      check(controller.selection.extent.offset).equals(3);
    });

    test('a deletion delta removes exactly the reported range', () {
      final controller = MathEditingController(initialLatex: r'x+\text{hello}');
      final located = _textNodes(controller.document).single;
      final bridge = _bridgeInText(controller, located, offset: 5);

      bridge.updateEditingValueWithDeltas(<TextEditingDeltaDeletion>[
        const TextEditingDeltaDeletion(
          oldText: 'hello',
          deletedRange: TextRange(start: 1, end: 4),
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange.empty,
        ),
      ]);

      check(controller.latex).equals(r'x+\text{ho}');
      check(controller.selection.extent.offset).equals(1);
    });
  });

  group('delta composing and selection handling in a text body', () {
    test('a composing preview is deferred; a composing deletion applies', () {
      final controller = MathEditingController(initialLatex: r'x+\text{teh}');
      final located = _textNodes(controller.document).single;
      final bridge = _bridgeInText(controller, located, offset: 3);

      // Preview insertion while composing: the body is untouched.
      bridge.updateEditingValueWithDeltas(<TextEditingDeltaInsertion>[
        const TextEditingDeltaInsertion(
          oldText: 'teh',
          textInserted: 'x',
          insertionOffset: 3,
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 3, end: 4),
        ),
      ]);
      check(controller.latex).equals(r'x+\text{teh}');
      check(bridge.composing).equals(const TextRange(start: 3, end: 4));

      // Backspace reported with a composing range still active deletes the
      // committed last grapheme at once.
      bridge.updateEditingValueWithDeltas(<TextEditingDeltaDeletion>[
        const TextEditingDeltaDeletion(
          oldText: 'teh',
          deletedRange: TextRange(start: 2, end: 3),
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      ]);
      check(controller.latex).equals(r'x+\text{te}');
      check(bridge.composing).equals(TextRange.empty);
    });

    test('NonTextUpdate preserves a real selection; replace uses it', () {
      final controller = MathEditingController(initialLatex: r'x+\text{hello}');
      final located = _textNodes(controller.document).single;
      final bridge = _bridgeInText(controller, located, offset: 5);

      bridge.updateEditingValueWithDeltas(<TextEditingDeltaNonTextUpdate>[
        const TextEditingDeltaNonTextUpdate(
          oldText: 'hello',
          selection: TextSelection(baseOffset: 1, extentOffset: 4),
          composing: TextRange.empty,
        ),
      ]);
      check(controller.selection.base.slotPath).deepEquals(located.path);
      check(controller.selection.base.offset).equals(1);
      check(controller.selection.extent.offset).equals(4);
      check(bridge.currentTextEditingValue.selection.baseOffset).equals(1);
      check(bridge.currentTextEditingValue.selection.extentOffset).equals(4);

      bridge.updateEditingValueWithDeltas(<TextEditingDeltaReplacement>[
        const TextEditingDeltaReplacement(
          oldText: 'hello',
          replacementText: 'i',
          replacedRange: TextRange(start: 1, end: 4),
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange.empty,
        ),
      ]);
      check(controller.latex).equals(r'x+\text{hio}');
      check(controller.selection.isCollapsed).isTrue;
      check(controller.selection.extent.offset).equals(2);
    });
  });

  group('deltas in math/command and raw modes', () {
    test('math insertions are smart; deletions trim the command buffer', () {
      final controller = MathEditingController();
      final mode = CommandModeController(controller);
      var resyncs = 0;
      final bridge = MathTextInputBridge(
        controller: controller,
        onCommittedCharacter: mode.handleCharacter,
        onBackspace: mode.handleBackspace,
        onMirrorResync: () => resyncs++,
      )..syncPlatformState();

      var platformText = '';
      for (final character in r'\frac'.split('')) {
        bridge.updateEditingValueWithDeltas(<TextEditingDeltaInsertion>[
          TextEditingDeltaInsertion(
            oldText: platformText,
            textInserted: character,
            insertionOffset: platformText.length,
            selection: TextSelection.collapsed(
              offset: platformText.length + character.length,
            ),
            composing: TextRange.empty,
          ),
        ]);
        platformText += character;
      }
      check(findCommandBuffer(controller.value)?.buffer).equals('frac');

      bridge.updateEditingValueWithDeltas(<TextEditingDeltaDeletion>[
        TextEditingDeltaDeletion(
          oldText: platformText,
          deletedRange: TextRange(
            start: platformText.length - 1,
            end: platformText.length,
          ),
          selection: TextSelection.collapsed(offset: platformText.length - 1),
          composing: TextRange.empty,
        ),
      ]);
      check(findCommandBuffer(controller.value)?.buffer).equals('fra');
      check(resyncs).equals(0);
    });

    test('raw deltas edit the source buffer at exact offsets', () {
      const source = 'ab';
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
      )..syncPlatformState();

      bridge.updateEditingValueWithDeltas(<TextEditingDeltaInsertion>[
        const TextEditingDeltaInsertion(
          oldText: source,
          textInserted: 'x',
          insertionOffset: 1,
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange.empty,
        ),
      ]);
      check(session.sourceIn(controller.value)).equals('axb');

      bridge.updateEditingValueWithDeltas(<TextEditingDeltaDeletion>[
        const TextEditingDeltaDeletion(
          oldText: 'axb',
          deletedRange: TextRange(start: 1, end: 2),
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange.empty,
        ),
      ]);
      check(session.sourceIn(controller.value)).equals(source);
    });
  });

  group('crossing the text boundary resyncs the platform buffer', () {
    testWidgets('updateConfig and setEditingState switch the mirror', (
      tester,
    ) async {
      final methods = <String>[];
      final states = <Map<Object?, Object?>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.textInput,
        (call) async {
          methods.add(call.method);
          if (call.method == 'TextInput.setEditingState') {
            states.add(call.arguments as Map<Object?, Object?>);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.textInput,
          null,
        ),
      );

      final controller = MathEditingController(
        initialLatex: r'\text{one}+\text{two}',
      );
      await _pumpSystemField(tester, controller);
      final located = _textNodes(controller.document);
      check(states.last['text']).equals(r'\text{one}+\text{two}');

      // Entering the first body: config toggle + plain-body mirror.
      await _moveCaret(controller, located[0], 1);
      await tester.pump();
      check(methods).contains('TextInput.updateConfig');
      check(states.last['text']).equals('one');
      check(states.last['selectionBase']).equals(1);
      final stateCount = states.length;
      final configCount = methods
          .where((m) => m == 'TextInput.updateConfig')
          .length;

      // Moving into a different text node switches the mirror again, even
      // though the suggestions flag does not change.
      await _moveCaret(controller, located[1], 2);
      await tester.pump();
      check(states.length).isGreaterThan(stateCount);
      check(states.last['text']).equals('two');
      check(states.last['selectionExtent']).equals(2);
      check(methods.where((m) => m == 'TextInput.updateConfig').length)
          .isGreaterThan(configCount);

      // Leaving text mode restores the whole-document mirror.
      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await tester.pump();
      check(states.last['text']).equals(r'\text{one}+\text{two}');
    });

    testWidgets('the connection enables the delta model', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      await _pumpSystemField(tester, controller);
      check(tester.testTextInput.setClientArgs!['enableDeltaModel'])
          .equals(true);
    });
  });
}
