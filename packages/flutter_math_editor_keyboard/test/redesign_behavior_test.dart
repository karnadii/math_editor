/// Behaviour parity: header layer switching,
/// runtime layout carry-over, zero-scroll-row layers, hosted/standalone taps,
/// scroll reachability at 2x, undo/redo and dismissal.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';

import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        LayeredKeyboard,
        LayeredKeyboardController,
        LayeredKeyboardEvent,
        LayeredKeyboardEventType;

import 'redesign_support.dart';
import 'support/engine_rows.dart' show bindingsOf;
import 'support/keyboard_pages.dart';

/// Records sink calls; no mocks.
final class _FakeInput extends MathKeyboardInput {
  _FakeInput(this.controller);

  @override
  final MathEditingController controller;
  final List<String> calls = <String>[];

  @override
  void backspace() => calls.add('backspace');
  @override
  void beginCommand() => calls.add('beginCommand');
  @override
  void insertFraction() => calls.add('insertFraction');
  @override
  void insertLatex(String latex, {bool cancelBuffer = true}) =>
      calls.add('insertLatex:$latex:$cancelBuffer');
  @override
  void insertRadical() => calls.add('insertRadical');
  @override
  void insertScript({required bool superscript}) =>
      calls.add('insertScript:$superscript');
  @override
  void insertSymbol(String symbol) => calls.add('insertSymbol:$symbol');
  @override
  void insertTextNode() => calls.add('insertTextNode');
  @override
  void move(TraversalDirection direction, {bool extend = false}) =>
      calls.add('move:$direction:$extend');
  @override
  void nextMatrixCell() => calls.add('nextMatrixCell');
  @override
  void previousMatrixCell() => calls.add('previousMatrixCell');
  @override
  void removeMatrixColumn() => calls.add('removeMatrixColumn');
  @override
  void removeMatrixRow() => calls.add('removeMatrixRow');
  @override
  void submit() => calls.add('submit');
  @override
  void tab() => calls.add('tab');
  @override
  void typeCharacter(String character) => calls.add('typeCharacter:$character');
}

LayeredKeyboardController _engine(WidgetTester tester) =>
    tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard)).controller;

Future<void> _tapTab(WidgetTester tester, String id) async {
  await showPage(tester, id, settles: false);
  await tester.pump();
}

void main() {
  testWidgets('page keys switch layers', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    expect(key('123.digit-7'), findsOneWidget);
    await _tapTab(tester, 'fx');
    check(_engine(tester).currentLayerName, because: 'layer').equals('f(x)');
    expect(key('fx.sin'), findsOneWidget);
    expect(key('123.digit-7'), findsNothing);
  });

  testWidgets('runtime layout swap carries over the layer and Shift', (
    tester,
  ) async {
    resetSurface(tester);
    const identity = Key('swap-identity');
    await pumpRedesign(tester, widgetKey: identity);
    _engine(tester).switchLayer('abc');
    await tester.pump();
    await tester.tap(key('abc.shift'));
    await tester.pump();
    check(_engine(tester).isShifted, because: 'Shift before swap').isTrue;

    // The new layout keeps tab index 2 but adds a tab, so index carry-over
    // must land on the same layer and replay the latched Shift.
    final reordered = MathKeyboardLayout(<MathKeyboardTab>[
      redesignedStandardLayout.tabs[0],
      redesignedStandardLayout.tabs[1],
      redesignedStandardLayout.tabs[2],
      redesignedStandardLayout.tabs[3],
      MathKeyboardTab(
        label: 'extra',
        id: 'extra',
        rows: <List<MathKeyConfig>>[
          <MathKeyConfig>[MathKeyConfig.enter(id: 'enter')],
        ],
      ),
    ]);
    await pumpRedesign(tester, layout: reordered, widgetKey: identity);
    final engine = _engine(tester);
    check(engine.currentLayerName, because: 'layer after swap').equals('abc');
    check(engine.isShifted, because: 'Shift after swap').isTrue;
  });

  testWidgets('a layer with zero scroll rows still shows its pinned keys', (
    tester,
  ) async {
    resetSurface(tester);
    final onlyTail = MathKeyboardTab(
      label: 'tail',
      id: 'tail',
      semanticLabel: 'Tail only',
      rows: <List<MathKeyConfig>>[
        <MathKeyConfig>[
          MathKeyConfig.backspace(id: 'backspace'),
          MathKeyConfig.enter(id: 'enter'),
        ],
      ],
    );
    final layout = MathKeyboardLayout(<MathKeyboardTab>[
      redesignedStandardLayout.tabs[2],
      onlyTail,
    ]);
    await pumpRedesign(tester, layout: layout);
    expect(find.byType(LayeredKeyboard), findsOneWidget);
    await _tapTab(tester, 'tail');
    // The pinned rows live in the engine now, so it stays mounted even
    // when the scrolling grid has no rows.
    expect(find.byType(LayeredKeyboard), findsOneWidget);
    expect(key('tail.backspace'), findsOneWidget);
    expect(key('tail.enter'), findsOneWidget);

    // The controller is still alive: layer switching and the sticky modifier
    // work across the tail-only layer.
    await _tapTab(tester, 'abc');
    expect(find.byType(LayeredKeyboard), findsOneWidget);
    await tester.tap(key('abc.shift'));
    await tester.pump();
    check(_engine(tester).isShifted, because: 'Shift still latches').isTrue;
  });

  testWidgets('standalone taps call the dispatcher on the controller', (
    tester,
  ) async {
    resetSurface(tester);
    final controller = await pumpRedesign(tester);
    await tester.tap(key('123.digit-7'));
    await tester.pump();
    check(controller.latex, because: 'standalone LaTeX').equals('7');
  });

  testWidgets('hosted taps route through MathKeyboardInput', (tester) async {
    resetSurface(tester);
    final input = _FakeInput(MathEditingController());
    await pumpRedesign(tester, input: input);
    await tester.tap(key('123.digit-7'));
    await tester.pump();
    check(
      input.calls,
      because: 'hosted sink calls',
    ).contains('typeCharacter:7');
  });

  testWidgets('undo and redo work from the header', (tester) async {
    resetSurface(tester);
    final controller = await pumpRedesign(tester);
    await tester.tap(key('123.digit-7'));
    await tester.pump();
    check(controller.latex).equals('7');
    await tester.tap(find.byKey(const Key('math-keyboard-undo')));
    await tester.pump();
    check(controller.latex, because: 'after undo').isEmpty;
    await tester.tap(find.byKey(const Key('math-keyboard-redo')));
    await tester.pump();
    check(controller.latex, because: 'after redo').equals('7');
  });

  testWidgets('dismiss button is opt-in and calls onDismiss', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    expect(find.byKey(const Key('math-keyboard-dismiss')), findsNothing);
    var dismissed = 0;
    await pumpRedesign(
      tester,
      showDismissButton: true,
      onDismiss: () => dismissed++,
    );
    await tester.tap(find.byKey(const Key('math-keyboard-dismiss')));
    await tester.pump();
    check(dismissed, because: 'dismiss calls').equals(1);
  });

  testWidgets('an empty layout renders nothing', (tester) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: MathKeyboardLayout(const <MathKeyboardTab>[]),
    );
    expect(find.byType(LayeredKeyboard), findsNothing);
    expect(key('123.digit-7'), findsNothing);
  });

  testWidgets('every key is reachable and dispatches at 2x', (tester) async {
    resetSurface(tester);
    final input = _FakeInput(MathEditingController());
    await pumpRedesign(tester, textScale: 2, input: input);
    final translation = translateMathLayout(redesignedStandardLayout)!;

    for (final tab in redesignedStandardLayout.tabs) {
      _engine(tester).switchLayer(tab.label);
      await tester.pump();
      final tabIndex = redesignedStandardLayout.tabs.indexOf(tab);
      final tailStart = translation.tailStarts[tabIndex];
      final tabRows = translation.rowsByLayer[tab.label]!;
      final scrollRows = tailStart < 0 ? tabRows : tabRows.take(tailStart);
      for (final definition in bindingsOf(scrollRows.expand((row) => row))) {
        final id = translation.finderIds[definition]!;
        // Functions go back to the page before; open theirs again.
        _engine(tester).switchLayer(tab.label);
        await tester.pumpAndSettle();
        // Scrolling into view is the A11Y guarantee; then a real tap must
        // produce the same sink call the dispatcher produces directly.
        await tester.ensureVisible(key(id));
        input.calls.clear();
        await tester.tap(key(id));
        await tester.pump();

        final expectedInput = _FakeInput(MathEditingController());
        translation.dispatcher.handle(
          LayeredKeyboardEvent(
            type: LayeredKeyboardEventType.keyTap,
            binding: definition,
            layerName: tab.label,
          ),
          controller: expectedInput.controller,
          input: expectedInput,
        );
        check(
          input.calls,
          because: '${tab.id} scroll key $id reached and dispatched',
        ).deepEquals(expectedInput.calls);
      }
    }

    // The pinned tail is always hit-testable, at both scroll extremes.
    _engine(tester).switchLayer('123');
    await tester.pump();
    for (final atMaximum in <bool>[false, true]) {
      if (atMaximum) {
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -1000),
        );
        await tester.pump();
      }
      expect(
        key('123.backspace').hitTestable(),
        findsOneWidget,
        reason: 'Backspace at ${atMaximum ? 'max' : 'zero'} scroll offset',
      );
      expect(
        key('123.enter').hitTestable(),
        findsOneWidget,
        reason: 'Enter at ${atMaximum ? 'max' : 'zero'} scroll offset',
      );
    }
  });
}
