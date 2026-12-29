import 'dart:io';

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show
        buildStructuredLatexNode,
        CaretNavigation,
        EditorActions,
        findStructuredLatexCommand,
        KatexLowering,
        MatrixEditing,
        MatrixLocation,
        SmartInput,
        SourceRef,
        StructuredLatexCommand,
        TabResult,
        UndoStack;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import '../architecture/guard_support.dart'
    show findRoot, tempTree, unexpectedLibEntrypoints;

// API-surface guard for `math_editor_core`.
//
// It checks explicit `show` lists, the known entrypoints, and a compile-time
// contract for the public constructors.

/// Every library that a package may import from outside.
const _entrypoints = <String>[
  'editor_internals.dart',
  'export.dart',
  'math_editor_core.dart',
];

/// Parses the barrel and returns every name listed in an explicit `show`.
List<String> _exportedNames(String barrel) {
  final code = barrel
      .split('\n')
      .map((line) {
        final cut = line.indexOf('//');
        return cut < 0 ? line : line.substring(0, cut);
      })
      .join('\n');
  final showPattern = RegExp(
    r"export\s+'[^']+'\s*show\s+([^;]+);",
    dotAll: true,
  );
  final names = <String>[];
  for (final match in showPattern.allMatches(code)) {
    for (final name in match.group(1)!.split(',')) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty) names.add(trimmed);
    }
  }
  return names..sort();
}

void main() {
  final root = findRoot('math_editor_core');
  String source(String name) =>
      File('${root.path}/lib/$name').readAsStringSync();

  for (final entrypoint in _entrypoints) {
    test('$entrypoint uses only explicit show exports', () {
      final withoutComments = source(entrypoint)
          .split('\n')
          .map((line) {
            final cut = line.indexOf('//');
            return cut < 0 ? line : line.substring(0, cut);
          })
          .join('\n');
      final exports = RegExp(r"export\s+'[^']+'").allMatches(withoutComments);
      check(exports).isNotEmpty;
      check(<String>[
        for (final match in exports)
          if (!RegExp(
            r'^\s*show\s',
          ).hasMatch(withoutComments.substring(match.end)))
            match.group(0)!,
      ], because: 'exports without a show list').isEmpty;
    });
  }

  test('no name is both supported API and internal plumbing', () {
    final internals = _exportedNames(source('editor_internals.dart')).toSet();
    for (final entrypoint in _entrypoints) {
      if (entrypoint == 'editor_internals.dart') continue;
      check(
        _exportedNames(source(entrypoint)).toSet().intersection(internals),
        because: entrypoint,
      ).isEmpty;
    }
  });

  test('key public signatures compile as written', () {
    _signatureContract();
  });

  test('lib/ exposes only the known entrypoints', () {
    // A new lib/*.dart entrypoint is public API with no snapshot above.
    check(
      unexpectedLibEntrypoints(root, _entrypoints.toSet()),
      because: 'add every lib/*.dart entrypoint to the API snapshot',
    ).isEmpty;
  });

  test('an extra lib/ entrypoint is reported', () {
    final temp = tempTree(<String, String>{
      'lib/math_editor_core.dart': '',
      'lib/zz_extra.dart': "export 'src/export/math_export_converter.dart';\n",
    });
    addTearDown(() => temp.deleteSync(recursive: true));
    check(
      unexpectedLibEntrypoints(temp, _entrypoints.toSet()),
      because: 'mutation test: the entrypoint guard must fire',
    ).deepEquals(<String>['zz_extra.dart']);
  });
}

/// Compile-time snapshot of every exported public constructor and function.
void _signatureContract() {
  final MathDocument document = MathDocument(root: MathSlot.empty);
  final MathSlot slot = MathSlot(<MathNode>[
    SymbolNode(id: 'n1', value: 'x', kind: SymbolKind.variable),
  ]);
  final IdGenerator sequential = SequentialIdGenerator(start: 1);
  final IdGenerator monotonic = MonotonicIdGenerator(start: 2);
  final IdGenerator namespaced = NamespacedIdGenerator(
    'field',
    delegate: sequential,
  );
  final String encoded = LatexCodec.encode(document);
  final MathDocument decoded = LatexCodec.decode(encoded, ids: sequential);
  final MathDocument parsedLatex = mathDocumentFromLatex(
    encoded,
    ids: sequential,
  );
  final String latex = decoded.toLatex();
  final List<Object> lowered = KatexLowering.lower(document);

  final EditorState state = EditorState(
    document: document,
    selection: MathSelection.collapsed(MathPosition(offset: 0)),
  );
  final EditorState inserted = EditorActions.insertNode(
    state,
    slot.children.first,
  );
  final EditorState typed = EditorActions.insertSymbol(
    state,
    'x',
    ids: sequential,
  );
  final EditorState wrapped = EditorActions.wrapInFraction(
    state,
    ids: sequential,
  );
  final EditorState smart = SmartInput.applyCharacter(
    state,
    'a',
    ids: sequential,
  );
  final EditorState undoState = SmartInput.backspace(state);
  final EditorState tabbed = CaretNavigation.tab(state);
  final EditorState shiftTabbed = CaretNavigation.shiftTab(state);
  final TabResult tabFocus = CaretNavigation.tabWithFocus(state);
  final TabResult shiftTabFocus = CaretNavigation.shiftTabWithFocus(state);
  final EditorState home = CaretNavigation.home(state);
  final EditorState end = CaretNavigation.end(state);
  final EditorState selectedHome = CaretNavigation.home(state, extend: true);
  final EditorState selectedEnd = CaretNavigation.end(state, extend: true);
  final UndoStack undo = UndoStack(
    coalesceWindow: const Duration(milliseconds: 500),
  );
  final MatrixLocation? location = MatrixEditing.locate(state);
  final EditorState matrix = MatrixEditing.insertMatrix(
    state,
    'pmatrix',
    2,
    2,
    ids: sequential,
  );
  final CommandCatalogue catalogue = CommandCatalogue();
  final CommandEntry? Function(String) findCommand = catalogue.find;
  final MathNode? structured = buildStructuredLatexNode('alpha', 'n1');
  final StructuredLatexCommand? command = findStructuredLatexCommand('alpha');
  final String escaped = escapeLatexText('a%b');
  final String unescaped = unescapeLatexText(escaped);
  final EditableSourceNode sourceNode = ChemistryNode(
    id: 'chemistry',
    latex: r'\ce{H2O}',
  );
  final String editableSource = sourceNode.editableSource;

  final SlotSegment segment = SlotSegment('n1', 0);
  final SourceRef atom = SourceRef.atom('n1');
  final SourceRef slotRef = SourceRef.slot('n1', 0);
  final SourceRef parsed = SourceRef.parse(atom.format());

  final Type bigOp = BigOpNode;
  final Type caretNavigation = CaretNavigation;
  final Type chemistryNode = ChemistryNode;
  final Type commandBuffer = CommandBufferNode;
  final Type constructPolicy = MathConstructPolicy;
  final Type delimiter = DelimiterNode;
  final Type editableSourceNode = EditableSourceNode;
  final Type fraction = FractionNode;
  final Type function = FunctionNode;
  final Type matrixNode = MatrixNode;
  final Type radical = RadicalNode;
  final Type rawLatex = RawLatexNode;
  final Type script = ScriptNode;
  final Type textNode = TextNode;
  final Type tabResult = TabResult;
  final Type decodeException = LatexDecodeException;

  check(inserted.document.root.length).equals(1);
  check(latex).isA<String>();
  check(undo.canUndo).isFalse;
  check(slotRef.slotIndex).equals(0);
  check(parsed.nodeId).equals('n1');
  check(monotonic.next()).isA<String>();
  check(namespaced.next()).isA<String>();
  check(parsedLatex).isA<MathDocument>();
  check(lowered).isA<List<Object>>();
  check(typed).isA<EditorState>();
  check(wrapped).isA<EditorState>();
  check(smart).isA<EditorState>();
  check(undoState).isA<EditorState>();
  check(tabbed).isA<EditorState>();
  check(shiftTabbed).isA<EditorState>();
  check(tabFocus).isA<TabResult>();
  check(shiftTabFocus).isA<TabResult>();
  check(home).isA<EditorState>();
  check(end).isA<EditorState>();
  check(selectedHome).isA<EditorState>();
  check(selectedEnd).isA<EditorState>();
  check(location.toString()).isA<String>();
  check(matrix).isA<EditorState>();
  check(findCommand).isNotNull;
  check(structured.toString()).isA<String>();
  check(command.toString()).isA<String>();
  check(unescaped).equals('a%b');
  check(editableSource).equals(r'\ce{H2O}');
  check(segment.nodeId).equals('n1');
  check(bigOp).isNotNull;
  check(caretNavigation).isNotNull;
  check(chemistryNode).isNotNull;
  check(commandBuffer).isNotNull;
  check(constructPolicy).isNotNull;
  check(delimiter).isNotNull;
  check(editableSourceNode).isNotNull;
  check(fraction).isNotNull;
  check(function).isNotNull;
  check(matrixNode).isNotNull;
  check(radical).isNotNull;
  check(rawLatex).isNotNull;
  check(script).isNotNull;
  check(textNode).isNotNull;
  check(tabResult).isNotNull;
  check(decodeException).isNotNull;
}
