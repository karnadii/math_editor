/// Raw public selections are normalized only when an edit needs one slot.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

EditorState _rawState({required bool backward}) {
  final document = LatexCodec.decode(
    r'\frac{a}{b}\sqrt{c}',
    ids: SequentialIdGenerator(start: 1),
  );
  final fraction = document.root.children[0] as FractionNode;
  final radical = document.root.children[1] as RadicalNode;
  final numeratorEnd = MathPosition(
    slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
    offset: fraction.numerator.length,
  );
  final radicandEnd = MathPosition(
    slotPath: <SlotSegment>[SlotSegment(radical.id, 0)],
    offset: radical.radicand.length,
  );
  return EditorState(
    document: document,
    selection: MathSelection(
      base: backward ? radicandEnd : numeratorEnd,
      extent: backward ? numeratorEnd : radicandEnd,
    ),
  );
}

void main() {
  for (final backward in <bool>[false, true]) {
    final label = backward ? 'backward' : 'forward';

    group('raw $label cross-slot selection', () {
      test('normalizes to the whole top-level range only on demand', () {
        final state = _rawState(backward: backward);
        final normalized = state.selection.normalized(state.document);

        check(normalized.base.slotPath).isEmpty;
        check(normalized.extent.slotPath).isEmpty;
        check(normalized.base.offset).equals(backward ? 2 : 0);
        check(normalized.extent.offset).equals(backward ? 0 : 2);
        check(state.selection.base.slotPath).isNotEmpty;
        check(state.selection.extent.slotPath).isNotEmpty;
      });

      test('insert replaces the normalized range', () {
        final state = _rawState(backward: backward);
        final inserted = EditorActions.insertSymbol(
          state,
          'x',
          ids: SequentialIdGenerator(start: 100),
        );

        check(inserted.document.toLatex()).equals('x');
        check(
          inserted.selection,
        ).equals(MathSelection.collapsed(MathPosition(offset: 1)));
        check(state.document.toLatex()).equals(r'\frac{a}{b}\sqrt{c}');
      });

      test('fraction wrapping consumes the normalized range', () {
        final state = _rawState(backward: backward);
        final wrapped = SmartInput.wrapTermInFraction(
          state,
          ids: SequentialIdGenerator(start: 100),
        );

        check(
          wrapped.document.toLatex(),
        ).equals(r'\frac{\frac{a}{b}\sqrt{c}}{}');
        final fraction = wrapped.document.root.children.single as FractionNode;
        check(wrapped.selection.extent).equals(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
            offset: 0,
          ),
        );
      });

      test('Backspace and Delete remove the normalized range', () {
        final state = _rawState(backward: backward);
        final backwardDelete = EditorActions.deleteBackward(state);
        final smartBackwardDelete = SmartInput.backspace(state);
        final forwardDelete = EditorActions.deleteForward(state);

        check(backwardDelete.document.toLatex()).equals('');
        check(smartBackwardDelete.document.toLatex()).equals('');
        check(forwardDelete.document.toLatex()).equals('');
        check(
          backwardDelete.selection,
        ).equals(MathSelection.collapsed(MathPosition(offset: 0)));
        check(
          forwardDelete.selection,
        ).equals(MathSelection.collapsed(MathPosition(offset: 0)));
      });

      test('selectedNodes returns the normalized whole structures', () {
        final state = _rawState(backward: backward);
        final selected = EditorActions.selectedNodes(state);

        check(
          selected.map((node) => node.id),
        ).deepEquals(state.document.root.children.map((node) => node.id));
      });

      test('script attachment uses the later normalized endpoint', () {
        final state = _rawState(backward: backward);
        final scripted = SmartInput.applyScript(
          state,
          superscript: true,
          ids: SequentialIdGenerator(start: 100),
        );

        check(scripted.document.root.length).equals(3);
        check(scripted.document.root.children.last).isA<ScriptNode>();
        check(scripted.document.toLatex()).equals(r'\frac{a}{b}\sqrt{c}^{}');
      });
    });
  }
}
