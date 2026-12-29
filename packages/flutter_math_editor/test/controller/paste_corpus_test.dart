import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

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

void _expectStructuredPaste(String payload, {required String because}) {
  final controller = MathEditingController();
  controller.paste(payload);
  _expectNoRaw(controller.document, because: because);
  check(controller.latex, because: because).isNotEmpty;
}

void main() {
  final corpus = jsonDecode(
    File('test/fixtures/clipboard/corpus.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  test('Desmos fixture entries are LaTeX with no raw fallback', () {
    final entries =
        ((corpus['desmos'] as Map<String, dynamic>)['entries'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
    check(entries.length).equals(5);
    for (final entry in entries) {
      final plain = entry['plain'] as String;
      final document = MathPasteNormalizer.normalize(plain);
      check(document.source, because: plain).equals(MathPasteSource.latex);
      check(document.expressions.length, because: plain).equals(1);
      check(
        document.expressions.single.contains(r'\ '),
        because: plain,
      ).isFalse;
      _expectStructuredPaste(plain, because: plain);
    }
  });

  test('GeoGebra fixture rows strip labels and keep structure', () {
    final geogebra = corpus['geogebra'] as Map<String, dynamic>;

    final single = MathPasteNormalizer.normalize(
      geogebra['singlePlain'] as String,
    );
    check(single.source).equals(MathPasteSource.geogebraPlainText);
    check(single.expressions.single.contains('f:')).isFalse;
    check(single.expressions.single.contains(r'\sin')).isTrue;
    _expectStructuredPaste(
      geogebra['singlePlain'] as String,
      because: 'singlePlain',
    );

    final multi = MathPasteNormalizer.normalize(
      geogebra['multiPlain'] as String,
    );
    check(multi.source).equals(MathPasteSource.geogebraPlainText);
    check(multi.expressions.length).equals(2);
    for (final label in (geogebra['labels'] as List<dynamic>).cast<String>()) {
      check(multi.expressions.join().contains('$label:')).isFalse;
    }
    for (final expression in multi.expressions) {
      _expectStructuredPaste(expression, because: expression);
    }
  });

  test('plain calculator spellings paste like the normalizer reads them', () {
    // `sqrt(16)` and `x^12` must not be read as literal TeX (variables × 16, x¹ × 2).
    final sqrtController = MathEditingController();
    sqrtController.paste('sqrt(16)');
    _expectNoRaw(sqrtController.document, because: 'sqrt(16)');
    final radical = sqrtController.document.root.children.single as RadicalNode;
    check(
      radical.radicand.children
          .map((node) => (node as SymbolNode).value)
          .toList(),
    ).deepEquals(<String>['1', '6']);

    final rootController = MathEditingController();
    rootController.paste('√16');
    _expectNoRaw(rootController.document, because: '√16');
    check(rootController.document.root.children.single).isA<RadicalNode>();

    final powerController = MathEditingController();
    powerController.paste('x^12');
    _expectNoRaw(powerController.document, because: 'x^12');
    final script = powerController.document.root.children
        .whereType<ScriptNode>()
        .single;
    check(
      script.superscript!.children
          .map((node) => (node as SymbolNode).value)
          .toList(),
    ).deepEquals(<String>['1', '2']);

    // Through the controller entry point, not just normalize().
    final unicodeController = MathEditingController();
    unicodeController.paste('sin(π/2)');
    _expectNoRaw(unicodeController.document, because: 'sin(π/2)');
    check(
      unicodeController.document.root.children.whereType<FunctionNode>().length,
    ).equals(1);
  });

  test('GeoGebra internal syntax decodes through the importer', () {
    final geogebra = corpus['geogebra'] as Map<String, dynamic>;
    for (final raw
        in (geogebra['multiInternal'] as List<dynamic>).cast<String>()) {
      final normalized = MathPasteNormalizer.normalize(raw);
      check(normalized.expressions.length, because: raw).equals(1);
      _expectStructuredPaste(normalized.expressions.single, because: raw);
    }
  });
}
