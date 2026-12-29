import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart' show Brightness, Color;
import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart'
    show MathKeyRole, MathKeyRoleStyles;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

MathEditorPalette _palette() => MathEditorPalette.fromColorScheme(
  ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4)),
);

void main() {
  group('mapping for the default seed', () {
    test('light roles use the exact ColorScheme tones', () {
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4));
      final s = MathKeyRoleStyles.resolve(
        palette: MathEditorPalette.fromColorScheme(scheme),
        brightness: Brightness.light,
      );
      check(s.keyboardBackground).equals(scheme.surfaceContainer);
      check(s.dividerColor).equals(scheme.outlineVariant);
      check(s.neutral.fill).equals(scheme.surfaceContainerLowest);
      check(s.neutral.glyph).equals(scheme.onSurface);
      check(s.function.fill).equals(scheme.surfaceDim);
      check(s.function.glyph).equals(scheme.onSurface);
      check(s.primary.fill).equals(scheme.primary);
      check(s.primary.glyph).equals(scheme.onPrimary);
      check(s.active.fill).equals(scheme.primary);
      check(s.active.glyph).equals(scheme.onPrimary);
      check(s.popupBackground).equals(scheme.surfaceContainerLowest);
      check(s.popupHighlight).equals(scheme.surfaceDim);
      check(s.borderColor).equals(scheme.outline);
    });

    test('dark roles use the exact ColorScheme tones', () {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF6750A4),
        brightness: Brightness.dark,
      );
      final s = MathKeyRoleStyles.resolve(
        palette: MathEditorPalette.fromColorScheme(scheme),
        brightness: Brightness.dark,
      );
      check(s.keyboardBackground).equals(scheme.surfaceContainerLowest);
      check(s.neutral.fill).equals(scheme.surfaceContainerHigh);
      check(s.function.fill).equals(scheme.surfaceBright);
      check(s.primary.fill).equals(scheme.primary);
      check(s.popupBackground).equals(scheme.surfaceContainerHighest);
      check(s.popupHighlight).equals(scheme.inverseSurface);
    });

    test('styleFor returns the matching role', () {
      final s = MathKeyRoleStyles.resolve(
        palette: _palette(),
        brightness: Brightness.light,
      );
      check(s.styleFor(MathKeyRole.neutral)).equals(s.neutral);
      check(s.styleFor(MathKeyRole.function)).equals(s.function);
      check(s.styleFor(MathKeyRole.primary)).equals(s.primary);
    });
  });

  group('state colours', () {
    test('pressed 12%, hovered 8%, focused 10% of the glyph over the fill', () {
      final s = MathKeyRoleStyles.resolve(
        palette: _palette(),
        brightness: Brightness.light,
      );
      final n = s.neutral;
      check(n.pressed)
          .equals(Color.alphaBlend(n.glyph.withValues(alpha: 0.12), n.fill));
      check(n.hovered)
          .equals(Color.alphaBlend(n.glyph.withValues(alpha: 0.08), n.fill));
      check(n.focused)
          .equals(Color.alphaBlend(n.glyph.withValues(alpha: 0.10), n.fill));
    });

    test('focus ring is 2 dp; placeholder outline is 1.25·sf', () {
      final s = MathKeyRoleStyles.resolve(
        palette: _palette(),
        brightness: Brightness.light,
        scaleFactor: 1.2,
      );
      check(s.focusRingWidth).equals(2);
      check(s.placeholderOutlineWidth).isCloseTo(1.5, 1e-9);
      check(s.dividerWidth).equals(1);
    });

    test('high contrast adds the 1 dp border flag', () {
      final plain = MathKeyRoleStyles.resolve(
        palette: _palette(),
        brightness: Brightness.light,
      );
      final high = MathKeyRoleStyles.resolve(
        palette: _palette(),
        brightness: Brightness.light,
        highContrast: true,
      );
      check(plain.highContrastBorder).isFalse;
      check(plain.borderWidth).equals(0);
      check(high.highContrastBorder).isTrue;
      check(high.borderWidth).equals(1);
    });
  });

  group('overrides', () {
    test('theme-data colours win over the scheme', () {
      const overrides = MathKeyboardThemeData(
        neutralFill: Color(0xFF112233),
        neutralGlyph: Color(0xFFDDEEFF),
        functionFill: Color(0xFF445566),
        // Dark enough to clear 4.5:1 against the light background, so the
        // override is used verbatim instead of being blended further.
        primaryFill: Color(0xFF0B3D91),
      );
      final s = MathKeyRoleStyles.resolve(
        palette: _palette(),
        brightness: Brightness.light,
        overrides: overrides,
      );
      check(s.neutral.fill).equals(const Color(0xFF112233));
      check(s.neutral.glyph).equals(const Color(0xFFDDEEFF));
      check(s.function.fill).equals(const Color(0xFF445566));
      check(s.primary.fill).equals(const Color(0xFF0B3D91));
    });

    test('a good scheme is not blended: the glyph is left untouched', () {
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4));
      final s = MathKeyRoleStyles.resolve(
        palette: MathEditorPalette.fromColorScheme(scheme),
        brightness: Brightness.light,
      );
      // A default seed already clears 4.5:1, so blending must be a no-op.
      check(s.neutral.glyph).equals(scheme.onSurface);
      check(s.function.glyph).equals(scheme.onSurface);
      check(s.primary.glyph).equals(scheme.onPrimary);
    });

    test('a bad scheme is blended up to the threshold', () {
      // Negative control: fill == glyph, so the raw contrast is exactly 1:1.
      const bad = Color(0xFF999999);
      const overrides = MathKeyboardThemeData(
        neutralFill: bad,
        neutralGlyph: bad,
      );
      final s = MathKeyRoleStyles.resolve(
        palette: _palette(),
        brightness: Brightness.light,
        overrides: overrides,
      );
      final raw = MathKeyRoleStyles.contrastRatio(bad, bad);
      check(raw).isCloseTo(1, 1e-9);
      check(s.neutral.glyph == bad).isFalse;
      check(
        MathKeyRoleStyles.contrastRatio(s.neutral.glyph, s.neutral.fill),
        because: 'blended glyph on the bad fill',
      ).isGreaterOrEqual(MathKeyRoleStyles.textThreshold);
    });
  });
}
