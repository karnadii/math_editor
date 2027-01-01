/// Hardware-keyboard bindings for the math field.
///
/// [mathShortcuts] builds the `Map<ShortcutActivator, Intent>` consumed by a
/// `Shortcuts` widget. Both control- and meta-based variants are emitted for
/// every command binding on Apple platforms so the same map works with `Ctrl`
/// on Windows/Linux and `Cmd` on macOS. The matching `Actions` map lives in
/// `math_actions.dart`.
library;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart'
    show Intent, ShortcutActivator, SingleActivator, TraversalDirection;

/// A key-to-intent map accepted by `Shortcuts.shortcuts`.
typedef ShortcutMap = Map<ShortcutActivator, Intent>;

/// Base class for intents produced by [mathShortcuts].
abstract class MathIntent extends Intent {
  /// Creates a math intent.
  const MathIntent();
}

/// Copies the current selection as LaTeX.
class MathCopyIntent extends MathIntent {
  /// Creates a copy intent.
  const MathCopyIntent();
}

/// Pastes LaTeX from the clipboard at the caret.
class MathPasteIntent extends MathIntent {
  /// Creates a paste intent.
  const MathPasteIntent();
}

/// Delegates a web native paste chord (`Cmd+V` on Apple, `Ctrl+V` elsewhere)
/// to the browser's `<input>` paste event instead of calling
/// `Clipboard.getData`.
class MathWebNativePasteIntent extends MathIntent {
  /// Creates a web native-paste intent.
  const MathWebNativePasteIntent();
}

/// Copies the current selection and then deletes it.
class MathCutIntent extends MathIntent {
  /// Creates a cut intent.
  const MathCutIntent();
}

/// Restores the most recently undone editor snapshot.
class MathUndoIntent extends MathIntent {
  /// Creates an undo intent.
  const MathUndoIntent();
}

/// Reapplies the most recently undone edit.
class MathRedoIntent extends MathIntent {
  /// Creates a redo intent.
  const MathRedoIntent();
}

/// Selects every node in the root slot.
class MathSelectAllIntent extends MathIntent {
  /// Creates a select-all intent.
  const MathSelectAllIntent();
}

/// Moves the caret one step in [direction], optionally [extend]ing selection.
class MathMoveIntent extends MathIntent {
  /// Creates a move intent for [direction].
  const MathMoveIntent(this.direction, {this.extend = false});

  /// The direction to move the caret.
  final TraversalDirection direction;

  /// Whether the selection end moves while the base stays put.
  final bool extend;
}

/// Moves the caret to the start of its current slot.
class MathHomeIntent extends MathIntent {
  /// Creates a Home intent.
  const MathHomeIntent({this.extend = false});

  /// Whether the selection end moves while the base stays put.
  final bool extend;
}

/// Moves the caret to the end of its current slot.
class MathEndIntent extends MathIntent {
  /// Creates an End intent.
  const MathEndIntent({this.extend = false});

  /// Whether the selection end moves while the base stays put.
  final bool extend;
}

/// Jumps to a placeholder or exits a structure, falling back to focus travel.
class MathTabIntent extends MathIntent {
  /// Creates a Tab intent.
  const MathTabIntent({this.backward = false});

  /// Whether this is Shift+Tab and should navigate/focus backwards.
  final bool backward;
}

/// Submits the current expression.
class MathSubmitIntent extends MathIntent {
  /// Creates a submit intent.
  const MathSubmitIntent();
}

/// Cancels the active inline command buffer.
class MathCancelCommandIntent extends MathIntent {
  /// Creates a cancel-command intent.
  const MathCancelCommandIntent();
}

/// Inserts a single printable [character], applying smart rules when
/// the character is structural (`/`, `^`, `_`, delimiters, closers).
class MathInsertCharacterIntent extends MathIntent {
  /// Creates an insert-character intent.
  const MathInsertCharacterIntent(this.character);

  /// The character to insert.
  final String character;
}

/// Deletes the node or selection before the caret (smart Backspace).
class MathBackspaceIntent extends MathIntent {
  /// Creates a Backspace intent.
  const MathBackspaceIntent();
}

/// Deletes the node or selection after the caret.
class MathDeleteIntent extends MathIntent {
  /// Creates a Delete intent.
  const MathDeleteIntent();
}

/// Deletes from the caret to the start of its slot (Ctrl+Backspace).
class MathDeleteToSlotStartIntent extends MathIntent {
  /// Creates a delete-to-slot-start intent.
  const MathDeleteToSlotStartIntent();
}

/// Deletes from the caret to the end of its slot (Ctrl+Delete).
class MathDeleteToSlotEndIntent extends MathIntent {
  /// Creates a delete-to-slot-end intent.
  const MathDeleteToSlotEndIntent();
}

/// Moves the caret to the very start of the document (Ctrl+Home).
class MathDocumentHomeIntent extends MathIntent {
  /// Creates a document-home intent.
  const MathDocumentHomeIntent({this.extend = false});

  /// Whether the selection end moves while the base stays put.
  final bool extend;
}

/// Moves the caret to the very end of the document (Ctrl+End).
class MathDocumentEndIntent extends MathIntent {
  /// Creates a document-end intent.
  const MathDocumentEndIntent({this.extend = false});

  /// Whether the selection end moves while the base stays put.
  final bool extend;
}

/// Returns the platform-appropriate map used by `MathField`.
///
/// Built per call so a platform override (used by widget tests) is honoured;
/// the map is otherwise identical between builds.
ShortcutMap defaultMathShortcuts({bool webNativePaste = false}) =>
    mathShortcuts(webNativePaste: webNativePaste);

/// Builds a fresh copy of the complete hardware shortcut map.
///
/// Uses [SingleActivator] so overlapping keys or macOS key-guard delays never
/// suppress shortcuts. On Apple platforms every command is registered with
/// both `Ctrl` and `Cmd`; elsewhere only `Ctrl` is bound. Redo also covers
/// `Ctrl/Cmd+Shift+Z`.
ShortcutMap mathShortcuts({
  TargetPlatform? platform,
  bool webNativePaste = false,
}) {
  final effectivePlatform = platform ?? defaultTargetPlatform;
  final isApple =
      effectivePlatform == TargetPlatform.macOS ||
      effectivePlatform == TargetPlatform.iOS;
  final shortcuts = <ShortcutActivator, Intent>{};

  void addCommand(LogicalKeyboardKey key, Intent intent, {bool shift = false}) {
    shortcuts[SingleActivator(key, control: true, shift: shift)] = intent;
    if (isApple) {
      shortcuts[SingleActivator(key, meta: true, shift: shift)] = intent;
    }
  }

  addCommand(LogicalKeyboardKey.keyC, const MathCopyIntent());
  if (webNativePaste) {
    if (isApple) {
      shortcuts[const SingleActivator(LogicalKeyboardKey.keyV, meta: true)] =
          const MathWebNativePasteIntent();
      shortcuts[const SingleActivator(LogicalKeyboardKey.keyV, control: true)] =
          const MathPasteIntent();
    } else {
      shortcuts[const SingleActivator(LogicalKeyboardKey.keyV, control: true)] =
          const MathWebNativePasteIntent();
    }
  } else {
    addCommand(LogicalKeyboardKey.keyV, const MathPasteIntent());
  }
  addCommand(LogicalKeyboardKey.keyX, const MathCutIntent());
  addCommand(LogicalKeyboardKey.keyZ, const MathUndoIntent());
  addCommand(LogicalKeyboardKey.keyY, const MathRedoIntent());
  addCommand(LogicalKeyboardKey.keyA, const MathSelectAllIntent());
  addCommand(LogicalKeyboardKey.keyZ, const MathRedoIntent(), shift: true);

  void addMove(LogicalKeyboardKey key, TraversalDirection direction) {
    shortcuts[SingleActivator(key)] = MathMoveIntent(direction);
    shortcuts[SingleActivator(key, shift: true)] = MathMoveIntent(
      direction,
      extend: true,
    );
  }

  addMove(LogicalKeyboardKey.arrowLeft, TraversalDirection.left);
  addMove(LogicalKeyboardKey.arrowRight, TraversalDirection.right);
  addMove(LogicalKeyboardKey.arrowUp, TraversalDirection.up);
  addMove(LogicalKeyboardKey.arrowDown, TraversalDirection.down);

  shortcuts[const SingleActivator(LogicalKeyboardKey.home)] =
      const MathHomeIntent();
  shortcuts[const SingleActivator(LogicalKeyboardKey.home, shift: true)] =
      const MathHomeIntent(extend: true);
  shortcuts[const SingleActivator(LogicalKeyboardKey.end)] =
      const MathEndIntent();
  shortcuts[const SingleActivator(LogicalKeyboardKey.end, shift: true)] =
      const MathEndIntent(extend: true);

  shortcuts[const SingleActivator(LogicalKeyboardKey.tab)] =
      const MathTabIntent();
  shortcuts[const SingleActivator(LogicalKeyboardKey.tab, shift: true)] =
      const MathTabIntent(backward: true);
  shortcuts[const SingleActivator(LogicalKeyboardKey.backspace)] =
      const MathBackspaceIntent();
  shortcuts[const SingleActivator(LogicalKeyboardKey.delete)] =
      const MathDeleteIntent();
  // Slot-boundary deletion and document-edge motion under the command
  // modifier (Ctrl, plus Cmd on Apple platforms like every command).
  addCommand(LogicalKeyboardKey.backspace, const MathDeleteToSlotStartIntent());
  addCommand(LogicalKeyboardKey.delete, const MathDeleteToSlotEndIntent());
  addCommand(LogicalKeyboardKey.home, const MathDocumentHomeIntent());
  addCommand(LogicalKeyboardKey.end, const MathDocumentEndIntent());
  addCommand(
    LogicalKeyboardKey.home,
    const MathDocumentHomeIntent(extend: true),
    shift: true,
  );
  addCommand(
    LogicalKeyboardKey.end,
    const MathDocumentEndIntent(extend: true),
    shift: true,
  );
  const submit = MathSubmitIntent();
  shortcuts[const SingleActivator(LogicalKeyboardKey.enter)] = submit;
  shortcuts[const SingleActivator(LogicalKeyboardKey.numpadEnter)] = submit;
  shortcuts[const SingleActivator(LogicalKeyboardKey.escape)] =
      const MathCancelCommandIntent();

  // Printable characters are deliberately absent. `Shortcuts` matches
  // LogicalKeyboardKey, which bakes in a US layout and would swallow letters
  // before a desktop IME sees them. `MathField` reads KeyEvent.character from
  // Focus.onKeyEvent instead (see character_input.dart); command-mode's
  // backslash and Space bindings stay in command_mode_shortcuts.dart.
  return shortcuts;
}
