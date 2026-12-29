/// One internal executable math-key action and the resolver that chooses it.
///
/// A [MathKeyConfig] declares one public [MathKeyAction]; resolution projects
/// it onto the exact operation this event runs, so the dispatcher never has to
/// branch on the public action shape. Every action runs through
/// [executeResolvedMathKeyAction]; a standalone keyboard uses
/// [ControllerKeyboardInput] as its sink so it takes the same path as a hosted
/// one.
library;

import 'package:flutter/widgets.dart' show TraversalDirection;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, MathKeyboardInput;
import 'package:flutter_math_editor/editor_internals.dart'
    show ControllerHostBinding;

import 'math_key_config.dart'
    show
        FutureMathKeyAction,
        MathKeyAction,
        MathKeyBehavior,
        MathKeyCharacterAction,
        MathKeyConfig,
        MathKeyControllerAction,
        MathKeyFieldAction,
        MathKeyShowTabAction,
        MathKeyShowTextKeyboardAction;

/// A resolved math-key action.
///
/// This is a library-internal projection of a [MathKeyConfig]; it is
/// deliberately distinct from the public [MathKeyAction] so the public model
/// stays declarative.
sealed class ResolvedMathKeyAction {
  const ResolvedMathKeyAction();
}

/// A key that deliberately does nothing (gap or Shift modifier).
final class ResolvedMathKeyNoopAction extends ResolvedMathKeyAction {
  /// Creates a no-op action.
  const ResolvedMathKeyNoopAction();
}

/// Delete backward.
final class ResolvedMathKeyBackspaceAction extends ResolvedMathKeyAction {
  /// Creates a backspace action.
  const ResolvedMathKeyBackspaceAction();
}

/// Submit the field.
final class ResolvedMathKeyEnterAction extends ResolvedMathKeyAction {
  /// Creates an enter action.
  const ResolvedMathKeyEnterAction();
}

/// Commit a buffer, jump placeholder, or move focus.
final class ResolvedMathKeyTabAction extends ResolvedMathKeyAction {
  /// Creates a tab action.
  const ResolvedMathKeyTabAction();
}

/// Caret or suggestion-highlight movement.
final class ResolvedMathKeyMoveAction extends ResolvedMathKeyAction {
  /// Creates a move action.
  const ResolvedMathKeyMoveAction(this.direction, {this.extend = false});

  /// Direction to move.
  final TraversalDirection direction;

  /// Whether to extend the selection instead of moving the caret.
  final bool extend;
}

/// Type one printable character through the field's character path.
final class ResolvedMathKeyCharacterAction extends ResolvedMathKeyAction {
  /// Creates a character action.
  const ResolvedMathKeyCharacterAction(this.character);

  /// The character to type.
  final String character;
}

/// Run a hosted-sink handler.
final class ResolvedMathKeyInputCallbackAction extends ResolvedMathKeyAction {
  /// Creates a sink-callback action.
  const ResolvedMathKeyInputCallbackAction(this.callback);

  /// The handler.
  final void Function(MathKeyboardInput input) callback;
}

/// Run a controller handler (the standalone path or a custom fallback).
final class ResolvedMathKeyControllerCallbackAction
    extends ResolvedMathKeyAction {
  /// Creates a controller-callback action.
  const ResolvedMathKeyControllerCallbackAction(
    this.callback, {
    this.guardTransientEdit = false,
  });

  /// The handler.
  final void Function(MathEditingController controller) callback;

  /// Whether a hosted keyboard must skip the handler while a raw-source
  /// transaction owns the controller.
  final bool guardTransientEdit;
}

/// The controller-side operation of [action], used by standalone dispatch.
void Function(MathEditingController)? _controllerSideOf(MathKeyAction action) =>
    switch (action) {
      MathKeyCharacterAction(:final character, :final onController) =>
        onController ?? (controller) => controller.insertSymbol(character),
      MathKeyFieldAction(:final onController) => onController,
      MathKeyControllerAction(:final onTap) => onTap,
      // The keyboard itself changes what it shows; the document stays.
      MathKeyShowTabAction() ||
      MathKeyShowTextKeyboardAction() ||
      FutureMathKeyAction() => null,
    };

/// Resolves [config] to the one action that should run for this event.
///
/// [hosted] is true when a field supplied a [MathKeyboardInput]. A hosted input
/// key runs its field-side action; a standalone one runs the controller side.
/// Tab is special: a hosted tab must go through the field so an exhausted
/// placeholder moves focus.
ResolvedMathKeyAction resolveMathKeyAction(
  MathKeyConfig config, {
  required bool hosted,
}) {
  switch (config.behavior) {
    case MathKeyBehavior.gap:
    case MathKeyBehavior.shift:
      return const ResolvedMathKeyNoopAction();
    case MathKeyBehavior.backspace:
      return const ResolvedMathKeyBackspaceAction();
    case MathKeyBehavior.enter:
      return const ResolvedMathKeyEnterAction();
    case MathKeyBehavior.tab:
      return hosted
          ? const ResolvedMathKeyTabAction()
          : ResolvedMathKeyControllerCallbackAction(
              _controllerSideOf(config.action!)!,
            );
    case MathKeyBehavior.moveLeft:
      return const ResolvedMathKeyMoveAction(TraversalDirection.left);
    case MathKeyBehavior.moveRight:
      return const ResolvedMathKeyMoveAction(TraversalDirection.right);
    case MathKeyBehavior.moveUp:
      return const ResolvedMathKeyMoveAction(TraversalDirection.up);
    case MathKeyBehavior.moveDown:
      return const ResolvedMathKeyMoveAction(TraversalDirection.down);
    case MathKeyBehavior.input:
      final action = config.action!;
      if (action is MathKeyShowTabAction ||
          action is MathKeyShowTextKeyboardAction) {
        return const ResolvedMathKeyNoopAction();
      }
      if (!hosted) {
        return ResolvedMathKeyControllerCallbackAction(
          _controllerSideOf(action)!,
        );
      }
      return switch (action) {
        MathKeyCharacterAction(:final character) =>
          ResolvedMathKeyCharacterAction(character),
        MathKeyFieldAction(:final onInput) =>
          ResolvedMathKeyInputCallbackAction(onInput),
        MathKeyControllerAction(:final onTap) =>
          ResolvedMathKeyControllerCallbackAction(
            onTap,
            guardTransientEdit: true,
          ),
        MathKeyShowTabAction() ||
        MathKeyShowTextKeyboardAction() ||
        FutureMathKeyAction() => const ResolvedMathKeyNoopAction(),
      };
    default:
      return const ResolvedMathKeyNoopAction();
  }
}

/// Runs one resolved [action] through the single math-key executor.
///
/// [input] is never null: a standalone keyboard passes a
/// `ControllerKeyboardInput`, so both modes share this switch.
void executeResolvedMathKeyAction(
  ResolvedMathKeyAction action, {
  required MathEditingController controller,
  required MathKeyboardInput input,
}) {
  switch (action) {
    case ResolvedMathKeyNoopAction():
      return;
    case ResolvedMathKeyBackspaceAction():
      input.backspace();
      return;
    case ResolvedMathKeyEnterAction():
      input.submit();
      return;
    case ResolvedMathKeyTabAction():
      input.tab();
      return;
    case ResolvedMathKeyMoveAction(:final direction, :final extend):
      input.move(direction, extend: extend);
      return;
    case ResolvedMathKeyCharacterAction(:final character):
      input.typeCharacter(character);
      return;
    case ResolvedMathKeyInputCallbackAction(:final callback):
      callback(input);
      return;
    case ResolvedMathKeyControllerCallbackAction(
      :final callback,
      :final guardTransientEdit,
    ):
      if (guardTransientEdit &&
          ControllerHostBinding.of(controller).hasTransientEdit) {
        return;
      }
      callback(controller);
      return;
  }
}
