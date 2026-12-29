/// Ghost command completion, Up/Down cycling, frequency ranking.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/editor_internals.dart'
    show CommandModeController;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

/// Catalogue whose frequency order differs from both catalogue order and
/// shortness: alpine (9) > alpaca (5) > alpha (1).
CommandCatalogue _catalogue() => CommandCatalogue.explicit(<CommandEntry>[
  CommandEntry(
    name: 'alpha',
    frequency: 1,
    build: (nodes) => nodes.rawLatex(r'\alpha'),
  ),
  CommandEntry(
    name: 'alpine',
    frequency: 9,
    build: (nodes) => nodes.rawLatex(r'\alpine'),
  ),
  CommandEntry(
    name: 'alpaca',
    frequency: 5,
    build: (nodes) => nodes.rawLatex(r'\alpaca'),
  ),
  CommandEntry(name: 'beta', build: (nodes) => nodes.rawLatex(r'\beta')),
]);

Future<MathEditingController> _pumpField(
  WidgetTester tester,
  CommandCatalogue catalogue,
) async {
  final controller = MathEditingController(commandCatalogue: catalogue);
  final focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          commandCatalogue: catalogue,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return controller;
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    final key = switch (character) {
      '\\' => LogicalKeyboardKey.backslash,
      'a' => LogicalKeyboardKey.keyA,
      'l' => LogicalKeyboardKey.keyL,
      'p' => LogicalKeyboardKey.keyP,
      'h' => LogicalKeyboardKey.keyH,
      ' ' => LogicalKeyboardKey.space,
      _ => throw ArgumentError(character),
    };
    await tester.sendKeyEvent(key);
    await tester.pump();
  }
}

void main() {
  testWidgets('ghost suffix renders at the caret for the top match', (
    tester,
  ) async {
    final controller = await _pumpField(tester, _catalogue());
    await _type(tester, r'\alp');
    await tester.pump();

    // Frequency makes alpine the top suggestion; ghost is its remainder.
    final ghost = find.byKey(const ValueKey<String>('command-ghost-suffix'));
    expect(ghost, findsOneWidget);
    expect(find.text('ine'), findsOneWidget);
    check(controller.document.root.children.single).isA<CommandBufferNode>();
  });

  testWidgets('no ghost for an exact name or outside command mode', (
    tester,
  ) async {
    await _pumpField(tester, _catalogue());
    expect(
      find.byKey(const ValueKey<String>('command-ghost-suffix')),
      findsNothing,
    );
    await _type(tester, r'\alpha');
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('command-ghost-suffix')),
      findsNothing,
    );
  });

  testWidgets('ArrowDown cycles with wrap-around; Space commits pick', (
    tester,
  ) async {
    final controller = await _pumpField(tester, _catalogue());
    await _type(tester, r'\alp');

    // 3 prefix matches: alpine, alpaca, alpha. Down x3 wraps to alpine.
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    check(controller.latex).contains(r'\alpine');

    // ArrowUp from the first suggestion wraps to the last.
    await _type(tester, r'\alp');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    check(controller.latex).contains(r'\alpha');
  });

  testWidgets('exact-name commit is unchanged (no silent fuzzy pick)', (
    tester,
  ) async {
    final controller = await _pumpField(tester, _catalogue());
    // Partial buffer + Space without cycling commits the raw text, exactly
    // as before ghost completion existed.
    await _type(tester, r'\alp');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    check(controller.latex).contains(r'\alp');
    check(controller.latex.contains('alpine')).isFalse;

    // Exact name commits its catalogue entry.
    await _type(tester, r'\alpha');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    check(controller.latex).contains(r'\alpha');
  });

  test('the shared command controller cycles and ghosts identically', () {
    // Hardware keys and the virtual keyboard both route through this
    // controller (insertCharacter / move on the same delegate), so its
    // behaviour is the parity contract for both paths.
    final editor = MathEditingController(commandCatalogue: _catalogue());
    addTearDown(editor.dispose);
    final mode = CommandModeController(editor, catalogue: _catalogue());
    addTearDown(mode.dispose);

    check(mode.handleCharacter(r'\')).isTrue;
    for (final letter in <String>['a', 'l', 'p']) {
      check(mode.handleCharacter(letter)).isTrue;
    }
    check(mode.suggestions).deepEquals(<String>['alpine', 'alpaca', 'alpha']);
    check(mode.ghostSuffix).equals('ine');

    mode.moveSelection(1);
    check(mode.selectedIndex).equals(1);
    mode.moveSelection(1);
    mode.moveSelection(1); // wraps past the end
    check(mode.selectedIndex).equals(0);
    mode.moveSelection(-1); // wraps before the start
    check(mode.selectedIndex).equals(2);

    check(mode.commit()).isTrue;
    check(editor.latex).contains(r'\alpha');
  });
}
