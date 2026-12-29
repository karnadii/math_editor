/// User-level field, hardware, virtual-key and lifecycle raw-source regressions.
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextInputAction, TextSelection;
import 'package:flutter/widgets.dart'
    show
        Action,
        Actions,
        CallbackAction,
        FocusNode,
        Intent,
        LogicalKeySet,
        Semantics,
        Shortcuts,
        SizedBox,
        StringCharacters,
        ValueChanged,
        Widget;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor/editor_internals.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart'
    show
        MathKeyConfig,
        MathKeyboardLayout,
        MathKeyboardTab,
        presetKey,
        presetSymbol;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/editor_internals.dart' show MatrixEditing;
import 'package:math_editor_core/math_editor_core.dart'
    show
        BigOpNode,
        CommandBufferNode,
        EditorState,
        FractionNode,
        LatexCodec,
        MathDocument,
        MathPosition,
        MathSelection,
        MathSlot,
        MatrixNode,
        RawLatexNode,
        SlotSegment,
        SymbolKind,
        SymbolNode,
        TextNode;

import '../input/raw_latex_test_support.dart';

const _rawSource = r'\mathbb{R}';

Widget _field(
  MathEditingController controller,
  FocusNode focus, {
  bool readOnly = false,
  bool enabled = true,
  ValueChanged<String>? onChanged,
  ValueChanged<String>? onSubmit,
}) => MaterialApp(
  home: Scaffold(
    body: MathField(
      controller: controller,
      focusNode: focus,
      readOnly: readOnly,
      enabled: enabled,
      onChanged: onChanged,
      onSubmitted: onSubmit,
      keyboardType: MathKeyboardType.system,
    ),
  ),
);

MathSelection _rawSelection(int index) => MathSelection(
  base: MathPosition(offset: index),
  extent: MathPosition(offset: index + 1),
);

Future<void> _prepareRaw(
  WidgetTester tester,
  MathEditingController controller, {
  int index = 0,
}) async {
  controller.selection = _rawSelection(index);
  await tester.pump();
}

Future<void> _done(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
  await tester.pump();
}

class _AncestorIntent extends Intent {
  const _AncestorIntent(this.name);

  final String name;
}

Finder _keyboardKey(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

Future<FocusNode> _pumpHosted(
  WidgetTester tester,
  MathEditingController controller, {
  MathKeyboardLayout? layout,
}) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        layout: layout,
        // These tests are about the math keys; the regular keyboard over the
        // same source is in text_keyboard_test.dart.
        allowTextKeyboard: false,
        child: Scaffold(
          body: MathField(
            controller: controller,
            focusNode: focus,
            keyboardType: MathKeyboardType.custom,
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return focus;
}

MathKeyboardLayout _matrixKeyLayout(
  String label,
  void Function(MathKeyboardInput input) onInput,
) => MathKeyboardLayout(<MathKeyboardTab>[
  MathKeyboardTab(
    label: 'Matrix',
    rows: <List<MathKeyConfig>>[
      <MathKeyConfig>[
        MathKeyConfig(
          face: LatexFace(label),
          action: MathKeyFieldAction(onController: (_) {}, onInput: onInput),
          semanticLabel: label,
        ),
      ],
    ],
  ),
]);

(MathEditingController, MatrixNode, RawLatexNode) _rawMatrix(int rawCell) {
  final controller = MathEditingController(
    initialLatex: rawCell == 0
        ? r'\begin{pmatrix}\mathbb{R}&b\\c&d\end{pmatrix}'
        : r'\begin{pmatrix}a&b\\\mathbb{R}&d\end{pmatrix}',
  );
  final matrix = controller.document.root.children.single as MatrixNode;
  final raw = firstRaw(controller);
  controller.selection = MathSelection(
    base: MathPosition(
      slotPath: <SlotSegment>[SlotSegment(matrix.id, rawCell)],
      offset: 0,
    ),
    extent: MathPosition(
      slotPath: <SlotSegment>[SlotSegment(matrix.id, rawCell)],
      offset: 1,
    ),
  );
  return (controller, matrix, raw);
}

Future<void> _doubleTapRawCell(
  WidgetTester tester,
  MatrixNode matrix,
  int rawCell,
) async {
  final box = tester.renderObject<RenderMathEditableBox>(
    find
        .descendant(
          of: find.byType(MathField),
          matching: find.byType(RenderMathEditable),
        )
        .first,
  );
  final caret = box.hitMap.caretRect(
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(matrix.id, rawCell)],
      offset: 0,
    ),
  );
  final point = box.localToGlobal(caret.center);
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('double-tap enters a same-id grapheme TextNode source mirror', (
    tester,
  ) async {
    const source = 'e\u0301+👩‍💻';
    final controller = MathEditingController();
    final raw = RawLatexNode(id: 'raw', latex: source);
    controller.value = EditorState(
      document: MathDocument(root: MathSlot([raw])),
      selection: _rawSelection(0),
    );
    await pumpRawField(tester, controller);

    await doubleTapRaw(tester, raw);

    final text = sourceNode(controller, raw.id);
    check(text.id).equals(raw.id);
    check(text.body.children.map((node) => (node as SymbolNode).value))
        .deepEquals(source.characters.toList());
    check(controller.selection.base.offset).equals(0);
    check(controller.selection.extent.offset).equals(3);
    check(platformText(tester)).equals(source);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
  });

  testWidgets('an inactive command buffer elsewhere does not block raw entry', (
    tester,
  ) async {
    final controller = MathEditingController();
    final raw = RawLatexNode(id: 'raw', latex: _rawSource);
    controller.value = EditorState(
      document: MathDocument(
        root: MathSlot([raw, CommandBufferNode(id: 'command', buffer: 'frac')]),
      ),
      selection: _rawSelection(0),
    );
    await pumpRawField(tester, controller);

    await doubleTapRaw(tester, raw);

    check(controller.document.root.children.first).isA<TextNode>();
    check(controller.document.root.children.last).isA<CommandBufferNode>();
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
  });

  testWidgets('disabled and read-only fields cannot enter raw source editing', (
    tester,
  ) async {
    final disabled = MathEditingController(initialLatex: _rawSource);
    await pumpRawField(tester, disabled, enabled: false);
    final disabledRaw = firstRaw(disabled);
    final disabledValue = disabled.value;

    await doubleTapRaw(tester, disabledRaw);

    check(disabled.value).equals(disabledValue);
    check(allNodes(disabled).whereType<TextNode>()).isEmpty;
    check(ControllerHostBinding.of(disabled).hasTransientEdit).isFalse;

    await tester.pumpWidget(const SizedBox.shrink());
    final readOnly = MathEditingController(initialLatex: _rawSource);
    await pumpRawField(tester, readOnly, readOnly: true);
    final readOnlyRaw = firstRaw(readOnly);

    await doubleTapRaw(tester, readOnlyRaw);

    check(readOnly.selection).equals(_rawSelection(0));
    check(allNodes(readOnly).whereType<TextNode>()).isEmpty;
    check(ControllerHostBinding.of(readOnly).hasTransientEdit).isFalse;
  });

  testWidgets('special hardware characters are literal with no command mode', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller);
    await doubleTapRaw(tester, raw);
    final keys = <(LogicalKeyboardKey, String)>[
      (LogicalKeyboardKey.space, ' '),
      (LogicalKeyboardKey.backslash, r'\'),
      (LogicalKeyboardKey.bracketLeft, '{'),
      (LogicalKeyboardKey.bracketRight, '}'),
      (LogicalKeyboardKey.digit5, '%'),
      (LogicalKeyboardKey.digit6, '^'),
      (LogicalKeyboardKey.minus, '_'),
      (LogicalKeyboardKey.slash, '/'),
    ];
    for (final (key, character) in keys) {
      await pressKey(tester, key, character: character);
    }

    check(sourceOf(controller, raw.id)).equals(r' \{}%^_/');
    check(allNodes(controller).whereType<CommandBufferNode>()).isEmpty;
    expect(find.byType(CommandPopover), findsNothing);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
  });

  testWidgets('raw input cannot escape through an invalid selection', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller);
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    final siblingIds = controller.document.root.children
        .skip(1)
        .map((node) => node.id)
        .toList();
    await doubleTapRaw(tester, raw);
    controller.selection = MathSelection.collapsed(MathPosition(offset: 2));
    await tester.pump();

    await pressKey(tester, LogicalKeyboardKey.backspace);
    await pressKey(tester, LogicalKeyboardKey.delete);
    await pressKey(tester, LogicalKeyboardKey.keyA, character: 'q');
    await pressKey(tester, LogicalKeyboardKey.home);
    await pressKey(tester, LogicalKeyboardKey.end);

    check(sourceOf(controller, raw.id)).equals(_rawSource);
    check(platformText(tester)).equals(_rawSource);
    check(controller.document.root.children.skip(1).map((node) => node.id))
        .deepEquals(siblingIds);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;

    await updatePlatform(
      tester,
      _rawSource,
      selection: TextSelection(baseOffset: 0, extentOffset: _rawSource.length),
    );
    await pressKey(tester, LogicalKeyboardKey.escape);
    check(controller.value).equals(baseline);
  });

  testWidgets('raw Up/Down/Escape are consumed and Backspace cannot leave', (
    tester,
  ) async {
    final counts = <String, int>{'up': 0, 'down': 0, 'escape': 0};
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    final siblingId = controller.document.root.children.last.id;
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Shortcuts(
            shortcuts: <LogicalKeySet, Intent>{
              LogicalKeySet(LogicalKeyboardKey.arrowUp): const _AncestorIntent(
                'up',
              ),
              LogicalKeySet(LogicalKeyboardKey.arrowDown):
                  const _AncestorIntent('down'),
              LogicalKeySet(LogicalKeyboardKey.escape): const _AncestorIntent(
                'escape',
              ),
            },
            child: Actions(
              actions: <Type, Action<Intent>>{
                _AncestorIntent: CallbackAction<_AncestorIntent>(
                  onInvoke: (intent) =>
                      counts[intent.name] = counts[intent.name]! + 1,
                ),
              },
              child: MathField(
                controller: controller,
                focusNode: focus,
                keyboardType: MathKeyboardType.system,
              ),
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);
    await pressKey(tester, LogicalKeyboardKey.home);
    final beforeBackspace = sourceOf(controller, raw.id);

    await pressKey(tester, LogicalKeyboardKey.backspace);
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);

    check(sourceOf(controller, raw.id)).equals(beforeBackspace);
    check(controller.document.root.children.last.id).equals(siblingId);
    check(counts).deepEquals(<String, int>{'up': 0, 'down': 0, 'escape': 0});

    await pressKey(tester, LogicalKeyboardKey.escape);
    check(counts['escape']).equals(0);
    check(controller.value).equals(baseline);
    check(controller.document.root.children.last is SymbolNode).isTrue;
  });

  testWidgets('valid commit reparses structure and preserves siblings', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    final siblingIds = controller.document.root.children
        .skip(1)
        .map((node) => node.id)
        .toList();
    await pumpRawField(tester, controller);
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);

    await updatePlatform(tester, r'\frac{a}{b}');
    await _done(tester);

    check(controller.document.root.children.first).isA<FractionNode>();
    check(controller.document.root.children.skip(1).map((node) => node.id))
        .deepEquals(siblingIds);
    check(controller.canUndo).isTrue;
    controller.undo();
    check(controller.value).equals(baseline);
  });

  testWidgets('invalid commit remains exact editable raw LaTeX', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller);
    await doubleTapRaw(tester, raw);
    const invalid = r'\definitelyNotACommand{';

    await updatePlatform(tester, invalid);
    await _done(tester);

    final fallback = firstRaw(controller);
    check(fallback).isA<RawLatexNode>();
    check(fallback.latex).equals(invalid);
  });

  testWidgets('empty commit removes only the raw target', (tester) async {
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    final siblingIds = controller.document.root.children
        .skip(1)
        .map((node) => node.id)
        .toList();
    await pumpRawField(tester, controller);
    await doubleTapRaw(tester, raw);

    await updatePlatform(tester, '');
    await _done(tester);

    check(controller.document.root.children.map((node) => node.id))
        .deepEquals(siblingIds);
    check(controller.selection)
        .equals(MathSelection.collapsed(MathPosition(offset: 0)));
  });

  testWidgets('unchanged commit restores the exact baseline without history', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller);
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);

    await updatePlatform(tester, _rawSource);
    await _done(tester);

    check(controller.value).equals(baseline);
    check(controller.canUndo).isFalse;
    check(controller.canRedo).isFalse;
  });

  testWidgets('one commit baseline gives exact undo and redo snapshots', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller);
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, r'\sqrt{y}');
    await _done(tester);
    final committed = controller.value;

    await pressKey(
      tester,
      LogicalKeyboardKey.keyZ,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.value).equals(baseline);
    await pressKey(
      tester,
      LogicalKeyboardKey.keyY,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.value).equals(committed);
  });

  testWidgets(
    'Ctrl+Z discards a draft then undoes prior history, not the draft',
    (tester) async {
      final controller = MathEditingController(initialLatex: '$_rawSource+x');
      final raw = firstRaw(controller);
      await pumpRawField(tester, controller);
      final original = controller.value;
      await pressKey(tester, LogicalKeyboardKey.keyZ, character: 'z');
      final withHistory = controller.value;
      check(controller.canUndo).isTrue;
      await _prepareRaw(tester, controller);
      final rawBaseline = controller.value;
      await doubleTapRaw(tester, raw);
      await updatePlatform(tester, 'raw draft');

      await pressKey(
        tester,
        LogicalKeyboardKey.keyZ,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      check(controller.value).equals(original);
      check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
      check(allNodes(controller).whereType<TextNode>()).isEmpty;
      check(controller.canRedo).isTrue;
      await pressKey(
        tester,
        LogicalKeyboardKey.keyY,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.value).equals(rawBaseline);
      check(controller.document).equals(withHistory.document);
      check(allNodes(controller).whereType<TextNode>()).isEmpty;
    },
  );

  testWidgets('Ctrl+Z without history restores the baseline and is consumed', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var ancestorUndo = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Shortcuts(
            shortcuts: <LogicalKeySet, Intent>{
              LogicalKeySet(
                LogicalKeyboardKey.controlLeft,
                LogicalKeyboardKey.keyZ,
              ): const _AncestorIntent(
                'undo',
              ),
            },
            child: Actions(
              actions: <Type, Action<Intent>>{
                _AncestorIntent: CallbackAction<_AncestorIntent>(
                  onInvoke: (intent) => ancestorUndo++,
                ),
              },
              child: MathField(
                controller: controller,
                focusNode: focus,
                keyboardType: MathKeyboardType.system,
              ),
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'raw draft');

    await pressKey(
      tester,
      LogicalKeyboardKey.keyZ,
      modifier: LogicalKeyboardKey.controlLeft,
    );

    check(ancestorUndo).equals(0);
    check(controller.value).equals(baseline);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(controller.canUndo).isFalse;
    check(controller.canRedo).isFalse;
    check(allNodes(controller).whereType<TextNode>()).isEmpty;
  });

  testWidgets('Redo during a draft never exposes transient source content', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller);
    final original = controller.value;
    await pressKey(tester, LogicalKeyboardKey.keyZ, character: 'z');
    final withHistory = controller.value;
    await pressKey(
      tester,
      LogicalKeyboardKey.keyZ,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.value).equals(original);
    check(controller.canRedo).isTrue;
    await _prepareRaw(tester, controller);
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'raw draft');

    await pressKey(
      tester,
      LogicalKeyboardKey.keyY,
      modifier: LogicalKeyboardKey.controlLeft,
    );

    check(controller.value).equals(withHistory);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(controller.canRedo).isFalse;
    check(allNodes(controller).whereType<TextNode>()).isEmpty;
  });

  testWidgets('hardware Enter commits without onSubmitted', (tester) async {
    var submissions = 0;
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller, onSubmit: (_) => submissions++);
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'a+b');

    await pressKey(tester, LogicalKeyboardKey.enter);

    check(submissions).equals(0);
    check(controller.latex).equals('a+b');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });

  testWidgets('Escape and blur restore the exact raw selection and history', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    final focus = await pumpRawField(tester, controller);
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'changed');

    await pressKey(tester, LogicalKeyboardKey.escape);
    check(controller.value).equals(baseline);
    check(controller.canUndo).isFalse;
    check(controller.canRedo).isFalse;

    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'changed again');
    focus.unfocus();
    await tester.pump();
    check(controller.value).equals(baseline);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(platformText(tester)).equals(LatexCodec.encode(baseline.document));
  });

  testWidgets('read-only toggle cancels raw source editing', (tester) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    final focus = await pumpRawField(tester, controller);
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'discarded');

    await tester.pumpWidget(_field(controller, focus, readOnly: true));
    await tester.pump();

    check(controller.value).equals(baseline);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });

  testWidgets('controller swap cancels the old session before detaching', (
    tester,
  ) async {
    final oldController = MathEditingController(initialLatex: _rawSource);
    final oldRaw = firstRaw(oldController);
    final focus = await pumpRawField(tester, oldController);
    await _prepareRaw(tester, oldController);
    final oldBaseline = oldController.value;
    await doubleTapRaw(tester, oldRaw);
    await updatePlatform(tester, 'discarded on swap');
    final newController = MathEditingController(initialLatex: 'new');
    final newValue = newController.value;

    await tester.pumpWidget(_field(newController, focus));
    await tester.pump();

    check(oldController.value).equals(oldBaseline);
    check(ControllerHostBinding.of(oldController).hasTransientEdit).isFalse;
    check(newController.value).equals(newValue);
    check(ControllerHostBinding.of(newController).hasTransientEdit).isFalse;
  });

  testWidgets('focused to unfocused focus-node swap cancels a raw draft', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    final firstFocus = FocusNode();
    final secondFocus = FocusNode();
    addTearDown(firstFocus.dispose);
    addTearDown(secondFocus.dispose);
    await tester.pumpWidget(_field(controller, firstFocus));
    firstFocus.requestFocus();
    await tester.pump();
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'discarded on focus-node swap');
    check(firstFocus.hasFocus).isTrue;
    check(secondFocus.hasFocus).isFalse;

    await tester.pumpWidget(_field(controller, secondFocus));
    await tester.pump();

    check(controller.value).equals(baseline);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(controller.canUndo).isFalse;
    check(controller.canRedo).isFalse;
    check(allNodes(controller).whereType<TextNode>()).isEmpty;
    check(secondFocus.hasFocus).isFalse;
  });

  testWidgets('dispose cancels a shared controller raw transaction', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller);
    await _prepareRaw(tester, controller);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'discarded');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    check(controller.value).equals(baseline);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });

  testWidgets('synchronous onChanged replacement invalidates the new session', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final mirrors = <String>[];
    var replaced = false;
    await tester.pumpWidget(
      _field(
        controller,
        focus,
        onChanged: (_) {
          mirrors.add(platformText(tester));
          if (replaced) return;
          replaced = true;
          controller.value = EditorState(
            document: MathDocument(
              root: MathSlot([
                SymbolNode(
                  id: 'replacement',
                  value: 'z',
                  kind: SymbolKind.variable,
                ),
              ]),
            ),
            selection: MathSelection.collapsed(MathPosition(offset: 1)),
          );
        },
      ),
    );
    focus.requestFocus();
    await tester.pump();

    await doubleTapRaw(tester, raw);

    check(mirrors.first).equals(_rawSource);
    check(controller.latex).equals('z');
    check(controller.document.root.children.single.id).equals('replacement');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(allNodes(controller).whereType<TextNode>()).isEmpty;
    check(platformText(tester)).equals('z');
  });

  testWidgets('nested raw edits preserve mixed siblings and parent slots', (
    tester,
  ) async {
    final controller = MathEditingController(
      initialLatex: r'a+\frac{\mathbb{R}}{b}+x',
    );
    final fraction = controller.document.root.children
        .whereType<FractionNode>()
        .single;
    final raw = fraction.numerator.children.single as RawLatexNode;
    final denominator = fraction.denominator;
    await pumpRawField(tester, controller);
    await _prepareRaw(tester, controller, index: 0);
    controller.selection = MathSelection(
      base: MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 0,
      ),
      extent: MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 1,
      ),
    );
    await tester.pump();

    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, r'\sqrt{y}');
    await _done(tester);

    final updatedFraction = controller.document.root.children
        .whereType<FractionNode>()
        .single;
    check(updatedFraction.id).equals(fraction.id);
    check(updatedFraction.denominator).equals(denominator);
    check(updatedFraction.numerator.children.single.id).equals(raw.id);
    check(controller.document.root.children.length).equals(5);
    check(controller.document.root.children.last is SymbolNode).isTrue;
  });

  testWidgets('select-all and clipboard operations stay in the source buffer', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard();
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller, clipboard: clipboard);
    await doubleTapRaw(tester, raw);
    await pressKey(tester, LogicalKeyboardKey.home);

    await pressKey(
      tester,
      LogicalKeyboardKey.keyA,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.selection.base.offset).equals(0);
    check(controller.selection.extent.offset).equals(_rawSource.length);
    check(controller.selection.extent.slotPath.isNotEmpty).isTrue;

    await pressKey(
      tester,
      LogicalKeyboardKey.keyC,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(clipboard.text).equals(_rawSource);
    await pressKey(
      tester,
      LogicalKeyboardKey.keyX,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(sourceOf(controller, raw.id)).isEmpty;
    check(controller.document.root.children.last is SymbolNode).isTrue;

    await pressKey(
      tester,
      LogicalKeyboardKey.keyV,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    await tester.pump();
    await tester.pump();
    check(sourceOf(controller, raw.id)).equals(_rawSource);
    check(controller.document.root.children.last is SymbolNode).isTrue;
  });

  testWidgets('hosted custom keyboard stays in raw source mode', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    await _pumpHosted(tester, controller);
    expect(find.byType(MathKeyboard), findsOneWidget);
    check(tester.testTextInput.isVisible).equals(false);

    await doubleTapRaw(tester, raw);
    await tester.pump();
    // A raw session is a transient TextNode but it no longer
    // raises the device keyboard in custom mode.
    check(tester.testTextInput.isVisible).equals(false);
    final inputType =
        tester.testTextInput.setClientArgs!['inputType']
            as Map<String, dynamic>;
    check(inputType['name']).equals('TextInputType.none');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MathKeyboard), findsOneWidget);
  });

  testWidgets('printable virtual Power/Subscript/Command remain literal', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    // Subscript is in the Power popup and Command on f(x). Put the
    // shipped definitions on one tab so the raw session sees all three.
    final standard = MathKeyboardLayout.standard.tabs;
    final numbers = standard.singleWhere((tab) => tab.id == '123');
    final functions = standard.singleWhere((tab) => tab.id == 'fx');
    final power = numbers.rows
        .expand((row) => row)
        .singleWhere((key) => key.id == 'power');
    final command = functions.rows
        .expand((row) => row)
        .singleWhere((key) => key.id == 'command');
    final layout = MathKeyboardLayout(<MathKeyboardTab>[
      MathKeyboardTab(
        label: 'Raw',
        rows: <List<MathKeyConfig>>[
          <MathKeyConfig>[power, power.alternates.single, command],
        ],
      ),
    ]);
    await _pumpHosted(tester, controller, layout: layout);

    await doubleTapRaw(tester, raw);
    await tester.tap(_keyboardKey('Power, long-press for Subscript'));
    await tester.pump();
    await tester.tap(_keyboardKey('Subscript'));
    await tester.pump();
    await tester.tap(_keyboardKey('Command'));
    await tester.pump();

    check(sourceOf(controller, raw.id)).equals(r'^_\');
    check(allNodes(controller).whereType<CommandBufferNode>()).isEmpty;
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
  });

  testWidgets(
    'printable virtual symbols stay literal in an active raw session',
    (tester) async {
      final controller = MathEditingController(initialLatex: _rawSource);
      final raw = firstRaw(controller);
      await _pumpHosted(
        tester,
        controller,
        layout: MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'Symbols',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[
                presetKey(
                  face: const TextFace('7'),
                  action: presetSymbol('7'),
                  semanticLabel: '7',
                ),
              ],
            ],
          ),
        ]),
      );
      await doubleTapRaw(tester, raw);
      await updatePlatform(
        tester,
        _rawSource,
        selection: TextSelection.collapsed(offset: _rawSource.length),
      );

      await tester.tap(_keyboardKey('7'));
      await tester.pump();

      check(sourceOf(controller, raw.id)).equals('${_rawSource}7');
      check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
      check(allNodes(controller).whereType<CommandBufferNode>()).isEmpty;
    },
  );

  testWidgets('shipped command-style virtual keys insert literal raw source', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    await _pumpHosted(tester, controller);
    await doubleTapRaw(tester, raw);
    await updatePlatform(
      tester,
      _rawSource,
      selection: TextSelection.collapsed(offset: _rawSource.length),
    );

    await tester.tap(_keyboardKey('pi'));
    await tester.pump();

    check(sourceOf(controller, raw.id)).equals('$_rawSource\\pi');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
    check(allNodes(controller).whereType<CommandBufferNode>()).isEmpty;
  });

  testWidgets(
    'structural virtual Fraction commits raw before its normal action',
    (tester) async {
      final controller = MathEditingController(initialLatex: _rawSource);
      final raw = firstRaw(controller);
      await _pumpHosted(tester, controller);
      await doubleTapRaw(tester, raw);
      await updatePlatform(tester, 'a');

      await tester.tap(_keyboardKey('Fraction'));
      await tester.pump();

      check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
      expect(find.byType(MathKeyboard), findsOneWidget);
      check(controller.document.root.children.single).isA<FractionNode>();
      check(controller.undoDepth).equals(2);
      final numerator =
          (controller.document.root.children.single as FractionNode)
                  .numerator
                  .children
                  .single
              as SymbolNode;
      check(numerator.value).equals('a');
    },
  );

  testWidgets('structural virtual template and matrix commit raw first', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final raw = firstRaw(controller);
    await _pumpHosted(tester, controller);
    await tester.tap(_keyboardKey('Show functions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await doubleTapRaw(tester, raw);
    await updatePlatform(tester, 'a');

    await tester.tap(_keyboardKey('Integral, long-press for Derivative'));
    await tester.pump();
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(controller.undoDepth).equals(2);
    check(allNodes(controller).whereType<BigOpNode>()).isNotEmpty;
    check(controller.document.root.children.first).isA<SymbolNode>();
    check((controller.document.root.children.first as SymbolNode).value)
        .equals('a');
    check(allNodes(controller).whereType<TextNode>()).isEmpty;

    final second = MathEditingController(initialLatex: _rawSource);
    final secondRaw = firstRaw(second);
    await _pumpHosted(tester, second);
    await tester.tap(_keyboardKey('Show functions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await doubleTapRaw(tester, secondRaw);
    await updatePlatform(tester, 'b');
    await tester.tap(_keyboardKey('Parenthesized matrix'));
    await tester.pump();
    check(ControllerHostBinding.of(second).hasTransientEdit).isFalse;
    check(second.undoDepth).equals(2);
    check(allNodes(second).whereType<MatrixNode>()).isNotEmpty;
    check(second.document.root.children.first).isA<SymbolNode>();
    check((second.document.root.children.first as SymbolNode).value)
        .equals('b');
    check(allNodes(second).whereType<TextNode>()).isEmpty;
  });

  testWidgets(
    'hardware Ctrl+Enter commits raw inside a matrix before add row',
    (tester) async {
      final (controller, matrix, _) = _rawMatrix(0);
      await pumpRawField(tester, controller);
      await _doubleTapRawCell(tester, matrix, 0);
      await updatePlatform(tester, 'z');

      await pressKey(
        tester,
        LogicalKeyboardKey.enter,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      final updatedMatrix =
          controller.document.root.children.single as MatrixNode;
      check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
      check(updatedMatrix.rows.length).equals(3);
      check(
        LatexCodec.encode(MathDocument(root: updatedMatrix.rows.first.first)),
      ).equals('z');
      check(controller.undoDepth).equals(2);
      check(allNodes(controller).whereType<RawLatexNode>()).isEmpty;
    },
  );

  testWidgets('hosted matrix navigation and removal commit raw first', (
    tester,
  ) async {
    Future<void> run({
      required String label,
      required int rawCell,
      required void Function(MathEditingController controller) verify,
      required void Function(MathKeyboardInput input) action,
    }) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final (controller, matrix, raw) = _rawMatrix(rawCell);
      await _pumpHosted(
        tester,
        controller,
        layout: _matrixKeyLayout(label, action),
      );
      check(controller.document.root.children.single).isA<MatrixNode>();
      check(raw.latex).equals(_rawSource);
      await _doubleTapRawCell(tester, matrix, rawCell);
      check(sourceOf(controller, raw.id)).equals(_rawSource);
      check(MatrixEditing.locate(controller.value)).isNotNull;
      await updatePlatform(tester, 'z');

      await tester.tap(_keyboardKey(label));
      await tester.pump();

      check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
      check(allNodes(controller).whereType<TextNode>()).isEmpty;
      verify(controller);
    }

    await run(
      label: 'Next cell',
      rawCell: 0,
      action: (input) => input.nextMatrixCell(),
      verify: (controller) {
        check(controller.latex).equals(r'\begin{pmatrix}z&b\\c&d\end{pmatrix}');
        final location = MatrixEditing.locate(controller.value);
        check(
          location,
          because: 'selection: ${controller.selection}',
        ).isNotNull;
        check(location!.cellIndex).equals(1);
        check(controller.undoDepth).equals(1);
      },
    );
    await run(
      label: 'Previous cell',
      rawCell: 2,
      action: (input) => input.previousMatrixCell(),
      verify: (controller) {
        check(controller.latex).equals(r'\begin{pmatrix}a&b\\z&d\end{pmatrix}');
        final location = MatrixEditing.locate(controller.value);
        check(
          location,
          because: 'selection: ${controller.selection}',
        ).isNotNull;
        check(location!.cellIndex).equals(1);
        check(controller.undoDepth).equals(1);
      },
    );
    await run(
      label: 'Remove row',
      rawCell: 0,
      action: (input) => input.removeMatrixRow(),
      verify: (controller) {
        final matrix = controller.document.root.children.single as MatrixNode;
        check(matrix.rows.length).equals(1);
        check(controller.undoDepth).equals(2);
      },
    );
    await run(
      label: 'Remove column',
      rawCell: 0,
      action: (input) => input.removeMatrixColumn(),
      verify: (controller) {
        final matrix = controller.document.root.children.single as MatrixNode;
        check(matrix.rows.every((row) => row.length == 1)).isTrue;
        check(controller.undoDepth).equals(2);
      },
    );
  });
}
