/// Theme-aware styling for a `MathField`.
library;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show InputDecorationTheme, Theme;

import 'math_field_theme_data.dart' show MathFieldThemeData;

/// Visual configuration for a math field.
///
/// Every raw field is nullable. [resolve] fills the gaps from
/// `MathFieldThemeData` and then `Theme.of(context)` so a host can configure a
/// default style once through `ThemeData.extensions` while light and dark
/// themes still work without configuration; the resulting style has a concrete
/// value for every field.
@immutable
final class MathFieldStyle {
  /// Creates a style; any omitted field falls back to the theme on resolve.
  const MathFieldStyle({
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

  /// Logical pixels per em. Defaults to `textTheme.titleLarge` size (22),
  /// scaled by the ambient [MediaQueryData.textScaler] on resolve.
  final double? fontSize;

  /// Base glyph color. Defaults to `colorScheme.onSurface`.
  final Color? color;

  /// Caret color. Defaults to `colorScheme.primary`.
  final Color? cursorColor;

  /// Caret width in logical pixels. Defaults to 2, scaled by the ambient
  /// [MediaQueryData.textScaler] on resolve.
  final double? cursorWidth;

  /// Selection highlight fill. Defaults to primary at 25% opacity.
  final Color? selectionColor;

  /// Empty-slot placeholder fill. Defaults to onSurface at 8% opacity.
  final Color? placeholderColor;

  /// Empty-slot placeholder outline. Defaults to `colorScheme.outline`.
  final Color? placeholderBorderColor;

  /// Highlight and underline for host-marked error nodes.
  /// Defaults to `colorScheme.error`.
  final Color? errorColor;

  /// Padding around the formula. Defaults to the ambient
  /// `InputDecorationTheme.contentPadding`, then 12 horizontal and 14 vertical.
  /// Explicit values are scaled by the ambient text scaler on resolve too.
  /// Outlined fields with a floating label add the label's lower half as a
  /// top inset so the visible gaps around tall formulas stay balanced.
  final EdgeInsetsGeometry? contentPadding;

  /// Returns a fully populated style, filling null fields from [context].
  ///
  /// Precedence is field by field: this style, then the ambient
  /// [MathFieldThemeData], then `Theme.of(context)`. A field that sets only
  /// some properties therefore still inherits the rest from the extension and
  /// the theme.
  ///
  /// Every metric — font size, caret width and content padding — is scaled
  /// by the nearest [MediaQueryData.textScaler] (200% text scale on
  /// accessibility settings), matching how a `Text` widget scales its own font
  /// size. A missing [MediaQuery] leaves the metrics unchanged, so hostless use
  /// still resolves.
  MathFieldStyle resolve(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fieldTheme = MathFieldThemeData.of(context);
    final baseFontSize =
        fontSize ??
        fieldTheme.fontSize ??
        theme.textTheme.titleLarge?.fontSize ??
        22.0;
    final textScaler = MediaQuery.maybeTextScalerOf(context);
    double scaled(double value) => textScaler?.scale(value) ?? value;
    final themePadding = InputDecorationTheme.of(context).contentPadding;
    return MathFieldStyle(
      fontSize: scaled(baseFontSize),
      color: color ?? fieldTheme.color ?? colors.onSurface,
      cursorColor: cursorColor ?? fieldTheme.cursorColor ?? colors.primary,
      cursorWidth: scaled(cursorWidth ?? fieldTheme.cursorWidth ?? 2.0),
      selectionColor:
          selectionColor ??
          fieldTheme.selectionColor ??
          colors.primary.withValues(alpha: 0.25),
      placeholderColor:
          placeholderColor ??
          fieldTheme.placeholderColor ??
          colors.onSurface.withValues(alpha: 0.08),
      placeholderBorderColor:
          placeholderBorderColor ??
          fieldTheme.placeholderBorderColor ??
          colors.outline,
      errorColor: errorColor ?? fieldTheme.errorColor ?? colors.error,
      contentPadding: _scalePadding(
        contentPadding ??
            fieldTheme.contentPadding ??
            themePadding ??
            const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        scaled,
      ),
    );
  }

  /// Returns a copy with the given fields replaced.
  MathFieldStyle copyWith({
    double? fontSize,
    Color? color,
    Color? cursorColor,
    double? cursorWidth,
    Color? selectionColor,
    Color? placeholderColor,
    Color? placeholderBorderColor,
    Color? errorColor,
    EdgeInsetsGeometry? contentPadding,
  }) => MathFieldStyle(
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

  /// Returns this style overlaid by the non-null fields of [other].
  MathFieldStyle merge(MathFieldStyle? other) {
    if (other == null) return this;
    return MathFieldStyle(
      fontSize: other.fontSize ?? fontSize,
      color: other.color ?? color,
      cursorColor: other.cursorColor ?? cursorColor,
      cursorWidth: other.cursorWidth ?? cursorWidth,
      selectionColor: other.selectionColor ?? selectionColor,
      placeholderColor: other.placeholderColor ?? placeholderColor,
      placeholderBorderColor:
          other.placeholderBorderColor ?? placeholderBorderColor,
      errorColor: other.errorColor ?? errorColor,
      contentPadding: other.contentPadding ?? contentPadding,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathFieldStyle &&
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

/// Scales every edge of [padding] with [scale].
///
/// Both [EdgeInsets] and [EdgeInsetsDirectional] are supported because
/// [MathFieldStyle.contentPadding] accepts either geometry.
EdgeInsetsGeometry _scalePadding(
  EdgeInsetsGeometry padding,
  double Function(double) scale,
) {
  if (padding is EdgeInsets) {
    return EdgeInsets.only(
      left: scale(padding.left),
      top: scale(padding.top),
      right: scale(padding.right),
      bottom: scale(padding.bottom),
    );
  }
  if (padding is EdgeInsetsDirectional) {
    return EdgeInsetsDirectional.only(
      start: scale(padding.start),
      top: scale(padding.top),
      end: scale(padding.end),
      bottom: scale(padding.bottom),
    );
  }
  return padding;
}
