/// Host-positioned error marks highlight and announce their nodes.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemChannels;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

Future<MathEditingController> _pump(
  WidgetTester tester,
  String latex, {
  MathFieldStyle? style,
  ValueChanged<String>? onChanged,
  FocusNode? focusNode,
}) async {
  final controller = MathEditingController(initialLatex: latex);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: MathKeyboardType.none,
          style: style,
          onChanged: onChanged,
        ),
      ),
    ),
  );
  return controller;
}

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

String? _hint(WidgetTester tester) => tester
    .getSemantics(find.byKey(const ValueKey<String>('math-field-semantics')))
    .getSemanticsData()
    .hint;

/// The first script node anywhere in [document].
ScriptNode _firstScript(MathDocument document) {
  ScriptNode? found;
  void walk(MathSlot slot) {
    for (final node in slot.children) {
      if (node is ScriptNode) {
        found ??= node;
      }
      for (final child in node.slots) {
        walk(child);
      }
    }
  }

  walk(document.root);
  return found!;
}

void main() {
  test('error marks are presentation state, not document edits', () {
    final controller = MathEditingController(initialLatex: 'x+1');
    final nodeId = controller.document.root.children.first.id;
    var changes = 0;
    controller.addListener(() => changes++);
    final before = controller.document;

    controller.setErrorNodeIds(<String>[nodeId]);

    check(controller.errorNodeIds).deepEquals(<String>{nodeId});
    check(controller.document).identicalTo(before);
    check(changes).equals(0);

    controller.clearErrorNodeIds();
    check(controller.errorNodeIds).isEmpty;
  });

  testWidgets('a marked structure paints its recovered extent', (tester) async {
    final controller = await _pump(tester, r'\frac{a}{b}');
    final fraction = controller.document.root.children.first;

    controller.setErrorNodeIds(<String>[fraction.id]);
    await tester.pump();

    final rects = _box(tester).debugErrorRects;
    check(rects.length).equals(1);
    check(rects.single.width).isGreaterThan(0);
    check(rects.single.height).isGreaterThan(0);
  });

  testWidgets('an atom mark paints the atom extent', (tester) async {
    final controller = await _pump(tester, 'x+1');
    final x = controller.document.root.children.first;

    controller.setErrorNodeIds(<String>[x.id]);
    await tester.pump();

    final rects = _box(tester).debugErrorRects;
    check(rects.length).equals(1);
    check(rects.single.width).isGreaterThan(0);
  });

  testWidgets('a script mark paints the script extent', (tester) async {
    final controller = await _pump(tester, 'x_1');
    final script = controller.document.root.children
        .whereType<ScriptNode>()
        .single;

    controller.setErrorNodeIds(<String>[script.id]);
    await tester.pump();

    check(_box(tester).debugErrorRects).isNotEmpty;
  });

  testWidgets('an empty script mark paints its placeholder', (tester) async {
    final controller = await _pump(tester, 'x^{}');
    final script = controller.document.root.children
        .whereType<ScriptNode>()
        .single;

    controller.setErrorNodeIds(<String>[script.id]);
    await tester.pump();

    check(_box(tester).debugErrorRects).isNotEmpty;
  });

  testWidgets('a script mark speaks its base and script', (tester) async {
    final controller = await _pump(tester, 'x_1');
    final script = controller.document.root.children
        .whereType<ScriptNode>()
        .single;

    controller.setErrorNodeIds(<String>[script.id]);
    await tester.pump();

    check(_hint(tester)).isNotNull().contains('Error in x sub 1');
  });

  testWidgets('a multi-atom script mark speaks its whole base', (tester) async {
    final controller = await _pump(tester, '12_1');
    final script = controller.document.root.children
        .whereType<ScriptNode>()
        .single;

    controller.setErrorNodeIds(<String>[script.id]);
    await tester.pump();

    check(_hint(tester)).isNotNull().contains('Error in 12 sub 1');
  });

  testWidgets('nested script marks speak their base in the hint', (
    tester,
  ) async {
    const cases = <(String, String)>[
      (r'\frac{x_1}{2}', 'Error in x sub 1'),
      (r'\sqrt{x_1}', 'Error in x sub 1'),
      (r'\left(x_1\right)+2', 'Error in x sub 1'),
      (r'\sum_{i_1}^{n} i', 'Error in i sub 1'),
      (r'\begin{pmatrix}x_1&2\\3&4\end{pmatrix}', 'Error in x sub 1'),
    ];
    for (final (latex, expected) in cases) {
      final controller = await _pump(tester, latex);
      final script = _firstScript(controller.document);
      controller.setErrorNodeIds(<String>[script.id]);
      await tester.pump();

      check(_hint(tester), because: latex).isNotNull().contains(expected);
    }
  });

  testWidgets('a host error color reaches the renderer', (tester) async {
    const color = Color(0xFF123456);
    final controller = await _pump(
      tester,
      r'\frac{a}{b}',
      style: const MathFieldStyle(errorColor: color),
    );
    final fraction = controller.document.root.children.first;
    controller.setErrorNodeIds(<String>[fraction.id]);
    await tester.pump();

    check(_box(tester).debugErrorColor).equals(color);
  });

  testWidgets('marking never edits the document, history or onChanged', (
    tester,
  ) async {
    var changes = 0;
    final controller = await _pump(
      tester,
      r'\frac{a}{b}',
      onChanged: (_) => changes++,
    );
    final before = controller.document;
    final undoDepth = controller.undoDepth;
    final fraction = controller.document.root.children.first;

    controller.setErrorNodeIds(<String>[fraction.id]);
    await tester.pump();
    controller.clearErrorNodeIds();
    await tester.pump();

    check(controller.document).identicalTo(before);
    check(controller.undoDepth).equals(undoDepth);
    check(controller.canUndo).equals(false);
    check(changes).equals(0);
  });

  testWidgets('clearing the marks removes the highlight', (tester) async {
    final controller = await _pump(tester, r'\frac{a}{b}');
    final fraction = controller.document.root.children.first;
    controller.setErrorNodeIds(<String>[fraction.id]);
    await tester.pump();
    check(_box(tester).debugErrorRects.length).equals(1);

    controller.clearErrorNodeIds();
    await tester.pump();

    check(_box(tester).debugErrorRects).isEmpty;
  });

  testWidgets('a marked atom joins the field semantics hint', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = await _pump(tester, 'x+1');
    final x = controller.document.root.children.first;

    controller.setErrorNodeIds(<String>[x.id]);
    await tester.pump();

    check(_hint(tester)).isNotNull().contains('Error in x');
    handle.dispose();
  });

  testWidgets('a newly marked error is announced while focused', (
    tester,
  ) async {
    final messages = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        if (message is Map && message['type'] == 'announce') {
          final data = message['data'] as Map;
          messages.add(data['message'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        null,
      ),
    );
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final controller = await _pump(tester, 'x+1', focusNode: focus);
    focus.requestFocus();
    await tester.pump();
    final x = controller.document.root.children.first;

    controller.setErrorNodeIds(<String>[x.id]);
    await tester.pump(const Duration(milliseconds: 350));

    check(messages).contains('Error in x');
  });

  testWidgets('a multi-atom script is announced with its whole base', (
    tester,
  ) async {
    final messages = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        if (message is Map && message['type'] == 'announce') {
          final data = message['data'] as Map;
          messages.add(data['message'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        null,
      ),
    );
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final controller = await _pump(tester, '12_1', focusNode: focus);
    focus.requestFocus();
    await tester.pump();
    final script = _firstScript(controller.document);

    controller.setErrorNodeIds(<String>[script.id]);
    await tester.pump(const Duration(milliseconds: 350));

    check(messages).contains('Error in 12 sub 1');
  });

  testWidgets('a parenthesised script is announced with its whole base', (
    tester,
  ) async {
    final messages = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        if (message is Map && message['type'] == 'announce') {
          final data = message['data'] as Map;
          messages.add(data['message'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        null,
      ),
    );
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final controller = await _pump(tester, '(x+1)^2', focusNode: focus);
    focus.requestFocus();
    await tester.pump();
    final script = _firstScript(controller.document);

    controller.setErrorNodeIds(<String>[script.id]);
    await tester.pump(const Duration(milliseconds: 350));

    check(
      messages,
    ).contains('Error in open parenthesis x plus 1 close parenthesis squared');
  });

  testWidgets('a nested script is announced with its base', (tester) async {
    final messages = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        if (message is Map && message['type'] == 'announce') {
          final data = message['data'] as Map;
          messages.add(data['message'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        null,
      ),
    );
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final controller = await _pump(tester, r'\frac{x_1}{2}', focusNode: focus);
    focus.requestFocus();
    await tester.pump();
    final script = _firstScript(controller.document);

    controller.setErrorNodeIds(<String>[script.id]);
    await tester.pump(const Duration(milliseconds: 350));

    check(messages).contains('Error in x sub 1');
  });

  testWidgets('an unfocused field does not announce a new mark', (
    tester,
  ) async {
    final messages = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        if (message is Map && message['type'] == 'announce') {
          final data = message['data'] as Map;
          messages.add(data['message'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        null,
      ),
    );
    final controller = await _pump(tester, 'x+1');
    final x = controller.document.root.children.first;

    controller.setErrorNodeIds(<String>[x.id]);
    await tester.pump(const Duration(milliseconds: 350));

    check(messages).isEmpty;
  });

  testWidgets('the hint keeps an existing helper or error text', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: 'x+1');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MathField(
            controller: controller,
            keyboardType: MathKeyboardType.none,
            decoration: const InputDecoration(helperText: 'Enter a formula'),
          ),
        ),
      ),
    );
    final x = controller.document.root.children.first;
    controller.setErrorNodeIds(<String>[x.id]);
    await tester.pump();

    check(_hint(tester)).isNotNull().contains('Enter a formula');
    check(_hint(tester)).isNotNull().contains('Error in x');
    handle.dispose();
  });

  test('errors for unknown ids are ignored without throwing', () async {
    final controller = MathEditingController(initialLatex: 'x+1');
    controller.setErrorNodeIds(<String>['missing-node']);
    check(controller.errorNodeIds).deepEquals(<String>{'missing-node'});
  });

  group('setErrorNodeIds clearOnEdit', () {
    test('clears marks on a document edit when enabled', () {
      final controller = MathEditingController(initialLatex: 'x+1');
      final x = controller.document.root.children.first;

      controller.setErrorNodeIds(<String>[x.id], clearOnEdit: true);
      check(controller.errorNodeIds).deepEquals(<String>{x.id});

      controller.insertSymbol('2');

      check(controller.errorNodeIds).isEmpty;
    });

    test('clears marks on a document edit by default', () {
      final controller = MathEditingController(initialLatex: 'x+1');
      final x = controller.document.root.children.first;

      controller.setErrorNodeIds(<String>[x.id]);
      controller.insertSymbol('2');

      check(controller.errorNodeIds).isEmpty;
    });

    test('keeps marks on a document edit when clearOnEdit is false', () {
      final controller = MathEditingController(initialLatex: 'x+1');
      final x = controller.document.root.children.first;

      controller.setErrorNodeIds(<String>[x.id], clearOnEdit: false);
      controller.insertSymbol('2');

      check(controller.errorNodeIds).deepEquals(<String>{x.id});
    });

    test('selection-only changes preserve marks', () {
      final controller = MathEditingController(initialLatex: 'x+1');
      final x = controller.document.root.children.first;

      controller.setErrorNodeIds(<String>[x.id], clearOnEdit: true);
      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));

      check(controller.errorNodeIds).deepEquals(<String>{x.id});
    });

    test('re-marking after an edit anchors the new marks', () {
      final controller = MathEditingController(initialLatex: 'x+1');
      controller.setErrorNodeIds(<String>['stale'], clearOnEdit: true);
      controller.insertSymbol('2');
      check(controller.errorNodeIds).isEmpty;

      final y = controller.document.root.children.last;
      controller.setErrorNodeIds(<String>[y.id], clearOnEdit: true);
      controller.insertSymbol('3');

      check(controller.errorNodeIds).isEmpty;
    });
  });

  testWidgets('clearOnEdit removes the painted mark on the next edit', (
    tester,
  ) async {
    final controller = await _pump(tester, 'x+1');
    final x = controller.document.root.children.first;

    controller.setErrorNodeIds(<String>[x.id], clearOnEdit: true);
    await tester.pump();
    check(_box(tester).debugErrorRects).isNotEmpty;

    await tester.tap(find.byType(MathField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();

    check(controller.errorNodeIds).isEmpty;
    check(_box(tester).debugErrorRects).isEmpty;
  });

  test('a script mark announces its base and script', () {
    const spoken = SpokenMath();
    for (final (latex, expected) in <(String, String)>[
      ('x_1', 'Error in x sub 1'),
      ('12_1', 'Error in 12 sub 1'),
      ('12^2', 'Error in 12 squared'),
      (
        '(x+1)^2',
        'Error in open parenthesis x plus 1 close parenthesis squared',
      ),
      ('(x+1)_1', 'Error in open parenthesis x plus 1 close parenthesis sub 1'),
      (
        r'\sin(x)^2',
        'Error in sin open parenthesis x close parenthesis squared',
      ),
      (
        r'\sin\left(x\right)^2',
        'Error in sin open parenthesis x close parenthesis squared',
      ),
      (r'\frac{1}{2}_1', 'Error in 1 over 2 sub 1'),
      (r'\frac{x_1}{2}', 'Error in x sub 1'),
      (r'\sqrt{x_1}', 'Error in x sub 1'),
      (r'\left(x_1\right)+2', 'Error in x sub 1'),
      (r'\sum_{i_1}^{n} i', 'Error in i sub 1'),
      (r'\sum_{i}^{n_1} i', 'Error in n sub 1'),
      (r'\begin{pmatrix}x_1&2\\3&4\end{pmatrix}', 'Error in x sub 1'),
    ]) {
      final document = LatexCodec.decode(latex);
      final script = _firstScript(document);
      check(
        spoken.errorAnnouncement(document, <String>{script.id}),
        because: latex,
      ).equals(expected);
    }
  });

  test('the spoken announcement covers only present nodes', () {
    const spoken = SpokenMath();
    final document = LatexCodec.decode('x+1');
    final x = document.root.children.first;

    check(spoken.errorAnnouncement(document, <String>{x.id}))
        .equals('Error in x');
    check(spoken.errorAnnouncement(document, <String>{'missing'})).isEmpty;
  });
}
