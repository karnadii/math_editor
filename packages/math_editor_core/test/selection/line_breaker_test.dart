import 'package:checks/checks.dart';
import 'package:math_editor_core/src/selection/line_breaker.dart';
import 'package:test/test.dart';

List<({int start, int end})> _ranges(
  List<double> widths,
  double maxWidth, {
  List<bool>? breaks,
  List<int>? penalties,
  double epsilon = 1e-9,
}) => computeLineRanges(
  itemWidths: widths,
  canBreakAfter: breaks ?? List<bool>.filled(widths.length, true),
  penalties: penalties,
  maxWidth: maxWidth,
  epsilon: epsilon,
);

void main() {
  group('computeLineRanges', () {
    test('empty input has no lines', () {
      check(_ranges([], 10)).isEmpty;
    });

    test('greedy packing uses the last legal break', () {
      check(
        _ranges([2, 2, 2, 2], 6),
      ).deepEquals([(start: 0, end: 3), (start: 3, end: 4)]);
      check(_ranges([6, 6, 6], 10)).deepEquals([
        (start: 0, end: 1),
        (start: 1, end: 2),
        (start: 2, end: 3),
      ]);
    });

    test('an exact fit stays on one line', () {
      check(
        _ranges([3, 4, 5], 7),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
      check(_ranges([0.1, 0.2], 0.3)).deepEquals([(start: 0, end: 2)]);
    });

    test('epsilon absorbs measurement noise but not a larger overflow', () {
      check(
        _ranges([0.1, 0.2], 0.2999999995, epsilon: 1e-9),
      ).deepEquals([(start: 0, end: 2)]);
      check(
        _ranges([0.1, 0.2], 0.299999, epsilon: 1e-9),
      ).deepEquals([(start: 0, end: 1), (start: 1, end: 2)]);
    });

    test('breaks occur only at permitted item boundaries', () {
      check(
        _ranges([4, 4, 4], 8, breaks: [false, true, true]),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('no-break input overflows as one intact range', () {
      check(
        _ranges([2, 2, 2], 5, breaks: [false, false, false]),
      ).deepEquals([(start: 0, end: 3)]);
    });

    test('an overwide first item overflows intact', () {
      check(
        _ranges([12, 4, 4], 10),
      ).deepEquals([(start: 0, end: 1), (start: 1, end: 3)]);
    });

    test('a no-break overwide first item keeps its unbreakable run', () {
      check(
        _ranges([12, 4], 10, breaks: [false, false]),
      ).deepEquals([(start: 0, end: 2)]);
    });

    test('an overwide first item waits for the next legal break', () {
      check(
        _ranges([12, 4, 4], 10, breaks: [false, true, true]),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('an unbreakable overwide run stays together', () {
      check(
        _ranges([3, 12, 4], 10, breaks: [false, true, true]),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('leading zero-width items never create an empty line', () {
      check(
        _ranges([0, 12, 4], 10),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('trailing zero-width items never create an empty line', () {
      check(_ranges([12, 0], 10)).deepEquals([(start: 0, end: 2)]);
      check(
        _ranges([4, 0, 7], 10, breaks: [true, false, true]),
      ).deepEquals([(start: 0, end: 1), (start: 1, end: 3)]);
    });

    test('all-zero nonempty input is one range, not empty lines', () {
      check(
        _ranges([0, 0, 0], 0, breaks: [false, false, false]),
      ).deepEquals([(start: 0, end: 3)]);
    });

    test('zero max width still isolates breakable positive items', () {
      check(
        _ranges([0, 2, 0, 3], 0),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 4)]);
    });

    test('results are deterministic', () {
      final first = _ranges([1, 2, 3, 4, 5], 7);
      final second = _ranges([1, 2, 3, 4, 5], 7);
      check(first).deepEquals(second);
    });
  });

  group('computeLineRanges penalties', () {
    test('absent or all-equal penalties keep the uniform greedy ranges', () {
      const widths = <double>[2, 2, 2, 2];
      final expected = _ranges(widths, 6);
      check(_ranges(widths, 6, penalties: [0, 0, 0, 0])).deepEquals(expected);
      check(_ranges(widths, 6, penalties: [7, 7, 7, 7])).deepEquals(expected);
    });

    test('the lowest-penalty opportunity in the line wins', () {
      // Both boundaries fit within 6; the earlier one is preferred.
      check(
        _ranges([3, 3, 3], 6, penalties: [0, 5, 0]),
      ).deepEquals([(start: 0, end: 1), (start: 1, end: 3)]);
    });

    test('equal penalties use the latest opportunity', () {
      check(
        _ranges([3, 3, 3], 6, penalties: [2, 2, 2]),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('a zero-width better opportunity is skipped for a visible one', () {
      // Breaking after item 0 would create an empty line: item 0 has width 0.
      check(
        _ranges([0, 5, 5], 5, penalties: [0, 5, 5]),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('a zero-width only opportunity stays attached to the next item', () {
      check(
        _ranges([0, 12, 4], 10, penalties: [0, 5, 5]),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('penalties only apply to permitted break boundaries', () {
      check(
        _ranges(
          [3, 3, 3],
          6,
          breaks: [false, true, true],
          penalties: [0, 5, 5],
        ),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('a last-resort break keeps an overwide run wrappable', () {
      // No opportunity fits before item 1, and item 0 is unbreakable: the
      // overwide run ends at the first later opportunity so item 2 still wraps.
      check(
        _ranges(
          [12, 4, 4],
          10,
          breaks: [false, true, true],
          penalties: [5, 5, 5],
        ),
      ).deepEquals([(start: 0, end: 2), (start: 2, end: 3)]);
    });

    test('penalties never leave an item out or reorder ranges', () {
      final ranges = _ranges(
        [4, 1, 5, 2, 3, 6, 1],
        8,
        penalties: [3, 0, 2, 1, 0, 3, 2],
      );
      check(ranges.first.start).equals(0);
      check(ranges.last.end).equals(7);
      for (var i = 1; i < ranges.length; i++) {
        check(ranges[i].start).equals(ranges[i - 1].end);
      }
    });
  });

  group('computeLineRanges validation', () {
    test('width and break lists must have equal lengths', () {
      check(
        () => computeLineRanges(
          itemWidths: [1, 2],
          canBreakAfter: [true],
          maxWidth: 10,
        ),
      ).throws<ArgumentError>();
    });

    test('max width and epsilon must be finite and non-negative', () {
      for (final value in <double>[-1, double.nan, double.infinity]) {
        check(() => _ranges([1], value)).throws<ArgumentError>();
        check(() => _ranges([1], 10, epsilon: value)).throws<ArgumentError>();
      }
    });

    test('item widths must be finite and non-negative', () {
      for (final value in <double>[-1, double.nan, double.infinity]) {
        check(() => _ranges([value], 10)).throws<ArgumentError>();
      }
    });

    test('penalties must match the item count when supplied', () {
      check(
        () => computeLineRanges(
          itemWidths: [1, 2],
          canBreakAfter: [true, true],
          penalties: [0],
          maxWidth: 10,
        ),
      ).throws<ArgumentError>();
    });
  });
}
