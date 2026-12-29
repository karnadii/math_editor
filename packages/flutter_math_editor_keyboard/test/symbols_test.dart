/// The calculator-first `123` keys, bracket alternates and the moved
/// keys' reachability.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathDocumentLatexX, RawLatexNode, mathDocumentFromLatex;

MathKeyboardTab _tab(String id) =>
    redesignedStandardLayout.tabs.singleWhere((tab) => tab.id == id);

MathKeyConfig _key(String tabId, String keyId) =>
    _tab(tabId).rows.expand((row) => row).singleWhere((key) => key.id == keyId);

MathKeyConfig _anyKey(String keyId) {
  MathKeyConfig? found;
  void visit(MathKeyConfig key) {
    if (found != null) return;
    if (key.id == keyId) {
      found = key;
      return;
    }
    for (final alternate in key.alternates) {
      visit(alternate);
    }
  }

  for (final tab in redesignedStandardLayout.tabs) {
    for (final key in tab.rows.expand((row) => row)) {
      visit(key);
    }
  }
  final key = found;
  if (key == null) throw StateError('Missing key $keyId');
  return key;
}

bool _hasId(String tabId, String keyId) =>
    _tab(tabId).rows.expand((row) => row).any((key) => key.id == keyId);

/// Runs the standalone controller side of [key], as the dispatcher does.
void _runStandalone(MathKeyConfig key, MathEditingController controller) {
  switch (key.action) {
    case MathKeyCharacterAction(:final character, :final onController):
      (onController ?? (c) => c.insertSymbol(character))(controller);
    case MathKeyFieldAction(:final onController):
      onController(controller);
    case MathKeyControllerAction(:final onTap):
      onTap(controller);
    case _:
      break;
  }
}

void main() {
  group('123 layout', () {
    test('brackets offer their own open/close alternates', () {
      check(_key('123', 'lparen').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['lbracket', 'lbrace']);
      check(_key('123', 'rparen').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['rbracket', 'rbrace']);
    });

    test('the 123 grid is calculator-first (Amendment 1)', () {
      final rows = _tab('123').rows;
      List<String> ids(List<MathKeyConfig> row) => row
          .where((key) => key.behavior != MathKeyBehavior.gap)
          .map((key) => key.id)
          .whereType<String>()
          .toList();

      check(ids(rows[0])).deepEquals(<String>[
        'lparen',
        'rparen',
        'digit-7',
        'digit-8',
        'digit-9',
        'divide',
        'fraction',
        'sqrt',
        'pi',
      ]);
      check(ids(rows[1])).deepEquals(<String>[
        'x',
        'y',
        'digit-4',
        'digit-5',
        'digit-6',
        'times',
        'square',
        'power',
        'abs',
      ]);
      check(ids(rows[2])).deepEquals(<String>[
        'comma',
        'equals',
        'digit-1',
        'digit-2',
        'digit-3',
        'minus',
        'up',
        'down',
        'backspace',
      ]);
      check(ids(rows[3])).deepEquals(<String>[
        'page-abc',
        'page-fx',
        'text',
        'digit-0',
        'dot',
        'plus',
        'left',
        'right',
        'enter',
      ]);
    });

    test('the arrow sits immediately after lim on f(x)', () {
      final row = _tab('fx').rows[1];
      final ids = row.map((key) => key.id).toList();
      final limit = ids.indexOf('limit');
      check(limit, because: 'fx row two has lim').isGreaterOrEqual(0);
      check(ids[limit + 1], because: 'arrow beside lim').equals('to');
    });

    test('pi, sqrt, comparisons, times and power carry the new alternates', () {
      check(_key('123', 'pi').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['infinity', 'degree']);
      check(_key('123', 'sqrt').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['nth-root']);
      check(_key('123', 'equals').alternates.map((key) => key.id).toList())
          .deepEquals(<String>[
            'lt',
            'gt',
            'le-alt',
            'ge-alt',
            'ne-alt',
            'approx-alt',
          ]);
      check(_key('123', 'plus').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['pm']);
      check(_key('123', 'times').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['cdot-alt']);
      check(_key('123', 'power').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['subscript']);
    });

    test('calculator keys are visible and the moved keys left 123', () {
      for (final id in <String>[
        'x',
        'y',
        'square',
        'abs',
        'comma',
        'equals',
        'times',
      ]) {
        check(_hasId('123', id), because: id).isTrue;
      }
      for (final id in <String>[
        'tab',
        'command',
        'integral',
        'sum',
        'product',
        'subscript',
        'd-dx',
      ]) {
        check(_hasId('123', id), because: '$id on 123').isFalse;
      }
    });

    test('moved keys stay reachable on another tab', () {
      for (final id in <String>[
        'tab',
        'command',
        'integral',
        'sum',
        'product',
      ]) {
        check(
          () => _anyKey(id),
          because: '$id is still reachable',
        ).returnsNormally();
      }
      // Restored the derivative as the integral key's long-press alternate.
      check(
        _anyKey('d-dx').id,
        because: 'derivative is reachable',
      ).equals('d-dx');
      check(_key('fx', 'integral').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['d-dx']);
    });

    test('cases offers aligned; the f(x) slot is the rounding key', () {
      check(_key('fx', 'cases').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['aligned']);
      check(_hasId('fx', 'aligned')).isFalse;
      check(_anyKey('aligned').id).equals('aligned');
      check(_key('fx', 'floor').alternates.map((key) => key.id).toList())
          .deepEquals(<String>['ceil', 'round', 'mod']);
    });
  });

  group('new keys', () {
    final ids = <String>[
      'lparen',
      'rparen',
      'lbracket',
      'rbracket',
      'lbrace',
      'rbrace',
      'pi',
      'infinity',
      'degree',
      'sqrt',
      'nth-root',
      'lt',
      'gt',
      'le-alt',
      'ne-alt',
      'ge-alt',
      'approx-alt',
      'times',
      'cdot-alt',
      'power',
      'subscript',
      'square',
      'abs',
      'pm',
      'comma',
      'x',
      'y',
      'to',
      'cases',
      'aligned',
    ];

    test('every new key has a semantic label and a round-trip', () {
      for (final id in ids) {
        final key = _anyKey(id);
        check(
          key.effectiveSemanticLabel,
          because: '$id semantic label',
        ).isNotEmpty;
        final controller = MathEditingController();
        if (id == 'square') controller.typeCharacter('x');
        _runStandalone(key, controller);
        final latex = controller.latex;
        check(latex, because: '$id inserts LaTeX').isNotEmpty;
        final decoded = mathDocumentFromLatex(latex);
        check(
          decoded.root.children.whereType<RawLatexNode>(),
          because: '$id -> $latex has no raw fallback',
        ).isEmpty;
        check(
          decoded.toLatex(),
          because: '$id -> $latex round-trips',
        ).equals(latex);
      }
    });

    test('square leaves the exponent and continues the expression', () {
      final controller = MathEditingController();
      controller.typeCharacter('x');
      _runStandalone(_anyKey('square'), controller);
      check(controller.latex).equals(r'x^2');
      controller.typeCharacter('+');
      check(controller.latex).equals(r'x^2+');
    });
  });
}
