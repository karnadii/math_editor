/// The pointing stick and the radial menu: what they do, where they sit, and
/// the settings for both.
library;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction, SemanticsActionEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

import 'support/keyboard_pages.dart';
import 'support/test_fonts.dart' show loadKeyboardFonts;

const _stick = 'Pointing stick';
const _menu = 'Structures';

Finder _byId(String id) => find.byKey(ValueKey<String>(id));
Finder _key(String id) => _byId('math-key-$id');

/// The caret of the field blinks for ever, so the frames are counted.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

class _Field {
  final FocusNode focus = FocusNode();
  final MathEditingController controller = MathEditingController();
  final List<MathKeyboardPreferences> saved = <MathKeyboardPreferences>[];
}

Future<_Field> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  MathKeyboardPreferences preferences = const MathKeyboardPreferences(),
  Set<MathKeyboardOption> hiddenOptions = const <MathKeyboardOption>{},
  MathKeyboardLayout? layout,
  TextDirection textDirection = TextDirection.ltr,
  double textScale = 1,
  double? boxWidth,
  String latex = '',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final field = _Field()..controller.latex = latex;
  addTearDown(field.focus.dispose);
  addTearDown(field.controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Center(
          child: SizedBox(width: boxWidth, child: child),
        ),
      ),
      home: Directionality(
        textDirection: textDirection,
        child: MathKeyboardViewInsets(
          layout: layout,
          preferences: preferences,
          onPreferencesChanged: field.saved.add,
          hiddenOptions: hiddenOptions,
          child: Scaffold(
            body: MathField(
              controller: field.controller,
              focusNode: field.focus,
              keyboardType: MathKeyboardType.custom,
            ),
          ),
        ),
      ),
    ),
  );
  field.focus.requestFocus();
  await _settle(tester);
  return field;
}

/// The surface of the control that a screen reader calls [label].
Finder _control(String label) => find.descendant(
  of: find.byType(LayeredKeyboard),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

Future<void> _push(WidgetTester tester, Offset by, {int milliseconds = 0}) =>
    _drag(tester, _control(_stick), by, milliseconds: milliseconds);

Future<void> _drag(
  WidgetTester tester,
  Finder control,
  Offset by, {
  int milliseconds = 0,
}) async {
  final gesture = await tester.startGesture(tester.getCenter(control.first));
  await tester.pump();
  await gesture.moveBy(by / 2);
  await tester.pump();
  await gesture.moveBy(by / 2);
  await tester.pump();
  if (milliseconds > 0) await tester.pump(Duration(milliseconds: milliseconds));
  await gesture.up();
  await _settle(tester);
}

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.ensureVisible(_byId(id));
  await tester.tap(_byId(id));
  await _settle(tester);
}

Future<void> _openSettings(WidgetTester tester) async {
  await _tap(tester, 'math-keyboard-options');
  await _tap(tester, 'math-keyboard-option-controls');
}

/// Checks that the control called [control] covers no label of a key.
void _checkLabelsClearOf(WidgetTester tester, String control, String reason) {
  final circle = tester.getRect(_control(control).first);
  final texts = find.descendant(
    of: find.byType(LayeredKeyboard),
    matching: find.byType(Text),
  );
  for (final text in texts.evaluate()) {
    final box = text.renderObject! as RenderBox;
    final label = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    // A hint without room beside its letter is not drawn at all.
    if (!label.isFinite) continue;
    // The middle of a line is where its letters are.
    final letters = Rect.fromCenter(
      center: label.center,
      width: label.width * 0.6,
      height: label.height * 0.3,
    );
    final nearest = Offset(
      circle.center.dx.clamp(letters.left, letters.right),
      circle.center.dy.clamp(letters.top, letters.bottom),
    );
    check(
      (nearest - circle.center).distance,
      because:
          '$control ($reason) at $circle covers '
          '"${(text.widget as Text).data}" at $label',
    ).isGreaterOrEqual(circle.shortestSide / 2);
  }
}

const _withStick = MathKeyboardPreferences(showPointingStick: true);
const _withMenu = MathKeyboardPreferences(
  showRadialMenu: true,
  radialMenuPlace: MathKeyboardControlPlace.middle,
);

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('both are off until someone turns them on', (tester) async {
    await _pump(tester);
    for (final page in const <String>['123', 'fx', 'abc', 'greek']) {
      await showPage(tester, page, settles: false);
      await _settle(tester);
      check(_control(_stick).evaluate()).isEmpty;
      check(_control(_menu).evaluate()).isEmpty;
    }
  });

  group('the pointing stick', () {
    testWidgets('moves the caret in all four directions through a fraction', (
      tester,
    ) async {
      final field = await _pump(
        tester,
        preferences: _withStick,
        latex: r'a+\frac{b}{c}',
      );
      final caret = field.controller;
      caret.moveCursor(TraversalDirection.left);
      await _settle(tester);
      check(caret.selection.extent.slotPath.length).equals(1);
      final slot = caret.selection.extent.slotPath.single.slotIndex;

      await _push(tester, Offset(0, slot == 1 ? -24 : 24));
      check(caret.selection.extent.slotPath.single.slotIndex).equals(1 - slot);
      await _push(tester, Offset(0, slot == 1 ? 24 : -24));
      check(caret.selection.extent.slotPath.single.slotIndex).equals(slot);

      await _push(tester, const Offset(-24, 0));
      final before = caret.selection.extent;
      await _push(tester, const Offset(24, 0));
      check(caret.selection.extent == before).isFalse;
    });

    testWidgets('repeats while it is held, faster when pushed further', (
      tester,
    ) async {
      final field = await _pump(
        tester,
        preferences: _withStick,
        latex: '123456789123456789',
      );
      Future<int> steps(double distance) async {
        field.controller.selection = MathSelection.collapsed(
          MathPosition(offset: 18),
        );
        await _push(tester, Offset(-distance, 0), milliseconds: 600);
        return 18 - field.controller.selection.extent.offset;
      }

      final slow = await steps(10);
      final fast = await steps(60);
      check(slow).isGreaterThan(1);
      check(fast).isGreaterThan(slow);
    });

    testWidgets('is on every math page, and the arrow keys stay', (
      tester,
    ) async {
      await _pump(tester, preferences: _withStick);
      for (final page in const <String>['123', 'fx', 'abc', 'greek']) {
        await showPage(tester, page, settles: false);
        await _settle(tester);
        check(because: page, _control(_stick).evaluate().length).equals(1);
        expect(_key('$page.left'), findsOneWidget);
        expect(_key('$page.right'), findsOneWidget);
      }
    });

    testWidgets('can take the arrow keys away, and useful keys come instead', (
      tester,
    ) async {
      final field = await _pump(
        tester,
        preferences: _withStick.copyWith(replaceArrowKeys: true),
      );
      for (final (page, ids) in const <(String, List<String>)>[
        ('123', <String>['lt', 'factorial', 'tab', 'e']),
        ('fx', <String>['d-dx', 'nCr', 'abs', 'rparen']),
        ('abc', <String>['minus', 'rparen']),
        ('greek', <String>['minus', 'rparen']),
      ]) {
        await showPage(tester, page, settles: false);
        await _settle(tester);
        for (final id in ids) {
          expect(_key('$page.$id'), findsOneWidget);
        }
        for (final arrow in const <String>['left', 'right', 'up', 'down']) {
          expect(_key('$page.$arrow'), findsNothing);
        }
      }
      await showPage(tester, '123', settles: false);
      await _settle(tester);
      await tester.tap(_key('123.lt'));
      await _settle(tester);
      check(field.controller.latex).equals('<');
    });

    testWidgets('without the stick the arrow keys never go', (tester) async {
      await _pump(
        tester,
        preferences: const MathKeyboardPreferences(replaceArrowKeys: true),
      );
      expect(_key('123.left'), findsOneWidget);
      expect(_key('123.up'), findsOneWidget);
    });

    testWidgets('a screen reader can move with it', (tester) async {
      final handle = tester.ensureSemantics();
      final field = await _pump(tester, preferences: _withStick, latex: 'ab');
      final node = tester.getSemantics(_control(_stick).first);
      final actions = node.getSemanticsData().customSemanticsActionIds!;
      check(actions.length).equals(4);
      final left = actions.firstWhere(
        (id) => CustomSemanticsAction.getAction(id)!.label!.startsWith('Left'),
      );
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: node.id,
          arguments: left,
        ),
      );
      await _settle(tester);
      check(field.controller.selection.extent.offset).equals(1);
      handle.dispose();
    });
  });

  group('the radial menu', () {
    const directions = <(String, Offset, String)>[
      ('root', Offset(-50, 0), r'\sqrt{}'),
      ('fraction', Offset(-25, -43), r'\frac{}{}'),
      ('power', Offset(25, -43), '{}^{}'),
      ('subscript', Offset(50, 0), '{}_{}'),
    ];

    for (final (name, direction, latex) in directions) {
      testWidgets('a flick adds a $name', (tester) async {
        final field = await _pump(tester, preferences: _withMenu);
        await showPage(tester, 'abc', settles: false);
        await _settle(tester);
        await _drag(tester, _control(_menu), direction);
        check(field.controller.latex).equals(latex);

        // The caret is in the first empty box.
        await tester.tap(_key('abc.x'));
        await _settle(tester);
        check(field.controller.latex).contains('x');
        check(field.controller.latex == '${latex}x').isFalse;
      });
    }

    testWidgets('wraps what is selected, as the keys do', (tester) async {
      final field = await _pump(tester, preferences: _withMenu, latex: 'ab');
      await showPage(tester, 'abc', settles: false);
      field.controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 2),
      );
      await _settle(tester);
      await _drag(tester, _control(_menu), const Offset(-50, 0));
      check(field.controller.latex).equals(r'\sqrt{ab}');
    });

    testWidgets('holding shows the choices, and letting go in the middle '
        'cancels', (tester) async {
      final field = await _pump(tester, preferences: _withMenu);
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(_control(_menu).first),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(LayeredKeyboardWidgetKeys.radialMenu), findsOneWidget);
      await gesture.up();
      await _settle(tester);
      expect(find.byKey(LayeredKeyboardWidgetKeys.radialMenu), findsNothing);
      check(field.controller.latex).isEmpty;
    });

    testWidgets('is on the letters only', (tester) async {
      await _pump(tester, preferences: _withMenu);
      for (final (page, count) in const <(String, int)>[
        ('123', 0),
        ('fx', 0),
        ('abc', 1),
        ('greek', 1),
      ]) {
        await showPage(tester, page, settles: false);
        await _settle(tester);
        check(because: page, _control(_menu).evaluate().length).equals(count);
      }
    });

    testWidgets('a screen reader gets every choice by name', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, preferences: _withMenu);
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      final node = tester.getSemantics(_control(_menu).first);
      check(<String?>[
        for (final id in node.getSemanticsData().customSemanticsActionIds!)
          CustomSemanticsAction.getAction(id)!.label,
      ]).unorderedEquals(<String>[
        'Square root',
        'Fraction',
        'Power',
        'Subscript',
      ]);
      handle.dispose();
    });
  });

  group('places', () {
    Rect rectOf(WidgetTester tester, String label) =>
        tester.getRect(_control(label).first);

    testWidgets('each is where its name says, and hides no label', (
      tester,
    ) async {
      final field = await _pump(tester, preferences: _withStick);
      final host = MathKeyboardViewInsets.of(
        tester.element(find.byType(MathField)),
      );
      for (final page in const <String>['123', 'fx', 'abc', 'greek']) {
        final centres = <double>[];
        for (final place in const <MathKeyboardControlPlace>[
          MathKeyboardControlPlace.left,
          MathKeyboardControlPlace.middle,
          MathKeyboardControlPlace.right,
        ]) {
          host.preferences = _withStick.copyWith(pointingStickPlace: place);
          await _settle(tester);
          await showPage(tester, page, settles: false);
          await _settle(tester);
          final stick = rectOf(tester, _stick);
          centres.add(stick.center.dx);
          final texts = find.descendant(
            of: find.byType(LayeredKeyboard),
            matching: find.byType(Text),
          );
          for (final text in texts.evaluate()) {
            final box = text.renderObject! as RenderBox;
            final label = box.localToGlobal(box.size.center(Offset.zero));
            // A hint without room beside its letter is not drawn at all.
            if (!label.isFinite) continue;
            check(
              (label - stick.center).distance > stick.shortestSide / 2,
              because:
                  '$place on $page: $stick covers '
                  '"${(text.widget as Text).data}" at $label',
            ).isTrue;
          }
        }
        check(centres[0]).isLessThan(centres[1]);
        check(centres[1]).isLessThan(centres[2]);
      }
      check(field.controller.latex).isEmpty;
    });

    testWidgets('an own key takes the place of what it can do', (tester) async {
      await _pump(
        tester,
        preferences: const MathKeyboardPreferences(
          showPointingStick: true,
          pointingStickPlace: MathKeyboardControlPlace.key,
          showRadialMenu: true,
        ),
      );
      final digit = tester.getRect(_key('123.digit-7'));
      check(rectOf(tester, _stick).width).isGreaterThan(digit.width * 1.8);
      expect(_key('123.left'), findsNothing);
      expect(_key('123.right'), findsNothing);
      expect(_key('123.up'), findsOneWidget);
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      expect(_key('abc.power'), findsNothing);
      check(_control(_menu).evaluate().length).equals(1);
      check(_control(_stick).evaluate().length).equals(1);
    });

    testWidgets('they follow the keys to one hand', (tester) async {
      await _pump(tester, preferences: _withStick);
      final host = MathKeyboardViewInsets.of(
        tester.element(find.byType(MathField)),
      );
      final both = rectOf(tester, _stick);
      host.preferences = _withStick.copyWith(hand: MathKeyboardHand.left);
      await _settle(tester);
      final left = rectOf(tester, _stick);
      host.preferences = _withStick.copyWith(hand: MathKeyboardHand.right);
      await _settle(tester);
      final right = rectOf(tester, _stick);
      check(left.center.dx).isLessThan(both.center.dx);
      check(right.center.dx).isGreaterThan(both.center.dx);
    });

    testWidgets('a right-to-left app has them at the same places', (
      tester,
    ) async {
      await _pump(
        tester,
        preferences: _withStick.copyWith(
          pointingStickPlace: MathKeyboardControlPlace.left,
        ),
        textDirection: TextDirection.rtl,
      );
      check(rectOf(tester, _stick).center.dx).isLessThan(390 / 2);
    });

    testWidgets('two that ask for one place never share it', (tester) async {
      await _pump(
        tester,
        preferences: const MathKeyboardPreferences(
          showPointingStick: true,
          showRadialMenu: true,
          radialMenuPlace: MathKeyboardControlPlace.middle,
        ),
      );
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      check(rectOf(tester, _stick).overlaps(rectOf(tester, _menu))).isFalse;
    });

    testWidgets("a host's own layout has places too", (tester) async {
      await _pump(
        tester,
        preferences: _withStick,
        layout: MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'Mine',
            rows: <List<MathKeyConfig>>[
              for (final row in const <String>['abc', 'def', 'ghi'])
                <MathKeyConfig>[
                  for (final letter in row.split(''))
                    MathKeyConfig(
                      face: TextFace(letter),
                      action: MathKeyCharacterAction(letter),
                    ),
                ],
            ],
          ),
        ]),
      );
      check(_control(_stick).evaluate().length).equals(1);
    });
  });

  group('sizes', () {
    double diameterOf(WidgetTester tester, String label) =>
        tester.getSize(_control(label).first).shortestSide;

    for (final (size, textScale) in const <(Size, double)>[
      (Size(390, 844), 1),
      (Size(320, 568), 1),
      (Size(844, 390), 1),
      (Size(1024, 768), 1),
      (Size(360, 740), 2),
    ]) {
      testWidgets('grow from small to large and hide no label at $size, '
          '${textScale}x text', (tester) async {
        final field = await _pump(tester, size: size, textScale: textScale);
        final host = MathKeyboardViewInsets.of(
          tester.element(find.byType(MathField)),
        );
        for (final hand in MathKeyboardHand.values) {
          // Only a phone has the keys on one side.
          if (hand != MathKeyboardHand.both && size.width > 400) continue;
          for (final page in const <String>['123', 'fx', 'abc', 'greek']) {
            for (final (stick, menu) in const [
              (MathKeyboardControlPlace.left, MathKeyboardControlPlace.middle),
              (MathKeyboardControlPlace.middle, MathKeyboardControlPlace.right),
              (MathKeyboardControlPlace.right, MathKeyboardControlPlace.left),
            ]) {
              var smaller = 0.0;
              for (final controlSize in MathKeyboardControlSize.values) {
                host.preferences = MathKeyboardPreferences(
                  hand: hand,
                  showPointingStick: true,
                  pointingStickPlace: stick,
                  pointingStickSize: controlSize,
                  showRadialMenu: true,
                  radialMenuPlace: menu,
                  radialMenuSize: controlSize,
                );
                await tester.pump();
                await showPage(tester, page, settles: false);
                await _settle(tester);
                final diameter = diameterOf(tester, _stick);
                final reason = '$stick, ${controlSize.name}, $page, $hand';
                check(because: reason, diameter).isGreaterThan(smaller);
                smaller = diameter;
                for (final label in <String>[_stick, _menu]) {
                  if (_control(label).evaluate().isEmpty) continue;
                  _checkLabelsClearOf(tester, label, reason);
                }
              }
            }
          }
        }
        check(field.controller.latex).isEmpty;
      });
    }

    testWidgets('each control has its own', (tester) async {
      await _pump(
        tester,
        preferences: const MathKeyboardPreferences(
          showPointingStick: true,
          pointingStickSize: MathKeyboardControlSize.large,
          showRadialMenu: true,
          radialMenuPlace: MathKeyboardControlPlace.left,
          radialMenuSize: MathKeyboardControlSize.small,
        ),
      );
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      check(diameterOf(tester, _stick))
          .isGreaterThan(diameterOf(tester, _menu) * 1.4);
    });

    testWidgets('a touch beside the small one still moves it', (tester) async {
      final field = await _pump(
        tester,
        preferences: _withStick.copyWith(
          pointingStickSize: MathKeyboardControlSize.small,
        ),
        latex: 'ab',
      );
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      final rect = tester.getRect(_control(_stick).first);
      final beside = rect.center + Offset(0, rect.height / 2 + 4);
      final gesture = await tester.startGesture(beside);
      await tester.pump();
      await gesture.moveBy(const Offset(-12, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-12, 0));
      await tester.pump();
      await gesture.up();
      await _settle(tester);
      check(field.controller.latex).equals('ab');
      check(field.controller.selection.extent.offset).isLessThan(2);

      await tester.tapAt(beside);
      await _settle(tester);
      check(field.controller.latex).equals('ab');
    });

    testWidgets('the keys around the large ones keep their taps', (
      tester,
    ) async {
      final field = await _pump(
        tester,
        preferences: const MathKeyboardPreferences(
          showPointingStick: true,
          pointingStickSize: MathKeyboardControlSize.large,
          showRadialMenu: true,
          radialMenuPlace: MathKeyboardControlPlace.right,
          radialMenuSize: MathKeyboardControlSize.large,
        ),
      );
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      for (final letter in 'ghjkvbn'.split('')) {
        await tester.tap(_key('abc.$letter'));
        await _settle(tester);
      }
      check(field.controller.latex).equals('ghjkvbn');

      // And where their caps are closest to it.
      field.controller.latex = '';
      final stick = tester.getRect(_control(_stick).first);
      for (final step in const <Offset>[
        Offset(-1, -1),
        Offset(1, -1),
        Offset(0, 1.5),
      ]) {
        await tester.tapAt(stick.center + step * ((stick.width / 2 + 7) * 0.8));
        await _settle(tester);
      }
      check(field.controller.latex).equals('ghv');
    });

    testWidgets('a keyboard in a part of the window measures its own keys', (
      tester,
    ) async {
      await _pump(tester, preferences: _withStick, size: const Size(360, 800));
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      final alone = diameterOf(tester, _stick);

      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        preferences: _withStick,
        size: const Size(1200, 800),
        boxWidth: 360,
      );
      await showPage(tester, 'abc', settles: false);
      await _settle(tester);
      check(tester.getSize(find.byType(LayeredKeyboard)).width).isLessThan(361);
      check(diameterOf(tester, _stick)).isCloseTo(alone, 0.1);
    });

    testWidgets('a control on its own key is as big as the key', (
      tester,
    ) async {
      await _pump(tester);
      final host = MathKeyboardViewInsets.of(
        tester.element(find.byType(MathField)),
      );
      final seen = <Size>{};
      for (final size in MathKeyboardControlSize.values) {
        host.preferences = MathKeyboardPreferences(
          showPointingStick: true,
          pointingStickPlace: MathKeyboardControlPlace.key,
          pointingStickSize: size,
        );
        await _settle(tester);
        seen.add(tester.getSize(_control(_stick).first));
      }
      check(seen.length).equals(1);
    });

    testWidgets(
      "a turned phone keeps a size it had, in the new keys' measure",
      (tester) async {
        await _pump(tester, preferences: _withStick);
        final upright = diameterOf(tester, _stick);
        tester.view.physicalSize = const Size(844, 390);
        await _settle(tester);
        final turned = tester.getRect(_control(_stick).first);
        final key = tester.getRect(_key('123.digit-5'));
        check(turned.height).isLessThan(key.height);
        check(turned.height).isGreaterThan(upright * 0.6);
      },
    );
  });

  group('settings', () {
    testWidgets('a size shows on the live keys and is reported', (
      tester,
    ) async {
      final field = await _pump(
        tester,
        preferences: const MathKeyboardPreferences(
          showPointingStick: true,
          showRadialMenu: true,
          radialMenuPlace: MathKeyboardControlPlace.right,
        ),
      );
      await showPage(tester, 'abc', settles: false);
      await _openSettings(tester);
      double diameter(String label) =>
          tester.getSize(_control(label).first).shortestSide;
      final stick = diameter(_stick);
      final menu = diameter(_menu);

      await _tap(tester, 'math-keyboard-controls-stick-size-large');
      check(field.saved.last.pointingStickSize)
          .equals(MathKeyboardControlSize.large);
      check(diameter(_stick)).isGreaterThan(stick);
      check(diameter(_menu)).equals(menu);

      await _tap(tester, 'math-keyboard-controls-menu-size-small');
      check(field.saved.last.radialMenuSize)
          .equals(MathKeyboardControlSize.small);
      check(field.saved.last.pointingStickSize)
          .equals(MathKeyboardControlSize.large);
      check(diameter(_menu)).isLessThan(menu);
    });

    testWidgets('a size is only offered between the keys', (tester) async {
      final handle = tester.ensureSemantics();
      final field = await _pump(tester);
      await _openSettings(tester);
      bool isOffered(String control) => tester
          .getSemantics(find.bySemanticsLabel('$control size, Large'))
          .getSemanticsData()
          .hasAction(SemanticsAction.tap);

      check(isOffered('Pointing stick')).isFalse;
      await _tap(tester, 'math-keyboard-controls-stick-size-large');
      check(field.saved).isEmpty;

      await _tap(tester, 'math-keyboard-controls-stick');
      check(isOffered('Pointing stick')).isTrue;
      check(isOffered('Radial menu')).isFalse;
      await _tap(tester, 'math-keyboard-controls-stick-key');
      check(isOffered('Pointing stick')).isFalse;
      handle.dispose();
    });

    testWidgets('a screen reader hears whose size it is, and which', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, preferences: _withStick);
      await _openSettings(tester);
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Pointing stick size, Medium'),
        ),
        isSemantics(isButton: true, isSelected: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('a choice shows on the live keys and is reported', (
      tester,
    ) async {
      final field = await _pump(tester);
      await _openSettings(tester);
      expect(_key('123.digit-7'), findsOneWidget);
      check(_control(_stick).evaluate()).isEmpty;

      await _tap(tester, 'math-keyboard-controls-stick');
      check(field.saved.last.showPointingStick).isTrue;
      final middle = tester.getCenter(_control(_stick).first);
      await _tap(tester, 'math-keyboard-controls-stick-left');
      check(field.saved.last.pointingStickPlace)
          .equals(MathKeyboardControlPlace.left);
      check(tester.getCenter(_control(_stick).first).dx).isLessThan(middle.dx);

      await _tap(tester, 'math-keyboard-controls-back');
      expect(_byId('math-keyboard-controls-bar'), findsNothing);
      check(_control(_stick).evaluate().length).equals(1);
    });

    testWidgets('turning the menu on shows the letters it is on', (
      tester,
    ) async {
      await _pump(tester);
      await _openSettings(tester);
      await _tap(tester, 'math-keyboard-controls-menu');
      expect(_key('abc.q'), findsOneWidget);
      check(_control(_menu).evaluate().length).equals(1);
    });

    testWidgets('a taken place is swapped, never shared', (tester) async {
      final field = await _pump(
        tester,
        preferences: const MathKeyboardPreferences(
          showPointingStick: true,
          pointingStickPlace: MathKeyboardControlPlace.left,
          showRadialMenu: true,
          radialMenuPlace: MathKeyboardControlPlace.right,
        ),
      );
      await _openSettings(tester);
      await _tap(tester, 'math-keyboard-controls-menu-left');
      check(field.saved.last.radialMenuPlace)
          .equals(MathKeyboardControlPlace.left);
      check(field.saved.last.pointingStickPlace)
          .equals(MathKeyboardControlPlace.right);
    });

    testWidgets('an app can keep one or both to itself', (tester) async {
      await _pump(
        tester,
        preferences: _withStick,
        hiddenOptions: const <MathKeyboardOption>{
          MathKeyboardOption.pointingStick,
        },
      );
      check(_control(_stick).evaluate().length).equals(1);
      await _openSettings(tester);
      expect(_byId('math-keyboard-controls-stick'), findsNothing);
      expect(_byId('math-keyboard-controls-stick-size-small'), findsNothing);
      expect(_byId('math-keyboard-controls-arrows'), findsNothing);
      expect(_byId('math-keyboard-controls-menu'), findsOneWidget);
      expect(_byId('math-keyboard-controls-menu-size-small'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await _pump(
        tester,
        hiddenOptions: const <MathKeyboardOption>{
          MathKeyboardOption.pointingStick,
          MathKeyboardOption.radialMenu,
        },
      );
      await _tap(tester, 'math-keyboard-options');
      expect(_byId('math-keyboard-option-controls'), findsNothing);
    });

    testWidgets('a short window has them without the keys', (tester) async {
      await _pump(tester, size: const Size(640, 360));
      await _openSettings(tester);
      await _tap(tester, 'math-keyboard-controls-stick');
      await _tap(tester, 'math-keyboard-controls-back');
      check(_control(_stick).evaluate().length).equals(1);
    });
  });

  test('the choices survive being saved', () {
    const preferences = MathKeyboardPreferences(
      showPointingStick: true,
      pointingStickPlace: MathKeyboardControlPlace.right,
      replaceArrowKeys: true,
      showRadialMenu: true,
      radialMenuPlace: MathKeyboardControlPlace.left,
      pointingStickSize: MathKeyboardControlSize.small,
      radialMenuSize: MathKeyboardControlSize.large,
    );
    check(MathKeyboardPreferences.fromJson(preferences.toJson()))
        .equals(preferences);
    // A place or a size this version does not know keeps the default.
    check(
      MathKeyboardPreferences.fromJson(const <String, Object?>{
        'pointingStickPlace': 'above',
        'pointingStickSize': 'huge',
        'radialMenuSize': 3,
      }),
    ).equals(const MathKeyboardPreferences());
  });
}
