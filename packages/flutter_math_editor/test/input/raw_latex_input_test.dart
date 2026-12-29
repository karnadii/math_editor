/// Raw input delegate, bridge and asynchronous clipboard regressions.
library;

import 'dart:async';

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextInputAction, TextRange, TextSelection;
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/input/math_actions.dart';
import 'package:flutter_math_editor/src/input/math_input_facade.dart';
import 'package:flutter_math_editor/src/input/math_shortcuts.dart';
import 'package:flutter_math_editor/src/input/raw_latex_editing.dart';
import 'package:flutter_math_editor/src/input/text_input_bridge.dart';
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

import 'raw_latex_test_support.dart';

const _rawSource = r'\mathbb{R}';

final class _PendingClipboard extends MathClipboard {
  final Completer<String?> pending = Completer<String?>();
  String? mirror;

  @override
  String? read() => mirror;

  @override
  void write(String text) => mirror = text;

  @override
  void clear() => mirror = null;

  @override
  Future<void> setPlainText(String text) async => mirror = text;

  @override
  Future<String?> getPlainText() => pending.future;
}

final class _NullClipboard extends MathClipboard {
  String? mirror = 'stale';

  @override
  String? read() => mirror;

  @override
  void write(String text) => mirror = text;

  @override
  void clear() => mirror = null;

  @override
  Future<void> setPlainText(String text) async => mirror = text;

  @override
  Future<String?> getPlainText() async => null;
}

class _TransientDelegate extends MathInputDelegate {
  _TransientDelegate({required super.controller, required super.clipboard});

  @override
  bool get hasTransientInput => true;
}

void main() {
  test(
    'transient input enables and consumes submit/cancel/history/vertical keys',
    () {
      final delegate = _TransientDelegate(
        controller: MathEditingController(),
        clipboard: InMemoryMathClipboard(),
      );
      final actions = mathInputActions(delegate);

      void enabled<T extends MathIntent>(T intent) {
        final action = actions[T]!;
        check(action.isEnabled(intent)).isTrue;
        check(action.consumesKey(intent)).isTrue;
      }

      enabled(const MathSubmitIntent());
      enabled(const MathCancelCommandIntent());
      enabled(const MathUndoIntent());
      enabled(const MathRedoIntent());
      enabled(const MathMoveIntent(TraversalDirection.up));
      enabled(const MathMoveIntent(TraversalDirection.down));
    },
  );

  test(
    'bridge mirrors only raw source with UTF-16 selection and composition',
    () {
      const source = 'e\u0301+👩‍💻';
      final controller = MathEditingController();
      final raw = RawLatexNode(id: 'raw', latex: source);
      controller.value = EditorState(
        document: MathDocument(root: MathSlot([raw])),
        selection: MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 1),
        ),
      );
      final session = RawLatexEditSession.start(
        state: controller.value,
        nodeId: raw.id,
        ids: controller.ids,
      )!;
      check(
        ControllerHostBinding.of(controller)
            .beginTransientEdit(session.transientState),
      ).isTrue;
      var commits = 0;
      var submits = 0;
      final bridge = MathTextInputBridge(
        controller: controller,
        rawSession: () => session,
        onRawCommit: () => commits++,
        onSubmit: () => submits++,
      );
      bridge.syncPlatformState();

      var value = bridge.currentTextEditingValue;
      check(value.text).equals(source);
      check(value.selection.baseOffset).equals(0);
      check(value.selection.extentOffset).equals(source.length);
      bridge.updateEditingValue(
        TextEditingValue(
          text: 'x',
          selection: const TextSelection.collapsed(offset: 1),
          composing: const TextRange(start: 0, end: 1),
        ),
      );
      check(session.sourceIn(controller.value)).equals(source);
      check(bridge.currentTextEditingValue.composing)
          .equals(const TextRange(start: 0, end: 1));

      bridge.updateEditingValue(
        TextEditingValue(
          text: 'x',
          selection: const TextSelection.collapsed(offset: 1),
        ),
      );
      check(session.sourceIn(controller.value)).equals('x');
      bridge.insertCharacterFromKey(r'\^_ ');
      check(session.sourceIn(controller.value)).equals(r'x\^_ ');
      bridge.performAction(TextInputAction.done);
      check(commits).equals(1);
      check(submits).equals(0);
    },
  );

  test('hardware raw character clears composing and uses the source caret', () {
    const source = 'e\u0301+👩‍💻';
    final controller = MathEditingController();
    final raw = RawLatexNode(id: 'raw', latex: source);
    controller.value = EditorState(
      document: MathDocument(root: MathSlot([raw])),
      selection: MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      ),
    );
    final session = RawLatexEditSession.start(
      state: controller.value,
      nodeId: raw.id,
      ids: controller.ids,
    )!;
    check(
      ControllerHostBinding.of(controller)
          .beginTransientEdit(session.transientState),
    ).isTrue;
    controller.selection = MathSelection.collapsed(
      MathPosition(slotPath: session.textPath, offset: 1),
    );
    final bridge = MathTextInputBridge(
      controller: controller,
      rawSession: () => session,
    );
    bridge.syncPlatformState();
    final preview = '${source}x';
    final composing = TextRange(start: source.length, end: preview.length);
    bridge.updateEditingValue(
      TextEditingValue(
        text: preview,
        selection: TextSelection.collapsed(offset: preview.length),
        composing: composing,
      ),
    );
    check(bridge.composing).equals(composing);

    bridge.insertCharacterFromKey(r'\');

    check(bridge.composing).equals(TextRange.empty);
    check(session.sourceIn(controller.value)).equals('e\u0301\\+👩‍💻');
    check(controller.selection.extent.offset).equals(2);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
  });

  testWidgets('async paste uses the captured source selection', (tester) async {
    final clipboard = _PendingClipboard();
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller, clipboard: clipboard);
    await doubleTapRaw(tester, raw);
    await updatePlatform(
      tester,
      _rawSource,
      selection: const TextSelection(baseOffset: 2, extentOffset: 4),
    );

    await pressKey(
      tester,
      LogicalKeyboardKey.keyV,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    await updatePlatform(
      tester,
      _rawSource,
      selection: TextSelection.collapsed(offset: _rawSource.length),
    );
    clipboard.pending.complete('X');
    await tester.pump();
    await tester.pump();

    check(sourceOf(controller, raw.id)).equals(r'\mXhbb{R}');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
  });

  testWidgets('raw paste ignores unavailable platform text and stale mirrors', (
    tester,
  ) async {
    final clipboard = _NullClipboard();
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    await pumpRawField(tester, controller, clipboard: clipboard);
    await doubleTapRaw(tester, raw);

    await pressKey(
      tester,
      LogicalKeyboardKey.keyV,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    await tester.pump();
    await tester.pump();

    check(sourceOf(controller, raw.id)).equals(_rawSource);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
    check(controller.document.root.children.last is SymbolNode).isTrue;
  });

  testWidgets('async paste is ignored after the raw session ends', (
    tester,
  ) async {
    final clipboard = _PendingClipboard();
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    final raw = firstRaw(controller);
    controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );
    await pumpRawField(tester, controller, clipboard: clipboard);
    final baseline = controller.value;
    await doubleTapRaw(tester, raw);

    await pressKey(
      tester,
      LogicalKeyboardKey.keyV,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    await pressKey(tester, LogicalKeyboardKey.escape);
    clipboard.pending.complete('X');
    await tester.pump();
    await tester.pump();

    check(controller.value).equals(baseline);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });
}
