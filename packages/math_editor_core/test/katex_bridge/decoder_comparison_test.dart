import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import 'codec_corpus.dart';

({bool structured, bool stable, bool dims, bool threw}) _flags(String source) {
  try {
    final document = LatexCodec.decode(source);
    final children = document.root.children;
    final structured =
        children.length > 1 ||
        (children.isNotEmpty && children.first is! RawLatexNode);
    final encoded = LatexCodec.encode(document);
    final stable = LatexCodec.encode(LatexCodec.decode(encoded)) == encoded;
    final lowered = renderNodesToBox(KatexLowering.lower(document));
    final direct = renderToBox(source);
    final dims =
        (lowered.width - direct.width).abs() < 1e-6 &&
        (lowered.height - direct.height).abs() < 1e-6 &&
        (lowered.depth - direct.depth).abs() < 1e-6;
    return (structured: structured, stable: stable, dims: dims, threw: false);
  } catch (_) {
    return (structured: false, stable: false, dims: false, threw: true);
  }
}

bool _correct(({bool structured, bool stable, bool dims, bool threw}) flags) =>
    flags.structured && flags.stable && flags.dims && !flags.threw;

void main() {
  test('every input recorded as correct stays correct', () {
    final corpus = comparisonCorpus();
    final fixture = File('test/fixtures/decoder_comparison.txt');
    check(fixture.existsSync(), because: 'fixture exists').isTrue;
    final rows = fixture
        .readAsLinesSync()
        .map((line) => line.split('|'))
        .where((parts) => parts.length == 7 && parts.first == 'FIX')
        .toList();
    check(rows.length, because: 'one row per input').equals(corpus.length);

    var recordedCorrect = 0;
    final degradations = <String>[];
    for (var i = 0; i < rows.length; i++) {
      final parts = rows[i];
      check(int.parse(parts[1]), because: 'row order').equals(i);
      final source = utf8.decode(base64.decode(parts[2]));
      check(source, because: 'fixture source matches corpus').equals(corpus[i]);
      final recorded = (
        structured: parts[3] == 'true',
        stable: parts[4] == 'true',
        dims: parts[5] == 'true',
        threw: parts[6] == 'true',
      );
      if (!_correct(recorded)) continue;
      recordedCorrect++;
      final current = _flags(source);
      if (!_correct(current)) {
        degradations.add('$source (recorded: $recorded, current: $current)');
      }
    }
    check(
      degradations,
      because: 'recorded as correct, but not any more',
    ).isEmpty;
    check(
      recordedCorrect,
      because: 'the fixture has correct inputs',
    ).isGreaterThan(500);
  });
}
