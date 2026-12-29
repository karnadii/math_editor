/// Pure grapheme-bounded source operations used by raw-LaTeX input.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show TextSelection;
import 'package:flutter_math_editor/src/input/raw_latex_editing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const source = 'e\u0301+👩‍💻';
  final buffer = RawLatexSourceBuffer(source);

  test(
    'normalizes and clamps source selections without splitting graphemes',
    () {
      final selection = const RawLatexSourceSelection(
        base: 9,
        extent: -4,
      ).normalized(buffer.length);
      check(selection.base).equals(0);
      check(selection.extent).equals(3);
      check(selection.isCollapsed).isFalse;
      check(buffer.selectedText(selection)).equals(source);
      check(
        buffer.selectedText(const RawLatexSourceSelection(base: 1, extent: 1)),
      ).isEmpty;
    },
  );

  test('literal insert and replacement return a collapsed grapheme caret', () {
    final inserted = buffer.insert(
      const RawLatexSourceSelection(base: 1, extent: 1),
      r'\frac{}{}',
    );
    check(inserted.source).equals('e\u0301\\frac{}{}+👩‍💻');
    check(inserted.selection.base).equals(10);
    check(inserted.selection.extent).equals(10);

    final replaced = buffer.replace(
      const RawLatexSourceSelection(base: 2, extent: 0),
      'x',
    );
    check(replaced.source).equals('x👩‍💻');
    check(replaced.selection)
        .equals(const RawLatexSourceSelection(base: 1, extent: 1));
  });

  test('Backspace and Delete stay inside the source buffer', () {
    check(buffer.backspace(const RawLatexSourceSelection(base: 0, extent: 0)))
        .equals((
          source: source,
          selection: RawLatexSourceSelection(base: 0, extent: 0),
        ));
    check(buffer.delete(const RawLatexSourceSelection(base: 3, extent: 3)))
        .equals((
          source: source,
          selection: RawLatexSourceSelection(base: 3, extent: 3),
        ));

    final backspace = buffer.backspace(
      const RawLatexSourceSelection(base: 1, extent: 1),
    );
    check(backspace.source).equals('+👩‍💻');
    check(backspace.selection.base).equals(0);
    final forward = buffer.delete(
      const RawLatexSourceSelection(base: 1, extent: 1),
    );
    check(forward.source).equals('e\u0301👩‍💻');
    check(forward.selection.base).equals(1);

    final selected = buffer.backspace(
      const RawLatexSourceSelection(base: 3, extent: 1),
    );
    check(selected.source).equals('e\u0301');
    check(selected.selection.base).equals(1);
  });

  test('Left and Right move by graphemes and optionally extend selection', () {
    final atEnd = const RawLatexSourceSelection(base: 3, extent: 3);
    check(buffer.moveLeft(atEnd))
        .equals(const RawLatexSourceSelection(base: 2, extent: 2));
    check(buffer.moveRight(atEnd)).equals(atEnd);
    check(buffer.moveLeft(atEnd, extend: true))
        .equals(const RawLatexSourceSelection(base: 3, extent: 2));
    check(
      buffer.moveRight(
        const RawLatexSourceSelection(base: 0, extent: 0),
        extend: true,
      ),
    ).equals(const RawLatexSourceSelection(base: 0, extent: 1));
    check(buffer.moveLeft(const RawLatexSourceSelection(base: 0, extent: 2)))
        .equals(const RawLatexSourceSelection(base: 0, extent: 0));
    check(buffer.moveRight(const RawLatexSourceSelection(base: 0, extent: 2)))
        .equals(const RawLatexSourceSelection(base: 2, extent: 2));
    check(
      buffer.moveLeft(
        const RawLatexSourceSelection(base: 0, extent: 2),
        extend: true,
      ),
    ).equals(const RawLatexSourceSelection(base: 0, extent: 1));
    check(
      buffer.moveRight(
        const RawLatexSourceSelection(base: 0, extent: 2),
        extend: true,
      ),
    ).equals(const RawLatexSourceSelection(base: 0, extent: 3));
    check(
      buffer.moveLeft(
        const RawLatexSourceSelection(base: 3, extent: 1),
        extend: true,
      ),
    ).equals(const RawLatexSourceSelection(base: 3, extent: 0));
    check(
      buffer.moveRight(
        const RawLatexSourceSelection(base: 3, extent: 1),
        extend: true,
      ),
    ).equals(const RawLatexSourceSelection(base: 3, extent: 2));
  });

  test('Home and End bound movement and Up/Down are exact no-ops', () {
    const middle = RawLatexSourceSelection(base: 1, extent: 2);
    check(buffer.home(middle))
        .equals(const RawLatexSourceSelection(base: 0, extent: 0));
    check(buffer.end(middle))
        .equals(const RawLatexSourceSelection(base: 3, extent: 3));
    check(buffer.home(middle, extend: true))
        .equals(const RawLatexSourceSelection(base: 1, extent: 0));
    check(buffer.end(middle, extend: true))
        .equals(const RawLatexSourceSelection(base: 1, extent: 3));
    check(buffer.up(middle)).equals(middle);
    check(buffer.down(middle)).equals(middle);
    check(buffer.selectAll())
        .equals(const RawLatexSourceSelection(base: 0, extent: 3));
  });

  test('maps UTF-16 platform offsets only at whole-grapheme boundaries', () {
    final offsets = <int?>[
      buffer.graphemeOffsetToUtf16(0),
      buffer.graphemeOffsetToUtf16(1),
      buffer.graphemeOffsetToUtf16(2),
      buffer.graphemeOffsetToUtf16(3),
    ];
    check(offsets).deepEquals(<int>[0, 2, 3, 8]);
    for (final offset in <int>[0, 2, 3, 8]) {
      check(buffer.utf16OffsetToGrapheme(offset)).isNotNull;
    }
    check(buffer.utf16OffsetToGrapheme(1)).isNull;
    check(buffer.utf16OffsetToGrapheme(4)).isNull;
    check(buffer.utf16OffsetToGrapheme(-1)).isNull;
    check(buffer.utf16OffsetToGrapheme(9)).isNull;
    check(buffer.graphemeOffsetToUtf16(-1)).isNull;
    check(buffer.graphemeOffsetToUtf16(4)).isNull;
  });

  test('converts platform selections without accepting split graphemes', () {
    final selection = RawLatexSourceSelection.fromTextSelection(
      source,
      const TextSelection(baseOffset: 3, extentOffset: 0),
    );
    check(selection).isNotNull;
    check(selection!.toTextSelection(source))
        .equals(const TextSelection(baseOffset: 3, extentOffset: 0));
    check(
      RawLatexSourceSelection.fromTextSelection(
        source,
        const TextSelection.collapsed(offset: 1),
      ),
    ).isNull;
  });
}
