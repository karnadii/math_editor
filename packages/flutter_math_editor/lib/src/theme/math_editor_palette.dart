/// Theme-derived colour palette shared by the keyboard and the overlays.
///
/// Every colour the virtual keyboard, command popover and selection handles
/// paint comes from the ambient [Theme]'s `ColorScheme`, so light and dark
/// themes are supported without any hard-coded values. This is an internal
/// implementation detail; it is deliberately not part of the public barrel.
library;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme, Theme;

/// The semantic colours used by the math keyboard and its overlays.
///
/// Instances are produced by [MathEditorPalette.of] from the nearest
/// [Theme]. Keeping them in one immutable value makes theme derivation
/// testable and prevents individual widgets from reaching for literal
/// colours. The keyboard roles map onto M3 tones.
final class MathEditorPalette {
  /// Creates a palette from explicit colour values.
  const MathEditorPalette({
    required this.surface,
    required this.surfaceContainer,
    required this.surfaceContainerHighest,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.primary,
    required this.outline,
    required this.surfaceContainerLowest,
    required this.surfaceContainerHigh,
    required this.surfaceDim,
    required this.surfaceBright,
    required this.onPrimary,
    required this.outlineVariant,
    required this.secondaryContainer,
    required this.inverseSurface,
    required this.onInverseSurface,
  });

  /// Reads a palette from the [Theme] surrounding [context].
  factory MathEditorPalette.of(BuildContext context) =>
      MathEditorPalette.fromColorScheme(Theme.of(context).colorScheme);

  /// Derives a palette from an explicit [ColorScheme].
  ///
  /// This is the single mapping from M3 roles to palette members; [of]
  /// delegates to it so a context-free caller (a test, or a theme resolver)
  /// gets exactly the same colours.
  factory MathEditorPalette.fromColorScheme(ColorScheme colors) {
    return MathEditorPalette(
      surface: colors.surface,
      surfaceContainer: colors.surfaceContainer,
      surfaceContainerHighest: colors.surfaceContainerHighest,
      onSurface: colors.onSurface,
      onSurfaceVariant: colors.onSurfaceVariant,
      primary: colors.primary,
      outline: colors.outline,
      surfaceContainerLowest: colors.surfaceContainerLowest,
      surfaceContainerHigh: colors.surfaceContainerHigh,
      surfaceDim: colors.surfaceDim,
      surfaceBright: colors.surfaceBright,
      onPrimary: colors.onPrimary,
      outlineVariant: colors.outlineVariant,
      secondaryContainer: colors.secondaryContainer,
      inverseSurface: colors.inverseSurface,
      onInverseSurface: colors.onInverseSurface,
    );
  }

  /// Surface used for floating panels such as the alternates popup and the
  /// command popover.
  final Color surface;

  /// Low-emphasis surface used as the virtual-key background.
  final Color surfaceContainer;

  /// Slightly stronger surface used as the keyboard tab-bar background.
  final Color surfaceContainerHighest;

  /// Foreground colour for keycaps, popover text and other primary content.
  final Color onSurface;

  /// Foreground colour for de-emphasised content such as inactive tab labels.
  final Color onSurfaceVariant;

  /// Accent colour for the active tab and the selection handles.
  final Color primary;

  /// Divider and outline colour for keys and floating panels.
  final Color outline;

  /// The lowest surface tone (neutral fill in light, keyboard
  /// background and popup body in dark).
  final Color surfaceContainerLowest;

  /// A high surface tone: the neutral key fill in dark schemes.
  final Color surfaceContainerHigh;

  /// The function-key fill in light schemes.
  final Color surfaceDim;

  /// The function-key fill in dark schemes.
  final Color surfaceBright;

  /// Glyph colour on a `primary` fill.
  final Color onPrimary;

  /// Colour of the 1 dp top edge and header divider.
  final Color outlineVariant;

  /// Highlighted-cell fill in the alternates popup.
  final Color secondaryContainer;

  /// Strong, surface-family fill for the selected alternates cell.
  final Color inverseSurface;

  /// Glyph colour on [inverseSurface].
  final Color onInverseSurface;
}
