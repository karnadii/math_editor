/// Dispatcher behaviour for shifted, shiftable tabs, kinds and gaps.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';

import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        KeyBinding,
        KeyboardAction,
        LayeredKeyboardEvent,
        LayeredKeyboardEventType;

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

MathKeyConfig _config(
  String text, {
  String? semantic,
  MathKeyConfig? shifted,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  void Function(MathKeyboardInput input)? onInputTap,
}) => MathKeyConfig(
  face: TextFace(text),
  action: onInputTap != null
      ? MathKeyFieldAction(onController: (_) {}, onInput: onInputTap)
      : MathKeyControllerAction((_) {}),
  semanticLabel: semantic,
  shifted: shifted,
  alternates: alternates,
);

MathKeymapTranslation _translation(
  MathKeyConfig key, {
  required String tabLabel,
  bool? shiftable,
}) => translateMathLayout(
  MathKeyboardLayout(<MathKeyboardTab>[
    MathKeyboardTab(
      label: tabLabel,
      shiftable: shiftable,
      rows: <List<MathKeyConfig>>[
        <MathKeyConfig>[key],
      ],
    ),
  ]),
)!;

KeyBinding _keyOf(MathKeymapTranslation translation) =>
    translation.keymap.layers.single.bindings.values.first;

LayeredKeyboardEvent _event(
  KeyBinding key, {
  bool shifted = false,
  bool caps = false,
}) => LayeredKeyboardEvent(
  type: LayeredKeyboardEventType.keyTap,
  binding: key,
  layerName: 'test',
  isShifted: shifted,
  isCapsLocked: caps,
);

void main() {
  group('shifted selection', () {
    test('shifted config wins over the first alternate', () {
      final calls = <String>[];
      final key = _config(
        'a',
        semantic: 'a',
        shifted: _config('A', onInputTap: (input) => calls.add('shifted')),
        alternates: <MathKeyConfig>[
          _config('Alt', onInputTap: (input) => calls.add('alternate')),
        ],
      );
      final translation = _translation(key, tabLabel: 'abc', shiftable: true);
      final controller = MathEditingController();
      final input = _FakeInput(controller);

      translation.dispatcher.handle(
        _event(_keyOf(translation)),
        controller: controller,
        input: input,
      );
      translation.dispatcher.handle(
        _event(_keyOf(translation), shifted: true),
        controller: controller,
        input: input,
      );
      translation.dispatcher.handle(
        _event(_keyOf(translation), caps: true),
        controller: controller,
        input: input,
      );
      check(calls).deepEquals(<String>['shifted', 'shifted']);
    });

    test('tab.shiftable overrides the label shim on another tab', () {
      final calls = <String>[];
      final key = _config(
        'q',
        semantic: 'q',
        shifted: _config('Q', onInputTap: (input) => calls.add('shifted')),
      );
      final translation = _translation(
        key,
        tabLabel: 'Letters',
        shiftable: true,
      );
      final controller = MathEditingController();
      translation.dispatcher.handle(
        _event(_keyOf(translation), shifted: true),
        controller: controller,
        input: _FakeInput(controller),
      );
      check(calls).deepEquals(<String>['shifted']);
    });

    test('shiftable false disables shifting on the abc tab', () {
      final calls = <String>[];
      final key = _config(
        'q',
        semantic: 'q',
        shifted: _config('Q', onInputTap: (input) => calls.add('shifted')),
      );
      final translation = _translation(key, tabLabel: 'abc', shiftable: false);
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      translation.dispatcher.handle(
        _event(_keyOf(translation), shifted: true),
        controller: controller,
        input: input,
      );
      check(calls).isEmpty;
      check(input.calls).isEmpty;
    });

    test('null shiftable disables the legacy abc label fallback', () {
      final calls = <String>[];
      final key = _config(
        'q',
        semantic: 'q',
        onInputTap: (input) => calls.add('base'),
        alternates: <MathKeyConfig>[
          _config('Q', onInputTap: (input) => calls.add('alternate')),
        ],
      );
      final translation = _translation(key, tabLabel: 'abc');
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      translation.dispatcher.handle(
        _event(_keyOf(translation), shifted: true),
        controller: controller,
        input: input,
      );
      check(calls).deepEquals(<String>['base']);
    });
  });

  group('kinds and gaps', () {
    test('shift and gap definitions are ignored by the dispatcher', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[MathKeyConfig.shift(), MathKeyConfig.gap()],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      for (final key in bindingsOf(
        translation.rowsByLayer['Mine']!.expand((r) => r),
      )) {
        translation.dispatcher.handle(
          _event(key),
          controller: controller,
          input: input,
        );
      }
      check(input.calls).isEmpty;
      check(controller.latex).isEmpty;
    });

    test('a hand-built custom id cannot dispatch a gap key', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[MathKeyConfig.gap()],
          ],
        ),
      ]);
      final dispatcher = translateMathLayout(layout)!.dispatcher;
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      dispatcher.handle(
        _event(
          KeyBinding(
            action: KeyboardAction.custom(
              'math-key',
              data: const <String, Object?>{'mathKeyId': 'key:0.r0c0'},
            ),
          ),
        ),
        controller: controller,
        input: input,
      );
      check(input.calls).isEmpty;
    });
  });
}
