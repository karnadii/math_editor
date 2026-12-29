/// Behaviour characterization for the shipped keyboard layouts.
///
/// This test deliberately reads the *observable* keyboard model: for every key,
/// alternate and shifted key in [MathKeyboardLayout.standard] and
/// [MathKeyboardLayout.basic] it records the finder id, behavior, announced
/// label, hint, face, and what a hosted and a standalone tap actually do
/// (recorded sink calls plus the resulting LaTeX).
///
/// It was written and committed against the pre-3.0 model. The 3.0 remodel may
/// change how those values are *represented* in Dart, but the fixture in
/// `goldens/keyboard_characterization.json` must stay byte-identical: any diff
/// is a behaviour change and must be listed and justified.
///
/// Regenerate only with `UPDATE_CHARACTERIZATION=1 flutter test \
/// test/keyboard_characterization_test.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/controller_keyboard_input.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';

import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

/// A sink that records every call and then does what the real adapter does.
///
/// Hosted dispatch must produce the same document a real field would, so the
/// recorded call list and the resulting LaTeX can be compared together.
final class _RecordingInput extends MathKeyboardInput {
  _RecordingInput(this.controller);

  @override
  final MathEditingController controller;

  late final ControllerKeyboardInput _delegate = ControllerKeyboardInput(
    controller,
  );

  final List<String> calls = <String>[];

  @override
  void typeCharacter(String character) {
    calls.add('typeCharacter($character)');
    _delegate.typeCharacter(character);
  }

  @override
  void submit() {
    calls.add('submit');
    _delegate.submit();
  }

  @override
  void backspace() {
    calls.add('backspace');
    _delegate.backspace();
  }

  @override
  void tab() {
    calls.add('tab');
    _delegate.tab();
  }

  @override
  void move(TraversalDirection direction, {bool extend = false}) {
    calls.add('move(${direction.name},$extend)');
    _delegate.move(direction, extend: extend);
  }

  @override
  void insertLatex(String latex, {bool cancelBuffer = true}) {
    calls.add('insertLatex($latex,$cancelBuffer)');
    _delegate.insertLatex(latex, cancelBuffer: cancelBuffer);
  }

  @override
  void insertSymbol(String symbol) {
    calls.add('insertSymbol($symbol)');
    _delegate.insertSymbol(symbol);
  }

  @override
  void insertFraction() {
    calls.add('insertFraction');
    _delegate.insertFraction();
  }

  @override
  void insertRadical() {
    calls.add('insertRadical');
    _delegate.insertRadical();
  }

  @override
  void insertScript({required bool superscript}) {
    calls.add('insertScript($superscript)');
    _delegate.insertScript(superscript: superscript);
  }

  @override
  void insertTextNode() {
    calls.add('insertTextNode');
    _delegate.insertTextNode();
  }

  @override
  void beginCommand() {
    calls.add('beginCommand');
    _delegate.beginCommand();
  }

  @override
  void previousMatrixCell() {
    calls.add('previousMatrixCell');
    _delegate.previousMatrixCell();
  }

  @override
  void nextMatrixCell() {
    calls.add('nextMatrixCell');
    _delegate.nextMatrixCell();
  }

  @override
  void removeMatrixRow() {
    calls.add('removeMatrixRow');
    _delegate.removeMatrixRow();
  }

  @override
  void removeMatrixColumn() {
    calls.add('removeMatrixColumn');
    _delegate.removeMatrixColumn();
  }

  @override
  void insertTemplate(String latex) {
    calls.add('insertTemplate($latex)');
    _delegate.insertTemplate(latex);
  }

  @override
  void insertMatrix(String environment, {int rows = 2, int cols = 2}) {
    calls.add('insertMatrix($environment)');
    _delegate.insertMatrix(environment, rows: rows, cols: cols);
  }

  @override
  void insertCalculatorFunction(String name, {required bool binary}) {
    calls.add('insertCalculatorFunction($name,$binary)');
    _delegate.insertCalculatorFunction(name, binary: binary);
  }
}

// --- Model readers ----------------------------------------------------------
//
// Only these helpers know how a value is spelled in Dart today; the fixture
// format is independent of the model.

String _behaviorOf(MathKeyConfig config) => config.behavior.name;

String _faceOf(MathKeyConfig config) => switch (config.face) {
  IconFace(:final icon, :final activeIcon) =>
    'icon:${icon.codePoint}'
        '${activeIcon == null ? '' : ':${activeIcon.codePoint}'}',
  TextFace(:final text) => 'text:$text',
  LatexFace(:final latex) => 'latex:$latex',
  _ => 'unknown',
};

String _announcedOf(MathKeyConfig config) => config.effectiveSemanticLabel;

// --- Tap characterization ---------------------------------------------------

Map<String, Object?> _tapResult(
  MathKeymapTranslation translation,
  KeyBinding binding, {
  required bool hosted,
  KeyAlternate? alternate,
  bool shifted = false,
}) {
  final controller = MathEditingController();
  final input = hosted ? _RecordingInput(controller) : null;
  translation.dispatcher.handle(
    LayeredKeyboardEvent(
      type: LayeredKeyboardEventType.keyTap,
      binding: binding,
      layerName: 'characterization',
      isShifted: shifted,
      alternate: alternate,
    ),
    controller: controller,
    input: input,
  );
  return <String, Object?>{
    'calls': input?.calls ?? const <String>[],
    'latex': controller.latex,
  };
}

Map<String, Object?> _entry(
  MathKeymapTranslation translation,
  MathKeyConfig config, {
  required String id,
  KeyBinding? binding,
  KeyAlternate? alternate,
  bool shifted = false,
  bool tap = true,
}) => <String, Object?>{
  'id': id,
  'behavior': _behaviorOf(config),
  'announced': _announcedOf(config),
  'face': _faceOf(config),
  'flex': config.flex,
  'role': config.role.name,
  'caption': config.caption,
  if (binding != null && alternate == null && !shifted) ...<String, Object?>{
    'engineLabel': binding.label,
    'engineIcon': binding.icon?.codePoint,
    'engineActiveIcon': binding.activeIcon?.codePoint,
    'engineSemantics': binding.semanticLabel,
    'popup': binding.showPressPopup,
    'releaseTypes': binding.shouldTypeKeyOnReleaseWithoutMoving,
    'hintBadges': <String?>[for (final a in binding.alternates) a.label],
    'tooltip': translation.tooltips[binding],
    'shiftedLabel': translation.shiftedLabels[binding],
  },
  if (alternate != null) 'engineSemantics': alternate.semanticLabel,
  if (tap && binding != null)
    'hosted': _tapResult(
      translation,
      binding,
      hosted: true,
      alternate: alternate,
      shifted: shifted,
    ),
  if (tap && binding != null)
    'standalone': _tapResult(
      translation,
      binding,
      hosted: false,
      alternate: alternate,
      shifted: shifted,
    ),
};

List<Map<String, Object?>> _dumpLayout(String name, MathKeyboardLayout layout) {
  final translation = translateMathLayout(layout)!;
  final bindingByFinderId = <String, KeyBinding>{
    for (final entry in translation.finderIds.entries) entry.value: entry.key,
  };
  final entries = <Map<String, Object?>>[];
  for (var tabIndex = 0; tabIndex < layout.tabs.length; tabIndex++) {
    final tab = layout.tabs[tabIndex];
    final tabId = tab.id ?? '$tabIndex';
    for (var row = 0; row < tab.rows.length; row++) {
      for (var col = 0; col < tab.rows[row].length; col++) {
        final config = tab.rows[row][col];
        final path = '$name/$tabId/$row/$col';
        final keyId = config.id ?? 'r${row}c$col';
        final finderId = '$tabId.$keyId';
        final binding = bindingByFinderId[finderId];
        if (binding == null) {
          entries.add(_entry(translation, config, id: path, tap: false));
          continue;
        }
        entries.add(
          _entry(translation, config, id: finderId, binding: binding),
        );
        for (var j = 0; j < binding.alternates.length; j++) {
          entries.add(
            _entry(
              translation,
              config.alternates[j],
              id: 'alternate:$finderId:$j',
              binding: binding,
              alternate: binding.alternates[j],
            ),
          );
        }
        final shifted = config.shifted;
        if (shifted != null) {
          entries.add(
            _entry(
              translation,
              shifted,
              id: 'shifted:$finderId',
              binding: binding,
              shifted: true,
            ),
          );
        } else if ((tab.shiftable ?? false) && binding.alternates.isNotEmpty) {
          // The dispatcher falls back to the first alternate while Shift is
          // latched; record that path under a stable synthetic id.
          entries.add(
            _entry(
              translation,
              config.alternates.first,
              id: 'shift-fallback:$finderId',
              binding: binding,
              shifted: true,
            ),
          );
        }
      }
    }
  }
  return entries;
}

void main() {
  test('shipped keyboard layouts keep their characterized behaviour', () {
    final dump = <String, Object?>{
      'standard': _dumpLayout('standard', MathKeyboardLayout.standard),
      'basic': _dumpLayout('basic', MathKeyboardLayout.basic),
    };
    final actual = '${const JsonEncoder.withIndent('  ').convert(dump)}\n';
    final file = File('test/goldens/keyboard_characterization.json');
    if (Platform.environment['UPDATE_CHARACTERIZATION'] == '1') {
      file.writeAsStringSync(actual);
    }
    check(actual).equals(file.readAsStringSync());
  });
}
