import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart'
    show FontWeightValue, MathKeyboardMetrics;
import 'package:flutter_test/flutter_test.dart';

void _close(double actual, double expected, [double delta = 1e-9]) =>
    check(actual).isCloseTo(expected, delta);

void main() {
  group('row pitch and visible key height', () {
    test('row pitch is 50 at 1x and 75 at 2x', () {
      _close(MathKeyboardMetrics.rowPitch(), 50);
      _close(MathKeyboardMetrics.rowPitch(textScale: 2), 75);
    });

    test('visible key height is 44 at 1x and 69 at 2x', () {
      _close(MathKeyboardMetrics.visibleKeyHeight(), 44);
      _close(MathKeyboardMetrics.visibleKeyHeight(textScale: 2), 69);
      // The 40 dp A11Y floor is met at 2x.
      check(MathKeyboardMetrics.visibleKeyHeight(textScale: 2))
          .isGreaterOrEqual(40);
    });

    test('the 6 dp gap scales with sf only', () {
      _close(MathKeyboardMetrics.keyGap(), 6);
      _close(MathKeyboardMetrics.keyGap(sf: 1.2), 7.2);
    });
  });

  group('natural height and height cap', () {
    test('4 rows plus the header are 246 at sf 1', () {
      _close(MathKeyboardMetrics.naturalHeight(4), 246);
      _close(MathKeyboardMetrics.naturalHeightAt1, 246);
    });

    test('246 fits the 256 dp cap of a 360x640 viewport at 1x', () {
      _close(MathKeyboardMetrics.heightCap(640, 1), 256);
      check(MathKeyboardMetrics.naturalHeight(4))
          .isLessOrEqual(MathKeyboardMetrics.heightCap(640, 1));
    });

    test('cap is 0.40*t clamped to 0.50 for normal viewports', () {
      _close(MathKeyboardMetrics.heightCap(640, 1), 256);
      _close(MathKeyboardMetrics.heightCap(640, 2), 320);
      // 0.40 * 1.5 = 0.60, clamped to 0.50.
      _close(MathKeyboardMetrics.heightCap(800, 1.5), 400);
    });

    test('compact viewports show the full keyboard at 1x', () {
      // 40 header + 4*46 rows + 2*2 edges + 1 divider.
      _close(MathKeyboardMetrics.heightCap(360, 1), 229);
      _close(MathKeyboardMetrics.naturalHeight(4, viewportHeight: 360), 228);
      // At 2x the 68% cap binds while still admitting header + tail + one row.
      _close(MathKeyboardMetrics.heightCap(360, 2), 244.8);
      check(MathKeyboardMetrics.heightCap(479, 1)).isGreaterOrEqual(229);
      // At the threshold the normal profile resumes.
      _close(MathKeyboardMetrics.heightCap(480, 1), 240);
    });

    test('compact metrics keep a 40 dp target and slower text growth', () {
      _close(MathKeyboardMetrics.g(2, viewportHeight: 360), 1.33);
      _close(
        MathKeyboardMetrics.rowPitch(textScale: 2, viewportHeight: 360),
        46 * 1.33,
      );
      _close(
        MathKeyboardMetrics.visibleKeyHeight(textScale: 2, viewportHeight: 360),
        46 * 1.33 - 6,
      );
      check(
        MathKeyboardMetrics.visibleKeyHeight(textScale: 2, viewportHeight: 360),
      ).isGreaterOrEqual(40);
      _close(
        MathKeyboardMetrics.sf(
          keyAreaWidth: 720,
          viewportHeight: 360,
          textScale: 1,
        ),
        1,
      );
    });
  });

  group('width scale sf', () {
    test('g grows by half of the text scale above 1 and clamps at 2', () {
      _close(MathKeyboardMetrics.g(1), 1);
      _close(MathKeyboardMetrics.g(1.5), 1.25);
      _close(MathKeyboardMetrics.g(2), 1.5);
      _close(MathKeyboardMetrics.g(0.5), 1);
      _close(MathKeyboardMetrics.g(3), 1.5);
    });

    test('sf clamps to 1.0..1.2', () {
      // Narrow area: the lower clamp wins.
      _close(
        MathKeyboardMetrics.sf(
          keyAreaWidth: 100,
          viewportHeight: 640,
          textScale: 1,
        ),
        1,
      );
      // Wide area and tall viewport: 720/400 = 1.8, upper clamp wins.
      _close(
        MathKeyboardMetrics.sf(
          keyAreaWidth: 1600,
          viewportHeight: 2000,
          textScale: 1,
        ),
        1.2,
      );
      // The key area is itself capped at 720 before the width term is taken.
      _close(
        MathKeyboardMetrics.sf(
          keyAreaWidth: 720,
          viewportHeight: 2000,
          textScale: 1,
        ),
        1.2,
      );
    });

    test('sf 1.2 on a 1024x768 desktop yields a 295.2 dp natural height', () {
      final scale = MathKeyboardMetrics.sf(
        keyAreaWidth: MathKeyboardMetrics.maxWidth,
        viewportHeight: 768,
        textScale: 1,
      );
      _close(scale, 1.2);
      _close(MathKeyboardMetrics.naturalHeight(4, sf: scale), 295.2);
    });

    test('on 360x640 at 2x the cap ratio cannot shrink keys below sf 1', () {
      _close(
        MathKeyboardMetrics.sf(
          keyAreaWidth: 360,
          viewportHeight: 640,
          textScale: 2,
        ),
        1,
      );
    });
  });

  group('other tokens', () {
    test('radius, inset, header and edge padding', () {
      _close(MathKeyboardMetrics.radius(), 8);
      _close(MathKeyboardMetrics.radius(sf: 1.2), 9.6);
      // A very large radius renders the popup as a stadium/pill.
      _close(MathKeyboardMetrics.popupRadius, 999);
      _close(MathKeyboardMetrics.contentInset(), 4);
      _close(MathKeyboardMetrics.headerHeight(), 40);
      _close(MathKeyboardMetrics.headerHeight(textScale: 2), 60);
      _close(MathKeyboardMetrics.edgePaddingHorizontal(), 9);
      _close(MathKeyboardMetrics.edgePaddingVertical(), 3);
      _close(MathKeyboardMetrics.edgePadding(), 9);
      _close(MathKeyboardMetrics.clusterGap(), 0.3);
      _close(MathKeyboardMetrics.maxWidth, 720);
    });

    test('glyph box stays at most 36 dp at 1x', () {
      _close(MathKeyboardMetrics.glyphBoxMaxHeight, 36);
    });
  });

  group('typography', () {
    test('sizes per label kind match the table', () {
      _close(MathKeyboardMetrics.textGlyphSize, 22);
      _close(MathKeyboardMetrics.functionNameSize, 17);
      _close(MathKeyboardMetrics.shortWordSize, 14);
      _close(MathKeyboardMetrics.captionSize, 10);
      _close(MathKeyboardMetrics.captionGlyphSize, 20);
      _close(MathKeyboardMetrics.keycapSize, 27);
      _close(MathKeyboardMetrics.functionKeycapSize, 17);
      _close(MathKeyboardMetrics.bigOperatorKeycapSize, 20);
      _close(MathKeyboardMetrics.matrixKeycapSize, 8.5);
      _close(MathKeyboardMetrics.gridMatrixKeycapSize, 10.5);
      _close(MathKeyboardMetrics.iconSize, 22);
      _close(MathKeyboardMetrics.hintBadgeSize, 10);
      _close(MathKeyboardMetrics.tabLabelSize, 14);
    });

    test('weights per label kind match the table', () {
      check(MathKeyboardMetrics.textGlyphWeight).equals(FontWeightValue.w400);
      check(MathKeyboardMetrics.shortWordWeight).equals(FontWeightValue.w500);
      check(MathKeyboardMetrics.hintBadgeWeight).equals(FontWeightValue.w700);
      check(MathKeyboardMetrics.tabLabelWeight).equals(FontWeightValue.w500);
      check(MathKeyboardMetrics.selectedTabLabelWeight)
          .equals(FontWeightValue.w600);
      check(MathKeyboardMetrics.textGlyphWeight.value).equals(400);
      check(MathKeyboardMetrics.selectedTabLabelWeight.value).equals(600);
    });

    test('Text scales by sf only; MathKeycap scales by text scale once', () {
      // Text applies the TextScaler itself, so code must only apply sf.
      _close(
        MathKeyboardMetrics.textFontSize(MathKeyboardMetrics.textGlyphSize),
        22,
      );
      _close(
        MathKeyboardMetrics.textFontSize(
          MathKeyboardMetrics.textGlyphSize,
          sf: 1.2,
        ),
        26.4,
      );
      // KaTeX ignores the scaler: sf * textScale, never sf * t * t.
      _close(MathKeyboardMetrics.keycapFontSize(), 27);
      _close(MathKeyboardMetrics.keycapFontSize(textScale: 2), 54);
      _close(MathKeyboardMetrics.keycapFontSize(sf: 1.2, textScale: 2), 64.8);
    });

    test('hint badge is clamped to 8..12', () {
      _close(MathKeyboardMetrics.hintFontSize(10), 10);
      _close(MathKeyboardMetrics.hintFontSize(4), 8);
      _close(MathKeyboardMetrics.hintFontSize(20), 12);
    });
  });
}
