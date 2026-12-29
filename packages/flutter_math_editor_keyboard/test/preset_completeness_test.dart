import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';

import 'package:flutter_math_editor_keyboard/src/math_key_config.dart'
    show
        MathKeyBehavior,
        MathKeyCharacterAction,
        MathKeyConfig,
        MathKeyControllerAction,
        MathKeyFieldAction,
        buildLegacyStandardLayout;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

/// Documented label changes between the two presets.
///
/// Add `oldLabel: 'newLabel'` here when a key gets another name.
const Map<String, String> _renames = <String, String>{};

/// Keys that left the default layout.
///
/// They are skipped by the reachability checks and asserted absent instead.
const Set<String> _removedLabels = <String>{'d over dx', 'Text mode', 'Space'};

typedef _Setup = void Function(MathEditingController controller);

/// The same four start states used by the hardware-parity suite.
final List<(String, _Setup)> _startStates = <(String, _Setup)>[
  ('empty', (controller) {}),
  ('after 12', (controller) => controller.latex = '12'),
  ('after x^2', (controller) => controller.latex = r'x^{2}'),
  (
    'selection',
    (controller) {
      controller.latex = 'ab';
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 2),
      );
    },
  ),
];

/// Node ids differ between controllers; compare carets by slot index/offset.
String _caret(MathSelection selection) =>
    '${selection.isCollapsed}:'
    '${selection.base.slotPath.map((s) => s.slotIndex).join('.')}@${selection.base.offset}>'
    '${selection.extent.slotPath.map((s) => s.slotIndex).join('.')}@${selection.extent.offset}';

/// A hosted-input fake that APPLIES each operation to a real controller, the
/// same way `_FieldKeyboardInput` does. It lets a
/// test compare a key's hosted path against its standalone `onTap` effect.
final class _ApplyingInput extends MathKeyboardInput {
  _ApplyingInput(this.controller);

  @override
  final MathEditingController controller;

  @override
  void typeCharacter(String character) {
    // The real _FieldKeyboardInput routes '\' through command mode, which is
    // the same effect as the standalone beginCommand() path.
    if (character == r'\') {
      controller.beginCommand();
    } else {
      controller.typeCharacter(character);
    }
  }

  @override
  void submit() {}

  @override
  void backspace() => controller.deleteBackward();

  @override
  void tab() {}

  @override
  void move(TraversalDirection direction, {bool extend = false}) =>
      controller.moveCursor(direction, extend: extend);

  @override
  void insertLatex(String latex, {bool cancelBuffer = true}) =>
      controller.insertLatex(latex);

  @override
  void insertSymbol(String symbol) => controller.insertSymbol(symbol);

  @override
  void insertFraction() => controller.insertFraction();

  @override
  void insertRadical() => controller.insertRadical();

  @override
  void insertScript({required bool superscript}) =>
      controller.insertScript(superscript: superscript);

  @override
  void insertTextNode() => controller.insertTextNode();

  @override
  void beginCommand() => controller.beginCommand();

  @override
  void previousMatrixCell() => controller.previousMatrixCell();

  @override
  void nextMatrixCell() => controller.nextMatrixCell();

  @override
  void removeMatrixRow() => controller.removeMatrixRow();

  @override
  void removeMatrixColumn() => controller.removeMatrixColumn();
}

/// Mirrors the dispatcher's hosted path for a key.
void _applyHosted(MathKeyConfig key, MathKeyboardInput input) {
  switch (key.behavior) {
    case MathKeyBehavior.tab:
      input.tab();
    case MathKeyBehavior.backspace:
      input.backspace();
    case MathKeyBehavior.enter:
      input.submit();
    case MathKeyBehavior.moveLeft:
      input.move(TraversalDirection.left);
    case MathKeyBehavior.moveRight:
      input.move(TraversalDirection.right);
    case MathKeyBehavior.moveUp:
      input.move(TraversalDirection.up);
    case MathKeyBehavior.moveDown:
      input.move(TraversalDirection.down);
    case MathKeyBehavior.input:
      switch (key.action!) {
        case MathKeyCharacterAction(:final character):
          input.typeCharacter(character);
        case MathKeyFieldAction(:final onInput):
          onInput(input);
        case MathKeyControllerAction(:final onTap):
          onTap(input.controller);
        case _:
          break;
      }
    default:
      return;
  }
}

/// Mirrors the dispatcher's standalone path for a key.
void _applyStandalone(MathKeyConfig key, MathEditingController controller) {
  switch (key.behavior) {
    case MathKeyBehavior.backspace:
      controller.deleteBackward();
    case MathKeyBehavior.moveLeft:
      controller.moveCursor(TraversalDirection.left);
    case MathKeyBehavior.moveRight:
      controller.moveCursor(TraversalDirection.right);
    case MathKeyBehavior.moveUp:
      controller.moveCursor(TraversalDirection.up);
    case MathKeyBehavior.moveDown:
      controller.moveCursor(TraversalDirection.down);
    case _
        when key.behavior == MathKeyBehavior.tab ||
            key.behavior == MathKeyBehavior.input:
      switch (key.action!) {
        case MathKeyCharacterAction(:final character, :final onController):
          (onController ?? (c) => c.insertSymbol(character))(controller);
        case MathKeyFieldAction(:final onController):
          onController(controller);
        case MathKeyControllerAction(:final onTap):
          onTap(controller);
        case _:
          break;
      }
    default:
      return;
  }
}

List<MathKeyConfig> _oldInventory() {
  final keys = <MathKeyConfig>[];
  for (final tab in buildLegacyStandardLayout().tabs) {
    for (final row in tab.rows) {
      for (final key in row) {
        keys.add(key);
        keys.addAll(key.alternates);
      }
    }
  }
  // The legacy action row is built by the translator as engine actions. These
  // convenience configs run the very same controller operations, so they stand
  // in for it here and are matched by the pinned Backspace/Enter keys.
  keys.add(MathKeyConfig.backspace());
  keys.add(MathKeyConfig.enter());
  return keys;
}

void _collect(Map<String, List<MathKeyConfig>> byLabel, MathKeyConfig key) {
  final label = key.effectiveSemanticLabel;
  if (label.isEmpty) return;
  byLabel.putIfAbsent(label, () => <MathKeyConfig>[]).add(key);
}

Map<String, List<MathKeyConfig>> _newInventory() {
  final byLabel = <String, List<MathKeyConfig>>{};
  for (final tab in redesignedStandardLayout.tabs) {
    for (final row in tab.rows) {
      for (final key in row) {
        _collect(byLabel, key);
        for (final alternate in key.alternates) {
          _collect(byLabel, alternate);
        }
        final shifted = key.shifted;
        if (shifted != null) {
          _collect(byLabel, shifted);
          for (final alternate in shifted.alternates) {
            _collect(byLabel, alternate);
          }
        }
      }
    }
  }
  return byLabel;
}

void main() {
  final oldKeys = _oldInventory();
  final byLabel = _newInventory();

  test('the old inventory covers every shipped key and alternate', () {
    // 28 Basic + 29 abc + 9 Functions + 37 Greek + 16 Calculus + 2 action-row
    // keys, plus abc's 26 uppercase alternates.
    check(oldKeys.length).equals(147);
    check(byLabel).isNotEmpty;
  });

  test('every old label is reachable in the redesigned layout', () {
    for (final oldKey in oldKeys) {
      final oldLabel = oldKey.effectiveSemanticLabel;
      if (_removedLabels.contains(oldLabel)) continue;
      final newLabel = _renames[oldLabel] ?? oldLabel;
      check(
        byLabel.containsKey(newLabel),
        because: '"$oldLabel" has no redesigned "$newLabel" key',
      ).isTrue;
    }
  });

  test('symbols are present and moved keys stay reachable', () {
    final ids = <String>{};
    void walk(MathKeyConfig key) {
      final id = key.id;
      if (id != null) ids.add(id);
      for (final alternate in key.alternates) {
        walk(alternate);
      }
    }

    for (final tab in redesignedStandardLayout.tabs) {
      for (final key in tab.rows.expand((row) => row)) {
        walk(key);
      }
    }

    for (final id in <String>[
      'x',
      'y',
      'square',
      'abs',
      'pm',
      'comma',
      'degree',
      'nth-root',
      'to',
      'le-alt',
      'ne-alt',
      'ge-alt',
      'approx-alt',
      'cdot-alt',
    ]) {
      check(ids, because: 'key $id').contains(id);
    }
    for (final id in <String>['tab', 'command', 'integral', 'sum', 'product']) {
      check(ids, because: 'moved key $id stays reachable').contains(id);
    }
    // Restored the derivative as the integral key's long-press alternate.
    check(ids.contains('d-dx'), because: 'derivative is reachable').isTrue;
  });

  test('removed keys are gone from the layout', () {
    for (final label in _removedLabels) {
      check(byLabel.containsKey(label), because: label).isFalse;
    }
  });

  test('each reach is the same operation from every start state', () {
    for (final oldKey in oldKeys) {
      final oldLabel = oldKey.effectiveSemanticLabel;
      if (_removedLabels.contains(oldLabel)) continue;
      final newLabel = _renames[oldLabel] ?? oldLabel;
      final candidates = byLabel[newLabel] ?? const <MathKeyConfig>[];
      String? failure;
      for (final candidate in candidates) {
        failure = null;
        for (final (stateName, setup) in _startStates) {
          final oldController = MathEditingController();
          final newController = MathEditingController();
          setup(oldController);
          setup(newController);
          _applyStandalone(oldKey, oldController);
          _applyStandalone(candidate, newController);
          if (oldController.latex != newController.latex ||
              _caret(oldController.selection) !=
                  _caret(newController.selection)) {
            failure =
                '$stateName: old ${oldController.latex} @ '
                '${_caret(oldController.selection)}, new ${newController.latex} '
                '@ ${_caret(newController.selection)}, candidate ${candidate.id}';
            break;
          }
        }
        if (failure == null) break;
      }
      check(
        failure == null,
        because: 'no redesigned equivalent of "$oldLabel": $failure',
      ).isTrue;
    }
  });

  test('each reach is the same hosted operation from every start state', () {
    for (final oldKey in oldKeys) {
      final oldLabel = oldKey.effectiveSemanticLabel;
      if (_removedLabels.contains(oldLabel)) continue;
      final newLabel = _renames[oldLabel] ?? oldLabel;
      final candidates = byLabel[newLabel] ?? const <MathKeyConfig>[];
      String? failure;
      for (final candidate in candidates) {
        failure = null;
        for (final (stateName, setup) in _startStates) {
          final oldController = MathEditingController();
          final newController = MathEditingController();
          setup(oldController);
          setup(newController);
          _applyHosted(oldKey, _ApplyingInput(oldController));
          _applyHosted(candidate, _ApplyingInput(newController));
          if (oldController.latex != newController.latex ||
              _caret(oldController.selection) !=
                  _caret(newController.selection)) {
            failure =
                '$stateName: old ${oldController.latex} @ '
                '${_caret(oldController.selection)}, new ${newController.latex} '
                '@ ${_caret(newController.selection)}, candidate ${candidate.id}';
            break;
          }
        }
        if (failure == null) break;
      }
      check(
        failure == null,
        because: 'no hosted-path equivalent of "$oldLabel": $failure',
      ).isTrue;
    }
  });
}
