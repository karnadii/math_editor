import 'dart:ui' show Tristate;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _field({
  required MathEditingController controller,
  required FocusNode focusNode,
  bool enabled = true,
  bool autofocus = false,
  InputDecoration decoration = const InputDecoration(),
}) => MaterialApp(
  home: Scaffold(
    body: MathField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      autofocus: autofocus,
      decoration: decoration,
      keyboardType: MathKeyboardType.system,
    ),
  ),
);

void main() {
  testWidgets('enabled false blocks autofocus, pointer focus and editing', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x');
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      _field(
        controller: controller,
        focusNode: focusNode,
        enabled: false,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Expression',
          border: OutlineInputBorder(),
          filled: true,
        ),
      ),
    );
    await tester.tap(find.byType(MathField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();

    check(focusNode.hasFocus).isFalse;
    check(controller.latex).equals('x');
    final decorator = tester.widget<InputDecorator>(
      find.byType(InputDecorator),
    );
    check(decorator.decoration.enabled).isFalse;
  });

  testWidgets('decoration enabled false also disables focus and editing', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x');
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      _field(
        controller: controller,
        focusNode: focusNode,
        decoration: const InputDecoration(
          labelText: 'Expression',
          enabled: false,
          border: OutlineInputBorder(),
          filled: true,
        ),
      ),
    );
    await tester.tap(find.byType(MathField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();

    check(focusNode.hasFocus).isFalse;
    check(controller.latex).equals('x');
  });

  testWidgets('disabling a focused field removes focus and restores input '
      'when enabled again', (tester) async {
    final controller = MathEditingController(initialLatex: 'x');
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      _field(controller: controller, focusNode: focusNode),
    );
    await tester.tap(find.byType(MathField));
    await tester.pump();
    check(focusNode.hasFocus).isTrue;

    await tester.pumpWidget(
      _field(controller: controller, focusNode: focusNode, enabled: false),
    );
    await tester.pump();
    check(focusNode.hasFocus).isFalse;

    await tester.pumpWidget(
      _field(controller: controller, focusNode: focusNode),
    );
    await tester.tap(find.byType(MathField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    check(controller.latex).equals('xy');
  });

  testWidgets('disabled semantics are not enabled and expose no edit actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: 'x');
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      _field(
        controller: controller,
        focusNode: focusNode,
        enabled: false,
        decoration: const InputDecoration(labelText: 'Expression'),
      ),
    );
    final data = tester
        .getSemantics(
          find.byKey(const ValueKey<String>('math-field-semantics')),
        )
        .getSemanticsData();

    check(data.flagsCollection.isEnabled).equals(Tristate.isFalse);
    check(data.flagsCollection.isReadOnly).isTrue;
    check(data.hasAction(SemanticsAction.tap)).isFalse;
    check(data.hasAction(SemanticsAction.setSelection)).isFalse;
    check(data.hasAction(SemanticsAction.cut)).isFalse;
    check(data.hasAction(SemanticsAction.paste)).isFalse;
    handle.dispose();
  });
}
