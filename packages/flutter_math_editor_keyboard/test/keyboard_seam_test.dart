/// Keyboard seam: one resolved action, one executor, one controller
/// adapter, and one shared definition per shared preset key.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/controller_keyboard_input.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_action.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';

import 'package:flutter_math_editor_keyboard/src/math_keyboard_strings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathPosition, MathSelection;

/// A hand-written fake sink that records every call.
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

MathKeyConfig _input(MathKeyAction action) =>
    MathKeyConfig(face: const LatexFace('x'), action: action);

void main() {
  group('resolveMathKeyAction', () {
    test('a hosted input key runs its declared action shape', () {
      final character = _input(const MathKeyCharacterAction('a'));
      final characterAction = resolveMathKeyAction(character, hosted: true);
      check(characterAction).isA<ResolvedMathKeyCharacterAction>();
      check((characterAction as ResolvedMathKeyCharacterAction).character)
          .equals('a');

      final sinkOnly = _input(
        MathKeyFieldAction(
          onController: (MathEditingController _) {},
          onInput: (MathKeyboardInput _) {},
        ),
      );
      check(resolveMathKeyAction(sinkOnly, hosted: true))
          .isA<ResolvedMathKeyInputCallbackAction>();

      final fallback = _input(MathKeyControllerAction((_) {}));
      final fallbackAction = resolveMathKeyAction(fallback, hosted: true);
      check(fallbackAction).isA<ResolvedMathKeyControllerCallbackAction>();
      check(
        (fallbackAction as ResolvedMathKeyControllerCallbackAction)
            .guardTransientEdit,
      ).isTrue;
    });

    test('standalone input keys keep their controller handler', () {
      var taps = 0;
      final config = _input(
        MathKeyCharacterAction(
          'a',
          onController: (MathEditingController _) => taps++,
        ),
      );
      final action = resolveMathKeyAction(config, hosted: false);
      check(action).isA<ResolvedMathKeyControllerCallbackAction>();
      check(
        (action as ResolvedMathKeyControllerCallbackAction).guardTransientEdit,
      ).isFalse;
      final controller = MathEditingController();
      executeResolvedMathKeyAction(
        action,
        controller: controller,
        input: _FakeInput(controller),
      );
      check(taps).equals(1);
    });

    test('a standalone character action defaults to insertSymbol', () {
      final controller = MathEditingController();
      final action = resolveMathKeyAction(
        _input(const MathKeyCharacterAction('+')),
        hosted: false,
      );
      executeResolvedMathKeyAction(
        action,
        controller: controller,
        input: _FakeInput(controller),
      );
      check(controller.latex).equals('+');
    });

    test('behaviour actions resolve to one semantic variant', () {
      final cases = <MathKeyBehavior, void Function(ResolvedMathKeyAction)>{
        MathKeyBehavior.gap: (action) =>
            check(action).isA<ResolvedMathKeyNoopAction>(),
        MathKeyBehavior.shift: (action) =>
            check(action).isA<ResolvedMathKeyNoopAction>(),
        MathKeyBehavior.backspace: (action) =>
            check(action).isA<ResolvedMathKeyBackspaceAction>(),
        MathKeyBehavior.enter: (action) =>
            check(action).isA<ResolvedMathKeyEnterAction>(),
        MathKeyBehavior.moveLeft: (action) =>
            check(action).isA<ResolvedMathKeyMoveAction>(),
        MathKeyBehavior.moveRight: (action) =>
            check(action).isA<ResolvedMathKeyMoveAction>(),
        MathKeyBehavior.moveUp: (action) =>
            check(action).isA<ResolvedMathKeyMoveAction>(),
        MathKeyBehavior.moveDown: (action) =>
            check(action).isA<ResolvedMathKeyMoveAction>(),
      };
      for (final entry in cases.entries) {
        final config = MathKeyConfig(
          face: const LatexFace(''),
          behavior: entry.key,
        );
        entry.value(resolveMathKeyAction(config, hosted: true));
      }
    });

    test('hosted Tab uses the field sink; standalone keeps onController', () {
      var taps = 0;
      final config = MathKeyConfig(
        face: const LatexFace(''),
        action: MathKeyFieldAction(
          onController: (MathEditingController _) => taps++,
          onInput: (MathKeyboardInput _) {},
        ),
        behavior: MathKeyBehavior.tab,
      );
      check(resolveMathKeyAction(config, hosted: true))
          .isA<ResolvedMathKeyTabAction>();
      final standalone = resolveMathKeyAction(config, hosted: false);
      check(standalone).isA<ResolvedMathKeyControllerCallbackAction>();
      final controller = MathEditingController();
      executeResolvedMathKeyAction(
        standalone,
        controller: controller,
        input: _FakeInput(controller),
      );
      check(taps).equals(1);
    });
  });

  group('executeResolvedMathKeyAction', () {
    test('routes every semantic action to the one sink', () {
      final controller = MathEditingController();
      final sink = _FakeInput(controller);

      executeResolvedMathKeyAction(
        const ResolvedMathKeyBackspaceAction(),
        controller: controller,
        input: sink,
      );
      executeResolvedMathKeyAction(
        const ResolvedMathKeyEnterAction(),
        controller: controller,
        input: sink,
      );
      executeResolvedMathKeyAction(
        const ResolvedMathKeyTabAction(),
        controller: controller,
        input: sink,
      );
      executeResolvedMathKeyAction(
        const ResolvedMathKeyMoveAction(TraversalDirection.left),
        controller: controller,
        input: sink,
      );
      executeResolvedMathKeyAction(
        const ResolvedMathKeyCharacterAction('a'),
        controller: controller,
        input: sink,
      );
      executeResolvedMathKeyAction(
        const ResolvedMathKeyInputCallbackAction(_fakeSinkCallback),
        controller: controller,
        input: sink,
      );

      check(sink.calls).deepEquals(<String>[
        'backspace',
        'submit',
        'tab',
        'move:TraversalDirection.left:false',
        'typeCharacter:a',
        'callback',
      ]);
    });

    test('a controller callback runs with the active controller', () {
      final controller = MathEditingController();
      final seen = <MathEditingController>[];
      final action = ResolvedMathKeyControllerCallbackAction(seen.add);
      executeResolvedMathKeyAction(
        action,
        controller: controller,
        input: _FakeInput(controller),
      );
      check(identical(seen.single, controller)).isTrue;
    });
  });

  group('ControllerKeyboardInput', () {
    test('drives the controller through the shared input interface', () {
      final controller = MathEditingController();
      final input = ControllerKeyboardInput(controller);

      input.typeCharacter('x');
      check(controller.latex).equals('x');
      input.insertScript(superscript: true);
      check(controller.latex).equals('x^{}');
      input.insertFraction();
      check(controller.latex).contains(r'\frac');
      input.insertRadical();
      check(controller.latex).contains(r'\sqrt');
      input.insertSymbol('+');
      check(controller.latex).contains('+');
    });

    test('template and matrix insertion use the controller id namespace', () {
      final controller = MathEditingController();
      final input = ControllerKeyboardInput(controller);

      input.insertTemplate(r'\frac{a}{b}');
      check(controller.document.root.children.single).isA<FractionNode>();
      input.insertMatrix('pmatrix');
      check(controller.latex).contains(r'\begin{pmatrix}');
    });

    test('submit uses the standalone callback; tab and backspace edit', () {
      final controller = MathEditingController(initialLatex: 'ab');
      var submits = 0;
      final input = ControllerKeyboardInput(
        controller,
        onSubmit: () => submits++,
      );

      input.submit();
      check(submits).equals(1);

      controller.selection = MathSelection.collapsed(MathPosition(offset: 2));
      input.backspace();
      check(controller.latex).equals('a');

      final before = controller.selection;
      input.tab();
      check(controller.selection).equals(before);
    });
  });

  group('shipped presets', () {
    test('every input key resolves to a character or explicit handler', () {
      void walk(MathKeyConfig config, String where) {
        if (config.behavior == MathKeyBehavior.input) {
          final hosted = resolveMathKeyAction(config, hosted: true);
          switch (config.action!) {
            case MathKeyCharacterAction(:final character):
              check(
                hosted,
                because: where,
              ).isA<ResolvedMathKeyCharacterAction>();
              check(
                (hosted as ResolvedMathKeyCharacterAction).character,
                because: where,
              ).equals(character);
            case MathKeyFieldAction():
              check(
                hosted,
                because: where,
              ).isA<ResolvedMathKeyInputCallbackAction>();
            case MathKeyControllerAction():
              check(
                hosted,
                because: where,
              ).isA<ResolvedMathKeyControllerCallbackAction>();
            // The keyboard widget itself shows the other page.
            case _:
              check(hosted, because: where).isA<ResolvedMathKeyNoopAction>();
              return;
          }
          check(
            resolveMathKeyAction(config, hosted: false),
            because: where,
          ).isA<ResolvedMathKeyControllerCallbackAction>();
        }
        for (var i = 0; i < config.alternates.length; i++) {
          walk(config.alternates[i], '$where[alt $i]');
        }
      }

      for (final tab in MathKeyboardLayout.standard.tabs) {
        for (var row = 0; row < tab.rows.length; row++) {
          for (var col = 0; col < tab.rows[row].length; col++) {
            walk(tab.rows[row][col], '${tab.id}.$row.$col');
          }
        }
      }
    });

    test('shared keys are one instance across tabs', () {
      MathKeyConfig find(String tabId, String keyId) {
        final tab = MathKeyboardLayout.standard.tabs.singleWhere(
          (tab) => tab.id == tabId,
        );
        return tab.rows
            .expand((row) => row)
            .singleWhere((config) => config.id == keyId);
      }

      check(find('fx', 'page-123')).identicalTo(find('abc', 'page-123'));
      check(find('123', 'page-fx')).identicalTo(find('greek', 'page-fx'));
      check(find('123', 'page-abc')).identicalTo(find('fx', 'page-abc'));
      check(find('123', 'text')).identicalTo(find('greek', 'text'));
      check(find('123', 'backspace')).identicalTo(find('fx', 'backspace'));
      check(find('abc', 'backspace')).identicalTo(find('greek', 'backspace'));
      check(find('123', 'enter')).identicalTo(find('fx', 'enter'));
      check(find('abc', 'enter')).identicalTo(find('greek', 'enter'));
      check(find('123', 'left')).identicalTo(find('greek', 'left'));
      check(find('123', 'right')).identicalTo(find('greek', 'right'));
      check(find('123', 'up')).identicalTo(find('fx', 'up'));
      check(find('123', 'down')).identicalTo(find('fx', 'down'));
      check(find('abc', 'lparen')).identicalTo(find('greek', 'lparen'));
    });
  });

  group('MathKeyboardStrings', () {
    test('shared ids resolve to the shipped labels', () {
      const strings = MathKeyboardStrings.standard;
      check(strings.label('key.sum')).equals('Sum');
      check(strings.label('key.integral')).equals('Integral');
      check(strings.label('key.power')).equals('Power');
      check(strings.label('key.lparen')).equals('Left parenthesis');
      check(strings.label('tab.123')).equals('Numbers and operators');
    });

    test('a missing id asserts in debug builds', () {
      check(
        () => const MathKeyboardStrings(<String, String>{}).label('missing'),
      ).throws<AssertionError>();
    });
  });
}

void _fakeSinkCallback(MathKeyboardInput input) {
  (input as _FakeInput).calls.add('callback');
}
