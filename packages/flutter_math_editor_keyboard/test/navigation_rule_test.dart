import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';
import 'package:flutter_test/flutter_test.dart';

MathKeyboardTab _tab(String id) =>
    MathKeyboardLayout.standard.tabs.singleWhere((tab) => tab.id == id);

double _rowFlex(List<MathKeyConfig> row) =>
    row.fold(0, (sum, key) => sum + key.flex);

void main() {
  group('navigation rule', () {
    test('every tab ends with the same keys at the same place', () {
      for (final tab in MathKeyboardLayout.standard.tabs) {
        final bottom = tab.rows.last;
        final switches = <String?>[
          for (final key in bottom.where(
            (key) => key.behavior != MathKeyBehavior.gap,
          ))
            key.id,
        ].take(3);
        check(because: '${tab.id} switches', switches).deepEquals(<String>[
          tab.id == '123' ? 'page-abc' : 'page-123',
          tab.id == 'fx' ? 'page-abc' : 'page-fx',
          'text',
        ]);
        check(
          bottom[bottom.length - 3].id,
          because: '${tab.id} third from last',
        ).equals('left');
        check(
          bottom[bottom.length - 2].id,
          because: '${tab.id} second from last',
        ).equals('right');
        check(bottom.last.id, because: '${tab.id} last key').equals('enter');
        check(
          tab.rows[2].last.id,
          because: '${tab.id} row three ends with backspace',
        ).equals('backspace');
      }
    });

    test('the letters and the Greek letters swap at one place', () {
      for (final (id, key) in const <(String, String)>[
        ('abc', 'page-greek'),
        ('greek', 'page-abc'),
      ]) {
        check(_tab(id).rows[1].last.id, because: id).equals(key);
      }
    });

    test('up and down sit above left and right where the grid has them', () {
      for (final id in <String>['123', 'fx']) {
        final above = _tab(id).rows[2];
        check(above[above.length - 3].id, because: '$id up').equals('up');
        check(above[above.length - 2].id, because: '$id down').equals('down');
      }
    });

    test('no bottom-row flex total changed', () {
      const expected = <String, double>{
        '123': 9.6,
        'fx': 9.6,
        'abc': 10,
        'greek': 10,
      };
      for (final entry in expected.entries) {
        final actual = _rowFlex(_tab(entry.key).rows.last);
        check(
          (actual - entry.value).abs() < 1e-9,
          because: '${entry.key} bottom row flex $actual',
        ).isTrue;
      }
    });

    test('f(x) keeps partial, nabla and Tab', () {
      final fx = _tab('fx');
      final ids = fx.rows.expand((row) => row).map((key) => key.id).toSet();
      check(ids.contains('partial'), because: 'partial').isTrue;
      check(ids.contains('nabla'), because: 'nabla').isTrue;
      check(ids.contains('tab'), because: 'tab').isTrue;
    });
  });
}
