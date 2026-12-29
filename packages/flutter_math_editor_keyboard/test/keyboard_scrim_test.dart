/// Opening a long-press popup leaves the keyboard as bright as it was.
///
/// Gboard and the iOS keyboard only lift the popup; ours used to lay a 45%
/// scrim over the whole keyboard, so a quick hold for a second symbol
/// flashed the screen.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:checks/checks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;
import 'package:flutter_test/flutter_test.dart';

import 'redesign_support.dart' show key, pumpRedesign, resetSurface;
import 'support/test_fonts.dart' show loadKeyboardFonts;

final _boundary = GlobalKey();

Future<Uint8List> _pixels(WidgetTester tester, List<Offset> at) async {
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final ui.Image image = (await tester.runAsync<ui.Image>(
    () => boundary.toImage(pixelRatio: 1),
  ))!;
  final ByteData data = (await tester.runAsync<ByteData?>(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  final width = image.width;
  image.dispose();
  return Uint8List.fromList(<int>[
    for (final point in at)
      for (var channel = 0; channel < 4; channel++)
        data.getUint8(
          (point.dy.round() * width + point.dx.round()) * 4 + channel,
        ),
  ]);
}

void main() {
  setUpAll(loadKeyboardFonts);

  for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
    testWidgets('a long-press popup does not dim the keyboard ($brightness)', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(
        tester,
        size: const Size(1024, 768),
        brightness: brightness,
        boundaryKey: _boundary,
      );
      tester
          .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
          .controller
          .switchLayer('abc');
      await tester.pumpAndSettle();

      final origin = tester.getTopLeft(find.byKey(_boundary));
      final grid = tester.getRect(
        find.byKey(const ValueKey<String>('math-redesign-grid-capped')),
      );
      final backspace = tester.getRect(key('abc.backspace'));
      final samples = <Offset>[
        Offset(5, grid.center.dy) - Offset(0, origin.dy),
        Offset(5, backspace.center.dy) - Offset(0, origin.dy),
        backspace.topLeft - origin + const Offset(8, 8),
      ];
      final before = await _pixels(tester, samples);

      final gesture = await tester.startGesture(tester.getCenter(key('abc.r')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(
        find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
        findsOneWidget,
        reason: 'popup is open',
      );
      check(await _pixels(tester, samples)).deepEquals(before);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  }
}
