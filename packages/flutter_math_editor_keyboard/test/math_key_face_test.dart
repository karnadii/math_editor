/// Explicit faces and press-balloon policy.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_label.dart';
import 'package:flutter_math_editor_keyboard/src/math_keycap.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;

import 'support/keyboard_pages.dart';

MathKeyAction _noopAction() => MathKeyControllerAction((_) {});

Finder _key(String id) => find.byKey(ValueKey<String>('math-key-$id'));

MathKeyConfig _config({
  MathKeyFace face = const LatexFace(''),
  String? semanticLabel,
  bool? showPressPopup,
}) => MathKeyConfig(
  face: face,
  action: _noopAction(),
  semanticLabel: semanticLabel ?? (face is IconFace ? 'Icon key' : null),
  showPressPopup: showPressPopup,
);

Widget _app(MathEditingController controller, MathKeyConfig config) =>
    MaterialApp(
      home: Scaffold(
        body: MathKeyboard(
          controller: controller,
          layout: MathKeyboardLayout(<MathKeyboardTab>[
            MathKeyboardTab(
              label: 'Custom',
              rows: <List<MathKeyConfig>>[
                <MathKeyConfig>[config],
              ],
            ),
          ]),
        ),
      ),
    );

Future<void> _pumpLabel(
  WidgetTester tester,
  MathKeyConfig config, {
  double width = 80,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            height: 80,
            child: MathKeyLabel(
              config: config,
              color: const Color(0xFF112233),
              scaleFactor: 1,
            ),
          ),
        ),
      ),
    ),
  );
}

Future<bool> _pressShowsPopup(WidgetTester tester, MathKeyConfig config) async {
  final controller = MathEditingController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(_app(controller, config));
  final gesture = await tester.startGesture(tester.getCenter(_key('0.r0c0')));
  await tester.pump();
  final shown = find
      .byKey(LayeredKeyboardWidgetKeys.pressPopup)
      .evaluate()
      .isNotEmpty;
  await gesture.up();
  await tester.pump();
  return shown;
}

MathKeyConfig _greekConfig(String id) {
  for (final row in redesignedStandardLayout.tabs.last.rows) {
    for (final key in row) {
      if (key.id == id) return key;
    }
  }
  throw ArgumentError('No Greek key $id');
}

void main() {
  group('MathKeyFace model', () {
    test('sealed faces have value equality', () {
      const text = TextFace('α');
      const sameText = TextFace('α');
      const latex = LatexFace(r'\alpha');
      check(text).equals(sameText);
      check(text.hashCode).equals(sameText.hashCode);
      check(text == latex).isFalse;
      check(const IconFace(Icons.abc)).equals(const IconFace(Icons.abc));
      check(
        const IconFace(Icons.abc) ==
            const IconFace(Icons.abc, activeIcon: Icons.abc),
      ).isFalse;
    });

    test('a config stores exactly the face it was given', () {
      final key = _config(face: const LatexFace(r'\varepsilon'));
      check(key.face).equals(const LatexFace(r'\varepsilon'));
    });

    test('config copyWith and equality include face and popup policy', () {
      final key = _config();
      final faced = key.copyWith(
        face: const TextFace('x'),
        showPressPopup: false,
      );
      check(
        faced,
      ).equals(key.copyWith(face: const TextFace('x'), showPressPopup: false));
      check(faced.hashCode).equals(
        key.copyWith(face: const TextFace('x'), showPressPopup: false).hashCode,
      );
      check(faced == key).isFalse;
      check(faced.copyWith(showPressPopup: true) == faced).isFalse;
      check(key.showPressPopup).isNull;
    });

    test('face content derives the semantic label', () {
      check(_config(face: const TextFace('Submit')).effectiveSemanticLabel)
          .equals('Submit');
      check(_config(face: const LatexFace(r'\alpha')).effectiveSemanticLabel)
          .equals(r'\alpha');
    });

    test('named constructors forward face and popup policy', () {
      const face = TextFace('x');
      final keys = <MathKeyConfig>[
        MathKeyConfig.shift(face: face, showPressPopup: true),
        MathKeyConfig.backspace(face: face, showPressPopup: true),
        MathKeyConfig.enter(face: face, showPressPopup: true),
      ];
      for (final key in keys) {
        check(key.face).equals(face);
        check(key.showPressPopup).equals(true);
      }
    });
  });

  group('explicit face rendering', () {
    testWidgets('a text-face key exposes a named semantics button', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(controller, _config(face: const TextFace('Submit'))),
      );

      expect(find.bySemanticsLabel('Submit'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a TextFace renders Text and no KaTeX', (tester) async {
      await _pumpLabel(tester, _config(face: const TextFace('α')));
      expect(find.text('α'), findsOneWidget);
      expect(find.byType(MathKeycap), findsNothing);
    });

    testWidgets('a LatexFace renders MathKeycap', (tester) async {
      await _pumpLabel(tester, _config(face: const LatexFace(r'\varepsilon')));
      expect(find.byType(MathKeycap), findsOneWidget);
      check(tester.widget<MathKeycap>(find.byType(MathKeycap)).latex)
          .equals(r'\varepsilon');
    });

    testWidgets('an alternate uses the same label system as its parent', (
      tester,
    ) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Custom',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              MathKeyConfig(
                face: const LatexFace('a'),
                action: MathKeyControllerAction(
                  (controller) => controller.insertSymbol('a'),
                ),
                semanticLabel: 'Letter a',
                alternates: <MathKeyConfig>[
                  MathKeyConfig(
                    face: const TextFace('A'),
                    action: MathKeyControllerAction(
                      (controller) => controller.insertSymbol('A'),
                    ),
                    semanticLabel: 'A alternate',
                  ),
                ],
              ),
            ],
          ],
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathKeyboard(controller: controller, layout: layout),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(_key('0.r0c0')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final alternate = find.byKey(LayeredKeyboardWidgetKeys.alternateCell(0));
      expect(
        find.descendant(of: alternate, matching: find.text('A')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: alternate, matching: find.byType(MathKeycap)),
        findsNothing,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('press balloons', () {
    testWidgets('a text face gets a balloon', (tester) async {
      check(await _pressShowsPopup(tester, _config(face: const TextFace('A'))))
          .isTrue;
    });

    testWidgets('a LaTeX face does not get a balloon', (tester) async {
      check(
        await _pressShowsPopup(
          tester,
          _config(face: const LatexFace(r'\alpha')),
        ),
      ).isFalse;
    });

    testWidgets('an icon face does not get a balloon', (tester) async {
      check(
        await _pressShowsPopup(
          tester,
          _config(face: const IconFace(Icons.abc)),
        ),
      ).isFalse;
    });

    testWidgets('explicit true enables a LaTeX-face balloon', (tester) async {
      check(
        await _pressShowsPopup(
          tester,
          _config(face: const LatexFace(r'\alpha'), showPressPopup: true),
        ),
      ).isTrue;
    });

    testWidgets('explicit true enables a pinned-tail Backspace balloon', (
      tester,
    ) async {
      check(
        await _pressShowsPopup(
          tester,
          MathKeyConfig.backspace(showPressPopup: true),
        ),
      ).isTrue;
    });

    testWidgets('explicit false disables a text-face balloon', (tester) async {
      check(
        await _pressShowsPopup(
          tester,
          _config(face: const TextFace('A'), showPressPopup: false),
        ),
      ).isFalse;
    });
  });

  group('Greek command, glyph and face contract', () {
    const katexFaceIds = <String>{
      'epsilon',
      'phi',
      'upsilon',
      'varepsilon',
      'varphi',
      'phi-variant',
    };

    test('upright Greek uses Text and glyph-required variants use LaTeX', () {
      void checkConfig(MathKeyConfig key) {
        if (key.behavior == MathKeyBehavior.gap) return;
        switch (key.face) {
          case LatexFace():
            check(katexFaceIds.contains(key.id), because: '${key.id}').isTrue;
          case TextFace(:final text):
            if (RegExp(r'^[\p{L}]$', unicode: true).hasMatch(text)) {
              check(
                key.caption,
                because: '${key.id} caption',
              ).equals(key.semanticLabel);
            }
          case _:
            break;
        }
        for (final alternate in key.alternates) {
          checkConfig(alternate);
        }
        final shifted = key.shifted;
        if (shifted != null) checkConfig(shifted);
      }

      // The bottom row has the keys that every tab shares.
      for (final row in redesignedStandardLayout.tabs.last.rows.take(3)) {
        for (final key in row) {
          checkConfig(key);
        }
      }
    });

    testWidgets('variant captions and glyph metrics match upright Greek', (
      tester,
    ) async {
      await _pumpLabel(tester, _greekConfig('varepsilon'));
      final keycap = tester.widget<MathKeycap>(find.byType(MathKeycap));
      check(keycap.baseSize).equals(MathKeyboardMetrics.captionGlyphSize);
      final caption = tester.widget<Text>(find.text('varepsilon'));
      check(caption.style!.fontSize).equals(MathKeyboardMetrics.captionSize);
      check(caption.style!.fontWeight).equals(FontWeight.w500);

      await _pumpLabel(tester, _greekConfig('theta'));
      final upright = tester.widget<Text>(find.text('θ'));
      check(upright.style!.fontSize)
          .equals(MathKeyboardMetrics.captionGlyphSize);
      check(upright.style!.fontWeight).equals(FontWeight.w400);
    });

    testWidgets('tapping glyph-required Greek keys inserts their commands', (
      tester,
    ) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MathKeyboard(controller: controller)),
        ),
      );
      await showPage(tester, 'greek', settles: false);
      await tester.pump();

      final expected = StringBuffer();
      for (final entry in <(String, String)>[
        ('epsilon', r'\epsilon'),
        ('phi', r'\phi'),
        ('upsilon', r'\upsilon'),
        ('varepsilon', r'\varepsilon'),
        ('varphi', r'\varphi'),
      ]) {
        await tester.tap(_key('greek.${entry.$1}'));
        await tester.pump();
        expected.write(entry.$2);
        check(controller.latex).equals(expected.toString());
      }
    });
  });
}
