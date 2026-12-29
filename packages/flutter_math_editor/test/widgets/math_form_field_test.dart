import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathFormFieldState;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show CommandCatalogue, MathConstructPolicy;

Widget _form({
  required GlobalKey<FormState> formKey,
  MathEditingController? controller,
  FocusNode? focusNode,
  String? initialValue,
  String? Function(String?)? validator,
  void Function(String?)? onSaved,
  ValueChanged<String>? onChanged,
  InputDecoration decoration = const InputDecoration(labelText: 'Expression'),
  bool enabled = true,
  bool readOnly = false,
  bool autofocus = false,
  bool enableCommandMode = true,
  String? semanticLabel,
  CommandCatalogue? commandCatalogue,
  SpokenMathConfig? spokenMath,
  MathClipboard? clipboard,
  MathConstructPolicy? constructPolicy,
  ValueChanged<String>? onSubmitted,
  VoidCallback? onEditingComplete,
  AutovalidateMode autovalidateMode = AutovalidateMode.disabled,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Form(
        key: formKey,
        child: MathFormField(
          controller: controller,
          focusNode: focusNode,
          initialValue: initialValue,
          enabled: enabled,
          readOnly: readOnly,
          autofocus: autofocus,
          enableCommandMode: enableCommandMode,
          semanticLabel: semanticLabel,
          commandCatalogue: commandCatalogue,
          spokenMath: spokenMath,
          clipboard: clipboard,
          constructPolicy: constructPolicy,
          decoration: decoration,
          validator: validator,
          onSaved: onSaved,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          onEditingComplete: onEditingComplete,
          autovalidateMode: autovalidateMode,
        ),
      ),
    ),
  );
}

String? _required(String? value) =>
    value == null || value.isEmpty ? 'Expression is required' : null;

void main() {
  testWidgets('rebuilding the owned initial value is not a user edit', (
    tester,
  ) async {
    final formKey = GlobalKey<FormState>();
    final changes = <String>[];
    await tester.pumpWidget(
      _form(formKey: formKey, initialValue: 'x', onChanged: changes.add),
    );
    await tester.pumpWidget(
      _form(formKey: formKey, initialValue: 'y', onChanged: changes.add),
    );

    check(tester.takeException()).isNull;
    final field = tester.state<MathFormFieldState>(find.byType(MathFormField));
    check(field.value).equals('y');
    check(field.hasInteractedByUser).isFalse;
    check(changes).isEmpty;
  });

  testWidgets('reset does not turn on interaction-based validation again', (
    tester,
  ) async {
    final formKey = GlobalKey<FormState>();
    final changes = <String>[];
    await tester.pumpWidget(
      _form(
        formKey: formKey,
        initialValue: '',
        onChanged: changes.add,
        validator: _required,
        autovalidateMode: AutovalidateMode.onUserInteraction,
      ),
    );

    final field = tester.state<MathFormFieldState>(find.byType(MathFormField));
    tester
        .widget<MathField>(find.byType(MathField))
        .controller!
        .insertSymbol('x');
    await tester.pump();
    check(field.hasInteractedByUser).isTrue;

    formKey.currentState!.reset();
    await tester.pump();

    check(field.value).equals('');
    check(field.hasInteractedByUser).isFalse;
    check(field.errorText).isNull;
    check(changes).deepEquals(<String>['x', '']);
  });

  testWidgets('validate() fails and shows the decoration error text', (
    tester,
  ) async {
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(
      _form(formKey: formKey, initialValue: '', validator: _required),
    );

    check(formKey.currentState!.validate()).isFalse;
    await tester.pump();

    expect(find.text('Expression is required'), findsOneWidget);
    final field = tester.widget<MathField>(find.byType(MathField));
    check(field.decoration?.errorText).equals('Expression is required');
    check(field.decoration?.labelText).equals('Expression');
  });

  testWidgets('validate() succeeds for valid input', (tester) async {
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(
      _form(formKey: formKey, initialValue: r'x^2', validator: _required),
    );

    check(formKey.currentState!.validate()).isTrue;
    await tester.pump();

    expect(find.text('Expression is required'), findsNothing);
    final field = tester.widget<MathField>(find.byType(MathField));
    check(field.decoration?.errorText).isNull;
  });

  testWidgets('save() calls onSaved with the canonical LaTeX', (tester) async {
    final formKey = GlobalKey<FormState>();
    String? saved;
    final controller = MathEditingController();
    await tester.pumpWidget(
      _form(
        formKey: formKey,
        controller: controller,
        onSaved: (v) => saved = v,
      ),
    );

    controller.insertLatex(r'\frac{a}{b}');
    await tester.pump();
    formKey.currentState!.save();

    check(saved).equals(r'\frac{a}{b}');
    check(saved).equals(controller.latex);
  });

  testWidgets('forwards enabled and semanticLabel to the inner field', (
    tester,
  ) async {
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(
      _form(formKey: formKey, enabled: false, semanticLabel: 'Result'),
    );

    final field = tester.widget<MathField>(find.byType(MathField));
    check(field.enabled).isFalse;
    check(field.semanticLabel).equals('Result');
  });

  testWidgets('onChanged fires with canonical LaTeX', (tester) async {
    final formKey = GlobalKey<FormState>();
    final changes = <String>[];
    final controller = MathEditingController();
    await tester.pumpWidget(
      _form(formKey: formKey, controller: controller, onChanged: changes.add),
    );

    controller.insertSymbol('x');
    await tester.pump();

    check(changes).deepEquals(<String>['x']);
  });

  testWidgets('forwards parity parameters to the inner field', (tester) async {
    final formKey = GlobalKey<FormState>();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final clipboard = InMemoryMathClipboard();
    final catalogue = CommandCatalogue();
    final policy = MathConstructPolicy.calculator;
    const spoken = SpokenMathConfig(strings: SpokenMathStrings());
    final submitted = <String>[];
    var completed = 0;

    await tester.pumpWidget(
      _form(
        formKey: formKey,
        focusNode: focus,
        readOnly: true,
        autofocus: true,
        enableCommandMode: false,
        commandCatalogue: catalogue,
        spokenMath: spoken,
        clipboard: clipboard,
        constructPolicy: policy,
        onSubmitted: submitted.add,
        onEditingComplete: () => completed++,
      ),
    );

    final field = tester.widget<MathField>(find.byType(MathField));
    check(field.readOnly).isTrue;
    check(field.autofocus).isTrue;
    check(field.enableCommandMode).isFalse;
    check(field.commandCatalogue).identicalTo(catalogue);
    check(field.spokenMath).identicalTo(spoken);
    check(field.clipboard).identicalTo(clipboard);
    check(field.constructPolicy).identicalTo(policy);
    check(field.onSubmitted).equals(submitted.add);
    check(field.onEditingComplete).isNotNull();
    check(completed).equals(0);
  });

  testWidgets('readOnly blocks typing through the form field', (tester) async {
    final formKey = GlobalKey<FormState>();
    final controller = MathEditingController();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _form(
        formKey: formKey,
        controller: controller,
        focusNode: focus,
        readOnly: true,
      ),
    );
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();

    check(controller.latex).isEmpty;
    check(focus.hasFocus).isTrue;
  });

  testWidgets('autofocus focuses the forwarded node', (tester) async {
    final formKey = GlobalKey<FormState>();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _form(formKey: formKey, focusNode: focus, autofocus: true),
    );
    await tester.pump();

    check(focus.hasFocus).isTrue;
  });

  testWidgets('paste reads from the forwarded clipboard', (tester) async {
    final formKey = GlobalKey<FormState>();
    final controller = MathEditingController();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _form(
        formKey: formKey,
        controller: controller,
        focusNode: focus,
        clipboard: InMemoryMathClipboard(initialText: 'x'),
      ),
    );
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump();

    check(controller.latex).equals('x');
  });

  testWidgets('Enter runs the forwarded submit callbacks', (tester) async {
    final formKey = GlobalKey<FormState>();
    final controller = MathEditingController(initialLatex: 'x');
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final submitted = <String>[];
    var completed = 0;
    await tester.pumpWidget(
      _form(
        formKey: formKey,
        controller: controller,
        focusNode: focus,
        onSubmitted: submitted.add,
        onEditingComplete: () => completed++,
      ),
    );
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    check(completed).equals(1);
    check(submitted).deepEquals(<String>['x']);
  });
}
