/// The 3.0 `MathKeyConfig` / face / action model and its invariants.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons;

MathKeyAction _noopAction() => MathKeyControllerAction((_) {});

MathKeyConfig _plain({
  MathKeyFace face = const LatexFace('x'),
  String? semantic,
  double flex = 1.0,
  String? caption,
}) => MathKeyConfig(
  face: face,
  action: _noopAction(),
  semanticLabel: semantic,
  flex: flex,
  caption: caption,
);

void main() {
  group('MathKeyConfig 3.0 model', () {
    test('optional members default to neutral values', () {
      final key = _plain();
      check(key.id).isNull;
      check(key.caption).isNull;
      check(key.hint).isNull;
      check(key.role).equals(MathKeyRole.neutral);
      check(key.flex).equals(1.0);
      check(key.shifted).isNull;
      check(key.alternates).isEmpty;
      check(key.tooltip).isNull;
      check(key.showPressPopup).isNull;
      check(key.behavior).equals(MathKeyBehavior.input);
      check(key.face).equals(const LatexFace('x'));
      check(key.action).isA<MathKeyControllerAction>();
    });

    test('an icon key requires a spoken label', () {
      // An icon has no text to announce, so the label cannot be derived.
      for (final label in <String?>[null, '']) {
        check(
          () => MathKeyConfig(
            face: const IconFace(Icons.star),
            action: _noopAction(),
            semanticLabel: label,
          ),
        ).throws<AssertionError>();
      }
    });

    test('input and tab keys require an action', () {
      check(() => MathKeyConfig(face: const TextFace('x')))
          .throws<AssertionError>();
      check(
        () => MathKeyConfig(
          face: const TextFace('x'),
          behavior: MathKeyBehavior.tab,
        ),
      ).throws<AssertionError>();
      check(
        MathKeyConfig(
          face: const TextFace('x'),
          action: _noopAction(),
          behavior: MathKeyBehavior.tab,
        ).behavior,
      ).equals(MathKeyBehavior.tab);
    });

    test('non-input behaviors reject an action', () {
      for (final behavior in <MathKeyBehavior>[
        MathKeyBehavior.shift,
        MathKeyBehavior.backspace,
        MathKeyBehavior.enter,
        MathKeyBehavior.gap,
        MathKeyBehavior.moveLeft,
        MathKeyBehavior.moveRight,
        MathKeyBehavior.moveUp,
        MathKeyBehavior.moveDown,
      ]) {
        check(
          () => MathKeyConfig(
            face: const TextFace('x'),
            action: _noopAction(),
            behavior: behavior,
          ),
          because: behavior.name,
        ).throws<AssertionError>();
      }
    });

    test('copyWith and value equality include face, action and behavior', () {
      final key = _plain();
      final copy = key.copyWith(face: const TextFace('copied'));
      check(copy).equals(key.copyWith(face: const TextFace('copied')));
      check(copy.hashCode)
          .equals(key.copyWith(face: const TextFace('copied')).hashCode);
      check(copy.behavior).equals(MathKeyBehavior.input);
      final moved = copy.copyWith(behavior: MathKeyBehavior.moveRight);
      check(moved.behavior).equals(MathKeyBehavior.moveRight);
      check(moved.action).isNull;
      check(moved == copy).isFalse;
      check(moved.face).equals(copy.face);
      check(copy.face).equals(const TextFace('copied'));
    });

    test('flex must be strictly positive', () {
      check(() => _plain(flex: 0)).throws<AssertionError>();
      check(() => _plain(flex: -1)).throws<AssertionError>();
      check(_plain(flex: 0.3).flex).equals(0.3);
    });

    test('gap constructor is an invisible 0.3 flex spacer', () {
      final gap = MathKeyConfig.gap();
      check(gap.behavior).equals(MathKeyBehavior.gap);
      check(gap.action).isNull;
      check(gap.flex).equals(0.3);
      check(gap.face).equals(const LatexFace(''));
      check(gap.semanticLabel).isNull;
      check(MathKeyConfig.gap(flex: 0.7).flex).equals(0.7);
    });

    test('shift constructor uses an arrow icon and the function role', () {
      final shift = MathKeyConfig.shift();
      check(shift.behavior).equals(MathKeyBehavior.shift);
      check(shift.action).isNull;
      check(shift.face).equals(
        const IconFace(Icons.arrow_upward, activeIcon: Icons.keyboard_capslock),
      );
      check(shift.semanticLabel).equals('Shift');
      check(shift.tooltip).equals('Shift');
      check(shift.role).equals(MathKeyRole.function);
      check(shift.flex).equals(1.0);
    });

    test('backspace carries the engine behavior and no action', () {
      final backspace = MathKeyConfig.backspace();
      check(backspace.behavior).equals(MathKeyBehavior.backspace);
      check(backspace.action).isNull;
      check(backspace.face).equals(const IconFace(Icons.backspace_outlined));
      check(backspace.semanticLabel).equals('Backspace');
      check(backspace.role).equals(MathKeyRole.function);
    });

    test('enter is primary and carries the engine behavior', () {
      final enter = MathKeyConfig.enter();
      check(enter.behavior).equals(MathKeyBehavior.enter);
      check(enter.action).isNull;
      check(enter.face).equals(const IconFace(Icons.keyboard_return));
      check(enter.semanticLabel).equals('Enter');
      check(enter.role).equals(MathKeyRole.primary);
    });

    test('named constructors accept overrides', () {
      final custom = MathKeyConfig.enter(
        id: 'go',
        semanticLabel: 'Done',
        face: const IconFace(Icons.check),
        caption: 'submit',
        flex: 2,
        role: MathKeyRole.neutral,
      );
      check(custom.id).equals('go');
      check(custom.semanticLabel).equals('Done');
      check(custom.face).equals(const IconFace(Icons.check));
      check(custom.caption).equals('submit');
      check(custom.flex).equals(2.0);
      check(custom.role).equals(MathKeyRole.neutral);
    });

    test('shipped presets declare behavior and action invariants', () {
      void checkConfig(MathKeyConfig config) {
        check(
          config.behavior,
          because: config.effectiveSemanticLabel,
        ).isNotNull;
        final takesAction =
            config.behavior == MathKeyBehavior.input ||
            config.behavior == MathKeyBehavior.tab;
        if (takesAction) {
          check(
            config.action,
            because: config.effectiveSemanticLabel,
          ).isNotNull;
        } else {
          check(config.action, because: config.effectiveSemanticLabel).isNull;
        }
        for (final alternate in config.alternates) {
          checkConfig(alternate);
        }
        final shifted = config.shifted;
        if (shifted != null) checkConfig(shifted);
      }

      for (final tab in MathKeyboardLayout.standard.tabs) {
        for (final row in tab.rows) {
          for (final key in row) {
            checkConfig(key);
          }
        }
      }
    });

    test('effectiveSemanticLabel announces the face content', () {
      check(_plain(face: const LatexFace(r'\alpha')).effectiveSemanticLabel)
          .equals(r'\alpha');
      check(_plain(face: const TextFace('α')).effectiveSemanticLabel)
          .equals('α');
    });

    test('explicit semanticLabel always wins and caption is never spoken', () {
      final key = MathKeyConfig(
        face: const TextFace('α'),
        caption: 'alpha',
        semanticLabel: 'alpha letter',
        action: _noopAction(),
      );
      check(key.effectiveSemanticLabel).equals('alpha letter');
    });
  });

  group('MathKeyboardTab', () {
    test('optional fields default to null and deterministic fallbacks', () {
      final tab = MathKeyboardTab(
        label: 'abc',
        rows: const <List<MathKeyConfig>>[],
      );
      check(tab.id).isNull;
      check(tab.semanticLabel).isNull;
      check(tab.shiftable).isNull;
      check(tab.label).equals('abc');
    });

    test('id, semanticLabel and shiftable are stored', () {
      const tab = MathKeyboardTab(
        label: 'Letters',
        rows: <List<MathKeyConfig>>[],
        id: 'abc',
        semanticLabel: 'Letters',
        shiftable: true,
      );
      check(tab.id).equals('abc');
      check(tab.semanticLabel).equals('Letters');
      check(tab.shiftable).equals(true);
    });
  });
}
