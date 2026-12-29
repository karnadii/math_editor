import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/model/fallback_ids.dart';
import 'package:test/test.dart';

void main() {
  group('SequentialIdGenerator', () {
    test('emits n1, n2, n3 by default', () {
      final ids = SequentialIdGenerator();
      check(ids).isA<IdGenerator>();
      check(ids.next()).equals('n1');
      check(ids.next()).equals('n2');
      check(ids.next()).equals('n3');
    });

    test('can start at an arbitrary index', () {
      final ids = SequentialIdGenerator(start: 5);
      check(ids.next()).equals('n5');
      check(ids.next()).equals('n6');
    });

    test('instances have independent counters', () {
      final first = SequentialIdGenerator();
      final second = SequentialIdGenerator();
      check(first.next()).equals('n1');
      check(second.next()).equals('n1');
      check(first.next()).equals('n2');
    });
  });

  group('MonotonicIdGenerator', () {
    test('each instance owns its counter', () {
      final first = MonotonicIdGenerator();
      final second = MonotonicIdGenerator(start: 100);
      check(first.next()).equals('n1');
      check(first.next()).equals('n2');
      check(second.next()).equals('n101');
    });

    test('stateless fallback is document-derived, not a global', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          SymbolNode(id: 'n9', value: 'x', kind: SymbolKind.variable),
        ]),
      );
      final first = fallbackIdGenerator(document).next();
      final second = fallbackIdGenerator(document).next();
      check(first).equals('auto_n10');
      check(second).equals('auto_n10');
      final empty = fallbackIdGenerator(const MathDocument()).next();
      check(empty).equals('auto_n1');
    });
  });
}
