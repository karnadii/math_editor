/// The single source of truth for every size of the keyboard, also in
/// short viewports.
///
/// This library is deliberately pure Dart: no widgets, no `BuildContext`, no
/// engine types. Every rule is a named constant or a total pure function so a
/// test can pin the numbers without mounting a keyboard. Metrics are
/// **not** exposed through `MathKeyboardThemeData`, so callers cannot weaken
/// the accessibility guarantees these functions encode.
library;

import 'dart:math' as math;

/// Pure numeric tokens and functions from the visual system.
///
/// `t` is the text scale, `g` the growth of the keys and `sf` the width scale.
final class MathKeyboardMetrics {
  const MathKeyboardMetrics._();

  // ---------------------------------------------------------------------------
  // Metrics (all in dp).
  // ---------------------------------------------------------------------------

  /// Row pitch (`keyHeight`): 50. 50·g·sf. At 2x text: 75.
  static const double baseRowPitch = 50;

  /// Compact row pitch for short/landscape windows. With the unchanged 6 dp
  /// gap this leaves a 40 dp visible key, the minimum.
  static const double compactBaseRowPitch = 46;

  /// Visible key height: **44**. pitch − gap. At 2x: **69**, which is ≥ 40.
  static const double baseVisibleKeyHeight = 44;

  /// Key gap (`keySpacing`): 6. 6·sf. The engine pads each key by
  /// `keySpacing/2`.
  static const double baseKeyGap = 6;

  /// Edge padding: 9 left/right, 3 top/bottom. Engine row padding plus
  /// `MediaQuery.padding.left/right`.
  static const double edgePaddingLeftRight = 9;

  /// See [edgePaddingLeftRight] — the vertical component of the edge padding.
  static const double edgePaddingTopBottom = 3;

  /// Tighter vertical edge padding in the compact profile.
  static const double compactEdgePaddingTopBottom = 2;

  /// Cluster gap: 0.3 flex. `MathKeyConfig.gap(flex: 0.3)`.
  static const double clusterGapFlex = 0.3;

  /// Radius: 8. Engine scales it by sf. Popup radius 12.
  static const double baseRadius = 8;

  /// See [baseRadius] — the popup container radius is not scaled by `sf`.
  ///
  /// A very large radius makes the popup a stadium/pill
  /// (the engine clamps it to half the container height on rendering).
  static const double popupRadius = 999;

  /// Content inset (`keyPadding`): 4 all sides. The glyph box is at most
  /// 36 dp tall at 1x.
  static const double baseContentInset = 4;

  /// See [baseContentInset] — the maximum height of the glyph box at 1x.
  static const double glyphBoxMaxHeight = 36;

  /// Top edge and header divider: 1 dp `outlineVariant`.
  static const double headerDividerWidth = 1;

  /// Header height: 40. 40·g·sf.
  static const double baseHeaderHeight = 40;

  /// Natural height, 4 rows: **246**. 40 + 4·50 + 6. Fits the 256 dp cap
  /// of a 360×640 screen at 1x.
  static const int defaultRows = 4;

  /// The 1x natural height of [defaultRows] rows.
  static const double naturalHeightAt1 = 246;

  /// Key-area max width: 720. Background stays full-bleed. 1024×768
  /// desktop: sf 1.2, height 300.
  static const double maxWidth = 720;

  /// The divisor in the `keyAreaWidth/400` width-scale term.
  static const double keyAreaWidthUnit = 400;

  /// The width scale is `sf = clamp(min(keyAreaWidth/400,
  /// (cap - headerDividerWidth)/naturalHeightAt1), 1.0, 1.2)`.
  static const double minScale = 1.0;

  /// See [minScale] — the upper bound of the width-scale clamp.
  static const double maxScale = 1.2;

  /// Short/landscape windows do not spend their limited height on width scale.
  static const double compactMaxScale = 1.0;

  /// Compact windows may use up to 68% of their height when large text needs
  /// the scrolling grid; at 1x the natural 229 dp keyboard is usually smaller.
  static const double compactHeightCapFraction = 0.68;

  /// The keyboard may use at most `0.40·t` of the viewport height, never
  /// more than 0.50.
  static const double heightCapFraction = 0.40;

  /// See [heightCapFraction] — the absolute ceiling of the normal cap.
  static const double heightCapCeiling = 0.50;

  /// On short or landscape viewports (height under 480
  /// dp) the height cap is relaxed to the minimum that shows header + tail +
  /// one row.
  static const double shortViewportThreshold = 480;

  /// The relaxed minimum: 198 dp, about 55% of a 360 dp tall landscape screen.
  ///
  /// At 1x this is header (40) + pinned tail (2×50) + one row (50) + top and
  /// bottom edge padding (2×3) + the two 1 dp dividers (2) = 198.
  static const double shortViewportMinimumCap = 198;

  /// The pinned tail is the two rows containing ⌫ and ↵.
  static const int pinnedTailRows = 2;

  /// The text-scale growth is `g = 1 + 0.5·(clamp(t,1,2) − 1)`.
  static const double textGrowthFactor = 0.5;

  /// Compact windows grow rows more slowly so large text still leaves room
  /// for the header, pinned tail and at least one scrolling row.
  static const double compactTextGrowthFactor = 0.33;

  /// Lower end of the text-scale clamp in the `g` formula.
  static const double minTextScale = 1.0;

  /// Upper end of the text-scale clamp in the `g` formula.
  static const double maxTextScale = 2.0;

  /// Elevation: light 1.0, dark 0.
  static const double lightElevation = 1.0;

  /// See [lightElevation] — the dark-scheme elevation.
  static const double darkElevation = 0;

  /// Engine shadow: 12% black, blur 2.5, y 1. Not a glow.
  static const double elevationShadowAlpha = 0.12;

  /// See [elevationShadowAlpha] — the shadow blur.
  static const double elevationBlur = 2.5;

  /// See [elevationShadowAlpha] — the shadow's vertical offset.
  static const double elevationOffsetY = 1.0;

  // ---------------------------------------------------------------------------
  // Typography: one visual system.
  // ---------------------------------------------------------------------------

  /// Digit, operator, Latin letter, Greek, punctuation: `Text`. 22. w400.
  static const double textGlyphSize = 22;

  /// Variables in the math italic, whose lowercase letters are lower than
  /// Roboto's at the same size.
  static const double variableGlyphSize = 23.5;

  /// Function name (`sin`, `arcsin`, `log`): `Text`. 17. w400.
  static const double functionNameSize = 17;

  /// Short word (`−row`, `−col`): `Text`. 14. w500.
  static const double shortWordSize = 14;

  /// Caption under a glyph: `Text`. 10 (glyph drops to 20). w500.
  static const double captionSize = 10;

  /// See [captionSize] — the glyph grows when a caption is present.
  static const double captionGlyphSize = 20;

  /// Structure keycap: `MathKeycap`. **27**. KaTeX Regular.
  static const double keycapSize = 27;

  /// Base size for function-like keycaps (`sin⁻¹`, `cos⁻¹`, `tan⁻¹`, `lim□`),
  /// matching the plain function-name text size.
  static const double functionKeycapSize = 17;

  /// Base size for big operators (Σ, ∫, Π) and other single-glyph operator
  /// keycaps with limit boxes.
  static const double bigOperatorKeycapSize = 20;

  /// Base size for matrix and equation-system keycaps (paren, bracket and
  /// cases matrices, `aligned` equation system).
  static const double matrixKeycapSize = 8.5;

  /// Base size for plain grid matrices (paren and bracket matrices). Their
  /// brackets are shorter than the braces of `cases`, so they can be a little
  /// larger and keep the 2x2 boxes readable.
  static const double gridMatrixKeycapSize = 10.5;

  /// Icon: `Icon`. 22. —.
  static const double iconSize = 22;

  /// Hint badge: engine. 10, clamped 8 to 12. w700.
  static const double hintBadgeSize = 10;

  /// See [hintBadgeSize] — lower clamp.
  static const double hintBadgeMinSize = 8;

  /// See [hintBadgeSize] — upper clamp.
  static const double hintBadgeMaxSize = 12;

  /// Tab label: `Text`. 14. 500, selected 600.
  static const double tabLabelSize = 14;

  /// Weight for plain glyphs and function names (w400).
  static const FontWeightValue textGlyphWeight = FontWeightValue.w400;

  /// Weight for short words and captions (w500).
  static const FontWeightValue shortWordWeight = FontWeightValue.w500;

  /// Weight for hint badges (w700).
  static const FontWeightValue hintBadgeWeight = FontWeightValue.w700;

  /// Weight for an unselected tab label (500).
  static const FontWeightValue tabLabelWeight = FontWeightValue.w500;

  /// Weight for the selected tab label (600).
  static const FontWeightValue selectedTabLabelWeight = FontWeightValue.w600;

  /// Clamps `value` to the inclusive range `[min, max]` without Flutter.
  static double _clamp(double value, double min, double max) => value < min
      ? min
      : value > max
      ? max
      : value;

  /// The text-scale growth is `g = 1 + 0.5·(clamp(t,1,2) − 1)`.
  ///
  /// `t` is the ambient text scale. The result is 1 at `t <= 1` and 1.5 at
  /// `t >= 2`, so keys grow by at most 50% of the text scale. Compact windows use a 33% growth factor so large text still
  /// leaves a useful scrolling row visible.
  static double g(double textScale, {double? viewportHeight}) {
    final factor =
        viewportHeight != null && viewportHeight < shortViewportThreshold
        ? compactTextGrowthFactor
        : textGrowthFactor;
    return 1 + factor * (_clamp(textScale, minTextScale, maxTextScale) - 1);
  }

  /// Whether the available window should use the compact landscape profile.
  static bool isCompactViewport(double viewportHeight) =>
      viewportHeight < shortViewportThreshold;

  /// Minimum compact height that keeps the header, two pinned rows and one
  /// scrolling row fully visible at the current text scale.
  static double compactMinimumHeight(
    double viewportHeight, {
    double textScale = minTextScale,
    double sf = minScale,
  }) {
    return headerHeight(
          sf: sf,
          textScale: textScale,
          viewportHeight: viewportHeight,
        ) +
        (pinnedTailRows + 1) *
            rowPitch(
              sf: sf,
              textScale: textScale,
              viewportHeight: viewportHeight,
            ) +
        2 * edgePaddingVertical(sf: sf, viewportHeight: viewportHeight) +
        headerDividerWidth;
  }

  /// The viewport-height cap.
  ///
  /// Normal windows use `max(0.40·t (<= 0.50) · height, min(natural,
  /// 0.50 · height))` with the legacy 202·g floor. Compact windows use the
  /// smaller row/edge metrics and admit up to 68% of their height when needed,
  /// while always preferring the full natural height at 1x.
  static double heightCap(double viewportHeight, double textScale) {
    if (isCompactViewport(viewportHeight)) {
      final natural =
          naturalHeight(
            defaultRows,
            textScale: textScale,
            viewportHeight: viewportHeight,
          ) +
          headerDividerWidth;
      final minimum = compactMinimumHeight(
        viewportHeight,
        textScale: textScale,
      );
      final relaxed = math.max(
        minimum,
        math.min(natural, compactHeightCapFraction * viewportHeight),
      );
      // Meet the normal profile at the breakpoint instead of making the
      // keyboard shorter when a compact window crosses 480 dp.
      final normalFraction = _clamp(
        heightCapFraction * textScale,
        0,
        heightCapCeiling,
      );
      final normalNatural =
          naturalHeight(defaultRows, textScale: textScale) + headerDividerWidth;
      final normalAtBreakpoint = math.max(
        math.max(
          normalFraction * shortViewportThreshold,
          math.min(normalNatural, heightCapCeiling * shortViewportThreshold),
        ),
        shortViewportMinimumCap * g(textScale),
      );
      return math.min(viewportHeight, math.min(relaxed, normalAtBreakpoint));
    }
    final fraction = _clamp(heightCapFraction * textScale, 0, heightCapCeiling);
    final half = heightCapCeiling * viewportHeight;
    // The widget's natural height includes the 1 dp header divider.
    final natural =
        naturalHeight(defaultRows, textScale: textScale) + headerDividerWidth;
    var cap = math.max(fraction * viewportHeight, math.min(natural, half));
    cap = math.max(cap, shortViewportMinimumCap * g(textScale));
    return cap;
  }

  /// The height of the keyboard while its search is open.
  ///
  /// It keeps the keys' own height and adds the search box and about two rows
  /// of results, as far as the window leaves the formula in view.
  static double searchHeight({
    required double keyboardHeight,
    required double barHeight,
    required double viewportHeight,
  }) {
    final wanted = keyboardHeight + barHeight + 164;
    final most = isCompactViewport(viewportHeight)
        ? 0.78 * viewportHeight
        : 0.72 * viewportHeight;
    return math.max(keyboardHeight, math.min(wanted, most));
  }

  /// The height of the four rows of letters in the search.
  ///
  /// They are as high as the keys, unless one row of results needs the room.
  static double searchKeysHeight({
    required double searchHeight,
    required double barHeight,
    required double edge,
    required double rowPitch,
  }) {
    const oneRowOfResults = 96.0;
    final room =
        searchHeight -
        headerDividerWidth -
        2 * barHeight -
        2 * edge -
        oneRowOfResults;
    return math.min(defaultRows * rowPitch, math.max(defaultRows * 26.0, room));
  }

  /// Natural height, 4 rows: **250**. 44 + 4·50 + 6.
  ///
  /// The trailing term is the top and bottom edge padding (2·3 at 1x). `sf`
  /// is the width scale from [sf]; it is 1 for the height-cap interplay.
  static double naturalHeight(
    int rows, {
    double sf = minScale,
    double textScale = minTextScale,
    double? viewportHeight,
  }) {
    return headerHeight(
          sf: sf,
          textScale: textScale,
          viewportHeight: viewportHeight,
        ) +
        rows *
            rowPitch(
              sf: sf,
              textScale: textScale,
              viewportHeight: viewportHeight,
            ) +
        2 * edgePaddingVertical(sf: sf, viewportHeight: viewportHeight);
  }

  /// The width scale is `sf = clamp(min(keyAreaWidth/400,
  /// (cap - headerDividerWidth)/naturalHeightAt1), 1.0, 1.2)`.
  ///
  /// [keyAreaWidth] is the width of the key area, already bounded by
  /// [maxWidth] (the full-bleed background is not used here). [cap] is
  /// [heightCap] of [viewportHeight] and [textScale]; `naturalHeightAt1` is
  /// [naturalHeight] with `sf == 1` at the current text scale. The 1 dp
  /// [headerDividerWidth] is subtracted from [cap] because the widget builds
  /// `natural · sf + headerDividerWidth`. The result is clamped to
  /// [minScale]..[maxScale], or [minScale]..[compactMaxScale] in a compact
  /// window.
  static double sf({
    required double keyAreaWidth,
    required double viewportHeight,
    double textScale = minTextScale,
  }) {
    final width = _clamp(keyAreaWidth, 0, maxWidth);
    final cap = heightCap(viewportHeight, textScale);
    final natural = naturalHeight(
      defaultRows,
      textScale: textScale,
      viewportHeight: viewportHeight,
    );
    final upper = isCompactViewport(viewportHeight)
        ? compactMaxScale
        : maxScale;
    return _clamp(
      math.min(width / keyAreaWidthUnit, (cap - headerDividerWidth) / natural),
      minScale,
      upper,
    );
  }

  /// Row pitch (`keyHeight`): 50. 50·g·sf. At 2x text: 75.
  static double rowPitch({
    double sf = minScale,
    double textScale = minTextScale,
    double? viewportHeight,
  }) {
    final base = viewportHeight != null && isCompactViewport(viewportHeight)
        ? compactBaseRowPitch
        : baseRowPitch;
    return base * g(textScale, viewportHeight: viewportHeight) * sf;
  }

  /// Key gap (`keySpacing`): 6. 6·sf.
  static double keyGap({double sf = minScale}) => baseKeyGap * sf;

  /// Visible key height: **44**. pitch − gap. At 2x: **69**.
  static double visibleKeyHeight({
    double sf = minScale,
    double textScale = minTextScale,
    double? viewportHeight,
  }) =>
      rowPitch(sf: sf, textScale: textScale, viewportHeight: viewportHeight) -
      keyGap(sf: sf);

  /// Edge padding: 9 left/right, 3 top/bottom.
  static double edgePaddingHorizontal({double sf = minScale}) =>
      edgePaddingLeftRight * sf;

  /// Edge padding: 9 left/right, 3 top/bottom.
  static double edgePaddingVertical({
    double sf = minScale,
    double? viewportHeight,
  }) {
    final base = viewportHeight != null && isCompactViewport(viewportHeight)
        ? compactEdgePaddingTopBottom
        : edgePaddingTopBottom;
    return base * sf;
  }

  /// Horizontal edge padding; see [edgePaddingHorizontal].
  static double edgePadding({double sf = minScale}) =>
      edgePaddingHorizontal(sf: sf);

  /// Cluster gap: 0.3 flex. `MathKeyConfig.gap(flex: 0.3)`.
  static double clusterGap() => clusterGapFlex;

  /// Radius: 8. Engine scales it by sf. Popup radius 12.
  static double radius({double sf = minScale}) => baseRadius * sf;

  /// Content inset (`keyPadding`): 4 all sides.
  static double contentInset({double sf = minScale}) => baseContentInset * sf;

  /// Header height: 40. 40·g·sf.
  ///
  /// Compact windows use their slower text-growth factor.
  static double headerHeight({
    double sf = minScale,
    double textScale = minTextScale,
    double? viewportHeight,
  }) => baseHeaderHeight * g(textScale, viewportHeight: viewportHeight) * sf;

  // -- Text helpers --------------------------------------------------------------

  /// Text applies the ambient `TextScaler` itself, so code multiplies font
  /// sizes by **sf only**.
  static double textFontSize(double baseSize, {double sf = minScale}) =>
      baseSize * sf;

  /// `MathKeycap` is the one exception: `RenderMathEditable` ignores the
  /// scaler, so the keycap multiplies by the text scale once.
  static double keycapFontSize({
    double baseSize = keycapSize,
    double sf = minScale,
    double textScale = minTextScale,
  }) => baseSize * sf * textScale;

  /// Hint badge: engine. 10, clamped 8 to 12.
  static double hintFontSize(double size) =>
      _clamp(size, hintBadgeMinSize, hintBadgeMaxSize);
}

/// The numeric CSS-like font weights.
///
/// A plain enum keeps this library free of Flutter imports while still giving
/// the widgets a typed value they can map to `FontWeight`.
enum FontWeightValue {
  /// w400 — plain glyphs and function names.
  w400(400),

  /// w500 — short words, captions, unselected tab labels.
  w500(500),

  /// w600 — selected tab label.
  w600(600),

  /// w700 — hint badges.
  w700(700);

  const FontWeightValue(this.value);

  /// The numeric weight (400, 500, 600 or 700).
  final int value;
}
