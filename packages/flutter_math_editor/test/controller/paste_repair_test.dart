/// Policy-gated paste repair through the public controller.
///
/// The repair stage turns common foreign clipboard shapes (JSON-doubled
/// backslashes, Arabic-Indic digits, Word's Unicode math and per-character
/// `\text{}` runs, truncated LaTeX) into something the codec decodes, while
/// matrix row separators and typed input stay untouched.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        FractionNode,
        MathConstructPolicy,
        MathDocument,
        MathSlot,
        MatrixNode,
        RawLatexNode,
        ScriptNode,
        SymbolNode,
        TextNode;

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
  group('doubled backslashes', () {
    test('a doubled command before a group is repaired', () {
      final controller = MathEditingController();

      controller.paste(r'\\frac{1}{2}');

      check(controller.latex).equals(r'\frac{1}{2}');
      check(controller.document.root.children.single).isA<FractionNode>();
      _expectNoRaw(controller.document, because: r'\\frac{1}{2}');
    });

    test('a doubled environment opener is repaired', () {
      final controller = MathEditingController();

      controller.paste(r'\\begin{matrix}a&b\\c&d\\end{matrix}');

      check(controller.latex).equals(r'\begin{matrix}a&b\\c&d\end{matrix}');
      check(controller.document.root.children.single).isA<MatrixNode>();
    });

    test('matrix row separators are never touched', () {
      for (final (source, rows) in <(String, int)>[
        (r'\begin{matrix}a & b \\ c & d\end{matrix}', 2),
        (r'\begin{matrix}a\\frac{1}{2}\end{matrix}', 2),
        (r'\begin{cases}x & x>0 \\ -x & x\le 0\end{cases}', 2),
      ]) {
        final controller = MathEditingController();
        controller.paste(source);
        final matrix = controller.document.root.children.single as MatrixNode;
        check(matrix.rows.length, because: source).equals(rows);
      }
    });
  });

  group('digits and Unicode math', () {
    test('Arabic-Indic digits become ASCII', () {
      final controller = MathEditingController();

      controller.paste('x٢+١');

      check(controller.latex).equals('x2+1');
    });

    test('extended Arabic-Indic (Persian) digits become ASCII', () {
      final controller = MathEditingController();

      controller.paste('x۳+۲');

      check(controller.latex).equals('x3+2');
    });

    test('math italic letters outside text become ASCII', () {
      final controller = MathEditingController();

      controller.paste('𝑥^2+𝑦');

      check(controller.latex).equals('x^2+y');
    });

    test('a GeoGebra labelled row keeps its structure after repair', () {
      final controller = MathEditingController();

      controller.paste('eq1: 𝑥² + 𝑦² = 9');

      _expectNoRaw(controller.document, because: 'eq1');
      check(controller.document.root.children.whereType<ScriptNode>().length)
          .equals(2);
      check(controller.latex).equals('x^2+y^2=9');
    });
  });

  group('text runs', () {
    test('a single-character text run becomes math', () {
      final controller = MathEditingController();

      controller.paste(r'\text{2}');

      check(controller.latex).equals('2');
      check(controller.document.root.children.single).isA<SymbolNode>();
      check(controller.document.root.children.whereType<TextNode>()).isEmpty;
    });

    test('adjacent single-character runs unwrap together', () {
      final controller = MathEditingController();

      controller.paste(r'\text{𝑥}\text{+}\text{1}');

      check(controller.latex).equals('x+1');
      check(controller.document.root.children.whereType<TextNode>()).isEmpty;
    });

    test('multi-character text stays text', () {
      final controller = MathEditingController();

      controller.paste(r'\text{km}+1');

      check(controller.document.root.children.first).isA<TextNode>();
      check(controller.latex).equals(r'\text{km}+1');
    });
  });

  group('brace balancing', () {
    test('a truncated group is balanced after strict decode fails', () {
      final controller = MathEditingController();

      controller.paste(r'\frac{1}{2');

      check(controller.document.root.children.single).isA<FractionNode>();
      check(controller.latex).equals(r'\frac{1}{2}');
    });

    test('an extra closer is dropped after strict decode fails', () {
      final controller = MathEditingController();

      controller.paste(r'\frac{1}{2}}');

      check(controller.document.root.children.single).isA<FractionNode>();
      check(controller.latex).equals(r'\frac{1}{2}');
    });

    test('balanced invalid LaTeX keeps the text fallback', () {
      final controller = MathEditingController();

      controller.paste(r'\invalid{x}');

      check(controller.document.root.children.single).isA<TextNode>();
    });
  });

  group('policy', () {
    test('the calculator preset repairs by default', () {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.calculator,
      );

      controller.paste(r'\\frac{1}{2}');

      check(controller.document.root.children.single).isA<FractionNode>();
    });

    test('a host can disable the repair stage', () {
      final controller = MathEditingController(
        constructPolicy: const MathConstructPolicy(repairPaste: false),
      );

      controller.paste(r'\\frac{1}{2}');

      check(controller.latex).equals(r'\\frac{1}{2}');
    });
  });

  group('typed input', () {
    test('typing a non-ASCII digit never repairs it', () {
      final controller = MathEditingController();

      controller.typeCharacter('٢');

      check(controller.latex).contains('٢');
      check(controller.latex.contains('2')).isFalse;
    });
  });
}
