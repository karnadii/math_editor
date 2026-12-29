/// Script break-out, relation completion and interval brackets.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathNode _sym(
  String id,
  String value, [
  SymbolKind kind = SymbolKind.variable,
]) => SymbolNode(id: id, value: value, kind: kind);

MathDocument _doc(List<MathNode> children) =>
    MathDocument(root: MathSlot(children));

EditorState _state(MathDocument document, {int offset = 0}) => EditorState(
  document: document,
  selection: MathSelection.collapsed(MathPosition(offset: offset)),
);

EditorState _at(MathDocument document, List<SlotSegment> path, int offset) =>
    EditorState(
      document: document,
      selection: MathSelection.collapsed(
        MathPosition(slotPath: path, offset: offset),
      ),
    );

ScriptNode _script(String id, {MathSlot? superscript, MathSlot? subscript}) =>
    ScriptNode(id: id, superscript: superscript, subscript: subscript);

DelimiterNode _delimiter(
  String id,
  String left,
  String right,
  List<MathNode> body,
) => DelimiterNode(id: id, left: left, right: right, body: MathSlot(body));

void main() {
  group('SmartInput.breakOutOfScript', () {
    test('an operator at the end of a non-empty superscript steps out', () {
      final document = _doc([
        _sym('a', 'x'),
        _script(
          's',
          superscript: MathSlot([_sym('b', '2', SymbolKind.number)]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 1);

      final next = SmartInput.breakOutOfScript(state, character: '+');

      check(next.document).equals(document);
      check(next.selection.extent).equals(MathPosition(offset: 2));
    });

    test('a relation at the end of a non-empty subscript steps out', () {
      final document = _doc([
        _script('s', subscript: MathSlot([_sym('b', 'i')])),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 1);

      final next = SmartInput.breakOutOfScript(state, character: '=');

      check(next.document).equals(document);
      check(next.selection.extent).equals(MathPosition(offset: 1));
    });

    test('an empty script slot stays for the exponent sign', () {
      final document = _doc([
        _sym('a', '1', SymbolKind.number),
        _script('s', superscript: MathSlot.empty),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 0);

      final next = SmartInput.breakOutOfScript(state, character: '-');

      check(next).equals(state);
    });

    test('digits stay in the superscript by default', () {
      final document = _doc([
        _script(
          's',
          superscript: MathSlot([_sym('b', '2', SymbolKind.number)]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 1);

      final next = SmartInput.breakOutOfScript(state, character: '3');

      check(next).equals(state);
    });

    test('the digit option exits a superscript but never a subscript', () {
      final superscript = _doc([
        _script(
          's',
          superscript: MathSlot([_sym('b', '2', SymbolKind.number)]),
        ),
      ]);
      final subscript = _doc([
        _script('s', subscript: MathSlot([_sym('b', '2', SymbolKind.number)])),
      ]);

      final fromSuper = SmartInput.breakOutOfScript(
        _at(superscript, const [SlotSegment('s', 0)], 1),
        character: '3',
        digitExitsSuperscript: true,
      );
      check(fromSuper.selection.extent).equals(MathPosition(offset: 1));

      final fromSub = SmartInput.breakOutOfScript(
        _at(subscript, const [SlotSegment('s', 0)], 1),
        character: '3',
        digitExitsSuperscript: true,
      );
      check(
        fromSub.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('s', 0)], offset: 1));
    });

    test('the caret must be at the end of the script slot', () {
      final document = _doc([
        _script(
          's',
          superscript: MathSlot([
            _sym('b', '2', SymbolKind.number),
            _sym('c', '3', SymbolKind.number),
          ]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 1);

      final next = SmartInput.breakOutOfScript(state, character: '+');

      check(next).equals(state);
    });

    test(
      'an explicit argument exits a function but stays after a symbolic exponent',
      () {
        final subscript = _doc([
          FunctionNode(id: 'f', name: 'log'),
          _script(
            's',
            subscript: MathSlot([_sym('b', '2', SymbolKind.number)]),
          ),
        ]);
        final fromSub = SmartInput.breakOutOfScript(
          _at(subscript, const [SlotSegment('s', 0)], 1),
          character: '(',
        );
        check(fromSub.selection.extent).equals(MathPosition(offset: 2));

        final superscript = _doc([
          _sym('a', 'x'),
          _script('s', superscript: MathSlot([_sym('b', 'n')])),
        ]);
        final fromSuper = SmartInput.breakOutOfScript(
          _at(superscript, const [SlotSegment('s', 0)], 1),
          character: '(',
        );
        check(fromSuper.selection.extent).equals(
          MathPosition(slotPath: const [SlotSegment('s', 0)], offset: 1),
        );
      },
    );

    test('the script key itself stays inside the exponent', () {
      final document = _doc([
        _script(
          's',
          superscript: MathSlot([_sym('b', '2', SymbolKind.number)]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 1);

      final next = SmartInput.breakOutOfScript(state, character: '^');

      check(next).equals(state);
    });

    // A letter after a plain token exits the script, matching
    // plain paste (`x^12y` -> `x^{12}y`).
    test('a letter after a numeric superscript steps out', () {
      final document = _doc([
        _sym('a', 'x'),
        _script(
          's',
          superscript: MathSlot([
            _sym('b', '1', SymbolKind.number),
            _sym('c', '2', SymbolKind.number),
          ]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 2);

      final next = SmartInput.breakOutOfScript(state, character: 'y');

      check(next.document).equals(document);
      check(next.selection.extent).equals(MathPosition(offset: 2));
    });

    test('a letter after a decimal numeric superscript steps out', () {
      final document = _doc([
        _sym('a', 'x'),
        _script(
          's',
          superscript: MathSlot([
            _sym('b', '0', SymbolKind.number),
            _sym('c', '.', SymbolKind.number),
            _sym('d', '5', SymbolKind.number),
          ]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 3);

      final next = SmartInput.breakOutOfScript(state, character: 'y');

      check(next.selection.extent).equals(MathPosition(offset: 2));
    });

    test('a letter after a numeric subscript steps out', () {
      final document = _doc([
        _sym('a', 'x'),
        _script(
          's',
          subscript: MathSlot([
            _sym('b', '1', SymbolKind.number),
            _sym('c', '2', SymbolKind.number),
          ]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 2);

      final next = SmartInput.breakOutOfScript(state, character: 'y');

      check(next.selection.extent).equals(MathPosition(offset: 2));
    });

    test('a letter after a sole parenthesised group steps out', () {
      final document = _doc([
        _sym('a', 'x'),
        _script(
          's',
          superscript: MathSlot([
            _delimiter('d', '(', ')', [
              _sym('b', '2', SymbolKind.number),
              _sym('c', 'y'),
            ]),
          ]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 1);

      final next = SmartInput.breakOutOfScript(state, character: 'z');

      check(next.document).equals(document);
      check(next.selection.extent).equals(MathPosition(offset: 2));
    });

    test('a letter after mixed exponent content stays inside', () {
      final document = _doc([
        _sym('a', 'x'),
        _script(
          's',
          superscript: MathSlot([
            _sym('b', '2', SymbolKind.number),
            _sym('c', 'y'),
          ]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 2);

      final next = SmartInput.breakOutOfScript(state, character: 'z');

      check(next).equals(state);
    });

    test('a letter in an empty superscript stays put', () {
      final document = _doc([
        _sym('a', 'x'),
        _script('s', superscript: MathSlot.empty),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 0);

      final next = SmartInput.breakOutOfScript(state, character: 'n');

      check(next).equals(state);
    });

    test('a letter mid-superscript stays put', () {
      final document = _doc([
        _sym('a', 'x'),
        _script(
          's',
          superscript: MathSlot([
            _sym('b', '2', SymbolKind.number),
            _sym('c', '3', SymbolKind.number),
          ]),
        ),
      ]);
      final state = _at(document, const [SlotSegment('s', 0)], 1);

      final next = SmartInput.breakOutOfScript(state, character: 'y');

      check(next).equals(state);
    });
  });

  group('SmartInput.completeRelation', () {
    for (final (typed, canonical) in const <(String, String)>[
      ('>=', r'\ge'),
      ('<=', r'\le'),
      ('!=', r'\ne'),
      ('->', r'\to'),
    ]) {
      test('$typed becomes $canonical in one replacement', () {
        final first = typed.substring(0, 1);
        final second = typed.substring(1);
        final state = _state(
          _doc([
            _sym(
              'a',
              first,
              first == '!'
                  ? SymbolKind.close
                  : first == '-'
                  ? SymbolKind.operator
                  : SymbolKind.relation,
            ),
          ]),
          offset: 1,
        );

        final next = SmartInput.completeRelation(
          state,
          second,
          ids: SequentialIdGenerator(start: 7),
        );

        check(next).isNotNull();
        final children = next!.document.root.children;
        check(children.length).equals(1);
        final symbol = children.single as SymbolNode;
        check(symbol.value).equals(canonical);
        check(symbol.kind).equals(SymbolKind.relation);
        check(next.selection.extent).equals(MathPosition(offset: 1));
      });
    }

    test('the table also covers the single-character tilde identity', () {
      check(SmartInput.relationCompletions['~']).equals(r'\sim');

      final next = EditorActions.insertSymbol(
        _state(const MathDocument()),
        '~',
      );
      final symbol = next.document.root.children.single as SymbolNode;
      check(symbol.value).equals(r'\sim');
      check(symbol.kind).equals(SymbolKind.relation);
    });

    test('the two characters must be in one slot', () {
      final document = _doc([
        FractionNode(
          id: 'f',
          numerator: MathSlot([_sym('a', '=', SymbolKind.relation)]),
          denominator: MathSlot.empty,
        ),
      ]);
      final state = _at(document, const [SlotSegment('f', 1)], 0);

      final next = SmartInput.completeRelation(state, '>');

      check(next).isNull;
    });

    test('the caret must be at the end of the slot', () {
      final document = _doc([
        _sym('a', '=', SymbolKind.relation),
        _sym('b', 'x'),
      ]);
      final state = _state(document, offset: 1);

      final next = SmartInput.completeRelation(state, '>');

      check(next).isNull;
    });

    test('an unrelated sequence is left alone', () {
      final state = _state(
        _doc([_sym('a', '+', SymbolKind.operator)]),
        offset: 1,
      );

      check(SmartInput.completeRelation(state, '>')).isNull;
    });
  });

  group('interval brackets', () {
    test('[a,b) closes a [ body and keeps the typed right fence', () {
      final document = _doc([
        _delimiter('d', '[', ']', [
          _sym('a', 'a'),
          _sym('b', ',', SymbolKind.punctuation),
          _sym('c', 'b'),
        ]),
      ]);
      final state = _at(document, const [SlotSegment('d', 0)], 3);

      final next = SmartInput.applyCloser(state, ')');

      final delimiter = next.document.root.children.single as DelimiterNode;
      check(delimiter.left).equals('[');
      check(delimiter.right).equals(')');
      check(delimiter.body.length).equals(3);
      check(next.selection.extent).equals(MathPosition(offset: 1));
    });

    test('(a,b] closes a ( body and keeps the typed right fence', () {
      final document = _doc([
        _delimiter('d', '(', ')', [
          _sym('a', 'a'),
          _sym('b', ',', SymbolKind.punctuation),
          _sym('c', 'b'),
        ]),
      ]);
      final state = _at(document, const [SlotSegment('d', 0)], 3);

      final next = SmartInput.applyCloser(state, ']');

      final delimiter = next.document.root.children.single as DelimiterNode;
      check(delimiter.left).equals('(');
      check(delimiter.right).equals(']');
      check(next.selection.extent).equals(MathPosition(offset: 1));
    });

    test('the exact closer still steps out without a document change', () {
      final document = _doc([
        _delimiter('d', '[', ']', [_sym('a', 'a')]),
      ]);
      final state = _at(document, const [SlotSegment('d', 0)], 1);

      final next = SmartInput.applyCloser(state, ']');

      check(next.document).equals(document);
      check(next.selection.extent).equals(MathPosition(offset: 1));
    });

    test('[x} is not an interval closer', () {
      final document = _doc([
        _delimiter('d', '[', ']', [_sym('a', 'x')]),
      ]);
      final state = _at(document, const [SlotSegment('d', 0)], 1);

      final next = SmartInput.applyCloser(state, '}');

      final delimiter = next.document.root.children.single as DelimiterNode;
      check(delimiter.right).equals(']');
      check(delimiter.body.length).equals(2);
      check(delimiter.body.children.last).isA<SymbolNode>();
    });

    test(r'\langle x| is not an interval closer', () {
      final document = _doc([
        _delimiter('d', r'\langle', r'\rangle', [_sym('a', 'x')]),
      ]);
      final state = _at(document, const [SlotSegment('d', 0)], 1);

      final next = SmartInput.applyCloser(state, '|');

      final delimiter = next.document.root.children.single as DelimiterNode;
      check(delimiter.right).equals(r'\rangle');
      check(delimiter.body.length).equals(2);
    });

    test('the policy can disable interval brackets', () {
      const policy = MathConstructPolicy(allowIntervalBrackets: false);
      final document = _doc([
        _delimiter('d', '[', ']', [_sym('a', 'a')]),
      ]);
      final state = _at(document, const [SlotSegment('d', 0)], 1);

      final next = SmartInput.applyCloser(state, ')', policy: policy);

      final delimiter = next.document.root.children.single as DelimiterNode;
      check(delimiter.right).equals(']');
      check(delimiter.body.length).equals(2);
    });

    test('applyCharacter forwards the policy to the closer rule', () {
      const policy = MathConstructPolicy(allowIntervalBrackets: false);
      final document = _doc([
        _delimiter('d', '[', ']', [_sym('a', 'a')]),
      ]);
      final state = _at(document, const [SlotSegment('d', 0)], 1);

      final next = SmartInput.applyCharacter(state, ')', policy: policy);

      final delimiter = next.document.root.children.single as DelimiterNode;
      check(delimiter.right).equals(']');
      check(delimiter.body.length).equals(2);
    });
  });
}
