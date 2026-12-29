/// Opt-in hardware comma acceptance.
///
/// A comma is also a function-argument, coordinate and matrix separator, so
/// turning a typed comma into a decimal point is a separate, off-by-default
/// policy. It only applies when the caret makes the comma unambiguous.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/slot_path.dart' show slotAtPath;
import 'package:test/test.dart';

/// A state with the caret at [offset] of the slot at [path].
EditorState _state(String latex, {List<SlotSegment> path = const [], int? at}) {
  final document = LatexCodec.decode(latex);
  final slot = slotAtPath(document, path);
  return EditorState(
    document: document,
    selection: MathSelection.collapsed(
      MathPosition(slotPath: path, offset: at ?? slot.length),
    ),
  );
}

/// The id of the first node of type [T] in the document's root slot.
String _idOf<T extends MathNode>(MathDocument document) =>
    document.root.children.whereType<T>().first.id;

void main() {
  group('policy', () {
    test('comma acceptance is off by default and in the calculator preset', () {
      check(MathConstructPolicy.all.acceptDecimalComma).isFalse;
      check(MathConstructPolicy.calculator.acceptDecimalComma).isFalse;
    });

    test('copyWith can turn it on and off', () {
      final on = MathConstructPolicy.all.copyWith(acceptDecimalComma: true);
      check(on.acceptDecimalComma).isTrue;
      check(on.copyWith(acceptDecimalComma: false).acceptDecimalComma).isFalse;
      // Other flags stay independent.
      check(on.allowChemistry).isTrue;
    });
  });

  group('unambiguous contexts', () {
    test('after a digit at the root', () {
      check(SmartInput.isUnambiguousDecimalComma(_state('1'))).isTrue;
    });

    test('inside a fraction or script slot', () {
      final fraction = _state(r'\frac{1}{2}');
      final id = _idOf<FractionNode>(fraction.document);
      check(
        SmartInput.isUnambiguousDecimalComma(
          _state(
            r'\frac{1}{2}',
            path: <SlotSegment>[SlotSegment(id, 0)],
            at: 1,
          ),
        ),
      ).isTrue;
      final script = _state('x^{1}');
      final scriptId = _idOf<ScriptNode>(script.document);
      check(
        SmartInput.isUnambiguousDecimalComma(
          _state('x^{1}', path: <SlotSegment>[SlotSegment(scriptId, 0)], at: 1),
        ),
      ).isTrue;
    });
  });

  group('ambiguous contexts stay commas', () {
    test('not after a digit', () {
      check(SmartInput.isUnambiguousDecimalComma(_state('x'))).isFalse;
      check(SmartInput.isUnambiguousDecimalComma(_state(r'\alpha'))).isFalse;
      check(SmartInput.isUnambiguousDecimalComma(_state('1+'))).isFalse;
    });

    test('inside a plain parenthesis (coordinates, arguments)', () {
      check(SmartInput.isUnambiguousDecimalComma(_state('(1'))).isFalse;
      check(
        SmartInput.isUnambiguousDecimalComma(_state(r'\left(1\right)')),
      ).isFalse;
    });

    test('inside a function argument list', () {
      check(
        SmartInput.isUnambiguousDecimalComma(_state(r'\operatorname{mod}(1')),
      ).isFalse;
    });

    test('inside a matrix cell', () {
      final state = _state(r'\begin{pmatrix}1\end{pmatrix}');
      final id = _idOf<MatrixNode>(state.document);
      check(
        SmartInput.isUnambiguousDecimalComma(
          _state(
            r'\begin{pmatrix}1\end{pmatrix}',
            path: <SlotSegment>[SlotSegment(id, 0)],
            at: 1,
          ),
        ),
      ).isFalse;
    });

    test('inside a text body', () {
      final state = _state(r'\text{1}');
      final id = _idOf<TextNode>(state.document);
      check(
        SmartInput.isUnambiguousDecimalComma(
          _state(r'\text{1}', path: <SlotSegment>[SlotSegment(id, 0)], at: 1),
        ),
      ).isFalse;
    });

    test('a number run that already has a decimal point', () {
      check(SmartInput.isUnambiguousDecimalComma(_state('1.2'))).isFalse;
    });

    test('a decimal point anywhere right of the caret blocks acceptance', () {
      // After the `1` in `12.34` a comma must stay a comma; accepting it as
      // a decimal point would build `1.2.34`.
      check(
        SmartInput.isUnambiguousDecimalComma(_state('12.34', at: 1)),
      ).isFalse;
      check(
        SmartInput.isUnambiguousDecimalComma(_state('12.34', at: 4)),
      ).isFalse;
    });

    test('a non-collapsed selection', () {
      final document = LatexCodec.decode('12');
      final state = EditorState(
        document: document,
        selection: MathSelection(
          base: MathPosition(slotPath: <SlotSegment>[], offset: 0),
          extent: MathPosition(slotPath: <SlotSegment>[], offset: 2),
        ),
      );
      check(SmartInput.isUnambiguousDecimalComma(state)).isFalse;
    });
  });
}
