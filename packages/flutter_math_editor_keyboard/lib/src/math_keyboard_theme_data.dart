/// Public theme extension for the math keyboard.
///
/// The extension carries only colour overrides per key role, the key-area
/// [maxWidth] and the [captions] mode. Metrics are deliberately **not**
/// exposed, so an application cannot weaken the accessibility guarantees in
/// `MathKeyboardMetrics`. [captions] is read by
/// `MathKeyLabel`; `auto` shows a caption only on keys at least 48 dp wide,
/// `always` shows it whenever at least 24 dp of width is available, and
/// `never` hides every caption.
library;

import 'package:flutter/widgets.dart' show BuildContext, Color, immutable;
import 'package:material_ui/material_ui.dart' show Theme, ThemeExtension;

import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;

/// When per-key captions are shown (by default only when the key is at
/// least 48 dp wide: on tablets and desktop, not on a 360 dp phone).
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathKeyboardCaptionsMode {
  const MathKeyboardCaptionsMode._(this.name);

  /// Show captions only on keys that are at least 48 dp wide.
  static const MathKeyboardCaptionsMode auto = MathKeyboardCaptionsMode._(
    'auto',
  );

  /// Show captions on every key that declares one, regardless of width.
  static const MathKeyboardCaptionsMode always = MathKeyboardCaptionsMode._(
    'always',
  );

  /// Never show captions.
  static const MathKeyboardCaptionsMode never = MathKeyboardCaptionsMode._(
    'never',
  );

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathKeyboardCaptionsMode.$name';
}

/// Colour overrides and presentation options for `MathKeyboard`.
///
/// Register an instance through `ThemeData.extensions` and read it back with
/// [MathKeyboardThemeData.of]. Every colour is nullable: `null` means "derive
/// the role from the ambient `ColorScheme`".
final class MathKeyboardThemeData
    extends ThemeExtension<MathKeyboardThemeData> {
  /// Creates a theme extension.
  ///
  /// [maxWidth] defaults to the 720 dp cap and [captions]
  /// defaults to [MathKeyboardCaptionsMode.auto]. All role colours default to
  /// `null`, i.e. scheme-derived.
  const MathKeyboardThemeData({
    this.neutralFill,
    this.neutralGlyph,
    this.digitFill,
    this.digitGlyph,
    this.functionFill,
    this.functionGlyph,
    this.primaryFill,
    this.primaryGlyph,
    this.maxWidth = MathKeyboardMetrics.maxWidth,
    this.captions = MathKeyboardCaptionsMode.auto,
  });

  /// Fill override for neutral keys (letters, operators, templates).
  final Color? neutralFill;

  /// Glyph override for neutral keys.
  final Color? neutralGlyph;

  /// Fill override for the number pad.
  ///
  /// Null tints the neutral fill with the scheme's `primary`. Pass the colour
  /// of [neutralFill] for digits that look like every other key.
  final Color? digitFill;

  /// Glyph override for the number pad; null uses [neutralGlyph].
  final Color? digitGlyph;

  /// Fill override for function keys (Shift, ⌫, arrows, Tab, grid actions).
  final Color? functionFill;

  /// Glyph override for function keys.
  final Color? functionGlyph;

  /// Fill override for primary keys (↵ and latched Shift).
  final Color? primaryFill;

  /// Glyph override for primary keys.
  final Color? primaryGlyph;

  /// Maximum width of the key area; the background stays full-bleed.
  final double maxWidth;

  /// Whether per-key captions are shown.
  final MathKeyboardCaptionsMode captions;

  /// Returns the extension registered for [context], or the defaults.
  ///
  /// Falling back to a `const` default means a host that never registers the
  /// extension still gets the specified 720 dp cap and `auto` captions.
  static MathKeyboardThemeData of(BuildContext context) =>
      Theme.of(context).extension<MathKeyboardThemeData>() ??
      const MathKeyboardThemeData();

  @override
  MathKeyboardThemeData copyWith({
    Color? neutralFill,
    Color? neutralGlyph,
    Color? digitFill,
    Color? digitGlyph,
    Color? functionFill,
    Color? functionGlyph,
    Color? primaryFill,
    Color? primaryGlyph,
    double? maxWidth,
    MathKeyboardCaptionsMode? captions,
  }) {
    return MathKeyboardThemeData(
      neutralFill: neutralFill ?? this.neutralFill,
      neutralGlyph: neutralGlyph ?? this.neutralGlyph,
      digitFill: digitFill ?? this.digitFill,
      digitGlyph: digitGlyph ?? this.digitGlyph,
      functionFill: functionFill ?? this.functionFill,
      functionGlyph: functionGlyph ?? this.functionGlyph,
      primaryFill: primaryFill ?? this.primaryFill,
      primaryGlyph: primaryGlyph ?? this.primaryGlyph,
      maxWidth: maxWidth ?? this.maxWidth,
      captions: captions ?? this.captions,
    );
  }

  @override
  MathKeyboardThemeData lerp(covariant MathKeyboardThemeData? other, double t) {
    if (t == 0 || other == null || identical(this, other)) return this;
    if (t == 1) return other;
    return MathKeyboardThemeData(
      neutralFill: Color.lerp(neutralFill, other.neutralFill, t),
      neutralGlyph: Color.lerp(neutralGlyph, other.neutralGlyph, t),
      digitFill: Color.lerp(digitFill, other.digitFill, t),
      digitGlyph: Color.lerp(digitGlyph, other.digitGlyph, t),
      functionFill: Color.lerp(functionFill, other.functionFill, t),
      functionGlyph: Color.lerp(functionGlyph, other.functionGlyph, t),
      primaryFill: Color.lerp(primaryFill, other.primaryFill, t),
      primaryGlyph: Color.lerp(primaryGlyph, other.primaryGlyph, t),
      maxWidth: maxWidth + (other.maxWidth - maxWidth) * t,
      captions: t < 0.5 ? captions : other.captions,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathKeyboardThemeData &&
          other.neutralFill == neutralFill &&
          other.neutralGlyph == neutralGlyph &&
          other.digitFill == digitFill &&
          other.digitGlyph == digitGlyph &&
          other.functionFill == functionFill &&
          other.functionGlyph == functionGlyph &&
          other.primaryFill == primaryFill &&
          other.primaryGlyph == primaryGlyph &&
          other.maxWidth == maxWidth &&
          other.captions == captions;

  @override
  int get hashCode => Object.hash(
    neutralFill,
    neutralGlyph,
    digitFill,
    digitGlyph,
    functionFill,
    functionGlyph,
    primaryFill,
    primaryGlyph,
    maxWidth,
    captions,
  );
}
