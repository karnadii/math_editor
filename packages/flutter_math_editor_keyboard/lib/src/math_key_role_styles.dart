/// Resolves the colour of every key role from a palette and enforces its
/// contrast thresholds.
///
/// This is a pure value type: it needs no engine theme and no `BuildContext`,
/// just a [MathEditorPalette], a [Brightness] and the optional overrides from
/// a [MathKeyboardThemeData]. Every fill/glyph pair is checked at runtime and
/// blended toward a reachable extreme when a custom `ColorScheme` falls short
/// — the same technique the current `_readableActiveColor` uses.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart' show Brightness, Color, immutable;

import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;

import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_keyboard_theme_data.dart' show MathKeyboardThemeData;

/// What a key is for, which decides its colours.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathKeyRole {
  const MathKeyRole._(this.name);

  /// Letters, operators, templates, Greek, Space.
  static const MathKeyRole neutral = MathKeyRole._('neutral');

  /// The keys of the number pad.
  static const MathKeyRole digit = MathKeyRole._('digit');

  /// ⇧ ⌫ ‹ › ↑ ↓ Tab `\` text-mode, cell/row/col.
  static const MathKeyRole function = MathKeyRole._('function');

  /// ↵ (and the latched-Shift active state).
  static const MathKeyRole primary = MathKeyRole._('primary');

  /// Every value of this release, in display order. The list can grow.
  static const List<MathKeyRole> values = <MathKeyRole>[
    neutral,
    digit,
    function,
    primary,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathKeyRole.$name';
}

/// The resolved colours for one key role.
///
/// [pressed], [hovered] and [focused] are the state fills:
/// 12%, 8% and 10% blends of the role's glyph over its fill.
final class MathKeyStyle {
  /// Creates a resolved style.
  const MathKeyStyle({
    required this.fill,
    required this.glyph,
    required this.pressed,
    required this.hovered,
    required this.focused,
  });

  /// Resting fill of the key.
  final Color fill;

  /// Glyph (text or icon) colour on [fill]; meets 4.5:1.
  final Color glyph;

  /// Pressed fill: 12% of [glyph] over [fill].
  final Color pressed;

  /// Hovered fill: 8% of [glyph] over [fill].
  final Color hovered;

  /// Focused fill: 10% of [glyph] over [fill], plus the focus ring.
  final Color focused;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathKeyStyle &&
          other.fill == fill &&
          other.glyph == glyph &&
          other.pressed == pressed &&
          other.hovered == hovered &&
          other.focused == focused;

  @override
  int get hashCode => Object.hash(fill, glyph, pressed, hovered, focused);
}

/// All colours needed to paint the keyboard.
///
/// Fields are immutable; use [MathKeyRoleStyles.resolve] to derive an
/// instance. No engine types appear here, so this can be tested without
/// mounting a keyboard.
final class MathKeyRoleStyles {
  const MathKeyRoleStyles._({
    required this.keyboardBackground,
    required this.dividerColor,
    required this.dividerWidth,
    required this.neutral,
    required this.digit,
    required this.function,
    required this.primary,
    required this.active,
    required this.focusRingColor,
    required this.focusRingWidth,
    required this.caretTargetPlaceholder,
    required this.otherPlaceholder,
    required this.placeholderOutlineWidth,
    required this.captionColor,
    required this.hintColor,
    required this.popupBackground,
    required this.popupText,
    required this.popupHighlight,
    required this.popupHighlightText,
    required this.disabledForeground,
    required this.headerUtilityColor,
    required this.headerUtilityHover,
    required this.headerUtilityPressed,
    required this.selectedTabColor,
    required this.highContrastBorder,
    required this.borderColor,
    required this.borderWidth,
  });

  /// "Keyboard background | `surfaceContainer` (T94) |
  /// `surfaceContainerLowest` (T4)" (light | dark).
  final Color keyboardBackground;

  /// "Top edge and header divider | 1 dp `outlineVariant`" (both schemes).
  final Color dividerColor;

  /// Width of [dividerColor], 1 dp.
  final double dividerWidth;

  /// Resolved style for neutral keys.
  final MathKeyStyle neutral;

  /// Resolved style for the number pad: a light tint of `primary` over the
  /// neutral fill, so the digits stand out without looking pressed.
  final MathKeyStyle digit;

  /// Resolved style for function keys.
  final MathKeyStyle function;

  /// Resolved style for primary keys (↵).
  final MathKeyStyle primary;

  /// Active (latched Shift): `primary` fill and `onPrimary` glyph.
  final MathKeyStyle active;

  /// "Focus | 2 dp `primary` ring (`KeyboardFocusTheme.border`)".
  final Color focusRingColor;

  /// Width of [focusRingColor], 2 dp.
  final double focusRingWidth;

  /// "Placeholder, caret-target slot | `primary` fill".
  final Color caretTargetPlaceholder;

  /// "Placeholder, other slots | 1.25·sf `onSurfaceVariant` outline".
  final Color otherPlaceholder;

  /// Width of [otherPlaceholder], 1.25·sf.
  final double placeholderOutlineWidth;

  /// Caption colour, `onSurfaceVariant`.
  final Color captionColor;

  /// Corner alternate hint badge colour; meets 4.5:1 against neutral and
  /// function fills in light and dark schemes.
  final Color hintColor;

  /// "Popup | `surfaceContainerLowest` + shadow / `surfaceContainerHighest`".
  final Color popupBackground;

  /// Popup glyph colour (`onSurface`).
  final Color popupText;

  /// "highlighted cell `secondaryContainer`".
  final Color popupHighlight;

  /// Glyph colour on [popupHighlight]; meets 4.5:1.
  final Color popupHighlightText;

  /// "Disabled undo/redo | `onSurface` at 38%".
  final Color disabledForeground;

  /// Header utility button colour (undo, redo, dismiss) when enabled; meets
  /// 3:1 against [keyboardBackground].
  final Color headerUtilityColor;

  /// Desktop hover fill for header utility buttons.
  final Color headerUtilityHover;

  /// Pressed fill for header utility buttons.
  final Color headerUtilityPressed;

  /// "selected tab `primary` on the background (≥ 5.5)".
  final Color selectedTabColor;

  /// Whether `MediaQuery.highContrast` calls for the extra 1 dp border.
  final bool highContrastBorder;

  /// Colour of the high-contrast border (`outline`).
  final Color borderColor;

  /// Width of [borderColor]: 1 dp when [highContrastBorder], else 0.
  final double borderWidth;

  /// Returns the style for [role].
  MathKeyStyle styleFor(MathKeyRole role) => switch (role) {
    MathKeyRole.digit => digit,
    MathKeyRole.function => function,
    MathKeyRole.primary => primary,
    _ => neutral,
  };

  /// Accessible secondary text colour for a caption on [role]'s fill.
  Color captionFor(MathKeyRole role) =>
      _ensureContrast(captionColor, styleFor(role).fill, textThreshold);

  /// Accessible high-contrast outline colour for [role]'s fill.
  Color borderFor(MathKeyRole role) =>
      _ensureContrast(borderColor, styleFor(role).fill, stateThreshold);

  /// WCAG contrast ratio of two opaque colours, 1.0 to 21.0.
  static double contrastRatio(Color a, Color b) {
    final lighter = math.max(a.computeLuminance(), b.computeLuminance());
    final darker = math.min(a.computeLuminance(), b.computeLuminance());
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Text and icons need 4.5:1.
  static const double textThreshold = 4.5;

  /// States, focus rings and placeholders need 3:1.
  static const double stateThreshold = 3.0;

  /// Resolves every role colour for [brightness].
  ///
  /// [palette] supplies the M3 tones, [overrides] any caller overrides from
  /// [MathKeyboardThemeData], [scaleFactor] the width scale `sf` (only used
  /// for the 1.25·sf placeholder outline), and [highContrast] mirrors
  /// `MediaQuery.highContrast`.
  factory MathKeyRoleStyles.resolve({
    required MathEditorPalette palette,
    required Brightness brightness,
    MathKeyboardThemeData? overrides,
    double scaleFactor = MathKeyboardMetrics.minScale,
    bool highContrast = false,
  }) {
    final light = brightness == Brightness.light;

    final background = light
        ? palette.surfaceContainer
        : palette.surfaceContainerLowest;
    final neutralFill =
        overrides?.neutralFill ??
        (light ? palette.surfaceContainerLowest : palette.surfaceContainerHigh);
    final functionFill =
        overrides?.functionFill ??
        (light ? palette.surfaceDim : palette.surfaceBright);
    final digitFill =
        overrides?.digitFill ??
        Color.alphaBlend(
          palette.primary.withValues(alpha: light ? 0.12 : 0.18),
          neutralFill,
        );
    final digitGlyph = _ensureContrast(
      overrides?.digitGlyph ?? overrides?.neutralGlyph ?? palette.onSurface,
      digitFill,
      textThreshold,
    );
    final neutralGlyphBase = overrides?.neutralGlyph ?? palette.onSurface;
    final functionGlyphBase = overrides?.functionGlyph ?? palette.onSurface;
    final primaryBase = overrides?.primaryFill ?? palette.primary;
    final primaryGlyphBase = overrides?.primaryGlyph ?? palette.onPrimary;

    // The accent is also used as text for the selected tab on the background,
    // so satisfy the strict text threshold first; that also covers the 3:1
    // requirement for ↵ and the focus ring against the same background.
    final accent = _ensureContrast(primaryBase, background, textThreshold);
    final primaryGlyph = _ensureContrast(
      primaryGlyphBase,
      accent,
      textThreshold,
    );

    final neutralGlyph = _ensureContrast(
      neutralGlyphBase,
      neutralFill,
      textThreshold,
    );
    final functionGlyph = _ensureContrast(
      functionGlyphBase,
      functionFill,
      textThreshold,
    );

    // Active Shift uses the accent fill but must still read as a distinct
    // state against an idle function key (>= 3:1).
    final activeFill = _ensureContrast(accent, functionFill, stateThreshold);
    final activeGlyph = _ensureContrast(
      primaryGlyph,
      activeFill,
      textThreshold,
    );

    final popupBackground = light
        ? palette.surfaceContainerLowest
        : palette.surfaceContainerHighest;
    // A surface-family chip, not the primary-tinted active
    // fill. Light: the darker surface tone (not the near-black
    // inverse surface) as long as it steps visibly away
    // from the popup body; high-contrast schemes collapse the surface tones,
    // so they keep the inverse surface. Dark: the inverse surface is a light
    // tone, so it already reads as a chip without being black.
    final softChip =
        light && contrastRatio(palette.surfaceDim, popupBackground) >= 1.15;
    final popupHighlight = softChip
        ? palette.surfaceDim
        : palette.inverseSurface;
    final popupHighlightGlyph = softChip
        ? palette.onSurface
        : palette.onInverseSurface;

    final border = _ensureContrast(
      palette.outline,
      neutralFill,
      stateThreshold,
    );
    final utilityColor = _ensureContrast(
      palette.onSurface,
      background,
      stateThreshold,
    );

    final hintBase = _ensureContrast(
      palette.onSurfaceVariant,
      neutralFill,
      textThreshold,
    );
    final hintColor = _ensureContrast(hintBase, functionFill, textThreshold);

    return MathKeyRoleStyles._(
      keyboardBackground: background,
      dividerColor: palette.outlineVariant,
      dividerWidth: MathKeyboardMetrics.headerDividerWidth,
      neutral: _style(neutralFill, neutralGlyph),
      digit: _style(digitFill, digitGlyph),
      function: _style(functionFill, functionGlyph),
      primary: _style(accent, primaryGlyph),
      active: _style(activeFill, activeGlyph),
      focusRingColor: _ensureContrast(accent, background, stateThreshold),
      focusRingWidth: 2,
      caretTargetPlaceholder: _ensureContrast(
        accent,
        neutralFill,
        stateThreshold,
      ),
      otherPlaceholder: _ensureContrast(
        palette.onSurfaceVariant,
        neutralFill,
        stateThreshold,
      ),
      placeholderOutlineWidth: 1.25 * scaleFactor,
      captionColor: _ensureContrast(
        palette.onSurfaceVariant,
        neutralFill,
        textThreshold,
      ),
      hintColor: hintColor,
      popupBackground: popupBackground,
      popupText: _ensureContrast(
        palette.onSurface,
        popupBackground,
        textThreshold,
      ),
      popupHighlight: popupHighlight,
      popupHighlightText: _ensureContrast(
        popupHighlightGlyph,
        popupHighlight,
        textThreshold,
      ),
      disabledForeground: palette.onSurface.withValues(alpha: 0.38),
      headerUtilityColor: utilityColor,
      headerUtilityHover: Color.alphaBlend(
        utilityColor.withValues(alpha: 0.08),
        background,
      ),
      headerUtilityPressed: Color.alphaBlend(
        utilityColor.withValues(alpha: 0.12),
        background,
      ),
      selectedTabColor: accent,
      highContrastBorder: highContrast,
      borderColor: border,
      borderWidth: highContrast ? MathKeyboardMetrics.headerDividerWidth : 0,
    );
  }

  static MathKeyStyle _style(Color fill, Color glyph) => MathKeyStyle(
    fill: fill,
    glyph: glyph,
    pressed: Color.alphaBlend(glyph.withValues(alpha: 0.12), fill),
    hovered: Color.alphaBlend(glyph.withValues(alpha: 0.08), fill),
    focused: Color.alphaBlend(glyph.withValues(alpha: 0.10), fill),
  );

  /// Returns [color] unchanged when it already meets [threshold] against
  /// [background]. Otherwise blends toward the nearest reachable extreme.
  ///
  /// Tries the conventional direction first (white on a dark background,
  /// black on a light one) and falls back to the opposite extreme when the
  /// background's mid-tone makes the first direction unable to reach the
  /// threshold at all.
  static Color _ensureContrast(
    Color color,
    Color background,
    double threshold,
  ) {
    if (contrastRatio(color, background) >= threshold) return color;
    final dark = background.computeLuminance() < 0.5;
    final first = dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    final second = dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    return _blendToward(color, first, background, threshold) ??
        _blendToward(color, second, background, threshold) ??
        (contrastRatio(first, background) >= contrastRatio(second, background)
            ? first
            : second);
  }

  static Color? _blendToward(
    Color color,
    Color target,
    Color background,
    double threshold,
  ) {
    for (var amount = 0.05; amount <= 1.0; amount += 0.05) {
      final candidate = Color.alphaBlend(
        target.withValues(alpha: amount),
        color,
      );
      if (contrastRatio(candidate, background) >= threshold) return candidate;
    }
    return null;
  }
}
