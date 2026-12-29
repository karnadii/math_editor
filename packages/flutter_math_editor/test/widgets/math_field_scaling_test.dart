import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart';

Future<void> _pumpField(
  WidgetTester tester, {
  required double textScale,
  required MathEditingController controller,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: MathField(controller: controller)),
      ),
    ),
  );
}

EdgeInsets _effectivePadding(WidgetTester tester) {
  final decorator = tester.widget<InputDecorator>(
    find.byType(InputDecorator).first,
  );
  return decorator.decoration.contentPadding! as EdgeInsets;
}

MathRenderStyle _renderStyle(WidgetTester tester) {
  final state = tester.state<MathFieldState>(find.byType(MathField));
  return state.renderBox!.style;
}

void main() {
  testWidgets('100% text scale keeps the base chrome metrics', (tester) async {
    final controller = MathEditingController(initialLatex: 'x');
    await _pumpField(tester, textScale: 1, controller: controller);

    _checkPadding(_effectivePadding(tester), 12, 14);
    final style = _renderStyle(tester);
    check(style.fontSize).equals(22);
    check(style.cursorWidth).equals(2);
    check(style.placeholderBorderWidth).equals(1);
  });

  testWidgets('200% text scale scales padding, caret and placeholder border', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x');
    await _pumpField(tester, textScale: 2, controller: controller);

    // Without the refresh all four stayed at 12/10, 2.0 and 1
    // regardless of MediaQuery.textScaler.
    _checkPadding(_effectivePadding(tester), 24, 28);
    final style = _renderStyle(tester);
    check(style.fontSize).equals(44);
    check(style.cursorWidth).equals(4);
    check(style.placeholderBorderWidth).equals(2);
  });

  testWidgets('an empty field scales its placeholder border too', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, textScale: 2, controller: controller);

    check(_renderStyle(tester).placeholderBorderWidth).equals(2);
    check(_renderStyle(tester).cursorWidth).equals(4);
    _checkPadding(_effectivePadding(tester), 24, 28);
  });

  testWidgets('the caret scroll margin scales with the text size', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x');
    await _pumpField(tester, textScale: 1, controller: controller);
    final at100 = tester
        .state<MathFieldState>(find.byType(MathField))
        .scrollMargin;

    await _pumpField(tester, textScale: 2, controller: controller);
    final at200 = tester
        .state<MathFieldState>(find.byType(MathField))
        .scrollMargin;

    check(at100).equals(13.2);
    check(at200).equals(26.4);
  });
}

void _checkPadding(EdgeInsets padding, double horizontal, double vertical) {
  check(padding.left).equals(horizontal);
  check(padding.right).equals(horizontal);
  check(padding.top).equals(vertical);
  check(padding.bottom).equals(vertical);
}
