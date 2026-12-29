import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void main() {
  test('namespaced ids are deterministic and disjoint across namespaces', () {
    final first = NamespacedIdGenerator('c1');
    final second = NamespacedIdGenerator('c2');

    check(first.next()).equals('c1_n1');
    check(second.next()).equals('c2_n1');
    check(first.next()).equals('c1_n2');

    final replay = NamespacedIdGenerator('c1');
    check(replay.next()).equals('c1_n1');
  });
}
