import 'dart:math';

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, KatexLowering, MatrixEditing, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/editing/command_mode.dart';
import 'package:test/test.dart';

/// Fixed, replayable seeds: 10 seeds x 100 sequences of 12 steps each.
const List<int> _seeds = <int>[1, 3, 7, 11, 17, 29, 47, 79, 131, 211];
const int _sequencesPerSeed = 100;
const int _stepsPerSequence = 12;

EditorState _state(List<MathNode> nodes) => EditorState(
  document: MathDocument(root: MathSlot(nodes)),
  selection: MathSelection.collapsed(MathPosition(offset: nodes.length)),
);

/// Asserts both that [document] survives encode/decode and that encode is
/// decodable at all (a form validator must never see a `LatexDecodeException`).
void checkLossless(MathDocument document, String because) {
  // Property 1 applies to committed documents only. An open buffer
  // or a raw construct KaTeX rejects is published as valid LaTeX text, not
  // round-tripped back to an editor-only node.
  if (_hasUnpublishedContent(document)) return;
  final encoded = LatexCodec.encode(document);
  final redecoded = LatexCodec.decode(encoded);
  check(redecoded.equalsIgnoringIds(document), because: because).isTrue;
}

/// Whether [document] contains editor-only state that never round-trips.
bool _hasUnpublishedContent(MathDocument document) {
  bool visit(MathNode node) {
    if (node is CommandBufferNode) return true;
    if (node is RawLatexNode) {
      try {
        LatexCodec.decode(node.latex);
        return false;
      } on LatexDecodeException {
        return true;
      }
    }
    return node.slots.any((slot) => slot.children.any(visit));
  }

  return document.root.children.any(visit);
}

/// Returns every id-carrying [HtmlParseNode] in [nodes], visiting nested bodies.
List<HtmlParseNode> _idTags(Iterable<ParseNode> nodes) {
  final result = <HtmlParseNode>[];
  void visit(ParseNode node) {
    if (node is HtmlParseNode && node.attributes.containsKey('id')) {
      result.add(node);
    }
    for (final child in _childrenOf(node)) {
      visit(child);
    }
  }

  for (final node in nodes) {
    visit(node);
  }
  return result;
}

/// The parse-node children that lowering can place an id tag around.
List<ParseNode> _childrenOf(ParseNode node) => switch (node) {
  OrdGroupParseNode(:final body) => body,
  GenfracParseNode(:final numer, :final denom) => <ParseNode>[numer, denom],
  SqrtParseNode(:final body, :final index) => <ParseNode>[?index, body],
  LeftRightParseNode(:final body) => body,
  SupSubParseNode(:final base, :final sup, :final sub) => <ParseNode>[
    ?base,
    ?sup,
    ?sub,
  ],
  HtmlParseNode(:final body) => body,
  StylingParseNode(:final body) => body,
  TextParseNode(:final body) => body,
  _ => const <ParseNode>[],
};

/// An id-carrying `HtmlNode` with more than
/// one body atom would lose atom-class information during box building.
void checkSingleAtomIdTags(MathDocument document, String because) {
  for (final tag in _idTags(KatexLowering.lower(document))) {
    check(
      tag.body.length,
      because: '$because: id tag ${tag.attributes['id']} body size',
    ).equals(1);
  }
}

void main() {
  group('lossless transient states', () {
    test('an open buffer is published as valid LaTeX', () {
      final state = _state(<MathNode>[
        SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
        CommandBufferNode(id: 'b', buffer: 'alp'),
      ]);
      final encoded = state.document.toLatex();
      check(encoded).equals(r'x\text{\textbackslash{}alp}');
      check(LatexCodec.decode(encoded).root.children.length).equals(2);
    });

    test('an empty buffer is published as valid LaTeX', () {
      final document = _state(<MathNode>[
        CommandBufferNode(id: 'b', buffer: ''),
      ]).document;
      final encoded = document.toLatex();
      check(encoded).equals(r'\text{\textbackslash{}}');
      LatexCodec.decode(encoded);
    });

    test('an unknown command is published verbatim', () {
      final document = _state(<MathNode>[
        RawLatexNode(id: 'r', latex: r'\zzz'),
      ]).document;
      check(document.toLatex()).equals(r'\zzz');
    });

    test('a nested buffer is published as valid LaTeX', () {
      final document = _state(<MathNode>[
        FractionNode(
          id: 'f',
          numerator: MathSlot([CommandBufferNode(id: 'b', buffer: 'frac')]),
          denominator: MathSlot.empty,
        ),
      ]).document;
      final encoded = document.toLatex();
      check(encoded).equals(r'\frac{\text{\textbackslash{}frac}}{}');
      LatexCodec.decode(encoded);
    });

    test('a bare backslash is published as valid LaTeX', () {
      final document = _state(<MathNode>[
        SymbolNode(id: 'bs', value: r'\', kind: SymbolKind.variable),
      ]).document;
      final encoded = document.toLatex();
      check(encoded).equals(r'\text{\textbackslash}');
      LatexCodec.decode(encoded);
    });

    test('a decodable raw fallback keeps its verbatim encoding', () {
      final document = mathDocumentFromLatex(r'\mathbf{x}');
      check(document.toLatex()).equals(r'\mathbf{x}');
      checkLossless(document, 'decodable raw fallback');
    });
  });

  group('randomized editing properties', () {
    for (final seed in _seeds) {
      test('seed $seed: 100 sequences stay lossless after every step', () {
        final random = Random(seed);
        for (var sequence = 0; sequence < _sequencesPerSeed; sequence++) {
          final ids = SequentialIdGenerator();
          var state = EditorState(
            document: const MathDocument(),
            selection: MathSelection.collapsed(MathPosition(offset: 0)),
          );
          final history = <EditorState>[state];
          final tag = 'seed $seed sequence $sequence';

          for (var step = 0; step < _stepsPerSequence; step++) {
            state = _applyStep(state, random, ids);
            // A committed structural edit or undo replaces the snapshot;
            // history models the undo stack the controller keeps.
            if (!identical(state, history.last)) history.add(state);
            if (history.length > 8) history.removeAt(0);

            checkLossless(state.document, '$tag step $step');
            checkSingleAtomIdTags(state.document, '$tag step $step');
          }

          // Exercise undo on a fully built document too.
          if (history.length > 1) {
            final undone = history[history.length - 2];
            checkLossless(undone.document, '$tag undo');
          }
        }
      });
    }
  });
}

/// A leading ScriptNode in a slot already has an empty base; typing another
/// script there would stack two ScriptNodes, which the codec cannot distinguish
/// from one SupSubNode.
bool _canApplyScript(EditorState state) {
  final caret = state.selection.normalized(state.document).extent;
  if (caret.offset != 0) return true;
  var slot = state.document.root;
  for (final segment in caret.slotPath) {
    final index = slot.children.indexWhere((node) => node.id == segment.nodeId);
    if (index < 0 || segment.slotIndex >= slot.children[index].slots.length) {
      return true;
    }
    slot = slot.children[index].slots[segment.slotIndex];
  }
  return slot.isEmpty || slot.children.first is! ScriptNode;
}

EditorState _applyStep(EditorState state, Random random, IdGenerator ids) {
  final letters = <String>['a', 'l', 'p', 'h', 'b', 't', 's', 'i', 'n'];
  final commands = <String>['alpha', 'beta', 'sin', 'frac', 'sqrt', 'zzz'];
  switch (random.nextInt(14)) {
    case 0:
      return EditorActions.insertSymbol(
        state,
        letters[random.nextInt(letters.length)],
        ids: ids,
      );
    case 1:
      return EditorActions.insertSymbol(
        state,
        random.nextInt(9).toString(),
        ids: ids,
      );
    case 2:
      return SmartInput.applyCharacter(state, '/', ids: ids);
    case 3:
      return _canApplyScript(state)
          ? SmartInput.applyCharacter(state, '^', ids: ids)
          : state;
    case 4:
      return _canApplyScript(state)
          ? SmartInput.applyCharacter(state, '_', ids: ids)
          : state;
    case 5:
      return SmartInput.applyCharacter(state, '(', ids: ids);
    case 6:
      return SmartInput.applyCharacter(state, ')', ids: ids);
    case 7:
      var opened = startCommand(state, ids: ids);
      final name = commands[random.nextInt(commands.length)];
      for (final codeUnit in name.codeUnits) {
        opened = appendToCommand(opened, String.fromCharCode(codeUnit));
      }
      return commitCommand(opened, ids: ids);
    case 8:
      var opened = startCommand(state, ids: ids);
      opened = appendToCommand(opened, 'a');
      opened = appendToCommand(opened, 'l');
      return cancelCommand(opened);
    case 9:
      // Leave a buffer open: the state a validator can observe mid-typing.
      var opened = startCommand(state, ids: ids);
      opened = appendToCommand(opened, 'a');
      if (random.nextBool()) opened = backspaceInCommand(opened);
      return opened;
    case 10:
      return SmartInput.backspace(state);
    case 11:
      return MatrixEditing.insertMatrix(state, 'pmatrix', 2, 2, ids: ids);
    case 12:
      switch (random.nextInt(4)) {
        case 0:
          return MatrixEditing.addRow(state);
        case 1:
          return MatrixEditing.removeRow(state);
        case 2:
          return MatrixEditing.addColumn(state);
        default:
          return MatrixEditing.removeColumn(state);
      }
    default:
      return random.nextBool()
          ? EditorActions.moveLeft(state)
          : EditorActions.moveRight(state);
  }
}
