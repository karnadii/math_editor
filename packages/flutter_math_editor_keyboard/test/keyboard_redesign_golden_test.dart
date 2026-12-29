/// Goldens: four tabs x light/dark x two widths, plus
/// the four tabs at 2x. Linux-only via `dart_test.yaml` because font
/// rasterization differs by host. Real Roboto / MaterialIcons are loaded for
/// this file only (see [loadKeyboardFonts]); KaTeX fonts come from the package
/// test config. Every golden shows only the keyboard on a plain surface.
@Tags(['golden'])
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Brightness, ColorScheme;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;

import 'redesign_support.dart' show hostBoundary, key, pumpHostRedesign;
import 'support/test_fonts.dart' show keyboardSeed, loadKeyboardFonts;

final _tabs = <(String, String)>[
  ('123', '123'),
  ('fx', 'f(x)'),
  ('abc', 'abc'),
  ('greek', 'αβγ'),
];

void main() {
  setUpAll(loadKeyboardFonts);

  for (final tab in _tabs) {
    final (id, label) = tab;
    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      final themeName = brightness == Brightness.light ? 'light' : 'dark';
      for (final width in <int>[360, 1024]) {
        testWidgets('$id $themeName $width', (tester) async {
          await _capture(
            tester,
            tabLabel: label,
            brightness: brightness,
            size: Size(width.toDouble(), width == 360 ? 640 : 768),
            golden: 'goldens/keyboard_${id}_${themeName}_$width.png',
          );
        });
      }
    }

    testWidgets('$id light 360 2x', (tester) async {
      await _capture(
        tester,
        tabLabel: label,
        brightness: Brightness.light,
        size: const Size(360, 640),
        textScale: 2,
        golden: 'goldens/keyboard_${id}_light_360_2x.png',
      );
    });
  }

  for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
    final themeName = brightness == Brightness.light ? 'light' : 'dark';
    testWidgets('123 $themeName landscape 640', (tester) async {
      await _capture(
        tester,
        tabLabel: '123',
        brightness: brightness,
        size: const Size(640, 360),
        golden: 'goldens/keyboard_123_${themeName}_640x360.png',
      );
    });
    testWidgets('popup abc r $themeName 360', (tester) async {
      await _capturePopup(
        tester,
        keyId: 'abc.r',
        tabLabel: 'abc',
        brightness: brightness,
        golden: 'goldens/keyboard_popup_abc_r_${themeName}_360.png',
      );
    });
    testWidgets('press abc q $themeName 360', (tester) async {
      await _capturePress(
        tester,
        keyId: 'abc.q',
        tabLabel: 'abc',
        brightness: brightness,
        golden: 'goldens/keyboard_press_abc_q_${themeName}_360.png',
      );
    });
    testWidgets('regular keyboard $themeName', (tester) async {
      await _captureRegular(
        tester,
        brightness: brightness,
        golden: 'goldens/keyboard_text_${themeName}_360.png',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('math-text-key-page')).first,
      );
      await _pumpFrames(tester);
      await expectLater(
        find.byType(MathKeyboard),
        matchesGoldenFile('goldens/keyboard_symbols_${themeName}_360.png'),
      );
      await tester.longPress(
        find.byKey(const ValueKey<String>('math-text-key-space')).first,
      );
      await _pumpFrames(tester);
      await expectLater(
        find.byType(MathKeyboard),
        matchesGoldenFile('goldens/keyboard_languages_${themeName}_360.png'),
      );
    });
    testWidgets('options and one hand $themeName', (tester) async {
      await _captureOptions(
        tester,
        brightness: brightness,
        golden: 'goldens/keyboard_options_${themeName}_360.png',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('math-keyboard-option-right')),
      );
      await _pumpFrames(tester);
      await expectLater(
        find.byType(MathKeyboard),
        matchesGoldenFile('goldens/keyboard_123_right_${themeName}_360.png'),
      );
    });
    testWidgets('search $themeName', (tester) async {
      await _pumpHost(tester, brightness);
      await _press(tester, 'math-keyboard-search');
      for (final letter in const <String>['r', 'o', 'o']) {
        await _press(tester, 'math-search-key-$letter');
      }
      await expectLater(
        find.byType(MathKeyboard),
        matchesGoldenFile('goldens/keyboard_search_${themeName}_360.png'),
      );

      await _press(tester, 'math-keyboard-search-clear');
      await _press(tester, 'math-search-key-123');
      for (final sign in const <String>['3', '×', '4']) {
        await _press(tester, 'math-search-key-$sign');
      }
      await expectLater(
        find.byType(MathKeyboard),
        matchesGoldenFile(
          'goldens/keyboard_search_digits_${themeName}_360.png',
        ),
      );
    });
    testWidgets('pointing stick and radial menu $themeName', (tester) async {
      await _pumpHost(tester, brightness);
      await _press(tester, 'math-keyboard-options');
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('math-keyboard-option-controls')),
      );
      await _pumpFrames(tester);
      await _press(tester, 'math-keyboard-option-controls');
      await _press(tester, 'math-keyboard-controls-stick');
      await _press(tester, 'math-keyboard-controls-stick-left');
      await _press(tester, 'math-keyboard-controls-menu');
      await _press(tester, 'math-keyboard-controls-menu-right');
      await _pumpFrames(tester);
      await _pumpFrames(tester);
      await expectLater(
        find.byType(MathKeyboard),
        matchesGoldenFile('goldens/keyboard_controls_${themeName}_360.png'),
      );

      await _press(tester, 'math-keyboard-controls-stick-size-small');
      await _press(tester, 'math-keyboard-controls-menu-size-large');
      await _pumpFrames(tester);
      await expectLater(
        find.byType(MathKeyboard),
        matchesGoldenFile(
          'goldens/keyboard_controls_sizes_${themeName}_360.png',
        ),
      );
    });
    testWidgets('abc rtl $themeName 360', (tester) async {
      await _capture(
        tester,
        tabLabel: 'abc',
        brightness: brightness,
        size: const Size(360, 640),
        textDirection: TextDirection.rtl,
        golden: 'goldens/keyboard_abc_rtl_${themeName}_360.png',
      );
    });
  }

  testWidgets('123 light landscape 640 2x', (tester) async {
    await _capture(
      tester,
      tabLabel: '123',
      brightness: Brightness.light,
      size: const Size(640, 360),
      textScale: 2,
      golden: 'goldens/keyboard_123_light_640x360_2x.png',
    );
  });

  testWidgets('abc high contrast light 360', (tester) async {
    await _capture(
      tester,
      tabLabel: 'abc',
      brightness: Brightness.light,
      size: const Size(360, 640),
      highContrast: true,
      colorScheme: ColorScheme.highContrastLight(),
      golden: 'goldens/keyboard_abc_high_contrast_light_360.png',
    );
  });

  testWidgets('abc high contrast dark 360', (tester) async {
    await _capture(
      tester,
      tabLabel: 'abc',
      brightness: Brightness.dark,
      size: const Size(360, 640),
      highContrast: true,
      colorScheme: ColorScheme.highContrastDark(),
      golden: 'goldens/keyboard_abc_high_contrast_dark_360.png',
    );
  });

  testWidgets('popup greek theta light 360', (tester) async {
    await _capturePopup(
      tester,
      keyId: 'greek.theta',
      tabLabel: 'αβγ',
      brightness: Brightness.light,
      golden: 'goldens/keyboard_popup_greek_theta_light_360.png',
    );
  });
}

Future<void> _press(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey<String>(key)).first);
  await _pumpFrames(tester);
}

Future<void> _capture(
  WidgetTester tester, {
  required String tabLabel,
  required Brightness brightness,
  required Size size,
  double textScale = 1,
  bool highContrast = false,
  ColorScheme? colorScheme,
  TextDirection textDirection = TextDirection.ltr,
  required String golden,
}) async {
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await pumpHostRedesign(
    tester,
    size: size,
    brightness: brightness,
    textScale: textScale,
    highContrast: highContrast,
    colorScheme:
        colorScheme ??
        ColorScheme.fromSeed(seedColor: keyboardSeed, brightness: brightness),
    textDirection: textDirection,
  );

  if (tabLabel != '123') {
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer(tabLabel);
    await tester.pump(const Duration(milliseconds: 250));
  }
  // The hosted field keeps a caret blink alive, so settle with fixed frames.
  await tester.pump();
  await tester.pump();
  check(tester.takeException(), because: 'no render exceptions').isNull;
  check(
    tester.getSize(find.byType(MathKeyboard)).height,
    because: 'keyboard has height',
  ).isGreaterThan(0);

  await expectLater(find.byType(MathKeyboard), matchesGoldenFile(golden));
}

/// Runs the transitions out: the hosted field's caret never stops blinking.
Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpHost(
  WidgetTester tester,
  Brightness brightness, {
  List<Locale>? textLocales,
}) async {
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await pumpHostRedesign(
    tester,
    size: const Size(360, 640),
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: keyboardSeed,
      brightness: brightness,
    ),
    textLocales: textLocales,
  );
}

Future<void> _captureRegular(
  WidgetTester tester, {
  required Brightness brightness,
  required String golden,
}) async {
  // Scripts whose letters the test font has.
  await _pumpHost(
    tester,
    brightness,
    textLocales: const <Locale>[
      Locale('en'),
      Locale('id'),
      Locale('de'),
      Locale('ru'),
      Locale('el'),
    ],
  );
  await tester.tap(key('123.text'));
  await _pumpFrames(tester);
  check(tester.takeException(), because: 'no render exceptions').isNull;
  await expectLater(find.byType(MathKeyboard), matchesGoldenFile(golden));
}

Future<void> _captureOptions(
  WidgetTester tester, {
  required Brightness brightness,
  required String golden,
}) async {
  await _pumpHost(tester, brightness);
  await tester.tap(find.byKey(const ValueKey<String>('math-keyboard-options')));
  await _pumpFrames(tester);
  check(tester.takeException(), because: 'no render exceptions').isNull;
  await expectLater(find.byType(MathKeyboard), matchesGoldenFile(golden));
}

Future<void> _capturePress(
  WidgetTester tester, {
  required String keyId,
  required String tabLabel,
  required Brightness brightness,
  required String golden,
}) async {
  const size = Size(360, 640);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await pumpHostRedesign(
    tester,
    size: size,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: keyboardSeed,
      brightness: brightness,
    ),
  );
  tester
      .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
      .controller
      .switchLayer(tabLabel);
  await tester.pump();
  await tester.pump();

  final gesture = await tester.startGesture(tester.getCenter(key(keyId)));
  // A press balloon appears on pointer-down; no long-press delay is involved.
  await tester.pump();
  await tester.pump();
  check(tester.takeException(), because: 'no render exceptions').isNull;
  expect(
    find.byKey(LayeredKeyboardWidgetKeys.pressPopup),
    findsOneWidget,
    reason: 'press balloon is open',
  );
  // The balloon is a root Overlay entry, so capture the whole host screen.
  await expectLater(find.byKey(hostBoundary), matchesGoldenFile(golden));
  await gesture.up();
  await tester.pump();
}

Future<void> _capturePopup(
  WidgetTester tester, {
  required String keyId,
  required String tabLabel,
  required Brightness brightness,
  required String golden,
}) async {
  const size = Size(360, 640);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await pumpHostRedesign(
    tester,
    size: size,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: keyboardSeed,
      brightness: brightness,
    ),
  );
  tester
      .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
      .controller
      .switchLayer(tabLabel);
  await tester.pump();
  await tester.pump();

  final gesture = await tester.startGesture(tester.getCenter(key(keyId)));
  await tester.pump(const Duration(milliseconds: 400));
  // The hosted field keeps a caret blink alive, so settle with fixed frames.
  await tester.pump();
  await tester.pump();
  check(tester.takeException(), because: 'no render exceptions').isNull;
  expect(
    find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
    findsOneWidget,
    reason: 'popup is open',
  );
  // The popup is a root Overlay entry, so capture the whole host screen.
  await expectLater(find.byKey(hostBoundary), matchesGoldenFile(golden));
  await gesture.up();
}
