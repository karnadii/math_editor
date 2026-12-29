import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.macOS,
    TargetPlatform.windows,
    TargetPlatform.android,
  ]) {
    testWidgets('platformDefault resolves on ${platform.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = MathEditingController();
      final focus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: MathKeyboardViewInsets(
            child: Scaffold(
              body: MathField(controller: controller, focusNode: focus),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();

      final BuildContext context = tester.element(find.byType(MathField));
      final type = resolveKeyboardTypeForField(
        context,
        MathKeyboardType.platformDefault,
      );
      final isMobile =
          platform == TargetPlatform.iOS || platform == TargetPlatform.android;
      check(type == MathKeyboardType.custom).equals(isMobile);
    });
  }
}
