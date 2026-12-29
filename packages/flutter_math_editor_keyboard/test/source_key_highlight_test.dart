/// The source key is highlighted while its alternates popup
/// is open, and the popup pill is placed close to the key (~4 dp gap).
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;

import 'redesign_support.dart' show key, keyBox, pumpHostRedesign;
import 'support/test_fonts.dart' show loadKeyboardFonts;

const _highlight = LayeredKeyboardWidgetKeys.sourceKeyHighlight;

Future<void> _openPopup(WidgetTester tester) async {
  tester
      .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
      .controller
      .switchLayer('abc');
  await tester.pump();
  final gesture = await tester.startGesture(tester.getCenter(key('abc.r')));
  await tester.pump(const Duration(milliseconds: 400));
  // The hosted field keeps a caret blink alive, so settle with fixed frames.
  await tester.pump();
  await tester.pump();
  addTearDown(() async => gesture.up());
}

void main() {
  setUpAll(loadKeyboardFonts);

  for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
    testWidgets('source key is highlighted above the keyboard ($brightness)', (
      tester,
    ) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpHostRedesign(
        tester,
        size: const Size(360, 640),
        brightness: brightness,
      );
      await _openPopup(tester);

      expect(
        find.byKey(_highlight),
        findsOneWidget,
        reason: 'source key highlight rendered in overlay',
      );

      final sourceKeyRect = tester.getRect(keyBox(key('abc.r')).first);
      final highlightRect = tester.getRect(find.byKey(_highlight));

      check(
        highlightRect.left,
        because: 'highlight left matches key left',
      ).isCloseTo(sourceKeyRect.left, 0.5);
      check(
        highlightRect.top,
        because: 'highlight top matches key top',
      ).isCloseTo(sourceKeyRect.top, 0.5);
      check(
        highlightRect.width,
        because: 'highlight width matches key width',
      ).isCloseTo(sourceKeyRect.width, 0.5);
      check(
        highlightRect.height,
        because: 'highlight height matches key height',
      ).isCloseTo(sourceKeyRect.height, 0.5);

      // The highlight is in an OverlayEntry, so it paints above the keyboard.
      check(
        tester
            .element(find.byKey(_highlight))
            .findAncestorWidgetOfExactType<Overlay>(),
        because: 'highlight sits in the Overlay',
      ).equals(tester.widget<Overlay>(find.byType(Overlay)));

      // Gap between the alternates popup bottom and source key top is ~4 dp when
      // there is room above the keyboard.
      final popupRect = tester.getRect(
        find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      );
      final gap = sourceKeyRect.top - popupRect.bottom;
      check(gap, because: 'gap above key is close to 4 dp').isCloseTo(4.0, 1.0);
    });
  }
}
