/// The command popover derives its colours from the ambient `Theme`.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _popover(ThemeData theme) => MaterialApp(
  theme: theme,
  home: Scaffold(
    body: CommandPopover(
      query: 'si',
      suggestions: const <String>['sin', 'sinh', 'arcsin'],
    ),
  ),
);

BoxDecoration _decoration(WidgetTester tester) {
  final containers = tester.widgetList<Container>(
    find.descendant(
      of: find.byType(CommandPopover),
      matching: find.byType(Container),
    ),
  );
  return containers
          .firstWhere((widget) => widget.decoration is BoxDecoration)
          .decoration!
      as BoxDecoration;
}

void main() {
  for (final entry in <(String, ThemeData)>[
    ('light', ThemeData.light()),
    ('dark', ThemeData.dark()),
  ]) {
    final name = entry.$1;
    final theme = entry.$2;

    testWidgets('$name popover colours come from the theme', (tester) async {
      await tester.pumpWidget(_popover(theme));
      final colors = theme.colorScheme;
      final decoration = _decoration(tester);

      check(decoration.color).equals(colors.surface);
      check((decoration.border! as Border).top.color).equals(colors.outline);
    });
  }

  testWidgets('popover text uses the themed foreground', (tester) async {
    final theme = ThemeData.dark();
    await tester.pumpWidget(_popover(theme));

    final text = tester.widget<Text>(find.text(r'\sin'));
    check(text.style?.color).equals(theme.colorScheme.onSurface);
  });
}
