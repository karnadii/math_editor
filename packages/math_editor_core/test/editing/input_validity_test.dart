import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

EditorState _empty() => EditorState(
  document: MathDocument(),
  selection: MathSelection.collapsed(MathPosition(offset: 0)),
);

/// Mirrors `MathEditingController.typeCharacter`: smart rules first, then the
/// canonical symbol insertion for ordinary characters. A space is never a math
/// symbol; text mode inserts real spaces through `typeTextAware`.
EditorState _type(EditorState state, String character, IdGenerator ids) {
  if (character == ' ') return state;
  final smart = SmartInput.applyCharacter(state, character, ids: ids);
  return smart != state
      ? smart
      : EditorActions.insertSymbol(state, character, ids: ids);
}

void main() {
  group('typed character validity', () {
    test('every printable ASCII character produces decodable LaTeX', () {
      for (var code = 0x20; code <= 0x7e; code++) {
        final character = String.fromCharCode(code);
        final state = _type(
          _empty(),
          character,
          SequentialIdGenerator(start: 1),
        );
        final latex = state.document.toLatex();
        check(
          () => mathDocumentFromLatex(latex),
          because: 'U+${code.toRadixString(16)} $character -> $latex',
        ).returnsNormally();
        if (character == ' ') {
          check(
            state.document.root.children,
            because: 'space is not a math symbol',
          ).isEmpty;
          check(state.document.toLatex(), because: 'space').equals('');
          continue;
        }
        check(
          state.document.root.children,
          because: 'U+${code.toRadixString(16)} $character -> $latex',
        ).isNotEmpty;
        check(
          mathDocumentFromLatex(latex).root.children,
          because: 'U+${code.toRadixString(16)} $character -> $latex',
        ).isNotEmpty;
      }
    });

    test('special characters use their escaped canonical spelling', () {
      const cases = <String, String>{
        '#': r'\#',
        r'$': r'\$',
        '&': r'\&',
        '}': r'\}',
        '%': r'\%',
        '~': r'\sim',
      };
      for (final entry in cases.entries) {
        final state = _type(
          _empty(),
          entry.key,
          SequentialIdGenerator(start: 1),
        );
        check(state.document.toLatex(), because: entry.key).equals(entry.value);
      }
    });

    test('percent does not truncate the rest of the document', () {
      var state = _empty();
      final ids = SequentialIdGenerator(start: 1);
      for (final character in <String>['a', '%', 'b']) {
        state = _type(state, character, ids);
      }
      final latex = state.document.toLatex();
      check(latex).contains(r'\%');
      final decoded = mathDocumentFromLatex(latex);
      check(decoded.root.children.length).equals(3);
    });

    test('tilde reloads as a relation, not a spacing command', () {
      var state = _empty();
      final ids = SequentialIdGenerator(start: 1);
      for (final character in <String>['a', '~', 'b']) {
        state = _type(state, character, ids);
      }
      final decoded = mathDocumentFromLatex(state.document.toLatex());
      check(decoded.root.children.length).equals(3);
      final middle = decoded.root.children[1] as SymbolNode;
      check(middle.value).equals(r'\sim');
      check(middle.kind).equals(SymbolKind.relation);
      check(state.document.toLatex().contains('nobreakspace')).isFalse;
    });

    test('unicode math characters canonicalize', () {
      const cases = <String, String>{
        '±': r'\pm',
        '≤': r'\le',
        '≥': r'\ge',
        // KaTeX reads `\ne` as `\neq`; the published spelling is the one that
        // survives a save and load.
        '≠': r'\neq',
        '≈': r'\approx',
        '·': r'\cdot',
        '°': r'\degree',
        '→': r'\to',
        'π': r'\pi',
        '∞': r'\infty',
        '×': r'\times',
        '÷': r'\div',
        '−': '-',
      };
      for (final entry in cases.entries) {
        final state = _type(
          _empty(),
          entry.key,
          SequentialIdGenerator(start: 1),
        );
        final latex = state.document.toLatex();
        check(latex, because: entry.key).equals(entry.value);
        check(
          mathDocumentFromLatex(latex).toLatex(),
          because: '$entry -> $latex',
        ).equals(latex);
      }
    });
  });
}
