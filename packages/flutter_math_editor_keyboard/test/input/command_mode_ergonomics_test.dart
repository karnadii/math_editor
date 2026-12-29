/// User-level command-mode UX: Backspace edits the buffer, Up/Down move a
/// highlighted suggestion, Space/Enter/Tab and taps commit it, and `\` opens
/// command mode from both the IME and the virtual keyboard.
///
/// Every action below is a real key event, a real tap, or a platform text-input
/// message — never a controller mutation call.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextSelection;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FunctionNode, LatexCodec, SymbolNode;

import '../support/keyboard_pages.dart';

TextEditingValue _value(String text) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: text.length),
);

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  bool withKeyboard = false,
  ValueChanged<String>? onChanged,
}) async {
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: <Widget>[
            MathField(
              controller: controller,
              focusNode: focus,
              keyboardType: MathKeyboardType.system,
              onChanged: onChanged,
            ),
            if (withKeyboard) MathKeyboard(controller: controller),
          ],
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
}

Future<void> _type(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
  for (final key in keys) {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }
}

/// Command moved from 123 to the abc bottom row.
Future<void> _selectFunctions(WidgetTester tester) async {
  await showPage(tester, 'fx', settles: false);
  await tester.pump();
}

Finder _commandKey() => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is KeyedSubtree &&
        widget.key is ValueKey<String> &&
        (widget.key as ValueKey<String>).value.startsWith('math-key-'),
  ),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == 'Command',
  ),
);

String? _buffer(MathEditingController controller) =>
    findCommandBuffer(controller.value)?.buffer;

List<Text> _suggestions(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byType(CommandPopover),
        matching: find.byType(Text),
      ),
    )
    .toList();

String? _highlighted(WidgetTester tester) {
  for (final text in _suggestions(tester)) {
    if (text.style?.fontWeight == FontWeight.bold) return text.data;
  }
  return null;
}

void main() {
  testWidgets('Backspace deletes one buffer character, then cancels', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.backslash,
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyL,
      LogicalKeyboardKey.keyP,
      LogicalKeyboardKey.keyH,
      LogicalKeyboardKey.keyA,
    ]);
    check(_buffer(controller)).equals('alpha');

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    check(_buffer(controller)).equals('alph');

    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
    }
    check(_buffer(controller)).equals('');
    // Still open with an empty buffer: a second Backspace cancels it.
    expect(find.byType(CommandPopover), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    check(_buffer(controller)).isNull;
    expect(find.byType(CommandPopover), findsNothing);
    check(controller.document.root.children).isEmpty;
  });

  testWidgets('Up/Down move the highlighted suggestion', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);
    await _type(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.backslash,
      LogicalKeyboardKey.keyS,
    ]);

    check(_highlighted(tester)).equals(_suggestions(tester).first.data);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    check(_highlighted(tester)).equals(_suggestions(tester)[1].data);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    check(_highlighted(tester)).equals(_suggestions(tester).first.data);
  });

  for (final commitKey in <LogicalKeyboardKey>[
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.tab,
  ]) {
    testWidgets('${commitKey.keyLabel} commits the highlighted suggestion', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      await _type(tester, <LogicalKeyboardKey>[
        LogicalKeyboardKey.backslash,
        LogicalKeyboardKey.keyS,
      ]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final highlighted = _highlighted(tester)!;
      check(highlighted).isNotEmpty;

      await tester.sendKeyEvent(commitKey);
      await tester.pump();

      check(_buffer(controller)).isNull;
      final node = controller.document.root.children.single;
      final name = highlighted.substring(1); // drop the leading backslash
      check(
        node is SymbolNode && node.value == '\\$name' ||
            node is FunctionNode && node.name == name,
      ).isTrue;
    });
  }

  testWidgets('tapping a suggestion commits that exact command', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);
    await _type(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.backslash,
      LogicalKeyboardKey.keyS,
    ]);

    await tester.tap(find.text(r'\sin'));
    await tester.pump();

    check(_buffer(controller)).isNull;
    final node = controller.document.root.children.single;
    check(node).isA<FunctionNode>();
    check((node as FunctionNode).name).equals('sin');
  });

  testWidgets('controller.latex and onChanged never emit rejected LaTeX', (
    tester,
  ) async {
    final controller = MathEditingController();
    final changes = <String>[];
    await _pumpField(tester, controller, onChanged: changes.add);

    // An open buffer is published as valid text and a committed
    // unknown command is kept verbatim. Neither may carry an editor marker.
    await _type(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.backslash,
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyL,
    ]);
    check(_buffer(controller)).equals('al');

    await _type(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.backslash,
      LogicalKeyboardKey.keyZ,
      LogicalKeyboardKey.keyZ,
      LogicalKeyboardKey.keyZ,
      LogicalKeyboardKey.space,
    ]);

    for (final latex in <String>[controller.latex, ...changes]) {
      check(latex.contains('ZZMEB')).isFalse;
    }
    // The buffer states published through onChanged are decodable LaTeX text.
    for (final latex in changes.where(
      (value) => value.contains('textbackslash'),
    )) {
      LatexCodec.decode(latex);
    }
    check(changes.any((value) => value.contains('textbackslash'))).isTrue;
  });

  testWidgets(r'\ opens command mode from the IME', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    tester.testTextInput.updateEditingValue(_value(r'\'));
    await tester.pump();
    expect(find.byType(CommandPopover), findsOneWidget);
    check(_buffer(controller)).equals('');

    // A real IME appends each character to the *latest* mirror the field sent
    // with setEditingState; the mirror is LaTeX-encoded while the buffer is
    // open, so hard-coded `\a` / `\al` values no longer describe the platform.
    Future<void> softType(String character) async {
      final mirror = tester.testTextInput.editingState!['text']! as String;
      tester.testTextInput.updateEditingValue(_value(mirror + character));
      await tester.pump();
    }

    await softType('a');
    await softType('l');
    check(_buffer(controller)).equals('al');

    await softType(' ');
    check(_buffer(controller)).isNull;
    check(controller.document.root.children).isNotEmpty;
  });

  testWidgets(r'\ virtual key opens command mode', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller, withKeyboard: true);
    await _selectFunctions(tester);

    await tester.tap(_commandKey());
    await tester.pump();

    expect(find.byType(CommandPopover), findsOneWidget);
    check(_buffer(controller)).equals('');
  });

  testWidgets('IME letters extend a buffer opened by the virtual key', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller, withKeyboard: true);
    await _selectFunctions(tester);

    await tester.tap(_commandKey());
    await tester.pump();
    // A real IME appends to the latest mirror the field sent with
    // setEditingState, which already encodes the open command buffer.
    final mirror = tester.testTextInput.editingState!['text']! as String;
    tester.testTextInput.updateEditingValue(_value('${mirror}a'));
    await tester.pump();
    check(_buffer(controller)).equals('a');
  });

  testWidgets('opening a command buffer keeps the custom keyboard visible '
      '', (tester) async {
    final controller = MathEditingController();
    final focus = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: MathKeyboardViewInsets(
          child: Scaffold(
            body: MathField(
              controller: controller,
              focusNode: focus,
              keyboardType: MathKeyboardType.custom,
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byType(MathKeyboard), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.backslash, character: r'\');
    await tester.pump();

    // Command mode must not raise the OS keyboard or hide the custom
    // one, so the caret-anchored popover stays reachable.
    check(_buffer(controller)).equals('');
    expect(find.byType(MathKeyboard), findsOneWidget);
    expect(find.byType(CommandPopover), findsOneWidget);
  });

  testWidgets('an open buffer is cancelled on blur', (tester) async {
    final first = MathEditingController();
    final second = MathEditingController();
    final firstFocus = FocusNode();
    final secondFocus = FocusNode();
    final changes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              MathField(
                controller: first,
                focusNode: firstFocus,
                keyboardType: MathKeyboardType.system,
                onChanged: changes.add,
              ),
              MathField(
                controller: second,
                focusNode: secondFocus,
                keyboardType: MathKeyboardType.system,
              ),
            ],
          ),
        ),
      ),
    );
    firstFocus.requestFocus();
    await tester.pump();

    await _type(tester, <LogicalKeyboardKey>[
      LogicalKeyboardKey.backslash,
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyL,
    ]);
    check(_buffer(first)).equals('al');
    check(first.latex.contains('ZZMEB')).isFalse;

    secondFocus.requestFocus();
    await tester.pump();

    check(findCommandBuffer(first.value)).isNull;
    check(first.latex.contains('ZZMEB')).isFalse;
    check(changes.every((value) => !value.contains('ZZMEB'))).isTrue;
  });
}
