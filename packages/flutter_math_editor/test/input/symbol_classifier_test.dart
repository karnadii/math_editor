import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show SymbolKind, SymbolNode;

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller,
) async {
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
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final code in text.codeUnits) {
    await tester.sendKeyEvent(
      LogicalKeyboardKey.keyA,
      character: String.fromCharCode(code),
    );
    await tester.pump();
  }
}

Future<void> _command(WidgetTester tester, String name) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
  await tester.pump();
  await _type(tester, name);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.pump();
  await tester.pump();
}

SymbolNode _lastSymbol(MathEditingController controller) =>
    controller.document.root.children.last as SymbolNode;

void main() {
  testWidgets(r'typed a\cdot b then / matches decoded behaviour', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, 'a');
    await _command(tester, 'cdot');
    await _type(tester, 'b');
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pump();

    check(controller.latex).equals(r'a\cdot\frac{b}{}');
  });

  testWidgets('punctuation, operators, relations and closers are classified', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, ',');
    check(_lastSymbol(controller).kind).equals(SymbolKind.punctuation);

    await _command(tester, 'cdot');
    check(_lastSymbol(controller).kind).equals(SymbolKind.operator);

    await _command(tester, 'approx');
    check(_lastSymbol(controller).kind).equals(SymbolKind.relation);

    await _command(tester, 'in');
    check(_lastSymbol(controller).kind).equals(SymbolKind.relation);

    await _type(tester, '!');
    check(_lastSymbol(controller).kind).equals(SymbolKind.close);
  });
}
