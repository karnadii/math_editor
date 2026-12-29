@Tags(['golden'])
library;

import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_fonts.dart' show loadKeyboardFonts;

/// Dark-theme golden for the virtual math keyboard. The widget test suite asserts the individual colours resolve
/// from the theme; this golden guards their combined appearance.
void main() {
  // Real fonts for this golden only; never global in flutter_test_config.
  setUpAll(loadKeyboardFonts);
  const keyboardKey = ValueKey<String>('themed_keyboard');
  final darkTheme = ThemeData.dark();

  testWidgets('dark theme keyboard', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: darkTheme,
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: keyboardKey,
              child: ColoredBox(
                color: darkTheme.colorScheme.surface,
                child: SizedBox(
                  width: 800,
                  child: MathKeyboard(controller: MathEditingController()),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await expectLater(
      find.byKey(keyboardKey),
      matchesGoldenFile('goldens/keyboard_dark.png'),
    );
  });
}
