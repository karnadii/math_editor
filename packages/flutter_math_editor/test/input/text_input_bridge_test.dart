import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show
        FloatingCursorDragState,
        LogicalKeyboardKey,
        RawFloatingCursorPoint,
        Size,
        TextEditingValue,
        TextInputAction,
        TextRange,
        TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/input/text_input_bridge.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathConstructPolicy, SymbolNode, TextNode;

TextEditingValue _value(String text, {TextRange composing = TextRange.empty}) =>
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: composing,
    );

void main() {
  group('MathTextInputBridge', () {
    test('updateEditingValue inserts only newly committed text', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(controller: controller);

      bridge.updateEditingValue(_value('x'));
      check(controller.latex).equals('x');
      check(controller.document.root.length).equals(1);

      bridge.updateEditingValue(_value('xy'));
      check(controller.latex).equals('xy');
      check(controller.document.root.length).equals(2);
    });

    test(
      'IME composing previews are ignored; the final text is inserted once',
      () {
        final controller = MathEditingController();
        final bridge = MathTextInputBridge(controller: controller);

        bridge.updateEditingValue(
          _value('n', composing: const TextRange(start: 0, end: 1)),
        );
        bridge.updateEditingValue(
          _value('ni', composing: const TextRange(start: 0, end: 2)),
        );
        bridge.updateEditingValue(
          _value('你', composing: const TextRange(start: 0, end: 1)),
        );
        check(controller.latex).equals('');
        check(bridge.composing).equals(const TextRange(start: 0, end: 1));

        // Final commit: same text, composing range collapsed.
        bridge.updateEditingValue(_value('你'));
        check(controller.document.root.length).equals(1);
        final node = controller.document.root.children.single;
        check(node).isA<SymbolNode>();
        check((node as SymbolNode).value).equals('你');
        check(bridge.composing).equals(TextRange.empty);
      },
    );

    testWidgets('a dead-key sequence driven by real key events reaches the '
        'attached bridge and commits one composed symbol', (tester) async {
      final controller = MathEditingController();
      final focus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(controller: controller, focusNode: focus),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      check(tester.testTextInput.hasAnyClients).isTrue;

      // A dead accent key produces no character on its own, so nothing is
      // committed through the bridge.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.quote, character: '');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.quote);
      await tester.pump();
      check(controller.document.root.isEmpty).isTrue;

      // The IME reports the intermediate grapheme as composing text. Previews
      // are ignored; the bridge's composing range tracks the live update.
      tester.testTextInput.updateEditingValue(
        _value('e', composing: const TextRange(start: 0, end: 1)),
      );
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        _value('é', composing: const TextRange(start: 0, end: 1)),
      );
      await tester.pump();
      check(controller.document.root.isEmpty).isTrue;

      // The composed grapheme arrives on the letter's key event. The field
      // forwards it to the attached bridge, which commits it exactly once.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyE, character: 'é');
      await tester.pump();
      check(controller.document.root.length).equals(1);
      final node = controller.document.root.children.single;
      check(node).isA<SymbolNode>();
      check((node as SymbolNode).value).equals('é');
    });

    test('calculator policy drops a platform text-node commit', () {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.calculator,
      );
      final bridge = MathTextInputBridge(controller: controller);

      bridge.updateEditingValue(_value('a b'));

      check(controller.latex).equals('ab');
      check(controller.document.root.children.whereType<TextNode>()).isEmpty;
    });

    test('default policy still turns a platform space into a text node', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(controller: controller);

      bridge.updateEditingValue(_value('a b'));

      check(controller.latex).equals(r'a\text{\ }b');
      check(controller.document.root.children.whereType<TextNode>().length)
          .equals(1);
    });

    test('paste of valid LaTeX inserts structured nodes', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(controller: controller);

      bridge.insertLatex(r'\frac{1}{2}');
      check(controller.latex).equals(r'\frac{1}{2}');
      check(controller.document.root.children.single).isA<FractionNode>();
    });

    test('platform text is inserted literally, never decoded as LaTeX', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(controller: controller);

      bridge.updateEditingValue(_value(r'\alpha+1'));
      // Paste decodes LaTeX through the clipboard facade; the bridge only
      // ever sees literal IME text, so `\alpha` must stay six plain symbols.
      final values = controller.document.root.children
          .whereType<SymbolNode>()
          .map((node) => node.value)
          .join();
      check(values).equals('alpha+1');
      check(controller.latex.contains(r'\alpha')).isFalse;
    });

    test('paste of invalid text falls back to a text node', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(controller: controller);

      bridge.insertLatex(r'\frac{');
      check(controller.document.root.length).equals(1);
      check(controller.document.root.children.single).isA<TextNode>();
      check(controller.latex).startsWith(r'\text{');

      bridge.insertLatex('plain invalid { text');
      check(controller.document.root.length).equals(2);
      check(controller.document.root.children.last).isA<TextNode>();
    });

    test('currentTextEditingValue mirrors controller LaTeX', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(controller: controller);
      check(bridge.currentTextEditingValue.text).equals('');

      controller.insertLatex(r'\frac{1}{2}');
      check(bridge.currentTextEditingValue.text).equals(r'\frac{1}{2}');
    });

    test('performAction submits through the callback', () {
      final submitted = <String>[];
      final controller = MathEditingController(initialLatex: 'x');
      final bridge = MathTextInputBridge(
        controller: controller,
        onSubmit: () => submitted.add(controller.latex),
      );

      bridge.performAction(TextInputAction.done);
      check(submitted).deepEquals(<String>['x']);
    });

    test('placeholder and connection-cleanup calls are safe no-ops', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(controller: controller);
      bridge.insertTextPlaceholder(const Size(10, 10));
      bridge.removeTextPlaceholder();
      bridge.updateFloatingCursor(
        RawFloatingCursorPoint(state: FloatingCursorDragState.End),
      );
      bridge.performPrivateCommand('noop', const <String, dynamic>{});
      bridge.connectionClosed();
      check(controller.latex).equals('');
    });
  });

  group('MathField text input connection', () {
    Widget buildField(
      MathEditingController controller,
      FocusNode focus,
      MathKeyboardType type,
    ) => MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          keyboardType: type,
        ),
      ),
    );

    testWidgets('opens on focus and closes on unmount', (tester) async {
      final focus = FocusNode();
      await tester.pumpWidget(
        buildField(MathEditingController(), focus, MathKeyboardType.system),
      );
      check(tester.testTextInput.hasAnyClients).isFalse;

      focus.requestFocus();
      await tester.pump();
      check(tester.testTextInput.hasAnyClients).isTrue;
      check(tester.testTextInput.isVisible).isTrue;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      check(tester.testTextInput.hasAnyClients).isFalse;
    });

    testWidgets('platform editing values reach the controller', (tester) async {
      final controller = MathEditingController();
      final focus = FocusNode();
      await tester.pumpWidget(
        buildField(controller, focus, MathKeyboardType.system),
      );
      focus.requestFocus();
      await tester.pump();

      tester.testTextInput.updateEditingValue(_value('y'));
      await tester.pump();
      check(controller.latex).equals('y');
    });

    testWidgets('configures input type from the effective keyboard', (
      tester,
    ) async {
      Future<void> expectType(
        MathKeyboardType type,
        String name,
        bool visible,
      ) async {
        final focus = FocusNode();
        await tester.pumpWidget(
          buildField(MathEditingController(), focus, type),
        );
        focus.requestFocus();
        await tester.pump();
        final inputType =
            tester.testTextInput.setClientArgs!['inputType']
                as Map<String, dynamic>;
        check(inputType['name']).equals(name);
        check(tester.testTextInput.isVisible).equals(visible);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }

      await expectType(MathKeyboardType.none, 'TextInputType.none', false);
      await expectType(MathKeyboardType.system, 'TextInputType.text', true);
      // The `custom` case (hidden system input owned by the hosted keyboard)
      // is covered by `flutter_math_editor_keyboard`'s host tests.
    });
  });

  test('a platform value matching the controller after a programmatic edit '
      'does not delete a character', () {
    final controller = MathEditingController(initialLatex: 'x');
    final bridge = MathTextInputBridge(controller: controller);
    bridge.updateEditingValue(_value('x'));
    // A paste/undo/virtual-key edit changes the controller without a new
    // platform text update.
    controller.insertSymbol('y');
    bridge.updateEditingValue(_value('xy'));
    check(controller.latex).equals('xy');
  });
}
