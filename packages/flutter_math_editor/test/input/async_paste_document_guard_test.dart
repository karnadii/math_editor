import 'dart:async';

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey, TextSelection;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathSelectionOverlay;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart' show renderNodesToBox;
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

import 'raw_latex_test_support.dart';

/// Delays exactly one explicitly armed read; focus/probe reads are ordinary.
final class _GatedPasteClipboard extends MathClipboard {
  Completer<String?>? _next;
  int gatedReads = 0;
  String? _value = 'Z';

  Completer<String?> arm() {
    check(_next).isNull;
    return _next = Completer<String?>();
  }

  @override
  String? read() => _value;

  @override
  void write(String text) => _value = text;

  @override
  void clear() => _value = null;

  @override
  Future<void> setPlainText(String text) async => _value = text;

  @override
  Future<String?> getPlainText() {
    final next = _next;
    if (next != null) {
      _next = null;
      gatedReads++;
      return next.future;
    }
    return Future.value(_value);
  }
}

Future<void> _paste(WidgetTester tester) => pressKey(
  tester,
  LogicalKeyboardKey.keyV,
  modifier: LogicalKeyboardKey.controlLeft,
);

MathSelection _firstTwo() => MathSelection(
  base: MathPosition(offset: 0),
  extent: MathPosition(offset: 2),
);

Future<void> _finish(WidgetTester tester, Completer<String?> pending) async {
  pending.complete('Z');
  await tester.pump();
  await tester.pump();
}

Widget _field(
  MathEditingController controller,
  FocusNode focus,
  MathClipboard clipboard, {
  bool readOnly = false,
}) => MaterialApp(
  home: Scaffold(
    body: MathField(
      controller: controller,
      focusNode: focus,
      clipboard: clipboard,
      readOnly: readOnly,
      keyboardType: MathKeyboardType.system,
    ),
  ),
);

void _testWidgets(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  for (final action in ['replacement', 'typing']) {
    _testWidgets('pending structured paste cannot overwrite document $action', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'ab');
      final clipboard = _GatedPasteClipboard();
      addTearDown(controller.dispose);
      await pumpRawField(tester, controller, clipboard: clipboard);
      controller.selection = _firstTwo();
      await tester.pump();
      final pending = clipboard.arm();
      await _paste(tester);
      check(clipboard.gatedReads).equals(1);
      check(controller.latex).equals('ab');

      if (action == 'replacement') {
        controller.latex = 'xy';
      } else {
        await pressKey(tester, LogicalKeyboardKey.arrowRight);
        await pressKey(tester, LogicalKeyboardKey.keyC, character: 'c');
        check(controller.latex).equals('abc');
      }
      await tester.pump();
      final baseline = controller.value;
      final expectedLatex = controller.latex;
      final depth = controller.undoDepth;
      await _finish(tester, pending);

      check(controller.latex).equals(expectedLatex);
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(tester.takeException()).isNull;
    });
  }

  _testWidgets('edit then undo still supersedes pending paste', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = _GatedPasteClipboard();
    addTearDown(controller.dispose);
    await pumpRawField(tester, controller, clipboard: clipboard);
    controller.selection = _firstTwo();
    await tester.pump();
    final pending = clipboard.arm();
    await _paste(tester);
    check(clipboard.gatedReads).equals(1);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.keyC, character: 'c');
    check(controller.latex).equals('abc');
    await pressKey(
      tester,
      LogicalKeyboardKey.keyZ,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.latex).equals('ab');
    final baseline = controller.value;
    final depth = controller.undoDepth;
    final canRedo = controller.canRedo;
    await _finish(tester, pending);
    check(controller.value).equals(baseline);
    check(controller.undoDepth).equals(depth);
    check(controller.canRedo).equals(canRedo);
  });

  _testWidgets('caret-only move still pastes at originally requested range', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'abc');
    final clipboard = _GatedPasteClipboard();
    addTearDown(controller.dispose);
    await pumpRawField(tester, controller, clipboard: clipboard);
    controller.selection = _firstTwo();
    await tester.pump();
    final pending = clipboard.arm();
    await _paste(tester);
    check(clipboard.gatedReads).equals(1);
    controller.selection = MathSelection.collapsed(MathPosition(offset: 3));
    await _finish(tester, pending);
    check(controller.latex).equals('Zc');
    check(controller.canUndo).isTrue;
  });

  _testWidgets(
    'pending raw-source paste cannot overwrite an edited live draft',
    (tester) async {
      const rawSource = r'\mathbb{R}';
      final clipboard = _GatedPasteClipboard();
      final controller = MathEditingController(initialLatex: '$rawSource+x');
      addTearDown(controller.dispose);
      final raw = firstRaw(controller);
      await pumpRawField(tester, controller, clipboard: clipboard);
      await doubleTapRaw(tester, raw);
      await updatePlatform(
        tester,
        rawSource,
        selection: const TextSelection(baseOffset: 2, extentOffset: 4),
      );
      final pending = clipboard.arm();
      await _paste(tester);
      check(clipboard.gatedReads).equals(1);
      check(sourceOf(controller, raw.id)).equals(rawSource);

      await pressKey(tester, LogicalKeyboardKey.keyQ, character: 'q');
      check(sourceOf(controller, raw.id)).equals(r'\mqhbb{R}');
      check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
      final baseline = controller.value;
      final expectedSource = sourceOf(controller, raw.id);
      final depth = controller.undoDepth;
      await _finish(tester, pending);

      check(sourceOf(controller, raw.id)).equals(expectedSource);
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
      check(tester.takeException()).isNull;
    },
  );

  for (final action in ['swap', 'unmount', 'read-only', 'blur', 'refocus']) {
    _testWidgets('pending field paste ignores $action of requesting field', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'ab');
      final replacement = MathEditingController(initialLatex: 'xy');
      final clipboard = _GatedPasteClipboard();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(replacement.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(_field(controller, focus, clipboard));
      focus.requestFocus();
      await tester.pump();
      controller.selection = _firstTwo();
      await tester.pump();
      final pending = clipboard.arm();
      await _paste(tester);
      check(clipboard.gatedReads).equals(1);

      switch (action) {
        case 'swap':
          await tester.pumpWidget(_field(replacement, focus, clipboard));
        case 'unmount':
          await tester.pumpWidget(const SizedBox.shrink());
        case 'read-only':
          await tester.pumpWidget(
            _field(controller, focus, clipboard, readOnly: true),
          );
          controller.selection = MathSelection.collapsed(
            MathPosition(offset: 2),
          );
        case 'blur':
          focus.unfocus();
        case 'refocus':
          focus.unfocus();
          await tester.pump();
          focus.requestFocus();
      }
      await tester.pump();
      final baseline = controller.value;
      final expectedLatex = controller.latex;
      final depth = controller.undoDepth;
      final replacementBaseline = replacement.value;
      await _finish(tester, pending);

      check(controller.latex).equals(expectedLatex);
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(replacement.value).equals(replacementBaseline);
      check(tester.takeException()).isNull;
    });
  }

  for (final action in ['document', 'controller']) {
    _testWidgets('standalone overlay delayed Paste ignores changed $action', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final controller = MathEditingController(initialLatex: 'ab');
      final replacement = MathEditingController(initialLatex: 'xy');
      final clipboard = _GatedPasteClipboard();
      final focus = FocusNode();
      final link = LayerLink();
      RenderMathEditableBox? box;
      addTearDown(controller.dispose);
      addTearDown(replacement.dispose);
      addTearDown(focus.dispose);

      Widget overlay(MathEditingController active) => MaterialApp(
        home: Scaffold(
          body: Focus(
            focusNode: focus,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: CompositedTransformTarget(
                    link: link,
                    child: RenderMathEditable(
                      root: renderNodesToBox(
                        KatexLowering.lower(active.document, forEditing: true),
                      ),
                      document: active.document,
                      style: const MathRenderStyle(),
                      onRenderObjectCreated: (value) => box = value,
                    ),
                  ),
                ),
                MathSelectionOverlay(
                  controller: active,
                  focusNode: focus,
                  layerLink: link,
                  renderBox: () => box,
                  clipboard: clipboard,
                  contextMenuBuilder: (context, details) => Center(
                    child: TextButton(
                      onPressed: details.buttonItems
                          .firstWhere((item) => item.label == 'Paste')
                          .onPressed,
                      child: const Text('Paste fixture'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      controller.selection = _firstTwo();
      replacement.selection = _firstTwo();
      await tester.pumpWidget(overlay(controller));
      focus.requestFocus();
      await tester.pump();
      await tester.pump();
      check(find.text('Paste fixture').evaluate().length).equals(1);

      final pending = clipboard.arm();
      await tester.tap(find.text('Paste fixture'));
      await tester.pump();
      check(clipboard.gatedReads).equals(1);
      if (action == 'document') {
        controller.latex = 'xy';
        await tester.pumpWidget(overlay(controller));
      } else {
        await tester.pumpWidget(overlay(replacement));
      }
      await tester.pump();
      final baseline = controller.value;
      final expectedLatex = controller.latex;
      final replacementBaseline = replacement.value;
      final depth = controller.undoDepth;
      await _finish(tester, pending);

      check(controller.latex).equals(expectedLatex);
      check(controller.value).equals(baseline);
      check(controller.undoDepth).equals(depth);
      check(replacement.value).equals(replacementBaseline);
      check(tester.takeException()).isNull;
    });
  }
}
