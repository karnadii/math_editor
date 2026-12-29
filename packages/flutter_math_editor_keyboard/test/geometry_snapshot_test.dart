import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart'
    show MathKeyboardMetrics;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart'
    show translateMathLayout;
import 'package:flutter_math_editor/editor_internals.dart'
    show RenderMathEditable;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show KeyBinding, LayeredKeyboard;

import 'support/find_root.dart' show findRoot;
import 'redesign_support.dart'
    show key, keyBox, pumpRedesign, resetSurface, visibleKeyHeight;
import 'support/engine_rows.dart' show bindingsOf;
import 'support/test_fonts.dart' show loadKeyboardFonts;

const _scenarios = <(String, Size, double)>[
  ('360x640_1x', Size(360, 640), 1),
  ('360x640_2x', Size(360, 640), 2),
  ('1024x768_1x', Size(1024, 768), 1),
];

final _translation = translateMathLayout(redesignedStandardLayout)!;

String get _snapshotPath =>
    '${findRoot('flutter_math_editor_keyboard').path}'
    '${Platform.pathSeparator}test'
    '${Platform.pathSeparator}goldens'
    '${Platform.pathSeparator}geometry_snapshot.json';

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('geometry snapshot matches geometry_snapshot.json', (
    tester,
  ) async {
    final generated = await _generate(tester);
    final expected =
        '${const JsonEncoder.withIndent('  ').convert(generated)}\n';
    final file = File(_snapshotPath);
    // dart:io I/O needs the real async zone inside testWidgets' FakeAsync.
    if (Platform.environment['P16_UPDATE'] == '1') {
      await tester.runAsync(() => file.writeAsString(expected));
    }
    final actual = (await tester.runAsync(() => file.readAsString()))!;
    check(actual, because: _snapshotPath).equals(expected);
  });

  for (final scenario in _scenarios) {
    final (name, size, scale) = scenario;

    testWidgets('$name key metrics match the table', (tester) async {
      resetSurface(tester);
      await pumpRedesign(tester, size: size, textScale: scale);
      final sf = MathKeyboardMetrics.sf(
        keyAreaWidth: size.width.clamp(0.0, MathKeyboardMetrics.maxWidth),
        viewportHeight: size.height,
        textScale: scale,
      );

      // Visible key 44 at 1x, 69 at 2x (scaled further by sf on a wide screen).
      final expectedVisible = MathKeyboardMetrics.visibleKeyHeight(
        sf: sf,
        textScale: scale,
      );
      for (final id in <String>['123.digit-7', '123.backspace']) {
        check(
          visibleKeyHeight(tester, id),
          because: '$id visible key at $name',
        ).isCloseTo(expectedVisible, 0.5);
      }

      // 6 dp gap between neighbouring visible key boxes (6*sf here).
      final a = tester.getRect(keyBox(key('123.digit-7')).first);
      final b = tester.getRect(keyBox(key('123.digit-8')).first);
      check(
        b.left - a.right,
        because: 'key gap at $name',
      ).isCloseTo(MathKeyboardMetrics.keyGap(sf: sf), 0.5);

      // 8 dp radius, scaled by sf, no outline border.
      final decoration =
          tester
                  .widget<AnimatedContainer>(keyBox(key('123.digit-7')).first)
                  .decoration!
              as BoxDecoration;
      final radius = decoration.borderRadius as BorderRadius;
      check(
        radius.topLeft.x,
        because: 'key radius at $name',
      ).isCloseTo(MathKeyboardMetrics.radius(sf: sf), 0.5);
      check(decoration.border, because: 'no outline at $name').isNull;

      // Header 44*g*sf; the grid never exceeds the 720 dp cap.
      check(
        tester
            .getSize(find.byKey(const Key('math-redesign-header-capped')))
            .height,
        because: 'header height at $name',
      ).isCloseTo(
        MathKeyboardMetrics.headerHeight(sf: sf, textScale: scale),
        0.5,
      );
      check(
        tester
            .getSize(find.byKey(const Key('math-redesign-grid-capped')))
            .width,
        because: 'grid width at $name',
      ).isCloseTo(size.width.clamp(0.0, MathKeyboardMetrics.maxWidth), 0.5);

      // Natural height 250 at 1x, within the 1 dp divider. At 2x the height
      // cap applies, so compare against the metric-derived natural/cap value.
      final natural =
          MathKeyboardMetrics.naturalHeight(4, sf: sf, textScale: scale) +
          MathKeyboardMetrics.headerDividerWidth;
      final cap = MathKeyboardMetrics.heightCap(size.height, scale);
      final expectedHeight = natural < cap ? natural : cap;
      check(
        tester.getSize(find.byKey(const Key('math-redesign-root'))).height,
        because: 'total keyboard height at $name',
      ).isCloseTo(expectedHeight, 0.5);
      if (scale == 1 && size == const Size(360, 640)) {
        check(
          expectedHeight,
          because: '1x natural height within the 1 dp divider',
        ).isGreaterOrEqual(246);
        check(
          expectedHeight,
          because: '1x natural height within the 1 dp divider',
        ).isLessOrEqual(247.5);
      }
    });
  }
}

Future<Map<String, Object?>> _generate(WidgetTester tester) async {
  final snapshot = <String, Object?>{};
  for (final scenario in _scenarios) {
    final (name, size, scale) = scenario;
    for (final tab in redesignedStandardLayout.tabs) {
      resetSurface(tester);
      await pumpRedesign(tester, size: size, textScale: scale);
      if (tab.id != '123') {
        tester
            .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
            .controller
            .switchLayer(tab.label);
        await tester.pumpAndSettle();
      }

      final keys = <String, Object?>{};
      final bindings = <KeyBinding>[
        ..._translation.keymap.layer(tab.label)!.bindings.values,
        ...bindingsOf(
          _translation.pinnedTails[redesignedStandardLayout.tabs.indexOf(tab)]
              .expand((r) => r),
        ),
      ];
      for (final binding in bindings) {
        final id = _translation.finderIds[binding];
        if (id == null) continue;
        final box = keyBox(key(id)).first;
        keys[id] = <String, Object?>{
          'rect': _roundRect(tester.getRect(box)),
          'fontSize': _effectiveFontSize(tester, id),
          'fill': _hex(_fillOf(tester, box)),
        };
      }

      final layerIndex = redesignedStandardLayout.tabs.indexOf(tab);
      snapshot['$name|${tab.id}'] = <String, Object?>{
        'keys': keys,
        'header': _roundRect(
          tester.getRect(find.byKey(const Key('math-redesign-header-capped'))),
        ),
        // The pinned tail is part of this key area now.
        'grid': _roundRect(
          tester.getRect(find.byKey(const Key('math-redesign-grid-capped'))),
        ),
        'keyboardHeight': _round(
          tester.getSize(find.byKey(const Key('math-redesign-root'))).height,
        ),
        'tabIndex': layerIndex,
      };
    }
  }
  return snapshot;
}

Map<String, double> _roundRect(Rect rect) => <String, double>{
  'left': _round(rect.left),
  'top': _round(rect.top),
  'width': _round(rect.width),
  'height': _round(rect.height),
};

double _round(double value) => (value * 10).round() / 10;

String _hex(Color color) {
  String pair(double channel) => (channel * 255)
      .round()
      .clamp(0, 255)
      .toInt()
      .toRadixString(16)
      .padLeft(2, '0');
  return '#${pair(color.a)}${pair(color.r)}${pair(color.g)}${pair(color.b)}';
}

Color _fillOf(WidgetTester tester, Finder box) =>
    (tester.widget<AnimatedContainer>(box).decoration! as BoxDecoration).color!;

double _effectiveFontSize(WidgetTester tester, String id) {
  // A captioned KaTeX face also contains a caption RichText. Measure the glyph
  // first so the snapshot does not accidentally record the smaller caption.
  final katex = find.descendant(
    of: key(id),
    matching: find.byType(RenderMathEditable),
  );
  if (katex.evaluate().isNotEmpty) {
    return _round(
      tester.widget<RenderMathEditable>(katex.first).style.fontSize,
    );
  }
  final paragraphFinder = find.descendant(
    of: key(id),
    matching: find.byType(RichText),
  );
  if (paragraphFinder.evaluate().isEmpty) return 0;
  final paragraph = tester.renderObject<RenderParagraph>(paragraphFinder.first);
  return _round(paragraph.textScaler.scale(paragraph.text.style!.fontSize!));
}
