/// Behaviour of `MathKeyboard` once it is hosted by
/// `flutter_layered_keyboard`.
///
/// Every interaction is driven through a real key tap or pointer hold; the
/// controller is only read for the resulting LaTeX. Library: package:checks
/// for values, `expect` for finders.
library;

import 'dart:ui' show SemanticsAction;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_keycap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathPosition, MathSelection, SlotSegment;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        KeyboardBehavior,
        KeyboardFeedback,
        LayeredKeyboard,
        LayeredKeyboardController,
        LayeredKeyboardEvent,
        LayeredKeyboardEventType,
        LayeredKeyboardKey,
        LayeredKeyboardScope,
        LayeredKeyboardWidgetKeys,
        UsEnKeymap;

import 'support/keyboard_pages.dart';

/// The finder key now sits on a `KeyedSubtree`; the label comes from the
/// engine's single semantics node beneath it.
Finder _key(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is KeyedSubtree &&
        widget.key is ValueKey<String> &&
        (widget.key as ValueKey<String>).value.startsWith('math-key-'),
  ),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

Finder _alternate(String label) => find.descendant(
  of: find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

Widget _standalone(
  MathEditingController controller, {
  MathKeyboardLayout? layout,
  VoidCallback? onSubmit,
}) => MaterialApp(
  home: Scaffold(
    body: MathKeyboard(
      controller: controller,
      layout: layout,
      onSubmit: onSubmit,
    ),
  ),
);

Widget _hosted(
  MathEditingController controller,
  FocusNode focus, {
  ValueChanged<String>? onSubmit,
}) => MaterialApp(
  home: MathKeyboardViewInsets(
    child: Scaffold(
      body: MathField(
        controller: controller,
        focusNode: focus,
        keyboardType: MathKeyboardType.custom,
        onSubmitted: onSubmit,
      ),
    ),
  ),
);

Future<void> _pumpHosted(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
}

MathKeyboardLayout _alternateLayout() => MathKeyboardLayout(<MathKeyboardTab>[
  MathKeyboardTab(
    label: 'Custom',
    rows: <List<MathKeyConfig>>[
      <MathKeyConfig>[
        MathKeyConfig(
          face: const LatexFace('a'),
          semanticLabel: 'Letter a',
          action: MathKeyControllerAction((c) => c.insertSymbol('a')),
          alternates: <MathKeyConfig>[
            MathKeyConfig(
              face: const LatexFace(r'\alpha'),
              semanticLabel: 'alpha alternate',
              action: MathKeyControllerAction((c) => c.insertLatex(r'\alpha')),
            ),
            MathKeyConfig(
              face: const LatexFace(r'\beta'),
              semanticLabel: 'beta alternate',
              action: MathKeyControllerAction((c) => c.insertLatex(r'\beta')),
            ),
          ],
        ),
      ],
    ],
  ),
]);

MathKeyboardLayout _twoTabLayout() => MathKeyboardLayout(<MathKeyboardTab>[
  for (final label in <String>['One', 'Two'])
    MathKeyboardTab(
      label: label,
      rows: <List<MathKeyConfig>>[
        <MathKeyConfig>[
          MathKeyConfig(
            face: const LatexFace('x'),
            semanticLabel: 'x',
            action: MathKeyControllerAction((c) => c.insertSymbol('x')),
          ),
        ],
        <MathKeyConfig>[
          MathKeyConfig.shift(
            id: 'shift',
            face: const TextFace('Maj'),
            semanticLabel: 'Maj',
          ),
        ],
      ],
    ),
]);

MathKeyboardLayout _singleTab(String label, String symbol) =>
    MathKeyboardLayout(<MathKeyboardTab>[
      MathKeyboardTab(
        label: label,
        rows: <List<MathKeyConfig>>[
          <MathKeyConfig>[
            MathKeyConfig(
              face: LatexFace(symbol),
              semanticLabel: symbol,
              action: MathKeyControllerAction(
                (controller) => controller.insertSymbol(symbol),
              ),
            ),
          ],
        ],
      ),
    ]);

/// Rebuilds every layout/tab/key object while retaining callback identities.
///
/// This is the common inline-layout rebuild shape: the structure is equivalent,
/// but neither the layout nor its configs are identical to the previous ones.
MathKeyConfig _copyConfig(MathKeyConfig config) => MathKeyConfig(
  face: config.face,
  action: config.action,
  semanticLabel: config.semanticLabel,
  alternates: config.alternates.map(_copyConfig).toList(growable: false),
  id: config.id,
  caption: config.caption,
  hint: config.hint,
  role: config.role,
  flex: config.flex,
  shifted: config.shifted == null ? null : _copyConfig(config.shifted!),
  behavior: config.behavior,
  tooltip: config.tooltip,
  showPressPopup: config.showPressPopup,
);

MathKeyboardLayout _freshStandard() => MathKeyboardLayout(
  MathKeyboardLayout.standard.tabs
      .map(
        (tab) => MathKeyboardTab(
          label: tab.label,
          rows: tab.rows
              .map((row) => row.map(_copyConfig).toList(growable: false))
              .toList(growable: false),
          id: tab.id,
          semanticLabel: tab.semanticLabel,
          shiftable: tab.shiftable,
        ),
      )
      .toList(growable: false),
);

void main() {
  testWidgets('tabs switch the engine layer', (tester) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller));

    expect(_key('7'), findsOneWidget);
    // `x` is a calculator key on 123 now, so use a letter only abc has.
    expect(_key('q'), findsNothing);
    await showPage(tester, 'abc', settles: false);
    await tester.pump();
    expect(_key('q'), findsOneWidget);
    expect(_key('7'), findsNothing);

    await showPage(tester, '123', settles: false);
    await tester.pump();
    expect(_key('7'), findsOneWidget);
    check(tester.takeException()).isNull;
  });

  testWidgets('standalone virtual Tab exits the innermost structure', (
    tester,
  ) async {
    final controller = MathEditingController(
      initialLatex: r'\frac{\frac{a}{b}}{c}',
    );
    addTearDown(controller.dispose);
    final outer = controller.document.root.children.single as FractionNode;
    final inner = outer.numerator.children.single;
    controller.selection = MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[
          SlotSegment(outer.id, 0),
          SlotSegment(inner.id, 0),
        ],
        offset: 1,
      ),
    );
    await tester.pumpWidget(_standalone(controller));
    // Amendment 1 moved Tab off 123.
    await showPage(tester, 'fx', settles: false);
    await tester.pump();

    await tester.tap(_key('Tab, long-press for Previous cell, Next cell'));
    await tester.pump();

    check(controller.selection.extent.slotPath)
        .deepEquals(<SlotSegment>[SlotSegment(outer.id, 0)]);
    check(controller.selection.extent.offset).equals(1);
  });

  testWidgets('two taps on Shift lock capitals until the next tap '
      '(standalone)', (tester) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller));
    await showPage(tester, 'abc', settles: false);
    await tester.pump();

    await tester.tap(_key('Shift'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(_key('Shift'));
    await tester.pump();
    await tester.tap(_key('A'));
    await tester.pump();
    await tester.tap(_key('S'));
    await tester.pump();
    check(controller.latex).equals('AS');

    await tester.tap(_key('Shift'));
    await tester.pump();
    expect(_key('d'), findsOneWidget);
    await tester.tap(_key('d'));
    await tester.pump();
    check(controller.latex).equals('ASd');
  });

  testWidgets('two taps on Shift lock capitals in a hosted keyboard', (
    tester,
  ) async {
    final controller = MathEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(_hosted(controller, focus));
    focus.requestFocus();
    await _pumpHosted(tester);
    await showPage(tester, 'abc', settles: false);
    await tester.pump();

    await tester.tap(_key('Shift'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(_key('Shift'));
    await tester.pump();
    await tester.tap(_key('X'));
    await tester.pump();
    await tester.tap(_key('Y'));
    await tester.pump();
    check(controller.latex).equals('XY');

    await tester.tap(_key('Shift'));
    await tester.pump();
    await tester.tap(_key('z'));
    await tester.pump();
    check(controller.latex).equals('XYz');
  });

  testWidgets('a tap types the key; a held key opens only the popup', (
    tester,
  ) async {
    final layout = _alternateLayout();

    final tapped = MathEditingController();
    addTearDown(tapped.dispose);
    await tester.pumpWidget(_standalone(tapped, layout: layout));
    await tester.tap(_key('Letter a'));
    await tester.pump();
    check(tapped.latex).equals('a');
    expect(find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup), findsNothing);

    final held = MathEditingController();
    addTearDown(held.dispose);
    await tester.pumpWidget(_standalone(held, layout: layout));
    final gesture = await tester.startGesture(
      tester.getCenter(_key('Letter a')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      findsOneWidget,
    );
    check(held.latex).isEmpty;
    // Release away from every popup cell: the engine cancels the selection.
    await gesture.moveTo(Offset.zero);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    check(held.latex).isEmpty;
  });

  testWidgets('hold, slide and release selects an alternate', (tester) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _standalone(controller, layout: _alternateLayout()),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(_key('Letter a')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      findsOneWidget,
    );
    expect(_alternate('beta alternate'), findsOneWidget);
    // Obsolete-persistence replacement: the old popup stayed open after the
    // finger lifted and was selected with a separate tap. The engine selects
    // on release over the slid-to cell.
    await gesture.moveTo(
      tester.getCenter(find.byKey(LayeredKeyboardWidgetKeys.alternateCell(1))),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    check(controller.latex).equals(r'\beta');
    expect(find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup), findsNothing);
  });

  testWidgets('a 400 ms press types once; a 600 ms hold cancels on release', (
    tester,
  ) async {
    // A key without alternates has no popup to open at 300 ms, so a long hold
    // still ends as exactly one tap.
    final tapped = MathEditingController();
    addTearDown(tapped.dispose);
    await tester.pumpWidget(
      _standalone(tapped, layout: _singleTab('Custom', 'a')),
    );
    var gesture = await tester.startGesture(tester.getCenter(_key('a')));
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.up();
    await tester.pumpAndSettle();
    check(tapped.latex).equals('a');
    expect(find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup), findsNothing);

    final held = MathEditingController();
    addTearDown(held.dispose);
    await tester.pumpWidget(_standalone(held, layout: _alternateLayout()));
    gesture = await tester.startGesture(tester.getCenter(_key('Letter a')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      findsOneWidget,
    );
    await gesture.moveTo(Offset.zero);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    check(held.latex).isEmpty;
    // Obsolete-persistence replacement: the host popup used to stay open
    // after release; the engine popup closes when the press ends.
    expect(find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup), findsNothing);
  });

  testWidgets('each key and tab exposes exactly one labelled semantics node', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller));

    int count(String label) => find.semantics
        .byPredicate((node) => node.label == label, view: tester.view)
        .evaluate()
        .length;

    for (final label in <String>[
      '7',
      'Backspace',
      'Enter',
      'Show functions',
      'Show letters',
    ]) {
      check(count(label), because: label).equals(1);
    }
    // Finder keys still resolve to a single widget each.
    for (final key in <String>[
      'math-key-123.lparen',
      'math-key-123.backspace',
      'math-key-123.enter',
      'math-key-123.page-abc',
    ]) {
      expect(find.byKey(ValueKey<String>(key)), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('Backspace and Enter work standalone and hosted', (tester) async {
    final standalone = MathEditingController(initialLatex: 'x');
    var submits = 0;
    addTearDown(standalone.dispose);
    await tester.pumpWidget(_standalone(standalone, onSubmit: () => submits++));
    await tester.tap(_key('Backspace'));
    await tester.pump();
    check(standalone.latex).isEmpty;
    await tester.tap(_key('Enter'));
    await tester.pump();
    check(submits).equals(1);

    final hosted = MathEditingController(initialLatex: 'y');
    final focus = FocusNode();
    final submitted = <String>[];
    addTearDown(hosted.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(_hosted(hosted, focus, onSubmit: submitted.add));
    focus.requestFocus();
    await _pumpHosted(tester);
    await tester.tap(_key('Backspace'));
    await tester.pump();
    check(hosted.latex).isEmpty;
    await tester.tap(_key('Enter'));
    await tester.pump();
    check(submitted).deepEquals(<String>['']);
  });

  testWidgets('holding Backspace repeats and deletes more than one '
      'character', (tester) async {
    final controller = MathEditingController(initialLatex: 'abcd');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller));

    final gesture = await tester.startGesture(
      tester.getCenter(_key('Backspace')),
    );
    // Repeat uses the engine's default 300 ms initial delay and is independent
    // of long-press: Backspace never opens a popup and never emits longPress.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
    await gesture.up();
    await tester.pump();
    check(controller.latex.length).isLessThan(4);
    check(tester.takeException()).isNull;
  });

  testWidgets('holding Backspace for 500 ms deletes exactly once per tick', (
    tester,
  ) async {
    // Engine defaults: 300 ms initial delay, then 75/70/65 ms ramped gaps.
    // Ticks land at 300, 375 and 445 ms; none at 500 ms. Release must not add
    // a fourth delete (the engine suppresses longPress/tap for Backspace).
    final controller = MathEditingController(initialLatex: 'abcdef');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller));

    final gesture = await tester.startGesture(
      tester.getCenter(_key('Backspace')),
    );
    await tester.pump(const Duration(milliseconds: 500));
    check(controller.latex).equals('abc');
    await gesture.up();
    await tester.pump();
    check(controller.latex).equals('abc');
    check(tester.takeException()).isNull;
  });

  testWidgets('holding Left repeats and release adds no extra movement', (
    tester,
  ) async {
    // Engine defaults: 300 ms initial delay, then 75/70/65 ms ramped gaps.
    // Three repeats move three carets left; the release longPress is ignored.
    final controller = MathEditingController(initialLatex: 'abcd');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller));

    final gesture = await tester.startGesture(
      tester.getCenter(_key('Left arrow')),
    );
    await tester.pump(const Duration(milliseconds: 500));
    check(controller.selection.extent.offset).equals(1);
    await gesture.up();
    await tester.pump();
    check(controller.selection.extent.offset).equals(1);
    check(controller.latex).equals('abcd');
    check(tester.takeException()).isNull;
  });

  testWidgets('swapping the layout at runtime keeps the keyboard working', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _standalone(controller, layout: _singleTab('Mine', 'z')),
    );
    final originalEngine = tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller;
    await tester.tap(_key('z'));
    await tester.pump();
    check(controller.latex).equals('z');

    await tester.pumpWidget(
      _standalone(controller, layout: _singleTab('Other', 'y')),
    );
    await tester.pump();
    // A genuinely changed layout still replaces the engine controller.
    check(
      identical(
        tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard)).controller,
        originalEngine,
      ),
    ).isFalse;
    // A single-tab layout hides the strip; assert the new key is
    // displayed instead of relying on a tab finder.
    expect(_key('z'), findsNothing);
    expect(_key('y'), findsOneWidget);
    await tester.tap(_key('y'));
    await tester.pump();
    check(controller.latex).equals('zy');
    check(tester.takeException()).isNull;
  });

  testWidgets('an empty layout renders no keys', (tester) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _standalone(
        controller,
        layout: const MathKeyboardLayout(<MathKeyboardTab>[]),
      ),
    );
    expect(_key('7'), findsNothing);
    check(tester.getSize(find.byType(MathKeyboard))).equals(Size.zero);
  });

  testWidgets('disposing the keyboard leaves no pending timers', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller));
    await tester.tap(_key('7'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    check(controller.latex).equals('7');
    check(tester.takeException()).isNull;
  });

  testWidgets(
    'inline layout instances preserve the active tab and localized Shift',
    (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_standalone(controller, layout: _twoTabLayout()));
      await showPage(tester, '1', settles: false);
      await tester.pump();
      await tester.tap(_key('Maj'));
      await tester.pump();
      var engine = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
      check(engine.controller.currentLayerName).equals('Two');
      check(engine.controller.isShifted).isTrue;

      // A parent rebuild with a fresh but equivalent layout instance must not
      // reset the state that lived in the previous controller.
      await tester.pumpWidget(_standalone(controller, layout: _twoTabLayout()));
      await tester.pump();
      engine = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
      check(engine.controller.currentLayerName).equals('Two');
      check(engine.controller.isShifted).isTrue;

      // A genuinely shorter layout clamps the carried index.
      await tester.pumpWidget(
        _standalone(controller, layout: _singleTab('Only', 'z')),
      );
      await tester.pump();
      engine = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
      check(engine.controller.currentLayerName).equals('Only');
    },
  );

  testWidgets('inline layout swap replays Shift once: it stays ON and the '
      'active tab is preserved', (tester) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    // A fresh wrapper around the standard tabs: equivalent contents but a new
    // identity, so _KeyboardBody takes the carry-over path.
    MathKeyboardLayout freshStandard() => MathKeyboardLayout(
      List<MathKeyboardTab>.from(MathKeyboardLayout.standard.tabs),
    );

    await tester.pumpWidget(_standalone(controller, layout: freshStandard()));
    await showPage(tester, 'abc', settles: false);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('math-key-abc.shift')));
    await tester.pump();
    var engine = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
    check(engine.controller.currentLayerName).equals('abc');
    check(engine.controller.isShifted).isTrue;

    await tester.pumpWidget(_standalone(controller, layout: freshStandard()));
    await tester.pump();
    engine = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
    check(engine.controller.currentLayerName).equals('abc');
    check(engine.controller.isShifted).isTrue;

    // Functionally still shifted: a duplicate replay would have toggled it
    // back off and produced a lowercase letter here.
    await tester.tap(find.byKey(const ValueKey<String>('math-key-abc.q')));
    await tester.pump();
    check(controller.latex).equals('Q');
  });

  testWidgets('runtime face and popup policy changes rebuild the engine', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    final base = MathKeyConfig(
      face: const TextFace('A'),
      id: 'face-key',
      action: MathKeyControllerAction((_) {}),
    );
    MathKeyboardLayout layout(MathKeyConfig config) =>
        MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'Custom',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[config],
            ],
          ),
        ]);

    await tester.pumpWidget(_standalone(controller, layout: layout(base)));
    final before = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
    final keyFinder = find.byKey(const ValueKey<String>('math-key-0.face-key'));
    expect(
      find.descendant(of: keyFinder, matching: find.byType(MathKeycap)),
      findsNothing,
    );

    await tester.pumpWidget(
      _standalone(
        controller,
        layout: layout(
          base.copyWith(face: const LatexFace(r'\alpha'), showPressPopup: true),
        ),
      ),
    );
    await tester.pump();
    final after = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
    check(identical(after.controller, before.controller)).isFalse;
    expect(
      find.descendant(of: keyFinder, matching: find.byType(MathKeycap)),
      findsOneWidget,
    );

    final gesture = await tester.startGesture(tester.getCenter(keyFinder));
    await tester.pump();
    expect(find.byKey(LayeredKeyboardWidgetKeys.pressPopup), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'equivalent inline rebuild preserves the engine and pressed key',
    (tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _standalone(controller, layout: _freshStandard()),
      );

      final keyFinder = find.byKey(
        const ValueKey<String>('math-key-123.digit-7'),
      );
      final engineKeyFinder = find.descendant(
        of: keyFinder,
        matching: find.byType(LayeredKeyboardKey),
      );
      final engine = tester.widget<LayeredKeyboard>(
        find.byType(LayeredKeyboard),
      );
      final keyState = tester.state(engineKeyFinder);
      final scope = tester.widget<LayeredKeyboardScope>(
        find.ancestor(
          of: keyFinder,
          matching: find.byType(LayeredKeyboardScope),
        ),
      );

      final gesture = await tester.startGesture(tester.getCenter(keyFinder));
      await tester.pump();
      check(
        // ignore: invalid_use_of_internal_member
        scope.pressedBindings!.value,
        because: 'key is held',
      ).isNotEmpty;

      await tester.pumpWidget(
        _standalone(controller, layout: _freshStandard()),
      );
      await tester.pump();

      final rebuiltScope = tester.widget<LayeredKeyboardScope>(
        find.ancestor(
          of: keyFinder,
          matching: find.byType(LayeredKeyboardScope),
        ),
      );
      check(
        // ignore: invalid_use_of_internal_member
        rebuiltScope.pressedBindings!.value,
        because: 'an equivalent inline rebuild must not release the held key',
      ).isNotEmpty;
      check(
        identical(
          tester
              .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
              .controller,
          engine.controller,
        ),
        because: 'the engine controller survives an equivalent rebuild',
      ).isTrue;
      check(
        identical(tester.state(engineKeyFinder), keyState),
        because: 'the key gesture state survives an equivalent rebuild',
      ).isTrue;

      // Cancel rather than tap so this test does not depend on text insertion.
      await gesture.moveTo(Offset.zero);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      check(tester.takeException()).isNull;
    },
  );

  testWidgets('equivalent inline rebuild does not restart Backspace repeat', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'abcdef');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller, layout: _freshStandard()));
    final engine = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
    var repeats = 0;
    void recordRepeat(LayeredKeyboardEvent event) {
      if (event.type == LayeredKeyboardEventType.keyRepeat) repeats++;
    }

    engine.controller.addKeyEventListener(recordRepeat);
    addTearDown(() => engine.controller.removeKeyEventListener(recordRepeat));
    final gesture = await tester.startGesture(
      tester.getCenter(_key('Backspace')),
    );
    await tester.pump(const Duration(milliseconds: 200));

    await tester.pumpWidget(_standalone(controller, layout: _freshStandard()));
    await tester.pump();
    // The original 300 ms initial delay expires 100 ms after the rebuild. A
    // replacement controller/gesture handler would still be waiting until 500.
    await tester.pump(const Duration(milliseconds: 175));
    check(
      repeats,
      because: 'the in-flight repeat cadence survives an equivalent rebuild',
    ).isGreaterThan(0);

    await gesture.up();
    await tester.pumpAndSettle();
    check(tester.takeException()).isNull;
  });

  testWidgets('bottom padding does not change the grid body height', (
    tester,
  ) async {
    Future<double> bodyHeight(double bottom, {required bool hosted}) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: const Size(400, 800),
            padding: EdgeInsets.only(bottom: bottom),
          ),
          child: hosted ? _hosted(controller, focus) : _standalone(controller),
        ),
      );
      if (hosted) {
        focus.requestFocus();
        await _pumpHosted(tester);
      } else {
        await tester.pump();
      }
      return tester
          .getSize(find.byKey(const ValueKey('layered-keyboard-body')))
          .height;
    }

    for (final hosted in <bool>[false, true]) {
      final plain = await bodyHeight(0, hosted: hosted);
      final padded = await bodyHeight(34, hosted: hosted);
      check(
        padded,
        because: 'grid height with bottom padding 34 (hosted=$hosted)',
      ).equals(plain);
    }

    // Negative control: the very same MediaQuery padding does enlarge a plain
    // engine keyboard that does NOT strip it. Without this the equality above
    // would pass even if MathKeyboard's MediaQuery.removePadding were deleted.
    Future<double> plainEngineBodyHeight(double bottom) async {
      final keyboard = LayeredKeyboardController(keymap: UsEnKeymap.standard);
      addTearDown(keyboard.dispose);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: const Size(400, 800),
            padding: EdgeInsets.only(bottom: bottom),
          ),
          child: MaterialApp(
            home: Scaffold(
              body: LayeredKeyboard(
                controller: keyboard,
                isVisible: true,
                behavior: const KeyboardBehavior(showPressPopups: false),
                feedback: KeyboardFeedback.none,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester
          .getSize(find.byKey(const ValueKey('layered-keyboard-body')))
          .height;
    }

    final enginePlain = await plainEngineBodyHeight(0);
    final enginePadded = await plainEngineBodyHeight(34);
    check(
      enginePadded,
      because:
          'a plain engine body grows by the unremoved 34 px bottom '
          'padding ($enginePlain -> $enginePadded)',
    ).isGreaterThan(enginePlain);
  });

  testWidgets('the popup is anchored to the pressed key, not the row centre', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_standalone(controller));
    await showPage(tester, 'abc', settles: false);
    await tester.pump();

    // 'e' sits in the middle of a ten-key row, so a row-centred popup would
    // be far from it. The engine popup pivots on the pressed key instead.
    final keyCenter = tester.getCenter(_key('e'));
    final keyWidth = tester.getSize(_key('e')).width;
    final gesture = await tester.startGesture(keyCenter);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      findsOneWidget,
    );

    final popupCenter = tester.getCenter(
      find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
    );
    check(
      (popupCenter.dx - keyCenter.dx).abs(),
      because: 'popup x=${popupCenter.dx}, key x=${keyCenter.dx}',
    ).isLessOrEqual(keyWidth);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a key with alternates exposes the long-press semantics action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _standalone(controller, layout: _alternateLayout()),
    );

    Finder keySemantics() => find.descendant(
      of: find.byKey(const ValueKey<String>('math-key-0.r0c0')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label != null &&
            widget.properties.button == true,
      ),
    );
    final withAlternates = tester.getSemantics(keySemantics());
    check(
      withAlternates.getSemanticsData().hasAction(SemanticsAction.longPress),
    ).isTrue;

    await tester.pumpWidget(_standalone(controller));
    await tester.pump();
    // Backspace is a dedicated action key (no alternates, no custom action),
    // so it must not advertise a long-press at all.
    final withoutAlternates = tester.getSemantics(
      find.descendant(
        of: find.byKey(const ValueKey<String>('math-key-123.backspace')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label != null &&
              widget.properties.button == true,
        ),
      ),
    );
    check(
      withoutAlternates.getSemanticsData().hasAction(SemanticsAction.longPress),
    ).isFalse;
    handle.dispose();
  });

  testWidgets('swapping the layout while a popup is open does not throw', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _standalone(controller, layout: _alternateLayout()),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(_key('Letter a')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _standalone(controller, layout: _singleTab('Mine', 'z')),
    );
    await tester.pump();
    check(tester.takeException()).isNull;
    await gesture.up();
    await tester.pump();
    check(tester.takeException()).isNull;
  });
}
