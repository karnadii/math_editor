/// Source-aware selection-overlay clipboard regressions for raw LaTeX.
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart'
    show mathSelectionExtentHandleKey;
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, SymbolNode, TextNode;

import '../input/raw_latex_test_support.dart';
import '../support/selection_grips.dart';

const _rawSource = r'\mathbb{R}';

Future<MathEditingController> _pumpAndroidRaw(
  WidgetTester tester, {
  MathClipboard? clipboard,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final controller = MathEditingController(
    initialLatex: '$_rawSource+x',
    clipboard: clipboard,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          autofocus: true,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
  await tester.pump();
  controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
  await tester.pump();
  await tester.pump();
  return controller;
}

void main() {
  testWidgets('overlay copy and cut use plain source, not encoded text', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard();
    final controller = await _pumpAndroidRaw(tester, clipboard: clipboard);
    final raw = firstRaw(controller);

    await doubleTapRaw(tester, raw);
    await tester.pump();
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pump();
    check(clipboard.text).equals(_rawSource);

    await tester.tap(find.text('Cut'));
    await tester.pump();
    check(clipboard.text).equals(_rawSource);
    check(sourceOf(controller, raw.id)).isEmpty;
    check(controller.document.root.children.last is SymbolNode).isTrue;
  });

  testWidgets('overlay select-all selects only the raw source', (tester) async {
    final controller = await _pumpAndroidRaw(tester);
    final raw = firstRaw(controller);
    await doubleTapRaw(tester, raw);
    await updatePlatform(
      tester,
      _rawSource,
      selection: const TextSelection(baseOffset: 0, extentOffset: 2),
    );
    await tester.pump();
    expect(find.text('Select all'), findsOneWidget);

    await tester.tap(find.text('Select all'));
    await tester.pump();

    check(controller.selection.base.offset).equals(0);
    check(controller.selection.extent.offset).equals(_rawSource.length);
    check(controller.selection.base.slotPath.isNotEmpty).isTrue;
    check(controller.document.root.children.last is SymbolNode).isTrue;
  });

  testWidgets('dragging a raw handle cannot escape into a sibling slot', (
    tester,
  ) async {
    final controller = await _pumpAndroidRaw(tester);
    final raw = firstRaw(controller);
    await doubleTapRaw(tester, raw);
    await tester.pump();
    final before = controller.selection;
    final box = tester.renderObject<RenderMathEditableBox>(
      find.byType(RenderMathEditable),
    );
    final sibling = controller.document.root.children.last;
    final siblingHit = box.hitMap.hitBoxes.firstWhere(
      (hit) => hit.ref.nodeId == sibling.id,
    );
    final siblingCaret = box.localToGlobal(siblingHit.rect.center);
    await dragGripTo(
      tester,
      mathSelectionExtentHandleKey,
      siblingCaret,
      selection: before,
    );

    check(controller.selection).equals(before);
    check(controller.selection.base.slotPath.isNotEmpty).isTrue;
    check(sourceOf(controller, raw.id)).equals(_rawSource);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
  });

  testWidgets('overlay paste replaces the captured source range literally', (
    tester,
  ) async {
    const pasted = r'\frac{a}{b}';
    final controller = await _pumpAndroidRaw(
      tester,
      clipboard: InMemoryMathClipboard(initialText: pasted),
    );
    final raw = firstRaw(controller);
    await doubleTapRaw(tester, raw);
    await updatePlatform(
      tester,
      _rawSource,
      selection: const TextSelection(baseOffset: 1, extentOffset: 4),
    );
    await tester.pump();

    await tester.tap(find.text('Paste'));
    await tester.pump();
    await tester.pump();

    check(sourceOf(controller, raw.id)).equals('\\${pasted}hbb{R}');
    check(controller.document.root.children.last is SymbolNode).isTrue;
    check(allNodes(controller).whereType<TextNode>().length).equals(1);
  });
}
