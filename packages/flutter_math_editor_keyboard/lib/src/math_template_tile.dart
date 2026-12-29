/// The tile of one template or formula, shared by the keyboard's search, its
/// clipboard panel and the standalone template picker.
library;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show InkWell;

import 'math_key_role_styles.dart' show MathKeyRoleStyles;
import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_keycap.dart' show MathKeycap;

/// A tappable preview with its name.
class MathTemplateTile extends StatelessWidget {
  /// Creates a tile drawing [previewLatex].
  const MathTemplateTile({
    super.key,
    required this.previewLatex,
    required this.semanticLabel,
    required this.styles,
    required this.onTap,
    this.label,
    this.isHighlighted = false,
    this.canRequestFocus = false,
  });

  /// The height of a tile at normal text size.
  static const double height = 62;

  /// The least width of a tile that shows one template.
  static const double width = 92;

  /// Display-only LaTeX.
  final String previewLatex;

  /// The name under the preview; none when null.
  final String? label;

  /// What a screen reader says.
  final String semanticLabel;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// Whether Enter picks this tile.
  final bool isHighlighted;

  /// Whether Tab stops here. A tile of a picker over a field must not take the
  /// focus, so that closing the picker gives it back to the field.
  final bool canRequestFocus;

  /// Picks the tile.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(
      MathKeyboardMetrics.radius().clamp(6, 12).toDouble(),
    );
    final style = styles.neutral;
    return Semantics(
      button: true,
      selected: isHighlighted ? true : null,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        canRequestFocus: canRequestFocus,
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
          decoration: BoxDecoration(
            color: style.fill,
            borderRadius: radius,
            border: isHighlighted
                ? Border.all(
                    color: styles.focusRingColor,
                    width: styles.focusRingWidth,
                  )
                : styles.highContrastBorder
                ? Border.all(
                    color: styles.borderColor,
                    width: styles.borderWidth,
                  )
                : null,
          ),
          child: Column(
            children: <Widget>[
              Expanded(
                child: Center(
                  child: MathKeycap(
                    previewLatex,
                    color: style.glyph,
                    baseSize: 16,
                  ),
                ),
              ),
              if (label case final label?) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10, color: styles.captionColor),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
