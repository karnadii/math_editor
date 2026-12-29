/// Desktop/web right-click context menu.
///
/// On non-touch platforms a right-click (secondary tap) over the formula or
/// the field's blank padding shows the selection menu anchored at the
/// clicked position, without touch handles. Any primary interaction, blur,
/// or menu action dismisses it; touch keeps its handles and always-on
/// toolbar. A custom `contextMenuBuilder` replaces the default toolbar in
/// both modes.
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart'
    show mathSelectionBaseHandleKey, mathSelectionExtentHandleKey;
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

Widget _field(
  MathEditingController controller, {
  MathClipboard? clipboard,
  FocusNode? focusNode,
  bool readOnly = false,
  MathContextMenuBuilder? contextMenuBuilder,
}) => MaterialApp(
  home: Scaffold(
    body: MathField(
      key: const Key('field'),
      controller: controller,
      clipboard: clipboard,
      focusNode: focusNode,
      autofocus: true,
      readOnly: readOnly,
      contextMenuBuilder: contextMenuBuilder,
    ),
  ),
);

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

void _usePlatform(TargetPlatform platform) {
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

void _selectRange(MathEditingController controller, int base, int extent) {
  controller.selection = MathSelection(
    base: MathPosition(offset: base),
    extent: MathPosition(offset: extent),
  );
}

/// Global centre of the caret at [offset]: a point over the glyphs.
Offset _glyphPoint(RenderMathEditableBox box, int offset) => box.localToGlobal(
  box.hitMap.caretRect(MathPosition(offset: offset)).center,
);

Future<void> _rightClick(WidgetTester tester, Offset point) async {
  final gesture = await tester.startGesture(
    point,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryButton,
  );
  await gesture.up();
  await tester.pump();
  await tester.pump();
}

Future<void> _pumpField(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('right-click with a selection shows the menu, no handles', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'ab+cd');
    final clipboard = InMemoryMathClipboard();
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await _pumpField(tester);
    _selectRange(controller, 0, 2);
    await _pumpField(tester);

    // A desktop selection alone shows nothing: the menu needs a right-click.
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);

    await _rightClick(tester, _glyphPoint(_box(tester), 1));

    expect(find.text('Cut'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    expect(find.byKey(mathSelectionBaseHandleKey), findsNothing);
    expect(find.byKey(mathSelectionExtentHandleKey), findsNothing);
    // The right-click never moves the caret or changes the selection.
    check(controller.selection.base).equals(MathPosition(offset: 0));
    check(controller.selection.extent).equals(MathPosition(offset: 2));

    await tester.tap(find.text('Copy'));
    await tester.pump();
    check(clipboard.text).equals('ab');
  });

  testWidgets('right-click with a collapsed caret probes the clipboard', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.linux);
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = InMemoryMathClipboard(initialText: 'x');
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await _pumpField(tester);
    controller.selection = MathSelection.collapsed(MathPosition(offset: 1));
    await _pumpField(tester);
    expect(find.text('Paste'), findsNothing);

    await _rightClick(tester, _glyphPoint(_box(tester), 1));

    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Cut'), findsNothing);
    expect(find.byKey(mathSelectionBaseHandleKey), findsNothing);

    await tester.tap(find.text('Paste'));
    await tester.pump();
    await tester.pump();
    check(controller.latex).equals('axb');
  });

  testWidgets('right-click collapsed with an empty clipboard drops Paste', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = InMemoryMathClipboard();
    await tester.pumpWidget(_field(controller, clipboard: clipboard));
    await _pumpField(tester);
    controller.selection = MathSelection.collapsed(MathPosition(offset: 1));
    await _pumpField(tester);

    await _rightClick(tester, _glyphPoint(_box(tester), 1));

    expect(find.text('Paste'), findsNothing);
    expect(find.text('Select all'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Cut'), findsNothing);
  });

  testWidgets('a read-only right-click omits Cut and Paste', (tester) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = InMemoryMathClipboard(initialText: 'x');
    await tester.pumpWidget(
      _field(controller, clipboard: clipboard, readOnly: true),
    );
    await _pumpField(tester);
    _selectRange(controller, 0, 2);
    await _pumpField(tester);

    await _rightClick(tester, _glyphPoint(_box(tester), 1));

    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    expect(find.text('Cut'), findsNothing);
    expect(find.text('Paste'), findsNothing);
    check(controller.latex).equals('ab');
  });

  testWidgets('a primary tap dismisses the right-click menu', (tester) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'ab+cd');
    await tester.pumpWidget(_field(controller));
    await _pumpField(tester);
    _selectRange(controller, 0, 2);
    await _pumpField(tester);
    await _rightClick(tester, _glyphPoint(_box(tester), 1));
    expect(find.text('Copy'), findsOneWidget);

    await tester.tapAt(_glyphPoint(_box(tester), 0));
    await _pumpField(tester);

    expect(find.text('Copy'), findsNothing);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    check(controller.selection.isCollapsed).isTrue;
  });

  testWidgets('blur dismisses the right-click menu', (tester) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'ab+cd');
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(_field(controller, focusNode: focus));
    await _pumpField(tester);
    _selectRange(controller, 0, 2);
    await _pumpField(tester);
    await _rightClick(tester, _glyphPoint(_box(tester), 1));
    expect(find.text('Copy'), findsOneWidget);

    focus.unfocus();
    await tester.pump();

    expect(find.text('Copy'), findsNothing);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
  });

  testWidgets('pressing Select all dismisses the right-click menu', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.linux);
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));
    await _pumpField(tester);
    _selectRange(controller, 0, 1);
    await _pumpField(tester);
    await _rightClick(tester, _glyphPoint(_box(tester), 1));
    expect(find.text('Select all'), findsOneWidget);

    await tester.tap(find.text('Select all'));
    await _pumpField(tester);

    check(controller.selection.base).equals(MathPosition(offset: 0));
    check(controller.selection.extent).equals(MathPosition(offset: 2));
    expect(find.text('Select all'), findsNothing);
  });

  testWidgets('right-click in the blank padding opens the menu in place', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'abcdef');
    await tester.pumpWidget(_field(controller));
    await _pumpField(tester);
    _selectRange(controller, 0, 2);
    await _pumpField(tester);
    final box = _box(tester);
    final rowY = box.hitMap.caretRect(MathPosition(offset: 2)).center.dy;
    final paddingPoint = box.localToGlobal(Offset(box.size.width + 40, rowY));

    await _rightClick(tester, paddingPoint);

    expect(find.text('Copy'), findsOneWidget);
    expect(find.byKey(mathSelectionBaseHandleKey), findsNothing);
    // The padding click must not place the caret or shrink the selection.
    check(controller.selection.base).equals(MathPosition(offset: 0));
    check(controller.selection.extent).equals(MathPosition(offset: 2));
  });

  testWidgets('a custom menu builder replaces the right-click toolbar', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'ab+cd');
    var seenLabels = <String>[];
    TextSelectionToolbarAnchors? seenAnchors;
    await tester.pumpWidget(
      _field(
        controller,
        contextMenuBuilder: (context, details) {
          seenAnchors = details.anchors;
          seenLabels = details.buttonItems.map((item) => item.label!).toList();
          return const Text('Custom menu');
        },
      ),
    );
    await _pumpField(tester);
    _selectRange(controller, 0, 2);
    await _pumpField(tester);
    final clickPoint = _glyphPoint(_box(tester), 1);

    await _rightClick(tester, clickPoint);

    expect(find.text('Custom menu'), findsOneWidget);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(find.text('Copy'), findsNothing);
    check(seenAnchors?.primaryAnchor).equals(clickPoint);
    check(seenLabels)
        .deepEquals(<String>['Cut', 'Copy', 'Paste', 'Select all']);
  });

  testWidgets('a custom menu builder replaces the touch toolbar', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.android);
    final controller = MathEditingController(initialLatex: 'ab+cd');
    var seenLabels = <String>[];
    TextSelectionToolbarAnchors? seenAnchors;
    await tester.pumpWidget(
      _field(
        controller,
        contextMenuBuilder: (context, details) {
          seenAnchors = details.anchors;
          seenLabels = details.buttonItems.map((item) => item.label!).toList();
          return const Text('Custom menu');
        },
      ),
    );
    await _pumpField(tester);
    _selectRange(controller, 0, 2);
    await _pumpField(tester);

    expect(find.text('Custom menu'), findsOneWidget);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(find.text('Copy'), findsNothing);
    // Touch keeps its handles; only the toolbar is replaced.
    expect(find.byKey(mathSelectionBaseHandleKey), findsOneWidget);
    expect(find.byKey(mathSelectionExtentHandleKey), findsOneWidget);
    // Above the middle of the selection, so it doesn't cover the formula.
    final box = _box(tester);
    Offset caret(int offset) => box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: offset)).topLeft,
    );
    check(seenAnchors!.primaryAnchor.dx)
        .isCloseTo((caret(0).dx + caret(2).dx) / 2, 1);
    check(seenAnchors!.primaryAnchor.dy)
        .isLessOrEqual(box.localToGlobal(Offset.zero).dy);
    check(seenAnchors!.secondaryAnchor!.dy)
        .isGreaterOrEqual(box.localToGlobal(Offset(0, box.size.height)).dy);
    check(seenLabels)
        .deepEquals(<String>['Cut', 'Copy', 'Paste', 'Select all']);
  });
}
