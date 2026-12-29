/// Keycap glyph sizing per kind of keycap.
///
/// Verifies that KaTeX structure keycaps match the visual weight of
/// neighbouring text keys at 720 dp wide while preserving fit-to-key shrinking
/// and unclipped rendering on narrow screens and high text scales.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard;

import 'redesign_support.dart' show key, keyBox, pumpRedesign, resetSurface;
import 'support/ink_bounds.dart' show captureRegionInk, InkBox;
import 'support/test_fonts.dart' show loadKeyboardFonts;

Future<(InkBox, Rect)> _measureKeyInk(
  WidgetTester tester, {
  required GlobalKey boundaryKey,
  required String finderId,
}) async {
  final box = keyBox(key(finderId)).first;
  final rect = tester.getRect(box);
  final boundaryRect = tester.getRect(find.byKey(boundaryKey));
  final keyboardBackground =
      (tester
                  .widget<DecoratedBox>(
                    find.byKey(const ValueKey<String>('math-redesign-root')),
                  )
                  .decoration
              as BoxDecoration)
          .color!;
  final keyFill =
      (tester.widget<AnimatedContainer>(box).decoration! as BoxDecoration)
          .color!;
  final ink = await captureRegionInk(
    tester,
    boundaryKey: boundaryKey,
    localRect: rect.translate(-boundaryRect.left, -boundaryRect.top),
    fills: <Color>[keyFill, keyboardBackground],
    tolerance: 16,
    backgroundFloor: 200,
  );
  return (ink, rect);
}

double _inset(InkBox ink, Rect rect) => <double>[
  ink.left,
  ink.top,
  rect.width - ink.left - ink.width,
  rect.height - ink.top - ink.height,
].reduce((a, b) => a < b ? a : b);

void main() {
  setUpAll(loadKeyboardFonts);

  const keycapSampleIds = <String>[
    'fx.arcsin',
    'fx.sum',
    'fx.integral',
    'fx.product',
    'fx.pmatrix',
    'fx.bmatrix',
    'fx.cases',
    'fx.limit',
  ];

  testWidgets('keycap glyph sizing at 720 dp wide (requirements a, b, c)', (
    tester,
  ) async {
    resetSurface(tester);
    final boundaryKey = GlobalKey();
    await pumpRedesign(
      tester,
      size: const Size(720, 600),
      textScale: 1,
      brightness: Brightness.light,
      boundaryKey: boundaryKey,
    );

    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer('f(x)');
    await tester.pump();

    final (sinInk, _) = await _measureKeyInk(
      tester,
      boundaryKey: boundaryKey,
      finderId: 'fx.sin',
    );
    final (arcsinInk, _) = await _measureKeyInk(
      tester,
      boundaryKey: boundaryKey,
      finderId: 'fx.arcsin',
    );
    final (sumInk, _) = await _measureKeyInk(
      tester,
      boundaryKey: boundaryKey,
      finderId: 'fx.sum',
    );
    final (pmatrixInk, _) = await _measureKeyInk(
      tester,
      boundaryKey: boundaryKey,
      finderId: 'fx.pmatrix',
    );
    final (bmatrixInk, _) = await _measureKeyInk(
      tester,
      boundaryKey: boundaryKey,
      finderId: 'fx.bmatrix',
    );
    final (casesInk, _) = await _measureKeyInk(
      tester,
      boundaryKey: boundaryKey,
      finderId: 'fx.cases',
    );

    // (a) ink height of sin⁻¹ is at most 1.3x the ink height of plain sin.
    final ratio = arcsinInk.height / sinInk.height;
    check(
      ratio,
      because:
          'sin⁻¹ ink (${arcsinInk.height}) / sin ink (${sinInk.height}) <= 1.3',
    ).isLessOrEqual(1.3);

    // (b) big-operator keycap ink height is at most 26 dp for the glyph,
    // plus the ≤9 dp in-label dots row under it at this scale.
    check(
      sumInk.height,
      because:
          'big-operator Σ ink height (${sumInk.height}) <= 26 dp glyph '
          '+ dots row',
    ).isLessOrEqual(35.0);

    // (c) matrix keycap ink height is at most 26 dp (plus the dots row on
    // cases) and at least 14 dp.
    final matrixInks = <(String, InkBox)>[
      ('pmatrix', pmatrixInk),
      ('bmatrix', bmatrixInk),
      ('cases', casesInk),
    ];
    for (final (name, ink) in matrixInks) {
      check(
        ink.height,
        because: '$name ink height (${ink.height}) <= 26 dp + dots row',
      ).isLessOrEqual(name == 'cases' ? 35.0 : 26.0);
      check(
        ink.height,
        because: '$name ink height (${ink.height}) >= 14 dp',
      ).isGreaterOrEqual(14.0);
    }
  });

  testWidgets(
    'at 360 dp wide keycaps are not clipped and monotone vs 720 dp (req d)',
    (tester) async {
      resetSurface(tester);
      // Measure at 720 dp first.
      final boundary720 = GlobalKey();
      await pumpRedesign(
        tester,
        size: const Size(720, 600),
        textScale: 1,
        brightness: Brightness.light,
        boundaryKey: boundary720,
      );
      tester
          .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
          .controller
          .switchLayer('f(x)');
      await tester.pump();

      final heights720 = <String, double>{};
      for (final id in keycapSampleIds) {
        final (ink, _) = await _measureKeyInk(
          tester,
          boundaryKey: boundary720,
          finderId: id,
        );
        heights720[id] = ink.height;
      }

      // Measure at 360 dp.
      resetSurface(tester);
      final boundary360 = GlobalKey();
      await pumpRedesign(
        tester,
        size: const Size(360, 640),
        textScale: 1,
        brightness: Brightness.light,
        boundaryKey: boundary360,
      );
      tester
          .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
          .controller
          .switchLayer('f(x)');
      await tester.pump();

      for (final id in keycapSampleIds) {
        final (ink, rect) = await _measureKeyInk(
          tester,
          boundaryKey: boundary360,
          finderId: id,
        );
        final inset = _inset(ink, rect);
        check(
          inset,
          because: '$id ink at 360 dp is inside key (not clipped)',
        ).isGreaterOrEqual(-0.01);
        check(
          ink.height,
          because:
              '$id ink height at 360 dp (${ink.height}) <= '
              '720 dp (${heights720[id]}) (monotone)',
        ).isLessOrEqual(heights720[id]! + 0.5);
      }
    },
  );

  testWidgets(
    'at 2x text scale on 360x640 keycaps do not clip (requirement e)',
    (tester) async {
      resetSurface(tester);
      final boundaryKey = GlobalKey();
      await pumpRedesign(
        tester,
        size: const Size(360, 640),
        textScale: 2,
        brightness: Brightness.light,
        boundaryKey: boundaryKey,
      );
      tester
          .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
          .controller
          .switchLayer('f(x)');
      await tester.pump();

      for (final id in keycapSampleIds) {
        final (ink, rect) = await _measureKeyInk(
          tester,
          boundaryKey: boundaryKey,
          finderId: id,
        );
        final inset = _inset(ink, rect);
        check(
          inset,
          because: '$id at 2x text scale on 360x640 does not clip',
        ).isGreaterOrEqual(-0.5);
      }
    },
  );
}
