import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show SequentialIdGenerator;

Set<String> _ids(MathEditingController controller) =>
    controller.document.root.children.map((node) => node.id).toSet();

void main() {
  test('two controllers with the same input have no id collisions', () {
    final first = MathEditingController(initialLatex: r'x+1+\frac{a}{b}');
    final second = MathEditingController(initialLatex: r'x+1+\frac{a}{b}');

    check(_ids(first).intersection(_ids(second))).isEmpty;
  });

  test('edits keep using the controller namespace', () {
    final controller = MathEditingController(
      initialLatex: 'x',
      idNamespace: 'my-field',
    );
    check(_ids(controller).single).equals('my-field_n1');
    controller.insertSymbol('y');
    check(controller.document.root.children.map((node) => node.id))
        .contains('my-field_n2');
  });

  test('an injected generator is still honoured', () {
    final controller = MathEditingController(
      initialLatex: 'x',
      ids: SequentialIdGenerator(start: 7),
    );
    check(_ids(controller).single).equals('n7');
  });
}
