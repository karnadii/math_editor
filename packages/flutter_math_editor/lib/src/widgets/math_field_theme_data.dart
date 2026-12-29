/// Public theme extension for the math field.
///
/// The extension carries the same nullable fields as `MathFieldStyle`, so a
/// host can set a default style once through `ThemeData.extensions` instead of
/// passing `style:` to every field. Metrics are still resolved and scaled like
/// a widget style, and a widget style always wins over the extension.
library;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/widgets.dart'
    show BuildContext, Color, EdgeInsetsGeometry;
import 'package:material_ui/material_ui.dart' show Theme, ThemeExtension;

/// Default `MathFieldStyle` values for a `ThemeData`.
///
/// Register an instance through `ThemeData.extensions`:
///
/// ```dart
/// MaterialApp(
///   theme: ThemeData(
///     extensions: const <ThemeExtension<dynamic>>[
///       MathFieldThemeData(fontSize: 28, color: Color(0xFF112233)),
///     ],
///   ),
/// );
/// ```
///
/// Every field is nullable: `null` falls through to the field's own
/// `MathFieldStyle` and then to the ambient `Theme`. `MathFieldStyle.resolve`
/// applies that order field by field, so a field widget may override one
/// property (for example the caret colour) and still inherit the rest.
@immutable
final class MathFieldThemeData extends ThemeExtension<MathFieldThemeData> {
  /// Creates a theme extension; every omitted field stays theme-derived.
  const MathFieldThemeData({
    this.fontSize,
    this.color,
    this.cursorColor,
    this.cursorWidth,
    this.selectionColor,
    this.placeholderColor,
    this.placeholderBorderColor,
    this.errorColor,
    this.contentPadding,
  });

  /// Default logical pixels per em; scaled by the ambient text scaler.
  final double? fontSize;

  /// Default base glyph colour.
  final Color? color;

  /// Default caret colour.
  final Color? cursorColor;

  /// Default caret width in logical pixels; scaled by the text scaler.
  final double? cursorWidth;

  /// Default selection highlight fill.
  final Color? selectionColor;

  /// Default empty-slot placeholder fill.
  final Color? placeholderColor;

  /// Default empty-slot placeholder outline.
  final Color? placeholderBorderColor;

  /// Default highlight and underline for host-marked error nodes.
  final Color? errorColor;

  /// Default padding around the formula; scaled by the text scaler.
  final EdgeInsetsGeometry? contentPadding;

  /// Returns the extension registered for [context], or the defaults.
  ///
  /// An unregistered extension is all-null, so every field falls through to
  /// the ambient `Theme` exactly as before the extension existed.
  static MathFieldThemeData of(BuildContext context) =>
      Theme.of(context).extension<MathFieldThemeData>() ??
      const MathFieldThemeData();

  @override
  MathFieldThemeData copyWith({
    double? fontSize,
    Color? color,
    Color? cursorColor,
    double? cursorWidth,
    Color? selectionColor,
    Color? placeholderColor,
    Color? placeholderBorderColor,
    Color? errorColor,
    EdgeInsetsGeometry? contentPadding,
  }) {
    return MathFieldThemeData(
      fontSize: fontSize ?? this.fontSize,
      color: color ?? this.color,
      cursorColor: cursorColor ?? this.cursorColor,
      cursorWidth: cursorWidth ?? this.cursorWidth,
      selectionColor: selectionColor ?? this.selectionColor,
      placeholderColor: placeholderColor ?? this.placeholderColor,
      placeholderBorderColor:
          placeholderBorderColor ?? this.placeholderBorderColor,
      errorColor: errorColor ?? this.errorColor,
      contentPadding: contentPadding ?? this.contentPadding,
    );
  }

  @override
  MathFieldThemeData lerp(covariant MathFieldThemeData? other, double t) {
    if (t == 0 || other == null || identical(this, other)) return this;
    if (t == 1) return other;
    return MathFieldThemeData(
      fontSize: _lerpDouble(fontSize, other.fontSize, t),
      color: Color.lerp(color, other.color, t),
      cursorColor: Color.lerp(cursorColor, other.cursorColor, t),
      cursorWidth: _lerpDouble(cursorWidth, other.cursorWidth, t),
      selectionColor: Color.lerp(selectionColor, other.selectionColor, t),
      placeholderColor: Color.lerp(placeholderColor, other.placeholderColor, t),
      placeholderBorderColor: Color.lerp(
        placeholderBorderColor,
        other.placeholderBorderColor,
        t,
      ),
      errorColor: Color.lerp(errorColor, other.errorColor, t),
      contentPadding: EdgeInsetsGeometry.lerp(
        contentPadding,
        other.contentPadding,
        t,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathFieldThemeData &&
          other.fontSize == fontSize &&
          other.color == color &&
          other.cursorColor == cursorColor &&
          other.cursorWidth == cursorWidth &&
          other.selectionColor == selectionColor &&
          other.placeholderColor == placeholderColor &&
          other.placeholderBorderColor == placeholderBorderColor &&
          other.errorColor == errorColor &&
          other.contentPadding == contentPadding;

  @override
  int get hashCode => Object.hash(
    fontSize,
    color,
    cursorColor,
    cursorWidth,
    selectionColor,
    placeholderColor,
    placeholderBorderColor,
    errorColor,
    contentPadding,
  );
}

/// Interpolates nullable doubles, treating a missing endpoint as zero.
double? _lerpDouble(double? a, double? b, double t) {
  if (a == null && b == null) return null;
  final from = a ?? 0;
  final to = b ?? 0;
  return from + (to - from) * t;
}
