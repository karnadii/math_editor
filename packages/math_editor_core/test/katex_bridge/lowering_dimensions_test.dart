/// Lowering must produce KaTeX's own dimensions for textord symbols.
///
/// KaTeX's symbol table classifies `\nexists` and `/` (among others) as
/// `textord`. Lowering a decoded document must therefore emit a `TextOrdNode`
/// for them, not a `MathOrdNode`, so that `renderNodesToBox(lower(doc))` has the
/// same dimensions as a direct `renderToBox(latex)`.
library;

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// Asserts that lowering [latex] renders with the same root dimensions as
/// KaTeX's own parse of [latex].
void checkLoweringMatchesDirectRender(String latex) {
  final document = mathDocumentFromLatex(latex);
  final lowered = renderNodesToBox(KatexLowering.lower(document));
  final direct = renderToBox(latex);
  check(
    lowered.width,
    because: 'lowered width of $latex vs direct KaTeX render',
  ).isCloseTo(direct.width, 1e-6);
  check(
    lowered.height,
    because: 'lowered height of $latex vs direct KaTeX render',
  ).isCloseTo(direct.height, 1e-6);
  check(
    lowered.depth,
    because: 'lowered depth of $latex vs direct KaTeX render',
  ).isCloseTo(direct.depth, 1e-6);
}

void main() {
  group('lowering textord symbols keeps direct KaTeX dimensions', () {
    test(r'lower(\nexists x) matches renderToBox(\nexists x)', () {
      checkLoweringMatchesDirectRender(r'\nexists x');
    });
    test(r'lower(a/b) matches renderToBox(a/b)', () {
      checkLoweringMatchesDirectRender(r'a/b');
    });

    // Bare symbols (the root cause is per-symbol, not per-expression).
    test(r'lower(\nexists) matches direct render', () {
      checkLoweringMatchesDirectRender(r'\nexists');
    });
    test('lower(/) matches direct render', () {
      checkLoweringMatchesDirectRender('/');
    });

    // Related inputs that already worked must stay working.
    for (final latex in <String>[
      r'\exists x',
      r'\forall x',
      r'\emptyset',
      r'\infty',
      'a+b',
    ]) {
      test('lower($latex) matches direct render', () {
        checkLoweringMatchesDirectRender(latex);
      });
    }

    // The whole class of KaTeX textord symbols decoded as variables must be
    // lowered to TextOrdNodes, not just the two measured repros.
    for (final latex in <String>[
      r'\varnothing',
      r'\aleph',
      r'\ell',
      r'\hbar',
      r'\Omega',
      r'\Sigma',
      r'\prime',
      r'\top',
      r'\backslash',
    ]) {
      test('lower($latex) matches direct render (textord class)', () {
        checkLoweringMatchesDirectRender(latex);
      });
    }
  });
}
