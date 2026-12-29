/// Files that a host saved with an earlier release must still open.
library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// `saved_formulas.tsv` holds one saved formula to a line: the LaTeX, a tab,
/// and its JSON export (`-` when it has none).
///
/// Only ever add lines. A line that has to change means that formulas which
/// people already saved would change too.
///
/// The JSON is not compared with a fresh export of the LaTeX on purpose: a
/// release may understand a formula better than the one that saved it.
void main() {
  final rows = <List<String>>[
    for (final line in File(
      'test/compatibility/saved_formulas.tsv',
    ).readAsLinesSync())
      line.split('\t'),
  ];

  test('saved LaTeX opens and is written back unchanged', () {
    check(rows.length).isGreaterOrEqual(89);
    for (final [latex, _] in rows) {
      check(LatexCodec.decode(latex).toLatex(), because: latex).equals(latex);
    }
  });

  test('a saved JSON export loads and is written back unchanged', () {
    for (final [latex, json] in rows) {
      if (json == '-') continue;
      final node = MathExportJson.fromJson(jsonDecode(json));
      check(
        jsonEncode(MathExportJson.toJson(node)),
        because: latex,
      ).equals(json);
    }
  });
}
