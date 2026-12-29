/// Registers the [Action]s that back the hardware shortcuts.
///
/// [mathInputActions] returns the map consumed by an `Actions` widget; every
/// action forwards to a [MathInputDelegate] rather than reaching into a widget,
/// which keeps the bindings straightforward to unit test.
library;

import 'package:flutter/widgets.dart'
    show Action, BuildContext, ContextAction, Intent, TraversalDirection;
import 'package:math_editor_core/editor_internals.dart' show verticalCandidates;

import '../controller/math_editing_controller.dart' show ControllerHostBinding;
import 'math_input_facade.dart';
import 'math_shortcuts.dart';

/// A [ContextAction] that forwards an intent to a typed callback.
///
/// [isEnabled] receives the concrete intent so context-dependent keys (such as
/// Up/Down at an edge) can report themselves as unavailable. A disabled action
/// makes `Shortcuts` return `KeyEventResult.ignored`, which lets an ancestor
/// `Shortcuts` handle the key.
class _DelegateAction<T extends MathIntent> extends ContextAction<T> {
  /// Creates an action invoking [handler] with the intent and build context.
  _DelegateAction(this._handler, {bool Function(T intent)? isEnabled})
    : _isEnabled = isEnabled ?? _alwaysEnabled;

  final void Function(T intent, BuildContext? context) _handler;
  final bool Function(T intent) _isEnabled;

  static bool _alwaysEnabled(MathIntent intent) => true;

  @override
  bool isEnabled(T intent, [BuildContext? context]) => _isEnabled(intent);

  @override
  bool consumesKey(T intent) => isEnabled(intent);

  @override
  Object? invoke(T intent, [BuildContext? context]) {
    if (!isEnabled(intent, context)) return null;
    _handler(intent, context);
    return null;
  }
}

/// Whether a movement intent has a real target.
///
/// Up/Down at the top/bottom edge have no target, so the action is disabled and
/// the key reaches ancestor shortcuts. Left/Right always stay enabled; inside a
/// command buffer Up/Down move the suggestion highlight rather than the caret,
/// so they remain available there too.
bool _canMove(MathMoveIntent intent, MathInputDelegate delegate) {
  if (delegate.hasTransientInput || delegate.hasCommandBuffer) return true;
  final direction = intent.direction;
  if (direction != TraversalDirection.up &&
      direction != TraversalDirection.down) {
    return true;
  }
  final controller = delegate.controller;
  final hasTarget = () {
    final binding = ControllerHostBinding.of(controller);
    if (binding.hasGeometry) {
      return binding.canMoveVertically(
        controller.selection.extent,
        up: direction == TraversalDirection.up,
      );
    }
    return verticalCandidates(
      controller.document,
      controller.selection.extent,
      up: direction == TraversalDirection.up,
    ).isNotEmpty;
  }();
  // A host expression list can ask the field to report the edge event; without
  // that callback the key keeps reaching ancestor shortcuts.
  return hasTarget || delegate.onBoundary != null;
}

/// Builds the `Actions` map for the hardware bindings in [mathShortcuts].
///
/// The returned map is keyed by intent type, so descendant `Actions` widgets can
/// override individual bindings (the smart-input layer does this for the
/// structural keys).
Map<Type, Action<Intent>> mathInputActions(MathInputDelegate delegate) {
  return <Type, Action<Intent>>{
    MathCopyIntent: _DelegateAction<MathCopyIntent>(
      (intent, context) => delegate.copy(),
    ),
    MathPasteIntent: _DelegateAction<MathPasteIntent>(
      (intent, context) => delegate.paste(),
    ),
    MathCutIntent: _DelegateAction<MathCutIntent>(
      (intent, context) => delegate.cut(),
    ),
    MathUndoIntent: _DelegateAction<MathUndoIntent>(
      (intent, context) => delegate.undo(),
      isEnabled: (intent) =>
          delegate.hasTransientInput || delegate.controller.canUndo,
    ),
    MathRedoIntent: _DelegateAction<MathRedoIntent>(
      (intent, context) => delegate.redo(),
      isEnabled: (intent) =>
          delegate.hasTransientInput || delegate.controller.canRedo,
    ),
    MathSelectAllIntent: _DelegateAction<MathSelectAllIntent>(
      (intent, context) => delegate.selectAll(),
    ),
    MathMoveIntent: _DelegateAction<MathMoveIntent>(
      (intent, context) =>
          delegate.move(intent.direction, extend: intent.extend),
      isEnabled: (intent) => _canMove(intent, delegate),
    ),
    MathHomeIntent: _DelegateAction<MathHomeIntent>(
      (intent, context) => delegate.moveToStart(extend: intent.extend),
    ),
    MathEndIntent: _DelegateAction<MathEndIntent>(
      (intent, context) => delegate.moveToEnd(extend: intent.extend),
    ),
    MathTabIntent: _DelegateAction<MathTabIntent>((intent, context) {
      if (delegate.tab(backward: intent.backward) || context == null) return;
      if (intent.backward) {
        delegate.focusPrevious(context);
      } else {
        delegate.focusNext(context);
      }
    }),
    MathSubmitIntent: _DelegateAction<MathSubmitIntent>(
      (intent, context) => delegate.submit(),
      // With no submit callback and no open buffer the field does
      // nothing on Enter, so the key must reach an ancestor Shortcuts.
      isEnabled: (intent) =>
          delegate.hasTransientInput ||
          delegate.onSubmit != null ||
          delegate.hasCommandBuffer,
    ),
    MathCancelCommandIntent: _DelegateAction<MathCancelCommandIntent>(
      (intent, context) => delegate.cancelCommand(),
      isEnabled: (intent) =>
          delegate.hasTransientInput || delegate.hasCommandBuffer,
    ),
    MathInsertCharacterIntent: _DelegateAction<MathInsertCharacterIntent>(
      (intent, context) => delegate.insertCharacter(intent.character),
    ),
    MathBackspaceIntent: _DelegateAction<MathBackspaceIntent>(
      (intent, context) => delegate.backspace(),
    ),
    MathDeleteIntent: _DelegateAction<MathDeleteIntent>(
      (intent, context) => delegate.delete(),
    ),
    MathDeleteToSlotStartIntent: _DelegateAction<MathDeleteToSlotStartIntent>(
      (intent, context) => delegate.deleteToSlotStart(),
    ),
    MathDeleteToSlotEndIntent: _DelegateAction<MathDeleteToSlotEndIntent>(
      (intent, context) => delegate.deleteToSlotEnd(),
    ),
    MathDocumentHomeIntent: _DelegateAction<MathDocumentHomeIntent>(
      (intent, context) => delegate.moveToDocumentStart(extend: intent.extend),
    ),
    MathDocumentEndIntent: _DelegateAction<MathDocumentEndIntent>(
      (intent, context) => delegate.moveToDocumentEnd(extend: intent.extend),
    ),
  };
}
