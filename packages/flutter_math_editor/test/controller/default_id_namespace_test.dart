/// Default id namespaces are derived per controller,
/// never from a process-wide counter, and explicit namespaces cannot collide.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';

Set<String> _ids(MathEditingController controller) =>
    controller.document.root.children.map((node) => node.id).toSet();

void main() {
  test('two default controllers with the same document never share ids', () {
    const latex = r'x+1+\frac{a}{b}';
    final first = MathEditingController(initialLatex: latex);
    final second = MathEditingController(initialLatex: latex);
    check(_ids(first), because: 'first controller ids').isNotEmpty;
    check(_ids(second), because: 'second controller ids').isNotEmpty;
    check(_ids(first).intersection(_ids(second))).isEmpty;
  });

  test("an explicit idNamespace: 'c2' cannot collide with a default", () {
    final explicit = MathEditingController(
      initialLatex: 'x',
      idNamespace: 'c2',
    );
    check(_ids(explicit).single).equals('c2_n1');
    for (var i = 0; i < 12; i++) {
      final defaultController = MathEditingController(initialLatex: 'x');
      check(
        _ids(explicit).intersection(_ids(defaultController)),
        because: 'default controller $i',
      ).isEmpty;
    }
  });

  test('explicit namespaces using the reserved prefix are escaped', () {
    final explicit = MathEditingController(
      initialLatex: 'x',
      idNamespace: '@default:1',
    );
    check(_ids(explicit).single).equals('@user:@default:1_n1');
    for (var i = 0; i < 8; i++) {
      final defaultController = MathEditingController(initialLatex: 'x');
      check(_ids(explicit).intersection(_ids(defaultController))).isEmpty;
    }
  });

  test('merging two controllers documents keeps every id unique', () {
    final first = MathEditingController(initialLatex: r'x+1');
    final second = MathEditingController(initialLatex: r'x+1');
    first.insertSymbol('y');
    second.insertSymbol('z');
    final merged = <String>[
      ...first.document.root.children.map((node) => node.id),
      ...second.document.root.children.map((node) => node.id),
    ];
    check(merged, because: 'merge of two controller documents').isNotEmpty;
    check(merged.toSet().length).equals(merged.length);
  });

  test('the same controller keeps its namespace across edits', () {
    final controller = MathEditingController(
      initialLatex: 'x',
      idNamespace: 'stable',
    );
    controller.insertSymbol('y');
    controller.insertFraction();
    for (final node in controller.document.root.children) {
      check(
        node.id,
        because: 'node id keeps the explicit namespace',
      ).startsWith('stable_');
    }
  });
}
