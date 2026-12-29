@Tags(['golden'])
library;

import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_fonts.dart' show keyboardSeed, loadKeyboardFonts;

/// Dark-theme golden for the template picker.
///
/// The widget tests assert groups, search, recents, policy and semantics
/// individually; this golden guards their combined appearance with real fonts.
void main() {
  // Real fonts for this golden only; never global in flutter_test_config.
  setUpAll(loadKeyboardFonts);
  const pickerKey = ValueKey<String>('themed_template_picker');
  final darkTheme = ThemeData(
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: keyboardSeed,
      brightness: Brightness.dark,
    ),
  );

  testWidgets('dark theme template picker', (tester) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: darkTheme,
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: pickerKey,
              child: ColoredBox(
                color: darkTheme.colorScheme.surface,
                child: SizedBox(
                  width: 400,
                  height: 520,
                  child: MathTemplatePicker(
                    controller: controller,
                    recentTemplateIds: const <String>['fraction', 'sqrt'],
                    onClose: () {},
                    autofocusSearch: false,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await expectLater(
      find.byKey(pickerKey),
      matchesGoldenFile('goldens/template_picker_dark.png'),
    );
  });
}
