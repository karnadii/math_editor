@Tags(['golden'])
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_fonts.dart' show loadKeyboardFonts;

/// Linux-only golden proving the virtual keyboard scales to 200% text with no
/// clipped rows.
void main() {
  // Real fonts for this golden only; never global in flutter_test_config.
  setUpAll(loadKeyboardFonts);
  const keyboardKey = ValueKey<String>('scaled_keyboard');

  testWidgets('200% text scale keyboard', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(1200, 1600),
          textScaler: TextScaler.linear(2),
        ),
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: keyboardKey,
                child: SizedBox(
                  width: 480,
                  child: MathKeyboard(controller: MathEditingController()),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final size = tester.getSize(find.byType(MathKeyboard));
    check(size.height).isGreaterThan(0);
    check(tester.takeException()).isNull;

    await expectLater(
      find.byKey(keyboardKey),
      matchesGoldenFile('goldens/math_keyboard_text_scale_200.png'),
    );
  });
}
