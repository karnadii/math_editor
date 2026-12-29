/// Speech navigation commands (speak block / parent / selection).
library;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction, SemanticsNode;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

FractionNode _fractionOf(MathDocument document) =>
    document.root.children.whereType<FractionNode>().first;

MathPosition _inNumerator(MathDocument document, int offset) {
  final fraction = _fractionOf(document);
  return MathPosition(slotPath: [SlotSegment(fraction.id, 0)], offset: offset);
}

void main() {
  group('SpokenMath block text', () {
    const spoken = SpokenMath();

    test('current block is the slot containing the caret', () {
      final document = LatexCodec.decode(r'\frac{x+1}{y}');
      check(spoken.currentBlockText(document, _inNumerator(document, 1)))
          .equals('x plus 1');
    });

    test('parent block is the whole owning construct', () {
      final document = LatexCodec.decode(r'\frac{x+1}{y}');
      check(spoken.parentBlockText(document, _inNumerator(document, 1)))
          .equals('fraction, x plus 1, over y, end fraction');
    });

    test('root caret speaks the whole document for both blocks', () {
      final document = LatexCodec.decode(r'\frac{x+1}{y}');
      final root = MathPosition(offset: 0);
      check(spoken.currentBlockText(document, root))
          .equals(spoken.verbalize(document));
      check(spoken.parentBlockText(document, root))
          .equals(spoken.verbalize(document));
    });

    test('current block inside \\text{} speaks the word, not letters', () {
      final document = LatexCodec.decode(r'\text{hi there}');
      final text = document.root.children.whereType<TextNode>().first;
      final position = MathPosition(
        slotPath: [SlotSegment(text.id, 0)],
        offset: 2,
      );
      check(spoken.currentBlockText(document, position)).equals('hi there');
      check(spoken.parentBlockText(document, position)).equals('hi there');
    });

    test('stale positions yield null', () {
      final document = LatexCodec.decode(r'\frac{x+1}{y}');
      final stale = MathPosition(
        slotPath: [SlotSegment('missing', 0)],
        offset: 0,
      );
      check(spoken.currentBlockText(document, stale)).isNull;
      check(spoken.parentBlockText(document, stale)).isNull;
    });

    test('selection text verbalizes only the selected nodes', () {
      final document = LatexCodec.decode('x+y+z');
      final selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 3),
      );
      check(spoken.selectionText(document, selection)).equals('x plus y');
      final collapsed = MathSelection.collapsed(MathPosition(offset: 1));
      check(spoken.selectionText(document, collapsed)).isNull;
    });

    test('verbosity and pronunciations apply to block text', () {
      final document = LatexCodec.decode(r'\frac{\pi}{x+1}');
      final brief = SpokenMath(
        verbosity: SpokenMathVerbosity.brief,
        pronunciations: const <String, String>{r'\pi': 'pee'},
      );
      check(brief.parentBlockText(document, _inNumerator(document, 0)))
          .equals('pee over x plus 1');
    });
  });

  group('controller speak surface', () {
    test('returns block and selection text without moving the caret', () {
      final controller = MathEditingController(initialLatex: r'\frac{x+1}{y}');
      addTearDown(controller.dispose);
      controller.selection = MathSelection.collapsed(
        _inNumerator(controller.document, 2),
      );
      final before = controller.selection;
      check(controller.speakCurrentBlock()).equals('x plus 1');
      check(controller.speakParentBlock())
          .equals('fraction, x plus 1, over y, end fraction');
      check(controller.speakSelection()).isNull;
      check(controller.selection).equals(before);
    });

    test('speakSelection speaks a non-collapsed selection', () {
      final controller = MathEditingController(initialLatex: 'x+y');
      addTearDown(controller.dispose);
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 3),
      );
      check(controller.speakSelection()).equals('x plus y');
    });
  });

  group('semantics speak actions', () {
    List<String> recordAnnouncements(WidgetTester tester) {
      final messages = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            dynamic message,
          ) async {
            if (message is Map && message['type'] == 'announce') {
              final data = message['data'] as Map;
              messages.add(data['message'] as String);
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      return messages;
    }

    SemanticsNode nodeFor(WidgetTester tester, Key fieldKey) =>
        tester.getSemantics(
          find.descendant(
            of: find.byKey(fieldKey),
            matching: find.byKey(
              const ValueKey<String>('math-field-semantics'),
            ),
          ),
        );

    void perform(SemanticsNode node, String label) {
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          CustomSemanticsAction(label: label),
        ),
      );
    }

    Future<MathEditingController> pumpField(
      WidgetTester tester, {
      required Key fieldKey,
      required String latex,
      required MathPosition Function(MathDocument document) caretIn,
      bool readOnly = false,
      FocusNode? focusNode,
    }) async {
      final controller = MathEditingController(initialLatex: latex);
      addTearDown(controller.dispose);
      final caret = caretIn(controller.document);
      controller.selection = MathSelection.collapsed(caret);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(
              key: fieldKey,
              controller: controller,
              focusNode: focusNode,
              readOnly: readOnly,
              keyboardType: MathKeyboardType.system,
            ),
          ),
        ),
      );
      await tester.pump();
      return controller;
    }

    testWidgets('announces blocks without moving the caret', (tester) async {
      final handle = tester.ensureSemantics();
      final messages = recordAnnouncements(tester);
      // Caret inside the numerator of \frac{x+1}{y}.
      const fieldKey = Key('field');
      final controller = await pumpField(
        tester,
        fieldKey: fieldKey,
        latex: r'\frac{x+1}{y}',
        caretIn: (doc) => _inNumerator(doc, 1),
      );
      final caret = controller.selection.extent;

      final node = nodeFor(tester, fieldKey);
      perform(node, 'Speak current block');
      await tester.pump();
      check(messages).contains('x plus 1');

      perform(node, 'Speak parent block');
      await tester.pump();
      check(messages).contains('fraction, x plus 1, over y, end fraction');

      // Collapsed selection: no announcement.
      messages.clear();
      perform(node, 'Speak selection');
      await tester.pump();
      check(messages).isEmpty;

      check(controller.selection.extent).equals(caret);
      handle.dispose();
    });

    testWidgets('a second field speaks its own block only', (tester) async {
      final handle = tester.ensureSemantics();
      final messages = recordAnnouncements(tester);

      final focusA = FocusNode();
      final focusB = FocusNode();
      addTearDown(focusA.dispose);
      addTearDown(focusB.dispose);

      final controllerA = MathEditingController(initialLatex: 'a+b');
      final controllerB = MathEditingController(initialLatex: r'\frac{x+1}{y}');
      addTearDown(controllerA.dispose);
      addTearDown(controllerB.dispose);
      final caretB = _inNumerator(controllerB.document, 0);
      controllerB.selection = MathSelection.collapsed(caretB);
      final selectionA = controllerA.selection;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                MathField(
                  key: const Key('first'),
                  controller: controllerA,
                  focusNode: focusA,
                  keyboardType: MathKeyboardType.system,
                ),
                MathField(
                  key: const Key('second'),
                  controller: controllerB,
                  focusNode: focusB,
                  keyboardType: MathKeyboardType.system,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      focusB.requestFocus();
      await tester.pump();

      perform(nodeFor(tester, const Key('second')), 'Speak parent block');
      await tester.pump();
      check(messages).contains('fraction, x plus 1, over y, end fraction');
      check(messages.contains('a plus b')).isFalse;
      check(controllerA.selection).equals(selectionA);
      check(controllerB.selection.extent).equals(caretB);
      handle.dispose();
    });

    testWidgets('read-only fields expose and honour speak actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final messages = recordAnnouncements(tester);
      const fieldKey = Key('readonly-field');
      final controller = await pumpField(
        tester,
        fieldKey: fieldKey,
        latex: r'\frac{x+1}{y}',
        caretIn: (doc) => _inNumerator(doc, 3),
        readOnly: true,
      );
      final caret = controller.selection.extent;
      final latexBefore = controller.latex;

      perform(nodeFor(tester, fieldKey), 'Speak current block');
      await tester.pump();
      check(messages).contains('x plus 1');
      check(controller.latex).equals(latexBefore);
      check(controller.selection.extent.slotPath).equals(caret.slotPath);
      handle.dispose();
    });
  });
}
