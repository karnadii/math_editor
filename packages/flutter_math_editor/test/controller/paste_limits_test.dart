/// An oversized or over-nested paste is rejected before it can
/// touch the document, the selection or the undo history, and the reason
/// is recoverable from `lastPasteDiagnostic`.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

MathPosition _at(int offset) => MathPosition(offset: offset);

void main() {
  test('oversized pasteAt preserves document, selection and undo depth', () {
    final controller = MathEditingController(initialLatex: 'a+b');
    controller.selection = MathSelection(base: _at(0), extent: _at(1));
    var changes = 0;
    controller.addListener(() => changes++);

    controller.pasteAt(
      'x' * (MathPasteNormalizer.maxPasteLength + 1),
      at: MathSelection.collapsed(_at(3)),
    );

    check(controller.latex).equals('a+b');
    // The requested `at` selection is not applied on a rejected paste.
    check(controller.selection.base).equals(_at(0));
    check(controller.selection.extent).equals(_at(1));
    check(controller.undoDepth).equals(0);
    check(changes).equals(0);
    final diagnostic = controller.lastPasteDiagnostic;
    check(diagnostic == null).isFalse;
    check(diagnostic!.kind).equals(InputLimitKind.tooLong);
    check(diagnostic.limit).equals(MathPasteNormalizer.maxPasteLength);
    check(diagnostic.message).contains('too large');
  });

  test('deeply nested paste is rejected with a diagnostic', () {
    final controller = MathEditingController(initialLatex: 'a+b');
    final depth = MathPasteNormalizer.maxPasteNestingDepth + 1;
    controller.paste('${'(' * depth}x${')' * depth}');

    check(controller.latex).equals('a+b');
    check(controller.undoDepth).equals(0);
    final diagnostic = controller.lastPasteDiagnostic;
    check(diagnostic == null).isFalse;
    check(diagnostic!.kind).equals(InputLimitKind.tooDeep);
    check(diagnostic.limit).equals(MathPasteNormalizer.maxPasteNestingDepth);
    check(diagnostic.actual).equals(depth);
  });

  test('an accepted paste clears the previous rejection diagnostic', () {
    final controller = MathEditingController(initialLatex: 'a+b');
    controller.selection = MathSelection(base: _at(0), extent: _at(1));
    controller.paste('x' * (MathPasteNormalizer.maxPasteLength + 1));
    check(controller.lastPasteDiagnostic == null).isFalse;

    controller.paste('c');
    check(controller.lastPasteDiagnostic == null).isTrue;
    check(controller.latex).equals('c+b');
  });

  test('a legitimate large flat paste is accepted', () {
    final controller = MathEditingController();
    controller.paste('x+' * 1000);

    check(controller.lastPasteDiagnostic == null).isTrue;
    check(controller.latex.length).equals(2000);
    check(controller.undoDepth).equals(1);
  });
}
