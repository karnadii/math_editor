/// Touch selection: the grips and the toolbar stay off the formula.
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_math_editor/src/widgets/math_field_gestures.dart'
    show MathFieldClock;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

/// One field in the middle of the screen, with the test's own clock.
class _Field {
  _Field(String latex)
    : controller = MathEditingController(initialLatex: latex) {
    addTearDown(controller.dispose);
  }

  final MathEditingController controller;
  DateTime now = DateTime(2026);

  Future<void> show(WidgetTester tester, {double? width}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width ?? 300,
              child: MathFieldClock(
                now: () => now,
                child: MathField(
                  controller: controller,
                  autofocus: true,
                  clipboard: InMemoryMathClipboard(),
                  keyboardType: MathKeyboardType.system,
                  style: const MathFieldStyle(fontSize: 24),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  RenderMathEditableBox box(WidgetTester tester) => tester
      .renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

  Rect formula(WidgetTester tester) {
    final render = box(tester);
    return render.localToGlobal(Offset.zero) & render.size;
  }

  Future<void> doubleTap(WidgetTester tester, Offset point) async {
    await tester.tapAt(point);
    now = now.add(const Duration(milliseconds: 60));
    await tester.tapAt(point);
    await tester.pump();
    await tester.pump();
  }

  Future<void> wait(WidgetTester tester) async {
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }
}

void _touchTest(String name, Future<void> Function(WidgetTester) body) {
  for (final platform in <TargetPlatform>[
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    testWidgets('$name (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}

void main() {
  const formulas = <String>[
    'x+1',
    '12345',
    r'\sin x',
    r'1+\frac{a}{b}',
    r'\frac{x+1}{2}+y^2',
    r'\sqrt{x+1}-3',
  ];

  _touchTest('a tap on what is selected puts the caret there', (tester) async {
    for (final latex in formulas) {
      final field = _Field(latex);
      await field.show(tester);
      final first = field.box(tester).hitMap.hitBoxes.first.rect;
      final point = field
          .box(tester)
          .localToGlobal(first.topLeft + const Offset(3, 6));
      await field.doubleTap(tester, point);
      check(field.controller.selection.isCollapsed, because: latex).isFalse;
      await field.wait(tester);
      await tester.tapAt(point);
      await tester.pump();
      check(field.controller.selection.isCollapsed, because: latex).isTrue;
      check(field.controller.latex, because: latex).equals(latex);
      await tester.pumpWidget(const SizedBox());
    }
  });

  _touchTest('neither the toolbar nor a grip covers the formula', (
    tester,
  ) async {
    for (final latex in formulas) {
      final field = _Field(latex);
      await field.show(tester);
      field.controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      );
      await tester.pump();
      await tester.pump();
      final formula = field.formula(tester);
      final toolbar = tester.getRect(find.text('Copy'));
      check(toolbar.bottom, because: latex).isLessOrEqual(formula.top);
      final selected = field
          .box(tester)
          .hitMap
          .selectionRects(field.controller.selection)
          .map((rect) => rect.shift(formula.topLeft));
      for (final grip in <Key>[
        mathSelectionBaseHandleKey,
        mathSelectionExtentHandleKey,
      ]) {
        final rect = tester.getRect(find.byKey(grip));
        for (final part in selected) {
          check(
            rect.top,
            because: '$latex $grip',
          ).isGreaterOrEqual(part.bottom - 0.01);
        }
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  _touchTest('two grips on one narrow letter stay apart', (tester) async {
    final field = _Field('i+1');
    await field.show(tester);
    field.controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );
    await tester.pump();
    await tester.pump();
    final base = tester.getRect(find.byKey(mathSelectionBaseHandleKey));
    final extent = tester.getRect(find.byKey(mathSelectionExtentHandleKey));
    check(base.right).isLessOrEqual(extent.left + 0.01);

    // Reversed ends: the base is on the right now, and so is its grip.
    field.controller.selection = MathSelection(
      base: MathPosition(offset: 1),
      extent: MathPosition(offset: 0),
    );
    await tester.pump();
    await tester.pump();
    check(tester.getRect(find.byKey(mathSelectionExtentHandleKey)).right)
        .isLessOrEqual(
          tester.getRect(find.byKey(mathSelectionBaseHandleKey)).left + 0.01,
        );
  });

  _touchTest('one drag moves an end step by step and past the other end', (
    tester,
  ) async {
    final field = _Field('abcdef');
    await field.show(tester);
    field.controller.selection = MathSelection(
      base: MathPosition(offset: 2),
      extent: MathPosition(offset: 4),
    );
    await tester.pump();
    await tester.pump();
    double caret(int offset) =>
        field.box(tester).hitMap.caretRect(MathPosition(offset: offset)).left;
    final finger = tester.getCenter(find.byKey(mathSelectionExtentHandleKey));
    final from = caret(4);
    final gesture = await tester.startGesture(finger);
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    // Over the base (2) nothing happens, and the drag goes on.
    for (final (to, extent) in <(int, int)>[
      (5, 5),
      (6, 6),
      (3, 3),
      (2, 3),
      (1, 1),
      (0, 0),
      (6, 6),
    ]) {
      await gesture.moveTo(finger + Offset(caret(to) - from, 0));
      await tester.pump();
      await tester.pump();
      check(field.controller.selection, because: 'finger at caret $to').equals(
        MathSelection(
          base: MathPosition(offset: 2),
          extent: MathPosition(offset: extent),
        ),
      );
      check(
        find.text('Copy').evaluate(),
        because: 'the toolbar steps aside',
      ).isEmpty;
    }
    await gesture.up();
    await tester.pump();
    check(find.text('Copy').evaluate()).length.equals(1);
  });

  _touchTest('the toolbar points at the part of a long formula in view', (
    tester,
  ) async {
    final field = _Field(List<String>.generate(40, (i) => 'x$i').join('+'));
    await field.show(tester, width: 200);
    field.controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: field.controller.document.root.length),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final overlay = tester.widget<AdaptiveTextSelectionToolbar>(
      find.byType(AdaptiveTextSelectionToolbar),
    );
    final view = tester.getRect(find.byType(MathField));
    check(overlay.anchors.primaryAnchor.dx).isGreaterOrEqual(view.left);
    check(overlay.anchors.primaryAnchor.dx).isLessOrEqual(view.right);
  });
}
