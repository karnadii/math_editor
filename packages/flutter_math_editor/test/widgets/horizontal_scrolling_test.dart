import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

/// A single line long enough to overflow a 120px-wide field.
String _longLatex() => List<String>.generate(64, (_) => 'x').join(' + ');

Widget _field(
  MathEditingController controller, {
  FocusNode? focusNode,
  bool readOnly = false,
  InputDecoration decoration = const InputDecoration(),
}) => MaterialApp(
  home: Scaffold(
    body: SizedBox(
      width: 120,
      child: MathField(
        key: const Key('field'),
        controller: controller,
        focusNode: focusNode,
        readOnly: readOnly,
        decoration: decoration,
      ),
    ),
  ),
);

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

ScrollController _scroll(WidgetTester tester) => tester
    .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
    .controller!;

Future<void> _pumpScroll(WidgetTester tester) async {
  // One frame runs the coalesced post-frame callback; the next settles the
  // scroll position's listeners without needing pumpAndSettle (the caret blink
  // ticker repeats and would keep that helper waiting forever).
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('overflowing expression scrolls to keep the caret visible', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _longLatex());
    final focusNode = FocusNode();
    await tester.pumpWidget(_field(controller, focusNode: focusNode));

    // The field starts at the beginning of the content.
    check(_scroll(tester).offset).equals(0.0);

    focusNode.requestFocus();
    await tester.pump();

    // Caret at the start keeps (or restores) the beginning of the content.
    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await _pumpScroll(tester);
    check(_scroll(tester).offset).equals(0.0);

    final box = _box(tester);
    final rootBefore = box.root;
    final boxBefore = box;

    // Walk the caret to the end with real arrow navigation.
    final end = controller.document.root.length;
    for (var i = 0; i < end; i++) {
      controller.moveCursor(TraversalDirection.right);
    }
    await _pumpScroll(tester);

    check(controller.selection.extent.offset).equals(end);
    check(_scroll(tester).offset > 0).isTrue;

    // The end caret lies inside the visible window.
    final scroll = _scroll(tester);
    final caret = box.hitMap.caretRect(controller.selection.extent);
    check(caret.left - scroll.offset >= 0).isTrue;
    check(caret.right - scroll.offset <= scroll.position.viewportDimension)
        .isTrue;

    // Scrolling never re-lowers the box tree or replaces the render box.
    check(identical(box.root, rootBefore)).isTrue;
    check(identical(_box(tester), boxBefore)).isTrue;

    // Moving back to the start returns the viewport near zero.
    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await _pumpScroll(tester);
    check(_scroll(tester).offset >= 0).isTrue;
    check(_scroll(tester).offset < 1.0).isTrue;
    check(identical(_box(tester).root, rootBefore)).isTrue;
  });

  testWidgets('focus reveals the caret in a prefilled overflow', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _longLatex());
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(_field(controller, focusNode: focusNode));

    check(controller.selection.extent.offset)
        .equals(controller.document.root.length);
    check(_scroll(tester).offset).equals(0);

    focusNode.requestFocus();
    await _pumpScroll(tester);

    check(_scroll(tester).offset).isGreaterThan(0);
    final scroll = _scroll(tester);
    final caret = _box(tester).hitMap.caretRect(controller.selection.extent);
    check(caret.right - scroll.offset <= scroll.position.viewportDimension)
        .isTrue;
  });

  testWidgets('a touch drag scrolls without moving the caret', (tester) async {
    final controller = MathEditingController(initialLatex: _longLatex());
    await tester.pumpWidget(_field(controller));
    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await _pumpScroll(tester);
    await tester.pump(const Duration(milliseconds: 300));
    final before = controller.selection;
    final scrollable = find.byType(SingleChildScrollView);

    final gesture = await tester.startGesture(tester.getCenter(scrollable));
    // The first move wins the arena for the scrollable; the second applies
    // the drag delta after it has accepted.
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump();

    check(_scroll(tester).offset).isGreaterThan(0);
    check(controller.selection).equals(before);
    final scrollbar = tester.widget<Scrollbar>(find.byType(Scrollbar));
    check(scrollbar.thumbVisibility ?? false).isTrue;
    final painters = tester
        .widgetList<CustomPaint>(
          find.byWidgetPredicate(
            (widget) =>
                widget is CustomPaint &&
                widget.foregroundPainter is ScrollbarPainter,
          ),
        )
        .map((widget) => widget.foregroundPainter! as ScrollbarPainter)
        .toList();
    final painter = painters.single;
    check(painter.fadeoutOpacityAnimation.value).equals(1);
  });

  testWidgets('the overflow scrollbar thumb is lowered clear of the formula '
      'without changing decorated layout', (tester) async {
    final controller = MathEditingController(
      initialLatex: r'\frac{a}{b}+' + _longLatex(),
    );
    await tester.pumpWidget(
      _field(
        controller,
        decoration: const InputDecoration(
          labelText: 'Expression',
          border: OutlineInputBorder(),
          filled: true,
        ),
      ),
    );
    // The metrics announcement fades the thumb in on the frame after layout.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 400));

    final formula = tester.getRect(find.byType(RenderMathEditable));
    final viewport = tester.getRect(find.byType(SingleChildScrollView));
    final field = tester.getRect(find.byType(InputDecorator));
    final label = tester.getRect(find.text('Expression'));

    // InputDecorator keeps its own content padding: the formula's geometry,
    // the floating label and the hint all sit exactly where Material puts them.
    check(formula.top - viewport.top).isCloseTo(0, 0.5);
    check(viewport.bottom - formula.bottom).isCloseTo(0, 0.5);
    check(formula.top - label.bottom)
        .isCloseTo(field.bottom - formula.bottom, 0.5);

    // The thumb is drawn below the viewport, in the decorator's bottom
    // padding: clear of the glyphs but still inside the field border.
    final painter = tester
        .widgetList<CustomPaint>(
          find.byWidgetPredicate(
            (widget) =>
                widget is CustomPaint &&
                widget.foregroundPainter is ScrollbarPainter,
          ),
        )
        .map((widget) => widget.foregroundPainter! as ScrollbarPainter)
        .single;
    check(painter.fadeoutOpacityAnimation.value).equals(1);
    check(painter.crossAxisMargin).isCloseTo(-9, 0.5);
    check(field.bottom - (viewport.bottom - painter.crossAxisMargin))
        .isCloseTo(5, 0.5);
  });

  testWidgets('a focused empty field keeps its hint on the content line', (
    tester,
  ) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      _field(
        MathEditingController(),
        focusNode: focusNode,
        decoration: const InputDecoration(
          labelText: 'Expression',
          hintText: 'Enter a math expression',
          border: OutlineInputBorder(),
          filled: true,
        ),
      ),
    );
    focusNode.requestFocus();
    await tester.pump(const Duration(milliseconds: 300));

    final field = tester.getRect(find.byType(InputDecorator));
    final hint = tester.getRect(find.text('Enter a math expression'));
    check(hint.top - field.top).isCloseTo(14, 0.5);
    check(field.bottom - hint.bottom).isCloseTo(14, 0.5);
  });

  testWidgets('empty document scrolls without exceptions', (tester) async {
    final controller = MathEditingController();
    final focusNode = FocusNode();
    await tester.pumpWidget(_field(controller, focusNode: focusNode));
    focusNode.requestFocus();
    await tester.pump();

    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await _pumpScroll(tester);
    controller.moveCursor(TraversalDirection.right);
    controller.moveCursor(TraversalDirection.left);
    await _pumpScroll(tester);

    check(_scroll(tester).offset).equals(0.0);
    check(_scroll(tester).position.maxScrollExtent).equals(0.0);
  });

  testWidgets(
    'readOnly field keeps pointer selection and scrolls on navigation',
    (tester) async {
      final controller = MathEditingController(initialLatex: _longLatex());
      final focusNode = FocusNode();
      await tester.pumpWidget(
        _field(controller, focusNode: focusNode, readOnly: true),
      );
      focusNode.requestFocus();
      await tester.pump();

      // Pointer selection stays live for a read-only field: selecting does not
      // mutate the document. The nearest detector is the gesture
      // wrapper.
      final gesture = tester.widget<GestureDetector>(
        find.ancestor(
          of: find.byType(RenderMathEditable),
          matching: find.byType(GestureDetector),
        ),
      );
      check(gesture.onTapDown).isNotNull;
      final before = controller.latex;
      final box = tester.renderObject<RenderMathEditableBox>(
        find.byType(RenderMathEditable),
      );
      final hit = box.hitMap.hitBoxes.first;
      await tester.tapAt(
        box.localToGlobal(Offset(hit.rect.left + 1, hit.rect.center.dy)),
      );
      await tester.pump();
      check(controller.selection.isCollapsed).isTrue;
      check(controller.latex).equals(before);

      // Keyboard caret movement still scrolls to reveal the caret.
      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await _pumpScroll(tester);
      controller.selection = MathSelection.collapsed(
        MathPosition(offset: controller.document.root.length),
      );
      await _pumpScroll(tester);
      check(_scroll(tester).offset > 0).isTrue;

      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await _pumpScroll(tester);
      check(_scroll(tester).offset < 1.0).isTrue;
    },
  );
}
