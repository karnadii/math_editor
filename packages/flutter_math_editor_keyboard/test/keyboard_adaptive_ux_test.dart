/// Adaptive keyboard UX guards for phone, landscape, desktop and accessibility.
library;

import 'package:checks/checks.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart';
import 'package:flutter_math_editor/editor_internals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Brightness,
        ColorScheme,
        Icons,
        MaterialApp,
        Scaffold,
        Theme,
        ThemeData,
        Tooltip;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';

import 'host_support.dart';
import 'redesign_support.dart'
    show key, keyBox, pumpRedesign, resetSurface, tab, visibleKeyHeight;
import 'support/keyboard_pages.dart' show layoutWithTabs;

Finder _gridScrollable() => find.descendant(
  of: find.byKey(const Key('math-redesign-grid-capped')),
  matching: find.byType(Scrollable),
);

Finder _tabScrollable() => find.ancestor(
  of: tab('greek'),
  matching: find.byType(SingleChildScrollView),
);

void main() {
  testWidgets('landscape phone shows all four rows at 1x', (tester) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(640, 360),
    );

    final scrollable = tester.state<ScrollableState>(_gridScrollable());
    check(
      scrollable.position.maxScrollExtent,
      because: 'no grid scrolling',
    ).isLessThan(0.5);
    check(
      visibleKeyHeight(tester, '123.digit-7'),
      because: 'compact target',
    ).isCloseTo(40, 0.5);
    check(
      tester.getSize(find.byKey(const Key('math-redesign-root'))).height,
      because: 'compact natural height',
    ).isCloseTo(229, 0.5);
    for (final id in <String>['123.digit-7', '123.backspace', '123.enter']) {
      expect(key(id), findsOneWidget);
    }
  });

  testWidgets('horizontal safe areas protect the header and pinned tail', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(640, 360),
      padding: const EdgeInsets.only(left: 44, right: 44, bottom: 34),
    );

    final root = tester.getRect(find.byKey(const Key('math-redesign-root')));
    final header = tester.getRect(
      find.byKey(const Key('math-redesign-header-capped')),
    );
    // The pinned tail is part of the engine's key area now; its keys are the
    // observable part.
    final tail = tester.getRect(key('123.backspace'));
    final enter = tester.getRect(key('123.enter'));
    check(root.left, because: 'background remains full bleed').equals(0);
    check(root.width, because: 'background width').equals(640);
    check(
      header.left,
      because: 'header clears left inset',
    ).isGreaterOrEqual(44);
    check(
      header.right,
      because: 'header clears right inset',
    ).isLessOrEqual(596);
    check(tail.left, because: 'tail clears left inset').isGreaterOrEqual(44);
    check(enter.right, because: 'tail clears right inset').isLessOrEqual(596);
  });

  testWidgets('active tab is automatically revealed at 2x on a narrow phone', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(320, 568),
      textScale: 2,
    );
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer('αβγ');
    await tester.pumpAndSettle();

    final strip = tester.getRect(_tabScrollable());
    final selected = tester.getRect(tab('greek'));
    check(
      selected.left,
      because: 'selected tab left is visible',
    ).isGreaterOrEqual(strip.left - 0.5);
    check(
      selected.right,
      because: 'selected tab right is visible',
    ).isLessOrEqual(strip.right + 0.5);
    check(
      tester
          .state<ScrollableState>(
            find.descendant(
              of: _tabScrollable(),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels,
      because: 'tab strip scrolled to selection',
    ).isGreaterThan(0);
  });

  testWidgets('changing tabs returns the scrolling grid to the top', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(360, 640),
      textScale: 2,
    );
    final scrollable = tester.state<ScrollableState>(_gridScrollable());
    check(scrollable.position.maxScrollExtent).isGreaterThan(0);
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    check(scrollable.position.pixels).isGreaterThan(0);

    await tester.tap(tab('fx'));
    await tester.pumpAndSettle();
    check(
      scrollable.position.pixels,
      because: 'new layer starts at row one',
    ).isCloseTo(0, 0.5);
  });

  testWidgets('desktop header controls have hover feedback and tooltips', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs);
    final undo = find.byKey(const ValueKey<String>('math-keyboard-undo'));
    final surface = find.descendant(
      of: undo,
      matching: find.byType(AnimatedContainer),
    );
    expect(surface, findsOneWidget);
    final resting =
        tester.widget<AnimatedContainer>(surface).decoration! as BoxDecoration;
    check(resting.color, because: 'transparent at rest').isNull;

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(undo));
    await tester.pumpAndSettle();
    final hovered =
        tester.widget<AnimatedContainer>(surface).decoration! as BoxDecoration;
    check(hovered.color, because: 'visible desktop hover fill').isNotNull;
    expect(
      find.ancestor(of: undo, matching: find.byType(Tooltip)),
      findsOneWidget,
    );
    await mouse.removePointer();
  });

  testWidgets('high contrast paints a visible outline around every key', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs, highContrast: true);
    for (final id in <String>['123.digit-7', '123.backspace', '123.enter']) {
      final box = tester.widget<AnimatedContainer>(keyBox(key(id)).first);
      final border = (box.decoration! as BoxDecoration).border;
      expect(border, isNotNull, reason: '$id has a high-contrast outline');
      check(border!.top.width, because: '$id outline width').equals(1);
    }
  });

  testWidgets('captions use the resolved accessible caption colour', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(1024, 768),
    );
    await tester.tap(tab('greek'));
    await tester.pumpAndSettle();

    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4));
    final styles = MathKeyRoleStyles.resolve(
      palette: MathEditorPalette.fromColorScheme(scheme),
      brightness: Brightness.light,
      scaleFactor: 1.2,
    );
    final caption = tester.widget<Text>(find.text('theta'));
    check(
      caption.style!.color,
      because: 'caption contrast token',
    ).equals(styles.captionColor);
  });

  testWidgets('header icons follow the ambient text scale', (tester) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(360, 640),
      textScale: 2,
    );
    final undoIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('math-keyboard-undo')),
        matching: find.byIcon(Icons.undo),
      ),
    );
    check(undoIcon.size!, because: 'base header icon').isCloseTo(22, 0.01);
    check(undoIcon.applyTextScaling).equals(true);
    check(
      tester
          .getSize(
            find.descendant(
              of: find.byKey(const ValueKey<String>('math-keyboard-undo')),
              matching: find.byIcon(Icons.undo),
            ),
          )
          .width,
      because: 'rendered 2x header icon',
    ).isCloseTo(44, 0.01);
  });

  testWidgets('a focused read-only field does not open the editing keyboard', (
    tester,
  ) async {
    final host = HostHarness(tester);
    await host.pumpHost(readOnly: true);
    await host.show();

    check(host.focus.hasFocus).isTrue;
    check(host.inset).equals(0);
    expect(find.byType(MathKeyboard), findsNothing);
  });

  testWidgets(
    'toggling read-only while focused hides and restores the keyboard',
    (tester) async {
      final controller = MathEditingController();
      final focus = FocusNode();
      StateSetter? update;
      var readOnly = false;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return MathKeyboardViewInsets(
                child: Scaffold(
                  body: MathField(
                    controller: controller,
                    focusNode: focus,
                    keyboardType: MathKeyboardType.custom,
                    readOnly: readOnly,
                  ),
                ),
              );
            },
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(MathKeyboard), findsOneWidget);

      update!(() => readOnly = true);
      await tester.pump();
      // resync() starts the exit from a post-frame callback; one zero-duration
      // frame starts its ticker before the timed samples below.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      check(focus.hasFocus).isTrue;
      expect(find.byType(MathKeyboard), findsNothing);

      update!(() => readOnly = false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(MathKeyboard), findsOneWidget);
    },
  );

  testWidgets('compact 2x layout keeps a row and the pinned tail reachable', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(640, 360),
      textScale: 2,
    );
    check(
      tester.getSize(find.byKey(const Key('math-redesign-root'))).height,
      because: 'compact 2x cap',
    ).isCloseTo(MathKeyboardMetrics.heightCap(360, 2), 0.5);
    check(
      visibleKeyHeight(tester, '123.digit-7'),
      because: 'compact 2x target',
    ).isGreaterOrEqual(40);
    expect(key('123.digit-7').hitTestable(), findsOneWidget);
    expect(key('123.backspace').hitTestable(), findsOneWidget);
    expect(key('123.enter').hitTestable(), findsOneWidget);
  });

  testWidgets('layer motion is subtle and reduced motion is immediate', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs);
    final motion = find.byKey(
      const ValueKey<String>('math-keyboard-layer-motion'),
    );
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer('f(x)');
    await tester.pump();
    final start = tester.widget<FadeTransition>(motion).opacity.value;
    check(
      start,
      because: 'content stays visible during a layer change',
    ).isGreaterOrEqual(0.65);
    check(start).isLessThan(1);
    await tester.pump(const Duration(milliseconds: 80));
    final middle = tester.widget<FadeTransition>(motion).opacity.value;
    check(middle).isGreaterThan(start);
    check(middle).isLessThan(1);
    await tester.pumpAndSettle();
    check(tester.widget<FadeTransition>(motion).opacity.value).equals(1);

    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs, disableAnimations: true);
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer('f(x)');
    await tester.pump();
    check(
      tester
          .widget<FadeTransition>(
            find.byKey(const ValueKey<String>('math-keyboard-layer-motion')),
          )
          .opacity
          .value,
    ).equals(1);
  });

  testWidgets('tabs expose hover, press and keyboard activation', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs);
    final fx = tab('fx');
    final surface = find.descendant(
      of: fx,
      matching: find.byType(AnimatedContainer),
    );
    expect(surface, findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(fx));
    await tester.pumpAndSettle();
    check(
      (tester.widget<AnimatedContainer>(surface).decoration! as ShapeDecoration)
          .color,
      because: 'tab hover fill',
    ).isNotNull;

    await mouse.down(tester.getCenter(fx));
    await tester.pump();
    final pressed =
        tester.widget<AnimatedContainer>(surface).decoration!
            as ShapeDecoration;
    check(pressed.color, because: 'tab press fill').isNotNull;
    await mouse.up();
    await tester.pumpAndSettle();
    await mouse.removePointer();

    tester
        .widget<Focus>(
          find.descendant(of: tab('abc'), matching: find.byType(Focus)),
        )
        .focusNode!
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    check(
      tester
          .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
          .controller
          .currentLayerName,
    ).equals('abc');
  });

  testWidgets('active tab stays visible when the window becomes narrower', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(400, 640),
    );
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer('αβγ');
    await tester.pumpAndSettle();

    await tester.binding.setSurfaceSize(const Size(240, 640));
    await tester.pumpAndSettle();
    final strip = tester.getRect(_tabScrollable());
    final selected = tester.getRect(tab('greek'));
    check(selected.left).isGreaterOrEqual(strip.left - 0.5);
    check(selected.right).isLessOrEqual(strip.right + 0.5);
  });

  testWidgets('focusing an overflowed tab reveals it', (tester) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(320, 568),
      textScale: 2,
    );
    tester
        .widget<Focus>(
          find.descendant(of: tab('greek'), matching: find.byType(Focus)),
        )
        .focusNode!
        .requestFocus();
    await tester.pumpAndSettle();
    final strip = tester.getRect(_tabScrollable());
    final selected = tester.getRect(tab('greek'));
    check(selected.left).isGreaterOrEqual(strip.left - 0.5);
    check(selected.right).isLessOrEqual(strip.right + 0.5);
  });

  testWidgets('reduced motion stops an in-progress grid reset', (tester) async {
    final controller = MathEditingController();
    late StateSetter update;
    var disableAnimations = false;
    var theme = ThemeData.light();
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return Theme(
              data: theme,
              child: MediaQuery(
                data: MediaQueryData(
                  size: const Size(360, 640),
                  textScaler: const TextScaler.linear(2),
                  disableAnimations: disableAnimations,
                ),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 360,
                      child: MathKeyboard(
                        key: const ValueKey<String>('reduced-motion-keyboard'),
                        controller: controller,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    final scrollable = tester.state<ScrollableState>(_gridScrollable());
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer('f(x)');
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    check(scrollable.position.pixels).isGreaterThan(0);

    update(() => disableAnimations = true);
    await tester.pump();
    await tester.pump();
    check(scrollable.position.pixels).isCloseTo(0, 0.5);
    check(
      tester
          .widget<FadeTransition>(
            find.byKey(const ValueKey<String>('math-keyboard-layer-motion')),
          )
          .opacity
          .value,
    ).equals(1);

    final manualOffset = scrollable.position.maxScrollExtent;
    scrollable.position.jumpTo(manualOffset);
    await tester.pump();
    update(() => theme = ThemeData.dark());
    await tester.pumpAndSettle();
    check(
      scrollable.position.pixels,
      because: 'unrelated theme changes preserve manual scrolling',
    ).isCloseTo(manualOffset, 0.5);
  });

  testWidgets('losing focus clears a held header press state', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs, showDismissButton: true);
    final dismiss = find.byKey(const ValueKey<String>('math-keyboard-dismiss'));
    final focusNode = tester
        .widget<Focus>(
          find.descendant(of: dismiss, matching: find.byType(Focus)),
        )
        .focusNode!;
    focusNode.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final surface = find.descendant(
      of: dismiss,
      matching: find.byType(AnimatedContainer),
    );
    check(
      (tester.widget<AnimatedContainer>(surface).decoration! as BoxDecoration)
          .color,
      because: 'held key shows pressed fill',
    ).isNotNull;
    focusNode.unfocus();
    await tester.pump();
    check(
      (tester.widget<AnimatedContainer>(surface).decoration! as BoxDecoration)
          .color,
      because: 'focus loss clears pressed fill',
    ).isNull;
  });

  testWidgets(
    'header actions expose semantics, focus and keyboard activation',
    (tester) async {
      final semantics = tester.ensureSemantics();
      resetSurface(tester);
      var dismissed = 0;
      await pumpRedesign(
        tester,
        layout: layoutWithTabs,
        showDismissButton: true,
        onDismiss: () => dismissed++,
      );
      final dismiss = find.byKey(
        const ValueKey<String>('math-keyboard-dismiss'),
      );
      final node = tester.getSemantics(dismiss);
      check(node.flagsCollection.isButton).isTrue;
      check(node.getSemanticsData().hasAction(SemanticsAction.tap)).isTrue;

      tester
          .widget<Focus>(
            find.descendant(of: dismiss, matching: find.byType(Focus)),
          )
          .focusNode!
          .requestFocus();
      await tester.pump();
      final surface = find.descendant(
        of: dismiss,
        matching: find.byType(AnimatedContainer),
      );
      final decoration =
          tester.widget<AnimatedContainer>(surface).decoration!
              as BoxDecoration;
      check(decoration.border, because: 'focus-visible ring').isNotNull;

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      check(dismissed).equals(1);
      semantics.dispose();
    },
  );
}
