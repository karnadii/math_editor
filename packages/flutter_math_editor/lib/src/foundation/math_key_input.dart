/// The sink a virtual keyboard uses to share hardware input paths.
///
/// A hosted `MathKeyboard` receives this from its `MathFieldState`. Every
/// method forwards to the exact delegate/bridge the matching hardware key
/// uses, so a virtual key press and a hardware key press cannot drift apart. A keyboard used standalone keeps
/// calling `MathKeyConfig.onTap` with its controller instead.
library;

import 'package:flutter/widgets.dart' show TraversalDirection;

import 'package:math_editor_core/editor_internals.dart' show CaretNavigation;
import 'package:math_editor_core/math_editor_core.dart'
    show EditorState, MathPosition, MathSelection, mathDocumentFromLatex;

import '../controller/math_editing_controller.dart'
    show ControllerHostBinding, MathEditingController, PendingPasteDocument;

/// Runs virtual-key actions through the field's hardware input pipeline.
///
/// Extend this class to receive key presses somewhere else, for example in a
/// test. A method added in a later release always has a default body, so an
/// existing subclass keeps compiling. That is why it cannot be implemented.
abstract base class MathKeyboardInput {
  /// Creates a key sink.
  const MathKeyboardInput();

  /// The field's current editing controller.
  MathEditingController get controller;

  /// Types [character] exactly as a printable hardware key would, including
  /// inline command mode and the smart rules.
  void typeCharacter(String character);

  /// Submits, committing an open command buffer first (hardware Enter).
  void submit();

  /// Smart Backspace, including command-buffer deletion (hardware Backspace).
  void backspace();

  /// Tab: commits an open buffer, jumps to the next placeholder, otherwise
  /// moves focus (hardware Tab).
  void tab();

  /// Moves the caret (or the command suggestion highlight) as the matching
  /// hardware arrow key does, cancelling an open buffer for horizontal moves.
  void move(TraversalDirection direction, {bool extend = false});

  /// Moves to the start of the formula (hardware Ctrl+Home).
  void moveToStart({bool extend = false}) => _navigate(
    (state) => CaretNavigation.moveToDocumentStart(state, extend: extend),
  );

  /// Moves to the end of the formula (hardware Ctrl+End).
  void moveToEnd({bool extend = false}) => _navigate(
    (state) => CaretNavigation.moveToDocumentEnd(state, extend: extend),
  );

  /// Selects the whole formula (hardware Ctrl+A).
  void selectAll() => controller.selection = MathSelection(
    base: MathPosition(offset: 0),
    extent: MathPosition(offset: controller.document.root.length),
  );

  /// Copies the selection as LaTeX (hardware Ctrl+C).
  void copy() => controller.copySelection().ignore();

  /// Copies the selection and deletes it (hardware Ctrl+X).
  void cut() => controller.cutSelection().ignore();

  /// Pastes the text of the clipboard (hardware Ctrl+V).
  void paste() {
    final at = controller.selection;
    final request = PendingPasteDocument(controller);
    controller.clipboard.getPlainText().then((text) {
      if (text == null || text.isEmpty || !request.isCurrent) return;
      controller.pasteAt(text, at: at);
    }).ignore();
  }

  void _navigate(EditorState Function(EditorState state) move) {
    controller.commitTypedName();
    final next = move(controller.value);
    if (next != controller.value) controller.selection = next.selection;
  }

  /// Inserts [latex].
  ///
  /// Command-style keys cancel an open buffer first (they are the virtual
  /// equivalent of typing `\name `); paste-style keys leave it untouched.
  /// During raw-source editing both kinds insert literal source.
  void insertLatex(String latex, {bool cancelBuffer = true});

  /// Inserts [symbol] as the equivalent hardware command key does.
  void insertSymbol(String symbol);

  /// Inserts a fraction through the hardware `/` path, cancelling an open
  /// command buffer first.
  void insertFraction();

  /// Inserts an empty radical, cancelling an open buffer first.
  void insertRadical();

  /// Inserts a script, routing `^`/`_` through the smart character path so an
  /// open buffer is committed exactly as with the hardware key.
  void insertScript({required bool superscript});

  /// Enters text mode, cancelling an open buffer first.
  void insertTextNode();

  /// Opens an inline command buffer, matching the hardware `\` key.
  void beginCommand();

  /// Moves to the previous matrix cell (hardware Ctrl+Left).
  void previousMatrixCell();

  /// Moves to the next matrix cell (hardware Ctrl+Right).
  void nextMatrixCell();

  /// Removes the caret's matrix row (hardware Ctrl+Shift+Enter).
  void removeMatrixRow();

  /// Removes the caret's matrix column (hardware Ctrl+Period).
  void removeMatrixColumn();

  /// Inserts an empty template decoded from [latex] and enters its first slot.
  void insertTemplate(String latex) => _edit(
    (controller) => controller.insertStructure(
      mathDocumentFromLatex(latex, ids: controller.ids).root.children.single,
    ),
  );

  /// Inserts a matrix grid and enters its first cell.
  void insertMatrix(String environment, {int rows = 2, int cols = 2}) => _edit(
    (controller) =>
        controller.insertMatrix(environment, rows: rows, cols: cols),
  );

  /// Squares the preceding base (or the selection) as one atomic edit.
  void insertSquare() => _edit((controller) => controller.insertSquare());

  /// Inserts `\operatorname{name}\left(…\right)` as one atomic edit.
  ///
  /// [binary] appends the argument separator and leaves the caret before it.
  void insertCalculatorFunction(String name, {required bool binary}) => _edit(
    (controller) => controller.insertCalculatorFunction(name, binary: binary),
  );

  /// Runs a default edit on [controller], except while a raw-source draft is
  /// open: only the field that owns the draft can commit it first.
  void _edit(void Function(MathEditingController controller) edit) {
    if (ControllerHostBinding.of(controller).hasTransientEdit) return;
    edit(controller);
  }
}
