/// Sanity: proves the per-test font loader really installed Roboto and
/// MaterialIcons, so the goldens and ink-bounds tests measure glyphs and not
/// Ahem's solid squares.
library;

import 'package:checks/checks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'support/ink_bounds.dart';
import 'support/test_fonts.dart';

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('Roboto 22 has a real paragraph extent, not Ahem 22x22', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('Hg', style: TextStyle(fontFamily: 'Roboto', fontSize: 22)),
              Text('Hg', style: TextStyle(fontFamily: 'Ahem', fontSize: 22)),
            ],
          ),
        ),
      ),
    );

    final paragraphs = tester.renderObjectList<RenderParagraph>(
      find.byType(RichText),
    );
    check(paragraphs, because: 'two measured paragraphs').length.equals(2);
    final roboto = paragraphs.first.size;
    final ahem = paragraphs.last.size;

    check(ahem.height, because: 'Ahem square height').isCloseTo(22, 0.5);
    check(ahem.width, because: 'Ahem is 1 em per glyph').isCloseTo(44, 0.5);
    check(
      (roboto.width - ahem.width).abs(),
      because:
          'Roboto ${roboto.width}x${roboto.height} vs '
          'Ahem ${ahem.width}x${ahem.height} width',
    ).isGreaterThan(4);
    check(
      (roboto.height - ahem.height).abs(),
      because:
          'Roboto ${roboto.width}x${roboto.height} vs '
          'Ahem ${ahem.width}x${ahem.height} height',
    ).isGreaterThan(1);
  });

  testWidgets('a Material icon paints shaped ink, not a solid box', (
    tester,
  ) async {
    const size = 22.0;
    final ink = await captureInk(
      tester,
      size: const Size(size, size),
      fill: const Color(0xFFFFFFFF),
      child: const Icon(
        Icons.backspace_outlined,
        size: size,
        color: Color(0xFF000000),
      ),
    );
    final boxPixels = size * size * 9;
    check(ink.isEmpty, because: 'icon ink exists').isFalse;
    check(
      ink.pixelCount,
      because: 'shaped ink $ink over $boxPixels box pixels',
    ).isLessThan(boxPixels * 0.8);
    check(
      ink.width < size || ink.height < size,
      because: 'ink does not fill the whole 22x22 box: $ink',
    ).isTrue;
    check(
      ink.height,
      because: 'ink is inset vertically: $ink',
    ).isLessThan(size);
  });
}
