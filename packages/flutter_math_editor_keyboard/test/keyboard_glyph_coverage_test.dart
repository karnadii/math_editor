import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart'
    show MathKeyConfig, MathKeyboardTab, TextFace;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_test/flutter_test.dart';

import 'support/ink_bounds.dart' show InkProbe, captureInkProbe;
import 'support/test_fonts.dart' show loadKeyboardFonts;

const _size = Size(60, 60);
const _fill = Color(0xFFFFFFFF);

class _Face {
  const _Face(this.id, this.text);

  final String id;
  final String text;
}

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('no preset text face renders as tofu', (tester) async {
    final faces = _faces();
    final tofu = await _probe(tester, '\u0378');
    // Tofu reference is kept in the assertion message below (no test output).
    check(faces, because: 'collected text faces').isNotEmpty;
    for (final face in faces) {
      for (final rune in face.text.runes) {
        final character = String.fromCharCode(rune);
        if (character.trim().isEmpty) continue;
        final probe = await _probe(tester, character);
        check(
          probe.box.isEmpty || probe.signature != tofu.signature,
          because:
              '${face.id} U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')} '
              "('$character') sig=${probe.signature} must differ from "
              'tofu=$tofu',
        ).isTrue;
      }
    }
  });
}

Future<InkProbe> _probe(WidgetTester tester, String text) => captureInkProbe(
  tester,
  size: _size,
  fill: _fill,
  child: Text(text, style: const TextStyle(fontFamily: 'Roboto', fontSize: 22)),
);

List<_Face> _faces() {
  final out = <_Face>[];
  for (final tab in redesignedStandardLayout.tabs) {
    for (final row in tab.rows) {
      for (final key in row) {
        _add(out, tab, key);
      }
    }
  }
  return out;
}

void _add(List<_Face> out, MathKeyboardTab tab, MathKeyConfig key) {
  final id = '${tab.id}.${key.id ?? 'r?c?'}';
  // Only effective Text faces are rasterized with Roboto. Icon and explicit
  // KaTeX faces use different renderers and must not be probed here.
  final text = switch (key.face) {
    TextFace(:final text) => text,
    _ => null,
  };
  if (text != null && text.isNotEmpty) {
    out.add(_Face(id, text));
  }
  for (final alternate in key.alternates) {
    _add(out, tab, alternate);
  }
  final shifted = key.shifted;
  if (shifted != null) _add(out, tab, shifted);
}
