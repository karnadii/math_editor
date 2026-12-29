import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        CommandCatalogue,
        CommandEntry,
        FunctionNode,
        RawLatexNode,
        SymbolKind,
        SymbolNode;

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  bool enableCommandMode = true,
  CommandCatalogue? commandCatalogue,
}) async {
  final focusNode = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focusNode,
          enableCommandMode: enableCommandMode,
          commandCatalogue: commandCatalogue,
        ),
      ),
    ),
  );
  focusNode.requestFocus();
  await tester.pump();
}

Future<void> _type(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
  for (final key in keys) {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }
}

final _slash = LogicalKeyboardKey.backslash;
final _a = LogicalKeyboardKey.keyA;
final _b = LogicalKeyboardKey.keyB;
final _e = LogicalKeyboardKey.keyE;
final _h = LogicalKeyboardKey.keyH;
final _i = LogicalKeyboardKey.keyI;
final _l = LogicalKeyboardKey.keyL;
final _m = LogicalKeyboardKey.keyM;
final _n = LogicalKeyboardKey.keyN;
final _p = LogicalKeyboardKey.keyP;
final _s = LogicalKeyboardKey.keyS;
final _t = LogicalKeyboardKey.keyT;
final _z = LogicalKeyboardKey.keyZ;

void main() {
  testWidgets('typing \\alpha and Space commits a symbol node', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, <LogicalKeyboardKey>[
      _slash,
      _a,
      _l,
      _p,
      _h,
      _a,
      LogicalKeyboardKey.space,
    ]);

    check(controller.latex).equals(r'\alpha');
    final node = controller.document.root.children.single;
    check(node is SymbolNode).isTrue;
    check((node as SymbolNode).value).equals(r'\alpha');
    expect(find.byType(CommandPopover), findsNothing);
  });

  testWidgets('an unknown command commits as RawLatexNode', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, <LogicalKeyboardKey>[
      _slash,
      _z,
      _z,
      _z,
      LogicalKeyboardKey.space,
    ]);

    final node = controller.document.root.children.single;
    check(node is RawLatexNode).isTrue;
    check((node as RawLatexNode).latex).equals(r'\zzz');
  });

  testWidgets('Esc restores the plain text around the buffer', (tester) async {
    final controller = MathEditingController(initialLatex: 'x');
    await _pumpField(tester, controller);

    await _type(tester, <LogicalKeyboardKey>[_slash, _a, _l]);
    // An open buffer is published as valid LaTeX text, not a marker.
    check(controller.latex).equals(r'x\text{\textbackslash{}al}');
    expect(find.byType(CommandPopover), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    check(controller.latex).equals('x');
    check(controller.document.root.children.single is SymbolNode).isTrue;
    expect(find.byType(CommandPopover), findsNothing);
  });

  testWidgets('Enter and Tab commit the top match', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, <LogicalKeyboardKey>[
      _slash,
      _b,
      _e,
      _t,
      _a,
      LogicalKeyboardKey.enter,
    ]);
    check(
      controller.document.root.children.single.equalsIgnoringIds(
        SymbolNode(id: 'ignored', value: r'\beta', kind: SymbolKind.variable),
      ),
    ).isTrue;

    await _type(tester, <LogicalKeyboardKey>[
      _slash,
      _s,
      _i,
      _n,
      LogicalKeyboardKey.tab,
    ]);
    check(controller.document.root.children.length).equals(2);
    check(
      controller.document.root.children.last.equalsIgnoringIds(
        FunctionNode(id: 'ignored', name: 'sin'),
      ),
    ).isTrue;
  });

  testWidgets('the popover lists ranked suggestions in order', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, <LogicalKeyboardKey>[_slash, _s]);

    expect(find.byType(CommandPopover), findsOneWidget);
    final texts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(CommandPopover),
            matching: find.byType(Text),
          ),
        )
        .map((widget) => widget.data)
        .toList();
    // The full catalogue ranks prefix matches by length then alphabetically.
    check(texts.take(5).toList())
        .deepEquals(<String>[r'\sec', r'\sim', r'\sin', r'\sum', r'\sup']);
    check(texts.length > 30).isTrue;
    check(texts.every((text) => text!.startsWith(r'\'))).isTrue;
    check(texts.indexOf(r'\sin') < texts.indexOf(r'\cos')).isTrue;
  });

  testWidgets('enableCommandMode false leaves backslash as plain input', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller, enableCommandMode: false);

    await _type(tester, <LogicalKeyboardKey>[_slash, _a]);

    expect(find.byType(CommandPopover), findsNothing);
    check(controller.document.root.children.length).equals(2);
  });

  testWidgets('exact command names win over fuzzy neighbours', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, <LogicalKeyboardKey>[
      _slash,
      _i,
      _n,
      LogicalKeyboardKey.space,
    ]);
    check(
      controller.document.root.children.single.equalsIgnoringIds(
        SymbolNode(id: 'ignored', value: r'\in', kind: SymbolKind.relation),
      ),
    ).isTrue;
  });

  testWidgets('a catalogue injected through the controller is used', (
    tester,
  ) async {
    final custom = CommandCatalogue.explicit(<CommandEntry>[
      CommandEntry(name: 'pm', build: (nodes) => nodes.symbol('CUSTOM')),
    ]);
    final controller = MathEditingController(commandCatalogue: custom);
    await _pumpField(tester, controller);

    await _type(tester, <LogicalKeyboardKey>[
      _slash,
      _p,
      _m,
      LogicalKeyboardKey.space,
    ]);

    check(
      controller.document.root.children.single.equalsIgnoringIds(
        SymbolNode(id: 'ignored', value: 'CUSTOM', kind: SymbolKind.variable),
      ),
    ).isTrue;
  });

  testWidgets('a catalogue injected through MathField is used', (tester) async {
    final custom = CommandCatalogue.explicit(<CommandEntry>[
      CommandEntry(name: 'pm', build: (nodes) => nodes.symbol('FIELD')),
    ]);
    await _pumpField(tester, MathEditingController(), commandCatalogue: custom);

    await _type(tester, <LogicalKeyboardKey>[
      _slash,
      _p,
      _m,
      LogicalKeyboardKey.space,
    ]);

    final fieldController = tester
        .state<MathFieldState>(find.byType(MathField))
        .effectiveController;
    check(
      fieldController.document.root.children.single.equalsIgnoringIds(
        SymbolNode(id: 'ignored', value: 'FIELD', kind: SymbolKind.variable),
      ),
    ).isTrue;
  });
}
