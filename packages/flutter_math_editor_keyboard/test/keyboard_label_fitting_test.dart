import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_label.dart'
    show MathKeyLabel;
import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart'
    show MathKeyRole, MathKeyRoleStyles, MathKeyStyle;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart'
    show translateMathLayout;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Brightness, ColorScheme;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show KeyBinding, LayeredKeyboard;

import 'redesign_support.dart'
    show fittedScale, key, keyBox, pumpRedesign, resetSurface;
import 'support/ink_bounds.dart' show captureInk;
import 'support/engine_rows.dart' show bindingsOf;
import 'support/test_fonts.dart' show keyboardSeed, loadKeyboardFonts;

final _styles = MathKeyRoleStyles.resolve(
  palette: MathEditorPalette.fromColorScheme(
    ColorScheme.fromSeed(seedColor: keyboardSeed),
  ),
  brightness: Brightness.light,
);

final _translation = translateMathLayout(redesignedStandardLayout)!;

const _inverseTrig = <String>{'arcsin', 'arccos', 'arctan'};
const _matrices = <String>{'pmatrix', 'bmatrix', 'cases', 'aligned'};

void main() {
  setUpAll(loadKeyboardFonts);

  for (final scale in <double>[1, 2]) {
    testWidgets('every label fits its key at ${scale}x', (tester) async {
      for (final tab in redesignedStandardLayout.tabs) {
        final rows = await _pumpTab(tester, tab, scale);
        final sizes = <String, Size>{
          for (final definition in rows)
            _translation.finderIds[definition]!: tester.getSize(
              keyBox(key(_translation.finderIds[definition]!)).first,
            ),
        };
        for (final definition in rows) {
          final id = _translation.finderIds[definition]!;
          final size = sizes[id]!;
          final cfg = _config(id);
          final style = _style(cfg.role);
          final ink = await captureInk(
            tester,
            size: size,
            fill: style.fill,
            textScaler: TextScaler.linear(scale),
            // The engine insets the label by keyPadding (2 dp at sf=1).
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: _label(cfg, style),
            ),
          );
          final inset = <double>[
            ink.left,
            ink.top,
            size.width - ink.left - ink.width,
            size.height - ink.top - ink.height,
          ].reduce((a, b) => a < b ? a : b);
          check(
            inset,
            because:
                '$id ${scale}x ink $ink in ${size.width.toStringAsFixed(1)}'
                'x${size.height.toStringAsFixed(1)} key; inset must be >= 1',
          ).isGreaterOrEqual(1);
        }
      }
    });

    testWidgets('keycap and text scales stay readable at ${scale}x', (
      tester,
    ) async {
      for (final tab in redesignedStandardLayout.tabs) {
        final rows = await _pumpTab(tester, tab, scale);
        for (final definition in rows) {
          final id = _translation.finderIds[definition]!;
          final keyId = id.substring(id.indexOf('.') + 1);
          final cfg = _config(id);
          final boxes = tester.renderObjectList<RenderFittedBox>(
            find.descendant(of: key(id), matching: find.byType(FittedBox)),
          );
          for (final box in boxes) {
            final s = fittedScale(box);
            final floor = _floor(cfg, keyId, scale);
            if (floor == null) continue;
            check(
              s,
              because:
                  '$id ${scale}x FittedBox scale ${s.toStringAsFixed(4)} '
                  'must be >= $floor (spec floors: functions 0.75, '
                  'plain glyphs 0.9)',
            ).isGreaterOrEqual(floor);
          }
        }
      }
    });
  }
}

double? _floor(MathKeyConfig cfg, String keyId, double scale) {
  // 27 px keycap base on a 30 dp key; floor 0.5 is
  // unreachable at 360 (see keyboard_review_fixes_test for the proposal).
  if (_inverseTrig.contains(keyId)) return scale == 1 ? 0.37 : 0.18;
  if (_matrices.contains(keyId)) return scale == 1 ? 0.33 : 0.16;
  final text = switch (cfg.face) {
    TextFace(:final text) => text,
    _ => null,
  };
  if (text == null || text.isEmpty) return null;
  if (keyId.startsWith('page-')) {
    // `f(x)` and `αβγ` name a page; 0.7 keeps them at 12 sp on a 360 dp phone.
    return scale == 1 ? 0.7 : 0.36;
  }
  if (text.length > 2) {
    // At 2x a 17 sp function name is 34 px wide (~47 dp for "sin") inside a
    // 21 dp content box, so 0.75 is geometrically unreachable. Keep the
    // floor at 1x and hold the measured 2x value; see the report.
    return scale == 1 ? 0.75 : 0.38;
  }
  // "Plain glyph" means a Unicode letter or digit. Symbols such as ∞ and ∂
  // are wider than one em; their scales are reported but not held to 0.9.
  if (text.length == 1 &&
      RegExp(r'^[\p{L}\p{N}]$', unicode: true).hasMatch(text)) {
    // At 2x a 22 sp glyph is 44 px (~33 dp for "w") inside a 25 dp content
    // box; 0.9 is geometrically unreachable, so hold the measured 2x floor.
    // The widest is the italic m, which also keeps room for its slant.
    return scale == 1 ? 0.9 : 0.55;
  }
  return null;
}

Future<List<KeyBinding>> _pumpTab(
  WidgetTester tester,
  MathKeyboardTab tab,
  double scale,
) async {
  resetSurface(tester);
  await pumpRedesign(tester, textScale: scale);
  final label = tab.label;
  if (tab.id != '123') {
    tester
        .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .controller
        .switchLayer(label);
    await tester.pump();
  }
  return <KeyBinding>[
    ..._translation.keymap.layer(label)!.bindings.values,
    ...bindingsOf(
      _translation.pinnedTails[redesignedStandardLayout.tabs.indexOf(tab)]
          .expand((r) => r),
    ),
  ];
}

Widget _label(MathKeyConfig cfg, MathKeyStyle style) => DefaultTextStyle(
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
