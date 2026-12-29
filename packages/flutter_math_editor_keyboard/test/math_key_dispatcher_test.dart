/// Tests for the math-key event dispatcher used by the virtual keyboard.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';

import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';

import 'support/engine_rows.dart' show bindingOf;

/// A hand-written fake input that records every sink call.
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
  String label, {
  String? semantic,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  String? character,
  bool isTab = false,
  void Function(MathEditingController controller)? onTap,
  void Function(MathKeyboardInput input)? onInputTap,
}) => MathKeyConfig(
  face: LatexFace(label),
  action: isTab
      ? MathKeyControllerAction(onTap ?? (_) {})
      : character != null
      ? MathKeyCharacterAction(character, onController: onTap)
      : onInputTap != null
      ? MathKeyFieldAction(onController: onTap ?? (_) {}, onInput: onInputTap)
      : MathKeyControllerAction(onTap ?? (_) {}),
  behavior: isTab ? MathKeyBehavior.tab : MathKeyBehavior.input,
  semanticLabel: semantic,
  alternates: alternates,
);

MathKeymapTranslation _translation(
  MathKeyConfig key, {
  String tabLabel = 'Basic',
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

MathKeymapTranslation _arrowTranslation(MathKeyBehavior behavior) =>
    _translation(
      MathKeyConfig(
        face: const LatexFace(''),
        semanticLabel: behavior.name,
        behavior: behavior,
      ),
    );

KeyBinding _actionRowKey(
  MathEditingController controller, {
  required bool backspace,
}) {
  final translation = translateMathLayout(MathKeyboardLayout.basic)!;
  final row = translation.actionRow;
  return backspace ? row[0] : row[1];
}

LayeredKeyboardEvent _event(
  KeyBinding key, {
  LayeredKeyboardEventType type = LayeredKeyboardEventType.keyTap,
  bool shifted = false,
  bool caps = false,
  KeyAlternate? alternate,
}) => LayeredKeyboardEvent(
  type: type,
  binding: key,
  layerName: 'test',
  isShifted: shifted,
  isCapsLocked: caps,
  alternate: alternate,
);

void main() {
  group('MathKeyDispatcher.handle', () {
    test('hosted tab key calls input.tab() and not onTap', () {
      final fallback = <String>[];
      final key = _config(
        r'\text{Tab}',
        semantic: 'Tab',
        isTab: true,
        onTap: (_) => fallback.add('onTap'),
      );
      final translation = _translation(key);
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      translation.dispatcher.handle(
        _event(_keyOf(translation)),
        controller: controller,
        input: input,
      );
      check(fallback).isEmpty;
      check(input.calls).deepEquals(<String>['tab']);
    });

    test(
      'character keys use typeCharacter, including uppercase alternates',
      () {
        final key = _config(
          'q',
          semantic: 'q',
          character: 'q',
          alternates: <MathKeyConfig>[
            _config('Q', semantic: 'Q', character: 'Q'),
          ],
        );
        final translation = _translation(key, tabLabel: 'abc', shiftable: true);
        final definition = _keyOf(translation);
        final controller = MathEditingController();
        final input = _FakeInput(controller);

        translation.dispatcher.handle(
          _event(definition),
          controller: controller,
          input: input,
        );
        translation.dispatcher.handle(
          _event(definition, shifted: true),
          controller: controller,
          input: input,
        );
        translation.dispatcher.handle(
          _event(definition, caps: true),
          controller: controller,
          input: input,
        );
        check(input.calls).deepEquals(<String>[
          'typeCharacter:q',
          'typeCharacter:Q',
          'typeCharacter:Q',
        ]);
      },
    );

    test('onInputTap is preferred over onTap when present', () {
      MathKeyboardInput? received;
      final onTapCalls = <String>[];
      final key = _config(
        r'\frac{a}{b}',
        semantic: 'Fraction',
        onTap: (_) => onTapCalls.add('onTap'),
        onInputTap: (input) => received = input,
      );
      final translation = _translation(key);
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      translation.dispatcher.handle(
        _event(_keyOf(translation)),
        controller: controller,
        input: input,
      );
      check(identical(received, input)).isTrue;
      check(onTapCalls).isEmpty;
    });

    test('a plain key falls back to onTap(controller) with a fake input', () {
      MathEditingController? received;
      final key = _config(
        r'\alpha',
        semantic: 'alpha',
        onTap: (controller) => received = controller,
      );
      final translation = _translation(key);
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      translation.dispatcher.handle(
        _event(_keyOf(translation)),
        controller: controller,
        input: input,
      );
      check(identical(received, controller)).isTrue;
      check(input.calls).isEmpty;
    });

    test('hosted onTap-only key is ignored during a transient edit', () {
      final controller = MathEditingController(initialLatex: 'x');
      final baseline = controller.value;
      check(ControllerHostBinding.of(controller).beginTransientEdit(baseline))
          .isTrue;
      var fallbacks = 0;
      final translation = _translation(
        _config('z', semantic: 'z', onTap: (_) => fallbacks++),
      );
      final input = _FakeInput(controller);

      translation.dispatcher.handle(
        _event(_keyOf(translation)),
        controller: controller,
        input: input,
      );

      check(fallbacks).equals(0);
      check(input.calls).isEmpty;
      check(controller.value).equals(baseline);
      check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
      ControllerHostBinding.of(controller).cancelTransientEdit();
    });

    test('standalone keys always use onTap(controller)', () {
      final calls = <String>[];
      final characterKey = _config(
        'x',
        semantic: 'x',
        character: 'x',
        onTap: (_) => calls.add('onTap'),
      );
      final translation = _translation(characterKey);
      final controller = MathEditingController();
      translation.dispatcher.handle(
        _event(_keyOf(translation)),
        controller: controller,
      );
      check(calls).deepEquals(<String>['onTap']);
    });

    test('standalone key, Enter and Backspace ignore a transient edit', () {
      final controller = MathEditingController(initialLatex: 'x');
      final baseline = controller.value;
      check(ControllerHostBinding.of(controller).beginTransientEdit(baseline))
          .isTrue;
      final calls = <String>[];
      final translation = _translation(
        _config('z', semantic: 'z', onTap: (_) => calls.add('onTap')),
      );
      final dispatcher = translateMathLayout(MathKeyboardLayout.basic)!
          .dispatcher;

      dispatcher.handle(_event(_keyOf(translation)), controller: controller);
      dispatcher.handle(
        _event(_actionRowKey(controller, backspace: false)),
        controller: controller,
        onSubmit: () => calls.add('onSubmit'),
      );
      dispatcher.handle(
        _event(_actionRowKey(controller, backspace: true)),
        controller: controller,
      );

      check(calls).isEmpty;
      check(controller.value).equals(baseline);
      check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
      check(controller.canUndo).isFalse;
      ControllerHostBinding.of(controller).cancelTransientEdit();
    });

    test('backspace uses input when hosted and the controller otherwise', () {
      final controller = MathEditingController(initialLatex: 'x');
      final input = _FakeInput(controller);
      final key = _actionRowKey(controller, backspace: true);
      final dispatcher = translateMathLayout(MathKeyboardLayout.basic)!
          .dispatcher;
      dispatcher.handle(_event(key), controller: controller, input: input);
      check(input.calls).deepEquals(<String>['backspace']);
      check(controller.latex).equals('x');

      dispatcher.handle(_event(key), controller: controller);
      check(controller.latex).isEmpty;
    });

    test('keyRepeat repeats Backspace but not ordinary custom keys', () {
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      final dispatcher = translateMathLayout(MathKeyboardLayout.basic)!
          .dispatcher;
      final translation = _translation(_config('x', semantic: 'x'));
      dispatcher.handle(
        _event(
          _actionRowKey(controller, backspace: true),
          type: LayeredKeyboardEventType.keyRepeat,
        ),
        controller: controller,
        input: input,
      );
      dispatcher.handle(
        _event(_keyOf(translation), type: LayeredKeyboardEventType.keyRepeat),
        controller: controller,
        input: input,
      );
      check(input.calls).deepEquals(<String>['backspace']);
    });

    test('arrow taps and repeats each move once through the hosted input', () {
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      final cases = <(MathKeyBehavior, KeyboardAction, TraversalDirection)>[
        (
          MathKeyBehavior.moveLeft,
          KeyboardAction.arrowLeft(),
          TraversalDirection.left,
        ),
        (
          MathKeyBehavior.moveRight,
          KeyboardAction.arrowRight(),
          TraversalDirection.right,
        ),
        (
          MathKeyBehavior.moveUp,
          KeyboardAction.arrowUp(),
          TraversalDirection.up,
        ),
        (
          MathKeyBehavior.moveDown,
          KeyboardAction.arrowDown(),
          TraversalDirection.down,
        ),
      ];
      for (final (behavior, action, direction) in cases) {
        input.calls.clear();
        final translation = _arrowTranslation(behavior);
        final definition = _keyOf(translation);
        check(definition.action).equals(action);
        for (final type in <LayeredKeyboardEventType>[
          LayeredKeyboardEventType.keyTap,
          LayeredKeyboardEventType.keyRepeat,
          LayeredKeyboardEventType.keyLongPress,
        ]) {
          translation.dispatcher.handle(
            _event(definition, type: type),
            controller: controller,
            input: input,
          );
        }
        check(input.calls).deepEquals(<String>[
          'move:$direction:false',
          'move:$direction:false',
        ]);
      }
    });

    test('standalone arrows use moveCursor and ignore longPress', () {
      final controller = MathEditingController(initialLatex: 'x+1');
      final translation = _arrowTranslation(MathKeyBehavior.moveLeft);
      final definition = _keyOf(translation);
      translation.dispatcher.handle(_event(definition), controller: controller);
      translation.dispatcher.handle(
        _event(definition, type: LayeredKeyboardEventType.keyRepeat),
        controller: controller,
      );
      translation.dispatcher.handle(
        _event(definition, type: LayeredKeyboardEventType.keyLongPress),
        controller: controller,
      );
      check(controller.selection.extent.offset).equals(1);
      check(controller.latex).equals('x+1');
    });

    test('enter submits through input or calls onSubmit standalone', () {
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      final dispatcher = translateMathLayout(MathKeyboardLayout.basic)!
          .dispatcher;
      final key = _actionRowKey(controller, backspace: false);
      var submitted = 0;
      dispatcher.handle(
        _event(key),
        controller: controller,
        input: input,
        onSubmit: () => submitted++,
      );
      check(input.calls).deepEquals(<String>['submit']);
      check(submitted).equals(0);
      dispatcher.handle(
        _event(key),
        controller: controller,
        onSubmit: () => submitted++,
      );
      check(submitted).equals(1);
    });

    test('keyDown and keyUp are ignored', () {
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      final translation = _translation(_config('x', semantic: 'x'));
      final dispatcher = translation.dispatcher;
      for (final type in <LayeredKeyboardEventType>[
        LayeredKeyboardEventType.keyDown,
        LayeredKeyboardEventType.keyUp,
      ]) {
        dispatcher.handle(
          _event(_actionRowKey(controller, backspace: true), type: type),
          controller: controller,
          input: input,
        );
        dispatcher.handle(
          _event(_keyOf(translation), type: type),
          controller: controller,
          input: input,
        );
      }
      check(input.calls).isEmpty;
    });

    test('longPress on a primary key runs exactly like a tap', () {
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      final translation = _translation(
        _config('x', semantic: 'x', character: 'x'),
      );
      final definition = _keyOf(translation);
      translation.dispatcher.handle(
        _event(definition, type: LayeredKeyboardEventType.keyLongPress),
        controller: controller,
        input: input,
      );
      check(input.calls).deepEquals(<String>['typeCharacter:x']);
    });

    test('longPress on Enter submits once without double-firing', () {
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      var submitted = 0;
      final key = _actionRowKey(controller, backspace: false);
      final dispatcher = translateMathLayout(MathKeyboardLayout.basic)!
          .dispatcher;
      dispatcher.handle(
        _event(key, type: LayeredKeyboardEventType.keyLongPress),
        controller: controller,
        input: input,
        onSubmit: () => submitted++,
      );
      check(input.calls).deepEquals(<String>['submit']);
      check(submitted).equals(0);

      dispatcher.handle(
        _event(key, type: LayeredKeyboardEventType.keyLongPress),
        controller: controller,
        onSubmit: () => submitted++,
      );
      check(submitted).equals(1);
    });

    test('longPress for an alternate id or Backspace emits nothing', () {
      final controller = MathEditingController(initialLatex: 'x');
      final input = _FakeInput(controller);
      final calls = <String>[];
      final key = _config(
        'a',
        semantic: 'a',
        alternates: <MathKeyConfig>[
          _config('A', semantic: 'A', onTap: (_) => calls.add('alternate')),
        ],
      );
      final translation = _translation(key, tabLabel: 'abc');
      final definition = _keyOf(translation);
      translation.dispatcher.handle(
        _event(
          definition,
          type: LayeredKeyboardEventType.keyLongPress,
          alternate: definition.alternates.first,
        ),
        controller: controller,
        input: input,
      );
      final dispatcher = translateMathLayout(MathKeyboardLayout.basic)!
          .dispatcher;
      dispatcher.handle(
        _event(
          _actionRowKey(controller, backspace: true),
          type: LayeredKeyboardEventType.keyLongPress,
        ),
        controller: controller,
        input: input,
      );
      check(calls).isEmpty;
      check(input.calls).isEmpty;
      check(controller.latex).equals('x');
    });

    test('a popup alternate runs its own config without uppercase swap', () {
      final calls = <String>[];
      final key = _config(
        'a',
        semantic: 'a',
        alternates: <MathKeyConfig>[
          _config(
            'A',
            semantic: 'A',
            character: 'A',
            onInputTap: (input) => calls.add('first'),
          ),
          _config(
            '9',
            semantic: '9',
            character: '9',
            onInputTap: (input) => calls.add('second'),
          ),
        ],
      );
      final translation = _translation(key, tabLabel: 'abc');
      final definition = _keyOf(translation);
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      translation.dispatcher.handle(
        _event(definition, shifted: true, alternate: definition.alternates[1]),
        controller: controller,
        input: input,
      );
      check(calls).isEmpty;
      check(input.calls).deepEquals(<String>['typeCharacter:9']);
      check((definition.action as NamedCustomAction).id).equals('math-key');
      check((definition.action as NamedCustomAction).data?['mathKeyId'])
          .equals('key:0.r0c0');
      check((definition.alternates[1].action as NamedCustomAction).id)
          .equals('math-key-alternate');
      check(
        (definition.alternates[1].action as NamedCustomAction)
            .data?['mathKeyId'],
      ).equals('alternate:0.r0c0:1');
    });

    test('stable ids preserve shifted and alternate dispatch after moves', () {
      final calls = <String>[];
      MathKeyConfig key(String source) => MathKeyConfig(
        face: const LatexFace('a'),
        semanticLabel: 'a',
        id: 'letter-a',
        shifted: MathKeyConfig(
          face: const LatexFace('A'),
          semanticLabel: 'A',
          action: MathKeyFieldAction(
            onController: (_) {},
            onInput: (input) => calls.add('$source-shifted'),
          ),
        ),
        alternates: <MathKeyConfig>[
          MathKeyConfig(
            face: const LatexFace('1'),
            semanticLabel: '1',
            action: MathKeyFieldAction(
              onController: (_) {},
              onInput: (input) => calls.add('$source-alternate'),
            ),
          ),
        ],
        action: MathKeyControllerAction((_) {}),
      );
      final first = _translation(
        key('first'),
        tabLabel: 'Letters',
        shiftable: true,
      );
      final secondLayout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Letters',
          id: '0',
          shiftable: true,
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[MathKeyConfig.gap()],
            <MathKeyConfig>[key('second')],
          ],
        ),
      ]);
      final second = translateMathLayout(secondLayout)!;
      final firstKey = _keyOf(first);
      final secondKey = bindingOf(second.rowsByLayer['Letters']![1].single)!;
      check((firstKey.action as NamedCustomAction).data?['mathKeyId'])
          .equals('key:0.letter-a');
      check((secondKey.action as NamedCustomAction).data?['mathKeyId'])
          .equals('key:0.letter-a');
      check(
        (secondKey.alternates.single.action as NamedCustomAction)
            .data?['mathKeyId'],
      ).equals('alternate:0.letter-a:0');

      final controller = MathEditingController();
      final input = _FakeInput(controller);
      first.dispatcher.handle(
        _event(firstKey, shifted: true),
        controller: controller,
        input: input,
      );
      second.dispatcher.handle(
        _event(secondKey, alternate: secondKey.alternates.single),
        controller: controller,
        input: input,
      );
      second.dispatcher.handle(
        _event(secondKey, shifted: true),
        controller: controller,
        input: input,
      );
      check(calls).deepEquals(<String>[
        'first-shifted',
        'second-alternate',
        'second-shifted',
      ]);
    });

    test('missing or unknown dispatch data is ignored without throwing', () {
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      var submitted = 0;
      final dispatcher = translateMathLayout(MathKeyboardLayout.basic)!
          .dispatcher;
      for (final id in <String>[
        '',
        'k:0:0:0',
        'key:0.r0c0',
        'alternate:0.r0c0:0',
        'garbage',
      ]) {
        final event = _event(KeyBinding(action: KeyboardAction.custom(id)));
        dispatcher.handle(
          event,
          controller: controller,
          input: input,
          onSubmit: () => submitted++,
        );
      }
      for (final dispatchId in <Object?>[
        null,
        42,
        'key:missing',
        'alternate:missing:0',
      ]) {
        dispatcher.handle(
          _event(
            KeyBinding(
              action: KeyboardAction.custom(
                'math-key',
                data: <String, Object?>{'mathKeyId': dispatchId},
              ),
            ),
          ),
          controller: controller,
          input: input,
          onSubmit: () => submitted++,
        );
      }
      for (final action in <KeyboardAction>[
        KeyboardAction.character('x'),
        KeyboardAction.tab(),
        KeyboardAction.shift(),
        KeyboardAction.noop(),
      ]) {
        dispatcher.handle(
          _event(KeyBinding(action: action)),
          controller: controller,
          input: input,
          onSubmit: () => submitted++,
        );
      }
      check(input.calls).isEmpty;
      check(submitted).equals(0);
    });

    test('every translated standard key and alternate handles safely', () {
      final layout = MathKeyboardLayout.standard;
      final translation = translateMathLayout(layout)!;
      final controller = MathEditingController();
      final input = _FakeInput(controller);
      for (final layer in translation.keymap.layers) {
        for (final key in layer.bindings.values) {
          translation.dispatcher.handle(
            _event(key),
            controller: controller,
            input: input,
          );
          for (final alternate in key.alternates) {
            translation.dispatcher.handle(
              _event(key, alternate: alternate),
              controller: controller,
              input: input,
            );
          }
        }
      }
      check(input.calls, because: 'recorded sink calls').isNotEmpty;
    });
  });
}
