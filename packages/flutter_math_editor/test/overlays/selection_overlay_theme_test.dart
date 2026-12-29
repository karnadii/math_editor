/// The selection handles derive their colour from the ambient `Theme`.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

Widget _field(ThemeData theme, MathEditingController controller) => MaterialApp(
  theme: theme,
  home: Scaffold(
    body: SizedBox(
      width: 360,
      height: 160,
      child: MathField(
        controller: controller,
        autofocus: true,
        keyboardType: MathKeyboardType.system,
      ),
    ),
  ),
);

Future<void> _select(
  WidgetTester tester,
  MathEditingController controller,
) async {
  controller.selection = MathSelection(
    base: MathPosition(offset: 0),
    extent: MathPosition(offset: 2),
  );
  await tester.pump();
  await tester.pump();
}

Color? _dot(WidgetTester tester, Key grip) {
  final dot = tester.widget<Container>(
    find.descendant(of: find.byKey(grip), matching: find.byType(Container)),
  );
  return (dot.decoration! as BoxDecoration).color;
}

void main() {
  for (final entry in <(String, ThemeData)>[
    ('light', ThemeData.light()),
    ('dark', ThemeData.dark()),
  ]) {
    final name = entry.$1;
    final theme = entry.$2;

    testWidgets('$name handles come from the theme', (tester) async {
      final controller = MathEditingController(initialLatex: 'ab');
      await tester.pumpWidget(_field(theme, controller));
      await _select(tester, controller);

      final expected = theme.colorScheme.primary;
      check(_dot(tester, mathSelectionBaseHandleKey)).equals(expected);
      check(_dot(tester, mathSelectionExtentHandleKey)).equals(expected);
      final stems = tester.widgetList<Container>(
        find.byWidgetPredicate(
          (widget) => widget is Container && widget.constraints?.maxWidth == 2,
        ),
      );
      check(stems.map((stem) => stem.color))
          .deepEquals(<Color>[expected, expected]);
    });
  }
}
