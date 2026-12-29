import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:math_editor_core/src/selection/traversal.dart';

Widget _field(MathEditingController controller) => MaterialApp(
  home: Scaffold(
    body: MathField(key: const Key('field'), controller: controller),
  ),
);

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

void main() {
  testWidgets('renders a formula into a laid-out box tree', (tester) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}+c');
    await tester.pumpWidget(_field(controller));

    expect(find.byKey(const Key('field')), findsOneWidget);
    final box = _box(tester);
    check(box.hitMap.hitBoxes.isNotEmpty).isTrue;
    check(box.size.width > 0).isTrue;
    check(box.size.height > 0).isTrue;
  });

  testWidgets('a tap moves the caret to the tapped atom side', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final atom = box.hitMap.hitBoxes.firstWhere(
      (hit) => !hit.ref.isRoot && hit.ref.slotIndex == null,
    );
    final local = Offset(atom.rect.right - 1, atom.rect.center.dy);

    await tester.tapAt(box.localToGlobal(local));
    await tester.pump();

    check(controller.selection.extent)
        .equals(moveRight(controller.document, atom.position));
  });

  testWidgets('focus shows a blinking caret; moves never re-lower', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    check(box.caretPosition).isNull;

    await tester.tap(find.byType(RenderMathEditable));
    await tester.pump();

    check(box.caretPosition).isNotNull;
    check(box.caretBlinkEnabled).isTrue;
    check(box.caretPosition).equals(controller.selection.extent);

    final root = box.root;
    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await tester.pump();
    check(identical(box.root, root)).isTrue;
  });

  testWidgets('edits notify onChanged with canonical LaTeX', (tester) async {
    final controller = MathEditingController();
    final changed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MathField(controller: controller, onChanged: changed.add),
        ),
      ),
    );
    controller.insertSymbol('x');
    await tester.pump();
    check(changed).deepEquals(<String>['x']);
  });

  testWidgets('MathKeyboardType resolves per platform', (tester) async {
    check(
      MathKeyboardType.platformDefault.resolve(
        platform: TargetPlatform.android,
      ),
    ).equals(MathKeyboardType.custom);
    check(
      MathKeyboardType.platformDefault.resolve(platform: TargetPlatform.iOS),
    ).equals(MathKeyboardType.custom);
    check(
      MathKeyboardType.platformDefault.resolve(platform: TargetPlatform.linux),
    ).equals(MathKeyboardType.none);
    check(MathKeyboardType.system.resolve(platform: TargetPlatform.android))
        .equals(MathKeyboardType.system);
  });

  testWidgets('tapping outside unfocuses the field', (tester) async {
    final focus = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              MathField(focusNode: focus),
              const Text('outside'),
            ],
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    check(focus.hasFocus).isTrue;

    await tester.tap(find.text('outside'));
    await tester.pump();
    check(focus.hasFocus).isFalse;
  });
}
