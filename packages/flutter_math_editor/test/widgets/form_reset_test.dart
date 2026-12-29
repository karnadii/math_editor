import 'package:checks/checks.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show MathFormFieldState;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _form({
  required GlobalKey<FormState> formKey,
  required String initialValue,
  MathEditingController? controller,
}) => MaterialApp(
  home: Scaffold(
    body: Form(
      key: formKey,
      child: MathFormField(controller: controller, initialValue: initialValue),
    ),
  ),
);

void main() {
  testWidgets('reset() restores the initial editor content', (tester) async {
    final formKey = GlobalKey<FormState>();
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await tester.pumpWidget(
      _form(
        formKey: formKey,
        initialValue: r'\frac{a}{b}',
        controller: controller,
      ),
    );
    await tester.pump();
    check(controller.latex).equals(r'\frac{a}{b}');

    controller.latex = r'x^2+1';
    await tester.pump();
    check(controller.latex).equals(r'x^2+1');

    formKey.currentState!.reset();
    await tester.pump();

    check(controller.latex).equals(r'\frac{a}{b}');
    final state = tester.state<MathFormFieldState>(find.byType(MathFormField));
    check(state.value).equals(r'\frac{a}{b}');
  });

  test('MathFormFieldState is exported from the public barrel', () {
    // Compiles only when the barrel exports the type.
    final Type type = MathFormFieldState;
    check(type.toString()).contains('MathFormFieldState');
  });
}
