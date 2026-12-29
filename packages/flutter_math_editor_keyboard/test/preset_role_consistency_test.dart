/// Key colour roles must be consistent across tabs.
///
/// Backspace, Enter, `\`, `∂`, `∇` must have identical roles wherever they
/// appear across all presets and tabs:
/// - Backspace: [MathKeyRole.function] everywhere
/// - Enter: [MathKeyRole.primary] everywhere
/// - `\`: [MathKeyRole.function] everywhere
/// - `∂`: [MathKeyRole.neutral] everywhere
/// - `∇`: [MathKeyRole.neutral] everywhere
/// - Digits, operators (÷ × − +), `=`, letters: [MathKeyRole.neutral]
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_test/flutter_test.dart';

String? _characterOf(MathKeyConfig key) => switch (key.action) {
  MathKeyCharacterAction(:final character) => character,
  _ => null,
};

String? _textOf(MathKeyConfig key) => switch (key.face) {
  TextFace(:final text) => text,
  _ => null,
};

String? _latexOf(MathKeyConfig key) => switch (key.face) {
  LatexFace(:final latex) => latex,
  _ => null,
};

void main() {
  final presets = <(String, MathKeyboardLayout)>[
    ('standard', redesignedStandardLayout),
    ('basic', redesignedBasicLayout),
  ];

  group('preset key colour role consistency', () {
    test('Backspace role is function on every tab where it appears', () {
      for (final (layoutName, layout) in presets) {
        for (final tab in layout.tabs) {
          final backspaces = <MathKeyConfig>[];
          for (final row in tab.rows) {
            for (final key in row) {
              if (key.behavior == MathKeyBehavior.backspace ||
                  key.id == 'backspace') {
                backspaces.add(key);
              }
            }
          }
          if (backspaces.isNotEmpty) {
            for (final key in backspaces) {
              check(
                key.role,
                because: '$layoutName tab ${tab.label} key ${key.id} role',
              ).equals(MathKeyRole.function);
            }
          }
        }
      }
    });

    test('Enter role is primary on every tab where it appears', () {
      for (final (layoutName, layout) in presets) {
        for (final tab in layout.tabs) {
          final enters = <MathKeyConfig>[];
          for (final row in tab.rows) {
            for (final key in row) {
              if (key.behavior == MathKeyBehavior.enter || key.id == 'enter') {
                enters.add(key);
              }
            }
          }
          if (enters.isNotEmpty) {
            for (final key in enters) {
              check(
                key.role,
                because: '$layoutName tab ${tab.label} key ${key.id} role',
              ).equals(MathKeyRole.primary);
            }
          }
        }
      }
    });

    test(r'Command (\) role is function on every tab where it appears', () {
      for (final (layoutName, layout) in presets) {
        for (final tab in layout.tabs) {
          for (final row in tab.rows) {
            for (final key in row) {
              if (key.id == 'command' || _characterOf(key) == r'\') {
                check(
                  key.role,
                  because: '$layoutName tab ${tab.label} key ${key.id} role',
                ).equals(MathKeyRole.function);
              }
            }
          }
        }
      }
    });

    test(r'Partial derivative (∂) and Nabla (∇) are neutral everywhere', () {
      for (final (layoutName, layout) in presets) {
        for (final tab in layout.tabs) {
          for (final row in tab.rows) {
            for (final key in row) {
              if (key.id == 'partial' || _textOf(key) == '∂') {
                check(
                  key.role,
                  because: '$layoutName tab ${tab.label} key ${key.id} role',
                ).equals(MathKeyRole.neutral);
              }
              if (key.id == 'nabla' || _latexOf(key) == r'\nabla') {
                check(
                  key.role,
                  because: '$layoutName tab ${tab.label} key ${key.id} role',
                ).equals(MathKeyRole.neutral);
              }
            }
          }
        }
      }
    });

    test('digits have their own role; operators, equals and letters stay neutral', () {
      final digits = <String>{'0', '1', '2', '3', '4', '5', '6', '7', '8', '9'};
      final operators = <String>{'÷', '×', '−', '-', '+', '='};

      for (final (layoutName, layout) in presets) {
        for (final tab in layout.tabs) {
          for (final row in tab.rows) {
            for (final key in row) {
              final label = _textOf(key);
              if (label != null && digits.contains(label)) {
                check(
                  key.role,
                  because: '$layoutName tab ${tab.label} digit $label role',
                ).equals(MathKeyRole.digit);
              }
              if (label != null && operators.contains(label)) {
                check(
                  key.role,
                  because: '$layoutName tab ${tab.label} operator $label role',
                ).equals(MathKeyRole.neutral);
              }
              if (tab.id == 'abc' && key.behavior == MathKeyBehavior.input) {
                // Latin letters in rows 1-3
                if (_characterOf(key) != null &&
                    _characterOf(key)!.length == 1 &&
                    _characterOf(key)!.codeUnitAt(0) >= 97 &&
                    _characterOf(key)!.codeUnitAt(0) <= 122) {
                  check(
                    key.role,
                    because:
                        '$layoutName tab ${tab.label} letter ${_characterOf(key)} role',
                  ).equals(MathKeyRole.neutral);
                }
              }
            }
          }
        }
      }
    });

    test(
      'roles of Backspace, Enter, Command, ∂, ∇ are identical everywhere',
      () {
        final backspaceRoles = <MathKeyRole>{};
        final enterRoles = <MathKeyRole>{};
        final commandRoles = <MathKeyRole>{};
        final partialRoles = <MathKeyRole>{};
        final nablaRoles = <MathKeyRole>{};

        for (final tab in redesignedStandardLayout.tabs) {
          for (final row in tab.rows) {
            for (final key in row) {
              if (key.behavior == MathKeyBehavior.backspace ||
                  key.id == 'backspace') {
                backspaceRoles.add(key.role);
              }
              if (key.behavior == MathKeyBehavior.enter || key.id == 'enter') {
                enterRoles.add(key.role);
              }
              if (key.id == 'command' || _characterOf(key) == r'\') {
                commandRoles.add(key.role);
              }
              if (key.id == 'partial' || _textOf(key) == '∂') {
                partialRoles.add(key.role);
              }
              if (key.id == 'nabla' || _latexOf(key) == r'\nabla') {
                nablaRoles.add(key.role);
              }
            }
          }
        }

        check(backspaceRoles.length, because: 'backspace role count').equals(1);
        check(enterRoles.length, because: 'enter role count').equals(1);
        check(commandRoles.length, because: 'command role count').equals(1);
        check(partialRoles.length, because: 'partial role count').equals(1);
        check(nablaRoles.length, because: 'nabla role count').equals(1);
      },
    );
  });
}
