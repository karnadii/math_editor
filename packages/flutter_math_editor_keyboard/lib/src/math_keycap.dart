/// The KaTeX keycap widget shared by the shipped and virtual math keyboards.
///
/// Extracted from `math_keyboard.dart` so a layout translator can build key
/// labels without importing the keyboard widget.
///
/// Two sentinel CSS colours in a LaTeX string are replaced with the ambient
/// theme's `primary` and `onSurfaceVariant` before parsing. Only
/// redesigned structure keys use them; every existing caller passes a string
/// without the sentinels and therefore renders byte-for-byte as before.
library;

import 'package:flutter/widgets.dart';
import 'package:katex_layout/katex_layout.dart' show BoxNode, renderToBox;
import 'package:material_ui/material_ui.dart' show Theme;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathRenderStyle;
import 'package:flutter_math_editor/editor_internals.dart'
    show RenderMathEditable, MathEditorPalette;

import 'math_key_role_styles.dart' show MathKeyRoleStyles;
import 'math_keyboard_theme_data.dart' show MathKeyboardThemeData;

/// Sentinel for the filled, caret-target placeholder slot (`\blacksquare`).
const String mathKeycapCaretSlotColor = '#C0FFEE';

/// Sentinel for the outlined, non-caret placeholder slots (`\square`).
const String mathKeycapOtherSlotColor = '#0BADF0';

/// Renders a keycap's LaTeX with the bundled KaTeX painter.
///
/// Reuses the public [RenderMathEditable] (which owns its own KaTeX painter)
/// instead of adding a second painter. A malformed custom label falls back to
/// plain text so a bad layout can never crash the keyboard.
class MathKeycap extends StatelessWidget {
  /// Creates a keycap for [latex].
  ///
  /// A null [color] uses the palette's `onSurface` colour; [scale] multiplies
  /// the ambient text scale for the KaTeX font size. [baseSize] defaults to the
  /// shipped 20 px and is raised to 27 for structure
  /// keys; [MathKeycap] is the one label that multiplies by the text scale once
  /// because `RenderMathEditable` ignores the ambient `TextScaler`.
  const MathKeycap(
    this.latex, {
    super.key,
    this.color,
    this.scale = 1.0,
    this.baseSize,
  });

  /// The LaTeX drawn on the keycap.
  final String latex;

  /// Optional text colour; falls back to the palette's `onSurface`.
  final Color? color;

  /// Multiplier applied to the ambient text scale.
  final double scale;

  /// Unscaled KaTeX font size. Null keeps the shipped 20 px default.
  final double? baseSize;

  @override
  Widget build(BuildContext context) {
    final palette = MathEditorPalette.of(context);
    final effectiveColor = color ?? palette.onSurface;
    final resolvedLatex = _resolvePlaceholders(context, palette);
    final BoxNode box;
    try {
      box = renderToBox(resolvedLatex);
    } on Object {
      // A malformed custom label must never expose internal sentinel colour
      // codes. The filled/outlined box glyphs preserve the slot meaning in the
      // plain-text fallback without leaking theme-resolution details.
      final fallback = latex
          .replaceAll(mathKeycapCaretSlotColor, '■')
          .replaceAll(mathKeycapOtherSlotColor, '□');
      return Text(
        fallback,
        style: TextStyle(fontSize: 16, color: effectiveColor),
      );
    }
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: RenderMathEditable(
        root: box,
        style: MathRenderStyle(
          fontSize: (baseSize ?? 20) * textScale * scale,
          color: effectiveColor,
        ),
      ),
    );
  }

  /// Replaces the two placeholder sentinels with theme colours.
  ///
  /// KaTeX parses `\textcolor{#RRGGBB}{...}` and `RenderMathEditable` honours
  /// the resulting `SpanNode.color`, so the filled and outlined boxes stay a
  /// single `RenderMathEditable` per keycap. A string without the sentinels is
  /// returned unchanged, keeping legacy rendering identical.
  String _resolvePlaceholders(BuildContext context, MathEditorPalette palette) {
    if (!latex.contains(mathKeycapCaretSlotColor) &&
        !latex.contains(mathKeycapOtherSlotColor)) {
      return latex;
    }
    final styles = MathKeyRoleStyles.resolve(
      palette: palette,
      brightness: Theme.of(context).brightness,
      overrides: MathKeyboardThemeData.of(context),
    );
    return latex
        .replaceAll(
          mathKeycapCaretSlotColor,
          _hex(styles.caretTargetPlaceholder),
        )
        .replaceAll(mathKeycapOtherSlotColor, _hex(styles.otherPlaceholder));
  }

  static String _hex(Color color) =>
      '#${_pair(color.r)}${_pair(color.g)}${_pair(color.b)}';

  static String _pair(double channel) {
    final int value = (channel * 255).round().clamp(0, 255).toInt();
    return value.toRadixString(16).padLeft(2, '0');
  }
}
