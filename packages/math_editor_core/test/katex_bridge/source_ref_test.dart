import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show SourceRef;
import 'package:test/test.dart';

void main() {
  group('SourceRef.format', () {
    test('atom formats as <nodeId>', () {
      check(SourceRef.atom('n12').format()).equals('n12');
      check(SourceRef.atom('n1').format()).equals('n1');
    });

    test('slot formats as <nodeId>/<slotIndex>', () {
      check(SourceRef.slot('n12', 0).format()).equals('n12/0');
      check(SourceRef.slot('n12', 3).format()).equals('n12/3');
    });

    test('root formats as root', () {
      check(SourceRef.root.format()).equals('root');
    });
  });

  group('SourceRef fields', () {
    test('atom exposes nodeId with no slot and not root', () {
      final ref = SourceRef.atom('n7');
      check(ref.nodeId).equals('n7');
      check(ref.slotIndex).isNull;
      check(ref.isRoot).isFalse;
    });

    test('slot exposes nodeId and slotIndex and is not root', () {
      final ref = SourceRef.slot('n7', 2);
      check(ref.nodeId).equals('n7');
      check(ref.slotIndex).equals(2);
      check(ref.isRoot).isFalse;
    });

    test('root exposes root identity', () {
      check(SourceRef.root.nodeId).isEmpty;
      check(SourceRef.root.slotIndex).isNull;
      check(SourceRef.root.isRoot).isTrue;
    });
  });

  group('SourceRef.parse', () {
    test('round-trips an atom', () {
      final original = SourceRef.atom('n42');
      final parsed = SourceRef.parse(original.format());
      check(parsed).equals(original);
      check(parsed.nodeId).equals('n42');
      check(parsed.slotIndex).isNull;
      check(parsed.isRoot).isFalse;
    });

    test('round-trips a slot', () {
      final original = SourceRef.slot('n42', 1);
      final parsed = SourceRef.parse(original.format());
      check(parsed).equals(original);
      check(parsed.nodeId).equals('n42');
      check(parsed.slotIndex).equals(1);
    });

    test('round-trips the root', () {
      final parsed = SourceRef.parse('root');
      check(parsed).equals(SourceRef.root);
      check(parsed.isRoot).isTrue;
    });

    test('accepts a numeric nodeId', () {
      check(SourceRef.parse('123').format()).equals('123');
      check(SourceRef.parse('123/0').slotIndex).equals(0);
    });

    for (final malformed in <String>[
      '',
      '/',
      'n1/',
      '/0',
      'n1/0/1',
      'n1/x',
      'n1/-1',
      'n1/1.5',
      'n1/ 2',
      'n1 /2',
      'root/0',
    ]) {
      test('throws FormatException for malformed input: "$malformed"', () {
        check(() => SourceRef.parse(malformed)).throws<FormatException>();
      });
    }
  });

  group('SourceRef equality', () {
    test('equal atoms are equal with equal hashCode', () {
      final a = SourceRef.atom('n1');
      final b = SourceRef.atom('n1');
      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
    });

    test('different kinds are not equal', () {
      check(SourceRef.atom('n1')).not(.it()..equals(SourceRef.slot('n1', 0)));
      check(SourceRef.atom('n2')).not(.it()..equals(SourceRef.root));
      check(
        SourceRef.slot('n1', 0),
      ).not(.it()..equals(SourceRef.slot('n1', 1)));
    });

    test('constructor validation rejects empty ids and negative slots', () {
      check(() => SourceRef.atom('')).throws<ArgumentError>();
      check(() => SourceRef.atom('a/b')).throws<ArgumentError>();
      // "root" is reserved for the root sentinel.
      check(() => SourceRef.atom('root')).throws<ArgumentError>();
      check(() => SourceRef.slot('root', 0)).throws<ArgumentError>();
      check(() => SourceRef.slot('', 0)).throws<ArgumentError>();
      check(() => SourceRef.slot('n1', -1)).throws<ArgumentError>();
    });

    test('toString includes the formatted reference', () {
      check(SourceRef.slot('n1', 2).toString()).contains('n1/2');
    });
  });
}
