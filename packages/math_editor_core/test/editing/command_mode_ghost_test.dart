/// Frequency ranking and ghost completion suffixes (core model).
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show fuzzyRank, ghostCompletionSuffix, rankCommandEntries;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

CommandEntry _entry(String name, {int frequency = 0}) => CommandEntry(
  name: name,
  frequency: frequency,
  build: (nodes) => nodes.symbol(name),
);

void main() {
  group('CommandEntry.frequency', () {
    test('defaults to zero and is carried on the entry', () {
      check(_entry('alpha').frequency).equals(0);
      check(_entry('alpha', frequency: 7).frequency).equals(7);
    });

    test('name-only equality is unchanged by frequency', () {
      check(
        _entry('alpha', frequency: 1) == _entry('alpha', frequency: 9),
      ).isTrue;
      check(
        _entry('alpha', frequency: 1).hashCode,
      ).equals(_entry('alpha', frequency: 9).hashCode);
    });
  });

  group('rankCommandEntries', () {
    final entries = <CommandEntry>[
      _entry('alpha', frequency: 1),
      _entry('alphabet', frequency: 50),
      _entry('alp', frequency: 10),
      _entry('beta', frequency: 100),
    ];

    test('frequency breaks ties inside one match category', () {
      // All three are prefix matches for "alp"; the most frequent wins
      // even though "alp" itself is the shortest (and exact) name.
      check(<String>[
        for (final e in rankCommandEntries('alp', entries)) e.name,
      ]).deepEquals(<String>['alphabet', 'alp', 'alpha']);
    });

    test('match category still outranks frequency', () {
      // "beta" contains "et" only as a substring and is the most frequent
      // entry overall, but a prefix match must still rank first.
      final ranked = rankCommandEntries('et', <CommandEntry>[
        _entry('eta', frequency: 0),
        _entry('beta', frequency: 100),
      ]);
      check(ranked.first.name).equals('eta');
    });

    test('empty query ranks by frequency, then stable catalogue order', () {
      check(<String>[
        for (final e in rankCommandEntries('', entries)) e.name,
      ]).deepEquals(<String>['beta', 'alphabet', 'alp', 'alpha']);
    });

    test('no matches yields an empty ranking', () {
      check(rankCommandEntries('zzz', entries)).isEmpty;
    });
  });

  group('fuzzyRank with frequencies', () {
    test('the optional frequency map breaks same-category ties', () {
      check(
        fuzzyRank(
          'alp',
          <String>['alpha', 'alphabet', 'alp'],
          frequencies: {'alphabet': 9},
        ),
      ).deepEquals(<String>['alphabet', 'alp', 'alpha']);
    });

    test('without frequencies the historic order is preserved', () {
      check(
        fuzzyRank('alp', <String>['alpha', 'alphabet', 'alp']),
      ).deepEquals(<String>['alp', 'alpha', 'alphabet']);
    });
  });

  group('ghostCompletionSuffix', () {
    final entries = <CommandEntry>[
      _entry('alpha', frequency: 1),
      _entry('alpine', frequency: 5),
      _entry('beta'),
    ];

    test('returns the remainder of the top prefix match', () {
      // Frequency makes "alpine" the top match for "alp".
      check(ghostCompletionSuffix('alp', entries)).equals('ine');
    });

    test('an exact query has no ghost', () {
      check(ghostCompletionSuffix('alpha', entries)).isNull;
    });

    test('an empty query has no ghost', () {
      check(ghostCompletionSuffix('', entries)).isNull;
    });

    test('a substring-only match has no ghost', () {
      check(ghostCompletionSuffix('pha', entries)).isNull;
    });

    test('no match has no ghost', () {
      check(ghostCompletionSuffix('zzz', entries)).isNull;
    });
  });
}
