/// Generic controller transactions and raw-LaTeX lifecycle integration.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/input/raw_latex_editing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

typedef _Target = ({List<SlotSegment> path, int index, RawLatexNode node});

ControllerHostBinding _host(MathEditingController controller) =>
    ControllerHostBinding.of(controller);

_Target _findRaw(MathDocument document, String id) {
  _Target? visit(MathSlot slot, List<SlotSegment> path) {
    for (var i = 0; i < slot.length; i++) {
      final node = slot.children[i];
      if (node is RawLatexNode && node.id == id) {
        return (path: path, index: i, node: node);
      }
      for (var s = 0; s < node.slots.length; s++) {
        final found = visit(node.slots[s], <SlotSegment>[
          ...path,
          SlotSegment(node.id, s),
        ]);
        if (found != null) return found;
      }
    }
    return null;
  }

  final target = visit(document.root, const <SlotSegment>[]);
  if (target == null) throw StateError('Expected raw node $id');
  return target;
}

RawLatexNode _firstRaw(MathDocument document) {
  for (final node in document.root.children) {
    if (node is RawLatexNode) return node;
  }
  throw StateError('Expected a root raw node');
}

MathEditingController _rawController({String latex = r'\mathbf{x}'}) =>
    MathEditingController(initialLatex: latex, ids: SequentialIdGenerator());

void _selectRaw(MathEditingController controller, String id) {
  final target = _findRaw(controller.document, id);
  controller.selection = MathSelection(
    base: MathPosition(slotPath: target.path, offset: target.index),
    extent: MathPosition(slotPath: target.path, offset: target.index + 1),
  );
}

RawLatexEditSession _startRaw(MathEditingController controller) {
  final raw = _firstRaw(controller.document);
  _selectRaw(controller, raw.id);
  final session = RawLatexEditSession.start(
    state: controller.value,
    nodeId: raw.id,
    ids: controller.ids,
  );
  check(session).isNotNull();
  check(_host(controller).beginTransientEdit(session!.transientState)).isTrue;
  return session;
}

({MathEditingController controller, EditorState baseline}) _rawWithRedo() {
  final controller = _rawController();
  final raw = _firstRaw(controller.document);
  _selectRaw(controller, raw.id);
  controller.insertSymbol('y');
  controller.undo();
  check(controller.canRedo).isTrue;
  return (controller: controller, baseline: controller.value);
}

void _applyRaw(
  MathEditingController controller,
  RawLatexEditSession session,
  String source, {
  MathSelection? selection,
}) {
  final next = session.apply(
    controller.value,
    source,
    selection: selection,
    ids: controller.ids,
  );
  check(next).isNotNull();
  check(_host(controller).applyTransientEdit(next!)).isTrue;
}

EditorState _commitRaw(
  MathEditingController controller,
  RawLatexEditSession session,
) {
  final committed = session.commit(controller.value, ids: controller.ids);
  check(committed).isNotNull();
  check(_host(controller).commitTransientEdit(committed!.state)).isTrue;
  return committed.state;
}

MathSelection _sourceSelection(
  RawLatexEditSession session,
  String source, {
  required bool collapsed,
}) {
  final length = source.characters.length;
  final offset = collapsed ? length : 0;
  return MathSelection(
    base: MathPosition(slotPath: session.textPath, offset: offset),
    extent: MathPosition(
      slotPath: session.textPath,
      offset: collapsed ? offset : length,
    ),
  );
}

TextNode? _findText(MathDocument document, String id) {
  for (final node in document.root.children) {
    if (node is TextNode && node.id == id) return node;
    for (final slot in node.slots) {
      final found = _findText(MathDocument(root: slot), id);
      if (found != null) return found;
    }
  }
  return null;
}

bool _containsText(MathDocument document) {
  for (final node in document.root.children) {
    if (node is TextNode) return true;
    for (final slot in node.slots) {
      if (_containsText(MathDocument(root: slot))) return true;
    }
  }
  return false;
}

Set<String> _allIds(MathDocument document) {
  final ids = <String>{};
  void visit(MathSlot slot) {
    for (final node in slot.children) {
      if (!ids.add(node.id)) {
        throw StateError('Duplicate node id ${node.id}');
      }
      for (final child in node.slots) {
        visit(child);
      }
    }
  }

  visit(document.root);
  return ids;
}

EditorState _symbolState(String id, String value) => EditorState(
  document: MathDocument(
    root: MathSlot(<MathNode>[
      SymbolNode(id: id, value: value, kind: SymbolKind.variable),
    ]),
  ),
  selection: MathSelection.collapsed(MathPosition(offset: 1)),
);

EditorState _textDraft(String value) {
  final body = MathSlot(<MathNode>[
    for (var i = 0; i < value.characters.length; i++)
      SymbolNode(
        id: 'draft$i',
        value: value.characters.elementAt(i),
        kind: SymbolKind.text,
      ),
  ]);
  return EditorState(
    document: MathDocument(
      root: MathSlot(<MathNode>[TextNode(id: 'draft', body: body)]),
    ),
    selection: MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment('draft', 0)],
        offset: body.length,
      ),
    ),
  );
}

void main() {
  group('generic transient transaction', () {
    test('entry, apply and commit store only the exact baseline', () {
      final controller = MathEditingController(initialLatex: 'x');
      final baseline = controller.value;
      final draft = _symbolState('draft', 'd');
      final next = _symbolState('next', 'n');
      final committed = _symbolState('committed', 'c');

      check(_host(controller).hasTransientEdit).isFalse;
      check(_host(controller).beginTransientEdit(draft)).isTrue;
      check(_host(controller).hasTransientEdit).isTrue;
      check(controller.value).equals(draft);
      check(controller.undoDepth).equals(0);

      check(_host(controller).applyTransientEdit(next)).isTrue;
      check(controller.value).equals(next);
      check(controller.undoDepth).equals(0);

      check(_host(controller).commitTransientEdit(committed)).isTrue;
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(committed);
      check(controller.undoDepth).equals(1);

      controller.undo();
      check(controller.value).equals(baseline);
      controller.redo();
      check(controller.value).equals(committed);
    });

    test('unchanged commit installs selection without disturbing redo', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.insertSymbol('y');
      controller.undo();
      final baseline = controller.value;
      final depth = controller.undoDepth;
      check(controller.canRedo).isTrue;
      final committed = EditorState(
        document: baseline.document,
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );

      check(_host(controller).beginTransientEdit(_textDraft('draft'))).isTrue;
      check(_host(controller).commitTransientEdit(committed)).isTrue;
      check(controller.value).equals(committed);
      check(controller.undoDepth).equals(depth);
      check(controller.canRedo).isTrue;
      controller.redo();
      check(controller.latex).equals('xy');
    });

    test('selection-only value assignment during apply keeps the session', () {
      final controller = _rawController();
      final raw = _firstRaw(controller.document);
      _selectRaw(controller, raw.id);
      final baseline = controller.value;
      final session = _startRaw(controller);
      var reassigned = false;
      controller.addListener(() {
        if (reassigned) return;
        reassigned = true;
        controller.value = EditorState(
          document: controller.document,
          selection: MathSelection.collapsed(
            MathPosition(slotPath: session.textPath, offset: 1),
          ),
        );
      });

      _applyRaw(controller, session, 'abc');
      check(reassigned).isTrue;
      check(_host(controller).hasTransientEdit).isTrue;
      check(controller.selection.extent.offset).equals(1);
      check(controller.undoDepth).equals(0);

      _applyRaw(controller, session, 'a+b');
      check(_host(controller).hasTransientEdit).isTrue;
      _commitRaw(controller, session);
      check(_host(controller).hasTransientEdit).isFalse;

      controller.undo();
      check(controller.value).equals(baseline);
      check(_containsText(controller.document)).isFalse;
      controller.redo();
      check(_containsText(controller.document)).isFalse;
    });

    test('cancel restores the exact baseline and preserves history', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.insertSymbol('y');
      controller.undo();
      final baseline = controller.value;
      final depth = controller.undoDepth;
      check(controller.canRedo).isTrue;

      check(_host(controller).beginTransientEdit(_textDraft('draft'))).isTrue;
      check(_host(controller).applyTransientEdit(_textDraft('next'))).isTrue;
      check(_host(controller).cancelTransientEdit()).isTrue;
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(controller.canRedo).isTrue;
      check(_host(controller).cancelTransientEdit()).isFalse;
      controller.redo();
      check(controller.latex).equals('xy');
    });

    test('direct readOnly cancels the exact baseline without history', () {
      final setup = _rawWithRedo();
      final controller = setup.controller;
      final baseline = setup.baseline;
      final depth = controller.undoDepth;
      _startRaw(controller);
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.readOnly = true;
      check(controller.effectiveReadOnly).isTrue;
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(controller.canRedo).isTrue;
      check(notifications).equals(1);

      controller.readOnly = false;
      controller.redo();
      check(controller.latex).equals('y');
      check(_containsText(controller.document)).isFalse;
    });

    test('a read-only field gates only its own paths', () {
      final setup = _rawWithRedo();
      final controller = setup.controller;
      final baseline = setup.baseline;
      final depth = controller.undoDepth;
      _startRaw(controller);
      final owner = Object();

      _host(controller).registerField(owner, readOnly: true);
      // No single-field fallback: an unfocused registration does not gate
      // controller-level work.
      check(controller.effectiveReadOnly).isFalse;
      check(_host(controller).readOnlyFor(owner)).isTrue;
      check(_host(controller).hasTransientEdit).isTrue;

      _host(controller).setFieldFocus(owner, focused: true);
      check(controller.effectiveReadOnly).isTrue;
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(controller.canRedo).isTrue;
    });

    test('updating a focused field to read-only cancels the transaction', () {
      final setup = _rawWithRedo();
      final controller = setup.controller;
      final baseline = setup.baseline;
      final owner = Object();
      _host(controller).registerField(owner, readOnly: false);
      _host(controller).setFieldFocus(owner, focused: true);
      _startRaw(controller);

      _host(controller).updateFieldReadOnly(owner, true);
      check(controller.effectiveReadOnly).isTrue;
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.canRedo).isTrue;
    });

    test('focusing a read-only field cancels the transaction', () {
      final setup = _rawWithRedo();
      final controller = setup.controller;
      final baseline = setup.baseline;
      final editable = Object();
      final readOnly = Object();
      _host(controller).registerField(editable, readOnly: false);
      _host(controller).registerField(readOnly, readOnly: true);
      check(controller.effectiveReadOnly).isFalse;
      _startRaw(controller);

      _host(controller).setFieldFocus(editable, focused: true);
      check(_host(controller).hasTransientEdit).isTrue;
      _host(controller).setFieldFocus(readOnly, focused: true);
      check(controller.effectiveReadOnly).isTrue;
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.canRedo).isTrue;
    });

    test('unregistering an unfocused field leaves the gate to focus', () {
      final setup = _rawWithRedo();
      final controller = setup.controller;
      final baseline = setup.baseline;
      final editable = Object();
      final readOnly = Object();
      _host(controller).registerField(editable, readOnly: false);
      _host(controller).registerField(readOnly, readOnly: true);
      check(controller.effectiveReadOnly).isFalse;
      _startRaw(controller);

      _host(controller).unregisterField(editable);
      check(controller.effectiveReadOnly).isFalse;
      check(_host(controller).readOnlyFor(readOnly)).isTrue;
      check(_host(controller).hasTransientEdit).isTrue;

      _host(controller).setFieldFocus(readOnly, focused: true);
      check(controller.effectiveReadOnly).isTrue;
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.canRedo).isTrue;
    });

    test('read-only changes without a transaction remain silent', () {
      final controller = MathEditingController(initialLatex: 'x');
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.readOnly = true;
      controller.readOnly = false;
      final owner = Object();
      _host(controller).registerField(owner, readOnly: true);
      _host(controller).unregisterField(owner);
      check(notifications).equals(0);
      check(controller.latex).equals('x');
    });

    test('_apply mutation runs on the baseline and never undoes to text', () {
      final controller = _rawController();
      final raw = _firstRaw(controller.document);
      _selectRaw(controller, raw.id);
      final baseline = controller.value;
      _startRaw(controller);

      controller.insertNode(controller.nodes.symbol('!'));
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.document.root.children.single).isA<SymbolNode>();
      check(controller.latex).equals('!');
      check(controller.undoDepth).equals(1);

      controller.undo();
      check(controller.value).equals(baseline);
      check(_containsText(controller.document)).isFalse;
      controller.redo();
      check(controller.latex).equals('!');
      check(_containsText(controller.document)).isFalse;
    });

    test('a no-op _apply still restores and notifies cancellation', () {
      final controller = MathEditingController();
      final baseline = controller.value;
      check(_host(controller).beginTransientEdit(_textDraft('draft'))).isTrue;
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.clear();
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(0);
      check(notifications).equals(1);
    });

    test('applyEdit cancels and ignores a transient precomputed state', () {
      final controller = _rawController();
      _selectRaw(controller, _firstRaw(controller.document).id);
      final baseline = controller.value;
      _startRaw(controller);
      check(baseline.document.root.children.single).isA<RawLatexNode>();
      final poison = _symbolState('poison', 'p');
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.applyEdit(poison);
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(0);
      check(notifications).equals(1);
    });

    test('undo during a session never puts transient text on redo', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.insertSymbol('y');
      final baseline = controller.value;
      check(_host(controller).beginTransientEdit(_textDraft('poison'))).isTrue;

      controller.undo();
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.latex).equals('x');
      check(controller.canRedo).isTrue;
      controller.redo();
      check(controller.value).equals(baseline);
      check(_containsText(controller.document)).isFalse;
    });

    test('redo during a session uses the baseline as current', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.insertSymbol('y');
      controller.undo();
      final baseline = controller.value;
      check(controller.canRedo).isTrue;
      check(_host(controller).beginTransientEdit(_textDraft('poison'))).isTrue;

      controller.redo();
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.latex).equals('xy');
      check(_containsText(controller.document)).isFalse;
      controller.undo();
      check(controller.value).equals(baseline);
      check(_containsText(controller.document)).isFalse;
    });

    test('undo with no history restores and notifies the baseline', () {
      final controller = MathEditingController(initialLatex: 'x');
      final baseline = controller.value;
      check(_host(controller).beginTransientEdit(_textDraft('poison'))).isTrue;
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.undo();
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.canRedo).isFalse;
      check(notifications).equals(1);
    });

    test('redo with no history restores and notifies the baseline', () {
      final controller = MathEditingController(initialLatex: 'x');
      final baseline = controller.value;
      check(_host(controller).beginTransientEdit(_textDraft('poison'))).isTrue;
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.redo();
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.canUndo).isFalse;
      check(notifications).equals(1);
    });

    test('programmatic replacement and reentrancy invalidate safely', () {
      final controller = MathEditingController(initialLatex: 'x');
      final baseline = controller.value;
      check(_host(controller).beginTransientEdit(_textDraft('draft'))).isTrue;
      final replacement = _symbolState('replacement', 'r');
      controller.value = replacement;
      check(_host(controller).hasTransientEdit).isFalse;
      check(_host(controller).applyTransientEdit(_symbolState('next', 'n')))
          .isFalse;
      check(_host(controller).commitTransientEdit(baseline)).isFalse;
      check(controller.value).equals(replacement);

      final second = MathEditingController(initialLatex: 'x');
      check(_host(second).beginTransientEdit(_textDraft('draft'))).isTrue;
      var replaced = false;
      second.addListener(() {
        if (replaced) return;
        replaced = true;
        second.value = replacement;
      });
      check(_host(second).applyTransientEdit(_textDraft('next'))).isTrue;
      check(replaced).isTrue;
      check(_host(second).hasTransientEdit).isFalse;
      check(_host(second).commitTransientEdit(baseline)).isFalse;
      check(second.value).equals(replacement);

      final third = MathEditingController(initialLatex: 'x');
      check(_host(third).beginTransientEdit(_textDraft('draft'))).isTrue;
      third.latex = 'q';
      check(_host(third).hasTransientEdit).isFalse;
      check(_host(third).commitTransientEdit(baseline)).isFalse;
      check(third.latex).equals('q');
    });

    test(
      'failed latex replacement preserves the transient restore baseline',
      () {
        final controller = MathEditingController(initialLatex: 'x');
        final baseline = controller.value;
        check(_host(controller).beginTransientEdit(_textDraft('draft'))).isTrue;
        final draft = controller.value;

        check(() => controller.latex = r'\frac{')
            .throws<LatexDecodeException>();

        check(_host(controller).hasTransientEdit).isTrue;
        check(identical(controller.value, draft)).isTrue;
        check(_host(controller).cancelTransientEdit()).isTrue;
        check(controller.value).equals(baseline);
        check(controller.undoDepth).equals(0);
      },
    );

    test('dispose clears the transaction baseline', () {
      final controller = MathEditingController(initialLatex: 'x');
      final binding = _host(controller);
      check(binding.beginTransientEdit(_textDraft('draft'))).isTrue;
      controller.dispose();
      check(binding.hasTransientEdit).isFalse;
      check(binding.commitTransientEdit(controller.value)).isFalse;
    });
  });

  group('raw session through the generic transaction', () {
    test('entry creates a same-id grapheme text node without history', () {
      final controller = _rawController();
      final raw = _firstRaw(controller.document);
      _selectRaw(controller, raw.id);
      final baseline = controller.value;
      final session = _startRaw(controller);
      final text = _findText(controller.document, raw.id);
      check(text).isNotNull();
      check(text!.id).equals(raw.id);
      check(text.body.length).equals(raw.latex.characters.length);
      check(controller.undoDepth).equals(0);

      check(_host(controller).cancelTransientEdit()).isTrue;
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(0);
      check(session.baseline).equals(baseline);
    });

    test(
      'a long raw session commits one exact non-coalescible baseline',
      () async {
        final controller = _rawController();
        final raw = _firstRaw(controller.document);
        _selectRaw(controller, raw.id);
        final baseline = controller.value;
        final session = _startRaw(controller);

        for (var i = 0; i < 20; i++) {
          _applyRaw(controller, session, 'x$i');
        }
        await Future<void>.delayed(const Duration(milliseconds: 550));
        _applyRaw(controller, session, r'\frac{a}{b}');
        check(controller.undoDepth).equals(0);

        final committed = _commitRaw(controller, session);
        check(_host(controller).hasTransientEdit).isFalse;
        check(controller.undoDepth).equals(1);
        controller.undo();
        check(controller.value).equals(baseline);
        check(identical(controller.document, baseline.document)).isTrue;
        check(controller.canRedo).isTrue;
        controller.redo();
        check(controller.value).equals(committed);
      },
    );

    test('unchanged raw commit restores the exact baseline and keeps redo', () {
      final controller = _rawController();
      final raw = _firstRaw(controller.document);
      _selectRaw(controller, raw.id);
      controller.insertSymbol('y');
      controller.undo();
      final baseline = controller.value;
      final depth = controller.undoDepth;
      check(controller.canRedo).isTrue;
      final session = _startRaw(controller);

      _applyRaw(controller, session, raw.latex);
      _commitRaw(controller, session);
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(controller.canRedo).isTrue;
      controller.redo();
      check(controller.latex).equals('y');
    });

    test('empty commit removes only the target node', () {
      final controller = _rawController(latex: r'x+\mathbf{x}+y');
      final nodes = controller.document.root.children;
      final raw = nodes[2] as RawLatexNode;
      _selectRaw(controller, raw.id);
      final before = List<MathNode>.of(nodes);
      final session = _startRaw(controller);

      _applyRaw(controller, session, '');
      _commitRaw(controller, session);
      check(controller.latex).equals('x++y');
      check(controller.document.root.length).equals(4);
      check(identical(controller.document.root.children[0], before[0])).isTrue;
      check(identical(controller.document.root.children[1], before[1])).isTrue;
      check(identical(controller.document.root.children[2], before[3])).isTrue;
      check(identical(controller.document.root.children[3], before[4])).isTrue;
    });

    test(
      'valid commit reuses the raw id and selects every replacement root',
      () {
        final controller = _rawController(latex: r'x+\mathbf{x}+y');
        final raw = controller.document.root.children[2] as RawLatexNode;
        _selectRaw(controller, raw.id);
        final baseline = controller.value;
        final session = _startRaw(controller);
        const source = r'\frac{a}{b}+c';

        _applyRaw(
          controller,
          session,
          source,
          selection: _sourceSelection(session, source, collapsed: false),
        );
        _commitRaw(controller, session);
        check(controller.latex).equals(r'x+\frac{a}{b}+c+y');
        check(controller.document.root.children[2].id).equals(raw.id);
        check(controller.document.root.children[2]).isA<FractionNode>();
        check(_allIds(controller.document).length).equals(9);
        check(controller.selection).equals(
          MathSelection(
            base: MathPosition(offset: 2),
            extent: MathPosition(offset: 5),
          ),
        );

        controller.undo();
        check(controller.value).equals(baseline);
      },
    );

    test(
      'collapsed source commit places the caret after replacement roots',
      () {
        final controller = _rawController();
        final session = _startRaw(controller);
        const source = 'a+b';
        _applyRaw(
          controller,
          session,
          source,
          selection: _sourceSelection(session, source, collapsed: true),
        );
        _commitRaw(controller, session);
        check(controller.document.root.length).equals(3);
        check(controller.selection)
            .equals(MathSelection.collapsed(MathPosition(offset: 3)));
      },
    );

    test('invalid commit retains an exact raw node with the original id', () {
      final controller = _rawController();
      final raw = _firstRaw(controller.document);
      final session = _startRaw(controller);
      const invalid = r'\definitelyNotACommand{';
      _applyRaw(controller, session, invalid);
      _commitRaw(controller, session);
      final fallback = controller.document.root.children.single;
      check(fallback).isA<RawLatexNode>();
      check(fallback.id).equals(raw.id);
      check((fallback as RawLatexNode).latex).equals(invalid);
      check(controller.undoDepth).equals(1);
    });

    test('cancel restores raw baseline without disturbing undo or redo', () {
      final controller = _rawController();
      final raw = _firstRaw(controller.document);
      _selectRaw(controller, raw.id);
      controller.insertSymbol('y');
      controller.undo();
      final baseline = controller.value;
      final depth = controller.undoDepth;
      check(controller.canRedo).isTrue;
      final session = _startRaw(controller);

      _applyRaw(controller, session, r'\frac{a}{b}');
      check(_host(controller).cancelTransientEdit()).isTrue;
      check(_host(controller).hasTransientEdit).isFalse;
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(controller.canRedo).isTrue;
      check(_host(controller).cancelTransientEdit()).isFalse;
      controller.redo();
      check(controller.latex).equals('y');
    });
  });
}
