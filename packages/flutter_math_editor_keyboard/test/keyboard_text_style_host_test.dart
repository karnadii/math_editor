/// No `Text` inside the keyboard may fall back to Flutter's
/// yellow-underline / monospace style when the host puts the keyboard outside
/// the `Scaffold` (as `MathKeyboardViewInsets` does in the real app).
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Theme, ThemeData;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;

import 'redesign_support.dart' show key, pumpRedesign, resetSurface;

import 'host_support.dart' show HostHarness;
import 'support/test_fonts.dart' show loadKeyboardFonts;

void _checkStyles(WidgetTester tester) {
  final texts = find.descendant(
    of: find.byType(MathKeyboard),
    matching: find.byType(Text),
  );
  check(
    texts.evaluate().length,
    because: 'keyboard has Text labels',
  ).isGreaterThan(10);
  for (final element in texts.evaluate()) {
    final widget = element.widget as Text;
    final inherited = DefaultTextStyle.of(element);
    final style = inherited.style.merge(widget.style ?? const TextStyle());
    check(
      style.decoration,
      because: '${widget.data} resolved decoration',
    ).equals(TextDecoration.none);
    check(
      style.fontFamily,
      because: '${widget.data} resolved font family',
    ).isNotNull;
  }
}

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('host structure: every keyboard Text has a themed style', (
    tester,
  ) async {
    final host = HostHarness(tester);
    await host.pumpHost();
    await host.show();
    _checkStyles(tester);
  });

  testWidgets('popup labels in the root Overlay are themed too', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer('abc');
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(key('abc.r')));
    await tester.pump(const Duration(milliseconds: 400));
    addTearDown(() async => gesture.up());
    expect(
      find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      findsOneWidget,
    );

    final texts = find.descendant(
      of: find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      matching: find.byType(Text),
    );
    check(
      texts.evaluate().length,
      because: 'popup has labels',
    ).isGreaterThan(0);
    for (final element in texts.evaluate()) {
      final widget = element.widget as Text;
      final style = DefaultTextStyle.of(element).style
          .merge(widget.style ?? const TextStyle());
      check(
        style.decoration,
        because: '${widget.data} popup decoration',
      ).equals(TextDecoration.none);
      check(
        style.fontFamily,
        because: '${widget.data} popup font family',
      ).isNotNull;
    }
  });

  testWidgets('bare harness without Material or Scaffold stays themed', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(360, 640)),
          child: Theme(
            data: ThemeData(fontFamily: 'Roboto'),
            child: MathKeyboard(
              controller: controller,
              layout: redesignedStandardLayout,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    _checkStyles(tester);
  });
}
