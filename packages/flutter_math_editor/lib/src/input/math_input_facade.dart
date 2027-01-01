/// The facade that hardware-key actions dispatch through.
///
/// Keeping the operations in one small object lets `MathField` own the state
/// while the `Actions` map stays a pure, testable registrar. [clipboard] is the
/// platform clipboard by default and can be replaced in tests.
library;

import 'package:flutter/widgets.dart'
    show
        BuildContext,
        FocusScope,
        TraversalDirection,
        ValueChanged,
        VoidCallback;
import 'package:math_editor_core/editor_internals.dart'
    show CaretNavigation, findCommandBuffer;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

import '../controller/math_editing_controller.dart';
import '../foundation/math_clipboard.dart';
import '../foundation/math_field_boundary.dart' show MathFieldBoundaryEvent;

/// All state the input actions need from a `MathField`.
class MathInputDelegate {
  /// Creates a delegate over [controller] and [clipboard].
  ///
  /// [onSubmit] fires on Enter. [onCancelCommand] cancels the active inline
  /// command buffer on Esc.
  MathInputDelegate({
    required this.controller,
    required this.clipboard,
    this.onSubmit,
    this.onCancelCommand,
    this.onBoundary,
    this.pasteOwnerIsCurrent,
  });

  /// The editor whose document, selection and history the actions mutate.
  final MathEditingController controller;

  /// The clipboard used by copy, cut and paste.
  final MathClipboard clipboard;

  /// Called when the submit key is pressed.
  final VoidCallback? onSubmit;

  /// Called when the cancel-command key is pressed.
  final VoidCallback? onCancelCommand;

  /// Reports Up/Down/Backspace at the field edge to a host expression list.
  final ValueChanged<MathFieldBoundaryEvent>? onBoundary;

  /// Confirms the requesting field still owns the pending Paste.
  final bool Function()? pasteOwnerIsCurrent;

  /// A delayed Paste must not retarget a changed document or detached field.
  bool canApplyPendingPaste(PendingPasteDocument document) =>
      (pasteOwnerIsCurrent?.call() ?? true) && document.isCurrent;

  /// Whether an inline command buffer is open.
  bool get hasCommandBuffer => findCommandBuffer(controller.value) != null;

  /// Whether a transient source-input session currently owns editing.
  bool get hasTransientInput => false;

  /// Whether the current selection can be copied as non-empty LaTeX.
  bool get hasSelection =>
      !controller.selection.isCollapsed && controller.selectedLatex.isNotEmpty;

  /// Writes the selected LaTeX to the clipboard when a selection exists.
  void copy() {
    controller.copySelection(clipboard: clipboard).catchError((Object _) {});
  }

  /// Copies the selection and deletes it only after the platform write
  /// succeeds and the captured editor state is still current.
  void cut() {
    controller.cutSelection(clipboard: clipboard).catchError((Object _) {});
  }

  /// Inserts the clipboard text as LaTeX at the caret, using the shared
  /// invalid-LaTeX fallback. The platform clipboard is refreshed first so text
  /// copied in another app is visible to the synchronous action path.
  void paste() {
    // Capture the caret now; never fall back to a stale mirror, and
    // ignore clipboard read errors instead of inserting old text.
    final at = controller.selection;
    final document = PendingPasteDocument(controller);
    clipboard
        .getPlainText()
        .then((text) {
          if (text != null &&
              text.isNotEmpty &&
              canApplyPendingPaste(document)) {
            controller.pasteAt(text, at: at);
          }
        })
        .catchError((Object _) {});
  }

  /// Inserts already-read clipboard [text] at the current selection.
  void pasteText(String text) {
    if (text.isEmpty) return;
    controller.pasteAt(text);
  }

  /// Selects every node of the root slot.
  void selectAll() {
    final root = controller.document.root;
    controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: root.length),
    );
  }

  /// Restores the previous editor snapshot.
  void undo() => controller.undo();

  /// Reapplies the most recently undone edit.
  void redo() => controller.redo();

  /// Moves the caret one step in [direction], optionally extending selection.
  ///
  /// At a vertical edge the field reports the matching boundary event instead
  /// of consuming the key silently.
  void move(TraversalDirection direction, {required bool extend}) {
    final moved = controller.moveCursor(direction, extend: extend);
    if (moved) return;
    switch (direction) {
      case TraversalDirection.up:
        onBoundary?.call(MathFieldBoundaryEvent.upAtTop);
      case TraversalDirection.down:
        onBoundary?.call(MathFieldBoundaryEvent.downAtBottom);
      case TraversalDirection.left:
      case TraversalDirection.right:
        break;
    }
  }

  /// Moves to the start of the current slot, or the parent slot at the edge.
  void moveToStart({required bool extend}) {
    controller.commitTypedName();
    final next = CaretNavigation.home(controller.value, extend: extend);
    if (next != controller.value) controller.selection = next.selection;
  }

  /// Moves to the end of the current slot, or the parent slot at the edge.
  void moveToEnd({required bool extend}) {
    controller.commitTypedName();
    final next = CaretNavigation.end(controller.value, extend: extend);
    if (next != controller.value) controller.selection = next.selection;
  }

  /// Commits a buffer or jumps to a placeholder, exiting one structure if needed.
  ///
  /// Returns true when the caret moved; false when no placeholder or structural
  /// move remains and the caller should travel focus in [backward]'s direction.
  bool nextPlaceholder() => tab();

  /// Forward Tab or backward Shift+Tab structural navigation.
  bool tab({bool backward = false}) {
    final result = backward
        ? CaretNavigation.shiftTabWithFocus(controller.value)
        : CaretNavigation.tabWithFocus(controller.value);
    if (result.state != controller.value) {
      controller.selection = result.state.selection;
    }
    return !result.moveFocusToNextField;
  }

  /// Smart Backspace (select-then-unwrap).
  void backspace() {
    final before = controller.value;
    final empty = before.document.root.isEmpty;
    controller.smartBackspace();
    if (empty && !controller.effectiveReadOnly && controller.value == before) {
      onBoundary?.call(MathFieldBoundaryEvent.backspaceAtStart);
    }
  }

  /// Forward Delete.
  void delete() => controller.deleteForward();

  /// Deletes from the caret to the start of its slot (Ctrl+Backspace).
  void deleteToSlotStart() => controller.deleteToSlotStart();

  /// Deletes from the caret to the end of its slot (Ctrl+Delete).
  void deleteToSlotEnd() => controller.deleteToSlotEnd();

  /// Moves to the very start of the document (Ctrl+Home).
  void moveToDocumentStart({required bool extend}) {
    controller.commitTypedName();
    final next = CaretNavigation.moveToDocumentStart(
      controller.value,
      extend: extend,
    );
    if (next != controller.value) controller.selection = next.selection;
  }

  /// Moves to the very end of the document (Ctrl+End).
  void moveToDocumentEnd({required bool extend}) {
    controller.commitTypedName();
    final next = CaretNavigation.moveToDocumentEnd(
      controller.value,
      extend: extend,
    );
    if (next != controller.value) controller.selection = next.selection;
  }

  /// Fires the submit callback.
  void submit() => onSubmit?.call();

  /// Fires the cancel-command hook.
  void cancelCommand() => onCancelCommand?.call();

  /// Types [character], applying smart rules for structural keys.
  ///
  /// [completeRelations] is forwarded to the controller; command mode passes
  /// false for a character that was typed while its buffer was open.
  void insertCharacter(String character, {bool completeRelations = true}) =>
      controller.typeCharacter(character, completeRelations: completeRelations);

  /// Moves focus to the next focusable widget.
  void focusNext(BuildContext context) => FocusScope.of(context).nextFocus();

  /// Moves focus to the previous focusable widget.
  void focusPrevious(BuildContext context) =>
      FocusScope.of(context).previousFocus();
}
