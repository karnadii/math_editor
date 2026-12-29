/// The shipped keyboard presets are deeply immutable.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

Iterable<MathKeyConfig> _keys(MathKeyboardLayout layout) =>
    layout.tabs.expand((tab) => tab.rows.expand((row) => row));

void main() {
  group('preset layouts are deeply immutable', () {
    test('layout tab lists reject mutation', () {
      for (final layout in <MathKeyboardLayout>[
        MathKeyboardLayout.standard,
        MathKeyboardLayout.basic,
      ]) {
        check(() => layout.tabs.clear()).throws<UnsupportedError>();
        check(() => layout.tabs.add(MathKeyboardLayout.standard.tabs.first))
            .throws<UnsupportedError>();
      }
    });

    test('tab rows and row contents reject mutation', () {
      final tab = MathKeyboardLayout.standard.tabs.first;
      check(() => tab.rows.clear()).throws<UnsupportedError>();
      check(() => tab.rows.add(const <MathKeyConfig>[]))
          .throws<UnsupportedError>();
      check(() => tab.rows.first.clear()).throws<UnsupportedError>();
      check(() => tab.rows.first.add(tab.rows.first.first))
          .throws<UnsupportedError>();
    });

    test('alternate lists reject mutation', () {
      final key = _keys(MathKeyboardLayout.standard)
          .firstWhere((key) => key.alternates.isNotEmpty);
      check(() => key.alternates.clear()).throws<UnsupportedError>();
      check(() => key.alternates.add(key)).throws<UnsupportedError>();
    });

    test('basic has the keys of the standard number tab', () {
      List<String?> ids(MathKeyboardLayout layout) => <String?>[
        for (final row in layout.tabs.first.rows.take(3))
          for (final key in row) key.id,
      ];
      check(ids(MathKeyboardLayout.basic))
          .deepEquals(ids(MathKeyboardLayout.standard));
    });
  });
}
