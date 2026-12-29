/// The redesigned key-face label.
///
/// A single internal widget implements the one visual system shared by plain
/// glyphs, function names, short words, Material icons, KaTeX structures and
/// optional captions. It is deliberately kept out of the public barrel: only
/// the translator builds it, through a `KeyLabelBuilder`.
///
/// The whole face is wrapped in `FittedBox(BoxFit.scaleDown)` so a long
/// function name, an icon at 2x or a wide KaTeX keycap SCALES to fit the key
/// instead of being clipped by it.
library;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme;

import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;

import 'math_key_config.dart'
    show
        FutureMathKeyFace,
        IconFace,
        LatexFace,
        MathKeyConfig,
        MathKeyFace,
        TextFace;
import 'math_key_role_styles.dart' show MathKeyRoleStyles;
import 'math_keyboard_metrics.dart' show FontWeightValue, MathKeyboardMetrics;
import 'math_keycap.dart' show MathKeycap;
import 'math_keyboard_theme_data.dart'
    show MathKeyboardCaptionsMode, MathKeyboardThemeData;

/// A key must be at least this wide (in laid-out dp) to show its caption. Below it the caption is dropped so a 360 dp phone does not
/// show cramped Greek names.
const double _captionMinWidth = 48;

/// [MathKeyConfig.hint] sentinel asking for an in-label "more" affordance.
///
/// A preset key sets its `hint` to this value when its long-press alternates
/// must be discoverable but the engine's top-right corner badge would sit on
/// the glyph ink (the Σ/Π/√ faces fill their keycaps): [MathKeyLabel] then
/// draws a small dots row under the glyph instead, and the keymap translator
/// suppresses the engine badge for it. The dots are siblings of the glyph in
/// the label column, so they can never overlap its ink at any key size or
/// text scale — the surrounding `FittedBox` scales glyph and dots together.
/// The sentinel text itself is never drawn.
const String mathKeyMoreHint = '…';

/// The face formulas draw variables in, bundled by `flutter_math_editor`.
const String _variableFont = 'KaTeX_Math-Italic';

/// Moves the label of the key in [child] down, clear of a control above it.
class KeyLabelShift extends InheritedWidget {
  /// Moves the label by [offset].
  const KeyLabelShift({super.key, required this.offset, required super.child});

  /// How far the label moves.
  final double offset;

  /// How far a label at [context] moves.
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KeyLabelShift>()?.offset ?? 0;

  @override
  bool updateShouldNotify(KeyLabelShift oldWidget) =>
      oldWidget.offset != offset;
}

/// Renders a [MathKeyConfig]'s face from the typography table.
///
/// [TextFace] draws themed text, [LatexFace] delegates to [MathKeycap] and
/// [IconFace] draws a Material icon, taking its `activeIcon` when a modifier is
/// latched. Sized text uses [MathKeyboardMetrics] and is multiplied by the
/// engine's `scaleFactor` **only**: `Text` applies the ambient text scaler
/// itself. The KaTeX branch delegates to [MathKeycap], which multiplies the
/// text scale once.
class MathKeyLabel extends StatelessWidget {
  /// Creates a label for [config].
  ///
  /// [color] is the role's glyph colour supplied by the engine's
  /// `KeyLabelInfo`; [scaleFactor] is the engine width scale `sf`. When
  /// [isUpperCase] is true the label of [shifted] is shown instead (falling
  /// back to [config] when no shifted configuration was supplied).
  const MathKeyLabel({
    super.key,
    required this.config,
    required this.color,
    required this.scaleFactor,
    this.shifted,
    this.isUpperCase = false,
  });

  /// The unshifted key configuration.
  final MathKeyConfig config;

  /// Glyph colour from the resolved key role.
  final Color color;

  /// Engine width scale (`sf`), the only multiplier for sized text and icons.
  final double scaleFactor;

  /// Configuration whose label is used while Shift is latched.
  final MathKeyConfig? shifted;

  /// Whether uppercase mode (Shift or Caps Lock) is active.
  final bool isUpperCase;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final resolved = isUpperCase ? (shifted ?? config) : config;
      final caption = resolved.caption;
      // Decide BEFORE the FittedBox: it lays its child out with unbounded
      // constraints, so an inner LayoutBuilder would always see infinite
      // width and show captions even on a 360 dp phone.
      final mode = MathKeyboardThemeData.of(context).captions;
      final hasRoom = switch (mode) {
        MathKeyboardCaptionsMode.never => false,
        MathKeyboardCaptionsMode.always => constraints.maxWidth >= 24,
        _ => constraints.maxWidth >= _captionMinWidth,
      };
      final showCaption = caption != null && caption.isNotEmpty && hasRoom;
      // The in-label "more" dots (see [mathKeyMoreHint]) appear only on the
      // unshifted config: under Shift the alternate itself is the face.
      final showMoreHint =
          resolved.alternates.isNotEmpty && resolved.hint == mathKeyMoreHint;
      final styles = (showCaption || showMoreHint)
          ? MathKeyRoleStyles.resolve(
              palette: MathEditorPalette.of(context),
              brightness: Theme.of(context).brightness,
              overrides: MathKeyboardThemeData.of(context),
              scaleFactor: scaleFactor,
              highContrast: MediaQuery.highContrastOf(context),
            )
          : null;
      final captionColor = showCaption
          ? styles!.captionFor(resolved.role)
          : color;
      final label = FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            _glyph(context, resolved, hasCaption: showCaption),
            if (showCaption)
              ExcludeSemantics(
                child: Text(
                  caption,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    color: captionColor,
                    fontSize: MathKeyboardMetrics.textFontSize(
                      MathKeyboardMetrics.captionSize,
                      sf: scaleFactor,
                    ),
                    fontWeight: _fontWeight(
                      MathKeyboardMetrics.shortWordWeight,
                    ),
                  ),
                ),
              ),
            if (showMoreHint) _moreHintDots(context, styles!.hintColor),
          ],
        ),
      );
      final shift = KeyLabelShift.of(context);
      return shift == 0
          ? label
          : Transform.translate(offset: Offset(0, shift), child: label);
    },
  );

  /// The dots row advertising long-press alternates (see [mathKeyMoreHint]).
  ///
  /// Sizes multiply by the ambient text scale once, like the KaTeX glyphs, so
  /// the surrounding `FittedBox` keeps glyph/dots proportions at every scale.
  /// The vertical padding keeps the dots' ink inside the key even when the
  /// column fills the key height.
  Widget _moreHintDots(BuildContext context, Color hintColor) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final dot = 3.0 * scaleFactor * textScale;
    final gap = 2.0 * scaleFactor * textScale;
    final pad = 2.0 * scaleFactor * textScale;
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: pad),
        child: Row(
          key: const ValueKey<String>('math-key-more-hint'),
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < 3; i++) ...<Widget>[
              if (i > 0) SizedBox(width: gap),
              Container(
                width: dot,
                height: dot,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: hintColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Builds the glyph, dropping 22 -> 20 only when a caption is actually
  /// drawn. The icon branch is unaffected by the caption.
  Widget _glyph(
    BuildContext context,
    MathKeyConfig resolved, {
    required bool hasCaption,
  }) {
    final MathKeyFace face = resolved.face;
    switch (face) {
      case IconFace(:final icon, :final activeIcon):
        return Icon(
          isUpperCase && activeIcon != null ? activeIcon : icon,
          color: color,
          size: MathKeyboardMetrics.textFontSize(
            MathKeyboardMetrics.iconSize,
            sf: scaleFactor,
          ),
          applyTextScaling: true,
          // Math reads left to right in every app, so arrows, Backspace and
          // Enter must not mirror under an ambient RTL direction.
          textDirection: TextDirection.ltr,
        );
      case TextFace(:final text, :final isItalic):
        final label = Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 1,
          style: TextStyle(
            fontFamily: isItalic ? _variableFont : null,
            package: isItalic ? 'flutter_math_editor' : null,
            color: color,
            fontSize: MathKeyboardMetrics.textFontSize(
              isItalic
                  ? MathKeyboardMetrics.variableGlyphSize
                  : _textSize(text, hasCaption: hasCaption),
              sf: scaleFactor,
            ),
            fontWeight: _fontWeight(_textWeight(text)),
          ),
        );
        // Italic tails, as on p and f, paint outside the box of the text.
        return isItalic
            ? Padding(
                padding: EdgeInsets.symmetric(
                  horizontal:
                      scaleFactor * MediaQuery.textScalerOf(context).scale(1),
                ),
                child: label,
              )
            : label;
      case LatexFace(:final latex):
        return MathKeycap(
          latex,
          color: color,
          scale: scaleFactor,
          baseSize: _keycapSize(latex, hasCaption: hasCaption),
        );
      case FutureMathKeyFace():
        return const SizedBox.shrink();
    }
  }

  /// Base unscaled font size for a KaTeX structure keycap.
  ///
  /// Calibrates keycap size per kind of keycap so the visual weight matches the
  /// neighbouring text keys, while keeping fit-to-key shrinking for narrow
  /// phones.
  static double _keycapSize(String latex, {required bool hasCaption}) {
    // Greek glyph keycaps use KaTeX only where Roboto lacks the required shape.
    // Match the neighbouring themed Greek text at 22 sp, or 20 sp with a
    // caption; KaTeX Regular supplies the same visual weight as Text w400.
    if (_isSingleGlyphKeycap(latex)) {
      return hasCaption
          ? MathKeyboardMetrics.captionGlyphSize
          : MathKeyboardMetrics.textGlyphSize;
    }
    if (_isGridMatrixKeycap(latex)) {
      return MathKeyboardMetrics.gridMatrixKeycapSize;
    }
    if (_isMatrixKeycap(latex)) {
      return MathKeyboardMetrics.matrixKeycapSize;
    }
    // `d/dx` is a stacked fraction: the function-name size makes it the
    // smallest face on f(x), the template size makes it the biggest, so it
    // takes the operator size in between.
    if (latex.startsWith(r'\frac{d}{d')) {
      return MathKeyboardMetrics.bigOperatorKeycapSize;
    }
    if (_isFunctionKeycap(latex)) {
      return MathKeyboardMetrics.functionKeycapSize;
    }
    if (_isBigOperatorKeycap(latex)) {
      return MathKeyboardMetrics.bigOperatorKeycapSize;
    }
    return MathKeyboardMetrics.keycapSize;
  }

  /// Single Greek/operator glyphs that must use KaTeX for the correct shape.
  static bool _isSingleGlyphKeycap(String latex) =>
      latex == r'\epsilon' ||
      latex == r'\varepsilon' ||
      latex == r'\phi' ||
      latex == r'\varphi' ||
      latex == r'\upsilon' ||
      latex == r'\nabla';

  /// Matrix and equation-system keycaps (pmatrix, bmatrix, cases, aligned).
  static bool _isMatrixKeycap(String latex) => latex.contains(r'\begin{');

  /// Plain grid matrices (`pmatrix`, `bmatrix`, `vmatrix`).
  static bool _isGridMatrixKeycap(String latex) =>
      RegExp(r'\\begin\{[pbvBV]matrix\}').hasMatch(latex);

  /// Function-like keycaps (`sin⁻¹`, `cos⁻¹`, `tan⁻¹`, `lim□`).
  static bool _isFunctionKeycap(String latex) =>
      latex.startsWith(r'\sin') ||
      latex.startsWith(r'\cos') ||
      latex.startsWith(r'\tan') ||
      latex.startsWith(r'\sec') ||
      latex.startsWith(r'\csc') ||
      latex.startsWith(r'\cot') ||
      latex.startsWith(r'\arc') ||
      latex.startsWith(r'\lim');

  /// Big operators (Σ, ∫, Π) and single-glyph operator keycaps with limit boxes.
  static bool _isBigOperatorKeycap(String latex) =>
      latex.contains(r'\sum') ||
      latex.contains(r'\int') ||
      latex.contains(r'\prod') ||
      latex.contains(r'\coprod');

  static double _textSize(String text, {required bool hasCaption}) {
    final double base;
    if (_isShortWord(text)) {
      base = MathKeyboardMetrics.shortWordSize;
    } else if (_isFunctionName(text)) {
      base = MathKeyboardMetrics.functionNameSize;
    } else {
      base = MathKeyboardMetrics.textGlyphSize;
    }
    if (hasCaption && base > MathKeyboardMetrics.captionGlyphSize) {
      return MathKeyboardMetrics.captionGlyphSize;
    }
    return base;
  }

  static FontWeightValue _textWeight(String text) => _isShortWord(text)
      ? MathKeyboardMetrics.shortWordWeight
      : MathKeyboardMetrics.textGlyphWeight;

  /// Short command words such as `−row` and `−col` use the 14/w500 step.
  /// A lone `-` is a glyph, not a word: the minus key is drawn at 22 sp.
  static bool _isShortWord(String text) =>
      text.length > 1 &&
      (text.contains(' ') || text.startsWith('−') || text.startsWith('-'));

  /// Any alphabetic label of two or more characters is a function name
  /// (`ln` joins `sin`, `log` and `exp` at 17 sp), and so is `123`, the name
  /// of a page.
  static bool _isFunctionName(String text) =>
      text == '123' ||
      text.length >= 2 && RegExp(r'^\p{L}+$', unicode: true).hasMatch(text);

  static FontWeight _fontWeight(FontWeightValue value) => switch (value) {
    FontWeightValue.w400 => FontWeight.w400,
    FontWeightValue.w500 => FontWeight.w500,
    FontWeightValue.w600 => FontWeight.w600,
    FontWeightValue.w700 => FontWeight.w700,
  };
}
