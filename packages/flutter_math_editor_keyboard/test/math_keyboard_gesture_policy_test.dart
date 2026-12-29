import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/key_fixtures.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        DeleteWordAction,
        KeyBinding,
        LayeredKeyboard,
        LayeredKeyboardEvent,
        LayeredKeyboardEventType,
        LayeredKeyboardKey,
        LayeredKeyboardWidgetKeys;

import 'support/keyboard_pages.dart';

Finder _key(String id) => find.byKey(ValueKey<String>('math-key-$id'));

Finder _popup() => find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup);

KeyBinding _definition(WidgetTester tester, Finder key) => tester
    .widget<LayeredKeyboardKey>(
      find.descendant(of: key, matching: find.byType(LayeredKeyboardKey)),
    )
    .binding;

Finder _alternate(int index) =>
    find.byKey(LayeredKeyboardWidgetKeys.alternateCell(index));

Widget _keyboard(
  MathEditingController controller, {
  MathKeyboardLayout? layout,
}) => MaterialApp(
  home: Scaffold(
    body: MathKeyboard(controller: controller, layout: layout),
  ),
);

MathKeyboardLayout _legacyLayout() => MathKeyboardLayout(<MathKeyboardTab>[
  MathKeyboardTab(
    label: 'Custom',
    rows: <List<MathKeyConfig>>[
      <MathKeyConfig>[
        latexKey(
          'x',
          semanticLabel: 'x',
          action: MathKeyControllerAction(
            (controller) => controller.insertSymbol('x'),
          ),
        ),
      ],
    ],
  ),
]);

Future<void> _openAbc(WidgetTester tester) async {
  await showPage(tester, 'abc', settles: false);
  await tester.pump();
}

Future<void> _slowRelease(
  WidgetTester tester,
  Finder key, {
  int? slideToAlternate,
}) async {
  final gesture = await tester.startGesture(tester.getCenter(key));
  await tester.pump(const Duration(milliseconds: 400));
  expect(_popup(), findsOneWidget);
  if (slideToAlternate != null) {
    await gesture.moveTo(tester.getCenter(_alternate(slideToAlternate)));
    await tester.pump();
  }
  await gesture.up();
  await tester.pumpAndSettle();
  expect(_popup(), findsNothing);
}

void main() {
  testWidgets('abc.q slow release without movement types the base key', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_keyboard(controller));
    await _openAbc(tester);

    await _slowRelease(tester, _key('abc.q'));

    check(controller.latex).equals('q');
  });

  testWidgets('abc.a slow release without movement types the base key', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_keyboard(controller));
    await _openAbc(tester);

    await _slowRelease(tester, _key('abc.a'));

    check(controller.latex).equals('a');
  });

  testWidgets('a deliberate abc.q slide still selects its alternate', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_keyboard(controller));
    await _openAbc(tester);

    await _slowRelease(tester, _key('abc.q'), slideToAlternate: 1);

    check(controller.latex).equals('1');
  });

  testWidgets('a deliberate abc.a slide still selects its alternate', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_keyboard(controller));
    await _openAbc(tester);

    await _slowRelease(tester, _key('abc.a'), slideToAlternate: 0);

    check(controller.latex).equals(r'\alpha');
  });

  testWidgets('declared Backspace ignores a left word-swipe', (tester) async {
    final controller = MathEditingController(initialLatex: 'alpha+beta');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_keyboard(controller));
    final engine = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
    final events = <LayeredKeyboardEvent>[];
    engine.controller.addKeyEventListener(events.add);
    addTearDown(() => engine.controller.removeKeyEventListener(events.add));

    final gesture = await tester.startGesture(
      tester.getCenter(_key('123.backspace')),
    );
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    check(controller.latex).equals('alpha+beta');
    check(
      events.where((event) => event.effectiveAction is DeleteWordAction),
      because: 'a disabled word-swipe must not emit DeleteWordAction',
    ).isEmpty;
    check(_definition(tester, _key('123.backspace')).enableBackspaceWordSwipe)
        .equals(false);
  });

  testWidgets('standalone action-row Backspace ignores a left word-swipe', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'alpha+beta');
    addTearDown(controller.dispose);
    await tester.pumpWidget(_keyboard(controller, layout: _legacyLayout()));
    final backspace = find.byKey(
      const ValueKey<String>('math-key-action.backspace'),
    );
    final engine = tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));
    final events = <LayeredKeyboardEvent>[];
    engine.controller.addKeyEventListener(events.add);
    addTearDown(() => engine.controller.removeKeyEventListener(events.add));

    final gesture = await tester.startGesture(tester.getCenter(backspace));
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    check(controller.latex).equals('alpha+beta');
    check(
      events.where((event) => event.effectiveAction is DeleteWordAction),
      because: 'a disabled word-swipe must not emit DeleteWordAction',
    ).isEmpty;
    check(_definition(tester, backspace).enableBackspaceWordSwipe)
        .equals(false);
  });

  testWidgets(
    'standalone action-row Backspace still repeats on an ordinary hold',
    (tester) async {
      final controller = MathEditingController(initialLatex: 'abcdef');
      addTearDown(controller.dispose);
      await tester.pumpWidget(_keyboard(controller, layout: _legacyLayout()));
      final engine = tester.widget<LayeredKeyboard>(
        find.byType(LayeredKeyboard),
      );
      var repeats = 0;
      void recordRepeat(LayeredKeyboardEvent event) {
        if (event.type == LayeredKeyboardEventType.keyRepeat) repeats++;
      }

      engine.controller.addKeyEventListener(recordRepeat);
      addTearDown(() => engine.controller.removeKeyEventListener(recordRepeat));
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('math-key-action.backspace')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();

      check(controller.latex).equals('abc');
      check(repeats).isGreaterThan(0);
    },
  );
}
