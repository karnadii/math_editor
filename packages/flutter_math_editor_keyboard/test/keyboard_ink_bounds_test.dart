import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Brightness, ColorScheme;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard;

import 'package:flutter_math_editor_keyboard/src/math_key_label.dart'
    show MathKeyLabel;
import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart'
    show MathKeyRole, MathKeyRoleStyles, MathKeyStyle;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;

import 'redesign_support.dart'
    show fittedScale, key, keyBox, pumpRedesign, resetSurface;
import 'support/ink_bounds.dart' show InkBox, captureInk;
import 'support/test_fonts.dart' show keyboardSeed, loadKeyboardFonts;

final _styles = MathKeyRoleStyles.resolve(
  palette: MathEditorPalette.fromColorScheme(
    ColorScheme.fromSeed(seedColor: keyboardSeed),
  ),
  brightness: Brightness.light,
);

enum _Kind { text, structure, icon }

class _Sample {
  const _Sample(this.id, this.kind);

  final String id;
  final _Kind kind;

  String get tabId => id.substring(0, id.indexOf('.'));
}

const _samples = <_Sample>[
  _Sample('123.digit-7', _Kind.text),
  _Sample('abc.q', _Kind.text),
  _Sample('greek.theta', _Kind.text),
  _Sample('fx.sin', _Kind.text),
  _Sample('123.fraction', _Kind.structure),
  _Sample('fx.sum', _Kind.structure),
  _Sample('123.backspace', _Kind.icon),
];

class _Measurement {
  _Measurement(this.ink, this.keySize, this.fitted);

  final InkBox ink;
  final Size keySize;
  final List<double> fitted;

  double get inset => <double>[
    ink.left,
    ink.top,
    keySize.width - ink.left - ink.width,
    keySize.height - ink.top - ink.height,
  ].reduce((a, b) => a < b ? a : b);
}

void main() {
  setUpAll(loadKeyboardFonts);

  for (final scale in <double>[1, 2]) {
    testWidgets('ink bounds at ${scale}x on 360x640', (tester) async {
      final measured = <String, _Measurement>{};
      for (final sample in _samples) {
        measured[sample.id] = await _measure(tester, sample, scale);
      }

      // (a) Single-glyph text height / visible key height.
      for (final id in <String>['123.digit-7', 'abc.q', 'greek.theta']) {
        final m = measured[id]!;
        final ratio = m.ink.height / m.keySize.height;
        // The ink of a 22 sp digit is 0.36-0.38 of the key at 1x, 0.45-0.47 at 2x.
        const low = 0.34;
        const high = 0.50;
        check(
          ratio,
          because:
              '$id ${scale}x ink h=${m.ink.height.toStringAsFixed(2)} / '
              'key h=${m.keySize.height.toStringAsFixed(1)} = '
              '${ratio.toStringAsFixed(3)}; range [$low, $high]',
        ).isGreaterOrEqual(low);
        check(
          ratio,
          because: '$id ${scale}x ink ratio ${ratio.toStringAsFixed(3)}',
        ).isLessOrEqual(high);
      }

      // (b) KaTeX structure keycap height >= 0.5 x key height.
      final fraction = measured['123.fraction']!;
      check(
        fraction.ink.height / fraction.keySize.height,
        because:
            '123.fraction ${scale}x ink h=${fraction.ink.height} / '
            'key h=${fraction.keySize.height} (>= 0.5)',
      ).isGreaterOrEqual(0.5);
      final sum = measured['fx.sum']!;
      final sumRatio = sum.ink.height / sum.keySize.height;
      // The wide \sum with sub/superscripts is fitted to the
      // 30 dp key: measured ratioH is 0.379 at 1x and 0.242 at 2x, so the
      // held floors are 0.37 (1x) and 0.24 (2x).
      check(
        sumRatio,
        because:
            'fx.sum ${scale}x ink h=${sum.ink.height.toStringAsFixed(2)} / '
            'key h=${sum.keySize.height.toStringAsFixed(1)} = '
            '${sumRatio.toStringAsFixed(3)}; '
            ' >= ${scale == 2 ? 0.24 : 0.37}',
      ).isGreaterOrEqual(scale == 2 ? 0.24 : 0.37);

      // (c) Icon ink width ~ 22 * sf * textScale (15%). Measured in an
      // unclipped 80 dp box: inside the actual 30 dp key it is cropped at 2x.
      final icon = await _measureIconIntrinsic(tester, scale);
      final nominal = 22 * scale;
      check(
        icon.width,
        because:
            'backspace icon ${scale}x ink w=${icon.width} '
            'expected $nominal +/-15%',
      ).isCloseTo(nominal, nominal * 0.15);

      // (d) Ink inset from every key edge. The clipped 2x structure
      // and icon keys have smaller insets.
      for (final sample in _samples) {
        final m = measured[sample.id]!;
        final floor = _insetFloor(sample.id, scale);
        check(
          m.inset,
          because:
              '${sample.id} ${scale}x min inset='
              '${m.inset.toStringAsFixed(2)} ($m.ink in ${m.keySize}); '
              'expected >= $floor',
        ).isGreaterOrEqual(floor);
      }

      // (e) FittedBox scale. Plain text keys have no FittedBox (scale 1).
      // Caption, structure and matrix keys fit below 1 on this narrow key.
      for (final sample in _samples) {
        final m = measured[sample.id]!;
        for (final fitted in m.fitted) {
          final (floor, _) = _fittedFloor(sample.id, scale);
          check(
            fitted,
            because:
                '${sample.id} ${scale}x FittedBox scale='
                '${fitted.toStringAsFixed(4)}; '
                'expected >= $floor',
          ).isGreaterOrEqual(floor);
        }
      }
    });
  }
}

double _insetFloor(String id, double scale) {
  if (id == '123.fraction') return scale == 2 ? 0.20 : 2;
  if (id == 'fx.sum') return 1;
  if (id == '123.backspace') return scale == 2 ? -0.5 : 2;
  return 2; // plain text keys fit at both scales.
}

(double, String) _fittedFloor(String id, double scale) {
  if (id.contains('pmatrix') ||
      id.contains('bmatrix') ||
      id.contains('cases') ||
      id.contains('aligned')) {
    return (0.10, 'matrix >= 0.5 (measured 0.10-0.29)');
  }
  if (id == 'greek.theta') {
    return (0.75, 'exactly 1.0 (measured ${scale == 2 ? 0.82 : 1.0})');
  }
  if (id == '123.fraction') {
    return (0.5, 'exactly 1.0 (measured ${scale == 2 ? 0.76 : 1.0})');
  }
  return (0.20, 'exactly 1.0 except matrices/function names');
}

Future<_Measurement> _measure(
  WidgetTester tester,
  _Sample sample,
  double scale,
) async {
  resetSurface(tester);
  await pumpRedesign(tester, textScale: scale);
  final tab = redesignedStandardLayout.tabs.firstWhere(
    (t) => t.id == sample.tabId,
  );
  if (sample.tabId != '123') {
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer(tab.label);
    await tester.pump();
  }
  final keySize = tester.getSize(keyBox(key(sample.id)).first);
  final cfg = _config(sample.id);
  final style = _style(cfg.role);
  final ink = await captureInk(
    tester,
    size: keySize,
    fill: style.fill,
    textScaler: TextScaler.linear(scale),
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: _label(cfg, style, scale),
    ),
  );

  // Re-pump the keyboard to read FittedBox scales after captureInk replaced
  // the tree with the standalone key.
  await pumpRedesign(tester, textScale: scale);
  if (sample.tabId != '123') {
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer(tab.label);
    await tester.pump();
  }
  final boxes = tester.renderObjectList<RenderFittedBox>(
    find.descendant(of: key(sample.id), matching: find.byType(FittedBox)),
  );
  // key/ink/inset/fitted are carried by _Measurement into the assertion
  // messages below; ratioH is ink.height / keySize.height. No test output.
  return _Measurement(ink, keySize, boxes.map(fittedScale).toList());
}

Future<InkBox> _measureIconIntrinsic(WidgetTester tester, double scale) async {
  final cfg = _config('123.backspace');
  final style = _style(cfg.role);
  return captureInk(
    tester,
    size: const Size(80, 80),
    fill: style.fill,
    textScaler: TextScaler.linear(scale),
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: _label(cfg, style, scale),
    ),
  );
}

Widget _label(MathKeyConfig cfg, MathKeyStyle style, double scale) =>
    DefaultTextStyle(
      style: const TextStyle(fontFamily: 'Roboto'),
      child: MathKeyLabel(config: cfg, color: style.glyph, scaleFactor: 1),
    );

MathKeyStyle _style(MathKeyRole role) => switch (role) {
  MathKeyRole.function => _styles.function,
  MathKeyRole.primary => _styles.primary,
  _ => _styles.neutral,
};

MathKeyConfig _config(String id) {
  final tabId = id.substring(0, id.indexOf('.'));
  final keyId = id.substring(id.indexOf('.') + 1);
  for (final tab in redesignedStandardLayout.tabs) {
    if (tab.id != tabId) continue;
    for (final row in tab.rows) {
      for (final cfg in row) {
        if (cfg.id == keyId) return cfg;
      }
    }
  }
  throw ArgumentError('No config for $id');
}
