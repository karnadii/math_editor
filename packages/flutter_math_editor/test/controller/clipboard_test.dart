import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';

MathPosition _at(int offset) => MathPosition(offset: offset);

void _expectNoRaw(MathDocument document, {required String because}) {
  final raw = <String>[];
  void visit(MathSlot slot) {
    for (final node in slot.children) {
      if (node is RawLatexNode) raw.add(node.latex);
      for (final child in node.slots) {
        visit(child);
      }
    }
  }

  visit(document.root);
  check(raw, because: because).isEmpty;
}

void main() {
  group('clipboard', () {
    test('copy writes the selection as canonical LaTeX', () async {
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}+c');
      final clipboard = InMemoryMathClipboard();
      // The fraction is a single atom at offsets [0, 1).
      controller.selection = MathSelection(base: _at(0), extent: _at(1));

      await controller.copySelection(clipboard: clipboard);

      check(clipboard.text).equals(r'\frac{a}{b}');
      check(controller.latex).equals(r'\frac{a}{b}+c');
    });

    test('cut writes the selection and deletes it', () async {
      final controller = MathEditingController(initialLatex: 'abc');
      final clipboard = InMemoryMathClipboard();
      controller.selection = MathSelection(base: _at(1), extent: _at(3));

      await controller.cutSelection(clipboard: clipboard);

      check(clipboard.text).equals('bc');
      check(controller.latex).equals('a');
      check(controller.selection.extent).equals(_at(1));
      check(controller.canUndo).isTrue;
    });

    test('a collapsed selection is a no-op for copy and cut', () async {
      final controller = MathEditingController(initialLatex: 'ab');
      final clipboard = InMemoryMathClipboard();
      controller.selection = MathSelection.collapsed(_at(1));

      await controller.copySelection(clipboard: clipboard);
      await controller.cutSelection(clipboard: clipboard);

      check(clipboard.text).isNull;
      check(controller.latex).equals('ab');
    });

    test('paste decodes LaTeX and replaces the selection', () {
      final controller = MathEditingController(initialLatex: 'a+c');
      // Offsets [2, 3) cover the trailing `c`.
      controller.selection = MathSelection(base: _at(2), extent: _at(3));

      controller.paste(r'\frac{b}{d}');

      check(controller.latex).equals(r'a+\frac{b}{d}');
    });

    test('paste of invalid LaTeX falls back to a text node', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.selection = MathSelection.collapsed(_at(1));

      controller.paste(r'\invalid{');

      // Text-mode specials are escaped by the shared helper, so
      // the fallback is valid, marker-free LaTeX.
      check(controller.latex).equals(r'x\text{\textbackslash{}invalid\{}');
      final node = controller.document.root.children.last;
      check(node).isA<TextNode>();
      final text = node as TextNode;
      check(
        text.body.children.every(
          (child) => child is SymbolNode && child.kind == SymbolKind.text,
        ),
      ).isTrue;
      check(
        text.body.children.map((child) => (child as SymbolNode).value).join(),
      ).equals(r'\invalid{');
    });

    for (final latex in [r'90\degree', r'90^{\circ}']) {
      test('degree survives copy and paste of $latex', () async {
        final source = MathEditingController(initialLatex: latex);
        final target = MathEditingController();
        addTearDown(source.dispose);
        addTearDown(target.dispose);
        final clipboard = InMemoryMathClipboard();
        source.selection = MathSelection(
          base: _at(0),
          extent: _at(source.document.root.children.length),
        );
        await source.copySelection(clipboard: clipboard);
        target.paste(clipboard.text!);
        _expectNoRaw(target.document, because: latex);
        final converter = MathExportConverter();
        final expected = converter.convertDocument(
          LatexCodec.decode(r'90\degree'),
        );
        final actual = converter.convertDocument(target.document);
        check(jsonEncode(actual.node!)).equals(jsonEncode(expected.node!));
      });
    }

    test('copy and cut round-trip LaTeX through the clipboard', () async {
      final source = MathEditingController(initialLatex: r'\sqrt{x}+1');
      final clipboard = InMemoryMathClipboard();
      source.selection = MathSelection(base: _at(0), extent: _at(1));
      await source.copySelection(clipboard: clipboard);
      check(clipboard.text).equals(r'\sqrt{x}');

      final target = MathEditingController(initialLatex: 'y');
      target.selection = MathSelection.collapsed(_at(0));
      target.paste(clipboard.text!);
      check(target.latex).equals(r'\sqrt{x}y');

      await source.cutSelection(clipboard: clipboard);
      check(source.latex).equals('+1');
      target.paste(clipboard.text!);
      check(target.latex).equals(r'\sqrt{x}\sqrt{x}y');
    });

    test('paste canonicalizes balanced plain parentheses', () {
      final controller = MathEditingController();
      controller.paste('(x+1)');

      check(controller.latex).equals(r'\left(x+1\right)');
      check(controller.document.root.children.single).isA<DelimiterNode>();
      _expectNoRaw(controller.document, because: '(x+1)');
    });

    test('paste keeps unbalanced parentheses flat', () {
      final controller = MathEditingController();
      controller.paste('(x+1');

      check(controller.latex).equals('(x+1');
      check(controller.document.root.children.whereType<DelimiterNode>())
          .isEmpty;
    });

    test('paste of Desmos LaTeX drops control spaces without raw nodes', () {
      for (final source in <String>[
        r'y=\sin\left(x\right)',
        r'x^{2}+y^{2}=9',
        r'y=\frac{1}{2\ \sqrt{\left(x\right)+\pi}}',
        r'y=\operatorname{mod}\left(x,3\right)',
        r'y\sim2x+1',
      ]) {
        final controller = MathEditingController();
        controller.paste(source);
        _expectNoRaw(controller.document, because: source);
        check(controller.latex.contains(r'\ '), because: source).isFalse;
      }
    });

    test('paste of GeoGebra plain text strips labels and keeps scripts', () {
      final controller = MathEditingController();
      controller.paste('eq1: x² + y² = 9');

      _expectNoRaw(controller.document, because: 'eq1');
      check(controller.document.root.children.whereType<ScriptNode>().length)
          .equals(2);
      check(controller.latex.contains('eq1')).isFalse;
      check(controller.latex.contains('x^2')).isTrue;
    });

    test('a multi-row GeoGebra payload inserts its first expression', () {
      final controller = MathEditingController();
      controller.paste('eq1: x² + y² = 9\nf: y = sin(x)');

      _expectNoRaw(controller.document, because: 'multi-row');
      check(controller.document.root.children.whereType<ScriptNode>().length)
          .equals(2);
      check(controller.latex.contains('sin')).isFalse;
    });

    test('paste leaves parentheses inside text groups alone', () {
      final controller = MathEditingController();
      controller.paste(r'\text{(a)}');

      check(controller.latex).equals(r'\text{(a)}');
      check(controller.document.root.children.whereType<DelimiterNode>())
          .isEmpty;
    });

    test('undo restores the selection that was active before an edit', () {
      final controller = MathEditingController(initialLatex: 'ab');
      controller.selection = MathSelection.collapsed(_at(1));

      controller.insertSymbol('X');
      check(controller.latex).equals('aXb');

      controller.undo();
      check(controller.latex).equals('ab');
      check(controller.selection.base).equals(_at(1));
      check(controller.selection.extent).equals(_at(1));
      check(controller.selection).equals(MathSelection.collapsed(_at(1)));

      controller.redo();
      check(controller.latex).equals('aXb');
    });
  });
}
