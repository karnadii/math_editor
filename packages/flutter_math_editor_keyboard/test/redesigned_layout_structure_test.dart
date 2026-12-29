import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';

import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show KeyBinding, LayeredKeyboardEvent, LayeredKeyboardEventType;

import 'support/engine_rows.dart' show bindingsOf;

/// A hand-written fake input that records sink calls; no mocks.
final class _FakeInput extends MathKeyboardInput {
  _FakeInput(this.controller);

  @override
  final MathEditingController controller;

  final List<String> calls = <String>[];

  @override
  void backspace() => calls.add('backspace');

  @override
  void beginCommand() => calls.add('beginCommand');

  @override
  void insertFraction() => calls.add('insertFraction');

  @override
  void insertLatex(String latex, {bool cancelBuffer = true}) =>
      calls.add('insertLatex:$latex:$cancelBuffer');

  @override
  void insertRadical() => calls.add('insertRadical');

  @override
  void insertScript({required bool superscript}) =>
      calls.add('insertScript:$superscript');

  @override
  void insertSymbol(String symbol) => calls.add('insertSymbol:$symbol');

  @override
  void insertTextNode() => calls.add('insertTextNode');

  @override
  void move(TraversalDirection direction, {bool extend = false}) =>
      calls.add('move:$direction:$extend');

  @override
  void nextMatrixCell() => calls.add('nextMatrixCell');

  @override
  void previousMatrixCell() => calls.add('previousMatrixCell');

  @override
  void removeMatrixColumn() => calls.add('removeMatrixColumn');

  @override
  void removeMatrixRow() => calls.add('removeMatrixRow');

  @override
  void submit() => calls.add('submit');

  @override
  void tab() => calls.add('tab');

  @override
  void typeCharacter(String character) => calls.add('typeCharacter:$character');
}

bool _isGreek(String text) {
  for (final rune in text.runes) {
    if (rune >= 0x0370 && rune <= 0x03FF) return true;
  }
  return false;
}

const _katexGreekIds = <String>{
  'epsilon',
  'phi',
  'upsilon',
  'varepsilon',
  'varphi',
};

String? _characterOf(MathKeyConfig key) => switch (key.action) {
  MathKeyCharacterAction(:final character) => character,
  _ => null,
};

String? _textOf(MathKeyConfig key) => switch (key.face) {
  TextFace(:final text) => text,
  _ => null,
};

Iterable<MathKeyConfig> _actualKeys(MathKeyboardTab tab) => tab.rows
    .expand((row) => row)
    .where((key) => key.behavior != MathKeyBehavior.gap);

void main() {
  group('tab shape', () {
    test('the standard layout has exactly the four spec tabs', () {
      final tabs = redesignedStandardLayout.tabs;
      check(tabs.map((t) => t.label).toList())
          .deepEquals(<String>['123', 'f(x)', 'abc', 'αβγ']);
      check(tabs.map((t) => t.id).toList())
          .deepEquals(<String>['123', 'fx', 'abc', 'greek']);
      check(tabs.map((t) => t.semanticLabel).toList()).deepEquals(<String>[
        'Numbers and operators',
        'Functions and calculus',
        'Letters',
        'Greek letters',
      ]);
      check(tabs.map((t) => t.shiftable).toList())
          .deepEquals(<bool?>[false, false, true, true]);
    });

    test('every tab has four rows and every real key has an id and label', () {
      for (final tab in redesignedStandardLayout.tabs) {
        check(tab.rows.length, because: '${tab.label} row count').equals(4);
        final ids = <String>{};
        for (final key in _actualKeys(tab)) {
          final id = key.id;
          check(id, because: '${tab.label} key id').isNotNull;
          check(
            ids.add(id!),
            because: 'duplicate id $id in ${tab.label}',
          ).isTrue;
          check(
            key.effectiveSemanticLabel,
            because: '${tab.label} key $id semantic label',
          ).isNotEmpty;
        }
      }
    });

    test(
      'rows 3 and 4 are the pinned tail with one Backspace and one Enter',
      () {
        for (final tab in redesignedStandardLayout.tabs) {
          final tail = tab.rows.sublist(2);
          check(tail.length, because: '${tab.label} tail rows').equals(2);
          final backspaces = tail
              .expand((row) => row)
              .where((key) => key.behavior == MathKeyBehavior.backspace);
          final enters = tail
              .expand((row) => row)
              .where((key) => key.behavior == MathKeyBehavior.enter);
          check(
            backspaces.length,
            because: '${tab.label} backspace count',
          ).equals(1);
          check(enters.length, because: '${tab.label} enter count').equals(1);
          check(backspaces.single.id).equals('backspace');
          check(enters.single.id).equals('enter');
        }
      },
    );

    test('plain character keys draw exactly what they type', () {
      for (final tab in redesignedStandardLayout.tabs) {
        for (final key in _actualKeys(tab)) {
          final label = _textOf(key);
          final character = _characterOf(key);
          if (character == null || label == null || label.isEmpty) continue;
          // The minus key draws the typographic U+2212 face while it still
          // types ASCII '-'; every other plain key draws
          // exactly what it types.
          final expectedFace = key.id == 'minus' ? '−' : character;
          check(
            expectedFace,
            because: '${tab.label} key ${key.id} label/character',
          ).equals(label);
          for (final alternate in key.alternates) {
            final altLabel = _textOf(alternate);
            final altCharacter = _characterOf(alternate);
            if (altCharacter == null || altLabel == null || altLabel.isEmpty) {
              continue;
            }
            check(
              alternate.id == 'minus' ? '−' : altCharacter,
              because: '${tab.label} key ${key.id} alternate',
            ).equals(altLabel);
          }
        }
      }
    });

    test('every Greek glyph key carries a caption', () {
      final greek = redesignedStandardLayout.tabs.last;
      var glyphs = 0;
      for (final key in _actualKeys(greek)) {
        if (key.behavior != MathKeyBehavior.input) continue;
        final isGreek = switch (key.face) {
          TextFace(:final text) => _isGreek(text),
          LatexFace() => _katexGreekIds.contains(key.id),
          _ => false,
        };
        if (!isGreek) continue;
        glyphs++;
        final caption = key.caption;
        check(caption, because: 'Greek key ${key.id} caption').isNotNull;
        check(
          caption ?? '',
          because: 'Greek key ${key.id} caption text',
        ).isNotEmpty;
      }
      // 24 lowercase letters plus the two variant forms.
      check(glyphs).equals(26);
    });

    test('glyph-required Greek keys declare an explicit KaTeX face', () {
      final greek = redesignedStandardLayout.tabs.last;
      const katexGreek = <String, String>{
        'epsilon': r'\epsilon',
        'phi': r'\phi',
        'upsilon': r'\upsilon',
        'varepsilon': r'\varepsilon',
        'varphi': r'\varphi',
      };
      for (final key in _actualKeys(greek)) {
        final expected = katexGreek[key.id];
        if (expected == null) continue;
        check(
          key.face,
          because: 'Greek key ${key.id} explicit face',
        ).equals(LatexFace(expected));
      }
    });

    test('the basic layout is the 123 tab without its page keys', () {
      check(redesignedBasicLayout.tabs.length).equals(1);
      final tab = redesignedBasicLayout.tabs.single;
      check(tab.id).equals('123');
      final actions = tab.rows
          .expand((row) => row)
          .map((key) => key.action)
          .toList();
      check(actions.whereType<MathKeyShowTabAction>()).isEmpty;
      check(actions.whereType<MathKeyShowTextKeyboardAction>()).isEmpty;
    });
  });

  group('translation', () {
    test('four layers, two-row pinned tails and two scroll rows per tab', () {
      final translation = translateMathLayout(redesignedStandardLayout);
      check(translation).isNotNull;
      check(translation!.layerNames)
          .deepEquals(<String>['123', 'f(x)', 'abc', 'αβγ']);
      check(translation.keymap.layers.length).equals(4);
      check(translation.pinnedTails.length).equals(4);
      for (var i = 0; i < translation.pinnedTails.length; i++) {
        check(
          translation.pinnedTails[i].length,
          because: '${translation.layerNames[i]} tail rows',
        ).equals(2);
        final layer = translation.keymap.layer(translation.layerNames[i])!;
        // Every tab has four rows and a two-row tail, so exactly two rows
        // remain in the scrolling keymap.
        check(
          translation.tailStarts[i],
          because: '${translation.layerNames[i]} scroll rows',
        ).equals(2);
        check(
          layer.bindings.length,
          because: '${translation.layerNames[i]} scroll keys',
        ).isGreaterThan(0);
        check(
          translation.rowsByLayer[translation.layerNames[i]]!.length,
          because: '${translation.layerNames[i]} all rows',
        ).equals(4);
      }
    });

    test('the dispatcher handles a tap on every key without throwing', () {
      final translation = translateMathLayout(redesignedStandardLayout)!;
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      final definitions = <KeyBinding>[
        for (final layer in translation.keymap.layers) ...layer.bindings.values,
        for (final tail in translation.pinnedTails)
          ...bindingsOf(tail.expand((row) => row)),
      ];
      check(definitions).isNotEmpty;
      for (final key in definitions) {
        check(
          () => translation.dispatcher.handle(
            LayeredKeyboardEvent(
              type: LayeredKeyboardEventType.keyTap,
              binding: key,
              layerName: 'test',
            ),
            controller: controller,
            input: input,
          ),
          because: 'dispatching ${key.semanticLabel}',
        ).returnsNormally();
      }
    });
  });
}
