/// Hardware-key bindings for matrix grid edits.
///
/// `Ctrl/Cmd+Enter` adds a row, `Ctrl/Cmd+Shift+Enter` removes one, `Ctrl/Cmd+,`
/// adds a column and `Ctrl/Cmd+.` removes one. `Ctrl/Cmd+ArrowRight` and
/// `Ctrl/Cmd+ArrowLeft` jump to the next/previous cell through
/// `MatrixEditing.nextCell`/`previousCell`. `Tab` is deliberately not bound
/// here: it keeps its meaning of jumping to the next empty placeholder.
/// The map is layered on top of the default and command-mode maps by
/// `MathField`, and the actions are merged into its `Actions` map.
library;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart'
    show
        Action,
        CallbackAction,
        Intent,
        ShortcutActivator,
        SingleActivator,
        VoidCallback;

import 'math_shortcuts.dart' show MathIntent, ShortcutMap;

/// Adds a row to the matrix containing the caret.
class MathAddMatrixRowIntent extends MathIntent {
  /// Creates an add-row intent.
  const MathAddMatrixRowIntent();
}

/// Removes the caret's row from its matrix.
class MathRemoveMatrixRowIntent extends MathIntent {
  /// Creates a remove-row intent.
  const MathRemoveMatrixRowIntent();
}

/// Adds a column to the matrix containing the caret.
class MathAddMatrixColumnIntent extends MathIntent {
  /// Creates an add-column intent.
  const MathAddMatrixColumnIntent();
}

/// Removes the caret's column from its matrix.
class MathRemoveMatrixColumnIntent extends MathIntent {
  /// Creates a remove-column intent.
  const MathRemoveMatrixColumnIntent();
}

/// Moves the caret to the next cell of its matrix.
class MathNextMatrixCellIntent extends MathIntent {
  /// Creates a next-cell intent.
  const MathNextMatrixCellIntent();
}

/// Moves the caret to the previous cell of its matrix.
class MathPreviousMatrixCellIntent extends MathIntent {
  /// Creates a previous-cell intent.
  const MathPreviousMatrixCellIntent();
}

/// The key-to-intent map for the matrix shortcuts, for both `Ctrl` and `Cmd`.
ShortcutMap matrixShortcuts() => Map.unmodifiable(<ShortcutActivator, Intent>{
  const SingleActivator(LogicalKeyboardKey.enter, control: true):
      const MathAddMatrixRowIntent(),
  const SingleActivator(LogicalKeyboardKey.enter, meta: true):
      const MathAddMatrixRowIntent(),
  const SingleActivator(LogicalKeyboardKey.numpadEnter, control: true):
      const MathAddMatrixRowIntent(),
  const SingleActivator(LogicalKeyboardKey.numpadEnter, meta: true):
      const MathAddMatrixRowIntent(),
  const SingleActivator(LogicalKeyboardKey.enter, control: true, shift: true):
      const MathRemoveMatrixRowIntent(),
  const SingleActivator(LogicalKeyboardKey.enter, meta: true, shift: true):
      const MathRemoveMatrixRowIntent(),
  const SingleActivator(
    LogicalKeyboardKey.numpadEnter,
    control: true,
    shift: true,
  ): const MathRemoveMatrixRowIntent(),
  const SingleActivator(
    LogicalKeyboardKey.numpadEnter,
    meta: true,
    shift: true,
  ): const MathRemoveMatrixRowIntent(),
  const SingleActivator(LogicalKeyboardKey.comma, control: true):
      const MathAddMatrixColumnIntent(),
  const SingleActivator(LogicalKeyboardKey.comma, meta: true):
      const MathAddMatrixColumnIntent(),
  const SingleActivator(LogicalKeyboardKey.period, control: true):
      const MathRemoveMatrixColumnIntent(),
  const SingleActivator(LogicalKeyboardKey.period, meta: true):
      const MathRemoveMatrixColumnIntent(),
  const SingleActivator(LogicalKeyboardKey.arrowRight, control: true):
      const MathNextMatrixCellIntent(),
  const SingleActivator(LogicalKeyboardKey.arrowRight, meta: true):
      const MathNextMatrixCellIntent(),
  const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true):
      const MathPreviousMatrixCellIntent(),
  const SingleActivator(LogicalKeyboardKey.arrowLeft, meta: true):
      const MathPreviousMatrixCellIntent(),
});

/// Builds the [Action]s backing [matrixShortcuts].
///
/// The callbacks are supplied by `MathField`, which already owns the
/// controller; keeping them explicit avoids a dependency on the input facade.
Map<Type, Action<Intent>> matrixInputActions({
  required VoidCallback onAddRow,
  required VoidCallback onRemoveRow,
  required VoidCallback onAddColumn,
  required VoidCallback onRemoveColumn,
  required VoidCallback onNextCell,
  required VoidCallback onPreviousCell,
}) => <Type, Action<Intent>>{
  MathAddMatrixRowIntent: CallbackAction<MathAddMatrixRowIntent>(
    onInvoke: (intent) {
      onAddRow();
      return null;
    },
  ),
  MathRemoveMatrixRowIntent: CallbackAction<MathRemoveMatrixRowIntent>(
    onInvoke: (intent) {
      onRemoveRow();
      return null;
    },
  ),
  MathAddMatrixColumnIntent: CallbackAction<MathAddMatrixColumnIntent>(
    onInvoke: (intent) {
      onAddColumn();
      return null;
    },
  ),
  MathRemoveMatrixColumnIntent: CallbackAction<MathRemoveMatrixColumnIntent>(
    onInvoke: (intent) {
      onRemoveColumn();
      return null;
    },
  ),
  MathNextMatrixCellIntent: CallbackAction<MathNextMatrixCellIntent>(
    onInvoke: (intent) {
      onNextCell();
      return null;
    },
  ),
  MathPreviousMatrixCellIntent: CallbackAction<MathPreviousMatrixCellIntent>(
    onInvoke: (intent) {
      onPreviousCell();
      return null;
    },
  ),
};
