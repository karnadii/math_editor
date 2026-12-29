import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

EditorState _state({String latex = 'x+1', int? offset}) {
  final document = mathDocumentFromLatex(latex, ids: SequentialIdGenerator());
  return EditorState(
    document: document,
    selection: MathSelection.collapsed(
      MathPosition(offset: offset ?? document.root.length),
    ),
  );
}

void main() {
  group('EditorState', () {
    test('compares structurally, including document and selection', () {
      check(_state()).equals(_state());
      check(_state().hashCode).equals(_state().hashCode);
    });

    test('a different selection makes two states unequal', () {
      check(_state(offset: 1) == _state(offset: 2)).isFalse;
    });

    test('a different document makes two states unequal', () {
      check(_state(latex: 'x+1') == _state(latex: 'x+2')).isFalse;
    });

    test('exposes its two immutable fields', () {
      final state = _state();
      check(state.document.root.length).equals(3);
      check(state.selection.isCollapsed).isTrue;
    });
  });
}
