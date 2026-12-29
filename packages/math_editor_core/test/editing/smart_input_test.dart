import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/editing/command_mode.dart';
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

EditorState _selecting(MathDocument document, int start, int end) =>
    EditorState(
      document: document,
      selection: MathSelection(
        base: MathPosition(offset: start),
        extent: MathPosition(offset: end),
      ),
    );

FractionNode _fraction(String id, List<MathNode> num, List<MathNode> den) =>
    FractionNode(id: id, numerator: MathSlot(num), denominator: MathSlot(den));

void main() {
  group('SmartInput.wrapTermInFraction (`/` rule)', () {
    test('a closed delimiter group is part of the preceding term', () {
      // Only an *open* delimiter breaks a term. A complete
      // `\left(\right)` group stays inside the numerator, so `(a+b)/`
      // wraps the whole group. The previous test asserted the
      // opposite and is corrected here.
      final delimiter = DelimiterNode(
        id: 'd1',
        left: '(',
        right: ')',
        body: MathSlot([_sym('i1', 'a')]),
      );
      final state = _state(_doc([delimiter, _sym('s1', 'b')]), offset: 2);
      final next = SmartInput.wrapTermInFraction(
        state,
        ids: SequentialIdGenerator(start: 10),
      );
      final fraction = next.document.root.children.single as FractionNode;

      check(next.document.root.length).equals(1);
      check(
        fraction.numerator.equalsIgnoringIds(
          MathSlot([delimiter, _sym('s1', 'b')]),
        ),
      ).isTrue;
    });

    test('operator and relation symbols committed from command mode '
        'break terms', () {
      for (final name in const <String>['pm', 'leq']) {
        final ids = SequentialIdGenerator(start: 100);
        var state = _state(_doc([_sym('a', 'x')]), offset: 1);
        state = startCommand(state, ids: ids);
        for (final codeUnit in name.codeUnits) {
          state = appendToCommand(state, String.fromCharCode(codeUnit));
        }
        state = commitCommand(state, ids: ids);
        state = EditorActions.insertSymbol(state, 'y', ids: ids);

        final committed = state.document.root.children[1];
        check(committed is SymbolNode).isTrue;
        final kind = (committed as SymbolNode).kind;
        check(
          kind == SymbolKind.operator || kind == SymbolKind.relation,
        ).isTrue;

        final next = SmartInput.wrapTermInFraction(state, ids: ids);
        final fraction = next.document.root.children.last as FractionNode;
        // The committed operator/relation stays outside the fraction.
        check(next.document.root.children.length).equals(3);
        check(fraction.numerator.length).equals(1);
        final numerator = fraction.numerator.children.single;
        check(numerator is SymbolNode).isTrue;
        check((numerator as SymbolNode).value).equals('y');
      }
    });

    test('wraps the maximal preceding term, stopping at an operator', () {
      final state = _state(
        _doc([
          _sym('a', 'x'),
          _sym('b', '+', SymbolKind.operator),
          _sym('c', 'y'),
          _sym('d', '1', SymbolKind.number),
        ]),
        offset: 4,
      );
      final next = SmartInput.wrapTermInFraction(
        state,
        ids: SequentialIdGenerator(start: 10),
      );
      final fraction = next.document.root.children.last as FractionNode;

      check(next.document.root.length).equals(3);
      check(fraction.id).equals('n10');
      check(
        fraction.numerator.equalsIgnoringIds(
          MathSlot([_sym('x', 'y'), _sym('y', '1', SymbolKind.number)]),
        ),
      ).isTrue;
      check(fraction.denominator.isEmpty).isTrue;
      check(next.selection.extent).equals(
        MathPosition(slotPath: const [SlotSegment('n10', 1)], offset: 0),
      );
    });

    for (final (before, after) in const <(String, String)>[
      (r'\sum_{n=1}^31', r'\sum_{n=1}^3\frac{1}{}'),
      (r'\int_0^1x', r'\int_0^1\frac{x}{}'),
      ('1,2', r'1,\frac{2}{}'),
      (r'\text{if }x', r'\text{if\ }\frac{x}{}'),
      (r'\sin x', r'\frac{\sin x}{}'),
    ]) {
      test('wraps the term after an operator or a separator: $before', () {
        final document = LatexCodec.decode(before);
        final next = SmartInput.wrapTermInFraction(
          _state(document, offset: document.root.length),
          ids: SequentialIdGenerator(start: 100),
        );
        check(LatexCodec.encode(next.document)).equals(after);
      });
    }

    test('starts an empty fraction right after a limit', () {
      final document = LatexCodec.decode(r'\lim_{x\to0}');
      final next = SmartInput.wrapTermInFraction(
        _state(document, offset: document.root.length),
        ids: SequentialIdGenerator(start: 100),
      );
      check(LatexCodec.encode(next.document)).equals(r'\lim_{x\to0}\frac{}{}');
    });

    test('stops at a relation', () {
      final state = _state(
        _doc([
          _sym('a', 'a'),
          _sym('b', '=', SymbolKind.relation),
          _sym('c', 'b'),
        ]),
        offset: 3,
      );
      final next = SmartInput.wrapTermInFraction(state);
      final fraction = next.document.root.children.last as FractionNode;
      check(
        fraction.numerator.equalsIgnoringIds(MathSlot([_sym('z', 'b')])),
      ).isTrue;
    });

    test('stops at an open delimiter symbol and the slot start', () {
      final state = _state(
        _doc([_sym('a', '(', SymbolKind.open), _sym('b', 'y')]),
        offset: 2,
      );
      final fraction =
          SmartInput.wrapTermInFraction(state).document.root.children.last
              as FractionNode;
      check(
        fraction.numerator.equalsIgnoringIds(MathSlot([_sym('z', 'y')])),
      ).isTrue;

      final atStart = _state(_doc([_sym('a', 'x')]));
      final empty =
          SmartInput.wrapTermInFraction(atStart).document.root.children.first
              as FractionNode;
      check(empty.numerator.isEmpty).isTrue;
    });

    test('wraps the selection instead of the preceding term', () {
      final state = _selecting(
        _doc([
          _sym('a', 'a'),
          _sym('b', '+', SymbolKind.operator),
          _sym('c', 'b'),
          _sym('d', 'c'),
        ]),
        1,
        3,
      );
      final next = SmartInput.wrapTermInFraction(
        state,
        ids: SequentialIdGenerator(start: 4),
      );
      final fraction = next.document.root.children[1] as FractionNode;
      check(next.document.root.length).equals(3);
      check(
        fraction.numerator.equalsIgnoringIds(
          MathSlot([_sym('x', '+', SymbolKind.operator), _sym('y', 'b')]),
        ),
      ).isTrue;
      check(fraction.denominator.isEmpty).isTrue;
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('n4', 1)], offset: 0));
    });

    test('inserts an empty fraction when no term precedes the caret', () {
      final state = _state(
        _doc([_sym('a', '+', SymbolKind.operator)]),
        offset: 1,
      );
      final next = SmartInput.wrapTermInFraction(
        state,
        ids: SequentialIdGenerator(start: 7),
      );
      final fraction = next.document.root.children.last as FractionNode;
      check(fraction.numerator.isEmpty).isTrue;
      check(fraction.denominator.isEmpty).isTrue;
      // With no term to grab the caret enters the empty numerator, ready
      // for the first digit. The previous assertion locked it to slot 1.
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('n7', 0)], offset: 0));
    });
  });

  group('SmartInput.applyScript (`^` / `_` rule)', () {
    test('creates a sibling superscript on the preceding atom', () {
      final next = SmartInput.applyScript(
        _state(_doc([_sym('a', 'x')]), offset: 1),
        superscript: true,
        ids: SequentialIdGenerator(start: 5),
      );
      check(next.document.root.length).equals(2);
      final script = next.document.root.children.last as ScriptNode;
      check(script.id).equals('n5');
      check(script.superscript).equals(MathSlot.empty);
      check(script.subscript).isNull;
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('n5', 0)], offset: 0));
    });

    test('creates a subscript at the slot start with an empty base', () {
      final next = SmartInput.applyScript(
        _state(const MathDocument()),
        superscript: false,
        ids: SequentialIdGenerator(start: 2),
      );
      final script = next.document.root.children.single as ScriptNode;
      check(script.superscript).isNull;
      check(script.subscript).equals(MathSlot.empty);
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('n2', 0)], offset: 0));
    });

    test('enters an existing superscript at its end', () {
      final script = ScriptNode(
        id: 's',
        superscript: MathSlot([_sym('a', '2', SymbolKind.number)]),
      );
      final document = _doc([_sym('x', 'x'), script]);
      final next = SmartInput.applyScript(
        _state(document, offset: 2),
        superscript: true,
      );
      check(next.document).equals(document);
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('s', 0)], offset: 1));
    });

    test('adds a subscript to a script that only had a superscript', () {
      final document = _doc([
        _sym('x', 'x'),
        ScriptNode(
          id: 's',
          superscript: MathSlot([_sym('a', '2', SymbolKind.number)]),
        ),
      ]);
      final next = SmartInput.applyScript(
        _state(document, offset: 2),
        superscript: false,
      );
      final script = next.document.root.children.last as ScriptNode;
      check(script.superscript).isNotNull;
      check(script.subscript).equals(MathSlot.empty);
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('s', 1)], offset: 0));
    });

    test('enters a big operator upper limit, creating it when absent', () {
      final document = _doc([
        BigOpNode(id: 'sum', operator: r'\sum', lower: MathSlot.empty),
      ]);
      final next = SmartInput.applyScript(
        _state(document, offset: 1),
        superscript: true,
      );
      final op = next.document.root.children.single as BigOpNode;
      check(op.upper).equals(MathSlot.empty);
      check(next.selection.extent).equals(
        MathPosition(slotPath: const [SlotSegment('sum', 1)], offset: 0),
      );
    });

    test('enters a big operator lower limit at its end', () {
      final document = _doc([
        BigOpNode(
          id: 'sum',
          operator: r'\int',
          lower: MathSlot([_sym('a', '0', SymbolKind.number)]),
        ),
      ]);
      final next = SmartInput.applyScript(
        _state(document, offset: 1),
        superscript: false,
      );
      check(next.document).equals(document);
      check(next.selection.extent).equals(
        MathPosition(slotPath: const [SlotSegment('sum', 0)], offset: 1),
      );
    });
  });

  group('SmartInput.square (atomic square key)', () {
    test('squares a plain base and lands after the new script', () {
      final next = SmartInput.square(
        _state(_doc([_sym('a', 'x')]), offset: 1),
        ids: SequentialIdGenerator(start: 5),
      );
      check(next.document.toLatex()).equals(r'x^2');
      check(next.selection.extent).equals(MathPosition(offset: 2));
    });

    test('groups an already powered term from inside its exponent', () {
      final script = ScriptNode(
        id: 's',
        superscript: MathSlot([_sym('b', '3', SymbolKind.number)]),
      );
      final document = _doc([_sym('a', 'x'), script]);
      final next = SmartInput.square(
        _at(document, const [SlotSegment('s', 0)], 1),
        ids: SequentialIdGenerator(start: 5),
      );
      check(next.document.toLatex()).equals(r'\left(x^3\right)^2');
      check(next.selection.extent).equals(MathPosition(offset: 2));
    });

    test('groups an already powered term from just after it', () {
      final script = ScriptNode(
        id: 's',
        superscript: MathSlot([_sym('b', '3', SymbolKind.number)]),
      );
      final document = _doc([_sym('a', 'x'), script]);
      final next = SmartInput.square(
        _state(document, offset: 2),
        ids: SequentialIdGenerator(start: 5),
      );
      check(next.document.toLatex()).equals(r'\left(x^3\right)^2');
    });

    test('groups the entire numeric base when squaring a power', () {
      final document = LatexCodec.decode('12.5^3');
      final next = SmartInput.square(
        _state(document, offset: document.root.length),
      );
      check(next.document.toLatex()).equals(r'\left(12.5^3\right)^2');
    });

    test('an empty slot gains an editable placeholder base squared', () {
      final next = SmartInput.square(
        _state(const MathDocument()),
        ids: SequentialIdGenerator(start: 5),
      );

      check(next.document.toLatex()).equals(r'\left(\right)^2');
      // The caret sits inside the empty placeholder base, ready to type.
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('n5', 0)], offset: 0));
      // The placeholder spelling round-trips through the codec.
      check(
        LatexCodec.decode(
          next.document.toLatex(),
        ).equalsIgnoringIds(next.document),
      ).isTrue;
    });

    test('after an operator the placeholder base is squared, no stray 2', () {
      final next = SmartInput.square(
        _state(
          _doc([_sym('a', 'x'), _sym('b', '+', SymbolKind.operator)]),
          offset: 2,
        ),
        ids: SequentialIdGenerator(start: 5),
      );

      check(next.document.toLatex()).equals(r'x+\left(\right)^2');
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('n5', 0)], offset: 0));
    });

    test('after a relation the placeholder base is squared', () {
      final next = SmartInput.square(
        _state(
          _doc([_sym('a', 'y'), _sym('b', '=', SymbolKind.relation)]),
          offset: 2,
        ),
        ids: SequentialIdGenerator(start: 5),
      );

      check(next.document.toLatex()).equals(r'y=\left(\right)^2');
    });

    test('at a slot start the placeholder precedes existing content', () {
      final next = SmartInput.square(
        _state(_doc([_sym('a', 'x')]), offset: 0),
        ids: SequentialIdGenerator(start: 5),
      );

      check(next.document.toLatex()).equals(r'\left(\right)^2x');
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('n5', 0)], offset: 0));
    });

    test('a big operator predecessor still declines (script is its limit)', () {
      final state = _state(
        _doc([BigOpNode(id: 'sum', operator: r'\sum')]),
        offset: 1,
      );

      check(SmartInput.square(state)).equals(state);
    });

    test('wraps a same-slot selection instead of deleting it', () {
      final next = SmartInput.square(
        _selecting(_doc([_sym('a', 'x'), _sym('b', 'y')]), 0, 1),
        ids: SequentialIdGenerator(start: 5),
      );
      check(next.document.toLatex()).equals(r'\left(x\right)^2y');
    });
  });

  group('SmartInput delimiter pairs', () {
    const cases = [
      ('(', '(', ')'),
      ('[', '[', ']'),
      ('{', r'\{', r'\}'),
      ('|', '|', '|'),
    ];
    for (final (typed, left, right) in cases) {
      test('typing $typed inserts a stretchy pair with the caret inside', () {
        final next = SmartInput.applyCharacter(
          _state(const MathDocument()),
          typed,
          ids: SequentialIdGenerator(start: 9),
        );
        final delim = next.document.root.children.single as DelimiterNode;
        check(delim.id).equals('n9');
        check(delim.left).equals(left);
        check(delim.right).equals(right);
        check(delim.body.isEmpty).isTrue;
        check(next.selection.extent).equals(
          MathPosition(slotPath: const [SlotSegment('n9', 0)], offset: 0),
        );
      });
    }

    test('typing an opener with a selection wraps it', () {
      final document = _doc([_sym('a', 'x'), _sym('b', '+'), _sym('c', '1')]);
      for (final (typed, left, right) in cases) {
        final next = SmartInput.applyCharacter(
          _selecting(document, 0, 3),
          typed,
          ids: SequentialIdGenerator(start: 9),
        );
        final delim = next.document.root.children.single as DelimiterNode;
        check(delim.left, because: typed).equals(left);
        check(delim.right, because: typed).equals(right);
        check(delim.body.children.length, because: typed).equals(3);
        check(
          next.selection.extent,
          because: typed,
        ).equals(MathPosition(offset: 1));
      }
      final paren = SmartInput.applyCharacter(
        _selecting(document, 0, 3),
        '(',
        ids: SequentialIdGenerator(start: 9),
      );
      check(paren.document.toLatex()).equals(r'\left(x+1\right)');
    });

    test('typing the matching closer at the body end steps out', () {
      final document = _doc([
        DelimiterNode(
          id: 'd',
          left: '(',
          right: ')',
          body: MathSlot([_sym('a', 'x')]),
        ),
      ]);
      final next = SmartInput.applyCharacter(
        _at(document, const [SlotSegment('d', 0)], 1),
        ')',
      );
      check(next.document).equals(document);
      check(next.selection.extent).equals(MathPosition(offset: 1));
    });

    test('the closer also steps out of an empty body', () {
      final document = _doc([
        DelimiterNode(id: 'd', left: '|', right: '|', body: MathSlot.empty),
      ]);
      final next = SmartInput.applyCharacter(
        _at(document, const [SlotSegment('d', 0)], 0),
        '|',
      );
      check(next.document).equals(document);
      check(next.selection.extent).equals(MathPosition(offset: 1));
    });

    test('a mismatched closer inserts a close symbol instead', () {
      final document = _doc([
        DelimiterNode(
          id: 'd',
          left: '(',
          right: ')',
          body: MathSlot([_sym('a', 'x')]),
        ),
      ]);
      final next = SmartInput.applyCloser(
        _at(document, const [SlotSegment('d', 0)], 1),
        '}',
      );
      final body = (next.document.root.children.single as DelimiterNode).body;
      check(body.length).equals(2);
      check(
        body.children.last.equalsIgnoringIds(
          _sym('z', r'\}', SymbolKind.close),
        ),
      ).isTrue;
    });

    test('a closer before the body end is inserted literally', () {
      final document = _doc([
        DelimiterNode(
          id: 'd',
          left: '(',
          right: ')',
          body: MathSlot([_sym('a', 'a'), _sym('b', 'b')]),
        ),
      ]);
      final next = SmartInput.applyCloser(
        _at(document, const [SlotSegment('d', 0)], 1),
        ')',
      );
      final body = (next.document.root.children.single as DelimiterNode).body;
      check(body.length).equals(3);
      check(
        body.children[1].equalsIgnoringIds(_sym('z', ')', SymbolKind.close)),
      ).isTrue;
    });
  });

  group('SmartInput.backspace', () {
    test('at a slot start it moves to the previous slot, keeping content', () {
      final document = _doc([
        _fraction('f', [_sym('a', 'a')], [_sym('b', 'b')]),
      ]);
      final moved = SmartInput.backspace(
        _at(document, const [SlotSegment('f', 1)], 0),
      );
      check(moved.document).equals(document);
      check(moved.selection.isCollapsed).isTrue;
      check(
        moved.selection.extent.slotPath,
      ).deepEquals(const <SlotSegment>[SlotSegment('f', 0)]);
      check(moved.selection.extent.offset).equals(1);
    });

    test('repeated backspace deletes one atom at a time, never flattening', () {
      final document = _doc([
        _fraction('f', [_sym('a', 'a')], [_sym('b', 'b')]),
      ]);
      final moved = SmartInput.backspace(
        _at(document, const [SlotSegment('f', 1)], 0),
      );
      final deleted = SmartInput.backspace(moved);
      check(
        deleted.document.equalsIgnoringIds(
          _doc([
            _fraction('f', const [], [_sym('y', 'b')]),
          ]),
        ),
      ).isTrue;
      check(deleted.selection.extent).equals(
        MathPosition(
          slotPath: const <SlotSegment>[SlotSegment('f', 0)],
          offset: 0,
        ),
      );
    });

    test(
      'an otherwise empty structure unwraps without leaking empty slots',
      () {
        final document = _doc([
          _fraction('f', [_sym('a', 'a')], const []),
        ]);
        // The empty denominator unwinds in one visible press.
        final unwrapped = SmartInput.backspace(
          _at(document, const [SlotSegment('f', 1)], 0),
        );
        check(
          unwrapped.document.equalsIgnoringIds(_doc([_sym('x', 'a')])),
        ).isTrue;
        // The caret stays after the recovered content when the unwrap came
        // from the empty last slot, so one Backspace deletes that atom.
        check(unwrapped.selection.extent).equals(MathPosition(offset: 1));
        final deleted = SmartInput.backspace(unwrapped);
        check(deleted.document.root.isEmpty).isTrue;
      },
    );

    test('right after a structure it enters the last slot first', () {
      final document = _doc([
        _fraction('f', [_sym('a', 'a')], [_sym('b', 'b')]),
        _sym('c', 'c'),
      ]);
      final moved = SmartInput.backspace(_state(document, offset: 1));
      check(moved.document).equals(document);
      check(moved.selection.isCollapsed).isTrue;
      check(
        moved.selection.extent.slotPath,
      ).deepEquals(const <SlotSegment>[SlotSegment('f', 1)]);
      check(moved.selection.extent.offset).equals(1);
    });

    test('ordinary atoms and multi-node selections delete normally', () {
      final ordinary = SmartInput.backspace(
        _state(_doc([_sym('a', 'a'), _sym('b', 'b')]), offset: 2),
      );
      check(ordinary.document.root.length).equals(1);
      check(ordinary.selection.extent).equals(MathPosition(offset: 1));

      final range = SmartInput.backspace(
        _selecting(
          _doc([_sym('a', 'a'), _sym('b', 'b'), _sym('c', 'c')]),
          0,
          2,
        ),
      );
      check(range.document.root.length).equals(1);
      check(range.selection.extent).equals(MathPosition(offset: 0));
    });
  });

  group('SmartInput.tab (`Tab` rule)', () {
    test('jumps to the next empty placeholder in document order', () {
      final document = _doc([
        _fraction('f', [_sym('a', 'a')], const []),
        _sym('b', 'b'),
      ]);
      final next = SmartInput.tab(_state(document));
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('f', 1)], offset: 0));
      final result = SmartInput.tabWithFocus(_state(document));
      check(result.moveFocusToNextField).isFalse;
      check(result.state.selection.extent).equals(next.selection.extent);
    });

    test('with no placeholder left it signals a focus change', () {
      final state = _state(_doc([_sym('a', 'x')]), offset: 1);
      check(SmartInput.tab(state)).equals(state);
      final result = SmartInput.tabWithFocus(state);
      check(result.state).equals(state);
      check(result.moveFocusToNextField).isTrue;
    });
  });

  test('applyCharacter leaves ordinary characters untouched', () {
    final state = _state(const MathDocument());
    check(SmartInput.applyCharacter(state, 'a')).equals(state);
  });
}
