import 'dart:io';

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/model/ast.dart' show classifySymbolKind;
import 'package:test/test.dart';

/// Every value the classifier claims specific knowledge of, read from its
/// source so the test covers the complete set and drifts when it changes.
Set<String> _classifiedValues() {
  final source = <String>[
    File('lib/src/model/ast.dart').readAsStringSync(),
    File('lib/src/model/symbol_registry.dart').readAsStringSync(),
  ].join('\n');
  final result = <String>{};
  for (final set in RegExp(
    r'const _k\w+Symbols = <String>\{(.*?)\};',
    dotAll: true,
  ).allMatches(source)) {
    for (final literal in RegExp(
      r"(?:r)?'([^']*)'",
    ).allMatches(set.group(1)!)) {
      result.add(literal.group(1)!);
    }
  }
  return result;
}

/// The kind KaTeX itself assigns to [value], from its parse-node family.
///
/// This is the independent oracle: the decoder must not be used to check the
/// classifier, because the original bug made the decoder copy the classifier.
SymbolKind? _katexFamilyKind(String value) {
  try {
    final nodes = parseToNodes(value);
    if (nodes.length != 1) return null;
    final node = nodes.single;
    if (node is MathOrdParseNode || node is TextOrdParseNode) {
      final text = (node as SymbolParseNode).text;
      return RegExp(r'^[0-9]+$').hasMatch(text)
          ? SymbolKind.number
          : SymbolKind.variable;
    }
    if (node is AtomParseNode) {
      return switch (node.family) {
        SymbolGroup.bin || SymbolGroup.op => SymbolKind.operator,
        SymbolGroup.rel => SymbolKind.relation,
        SymbolGroup.open => SymbolKind.open,
        SymbolGroup.close => SymbolKind.close,
        SymbolGroup.punct ||
        SymbolGroup.inner ||
        SymbolGroup.spacing => SymbolKind.punctuation,
        SymbolGroup.mathord ||
        SymbolGroup.textord ||
        SymbolGroup.accent => SymbolKind.variable,
      };
    }
  } catch (_) {
    return null;
  }
  return null;
}

SymbolKind? _decodedKind(String value) {
  try {
    final children = LatexCodec.decode(value).root.children;
    if (children.length == 1 && children.single is SymbolNode) {
      return (children.single as SymbolNode).kind;
    }
  } on LatexDecodeException {
    return null;
  }
  return null;
}

void main() {
  group('classifier agrees with KaTeX', () {
    test('every classified symbol has the kind KaTeX gives it', () {
      final values = _classifiedValues();
      check(
        values.length,
        because: 'classifier values read from model source',
      ).isGreaterThan(50);
      final mismatches = <String>[];
      for (final value in values) {
        final katex = _katexFamilyKind(value);
        if (katex == null) continue;
        final typed = classifySymbolKind(value);
        if (typed != katex) {
          mismatches.add('$value: typed=$typed katex=$katex');
        }
        final decoded = _decodedKind(value);
        if (decoded != null && decoded != katex) {
          mismatches.add('$value: decoded=$decoded katex=$katex');
        }
      }
      check(
        mismatches,
        because: 'typed/decoded/KaTeX symbol-kind mismatches',
      ).isEmpty;
    });

    test('command catalogue symbol commits agree with their decoded kinds', () {
      final mismatches = <String>[];
      for (final entry in defaultCommandCatalogue.entries) {
        final node = entry.build(MathNodeFactory(SequentialIdGenerator()));
        if (node is! SymbolNode) continue;
        final decoded = _decodedKind(node.value);
        if (decoded == null || classifySymbolKind(node.value) != decoded) {
          mismatches.add(
            '\\${entry.name} (${node.value}): '
            'typed=${classifySymbolKind(node.value)} decoded=$decoded',
          );
        }
      }
      check(
        mismatches,
        because: 'catalogue entries whose kind differs after decode',
      ).isEmpty;
    });

    test('calculator identities cover the decimal point and slash', () {
      check(classifySymbolKind('.')).equals(SymbolKind.number);
      check(classifySymbolKind('/')).equals(SymbolKind.operator);
      for (final value in <String>['.', '/']) {
        final node =
            LatexCodec.decode(value).root.children.single as SymbolNode;
        check(node.kind, because: value).equals(classifySymbolKind(value));
      }
    });

    test('numbers stay digits-only on both paths', () {
      for (final value in <String>['1e3', '-5', 'NaN', 'Infinity']) {
        check(
          classifySymbolKind(value),
          because: 'typed $value',
        ).equals(SymbolKind.variable);
        for (final node in LatexCodec.decode(value).root.children) {
          if (node is! SymbolNode) continue;
          if (node.kind == SymbolKind.number) {
            check(
              RegExp(r'^[0-9]+$').hasMatch(node.value),
              because: 'decoded $value node ${node.value}',
            ).isTrue;
          }
          // Each atom decoded from the string must have the same kind as
          // typing that atom on its own.
          check(
            classifySymbolKind(node.value),
            because: 'typed vs decoded atom ${node.value} in $value',
          ).equals(node.kind);
        }
      }
    });
  });

  group('lowering keeps the base dimensions', () {
    // Dimensions measured from a direct KaTeX render (`renderToBox`) of each
    // source. `\nexists x` and `a/b` used to render smaller here because the
    // lowering's hand-written textord set omitted `\nexists` and `/`, so they
    // lowered to MathOrdNodes with the wrong font metrics. They now
    // match KaTeX; this test guards against regressing those dimensions.
    const expected = <String, (double, double, double)>{
      r'\forall x': (1.12709, 0.69444, 0.0),
      r'\exists x': (1.12709, 0.69444, 0.0),
      r'\nexists x': (1.12709, 0.68889, 0.0),
      r'a/b': (1.45776, 0.75, 0.25),
    };
    for (final entry in expected.entries) {
      test('lower(${entry.key}) keeps its base dimensions', () {
        final document = mathDocumentFromLatex(entry.key);
        final actual = renderNodesToBox(KatexLowering.lower(document));
        check(actual.width).isCloseTo(entry.value.$1, 1e-6);
        check(actual.height).isCloseTo(entry.value.$2, 1e-6);
        check(actual.depth).isCloseTo(entry.value.$3, 1e-6);
      });
    }
  });
}
