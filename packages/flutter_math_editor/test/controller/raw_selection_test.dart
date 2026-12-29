/// Controller consumers preserve raw selections and normalize only for edits.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        FractionNode,
        MathPosition,
        MathSelection,
        RadicalNode,
        SlotSegment;

MathSelection _rawSelection(MathEditingController controller) {
  final fraction = controller.document.root.children[0] as FractionNode;
  final radical = controller.document.root.children[1] as RadicalNode;
  return MathSelection(
    base: MathPosition(
      slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
      offset: fraction.numerator.length,
    ),
    extent: MathPosition(
      slotPath: <SlotSegment>[SlotSegment(radical.id, 0)],
      offset: radical.radicand.length,
    ),
  );
}

void main() {
  test('selection and value assignment keep raw cross-slot endpoints', () {
    final controller = MathEditingController(
      initialLatex: r'\frac{a}{b}\sqrt{c}',
    );
    final raw = _rawSelection(controller);

    controller.selection = raw;
    check(controller.selection).equals(raw);
    check(controller.selection.normalized(controller.document)).equals(
      MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 2),
      ),
    );

    controller.value = EditorState(
      document: controller.document,
      selection: MathSelection(base: raw.extent, extent: raw.base),
    );
    check(controller.value.selection.base).equals(raw.extent);
    check(controller.value.selection.extent).equals(raw.base);
  });

  test(
    'selectedLatex, copy and cut use the normalized effective range',
    () async {
      final controller = MathEditingController(
        initialLatex: r'\frac{a}{b}\sqrt{c}',
      );
      final clipboard = InMemoryMathClipboard();
      final raw = _rawSelection(controller);
      controller.selection = raw;

      check(controller.selectedLatex).equals(r'\frac{a}{b}\sqrt{c}');
      await controller.copySelection(clipboard: clipboard);
      check(clipboard.read()).equals(r'\frac{a}{b}\sqrt{c}');
      check(controller.selection).equals(raw);
      check(controller.latex).equals(r'\frac{a}{b}\sqrt{c}');

      await controller.cutSelection(clipboard: clipboard);
      check(clipboard.read()).equals(r'\frac{a}{b}\sqrt{c}');
      check(controller.latex).equals('');
    },
  );

  test('insert and wrap consume the normalized range', () {
    final inserted = MathEditingController(
      initialLatex: r'\frac{a}{b}\sqrt{c}',
    );
    inserted.selection = _rawSelection(inserted);
    inserted.insertSymbol('x');
    check(inserted.latex).equals('x');

    final wrapped = MathEditingController(initialLatex: r'\frac{a}{b}\sqrt{c}');
    wrapped.selection = _rawSelection(wrapped);
    wrapped.wrapSelectionInFraction();
    check(wrapped.latex).equals(r'\frac{\frac{a}{b}\sqrt{c}}{}');
  });

  test('undo and redo restore raw selection snapshots exactly', () {
    final controller = MathEditingController(
      initialLatex: r'\frac{a}{b}\sqrt{c}',
    );
    final raw = _rawSelection(controller);
    controller.selection = raw;
    controller.insertSymbol('x');
    check(controller.latex).equals('x');

    controller.undo();
    check(controller.latex).equals(r'\frac{a}{b}\sqrt{c}');
    check(controller.selection).equals(raw);

    controller.redo();
    check(controller.latex).equals('x');
    check(controller.selection)
        .equals(MathSelection.collapsed(MathPosition(offset: 1)));
  });
}
