import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathPosition, MathSelection, SlotSegment;

import '../support/selection_grips.dart';

/// Models a host whose last locally copied text is stale after an external
/// clear; only the asynchronous platform read can establish availability.
final class _ExternallyClearedClipboard extends MathClipboard {
  String? mirror = 'stale';
  String? platformText;

  @override
  String? read() => mirror;

  @override
  void write(String text) => mirror = text;

  @override
  void clear() => mirror = null;

  @override
  Future<void> setPlainText(String text) async {
    mirror = text;
    platformText = text;
  }

  @override
  Future<String?> getPlainText() async => platformText;
}

Widget _field(MathEditingController controller, {MathClipboard? clipboard}) =>
    MaterialApp(
      home: Scaffold(
        body: MathField(
          key: const Key('field'),
          controller: controller,
          clipboard: clipboard,
          autofocus: true,
        ),
      ),
    );

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

Future<void> _select(
  WidgetTester tester,
  MathEditingController controller, {
  int base = 0,
  required int extent,
}) async {
  // The context toolbar is a touch affordance for a focused field.
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  controller.selection = MathSelection(
    base: MathPosition(offset: base),
    extent: MathPosition(offset: extent),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a non-collapsed selection shows two handles and a toolbar', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab+cd');
    await tester.pumpWidget(_field(controller));
    await _select(tester, controller, extent: 2);

    expect(find.byKey(mathSelectionBaseHandleKey), findsOneWidget);
    expect(find.byKey(mathSelectionExtentHandleKey), findsOneWidget);
    // A stem and a grip at each end.
    expect(find.byType(CompositedTransformFollower), findsNWidgets(4));
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
  });

  testWidgets('a collapsed selection shows no handles or toolbar', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));
    await tester.pump();
    await tester.pump();

    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(find.byKey(mathSelectionBaseHandleKey), findsNothing);
    expect(find.byKey(mathSelectionExtentHandleKey), findsNothing);
  });

  testWidgets('long-press on an empty field offers Paste from the clipboard', (
    tester,
  ) async {
    // With a collapsed caret (empty field) no toolbar ever showed,
    // so clipboard content could not be pasted by touch at all.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController();
    final clipboard = InMemoryMathClipboard(initialText: 'x');
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await tester.pump();
    await tester.pump();
    expect(find.text('Paste'), findsNothing);

    final box = _box(tester);
    await tester.longPressAt(
      box.localToGlobal(box.hitMap.caretRect(MathPosition(offset: 0)).center),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Cut'), findsNothing);
    expect(find.text('Select all'), findsNothing);
    expect(find.byKey(mathSelectionBaseHandleKey), findsNothing);

    await tester.tap(find.text('Paste'));
    await tester.pump();
    await tester.pump();

    check(controller.latex).equals('x');
    expect(find.text('Paste'), findsNothing);
  });

  testWidgets('external clipboard clear must not offer stale Paste', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    final clipboard = _ExternallyClearedClipboard();
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await tester.pump();
    final box = _box(tester);
    final caret = box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: 0)).center,
    );

    await tester.longPressAt(caret);
    await tester.pump();
    await tester.pump();
    expect(find.text('Paste'), findsNothing);
    check(controller.latex).equals('');

    // A later platform copy is usable, even with the old mirror still present.
    clipboard.platformText = 'x';
    await tester.longPressAt(caret);
    await tester.pump();
    await tester.pump();
    expect(find.text('Paste'), findsOneWidget);
    await tester.tap(find.text('Paste'));
    await tester.pump();
    await tester.pump();
    check(controller.latex).equals('x');
  });

  testWidgets('a same-position tap dismisses the collapsed Paste toolbar', (
    tester,
  ) async {
    // The tap reproduces the collapsed selection,
    // so no selection-change repaint fires; dismissal must come from the
    // interaction itself.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController();
    final clipboard = InMemoryMathClipboard(initialText: 'x');
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await tester.pump();
    await tester.pump();

    final box = _box(tester);
    final caretCenter = box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: 0)).center,
    );
    await tester.longPressAt(caretCenter);
    await tester.pump();
    await tester.pump();
    expect(find.text('Paste'), findsOneWidget);

    await tester.tapAt(caretCenter);
    await tester.pump();
    await tester.pump();

    expect(find.text('Paste'), findsNothing);
    check(controller.latex).equals('');
  });

  testWidgets('a read-only empty field never offers Paste', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController();
    final clipboard = InMemoryMathClipboard(initialText: 'x');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MathField(
            controller: controller,
            clipboard: clipboard,
            autofocus: true,
            readOnly: true,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final box = _box(tester);
    await tester.longPressAt(
      box.localToGlobal(box.hitMap.caretRect(MathPosition(offset: 0)).center),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Paste'), findsNothing);
    check(controller.latex).equals('');
  });

  testWidgets('long-press on an empty field with an empty clipboard shows '
      'no toolbar', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController();
    final clipboard = InMemoryMathClipboard();
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await tester.pump();
    await tester.pump();

    final box = _box(tester);
    await tester.longPressAt(
      box.localToGlobal(box.hitMap.caretRect(MathPosition(offset: 0)).center),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(find.text('Paste'), findsNothing);
  });

  testWidgets('dragging the extent handle moves only the extent', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    await _select(tester, controller, extent: 2);

    final target = box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: 1)).center,
    );
    await dragGripTo(
      tester,
      mathSelectionExtentHandleKey,
      target,
      selection: controller.selection,
    );

    check(controller.selection.base).equals(MathPosition(offset: 0));
    check(controller.selection.extent).equals(MathPosition(offset: 1));
  });

  testWidgets('dragging the base handle moves only the base', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    await _select(tester, controller, extent: 2);

    final target = box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: 1)).center,
    );
    await dragGripTo(
      tester,
      mathSelectionBaseHandleKey,
      target,
      selection: controller.selection,
    );

    check(controller.selection.extent).equals(MathPosition(offset: 2));
    check(controller.selection.base).equals(MathPosition(offset: 1));
  });

  testWidgets('dragging the extent handle across slots keeps the raw target', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final fraction = controller.document.root.children.single as FractionNode;
    await _select(tester, controller, extent: 1);
    final target = MathPosition(
      slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
      offset: 1,
    );

    await dragGripTo(
      tester,
      mathSelectionExtentHandleKey,
      box.localToGlobal(box.hitMap.caretRect(target).center),
      selection: controller.selection,
    );

    check(controller.selection.base).equals(MathPosition(offset: 0));
    check(controller.selection.extent).equals(target);
  });

  testWidgets('dragging the base handle across slots keeps the raw target', (
    tester,
  ) async {
    final controller = MathEditingController(
      initialLatex: r'\frac{abcdefgh}{ij}',
    );
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final fraction = controller.document.root.children.single as FractionNode;
    await _select(tester, controller, extent: 1);
    final target = MathPosition(
      slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
      offset: fraction.numerator.length,
    );
    final targetPoint = box.localToGlobal(box.hitMap.caretRect(target).center);
    check(box.hitMap.resolveTap(box.globalToLocal(targetPoint))).equals(target);

    await dragGripTo(
      tester,
      mathSelectionBaseHandleKey,
      targetPoint,
      selection: controller.selection,
    );

    check(controller.selection.base).equals(target);
    check(controller.selection.extent).equals(MathPosition(offset: 1));
  });

  testWidgets('toolbar offers cut, copy, paste and select all', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));
    await _select(tester, controller, extent: 2);

    expect(find.text('Cut'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
  });

  testWidgets('a read-only range selection offers only Copy and Select all', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = InMemoryMathClipboard(initialText: 'x');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MathField(
            controller: controller,
            clipboard: clipboard,
            autofocus: true,
            readOnly: true,
          ),
        ),
      ),
    );
    await _select(tester, controller, extent: 2);

    expect(find.text('Cut'), findsNothing);
    expect(find.text('Paste'), findsNothing);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    check(controller.latex).equals('ab');
  });

  testWidgets('the copy button copies and keeps the selection', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = InMemoryMathClipboard();
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await _select(tester, controller, extent: 2);

    await tester.tap(find.text('Copy'));
    await tester.pump();

    check(clipboard.text).equals('ab');
    check(controller.latex).equals('ab');
    check(controller.selectedLatex).equals('ab');
  });

  testWidgets('the cut button copies, then deletes', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = InMemoryMathClipboard();
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await _select(tester, controller, extent: 2);

    await tester.tap(find.text('Cut'));
    await tester.pump();

    check(clipboard.text).equals('ab');
    check(controller.latex).equals('');
  });

  testWidgets('the paste button replaces the selection', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = InMemoryMathClipboard(initialText: r'x');
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await _select(tester, controller, extent: 2);

    await tester.tap(find.text('Paste'));
    await tester.pump();
    await tester.pump();

    check(controller.latex).equals('x');
  });

  testWidgets('the select-all button selects the whole document', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));
    await _select(tester, controller, extent: 1);

    await tester.tap(find.text('Select all'));
    await tester.pump();

    check(controller.selection.base).equals(MathPosition(offset: 0));
    check(controller.selection.extent).equals(MathPosition(offset: 2));
  });

  testWidgets('cross-slot handles land at valid caret rects', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}+c');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);

    HitBox atomInSlot(int slot) => box.hitMap.hitBoxes.firstWhere(
      (hit) =>
          !hit.ref.isRoot &&
          hit.ref.slotIndex == null &&
          hit.position.slotPath.length == 1 &&
          hit.position.slotPath.first.slotIndex == slot,
    );
    final numerator = atomInSlot(0);
    final denominator = atomInSlot(1);
    controller.selection = MathSelection(
      base: numerator.position,
      extent: denominator.position,
    );
    await tester.pump();
    await tester.pump();

    final baseRect = box.hitMap.caretRect(controller.selection.base);
    final extentRect = box.hitMap.caretRect(controller.selection.extent);
    final followers = tester
        .widgetList<CompositedTransformFollower>(
          find.byType(CompositedTransformFollower),
        )
        .toList();
    // Two stems, then two grips, all on their own caret.
    check(followers.length).equals(4);
    for (final (index, rect) in <Rect>[baseRect, extentRect].indexed) {
      check(followers[index].offset.dx).equals(rect.left - 1);
      check(followers[index].offset.dy).isLessOrEqual(rect.top);
      check(followers[index + 2].offset.dy).isGreaterOrEqual(rect.bottom);
    }
    for (final rect in <Rect>[baseRect, extentRect]) {
      check(rect.left.isFinite).isTrue;
      check(rect.top.isFinite).isTrue;
      check(rect.right.isFinite).isTrue;
      check(rect.bottom.isFinite).isTrue;
      check(rect.height > 0).isTrue;
    }
  });
}
