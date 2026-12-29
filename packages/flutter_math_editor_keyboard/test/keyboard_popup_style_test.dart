import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart'
    show BorderRadius, Brightness, Color, Radius;
import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart'
    show MathKeyRole, MathKeyRoleStyles;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_role_theme.dart'
    show buildRoleKeyboardTheme;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

void main() {
  for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
    test('popup uses a surface chip in a pill ($brightness)', () {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF6750A4),
        brightness: brightness,
      );
      final styles = MathKeyRoleStyles.resolve(
        palette: MathEditorPalette.fromColorScheme(scheme),
        brightness: brightness,
      );
      final theme = buildRoleKeyboardTheme(
        styles: styles,
        role: MathKeyRole.neutral,
        textScale: 1,
      );
      final popup = theme.popup!;
      final light = brightness == Brightness.light;
      check(
        popup.highlightColor,
        because: 'selected cell fill is a surface tone, never the primary',
      ).equals(light ? scheme.surfaceDim : scheme.inverseSurface);
      check(
        popup.highlightTextColor,
        because: 'selected cell glyph matches the chip',
      ).equals(light ? scheme.onSurface : scheme.onInverseSurface);
      check(
        popup.borderRadius,
        because: 'fully rounded pill (>= 999)',
      ).equals(const BorderRadius.all(Radius.circular(999)));
      check(
        theme.actionKeyActiveColor,
        because: 'latched Shift keeps its own active fill, not the popup chip',
      ).equals(styles.active.fill);
      check(
        theme.effectiveActionKeyActiveColor,
        because: 'modifier active colour is the dedicated active fill',
      ).equals(styles.active.fill);
    });
  }
}
