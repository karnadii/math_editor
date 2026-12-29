import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart' show findCommandBuffer;

import '../support/keyboard_pages.dart';

const Key _fieldKey = Key('d1-field');
const Key _commandKey = Key('math-key-fx.command');
const Key _aKey = Key('math-key-abc.a');
const Key _nestedNavigatorKey = Key('d1-nested-navigator');

/// A playground-shaped host: app bar, diagnostics-sized header, field near the
/// top and the hosted keyboard occupying the bottom. The nested-overlay case
/// puts the field just above the keyboard inside a nested `Navigator`.
class _Harness {
  _Harness(this.tester);

  final WidgetTester tester;
  final MathEditingController controller = MathEditingController();
  final FocusNode focus = FocusNode();

  Future<void> pump({
    Size size = const Size(1280, 720),
    bool hosted = true,
    bool scaffoldConsumesInset = true,
    double bottomPadding = 0,
    double systemInset = 0,
    double headerHeight = 190,
    bool nestedNavigator = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: systemInset);
    tester.view.padding = FakeViewPadding(bottom: bottomPadding);
    addTearDown(tester.view.reset);

    // A bare field keeps the caret at the field's own bottom, so the popover
    // placed below it can clear the whole field. The decorated field used by
    // the other cases is the playground default.
    final field = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: nestedNavigator
          ? MathField(
              key: _fieldKey,
              controller: controller,
              focusNode: focus,
              keyboardType: hosted
                  ? MathKeyboardType.custom
                  : MathKeyboardType.system,
            )
          : MathField(
              key: _fieldKey,
              controller: controller,
              focusNode: focus,
              keyboardType: hosted
                  ? MathKeyboardType.custom
                  : MathKeyboardType.system,
              decoration: const InputDecoration(
                labelText: 'Expression math field',
                hintText: 'Enter a math expression',
                border: OutlineInputBorder(),
              ),
            ),
    );

    final scaffold = Scaffold(
      resizeToAvoidBottomInset: scaffoldConsumesInset,
      appBar: nestedNavigator ? null : AppBar(title: const Text('Harness')),
      body: nestedNavigator
          // Just above the hosted keyboard, so a correctly converted popover
          // has room to flip above the field inside the nested overlay.
          ? Align(alignment: Alignment.bottomCenter, child: field)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(height: headerHeight),
                field,
              ],
            ),
    );

    final Widget hostedApp = hosted
        ? MathKeyboardViewInsets(child: scaffold)
        : scaffold;

    // Nested overlay: the popover's Overlay is the Navigator's, which
    // covers only the Expanded region below the app bar and header, not the
    // whole window.
    final Widget app = nestedNavigator
        ? Scaffold(
            appBar: AppBar(title: const Text('Nested harness')),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(height: headerHeight),
                Expanded(
                  child: Navigator(
                    key: _nestedNavigatorKey,
                    onGenerateRoute: (settings) =>
                        MaterialPageRoute<void>(builder: (_) => hostedApp),
                  ),
                ),
              ],
            ),
          )
        : hostedApp;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            final media = MediaQuery.of(context);
            if (bottomPadding == 0) return app;
            return MediaQuery(
              data: media.copyWith(
                padding: media.padding.copyWith(bottom: bottomPadding),
              ),
              child: app,
            );
          },
        ),
      ),
    );
  }

  /// Focuses the field and lets the hosted keyboard finish its slide.
  Future<void> showKeyboard() async {
    focus.requestFocus();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  /// Opens the command popover from the virtual `\` key.
  Future<void> tapCommandKey() async {
    await showPage(tester, 'fx', settles: false);
    await tester.pump();
    await tester.tap(find.byKey(_commandKey));
    await tester.pump();
    await tester.pump();
  }

  /// Opens the command popover from the hardware `\` key.
  Future<void> typeBackslash() async {
    await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
    await tester.pump();
  }
}

void _expectClear(
  WidgetTester tester, {
  required Rect keyboard,
  String label = '',
}) {
  final popover = tester.getRect(find.byType(CommandPopover));
  final field = tester.getRect(find.byKey(_fieldKey));
  final because = '$label popover=$popover keyboard=$keyboard field=$field ';
  check(popover.overlaps(keyboard), because: because).isFalse;
  check(popover.overlaps(field), because: because).isFalse;
}

void main() {
  testWidgets('hosted keyboard at 1280x720 clears the popover and a is '
      'tappable', (tester) async {
    final harness = _Harness(tester);
    await harness.pump(size: const Size(1280, 720));
    addTearDown(harness.controller.dispose);
    addTearDown(harness.focus.dispose);
    await harness.showKeyboard();
    await harness.tapCommandKey();

    _expectClear(
      tester,
      keyboard: tester.getRect(find.byType(MathKeyboard)),
      label: '1280x720',
    );

    await tester.tap(find.byKey(_aKey));
    await tester.pump();
    check(
      findCommandBuffer(harness.controller.value)?.buffer,
      because: 'tapping a must extend the open command buffer',
    ).equals('a');
  });

  testWidgets('nested Navigator overlay keeps the popover inside the overlay '
      'and clear of the keyboard', (tester) async {
    // The popover draws in the nested Navigator's Overlay,
    // which starts below the app bar and the 200px header. Its caret, field
    // and hosted-keyboard geometry arrive in global coordinates and must be
    // converted into that overlay's own space.
    final harness = _Harness(tester);
    await harness.pump(
      size: const Size(1280, 720),
      headerHeight: 200,
      nestedNavigator: true,
    );
    addTearDown(harness.controller.dispose);
    addTearDown(harness.focus.dispose);
    await harness.showKeyboard();
    await harness.tapCommandKey();

    final keyboard = tester.getRect(find.byType(MathKeyboard));
    final popover = tester.getRect(find.byType(CommandPopover));
    final overlay = tester.getRect(find.byKey(_nestedNavigatorKey));
    _expectClear(tester, keyboard: keyboard, label: 'nested Navigator');
    check(
      popover.top >= overlay.top,
      because: 'popover=$popover overlay=$overlay',
    ).isTrue;
    check(
      popover.bottom <= keyboard.top,
      because: 'popover=$popover keyboard=$keyboard',
    ).isTrue;
  });

  testWidgets('hosted keyboard on a phone clears the popover and a is '
      'tappable', (tester) async {
    final harness = _Harness(tester);
    await harness.pump(size: const Size(390, 844), headerHeight: 320);
    addTearDown(harness.controller.dispose);
    addTearDown(harness.focus.dispose);
    await harness.showKeyboard();
    await harness.tapCommandKey();

    _expectClear(
      tester,
      keyboard: tester.getRect(find.byType(MathKeyboard)),
      label: 'phone',
    );

    await tester.tap(find.byKey(_aKey));
    await tester.pump();
    check(findCommandBuffer(harness.controller.value)?.buffer).equals('a');
  });

  testWidgets('hosted keyboard with safe-area padding and a non-resizing '
      'Scaffold stays clear', (tester) async {
    final harness = _Harness(tester);
    await harness.pump(
      size: const Size(390, 844),
      scaffoldConsumesInset: false,
      bottomPadding: 24,
      headerHeight: 320,
    );
    addTearDown(harness.controller.dispose);
    addTearDown(harness.focus.dispose);
    await harness.showKeyboard();
    await harness.tapCommandKey();

    _expectClear(
      tester,
      keyboard: tester.getRect(find.byType(MathKeyboard)),
      label: 'padding + non-resizing Scaffold',
    );
  });

  for (final consumes in <bool>[true, false]) {
    testWidgets('system keyboard inset keeps the popover clear '
        '(Scaffold consumes inset: $consumes)', (tester) async {
      final harness = _Harness(tester);
      await harness.pump(
        size: const Size(1280, 720),
        hosted: false,
        scaffoldConsumesInset: consumes,
        systemInset: 220,
        headerHeight: 210,
      );
      addTearDown(harness.controller.dispose);
      addTearDown(harness.focus.dispose);
      harness.focus.requestFocus();
      await tester.pump();
      await harness.typeBackslash();

      final media = tester.view;
      final keyboard = Rect.fromLTRB(
        0,
        media.physicalSize.height - 220,
        media.physicalSize.width,
        media.physicalSize.height,
      );
      _expectClear(tester, keyboard: keyboard, label: 'system inset');

      // Hiding the system keyboard while the buffer is open must move the
      // popover back down, not leave it at the stale position.
      final before = tester.getRect(find.byType(CommandPopover));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      await tester.pump();
      final after = tester.getRect(find.byType(CommandPopover));
      check(
        after,
        because: 'popover follows the hidden inset',
      ).not(.it()..equals(before));
      check(
        after.top,
        because: 'hiding the keyboard moves the popover back down',
      ).isGreaterThan(before.top);
      check(after.bottom <= media.physicalSize.height).isTrue;
    });
  }

  testWidgets('cramped space shrinks the popover instead of overlapping', (
    tester,
  ) async {
    final harness = _Harness(tester);
    await harness.pump(size: const Size(390, 600), headerHeight: 150);
    addTearDown(harness.controller.dispose);
    addTearDown(harness.focus.dispose);
    await harness.showKeyboard();
    await harness.tapCommandKey();

    final keyboard = tester.getRect(find.byType(MathKeyboard));
    final popover = tester.getRect(find.byType(CommandPopover));
    _expectClear(tester, keyboard: keyboard, label: 'cramped');
    check(
      popover.height,
      because: 'neither side fits 240: $popover keyboard=$keyboard',
    ).isLessThan(240);
    check(popover.height).isGreaterThan(0);
  });

  testWidgets('popover follows the hosted keyboard while the buffer is open', (
    tester,
  ) async {
    final harness = _Harness(tester);
    await harness.pump(size: const Size(1280, 720));
    addTearDown(harness.controller.dispose);
    addTearDown(harness.focus.dispose);

    harness.focus.requestFocus();
    await tester.pump();
    await tester.pump();
    // The keyboard has mounted but is still at the start of its slide.
    await harness.typeBackslash();
    final early = tester.getRect(find.byType(CommandPopover));

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    final settled = tester.getRect(find.byType(CommandPopover));
    check(
      settled,
      because: 'early=$early settled=$settled',
    ).not(.it()..equals(early));
    _expectClear(
      tester,
      keyboard: tester.getRect(find.byType(MathKeyboard)),
      label: 'after the slide',
    );
  });
}
