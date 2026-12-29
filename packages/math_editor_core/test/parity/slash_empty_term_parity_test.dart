/// The hardware `/` rule must put the caret in the NUMERATOR when
/// there is no term before it. Ported from the investigation probe group B
/// (`cursor_probe_test.dart`), with the expected-behaviour assertions kept
/// intact and `package:checks` used throughout.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/caret_order.dart';
import 'package:test/test.dart';

/// Simulates `MathEditingController.typeCharacter` without Flutter.
EditorState _typeChar(EditorState state, String character, IdGenerator ids) {
  final next = SmartInput.applyCharacter(state, character, ids: ids);
  if (next != state) return next;
  return EditorActions.insertSymbol(state, character, ids: ids);
}

EditorState _empty() => EditorState(
  document: const MathDocument(),
  selection: MathSelection.collapsed(MathPosition(offset: 0)),
);

EditorState _typed(String keys) {
  var state = _empty();
  final ids = SequentialIdGenerator(start: 1000);
  for (final character in keys.split('')) {
    state = switch (character) {
      '<' => EditorActions.moveLeft(state),
      '>' => EditorActions.moveRight(state),
      _ => _typeChar(state, character, ids),
    };
  }
  return state;
}

EditorState _decodedAtEnd(String latex) {
  final document = LatexCodec.decode(
    latex,
    ids: SequentialIdGenerator(start: 1),
  );
  return EditorState(
    document: document,
    selection: MathSelection.collapsed(
      MathPosition(offset: document.root.length),
    ),
  );
}

void main() {
  group('B. structure creation from typing', () {
    test('`/` with an empty term puts the caret in the NUMERATOR', () {
      // MathQuill/simpleclub: nothing to grab -> caret goes to the empty
      // numerator, not the denominator.
      final state = _typed('1+/');
      check(state.document.toLatex()).equals(r'1+\frac{}{}');
      final segment = state.selection.extent.slotPath.single;
      check(segment.slotIndex, because: 'caret slot (0=num,1=den)').equals(0);
    });

    test('`/` at the very start puts the caret in the numerator', () {
      final state = _typed('/');
      check(state.document.toLatex()).equals(r'\frac{}{}');
      check(state.selection.extent.slotPath.single.slotIndex).equals(0);
    });

    test('`/` grabs a digits run and a preceding power (unchanged)', () {
      check(_typed('2+12/').document.toLatex()).equals(r'2+\frac{12}{}');
      check(_typed('x^2>/').document.toLatex()).equals(r'\frac{x^2}{}');
      // A non-empty term still leaves the caret in the denominator.
      check(_typed('12/').selection.extent.slotPath.single.slotIndex).equals(1);
    });

    test('`/` after a function application grabs the function too', () {
      final next = _typeChar(
        _decodedAtEnd(r'3\sin x'),
        '/',
        SequentialIdGenerator(start: 500),
      );
      check(next.document.toLatex()).equals(r'\frac{3\sin x}{}');
    });

    test('`^` at slot start creates an orphan script (no base)', () {
      check(_typed('^2').document.toLatex()).equals(r'{}^2');
    });

    test('typing after leaving an exponent with Right goes to baseline', () {
      check(_typed('x^2>+1').document.toLatex()).equals('x^2+1');
    });

    test('a `/` caret is always a resolvable caret', () {
      for (final keys in <String>['/', '1+/', '12/', 'a+/', '(a+b)/']) {
        final state = _typed(keys);
        check(
          resolveCaret(state.document, state.selection.extent),
          because: keys,
        ).isNotNull;
      }
    });
  });
}
