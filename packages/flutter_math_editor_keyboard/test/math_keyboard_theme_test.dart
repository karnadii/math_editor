import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart'
    show MathKeyRole, MathKeyRoleStyles;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_role_theme.dart'
    show buildRoleKeyboardTheme;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;
import 'package:flutter_test/flutter_test.dart';

import 'support/key_fixtures.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;

import 'support/keyboard_pages.dart';

Widget _keyboard(ThemeData theme) => MaterialApp(
  theme: theme,
  home: Scaffold(
    body: MathKeyboard(
      controller: MathEditingController(),
      layout: layoutWithTabs,
    ),
  ),
);

MathKeyRoleStyles _styles(ThemeData theme) => MathKeyRoleStyles.resolve(
  palette: MathEditorPalette.fromColorScheme(theme.colorScheme),
  brightness: theme.brightness,
  overrides: null,
  scaleFactor: 1.0,
  highContrast: false,
);

void main() {
  for (final entry in <(String, ThemeData)>[
    ('light', ThemeData.light()),
    ('dark', ThemeData.dark()),
  ]) {
    final name = entry.$1;
    final theme = entry.$2;

    testWidgets('$name tab labels come from the theme', (tester) async {
      await tester.pumpWidget(_keyboard(theme));
      final styles = _styles(theme);
      final colors = theme.colorScheme;

      // The visual tab labels are symbolic ids, not old tab names.
      final active = tester.widget<Text>(find.text('123'));
      final inactive = tester.widget<Text>(find.text('f(x)'));
      check(active.style?.color).equals(styles.selectedTabColor);
      check(inactive.style?.color).equals(colors.onSurfaceVariant);
    });
  }

  testWidgets('the alternates popup is themed', (tester) async {
    final theme = ThemeData.dark();
    final layout = MathKeyboardLayout(<MathKeyboardTab>[
      MathKeyboardTab(
        label: 'Custom',
        rows: <List<MathKeyConfig>>[
          <MathKeyConfig>[
            textKey(
              'a',
              semanticLabel: 'Letter a',
              action: MathKeyControllerAction(
                (controller) => controller.insertSymbol('a'),
              ),
              alternates: <MathKeyConfig>[
                textKey(
                  'A',
                  semanticLabel: 'A alternate',
                  action: MathKeyControllerAction(
                    (controller) => controller.insertSymbol('A'),
                  ),
                ),
                textKey(
                  'B',
                  semanticLabel: 'B alternate',
                  action: MathKeyControllerAction(
                    (controller) => controller.insertSymbol('B'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: MathKeyboard(
            controller: MathEditingController(),
            layout: layout,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey<String>('math-key-0.r0c0'))),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final popup = find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup);
    expect(popup, findsOneWidget);

    // Read the colors the open popup actually rendered: deriving them on the
    // host would pass even if the popup were wired to the wrong theme.
    final styles = _styles(theme);
    final expected = buildRoleKeyboardTheme(
      styles: styles,
      role: MathKeyRole.neutral,
      textScale: 1.0,
    ).popup!;
    final highlighted = find.byKey(LayeredKeyboardWidgetKeys.alternateCell(0));
    final normal = find.byKey(LayeredKeyboardWidgetKeys.alternateCell(1));
    final highlightedText = tester.widget<Text>(
      find.descendant(of: highlighted, matching: find.byType(Text)),
    );
    final normalText = tester.widget<Text>(
      find.descendant(of: normal, matching: find.byType(Text)),
    );
    check(highlightedText.style?.color).equals(expected.highlightTextColor);
    check(normalText.style?.color).equals(expected.textColor);

    Finder coloredContainer(Finder root) => find.descendant(
      of: root,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color != null,
      ),
    );
    final background = tester.widget<Container>(coloredContainer(popup).first);
    check((background.decoration! as BoxDecoration).color)
        .equals(expected.backgroundColor);
    // The highlighted cell is the inverseSurface chip; the latched
    // Shift keeps its own active fill via KeyboardTheme.modifierActiveColor.
    final highlight = tester.widget<Container>(
      coloredContainer(highlighted).first,
    );
    check((highlight.decoration! as BoxDecoration).color)
        .equals(styles.popupHighlight);
    check(expected.highlightTextColor).equals(styles.popupHighlightText);

    await gesture.up();
    await tester.pumpAndSettle();
  });
}
