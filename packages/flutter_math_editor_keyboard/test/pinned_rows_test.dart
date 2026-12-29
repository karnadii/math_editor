/// The pinned tail is an engine layout row, not a separate host.
///
/// These guards cover the behaviours the old local tail structure provided:
/// pinned rows stay while the grid scrolls, a drag that scrolls types
/// nothing, a pinned Backspace keeps repeating while another finger scrolls,
/// a held key survives a relayout, the grid scrollbar is interactive, and
/// keyboard scrolling never reaches a host scroll view.
library;

import 'package:checks/checks.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_math_editor_keyboard/src/math_keyboard.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, MathField, MathKeyboardType;
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show BackspaceAction, LayeredKeyboard, LayeredKeyboardEventType;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'redesign_support.dart' show key, pumpRedesign, resetSurface;
import 'support/test_fonts.dart' show loadKeyboardFonts;

/// The engine's scrolling grid, the only Scrollable in the key area.
Finder _gridScrollable() => find.descendant(
  of: find.byKey(const Key('math-redesign-grid-capped')),
  matching: find.byType(Scrollable),
);

ScrollPosition _gridPosition(WidgetTester tester) =>
    tester.state<ScrollableState>(_gridScrollable()).position;

LayeredKeyboard _engine(WidgetTester tester) =>
    tester.widget<LayeredKeyboard>(find.byType(LayeredKeyboard));

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('pinned rows stay put while the grid scrolls', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester, textScale: 2);
    final position = _gridPosition(tester);
    check(
      position.maxScrollExtent,
      because: 'grid scrolls at 2x',
    ).isGreaterThan(0);
    final pinned = tester.getRect(key('123.backspace'));

    await tester.dragFrom(
      tester.getRect(_gridScrollable()).center,
      const Offset(0, -80),
    );
    await tester.pumpAndSettle();

    check(position.pixels, because: 'grid scrolled').isGreaterThan(0);
    check(
      tester.getRect(key('123.backspace')),
      because: 'pinned key must not move with the grid',
    ).equals(pinned);
  });

  testWidgets('drag-to-scroll types nothing', (tester) async {
    resetSurface(tester);
    final controller = await pumpRedesign(tester, textScale: 2);
    await tester.dragFrom(
      tester.getRect(_gridScrollable()).center,
      const Offset(0, -80),
    );
    await tester.pumpAndSettle();
    check(controller.latex, because: 'a scrolling drag is not a tap').isEmpty;
  });

  testWidgets('pinned Backspace repeats while another finger scrolls', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, textScale: 2);
    final repeats = <LayeredKeyboardEventType>[];
    _engine(tester).controller.addKeyEventListener((event) {
      if (event.type == LayeredKeyboardEventType.keyRepeat &&
          event.effectiveAction is BackspaceAction) {
        repeats.add(event.type);
      }
    });

    final hold = await tester.startGesture(
      tester.getCenter(key('123.backspace')),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 400));
    final beforeScroll = repeats.length;
    check(beforeScroll, because: 'held Backspace repeats').isGreaterThan(0);

    final scroll = await tester.startGesture(
      tester.getRect(_gridScrollable()).center,
    );
    await scroll.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 300));
    final duringScroll = repeats.length;
    await scroll.up();
    await tester.pump(const Duration(milliseconds: 200));

    check(
      duringScroll,
      because: 'a second finger scrolling must not stop the repeat',
    ).isGreaterThan(beforeScroll);
    await hold.up();
    await tester.pumpAndSettle();
    check(tester.takeException()).isNull;
  });

  testWidgets('a held key survives a layer relayout', (tester) async {
    resetSurface(tester);
    final controller = await pumpRedesign(tester, textScale: 1);
    final gesture = await tester.startGesture(
      tester.getCenter(key('123.digit-7')),
    );
    await tester.pump();

    _engine(tester).controller.switchLayer('abc');
    await tester.pump();

    await gesture.up();
    await tester.pumpAndSettle();
    check(tester.takeException()).isNull;
    check(
      controller.latex,
      because: 'a key that left the layer does not tap after the relayout',
    ).isEmpty;
  });

  testWidgets('the grid scrollbar is always visible and draggable', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, textScale: 2);
    final scrollbar = find.byType(Scrollbar);
    expect(scrollbar, findsOneWidget);
    check(
      tester.widget<Scrollbar>(scrollbar).thumbVisibility,
      because: 'always visible',
    ).equals(true);
    check(
      tester.widget<Scrollbar>(scrollbar).interactive,
      because: 'draggable',
    ).equals(true);

    // The thumb fades in after the first layout; let that finish.
    await tester.pump(const Duration(milliseconds: 500));
    final track = tester.getRect(scrollbar);
    await tester.dragFrom(
      Offset(track.right - 2, track.top + 20),
      const Offset(0, 60),
    );
    await tester.pumpAndSettle();
    check(
      _gridPosition(tester).pixels,
      because: 'dragging the thumb scrolls the grid',
    ).isGreaterThan(0);
  });

  testWidgets('arrow keys point the way they move in an RTL app', (
    tester,
  ) async {
    resetSurface(tester);
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: MathKeyboard(controller: controller),
            ),
          ),
        ),
      ),
    );

    for (final icon in <IconData>[Icons.arrow_back, Icons.arrow_forward]) {
      check(
        tester.widget<Icon>(find.byIcon(icon)).textDirection,
        because: 'math is left-to-right, so the glyph must not mirror',
      ).equals(TextDirection.ltr);
    }
    check(tester.getCenter(find.byIcon(Icons.arrow_back)).dx)
        .isLessThan(tester.getCenter(find.byIcon(Icons.arrow_forward)).dx);
  });

  testWidgets('keyboard scrolling does not move a host scroll view', (
    tester,
  ) async {
    resetSurface(tester);
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final hostController = ScrollController();
    addTearDown(hostController.dispose);
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 640),
          textScaler: TextScaler.linear(2),
        ),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SingleChildScrollView(
              controller: hostController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                children: <Widget>[
                  MathField(
                    controller: controller,
                    focusNode: focus,
                    keyboardType: MathKeyboardType.none,
                  ),
                  const SizedBox(height: 600),
                  MathKeyboard(controller: controller),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    await tester.pump();

    await tester.dragFrom(
      tester.getRect(_gridScrollable()).center,
      const Offset(0, -80),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    check(
      hostController.offset,
      because: 'the host scroll view must not receive keyboard drags',
    ).equals(0);
    check(focus.hasFocus, because: 'the field keeps focus').isTrue;
  });
}
