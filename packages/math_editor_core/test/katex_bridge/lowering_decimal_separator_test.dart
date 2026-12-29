/// Lowering substitutes the decimal separator glyph.
///
/// Only the registry's `decimal_point` symbol changes: the AST keeps the
/// canonical `.`, public LaTeX is untouched, and text-mode periods, commas and
/// matrix separators never change. The substituted comma keeps the decimal
/// point's textord atom class, so it adds no punctuation spacing.
library;

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// Every glyph text painted by [box], in reading order.
List<String> glyphsIn(BoxNode box) {
  final glyphs = <String>[];
  void visit(BoxNode node) {
    switch (node) {
      case GlyphNode(:final text):
        glyphs.add(text);
      case HBoxNode(:final children):
      case SpanNode(:final children):
        for (final child in children) {
          visit(child);
        }
      case VListNode(:final positions):
        for (final position in positions) {
          visit(position.box);
        }
      case EncloseNode(:final child):
        visit(child);
      case KernNode():
      case RuleNode():
      case SvgPathNode():
      case ImageNode():
      case TextRunNode():
        break;
      case _:
        break;
    }
  }

  visit(box);
  return glyphs;
}

/// The lowered glyphs of [latex] with [separator].
List<String> loweredGlyphs(
  String latex, {
  MathDecimalSeparator separator = MathDecimalSeparator.dot,
}) => glyphsIn(
  renderNodesToBox(
    KatexLowering.lower(LatexCodec.decode(latex), decimalSeparator: separator),
  ),
);

/// Asserts that lowering [document] with [separator] renders with the same
/// root dimensions as KaTeX's own parse of [source].
void checkSameDimensions(
  MathDocument document,
  String source, {
  required MathDecimalSeparator separator,
}) {
  final actual = renderNodesToBox(
    KatexLowering.lower(document, decimalSeparator: separator),
  );
  final expected = renderToBox(source);
  check(actual.width, because: source).isCloseTo(expected.width, 1e-6);
  check(actual.height, because: source).isCloseTo(expected.height, 1e-6);
  check(actual.depth, because: source).isCloseTo(expected.depth, 1e-6);
}

void main() {
  group('display', () {
    test('the default stays the canonical dot', () {
      check(loweredGlyphs('3.14')).deepEquals(<String>['3', '.', '1', '4']);
    });

    test('a comma locale paints the comma', () {
      check(
        loweredGlyphs('3.14', separator: MathDecimalSeparator.comma),
      ).deepEquals(<String>['3', ',', '1', '4']);
    });

    test('the AST keeps the canonical dot', () {
      final document = LatexCodec.decode('3.14');
      KatexLowering.lower(
        document,
        decimalSeparator: MathDecimalSeparator.comma,
      );
      final point = document.root.children[1] as SymbolNode;
      check(point.value).equals('.');
      check(point.kind).equals(SymbolKind.number);
    });

    test('every decimal in a document is substituted', () {
      final glyphs = loweredGlyphs(
        r'\frac{1.5}{2.5}',
        separator: MathDecimalSeparator.comma,
      );
      check(
        glyphs.where((glyph) => glyph == ',').toList(),
      ).deepEquals(<String>[',', ',']);
      check(glyphs.contains('.')).isFalse;
    });

    test('matrix cells are decimals too', () {
      final glyphs = loweredGlyphs(
        r'\begin{pmatrix}1.5&2\end{pmatrix}',
        separator: MathDecimalSeparator.comma,
      );
      check(glyphs).deepEquals(<String>['(', '1', ',', '5', '2', ')']);
    });
  });

  group('only the decimal_point symbol changes', () {
    test('a punctuation comma stays a comma', () {
      check(
        loweredGlyphs('(1,2)', separator: MathDecimalSeparator.comma),
      ).deepEquals(<String>['(', '1', ',', '2', ')']);
    });

    test('a text-mode period stays a period', () {
      final glyphs = loweredGlyphs(
        r'\text{3.14}',
        separator: MathDecimalSeparator.comma,
      );
      check(glyphs).deepEquals(<String>['3', '.', '1', '4']);
    });

    test('a lone decimal point is the registry symbol and is shown', () {
      // `.` decodes to the registry's decimal_point identity, so it follows
      // the configured separator even without surrounding digits.
      check(
        loweredGlyphs('.', separator: MathDecimalSeparator.comma),
      ).deepEquals(<String>[',']);
    });
  });

  group('dimensions keep decimal semantics', () {
    test('the comma is textord, not punctuation', () {
      // A punctuation comma gets KaTeX's thin space after it; a decimal
      // separator must not. The braced comma is KaTeX's own no-space form.
      final document = LatexCodec.decode('3.14');
      checkSameDimensions(
        document,
        '3{,}14',
        separator: MathDecimalSeparator.comma,
      );
    });

    test('the dot default matches a direct render', () {
      final document = LatexCodec.decode('3.14');
      checkSameDimensions(
        document,
        '3.14',
        separator: MathDecimalSeparator.dot,
      );
    });
  });

  group('round-trip', () {
    test('encoding the lowered document stays canonical', () {
      final document = LatexCodec.decode('3.14');
      KatexLowering.lower(
        document,
        decimalSeparator: MathDecimalSeparator.comma,
      );
      check(document.toLatex()).equals('3.14');
    });

    test('a comma decimal is not decoded as a decimal', () {
      // The public LaTeX grammar stays canonical: a literal comma is
      // punctuation, not a decimal point, whatever the display setting is.
      final document = LatexCodec.decode('3,14');
      final kinds = document.root.children
          .whereType<SymbolNode>()
          .map((node) => node.kind)
          .toList();
      check(kinds).deepEquals(<SymbolKind>[
        SymbolKind.number,
        SymbolKind.punctuation,
        SymbolKind.number,
        SymbolKind.number,
      ]);
    });
  });
}
