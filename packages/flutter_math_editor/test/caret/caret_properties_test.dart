/// Seeded invariant property tests for caret geometry.
///
/// * every caret has a real rect (never the x=0 fallback for a non-empty
///    document);
/// * within a slot the height is constant and x never decreases with offset;
/// * tapping a caret rect's centre lands on that caret;
/// * after each key the caret rect lies inside the visible viewport.
///
/// Documents are built from typed keystrokes at several text scales, including
/// 2x. Every failure prints its seed and keystroke sequence.
library;

import 'dart:math';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

import 'caret_test_helpers.dart';

const List<double> _scales = <double>[1.0, 1.25, 1.5, 2.0];
const int _seedsPerScale = 30;
const String _alphabet = '12xy+-=/^().';

String _sequence(int seed) {
  final rnd = Random(seed);
  return List<String>.generate(
    14,
    (_) => _alphabet[rnd.nextInt(_alphabet.length)],
  ).join();
}

String _pathKey(List<SlotSegment> path) =>
    path.map((s) => '${s.nodeId}:${s.slotIndex}').join('|');

void main() {
  group('geometry invariants', () {
    testWidgets('seeded documents at several text scales', (tester) async {
      final failures = <String>[];

      for (final scale in _scales) {
        for (var seed = 0; seed < _seedsPerScale; seed++) {
          final seq = _sequence(seed);
          final (c, box) = await pumpCaretField(
            tester,
            width: 900,
            fontSize: 22 * scale,
          );
          await pressKeys(tester, seq);

          final carets = enumerateCarets(c.document);
          final rootRect = box.hitMap.rootCaretRect;

          // Every caret has a real rect.
          for (final position in carets) {
            final rect = box.hitMap.caretRect(position);
            if (rect == rootRect || rect.height <= 0) {
              failures.add(
                'scale=$scale seed=$seed seq=$seq ${c.latex} '
                '$position rect=$rect root=$rootRect',
              );
              break;
            }
          }

          // Constant height and monotonic x within each slot.
          final bySlot = <String, List<MathPosition>>{};
          for (final position in carets) {
            bySlot
                .putIfAbsent(_pathKey(position.slotPath), () => [])
                .add(position);
          }
          for (final entry in bySlot.entries) {
            final positions = entry.value..sort((a, b) => a.offset - b.offset);
            final height = box.hitMap.caretRect(positions.first).height;
            var lastX = double.negativeInfinity;
            for (final position in positions) {
              final rect = box.hitMap.caretRect(position);
              if ((rect.height - height).abs() > 1e-6 ||
                  rect.left + 1e-6 < lastX) {
                failures.add(
                  'scale=$scale seed=$seed seq=$seq ${c.latex} '
                  'slot=${entry.key} $position rect=$rect '
                  'height=$height lastX=$lastX',
                );
                break;
              }
              lastX = rect.left;
            }
          }

          // A tap at each caret rect's centre lands on a caret at that
          // centre. Empty intermediate slots of nested scripts can share one
          // geometric point; Right/Left distinguishes them, a tap cannot.
          final atCenter = <Offset, List<MathPosition>>{};
          for (final position in carets) {
            final center = box.hitMap.caretRect(position).center;
            atCenter.putIfAbsent(center, () => <MathPosition>[]).add(position);
          }
          for (final position in carets) {
            final center = box.hitMap.caretRect(position).center;
            final tapped = box.hitMap.resolveTap(center);
            if (!atCenter[center]!.contains(tapped)) {
              failures.add(
                'scale=$scale seed=$seed seq=$seq ${c.latex} '
                '$position centre=$center tapped=$tapped '
                'coincident=${atCenter[center]}',
              );
              break;
            }
          }
        }
      }
      check(failures, because: failures.take(20).join('\n')).isEmpty;
    });

    testWidgets('the only caret of an empty document sits at x=0', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(tester);
      final rect = box.hitMap.caretRect(MathPosition(offset: 0));
      check(rect.left, because: 'latex=${c.latex}').equals(0.0);
      check(rect.height, because: 'latex=${c.latex}').isGreaterThan(0);
    });
  });

  group('auto-scroll invariant', () {
    testWidgets('caret stays inside the viewport after every key', (
      tester,
    ) async {
      final failures = <String>[];

      for (final scale in _scales) {
        for (var seed = 0; seed < _seedsPerScale; seed++) {
          final seq = _sequence(seed);
          final (c, box) = await pumpCaretField(
            tester,
            width: 170,
            fontSize: 22 * scale,
          );
          final scroll = tester
              .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
              .controller!
              .position;
          for (var k = 0; k < seq.length; k++) {
            await pressKeys(tester, seq[k]);
            await tester.pump();
            final rect = box.hitMap.caretRect(c.selection.extent);
            final left = scroll.pixels;
            final right = left + scroll.viewportDimension;
            // The caret is painted at rect.left (a zero-width stroke centred
            // there); a tagged placeholder rect can be many pixels wide, so
            // its right edge is not the visibility criterion.
            if (rect.left < left - 1 || rect.left > right + 1) {
              failures.add(
                'scale=$scale seed=$seed seq=$seq key${k + 1}=${seq[k]} '
                '${c.latex} caret=$left..$right rect=$rect',
              );
              break;
            }
          }
        }
      }
      check(failures, because: failures.take(20).join('\n')).isEmpty;
    });
  });
}
