/// Flutter-side state and input routing for inline `\command` mode.
///
/// The buffer lives in the document as a [CommandBufferNode]; this controller
/// only decides which keystrokes belong to it and applies the core command
/// lifecycle functions. Keeping the logic here leaves the shared controller and
/// input facade untouched.
library;

import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback;
import 'package:flutter/widgets.dart' show StringCharacters, TraversalDirection;
import 'package:math_editor_core/math_editor_core.dart'
    show
        CommandBufferNode,
        CommandCatalogue,
        EditorState,
        IdGenerator,
        MathConstructPolicy,
        MathPosition,
        MathSelection;
import 'package:math_editor_core/editor_internals.dart'
    show
        appendToCommand,
        backspaceInCommand,
        cancelCommand,
        commitCommand,
        findCommandBuffer,
        ghostCompletionSuffix,
        rankCommandEntries,
        startCommand;

import '../controller/math_editing_controller.dart'
    show ControllerHostBinding, MathEditingController, PendingPasteDocument;
import 'math_input_facade.dart' show MathInputDelegate;
import 'raw_latex_editing.dart'
    show RawLatexEditSession, RawLatexSourceBuffer, RawLatexSourceSelection;

/// Routes typed characters to the inline command buffer when one is active.
///
/// A backslash opens a buffer, letters extend it, and Space/Enter/Tab commit
/// the top fuzzy match while Esc removes the buffer and restores plain text. Characters outside command mode are passed through unchanged.
class CommandModeController extends ChangeNotifier {
  /// Creates a controller over [editor].
  ///
  /// When [enabled] is false every character is passed through, so typing a
  /// backslash behaves exactly as it did before command mode existed.
  ///
  /// [policy] filters both suggestions and commits so a construct the host
  /// rejected never reaches the document through a command name.
  CommandModeController(
    this.editor, {
    this.enabled = true,
    IdGenerator? ids,
    CommandCatalogue? catalogue,
    this.policy = MathConstructPolicy.all,
  }) : _ids = ids ?? editor.ids,
       catalogue = catalogue ?? editor.commandCatalogue;

  /// The editor whose document holds the transient buffer.
  final MathEditingController editor;

  /// The catalogue used for suggestions and commits.
  final CommandCatalogue catalogue;

  /// The construct policy applied to suggestions and commits.
  final MathConstructPolicy policy;

  /// [catalogue] with names the policy rejects removed.
  late final CommandCatalogue _allowedCatalogue =
      policy == MathConstructPolicy.all
      ? catalogue
      : CommandCatalogue.explicit(
          catalogue.entries.where(
            (entry) => policy.allowsCommandName(entry.name),
          ),
        );

  /// Whether inline command mode is available.
  bool enabled;

  final IdGenerator _ids;

  int _selectedIndex = 0;

  /// Space/Enter only commit a suggestion when the user explicitly
  /// moved the highlight; otherwise an exact command or raw LaTeX is used.
  bool _highlightMoved = false;

  /// Index of the suggestion a commit key accepts.
  int get selectedIndex => _selectedIndex;

  /// The active buffer text, or null when no buffer is open.
  String? get query => findCommandBuffer(editor.value)?.buffer;

  /// Whether a command buffer is currently open at the caret.
  bool get isActive => query != null;

  /// Ranked command names for the current buffer, best first.
  ///
  /// Ranking is frequency-aware: match category first, then
  /// descending `CommandEntry.frequency`. Empty while no buffer is open,
  /// so the popover can be hidden by checking whether this list is empty.
  List<String> get suggestions {
    final text = query;
    if (text == null) return const <String>[];
    return <String>[
      for (final entry in rankCommandEntries(text, _allowedCatalogue.entries))
        entry.name,
    ];
  }

  /// The ghost-completion suffix for the current buffer: the
  /// remainder of the top prefix match after the typed query, or null
  /// when there is nothing to complete (no buffer, empty query, exact
  /// name, or no prefix match).
  String? get ghostSuffix {
    final text = query;
    if (text == null) return null;
    return ghostCompletionSuffix(text, _allowedCatalogue.entries);
  }

  /// Moves the highlighted suggestion by [delta], wrapping around the
  /// list (it cycles).
  void moveSelection(int delta) {
    final count = suggestions.length;
    if (count == 0) return;
    final next = (_selectedIndex + delta) % count;
    if (next == _selectedIndex) return;
    _selectedIndex = next;
    _highlightMoved = true;
    notifyListeners();
  }

  /// Selects the suggestion at [index], clamped to the list.
  void selectIndex(int index) {
    final count = suggestions.length;
    if (count == 0) return;
    final next = index.clamp(0, count - 1);
    if (next == _selectedIndex) return;
    _selectedIndex = next;
    _highlightMoved = true;
    notifyListeners();
  }

  /// Deletes one buffer character, cancelling only an empty buffer.
  bool handleBackspace() {
    if (!isActive) return false;
    final wasEmpty = query!.isEmpty;
    _apply(backspaceInCommand(editor.value));
    if (wasEmpty) {
      _selectedIndex = 0;
      _highlightMoved = false;
    }
    return true;
  }

  /// Handles one typed [character], returning true when it was consumed.
  bool handleCharacter(String character) {
    if (!enabled || character.isEmpty) return false;
    if (query == null) {
      if (character != r'\') return false;
      _selectedIndex = 0;
      _highlightMoved = false;
      _apply(startCommand(editor.value, ids: _ids));
      return true;
    }
    if (_isCommandLetter(character)) {
      _selectedIndex = 0;
      _highlightMoved = false;
      _apply(appendToCommand(editor.value, character));
      return true;
    }
    switch (character) {
      case ' ':
      case '\n':
      case '\t':
        return commit();
      case r'\':
        // A second backslash restarts the buffer at the caret.
        cancel();
        _apply(startCommand(editor.value, ids: _ids));
        return true;
      case '{':
        // `\frac{`, `\sqrt{` and `\text{` mean "open the first
        // argument". When the commit enters a structure's first slot the
        // brace has done its job and must not be inserted as a literal
        // symbol. A leaf command or unknown name keeps the old fall-through.
        final depth = editor.selection.extent.slotPath.length;
        commit();
        return editor.selection.extent.slotPath.length > depth;
      default:
        // Commit the partial command and let other keys insert normally.
        commit();
        return false;
    }
  }

  /// Commits the highlighted suggestion (or an explicit [name]), or the top
  /// match when no suggestion is selected. Returns true when a buffer was
  /// consumed.
  bool commit({String? name}) {
    if (!isActive) return false;
    final ranked = suggestions;
    final selected =
        name ??
        (_highlightMoved && ranked.isNotEmpty ? ranked[_selectedIndex] : null);
    _apply(
      commitCommand(
        editor.value,
        ids: _ids,
        catalogue: _allowedCatalogue,
        selectedName: selected,
        prefillSumLowerLimit: editor.constructPolicy.prefillSumLowerLimit,
      ),
    );
    _selectedIndex = 0;
    _highlightMoved = false;
    return true;
  }

  /// Cancels the active buffer. Returns true when a buffer was consumed.
  bool cancel() {
    if (!isActive) return false;
    _apply(cancelCommand(editor.value));
    _selectedIndex = 0;
    _highlightMoved = false;
    return true;
  }

  /// Cancels an active buffer before a structural edit.
  bool handleStructuralKey() => cancel();

  void _apply(EditorState next) {
    editor.applyEdit(next, coalescible: true);
    notifyListeners();
  }

  static bool _isCommandLetter(String character) {
    final code = character.codeUnitAt(0);
    return character.length == 1 &&
        ((code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A));
  }
}

/// Input delegate that gives command-mode keys priority over normal editing.
///
/// Passed to `mathInputActions` by `MathField` so every hardware shortcut
/// (including the Esc cancel hook) reaches [CommandModeController] first.
class CommandModeInputDelegate extends MathInputDelegate {
  /// Creates a delegate wrapping [commandMode].
  CommandModeInputDelegate({
    required super.controller,
    required super.clipboard,
    super.onSubmit,
    super.onBoundary,
    super.pasteOwnerIsCurrent,
    required this.commandMode,
  });

  /// The command-mode state this delegate routes keys through.
  final CommandModeController commandMode;

  @override
  void insertCharacter(String character, {bool completeRelations = true}) {
    final wasActive = commandMode.isActive;
    if (commandMode.handleCharacter(character)) return;
    // Space is only meaningful as a commit key; preserve the previous
    // no-op behavior everywhere else.
    if (character == ' ') return;
    // A character that committed an open buffer is command input, so relation
    // completion stays off for it even though the buffer is gone now.
    super.insertCharacter(
      character,
      completeRelations: completeRelations && !wasActive,
    );
  }

  @override
  void submit() {
    if (commandMode.commit()) return;
    super.submit();
  }

  @override
  bool tab({bool backward = false}) {
    if (commandMode.isActive) {
      commandMode.commit();
      return true;
    }
    return super.tab(backward: backward);
  }

  @override
  void backspace() {
    if (commandMode.handleBackspace()) return;
    super.backspace();
  }

  @override
  void move(TraversalDirection direction, {required bool extend}) {
    if (commandMode.isActive) {
      // Up/Down select a suggestion instead of moving the caret.
      if (direction == TraversalDirection.up) {
        commandMode.moveSelection(-1);
        return;
      }
      if (direction == TraversalDirection.down) {
        commandMode.moveSelection(1);
        return;
      }
      commandMode.cancel();
    }
    super.move(direction, extend: extend);
  }

  @override
  void cancelCommand() {
    if (!commandMode.cancel()) super.cancelCommand();
  }
}

/// Input delegate that gives an active raw-source session priority over command
/// mode and ordinary math editing.
///
/// The field owns the session transaction; this delegate only applies pure source
/// operations and asks the field to commit or cancel at the lifecycle boundary.
final class RawLatexInputDelegate extends CommandModeInputDelegate {
  /// Creates a raw-aware delegate over the field's live session getter.
  RawLatexInputDelegate({
    required super.controller,
    required super.clipboard,
    super.onSubmit,
    super.onBoundary,
    super.pasteOwnerIsCurrent,
    required super.commandMode,
    required this.getSession,
    required this.onCommit,
    required this.onCancel,
  });

  /// Returns the field's current raw session, or null outside raw editing.
  final RawLatexEditSession? Function() getSession;

  /// Commits the active source session through the owning field.
  final VoidCallback onCommit;

  /// Cancels the active source session through the owning field.
  final VoidCallback onCancel;

  RawLatexEditSession? get _activeSession {
    final session = getSession();
    if (session == null ||
        !ControllerHostBinding.of(controller).hasTransientEdit ||
        !session.isValid(controller.value)) {
      return null;
    }
    return session;
  }

  RawLatexSourceSelection? get _selection {
    final session = _activeSession;
    return session?.sourceSelectionIn(controller.value);
  }

  @override
  bool get hasTransientInput => _activeSession != null;

  @override
  bool get hasSelection {
    if (!hasTransientInput) return super.hasSelection;
    return (_selection == null) ? false : _selectedSource.isNotEmpty;
  }

  String get _selectedSource {
    final session = _activeSession;
    final selection = _selection;
    if (session == null || selection == null) return '';
    return RawLatexSourceBuffer(session.sourceIn(controller.value)!)
        .selectedText(selection);
  }

  void _apply(RawLatexSourceSelection selection, String inserted) {
    final session = _activeSession;
    if (session == null) return;
    final source = session.sourceIn(controller.value);
    if (source == null) return;
    final edit = RawLatexSourceBuffer(source).replace(selection, inserted);
    if (edit.source == source && edit.selection == selection) {
      _applySelection(edit.selection);
      return;
    }
    final next = session.applySource(
      controller.value,
      edit.source,
      edit.selection,
      ids: controller.ids,
    );
    if (next != null) {
      ControllerHostBinding.of(controller).applyTransientEdit(next);
    }
  }

  void _applySelection(RawLatexSourceSelection selection) {
    final session = _activeSession;
    if (session == null) return;
    final source = session.sourceIn(controller.value);
    if (source == null ||
        selection.base < 0 ||
        selection.base > source.characters.length ||
        selection.extent < 0 ||
        selection.extent > source.characters.length) {
      return;
    }
    controller.selection = MathSelection(
      base: MathPosition(slotPath: session.textPath, offset: selection.base),
      extent: MathPosition(
        slotPath: session.textPath,
        offset: selection.extent,
      ),
    );
  }

  @override
  void insertCharacter(String character, {bool completeRelations = true}) {
    if (!hasTransientInput) {
      super.insertCharacter(character, completeRelations: completeRelations);
      return;
    }
    final selection = _selection;
    if (selection == null) return;
    _apply(selection, character);
  }

  @override
  void backspace() {
    if (!hasTransientInput) {
      super.backspace();
      return;
    }
    final selection = _selection;
    if (selection == null) return;
    final session = _activeSession!;
    final source = session.sourceIn(controller.value)!;
    final edit = RawLatexSourceBuffer(source).backspace(selection);
    if (edit.source == source && edit.selection == selection) {
      _applySelection(edit.selection);
      return;
    }
    final next = session.applySource(
      controller.value,
      edit.source,
      edit.selection,
      ids: controller.ids,
    );
    if (next != null) {
      ControllerHostBinding.of(controller).applyTransientEdit(next);
    }
  }

  @override
  void delete() {
    if (!hasTransientInput) {
      super.delete();
      return;
    }
    final selection = _selection;
    if (selection == null) return;
    final session = _activeSession!;
    final source = session.sourceIn(controller.value)!;
    final edit = RawLatexSourceBuffer(source).delete(selection);
    if (edit.source == source && edit.selection == selection) {
      _applySelection(edit.selection);
      return;
    }
    final next = session.applySource(
      controller.value,
      edit.source,
      edit.selection,
      ids: controller.ids,
    );
    if (next != null) {
      ControllerHostBinding.of(controller).applyTransientEdit(next);
    }
  }

  @override
  void move(TraversalDirection direction, {required bool extend}) {
    if (!hasTransientInput) {
      super.move(direction, extend: extend);
      return;
    }
    final selection = _selection;
    if (selection == null) return;
    final session = _activeSession!;
    final buffer = RawLatexSourceBuffer(session.sourceIn(controller.value)!);
    final RawLatexSourceSelection next;
    switch (direction) {
      case TraversalDirection.left:
        next = buffer.moveLeft(selection, extend: extend);
      case TraversalDirection.right:
        next = buffer.moveRight(selection, extend: extend);
      case TraversalDirection.up:
        next = buffer.up(selection);
      case TraversalDirection.down:
        next = buffer.down(selection);
    }
    _applySelection(next);
  }

  @override
  void moveToStart({required bool extend}) {
    if (!hasTransientInput) {
      super.moveToStart(extend: extend);
      return;
    }
    final selection = _selection;
    if (selection == null) return;
    final session = _activeSession!;
    _applySelection(
      RawLatexSourceBuffer(session.sourceIn(controller.value)!)
          .home(selection, extend: extend),
    );
  }

  @override
  void moveToEnd({required bool extend}) {
    if (!hasTransientInput) {
      super.moveToEnd(extend: extend);
      return;
    }
    final selection = _selection;
    if (selection == null) return;
    final session = _activeSession!;
    _applySelection(
      RawLatexSourceBuffer(session.sourceIn(controller.value)!)
          .end(selection, extend: extend),
    );
  }

  @override
  void copy() {
    if (!hasTransientInput) {
      super.copy();
      return;
    }
    final text = _selectedSource;
    if (text.isEmpty) return;
    _copySource(text);
  }

  Future<void> _copySource(String text) async {
    try {
      await clipboard.setPlainText(text);
    } on Object {
      // Platform writes are optional; a failed copy does not edit the source.
    }
  }

  @override
  void cut() {
    if (!hasTransientInput) {
      super.cut();
      return;
    }
    final session = _activeSession;
    final selection = _selection;
    final text = _selectedSource;
    if (session == null || selection == null || text.isEmpty) return;
    _cutSource(session, selection, controller.value, text);
  }

  Future<void> _cutSource(
    RawLatexEditSession session,
    RawLatexSourceSelection selection,
    EditorState captured,
    String text,
  ) async {
    try {
      await clipboard.setPlainText(text);
    } on Object {
      return;
    }
    // A new draft, changed document/selection, or ended session cannot be
    // edited by the completion of a previous clipboard request.
    if (!identical(_activeSession, session) || controller.value != captured) {
      return;
    }
    _apply(selection, '');
  }

  @override
  void paste() {
    if (!hasTransientInput) {
      super.paste();
      return;
    }
    final session = _activeSession;
    final selection = _selection;
    if (session == null || selection == null) return;
    final source = session.sourceIn(controller.value);
    if (source == null) return;
    final document = PendingPasteDocument(controller);
    clipboard
        .getPlainText()
        .then((text) {
          if (text == null ||
              text.isEmpty ||
              !canApplyPendingPaste(document) ||
              !identical(getSession(), session) ||
              !identical(_activeSession, session) ||
              session.sourceIn(controller.value) != source) {
            return;
          }
          _apply(selection, text);
        })
        .catchError((Object _) {});
  }

  @override
  void pasteText(String text) {
    if (!hasTransientInput) {
      super.pasteText(text);
      return;
    }
    if (text.isEmpty) return;
    final selection = _selection;
    if (selection == null) return;
    _apply(selection, text);
  }

  @override
  void selectAll() {
    final session = _activeSession;
    if (session == null) {
      super.selectAll();
      return;
    }
    _applySelection(
      RawLatexSourceBuffer(session.sourceIn(controller.value)!).selectAll(),
    );
  }

  @override
  void submit() {
    if (!hasTransientInput) {
      super.submit();
      return;
    }
    onCommit();
  }

  @override
  bool tab({bool backward = false}) {
    if (!hasTransientInput) return super.tab(backward: backward);
    onCommit();
    return true;
  }

  @override
  void cancelCommand() {
    if (!hasTransientInput) {
      super.cancelCommand();
      return;
    }
    onCancel();
  }
}
