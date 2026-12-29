import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

Widget _field(MathEditingController controller, ValueChanged<String> changed) {
  return MaterialApp(
    home: Scaffold(
      body: MathField(controller: controller, onChanged: changed),
    ),
  );
}

void main() {
  testWidgets('copy, cut, paste and undo through a MathField', (tester) async {
    final controller = MathEditingController(initialLatex: 'abc');
    final clipboard = InMemoryMathClipboard();
    final changed = <String>[];
    await tester.pumpWidget(_field(controller, changed.add));
    expect(find.byType(MathField), findsOneWidget);

    controller.selection = MathSelection(
      base: MathPosition(offset: 1),
      extent: MathPosition(offset: 3),
    );
    await controller.copySelection(clipboard: clipboard);
    check(clipboard.text).equals('bc');
    check(changed).deepEquals(<String>[]);

    await controller.cutSelection(clipboard: clipboard);
    await tester.pump();
    check(controller.latex).equals('a');
    check(clipboard.text).equals('bc');
    check(changed).deepEquals(<String>['a']);

    controller.paste(r'\frac{b}{c}');
    await tester.pump();
    check(controller.latex).equals(r'a\frac{b}{c}');
    check(changed).deepEquals(<String>['a', r'a\frac{b}{c}']);
    expect(find.byType(RenderMathEditable), findsOneWidget);

    controller.undo();
    await tester.pump();
    check(controller.latex).equals('a');
    check(controller.selection.extent).equals(MathPosition(offset: 1));
    check(changed.last).equals('a');
  });
}
