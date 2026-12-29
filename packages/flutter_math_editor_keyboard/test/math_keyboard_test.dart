import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/key_fixtures.dart';

import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, SlotSegment;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;

import 'support/keyboard_pages.dart';

Widget _keyboard(
  MathEditingController controller, {
  MathKeyboardLayout? layout,
  VoidCallback? onSubmit,
}) {
  return MaterialApp(
    home: Scaffold(
      body: MathKeyboard(
        controller: controller,
        layout: layout,
        onSubmit: onSubmit,
      ),
    ),
  );
}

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

void main() {
  testWidgets('four standard tabs work and switching shows the right keys', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    for (final id in <String>['abc', 'fx']) {
      expect(pageKey(id), findsOneWidget);
    }

    // Basic is the initial tab.
    expect(_key('7'), findsOneWidget);
    expect(_key('Fraction'), findsOneWidget);
    expect(_key('Sine'), findsNothing);

    await showPage(tester, 'fx', settles: false);
    await tester.pump();
    expect(_key('7'), findsNothing);
    expect(_key('Sine'), findsOneWidget);
    expect(_key('Cosine'), findsOneWidget);
    expect(_key('Natural logarithm'), findsOneWidget);

    await showPage(tester, 'greek', settles: false);
    await tester.pump();
    expect(_key('alpha'), findsOneWidget);
    // Uppercase Greek is a `shifted` form now, not a separate key; omega is
    // the top-level key that used to sit beside Omega.
    expect(_key('omega'), findsOneWidget);
    expect(_key('Sine'), findsNothing);

    // Switching away and back still lands on the calculus keys (now on f(x)).
    await showPage(tester, 'abc', settles: false);
    await tester.pump();
    expect(_key('q'), findsOneWidget);
    await showPage(tester, 'fx', settles: false);
    await tester.pump();
    expect(
      _key('Sum, long-press for Mean, Median, Standard deviation'),
      findsOneWidget,
    );
    expect(_key('Integral, long-press for Derivative'), findsOneWidget);
    expect(
      _key('Product, long-press for Combinations, Permutations, Factorial'),
      findsOneWidget,
    );
    expect(_key('Limit'), findsOneWidget);
    expect(_key('Rightwards arrow'), findsOneWidget);
    expect(_key('d over dx'), findsNothing);
    expect(_key('Partial derivative'), findsOneWidget);
    expect(_key('Parenthesized matrix'), findsOneWidget);
    expect(_key('Bracketed matrix'), findsOneWidget);
    expect(_key('Cases, long-press for Aligned'), findsOneWidget);
    expect(_key('Floor'), findsOneWidget);
  });

  testWidgets('tapping keys changes the controller LaTeX', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    await tester.tap(_key('7'));
    await tester.pump();
    check(controller.latex).equals('7');

    await tester.tap(_key('Add'));
    await tester.pump();
    check(controller.latex).equals('7+');

    await tester.tap(_key('8'));
    await tester.pump();
    check(controller.latex).equals('7+8');

    await tester.tap(_key('Fraction'));
    await tester.pump();
    check(controller.latex.contains(r'\frac')).isTrue;

    // The virtual Backspace follows the same rules as the hardware
    // key. The empty denominator unwinds in one visible press with the caret
    // after the recovered `8`, so the next press deletes that atom.
    await tester.tap(_key('Backspace'));
    await tester.pump();
    check(controller.selection.isCollapsed).isTrue;
    check(controller.latex).equals('7+8');
    await tester.tap(_key('Backspace'));
    await tester.pump();
    check(controller.latex).equals('7+');
    check(controller.latex.contains(r'\frac')).isFalse;
  });

  testWidgets('function, greek and matrix keys insert their LaTeX', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    await showPage(tester, 'fx', settles: false);
    await tester.pump();
    await tester.tap(_key('Sine'));
    await tester.pump();
    check(controller.latex).equals(r'\sin');

    await showPage(tester, 'greek', settles: false);
    await tester.pump();
    await tester.tap(_key('alpha'));
    await tester.pump();
    check(controller.latex).equals(r'\sin\alpha');

    await showPage(tester, 'fx', settles: false);
    await tester.pump();
    await tester.tap(_key('Parenthesized matrix'));
    await tester.pump();
    // The matrix key inserts an empty 2x2 grid and enters the first cell.
    check(controller.latex)
        .equals(r'\sin\alpha\begin{pmatrix}&\\&\end{pmatrix}');
    check(controller.selection.extent.slotPath).isNotEmpty;
  });

  testWidgets('Enter calls onSubmit', (tester) async {
    var submits = 0;
    await tester.pumpWidget(
      _keyboard(MathEditingController(), onSubmit: () => submits++),
    );
    await tester.tap(_key('Enter'));
    await tester.pump();
    check(submits).equals(1);
  });

  testWidgets('a custom layout is displayed and its key callback fires', (
    tester,
  ) async {
    final controller = MathEditingController();
    final custom = MathKeyboardLayout(<MathKeyboardTab>[
      MathKeyboardTab(
        label: 'Mine',
        rows: <List<MathKeyConfig>>[
          <MathKeyConfig>[
            latexKey(
              'z',
              semanticLabel: 'Insert z',
              action: MathKeyControllerAction((c) => c.insertSymbol('z')),
            ),
          ],
        ],
      ),
    ]);

    await tester.pumpWidget(_keyboard(controller, layout: custom));

    // With a single tab the tab strip is hidden, so there is no tab
    // finder at all. The custom tab's keys still render and its callback fires.
    expect(find.byKey(const ValueKey<String>('math-tab-Basic')), findsNothing);
    expect(_key('Insert z'), findsOneWidget);

    await tester.tap(_key('Insert z'));
    await tester.pump();
    check(controller.latex).equals('z');
  });

  testWidgets('long press reveals alternates that can be tapped', (
    tester,
  ) async {
    final controller = MathEditingController();
    final custom = MathKeyboardLayout(<MathKeyboardTab>[
      MathKeyboardTab(
        label: 'Custom',
        rows: <List<MathKeyConfig>>[
          <MathKeyConfig>[
            latexKey(
              'a',
              semanticLabel: 'Letter a',
              action: MathKeyControllerAction((c) => c.insertSymbol('a')),
              alternates: <MathKeyConfig>[
                latexKey(
                  r'\alpha',
                  semanticLabel: 'alpha alternate',
                  action: MathKeyControllerAction(
                    (c) => c.insertLatex(r'\alpha'),
                  ),
                ),
                latexKey(
                  r'\beta',
                  semanticLabel: 'beta alternate',
                  action: MathKeyControllerAction(
                    (c) => c.insertLatex(r'\beta'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    ]);

    await tester.pumpWidget(_keyboard(controller, layout: custom));
    expect(find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup), findsNothing);

    // Hold past the engine's long-press threshold, slide onto the first
    // alternate, then release: selection happens on release, not afterwards.
    final gesture = await tester.startGesture(
      tester.getCenter(_key('Letter a')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
      findsOneWidget,
    );
    expect(_alternate('alpha alternate'), findsOneWidget);
    expect(_alternate('beta alternate'), findsOneWidget);

    await gesture.moveTo(
      tester.getCenter(find.byKey(LayeredKeyboardWidgetKeys.alternateCell(0))),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    check(controller.latex).equals(r'\alpha');
    expect(find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup), findsNothing);
  });

  testWidgets('the Greek tab exposes the complete alphabet', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));
    await showPage(tester, 'greek', settles: false);
    await tester.pump();

    for (final label in <String>[
      'zeta',
      'eta',
      'xi',
      'omicron',
      'rho',
      'tau',
      'upsilon, long-press for Upsilon',
      'chi',
      'psi',
      // Uppercase Upsilon is a `shifted` form of `upsilon` in the redesigned
      // Greek tab; preset_completeness_test.dart covers reachability.
      'beta',
    ]) {
      expect(_key(label), findsOneWidget, reason: 'missing Greek key $label');
    }

    await tester.tap(_key('zeta'));
    await tester.pump();
    check(controller.latex).equals(r'\zeta');
    await tester.tap(_key('rho'));
    await tester.pump();
    check(controller.latex).equals(r'\zeta\rho');
  });

  testWidgets('arrow keys navigate and Tab jumps a placeholder', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x+1');
    await tester.pumpWidget(_keyboard(controller));

    for (final label in <String>[
      'Left arrow',
      'Right arrow',
      'Up arrow',
      'Down arrow',
    ]) {
      expect(
        _key(label),
        findsOneWidget,
        reason: 'missing navigation key $label',
      );
    }

    // The caret starts at the end; arrows move it without inserting LaTeX.
    check(controller.selection.extent.offset).equals(3);
    await tester.tap(_key('Left arrow'));
    await tester.pump();
    check(controller.selection.extent.offset).equals(2);
    check(controller.latex).equals('x+1');
    await tester.tap(_key('Right arrow'));
    await tester.pump();
    check(controller.selection.extent.offset).equals(3);

    // Tab jumps into the first empty placeholder. Amendment 1 moved
    // Tab to f(x), so switch there once the rebuilt keyboard is on 123 again.
    final fractionController = MathEditingController(
      initialLatex: r'\frac{a}{}',
    );
    await tester.pumpWidget(_keyboard(fractionController));
    await showPage(tester, 'fx', settles: false);
    await tester.pump();
    const tab = 'Tab, long-press for Previous cell, Next cell';
    expect(_key(tab), findsOneWidget);
    final fraction = fractionController.document.root.children.single;
    fractionController.selection = MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 1,
      ),
    );
    await tester.pump();
    await tester.tap(_key(tab));
    await tester.pump();
    check(fractionController.selection.extent.slotPath.single.nodeId)
        .equals(fraction.id);
    check(fractionController.selection.extent.slotPath.single.slotIndex)
        .equals(1);
  });

  testWidgets('every key exposes a semantic label', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    final tabs = MathKeyboardLayout.standard.tabs;
    for (var tabIndex = 0; tabIndex < tabs.length; tabIndex++) {
      final tab = tabs[tabIndex];
      await showPage(tester, tab.id!, settles: false);
      await tester.pump();

      final keys = tester
          .widgetList<Semantics>(
            find.descendant(
              of: find.byWidgetPredicate(
                (widget) =>
                    widget is KeyedSubtree &&
                    widget.key is ValueKey<String> &&
                    (widget.key as ValueKey<String>).value.startsWith(
                      'math-key-',
                    ),
              ),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics && widget.properties.label != null,
              ),
            ),
          )
          .toList();
      check(keys.isNotEmpty).isTrue;
      for (final key in keys) {
        final label = key.properties.label;
        check(label).isNotNull();
        check(label!.trim().isNotEmpty).isTrue;
      }

      // Every visible key (scrolling rows plus the two pinned-tail
      // rows) contributes exactly one labelled semantics node. The old `rows
      // + 2` count described the single action row; count the stable-id key
      // wrappers instead so the assertion tracks the redesigned tail.
      final visibleKeys = find.byWidgetPredicate(
        (widget) =>
            widget is KeyedSubtree &&
            widget.key is ValueKey<String> &&
            (widget.key as ValueKey<String>).value.startsWith('math-key-'),
      );
      check(keys.length).equals(visibleKeys.evaluate().length);
    }
  });

  testWidgets('abc tab types letters and has a key for text', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    expect(pageKey('abc'), findsOneWidget);
    await showPage(tester, 'abc', settles: false);
    await tester.pump();
    expect(_key('x'), findsOneWidget);
    expect(_key('Text keyboard'), findsOneWidget);

    await tester.tap(_key('x'));
    await tester.pump();
    check(controller.latex).equals('x');

    await tester.tap(_key('Text keyboard'));
    await tester.pump();
    check(controller.latex).contains(r'\text{}');
  });

  testWidgets('Shift produces uppercase letters', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));
    await showPage(tester, 'abc', settles: false);
    await tester.pump();

    await tester.tap(_key('Shift'));
    await tester.pump();
    expect(_key('X'), findsOneWidget);
    await tester.tap(_key('X'));
    await tester.pump();
    check(controller.latex).equals('X');
  });

  testWidgets('the keyboard never exceeds 50% of screen height', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final rect = tester.getRect(find.byType(MathKeyboard));
    // 0.40·t is a target, 0.50 is the hard ceiling. A
    // natural 251 dp keyboard on a 600 dp screen is 41.8% — above the 40%
    // target but within the 50% ceiling — so no row is cut.
    check(rect.height <= screen.height * 0.5 + 1).isTrue;
  });
}
