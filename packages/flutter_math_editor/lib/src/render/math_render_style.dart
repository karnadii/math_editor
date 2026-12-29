/// The subset of field styling that the renderer needs.
///
/// Defined in `src/render/` (rather than importing `MathFieldStyle` from
/// `src/widgets/`) so the render layer stays independent of widgets and
/// keyboard code. Widgets map their resolved
/// `MathFieldStyle` to one of these when they build a `RenderMathEditable`.
library;

import 'package:flutter/painting.dart';
import 'package:meta/meta.dart';

/// Immutable styling inputs for painting a `BoxNode` tree.
///
/// Dimensions reported by the box tree are in em; [fontSize] is the number of
/// logical pixels per em. The remaining fields control the placeholder visuals
/// drawn for empty slots, the caret and the selection
/// highlight.
@immutable
final class MathRenderStyle {
  /// Creates a render style.
  const MathRenderStyle({
    this.fontSize = 22,
    this.color = const Color(0xFF000000),
    this.placeholderColor = const Color(0x14000000),
    this.placeholderBorderColor = const Color(0xFF9E9E9E),
    this.placeholderBorderWidth = 1,
    this.cursorColor = const Color(0xFF1565C0),
    this.cursorWidth = 2.0,
    this.selectionColor = const Color(0x66335999),
    this.errorColor = const Color(0xFFB3261E),
  });

  /// Logical pixels per em. Must be positive in practice.
  final double fontSize;

  /// Base glyph color used where no enclosing span sets a color.
  final Color color;

  /// Fill color of an empty-slot placeholder.
  final Color placeholderColor;

  /// Outline color of an empty-slot placeholder.
  final Color placeholderBorderColor;

  /// Outline width, in logical pixels, of an empty-slot placeholder.
  final double placeholderBorderWidth;

  /// Color of the blinking caret.
  final Color cursorColor;

  /// Width, in logical pixels, of the blinking caret.
  final double cursorWidth;

  /// Translucent fill used to paint the active selection highlight.
  final Color selectionColor;

  /// Highlight and underline colour for nodes the host marked as errors.
  final Color errorColor;

  /// Returns a copy with the given fields replaced.
  MathRenderStyle copyWith({
    double? fontSize,
    Color? color,
    Color? placeholderColor,
    Color? placeholderBorderColor,
    double? placeholderBorderWidth,
    Color? cursorColor,
    double? cursorWidth,
    Color? selectionColor,
    Color? errorColor,
  }) {
    return MathRenderStyle(
      fontSize: fontSize ?? this.fontSize,
      color: color ?? this.color,
      placeholderColor: placeholderColor ?? this.placeholderColor,
      placeholderBorderColor:
          placeholderBorderColor ?? this.placeholderBorderColor,
      placeholderBorderWidth:
          placeholderBorderWidth ?? this.placeholderBorderWidth,
      cursorColor: cursorColor ?? this.cursorColor,
      cursorWidth: cursorWidth ?? this.cursorWidth,
      selectionColor: selectionColor ?? this.selectionColor,
      errorColor: errorColor ?? this.errorColor,
    );
  }

  /// Whether [other] changes any dimension rather than only colours.
  ///
  /// Colour-only changes can repaint the existing paint plan; font size,
  /// caret width and placeholder stroke width affect painted geometry and
  /// therefore require a layout pass.
  @visibleForTesting
  bool sameGeometry(MathRenderStyle other) =>
      fontSize == other.fontSize &&
      cursorWidth == other.cursorWidth &&
      placeholderBorderWidth == other.placeholderBorderWidth;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathRenderStyle &&
          other.fontSize == fontSize &&
          other.color == color &&
          other.placeholderColor == placeholderColor &&
          other.placeholderBorderColor == placeholderBorderColor &&
          other.placeholderBorderWidth == placeholderBorderWidth &&
          other.cursorColor == cursorColor &&
          other.cursorWidth == cursorWidth &&
          other.selectionColor == selectionColor &&
          other.errorColor == errorColor;

  @override
  int get hashCode => Object.hash(
    fontSize,
    color,
    placeholderColor,
    placeholderBorderColor,
    placeholderBorderWidth,
    cursorColor,
    cursorWidth,
    selectionColor,
    errorColor,
  );
}
