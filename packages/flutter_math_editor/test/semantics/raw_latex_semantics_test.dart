/// Raw-source semantics value, selection and clipboard action regressions.
library;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction, SemanticsData;
import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        MathDocument,
        MathPosition,
        MathSelection,
        MathSlot,
        RawLatexNode,
        SymbolNode;

import '../input/raw_latex_test_support.dart';

const _rawSource = r'\mathbb{R}';
const _selectAllAction = CustomSemanticsAction(label: 'Select all');

SemanticsData _data(WidgetTester tester) => tester
    .getSemantics(find.byKey(const ValueKey<String>('math-field-semantics')))
    .getSemanticsData();

void _perform(WidgetTester tester, SemanticsAction action, [Object? args]) {
  final node = tester.getSemantics(
    find.byKey(const ValueKey<String>('math-field-semantics')),
  );
  node.owner!.performAction(node.id, action, args);
}

MathSelection _rawSelection() => MathSelection(
  base: MathPosition(offset: 0),
  extent: MathPosition(offset: 1),
);

void main() {
  testWidgets('raw mode announces source editing and exposes source actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final clipboard = InMemoryMathClipboard();
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    controller.selection = _rawSelection();
    await pumpRawField(tester, controller, clipboard: clipboard);

    await doubleTapRaw(tester, raw);

    var data = _data(tester);
    check(data.value).equals(_rawSource);
    check(data.hint.toLowerCase().contains('raw')).isTrue;
    check(data.textSelection!.baseOffset).equals(0);
    check(data.textSelection!.extentOffset).equals(_rawSource.length);
    check(data.hasAction(SemanticsAction.setSelection)).isTrue;
    check(data.hasAction(SemanticsAction.copy)).isTrue;
    check(data.hasAction(SemanticsAction.cut)).isTrue;
    check(data.hasAction(SemanticsAction.customAction)).isTrue;

    _perform(tester, SemanticsAction.setSelection, <String, int>{
      'base': 2,
      'extent': 5,
    });
    await tester.pump();
    check(controller.selection.base.offset).equals(2);
    check(controller.selection.extent.offset).equals(5);

    _perform(tester, SemanticsAction.copy);
    await tester.pump();
    check(clipboard.text).equals('ath');
    _perform(tester, SemanticsAction.cut);
    await tester.pump();
    check(sourceOf(controller, raw.id)).equals(r'\mbb{R}');
    check(controller.document.root.children.last is SymbolNode).isTrue;

    _perform(tester, SemanticsAction.paste);
    await tester.pump();
    await tester.pump();
    check(sourceOf(controller, raw.id)).equals(_rawSource);
    check(controller.document.root.children.last is SymbolNode).isTrue;

    _perform(
      tester,
      SemanticsAction.customAction,
      CustomSemanticsAction.getIdentifier(_selectAllAction),
    );
    await tester.pump();
    check(controller.selection.base.offset).equals(0);
    check(controller.selection.extent.offset).equals(_rawSource.length);
    check(controller.selection.base.slotPath.isNotEmpty).isTrue;
    data = _data(tester);
    check(data.hasAction(SemanticsAction.copy)).isTrue;
    handle.dispose();
  });

  testWidgets('raw semantics selection uses UTF-16 grapheme boundaries', (
    tester,
  ) async {
    const source = 'e\u0301+👩‍💻';
    final handle = tester.ensureSemantics();
    final controller = MathEditingController();
    final raw = RawLatexNode(id: 'raw', latex: source);
    controller.value = EditorState(
      document: MathDocument(root: MathSlot([raw])),
      selection: _rawSelection(),
    );
    await pumpRawField(tester, controller);

    await doubleTapRaw(tester, raw);

    final data = _data(tester);
    check(data.value).equals(source);
    check(data.textSelection!.baseOffset).equals(0);
    check(data.textSelection!.extentOffset).equals(source.length);
    check(controller.selection.extent.offset).equals(3);

    _perform(tester, SemanticsAction.setSelection, <String, int>{
      'base': 3,
      'extent': 8,
    });
    await tester.pump();
    check(controller.selection.base.offset).equals(2);
    check(controller.selection.extent.offset).equals(3);
    handle.dispose();
  });

  testWidgets('outgoing raw semantics selection is normalized', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    controller.selection = _rawSelection();
    await pumpRawField(tester, controller);
    await doubleTapRaw(tester, raw);

    _perform(tester, SemanticsAction.setSelection, <String, int>{
      'base': 5,
      'extent': 2,
    });
    await tester.pump();

    final data = _data(tester);
    check(data.textSelection!.baseOffset).equals(2);
    check(data.textSelection!.extentOffset).equals(5);
    check(controller.selection.base.offset).equals(5);
    check(controller.selection.extent.offset).equals(2);
    handle.dispose();
  });
}
