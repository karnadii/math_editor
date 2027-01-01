import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/input/math_shortcuts.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        FractionNode,
        MathPosition,
        MathSelection,
        MathSlot,
        RawLatexNode,
        ScriptNode,
        SlotSegment,
        TextNode;

class _EscapeIntent extends Intent {
  const _EscapeIntent();
}

Future<FocusNode> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  MathClipboard? clipboard,
  ValueChanged<String>? onSubmitted,
}) async {
  final focusNode = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focusNode,
          clipboard: clipboard,
          onSubmitted: onSubmitted,
        ),
      ),
    ),
  );
  focusNode.requestFocus();
  await tester.pump();
  return focusNode;
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  bool shift = false,
  String? character,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key, character: character);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

void main() {
  group('shortcut map', () {
    bool hasActivator(
      ShortcutMap shortcuts,
      LogicalKeyboardKey trigger, {
      bool control = false,
      bool meta = false,
      bool shift = false,
      bool alt = false,
    }) => shortcuts.keys.any(
      (activator) =>
          activator is SingleActivator &&
          activator.trigger == trigger &&
          activator.control == control &&
          activator.meta == meta &&
          activator.shift == shift &&
          activator.alt == alt,
    );

    test('Ctrl on Linux, Cmd on macOS', () {
      final linux = mathShortcuts(platform: TargetPlatform.linux);
      final mac = mathShortcuts(platform: TargetPlatform.macOS);
      for (final key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.keyC,
        LogicalKeyboardKey.keyV,
        LogicalKeyboardKey.keyX,
        LogicalKeyboardKey.keyZ,
        LogicalKeyboardKey.keyY,
        LogicalKeyboardKey.keyA,
      ]) {
        check(hasActivator(linux, key, control: true)).isTrue;
        check(hasActivator(linux, key, meta: true)).isFalse;
        check(hasActivator(mac, key, meta: true)).isTrue;
      }
      check(hasActivator(mac, LogicalKeyboardKey.keyZ, meta: true, shift: true))
          .isTrue;
    });
  });

  group('linear and spatial navigation', () {
    testWidgets('left and right move the caret', (tester) async {
      final controller = MathEditingController(initialLatex: 'x+1');
      await _pumpField(tester, controller);
      check(controller.selection.extent.offset).equals(3);

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      check(controller.selection.extent.offset).equals(2);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      check(controller.selection.extent.offset).equals(3);
    });

    testWidgets('shift+left extends the selection', (tester) async {
      final controller = MathEditingController(initialLatex: 'x+1');
      await _pumpField(tester, controller);

      await _press(tester, LogicalKeyboardKey.arrowLeft, shift: true);
      check(controller.selection.isCollapsed).isFalse;
      check(controller.selection.base.offset).equals(3);
      check(controller.selection.extent.offset).equals(2);
    });

    testWidgets('shift+right extends the selection', (tester) async {
      final controller = MathEditingController(initialLatex: 'x+1');
      await _pumpField(tester, controller);
      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.arrowRight, shift: true);
      check(controller.selection.isCollapsed).isFalse;
      check(controller.selection.base.offset).equals(0);
      check(controller.selection.extent.offset).equals(1);
    });

    testWidgets('shift+right then shift+left restores the raw anchor across '
        'a structure', (tester) async {
      final controller = MathEditingController(
        initialLatex: r'a+\frac{b}{c}+x',
      );
      await _pumpField(tester, controller);
      final fraction = controller.document.root.children.firstWhere(
        (node) => node is FractionNode,
      ) as FractionNode;
      final start = MathSelection.collapsed(MathPosition(offset: 2));
      controller.selection = start;
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.arrowRight, shift: true);
      check(controller.selection.base).equals(start.base);
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 0,
        ),
      );

      await _press(tester, LogicalKeyboardKey.arrowLeft, shift: true);
      check(controller.selection).equals(start);
    });

    testWidgets('down moves from numerator to denominator', (tester) async {
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      await _pumpField(tester, controller);
      final fraction = controller.document.root.children.single;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 1,
        ),
      );
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.arrowDown);
      final path = controller.selection.extent.slotPath;
      check(path.length).equals(1);
      check(path.single.nodeId).equals(fraction.id);
      check(path.single.slotIndex).equals(1);

      await _press(tester, LogicalKeyboardKey.arrowUp);
      check(controller.selection.extent.slotPath.single.slotIndex).equals(0);
    });

    testWidgets('Home and End move within the slot', (tester) async {
      final controller = MathEditingController(initialLatex: 'ab');
      await _pumpField(tester, controller);

      await _press(tester, LogicalKeyboardKey.home);
      check(controller.selection.extent.offset).equals(0);
      await _press(tester, LogicalKeyboardKey.end);
      check(controller.selection.extent.offset).equals(2);
      await _press(tester, LogicalKeyboardKey.home, shift: true);
      check(controller.selection.base.offset).equals(2);
      check(controller.selection.extent.offset).equals(0);
    });

    testWidgets('Shift+Home and Shift+End keep raw cross-slot endpoints', (
      tester,
    ) async {
      final controller = MathEditingController(
        initialLatex: r'a+\frac{b}{c}+x',
      );
      await _pumpField(tester, controller);
      final fraction = controller.document.root.children.firstWhere(
        (node) => node is FractionNode,
      ) as FractionNode;
      final base = MathPosition(offset: 2);
      controller.selection = MathSelection(
        base: base,
        extent: MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 1,
        ),
      );
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.home, shift: true);
      check(controller.selection.base).equals(base);
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 0,
        ),
      );

      controller.selection = MathSelection(
        base: base,
        extent: MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
          offset: 0,
        ),
      );
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.end, shift: true);
      check(controller.selection.base).equals(base);
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
          offset: 1,
        ),
      );
    });
  });

  group('selection and clipboard', () {
    testWidgets('Ctrl+A selects the whole document', (tester) async {
      final controller = MathEditingController(initialLatex: 'ab');
      await _pumpField(tester, controller);

      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.selection.base.offset).equals(0);
      check(controller.selection.extent.offset).equals(2);
      check(controller.selectedLatex).equals('ab');
    });

    testWidgets('Ctrl+C copies without changing the document', (tester) async {
      final controller = MathEditingController(initialLatex: 'ab');
      final clipboard = InMemoryMathClipboard();
      await _pumpField(tester, controller, clipboard: clipboard);
      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      await _press(
        tester,
        LogicalKeyboardKey.keyC,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(clipboard.read()).equals('ab');
      check(controller.latex).equals('ab');
    });

    testWidgets('Ctrl+X cuts the selection', (tester) async {
      final controller = MathEditingController(initialLatex: 'ab');
      final clipboard = InMemoryMathClipboard();
      await _pumpField(tester, controller, clipboard: clipboard);
      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      await _press(
        tester,
        LogicalKeyboardKey.keyX,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(clipboard.read()).equals('ab');
      check(controller.latex).isEmpty;
    });

    testWidgets('Ctrl+V pastes LaTeX at the caret', (tester) async {
      final controller = MathEditingController();
      final clipboard = InMemoryMathClipboard(initialText: r'\frac{a}{b}');
      await _pumpField(tester, controller, clipboard: clipboard);

      await _press(
        tester,
        LogicalKeyboardKey.keyV,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.latex).equals(r'\frac{a}{b}');
    });

    testWidgets('Ctrl+V normalizes Desmos and GeoGebra plain text', (
      tester,
    ) async {
      final desmos = MathEditingController();
      final desmosClipboard = InMemoryMathClipboard(
        initialText: r'y=\frac{1}{2\ \sqrt{\left(x\right)+\pi}}',
      );
      await _pumpField(tester, desmos, clipboard: desmosClipboard);
      await _press(
        tester,
        LogicalKeyboardKey.keyV,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      final raw = <String>[];
      void visit(MathSlot slot) {
        for (final node in slot.children) {
          if (node is RawLatexNode) raw.add(node.latex);
          for (final child in node.slots) {
            visit(child);
          }
        }
      }

      visit(desmos.document.root);
      check(raw).isEmpty;
      check(desmos.latex.contains(r'\sqrt')).isTrue;

      final geogebra = MathEditingController();
      final geogebraClipboard = InMemoryMathClipboard(
        initialText: 'eq1: x² + y² = 9',
      );
      await _pumpField(tester, geogebra, clipboard: geogebraClipboard);
      await _press(
        tester,
        LogicalKeyboardKey.keyV,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(geogebra.document.root.children.whereType<ScriptNode>().length)
          .equals(2);
      check(geogebra.latex.contains('eq1')).isFalse;
    });

    testWidgets('Ctrl+V escapes invalid LaTeX into a text node', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'x');
      final clipboard = InMemoryMathClipboard(initialText: r'\bad%&_');
      await _pumpField(tester, controller, clipboard: clipboard);
      await tester.tap(find.byType(MathField));
      await tester.pump();
      controller.selection = MathSelection.collapsed(MathPosition(offset: 1));

      await _press(
        tester,
        LogicalKeyboardKey.keyV,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      check(controller.latex).contains(r'\text{');
      check(controller.latex.contains(r'\phantom{ZZMEB:')).isFalse;
      final node = controller.document.root.children.last;
      check(node).isA<TextNode>();
    });

    testWidgets('Cmd+A works as the macOS variant', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = MathEditingController(initialLatex: 'ab');
      await _pumpField(tester, controller);

      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        modifier: LogicalKeyboardKey.metaLeft,
      );
      check(controller.selectedLatex).equals('ab');
    });
  });

  group('undo and redo', () {
    testWidgets('Ctrl+Z, Ctrl+Y and Ctrl+Shift+Z', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      await _press(tester, LogicalKeyboardKey.keyX);
      check(controller.latex).equals('x');

      await _press(
        tester,
        LogicalKeyboardKey.keyZ,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.latex).isEmpty;
      await _press(
        tester,
        LogicalKeyboardKey.keyY,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.latex).equals('x');
      await _press(
        tester,
        LogicalKeyboardKey.keyZ,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(controller.latex).isEmpty;
      await _press(
        tester,
        LogicalKeyboardKey.keyZ,
        modifier: LogicalKeyboardKey.controlLeft,
        shift: true,
      );
      check(controller.latex).equals('x');
    });

    testWidgets('Cmd+Z undoes as the macOS variant', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      await _press(tester, LogicalKeyboardKey.keyX);
      check(controller.latex).equals('x');

      await _press(
        tester,
        LogicalKeyboardKey.keyZ,
        modifier: LogicalKeyboardKey.metaLeft,
      );
      check(controller.latex).isEmpty;
    });
  });

  group('editing keys', () {
    testWidgets('printable characters insert symbols', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _press(tester, LogicalKeyboardKey.keyX);
      await _press(tester, LogicalKeyboardKey.digit5);
      // Hardware input reads KeyEvent.character; supply the grapheme a real
      // shifted key produces (the framework does not derive it from Shift).
      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        shift: true,
        character: 'A',
      );
      check(controller.latex).equals('x5A');
    });

    testWidgets('Tab jumps to the next empty placeholder', (tester) async {
      final controller = MathEditingController(initialLatex: r'\frac{a}{}');
      await _pumpField(tester, controller);
      final fraction = controller.document.root.children.single;
      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.tab);
      final path = controller.selection.extent.slotPath;
      check(path.length).equals(1);
      check(path.single.nodeId).equals(fraction.id);
      check(path.single.slotIndex).equals(1);
    });

    testWidgets('Tab moves focus when no placeholder remains', (tester) async {
      final first = FocusNode();
      final second = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: <Widget>[
                MathField(
                  controller: MathEditingController(initialLatex: 'a'),
                  focusNode: first,
                ),
                MathField(
                  controller: MathEditingController(initialLatex: 'b'),
                  focusNode: second,
                ),
              ],
            ),
          ),
        ),
      );
      first.requestFocus();
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.tab);
      check(second.hasFocus).isTrue;
    });

    testWidgets('Enter submits the current LaTeX', (tester) async {
      final submitted = <String>[];
      final controller = MathEditingController(initialLatex: 'x');
      await _pumpField(tester, controller, onSubmitted: submitted.add);

      await _press(tester, LogicalKeyboardKey.enter);
      check(submitted).deepEquals(<String>['x']);
    });

    testWidgets('Escape with no buffer reaches an ancestor', (tester) async {
      var escapes = 0;
      final focus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Shortcuts(
              shortcuts: <LogicalKeySet, Intent>{
                LogicalKeySet(LogicalKeyboardKey.escape): const _EscapeIntent(),
              },
              child: Actions(
                actions: <Type, Action<Intent>>{
                  _EscapeIntent: CallbackAction<_EscapeIntent>(
                    onInvoke: (_) => escapes++,
                  ),
                },
                child: MathField(focusNode: focus),
              ),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.escape);
      check(escapes).equals(1);
    });

    testWidgets('Escape is a no-op command-mode hook', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      await _pumpField(tester, controller);
      final before = controller.value;

      await _press(tester, LogicalKeyboardKey.escape);
      check(controller.value).equals(before);
    });
  });
}
