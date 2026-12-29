/// The pure paste-repair stage.
///
/// Every rule is exercised directly on [MathPasteRepair.apply], including the
/// record it leaves on [MathPasteDocument], the policy gate and the rule that
/// brace balancing waits for a strict decode failure. The Desmos, GeoGebra,
/// Word and LLM/chat shapes live in `test/fixtures/paste/repair_corpus.json`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathPasteDocument _document(String source) => MathPasteDocument(
  source: MathPasteSource.latex,
  expressions: <String>[source],
);

List<String> _kinds(MathPasteDocument document) => <String>[
  for (final repair in document.repairs) repair.kind.name,
];

/// Asserts the decoded text has no raw fallback.
void _expectNoRaw(String latex, {required String because}) {
  final document = mathDocumentFromLatex(latex);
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
  group('corpus', () {
    final corpus =
        jsonDecode(
              File('test/fixtures/paste/repair_corpus.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    for (final source in <String>['desmos', 'geogebra', 'word', 'llm']) {
      final entries = (corpus[source] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      test('$source payloads repair to the expected LaTeX', () {
        for (final entry in entries) {
          final raw = entry['raw'] as String;
          final expected = entry['expected'] as String;
          final repaired = MathPasteRepair.apply(_document(raw));

          check(repaired.expressions.single, because: raw).equals(expected);
          if (raw == expected) {
            check(repaired.repairs, because: raw).isEmpty;
            check(repaired.wasRepaired, because: raw).isFalse;
          } else {
            check(repaired.wasRepaired, because: raw).isTrue;
          }
          if (entry['decodes'] as bool) {
            _expectNoRaw(expected, because: raw);
          }
        }
      });
    }
  });

  group('records', () {
    test('a doubled backslash records the exact replacement', () {
      final repaired = MathPasteRepair.apply(_document(r'\\frac{1}{2}'));

      check(repaired.expressions.single).equals(r'\frac{1}{2}');
      check(_kinds(repaired)).deepEquals(<String>['doubledBackslash']);
      final repair = repaired.repairs.single;
      check(repair.before).equals(r'\\');
      check(repair.after).equals(r'\');
      check(repair.expressionIndex).equals(0);
    });

    test('Arabic and Persian digits record one run each', () {
      final repaired = MathPasteRepair.apply(_document('x٢١+۳۲'));

      check(repaired.expressions.single).equals('x21+32');
      check(_kinds(repaired)).deepEquals(<String>['digits', 'digits']);
      check(repaired.repairs.first.before).equals('٢١');
      check(repaired.repairs.first.after).equals('21');
      check(repaired.repairs.last.before).equals('۳۲');
      check(repaired.repairs.last.after).equals('32');
    });

    test('Unicode math records the converted run', () {
      final repaired = MathPasteRepair.apply(_document('𝑥𝑦+≤2'));

      check(repaired.expressions.single).equals('xy+\\le 2');
      check(
        _kinds(repaired),
      ).deepEquals(<String>['unicodeMath', 'unicodeMath']);
      check(repaired.repairs.first.before).equals('𝑥𝑦');
      check(repaired.repairs.first.after).equals('xy');
      check(repaired.repairs.last.before).equals('≤');
      check(repaired.repairs.last.after).equals('\\le ');
    });

    test('a text run records the whole unwrapped run', () {
      final repaired = MathPasteRepair.apply(
        _document(r'\text{𝑥}\text{+}\text{1}'),
      );

      check(_kinds(repaired)).deepEquals(<String>['textRun', 'unicodeMath']);
      check(repaired.repairs.first.before).equals(r'\text{𝑥}\text{+}\text{1}');
      check(repaired.repairs.first.after).equals('𝑥+1');
    });

    test('a multi-row document records the row index', () {
      final repaired = MathPasteRepair.apply(
        MathPasteDocument(
          source: MathPasteSource.geogebraPlainText,
          expressions: <String>[r'\frac{1}{2}', 'x٢'],
        ),
      );

      check(repaired.repairs.single.expressionIndex).equals(1);
      check(repaired.expressions).deepEquals(<String>[r'\frac{1}{2}', 'x2']);
    });
  });

  group('brace balancing', () {
    test('records the whole expression after strict decode failed', () {
      final repaired = MathPasteRepair.apply(_document(r'\frac{1}{2'));

      check(repaired.expressions.single).equals(r'\frac{1}{2}');
      check(_kinds(repaired)).deepEquals(<String>['braceBalance']);
      check(repaired.repairs.single.before).equals(r'\frac{1}{2');
      check(repaired.repairs.single.after).equals(r'\frac{1}{2}');
    });

    test('balanced braces are never rewritten even when decode fails', () {
      const source = r'\invalid{x}';

      final repaired = MathPasteRepair.apply(_document(source));

      check(repaired.expressions.single).equals(source);
      check(repaired.wasRepaired).isFalse;
    });
  });

  group('no-op', () {
    test('an already-clean payload is returned as the same document', () {
      final document = _document(r'\frac{1}{2}+x^{2}');

      check(identical(MathPasteRepair.apply(document), document)).isTrue;
    });

    test('a disabled policy is returned as the same document', () {
      final document = _document(r'\\frac{1}{2}');

      final repaired = MathPasteRepair.apply(
        document,
        policy: const MathConstructPolicy(repairPaste: false),
      );

      check(identical(repaired, document)).isTrue;
      check(repaired.wasRepaired).isFalse;
    });

    test('the calculator preset keeps the stage on by default', () {
      const policy = MathConstructPolicy.calculator;

      check(policy.repairPaste).isTrue;
      check(
        MathPasteRepair.apply(_document(r'\\pi'), policy: policy).wasRepaired,
      ).isTrue;
    });
  });

  group('doubled backslashes', () {
    test('a matrix row separator inside an environment is kept', () {
      const source = r'\begin{matrix}a & b \\ c & d\end{matrix}';

      final repaired = MathPasteRepair.apply(_document(source));

      check(repaired.expressions.single).equals(source);
      check(repaired.wasRepaired).isFalse;
    });

    test('a doubled environment opener is repaired', () {
      final repaired = MathPasteRepair.apply(
        _document(r'\\begin{matrix}a&b\\end{matrix}'),
      );

      check(
        repaired.expressions.single,
      ).equals(r'\begin{matrix}a&b\end{matrix}');
      check(
        _kinds(repaired),
      ).deepEquals(<String>['doubledBackslash', 'doubledBackslash']);
    });

    test('a top-level line break before a non-command is kept', () {
      const source = r'a\\b';

      final repaired = MathPasteRepair.apply(_document(source));

      check(repaired.expressions.single).equals(source);
      check(repaired.wasRepaired).isFalse;
    });

    test('a known command after a row separator outside a matrix is fixed', () {
      final repaired = MathPasteRepair.apply(_document(r'\\pi x'));

      check(repaired.expressions.single).equals(r'\pi x');
    });

    test('a structural command outside the symbol table is fixed', () {
      final repaired = MathPasteRepair.apply(_document(r'\\dfrac{1}{2}'));

      check(repaired.expressions.single).equals(r'\dfrac{1}{2}');
    });

    test('a repaired text group is then unwrapped', () {
      final repaired = MathPasteRepair.apply(_document(r'\\text{2}'));

      check(repaired.expressions.single).equals('2');
      check(
        _kinds(repaired),
      ).deepEquals(<String>['doubledBackslash', 'textRun']);
    });
  });

  group('text protection', () {
    test('digits inside multi-character text stay literal', () {
      final repaired = MathPasteRepair.apply(_document(r'\text{٢٢}'));

      check(repaired.expressions.single).equals(r'\text{٢٢}');
      check(repaired.wasRepaired).isFalse;
    });

    test('a single-character text run unwraps and converts', () {
      final repaired = MathPasteRepair.apply(_document(r'\text{𝑥}'));

      // A single-character run unwraps to math, then converts; that is the
      // documented repair. A multi-character text body is protected.
      check(repaired.expressions.single).equals('x');
    });

    test('a multi-character text body keeps its Unicode math', () {
      final repaired = MathPasteRepair.apply(_document(r'\text{𝑥𝑦}'));

      check(repaired.expressions.single).equals(r'\text{𝑥𝑦}');
      check(repaired.wasRepaired).isFalse;
    });
  });

  group('call sites', () {
    test('the repair stage is only invoked by the paste pipeline', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.path.endsWith('math_paste_normalizer.dart')) continue;
        // Documentation mentions are not invocations.
        final code = entity
            .readAsStringSync()
            .split('\n')
            .where((line) => !line.trimLeft().startsWith('//'))
            .join('\n');
        if (code.contains('MathPasteRepair.apply(')) offenders.add(entity.path);
      }
      // Typed input never goes through the paste normalizer, so no other
      // library may run the repair stage.
      check(offenders).isEmpty;
    });
  });
}
