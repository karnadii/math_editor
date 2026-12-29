import 'dart:ui' show PointerDeviceKind;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

import 'soft_wrap_test_support.dart' show scrollable, scrollController;

class _Fixture {
  _Fixture(String latex)
    : controller = MathEditingController(initialLatex: latex) {
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
  }

  final MathEditingController controller;
  final focus = FocusNode();

  Future<void> show(
    WidgetTester tester, {
    bool wrap = false,
    double width = 132,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: wrap ? 92 : 60,
              child: MathField(
                controller: controller,
                focusNode: focus,
                softWrap: wrap,
                keyboardType: MathKeyboardType.system,
                style: const MathFieldStyle(fontSize: 20),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.all(8),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await tester.pump();
    await tester.pump();
    check(focus.hasFocus).isFalse;
    check(tester.testTextInput.hasAnyClients).isFalse;
    check(tester.testTextInput.isVisible).isFalse;
  }

  RenderMathEditableBox box(WidgetTester tester) => tester
      .renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));
}

void _androidTest(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  for (final wrap in [false, true]) {
    _androidTest(
      'ordinary ${wrap ? 'wrapped vertical' : 'single-line horizontal'} touch scroll does not focus the field',
      (tester) async {
        final fixture = _Fixture(
          List<String>.generate(64, (i) => 'x$i').join('+'),
        );
        await fixture.show(tester, wrap: wrap);
        final axis = wrap ? Axis.vertical : Axis.horizontal;
        final scroll = scrollController(tester, axis);
        check(scroll.position.maxScrollExtent).isGreaterThan(0);
        check(scroll.offset).equals(0);
        final selected = fixture.controller.selection;
        final document = fixture.controller.document;
        final direction = wrap ? const Offset(0, -35) : const Offset(-35, 0);
        final gesture = await tester.startGesture(
          tester.getCenter(scrollable(axis)),
        );
        await tester.pump();
        final focusOnDown = fixture.focus.hasFocus;
        final inputOnDown = tester.testTextInput.hasAnyClients;
        await gesture.moveBy(direction);
        await tester.pump();
        await gesture.moveBy(direction);
        await tester.pump();
        await gesture.up();
        await tester.pump();
        await tester.pump();
        check(scroll.offset).isGreaterThan(0);
        check(fixture.controller.selection).equals(selected);
        check(identical(fixture.controller.document, document)).isTrue;
        check(focusOnDown).isFalse;
        check(inputOnDown).isFalse;
        check(fixture.focus.hasFocus).isFalse;
        check(tester.testTextInput.hasAnyClients).isFalse;
        check(tester.testTextInput.isVisible).isFalse;
      },
    );
  }

  _androidTest('cancelled touch on math does not acquire focus', (
    tester,
  ) async {
    final fixture = _Fixture('x+1');
    await fixture.show(tester, width: 220);
    final before = fixture.controller.selection;
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(RenderMathEditable)),
    );
    await tester.pump();
    await gesture.cancel();
    await tester.pump();
    check(fixture.controller.selection).equals(before);
    check(fixture.focus.hasFocus).isFalse;
    check(tester.testTextInput.hasAnyClients).isFalse;
  });

  _androidTest('accepted formula tap focuses and opens input', (tester) async {
    final fixture = _Fixture('x+1');
    await fixture.show(tester, width: 220);
    final box = fixture.box(tester);
    final touch = await tester.startGesture(
      box.localToGlobal(box.hitMap.caretRect(MathPosition(offset: 3)).center),
    );
    await tester.pump();
    check(fixture.focus.hasFocus).isFalse;
    check(tester.testTextInput.hasAnyClients).isFalse;
    await touch.up();
    await tester.pump();
    await tester.pump();
    check(fixture.focus.hasFocus).isTrue;
    check(tester.testTextInput.hasAnyClients).isTrue;
    check(tester.testTextInput.isVisible).isTrue;
    check(fixture.controller.selection.extent.offset).equals(3);
  });

  for (final latex in ['', 'x+1']) {
    _androidTest('accepted empty/nonempty blank corner focuses: $latex', (
      tester,
    ) async {
      final fixture = _Fixture(latex);
      await fixture.show(tester, width: 220);
      final rect = tester.getRect(find.byType(InputDecorator));
      final point = rect.centerRight - const Offset(4, 0);
      check(tester.getRect(find.byType(RenderMathEditable)).contains(point))
          .isFalse;
      final touch = await tester.startGesture(point);
      await tester.pump();
      check(fixture.focus.hasFocus).isFalse;
      check(tester.testTextInput.hasAnyClients).isFalse;
      await touch.up();
      await tester.pump();
      await tester.pump();
      check(fixture.focus.hasFocus).isTrue;
      check(tester.testTextInput.hasAnyClients).isTrue;
      check(tester.testTextInput.isVisible).isTrue;
      check(fixture.controller.selection.extent.offset)
          .equals(fixture.controller.document.root.length);
    });
  }

  _androidTest('swipe beginning in blank padding never focuses', (
    tester,
  ) async {
    final fixture = _Fixture('x');
    await fixture.show(tester, width: 220);
    final rect = tester.getRect(find.byType(InputDecorator));
    final point = rect.centerRight - const Offset(4, 0);
    check(tester.getRect(find.byType(RenderMathEditable)).contains(point))
        .isFalse;
    final before = fixture.controller.selection;
    final gesture = await tester.startGesture(point);
    await tester.pump();
    await gesture.moveBy(const Offset(-45, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump();
    check(fixture.controller.selection).equals(before);
    check(fixture.focus.hasFocus).isFalse;
    check(tester.testTextInput.hasAnyClients).isFalse;
  });

  _androidTest('accepted long press selects and focuses the formula', (
    tester,
  ) async {
    final fixture = _Fixture(r'\frac{1}{2}+x');
    await fixture.show(tester, width: 220);
    final box = fixture.box(tester);
    final target = box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: 0)).center + const Offset(8, 0),
    );
    final gesture = await tester.startGesture(target);
    await tester.pump(kLongPressTimeout);
    await gesture.up();
    await tester.pump();
    await tester.pump();
    check(fixture.focus.hasFocus).isTrue;
    check(fixture.controller.selectedLatex).equals(r'\frac{1}{2}');
    check(tester.testTextInput.hasAnyClients).isTrue;
  });

  _androidTest('mouse press still focuses the field immediately', (
    tester,
  ) async {
    final fixture = _Fixture('x+1');
    await fixture.show(tester, width: 220);
    final target = tester.getCenter(find.byType(RenderMathEditable));
    final mouse = await tester.startGesture(
      target,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    check(fixture.focus.hasFocus).isTrue;
    await mouse.up();
    await tester.pump();
    check(tester.testTextInput.hasAnyClients).isTrue;
  });
}
