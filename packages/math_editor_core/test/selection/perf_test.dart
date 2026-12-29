import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/traversal.dart';
import 'package:test/test.dart';

MathDocument _document(int atoms) => MathDocument(
  root: MathSlot(<MathNode>[
    for (var i = 0; i < atoms; i++)
      SymbolNode(id: 'n$i', value: 'a', kind: SymbolKind.variable),
  ]),
);

/// Runs [steps] Right steps, restarting from the first caret every 100 steps.
int _stepMicros(MathDocument document, int steps) {
  final stopwatch = Stopwatch()..start();
  var position = MathPosition(offset: 0);
  for (var i = 0; i < steps; i++) {
    if (i % 100 == 0) position = MathPosition(offset: 0);
    position = moveRight(document, position);
  }
  stopwatch.stop();
  return stopwatch.elapsedMicroseconds;
}

void main() {
  test('Right-arrow steps are fast and size-independent', () {
    final small = _document(200);
    final large = _document(2000);

    // Warm up both sizes so the measured passes are JIT-comparable.
    _stepMicros(small, 200);
    _stepMicros(large, 200);

    final smallMicros = _stepMicros(small, 2000);
    final largeMicros = _stepMicros(large, 2000);

    check(
      largeMicros,
      because: '2000 steps over 2000 atoms took $largeMicros us',
    ).isLessThan(100_000);
    final baseline = smallMicros < 1 ? 1 : smallMicros;
    final ratio = largeMicros / baseline;
    check(
      ratio,
      because:
          '200 atoms: ${smallMicros}us, 2000 atoms: ${largeMicros}us '
          '(ratio $ratio)',
    ).isLessThan(3);
  });
}
