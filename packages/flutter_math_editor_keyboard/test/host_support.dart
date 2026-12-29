/// Shared harness for the host-motion acceptance tests.
///
/// Test-only: no production API is exported. Each `host_*_test.dart` makes its
/// own numeric assertions so it can fail for the reason it names.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

/// A hosted math field with a captured `MediaQuery` inset.
class HostHarness {
  HostHarness(this.tester);

  final WidgetTester tester;

  late MathEditingController controller;
  late FocusNode focus;

  /// The latest `viewInsets.bottom` observed by the child Builder.
  double inset = 0.0;

  BuildContext? childContext;

  /// Pumps a host with an optional custom padding / reduced-motion setting.
  Future<void> pumpHost({
    MathKeyboardLayout? layout,
    double bottomPadding = 0.0,
    bool disableAnimations = false,
    bool showUndoRedo = true,
    bool showDismissButton = true,
    MathKeyboardPreferences preferences = const MathKeyboardPreferences(),
    bool readOnly = false,
    bool createField = true,
  }) async {
    controller = MathEditingController();
    focus = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                padding: media.padding.copyWith(bottom: bottomPadding),
                disableAnimations: disableAnimations,
              ),
              child: MathKeyboardViewInsets(
                layout: layout,
                showUndoRedo: showUndoRedo,
                showDismissButton: showDismissButton,
                preferences: preferences,
                child: Builder(
                  builder: (childBuilderContext) {
                    childContext = childBuilderContext;
                    inset = MediaQuery.of(childBuilderContext)
                        .viewInsets
                        .bottom;
                    return Scaffold(
                      body: createField
                          ? MathField(
                              controller: controller,
                              focusNode: focus,
                              keyboardType: MathKeyboardType.custom,
                              readOnly: readOnly,
                            )
                          : const SizedBox.shrink(),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Requests focus and pumps the two frames needed to mount the keyboard and
  /// apply its measured height, without advancing the animation clock.
  Future<void> show() async {
    focus.requestFocus();
    await tester.pump();
    await tester.pump();
  }

  /// Unfocuses the field and pumps one frame to start the exit.
  Future<void> hide() async {
    focus.unfocus();
    await tester.pump();
  }

  /// The laid-out top of the hosted keyboard.
  Offset get keyboardTop => tester.getTopLeft(find.byType(MathKeyboard));

  /// The laid-out bottom of the hosted keyboard.
  Offset get keyboardBottom => tester.getBottomRight(find.byType(MathKeyboard));
}
