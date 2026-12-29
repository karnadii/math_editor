/// Ink is measured on the REAL key (padding, hint badge,
/// role fill), not on a synthetic standalone label. Every sampled key must
/// keep its ink inside the key at 1x and 2x; the tiny negative tolerance
/// absorbs sub-pixel rounding in the engine's key rects.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart'
    show translateMathLayout;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show KeyBinding, LayeredKeyboard;

import 'redesign_support.dart' show key, keyBox, pumpRedesign, resetSurface;
import 'support/engine_rows.dart' show bindingsOf;
import 'support/ink_bounds.dart' show captureRegionInk;
import 'support/test_fonts.dart' show loadKeyboardFonts;

final _translation = translateMathLayout(redesignedStandardLayout)!;
final GlobalKey _boundary = GlobalKey();

const _samples = <String>{
  '123.digit-7',
  '123.minus',
  '123.plus',
  '123.equals',
  '123.pi',
  '123.backspace',
  'fx.ln',
  'fx.log',
  'fx.exp',
  'fx.sin',
  'fx.arcsin',
  'fx.pmatrix',
  'fx.floor',
  'greek.theta',
  'greek.epsilon',
  'abc.q',
  'abc.text',
  'abc.page-123',
};

void main() {
  setUpAll(loadKeyboardFonts);

  for (final scale in <double>[1, 2]) {
    testWidgets('real key ink stays inside the key at ${scale}x', (
      tester,
    ) async {
      resetSurface(tester);
      for (final tab in redesignedStandardLayout.tabs) {
        await pumpRedesign(tester, textScale: scale, boundaryKey: _boundary);
        if (tab.id != '123') {
          tester
              .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
              .controller
              .switchLayer(tab.label);
          await tester.pumpAndSettle();
        }
        final definitions = <KeyBinding>[
          ..._translation.keymap.layer(tab.label)!.bindings.values,
          ...bindingsOf(
            _translation.pinnedTails[redesignedStandardLayout.tabs.indexOf(tab)]
                .expand((r) => r),
          ),
        ];
        final boundaryRect = tester.getRect(find.byKey(_boundary));
        final keyboardBackground =
            (tester
                        .widget<DecoratedBox>(
                          find.byKey(
                            const ValueKey<String>('math-redesign-root'),
                          ),
                        )
                        .decoration
                    as BoxDecoration)
                .color!;
        for (final definition in definitions) {
          final id = _translation.finderIds[definition]!;
          if (!_samples.contains(id)) continue;
          final box = keyBox(key(id)).first;
          await tester.ensureVisible(box);
          await tester.pumpAndSettle();
          final rect = tester.getRect(box);
          final keyFill =
              (tester.widget<AnimatedContainer>(box).decoration!
                      as BoxDecoration)
                  .color!;
          final ink = await captureRegionInk(
            tester,
            boundaryKey: _boundary,
            localRect: rect.translate(-boundaryRect.left, -boundaryRect.top),
            // Rounded corners and gaps show the keyboard background; ignore
            // it alongside the key fill so only glyph + hint count as ink.
            fills: <Color>[keyFill, keyboardBackground],
            // A rounded key edge is an anti-aliased blend of the two fills;
            // a slightly wider tolerance keeps that ring out of the ink box.
            tolerance: 16,
            // The key's drop shadow is a light blend; only dark glyph + hint
            // ink counts as content.
            backgroundFloor: 200,
          );
          final inset = <double>[
            ink.left,
            ink.top,
            rect.width - ink.left - ink.width,
            rect.height - ink.top - ink.height,
          ].reduce((a, b) => a < b ? a : b);
          check(
            inset,
            because:
                '$id ${scale}x real-key ink $ink ('
                '${ink.width.toStringAsFixed(1)}x'
                '${ink.height.toStringAsFixed(1)}) in $rect; '
                'ink must never clip outside the key',
          ).isGreaterOrEqual(-0.01);
        }
      }
    });
  }
}
