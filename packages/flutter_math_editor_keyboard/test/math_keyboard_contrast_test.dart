import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart' show Brightness, Color;
import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart'
    show MathKeyRole, MathKeyRoleStyles;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

/// A pair of colours and the contrast it must reach.
typedef _Pair = ({String name, Color fg, Color bg, double threshold});

List<_Pair> _pairs(MathKeyRoleStyles s, {required bool highContrast}) {
  final text = MathKeyRoleStyles.textThreshold;
  final state = MathKeyRoleStyles.stateThreshold;
  final pairs = <_Pair>[
    // Text and icons, >= 4.5:1.
    (
      name: 'onSurface on neutral fill',
      fg: s.neutral.glyph,
      bg: s.neutral.fill,
      threshold: text,
    ),
    (
      name: 'onSurface on digit fill',
      fg: s.digit.glyph,
      bg: s.digit.fill,
      threshold: text,
    ),
    (
      name: 'onSurface on function fill',
      fg: s.function.glyph,
      bg: s.function.fill,
      threshold: text,
    ),
    (
      name: 'onPrimary on primary fill',
      fg: s.primary.glyph,
      bg: s.primary.fill,
      threshold: text,
    ),
    (
      name: 'onPrimary on active fill',
      fg: s.active.glyph,
      bg: s.active.fill,
      threshold: text,
    ),
    (
      name: 'onSurface on popup background',
      fg: s.popupText,
      bg: s.popupBackground,
      threshold: text,
    ),
    (
      name: 'onSurface on popup highlight',
      fg: s.popupHighlightText,
      bg: s.popupHighlight,
      threshold: text,
    ),
    (
      // The selected chip must read as a chip against the
      // popup body, not just carry readable glyphs. A soft surface tone (the
      // light chip is surfaceDim, not near-black) only needs a visible step.
      name: 'selected popup chip against popup body',
      fg: s.popupHighlight,
      bg: s.popupBackground,
      threshold: 1.15,
    ),
    (
      name: 'hint badge on neutral fill',
      fg: s.hintColor,
      bg: s.neutral.fill,
      threshold: text,
    ),
    (
      name: 'hint badge on function fill',
      fg: s.hintColor,
      bg: s.function.fill,
      threshold: text,
    ),
    (
      name: 'selected tab primary on background',
      fg: s.selectedTabColor,
      bg: s.keyboardBackground,
      threshold: text,
    ),
    (
      name: 'header utility enabled on background',
      fg: s.headerUtilityColor,
      bg: s.keyboardBackground,
      threshold: state,
    ),
    // States, >= 3:1.
    (
      name: 'active Shift against idle function key',
      fg: s.active.fill,
      bg: s.function.fill,
      threshold: state,
    ),
    (
      name: 'focus ring against background',
      fg: s.focusRingColor,
      bg: s.keyboardBackground,
      threshold: state,
    ),
    (
      name: '↵ (primary) against background',
      fg: s.primary.fill,
      bg: s.keyboardBackground,
      threshold: state,
    ),
    (
      name: 'caret-target placeholder against key fill',
      fg: s.caretTargetPlaceholder,
      bg: s.neutral.fill,
      threshold: state,
    ),
    (
      name: 'other placeholder against key fill',
      fg: s.otherPlaceholder,
      bg: s.neutral.fill,
      threshold: state,
    ),
  ];
  for (final role in <MathKeyRole>[
    MathKeyRole.neutral,
    MathKeyRole.digit,
    MathKeyRole.function,
    MathKeyRole.primary,
  ]) {
    pairs.add((
      name: 'caption on ${role.name} fill',
      fg: s.captionFor(role),
      bg: s.styleFor(role).fill,
      threshold: text,
    ));
  }
  if (highContrast) {
    for (final role in <MathKeyRole>[
      MathKeyRole.neutral,
      MathKeyRole.digit,
      MathKeyRole.function,
      MathKeyRole.primary,
    ]) {
      pairs.add((
        name: 'high-contrast outline against ${role.name} fill',
        fg: s.borderFor(role),
        bg: s.styleFor(role).fill,
        threshold: state,
      ));
    }
  }
  return pairs;
}

void main() {
  // Five seeds, light and dark, plus both high-contrast schemes.
  final schemes = <(String, ColorScheme)>[];
  const seeds = <(String, Color)>[
    ('blue', Color(0xFF0B57D0)),
    ('green', Color(0xFF1E8E3E)),
    ('red', Color(0xFFC5221F)),
    ('purple', Color(0xFF8430CE)),
    ('teal', Color(0xFF00897B)),
  ];
  for (final entry in seeds) {
    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      schemes.add((
        '${entry.$1}/${brightness.name}',
        ColorScheme.fromSeed(seedColor: entry.$2, brightness: brightness),
      ));
    }
  }
  schemes.add(('highContrastLight', ColorScheme.highContrastLight()));
  schemes.add(('highContrastDark', ColorScheme.highContrastDark()));

  test('every pair clears its threshold for every scheme', () {
    for (final entry in schemes) {
      final name = entry.$1;
      final scheme = entry.$2;
      final highContrast = name.startsWith('highContrast');
      final s = MathKeyRoleStyles.resolve(
        palette: MathEditorPalette.fromColorScheme(scheme),
        brightness: scheme.brightness,
        highContrast: highContrast,
      );
      for (final pair in _pairs(s, highContrast: highContrast)) {
        final ratio = MathKeyRoleStyles.contrastRatio(pair.fg, pair.bg);
        check(
          ratio,
          because:
              '$name: ${pair.name} = ${ratio.toStringAsFixed(2)}:1 '
              '(need >= ${pair.threshold.toStringAsFixed(1)}:1)',
        ).isGreaterOrEqual(pair.threshold);
      }
    }
  });

  test('key edges are deliberately low-contrast without high contrast', () {
    // Key edges: neutral against background is about 1.17
    // (light) / 1.35 (dark). The label identifies the key, so WCAG 1.4.11
    // does not require an edge here.
    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF6750A4),
        brightness: brightness,
      );
      final s = MathKeyRoleStyles.resolve(
        palette: MathEditorPalette.fromColorScheme(scheme),
        brightness: brightness,
      );
      final ratio = MathKeyRoleStyles.contrastRatio(
        s.neutral.fill,
        s.keyboardBackground,
      );
      check(
        ratio,
        because: '${brightness.name} neutral key edge vs background',
      ).isLessOrEqual(2);
    }
  });

  test('negative control: blending rescues a 1:1 scheme', () {
    // Deliberately bad scheme: the neutral fill and glyph are the same
    // mid-grey. Raw contrast is 1.0:1, so this test would fail without the
    // blending in MathKeyRoleStyles.resolve.
    const bad = Color(0xFF999999);
    final s = MathKeyRoleStyles.resolve(
      palette: MathEditorPalette.fromColorScheme(
        ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4)),
      ),
      brightness: Brightness.light,
      overrides: const MathKeyboardThemeData(
        neutralFill: bad,
        neutralGlyph: bad,
      ),
    );
    final raw = MathKeyRoleStyles.contrastRatio(bad, bad);
    final fixed = MathKeyRoleStyles.contrastRatio(
      s.neutral.glyph,
      s.neutral.fill,
    );
    check(raw, because: 'raw bad-scheme contrast').isCloseTo(1, 1e-9);
    check(
      raw,
      because: 'raw contrast must fail the threshold',
    ).isLessThan(MathKeyRoleStyles.textThreshold);
    check(
      fixed,
      because: 'blended contrast ${fixed.toStringAsFixed(2)}:1',
    ).isGreaterOrEqual(MathKeyRoleStyles.textThreshold);
  });

  test('header utility enabled state has >= 3:1 contrast and disabled is dimmer', () {
    for (final (label, scheme) in schemes) {
      final s = MathKeyRoleStyles.resolve(
        palette: MathEditorPalette.fromColorScheme(scheme),
        brightness: scheme.brightness,
      );
      final enabledRatio = MathKeyRoleStyles.contrastRatio(
        s.headerUtilityColor,
        s.keyboardBackground,
      );
      check(
        enabledRatio,
        because: '$label header utility enabled contrast >= 3:1',
      ).isGreaterOrEqual(3.0);

      // Disabled state has ~38% opacity.
      check(
        s.disabledForeground.a,
        because: '$label header utility disabled opacity is 38%',
      ).isCloseTo(0.38, 0.01);

      // Blended disabled color against keyboardBackground is distinctly dimmer.
      final blendedDisabled = Color.alphaBlend(
        s.disabledForeground,
        s.keyboardBackground,
      );
      final disabledRatio = MathKeyRoleStyles.contrastRatio(
        blendedDisabled,
        s.keyboardBackground,
      );
      check(
        disabledRatio,
        because:
            '$label disabled ratio ($disabledRatio) is dimmer than enabled ($enabledRatio)',
      ).isLessThan(enabledRatio);
    }
  });
}
