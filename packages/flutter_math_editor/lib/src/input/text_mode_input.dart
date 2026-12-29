/// Entering and leaving `\text{…}` nodes, plus function-name insertion.
///
/// Every rule is a pure `EditorState → EditorState` transform layered over the
/// shared [EditorActions] primitives, so the structural rules are
/// reused instead of duplicated. Flutter callers use [TextModeEditingX] on a
/// `MathEditingController`, which pushes each result as one undoable edit.
library;

import 'package:math_editor_core/editor_internals.dart' show EditorActions;
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        FunctionNode,
        IdGenerator,
        MathDocument,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        SlotSegment,
        SymbolKind,
        SymbolNode,
        TextNode;

import '../controller/math_editing_controller.dart' show MathEditingController;
import 'effective_keyboard_type.dart' show caretIsInTextMode;

/// Resolves a slot by path, falling back to the nearest resolved slot.
///
/// Mirrors core's internal `slotAtPath` without importing a non-exported
/// library; a stale caret can never make text-mode resolution throw.
MathSlot _slotAt(MathDocument document, List<SlotSegment> path) {
  var slot = document.root;
  for (final segment in path) {
    final index = slot.children.indexWhere((node) => node.id == segment.nodeId);
    if (index < 0) return slot;
    final slots = slot.children[index].slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) return slot;
    slot = slots[segment.slotIndex];
  }
  return slot;
}

/// Path-copies [document], replacing the slot at [path].
MathDocument _withSlot(
  MathDocument document,
  List<SlotSegment> path,
  MathSlot replacement,
) => MathDocument(root: _replaceInSlot(document.root, path, replacement));

MathSlot _replaceInSlot(
  MathSlot slot,
  List<SlotSegment> path,
  MathSlot replacement,
) {
  if (path.isEmpty) return replacement;
  final segment = path.first;
  final index = slot.children.indexWhere((node) => node.id == segment.nodeId);
  if (index < 0) return slot;
  final node = slot.children[index];
  final slots = node.slots;
  if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) return slot;
  final child = _replaceInSlot(
    slots[segment.slotIndex],
    path.sublist(1),
    replacement,
  );
  return slot.replaceRange(index, index + 1, <MathNode>[
    node.withSlot(segment.slotIndex, child),
  ]);
}

/// Creates an empty [TextNode] at the caret and places the caret inside it.
///
/// The id comes from [ids]. The returned state is a normal editor state so a
/// Flutter caller can push it through `applyEdit` as one undoable edit.
EditorState openTextNode(EditorState state, {required IdGenerator ids}) {
  final generator = ids;
  final id = generator.next();
  final inserted = EditorActions.insertNode(
    state,
    TextNode(id: id, body: MathSlot.empty),
  );
  return EditorState(
    document: inserted.document,
    selection: MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[
          ...inserted.selection.extent.slotPath,
          SlotSegment(id, 0),
        ],
        offset: 0,
      ),
    ),
  );
}

/// Moves the caret just past a [TextNode] whose body the caret has finished.
///
/// Returns null when [state] is not a collapsed caret at the end of a text
/// body, so a caller can fall back to inserting a plain `}` symbol.
EditorState? stepOutOfText(EditorState state) {
  if (!state.selection.isCollapsed) return null;
  final caret = state.selection.normalized(state.document).extent;
  final path = caret.slotPath;
  if (path.isEmpty) return null;
  final parentPath = path.sublist(0, path.length - 1);
  final segment = path.last;
  final parentSlot = _slotAt(state.document, parentPath);
  final index = parentSlot.children.indexWhere(
    (node) => node.id == segment.nodeId,
  );
  if (index < 0) return null;
  final owner = parentSlot.children[index];
  if (owner is! TextNode || segment.slotIndex != 0) return null;
  final body = _slotAt(state.document, path);
  if (caret.offset != body.length) return null;
  return EditorState(
    document: state.document,
    selection: MathSelection.collapsed(
      MathPosition(slotPath: parentPath, offset: index + 1),
    ),
  );
}

/// Moves the caret out of every `TextNode` body that contains it.
///
/// Character keys stay inside a text body, but structure and command keys apply
/// to math: pressing one in text mode leaves the text first, so the result is a
/// sibling after the text instead of a structure nested inside it. Returns null
/// when the caret is not in a text body or cannot be moved out.
EditorState? exitTextMode(EditorState state) {
  var current = state;
  var changed = false;
  // A malformed path could otherwise keep resolving into a cycle.
  for (var guard = 0; guard < 32; guard++) {
    if (!caretIsInTextMode(current.document, current.selection.extent)) {
      return changed ? current : null;
    }
    final next = _stepOutOfInnermostText(current);
    if (next == null) return changed ? current : null;
    current = next;
    changed = true;
  }
  return changed ? current : null;
}

/// Leaves the text body the caret is in, removing a body that has no text.
///
/// A regular text keyboard opens a body before the first letter, so switching
/// back without typing must not leave an empty `\text{}` behind. Returns null
/// when the caret is not in a text body.
EditorState? leaveTextMode(EditorState state) {
  final left = exitTextMode(state);
  if (left == null) return null;
  final caret = left.selection.extent;
  final slot = _slotAt(left.document, caret.slotPath);
  if (caret.offset == 0) return left;
  final before = slot.children[caret.offset - 1];
  if (before is! TextNode || !before.body.isEmpty) return left;
  return EditorState(
    document: _withSlot(
      left.document,
      caret.slotPath,
      slot.replaceRange(caret.offset - 1, caret.offset, const <MathNode>[]),
    ),
    selection: MathSelection.collapsed(
      MathPosition(slotPath: caret.slotPath, offset: caret.offset - 1),
    ),
  );
}

/// Steps out of the deepest text body addressed by the caret.
EditorState? _stepOutOfInnermostText(EditorState state) {
  final caret = state.selection.extent;
  final path = caret.slotPath;
  var slot = state.document.root;
  var textDepth = -1;
  for (var i = 0; i < path.length; i++) {
    final segment = path[i];
    final index = slot.children.indexWhere((node) => node.id == segment.nodeId);
    if (index < 0) return null;
    final owner = slot.children[index];
    if (owner is TextNode && segment.slotIndex == 0) textDepth = i;
    final slots = owner.slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) return null;
    slot = slots[segment.slotIndex];
  }
  if (textDepth < 0) return null;
  final textPath = path.sublist(0, textDepth + 1);
  final body = _slotAt(state.document, textPath);
  return stepOutOfText(
    EditorState(
      document: state.document,
      selection: MathSelection.collapsed(
        MathPosition(slotPath: textPath, offset: body.length),
      ),
    ),
  );
}

/// Opens a text node when a literal `\text` immediately precedes the caret.
///
/// The five literal symbol atoms are replaced with an empty [TextNode] and the
/// caret is placed inside it. This lets a system IME that sends characters one
/// at a time enter text mode by typing `\text{`; a dedicated key can call
/// [openTextNode] directly instead.
EditorState? openTextFromLiteral(
  EditorState state, {
  required IdGenerator ids,
}) {
  if (!state.selection.isCollapsed) return null;
  final caret = state.selection.normalized(state.document).extent;
  const literal = <String>[r'\', 't', 'e', 'x', 't'];
  if (caret.offset < literal.length) return null;
  final path = caret.slotPath;
  final slot = _slotAt(state.document, path);
  final start = caret.offset - literal.length;
  for (var i = 0; i < literal.length; i++) {
    final node = slot.children[start + i];
    if (node is! SymbolNode || node.value != literal[i]) return null;
  }
  final generator = ids;
  final id = generator.next();
  final newSlot = slot.replaceRange(start, caret.offset, <MathNode>[
    TextNode(id: id, body: MathSlot.empty),
  ]);
  return EditorState(
    document: _withSlot(state.document, path, newSlot),
    selection: MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[...path, SlotSegment(id, 0)],
        offset: 0,
      ),
    ),
  );
}

/// Inserts one literal character inside a text body (a text-kind symbol).
EditorState insertTextCharacter(
  EditorState state,
  String character, {
  required IdGenerator ids,
}) {
  final generator = ids;
  return EditorActions.insertNode(
    state,
    SymbolNode(id: generator.next(), value: character, kind: SymbolKind.text),
  );
}

/// Inserts a function name as a single [FunctionNode] atom.
///
/// A leading backslash is stripped, so both `insertFunction('sin')` and
/// `insertFunction(r'\sin')` produce the same node. Ids default to the process
/// generator, which is the same one a default-constructed controller uses.
EditorState insertFunctionNode(
  EditorState state,
  String name, {
  required IdGenerator ids,
}) {
  final normalized = name.startsWith(r'\') ? name.substring(1) : name;
  if (normalized.isEmpty) return state;
  final generator = ids;
  return EditorActions.insertNode(
    state,
    FunctionNode(id: generator.next(), name: normalized),
  );
}

/// Text-mode editing conveniences on a [MathEditingController].
extension TextModeEditingX on MathEditingController {
  /// Whether the caret is currently inside a `TextNode` body.
  bool get isInTextMode => caretIsInTextMode(document, selection.extent);

  /// Inserts an empty `\text{}` node and places the caret inside it.
  ///
  /// A no-op when the controller's construct policy rejects text nodes.
  void insertTextNode() {
    if (!constructPolicy.allowTextNodes) return;
    applyEdit(openTextNode(value, ids: ids));
  }

  /// Inserts [name] as a [FunctionNode] atom rather than raw symbols.
  void insertFunction(String name) =>
      applyEdit(insertFunctionNode(value, name, ids: ids));

  /// Types [character] with text-mode awareness.
  ///
  /// Inside a text body `}` at the end steps out, other characters become
  /// text-kind symbols, and `{` after a literal `\text` opens a node. Every
  /// other character keeps the existing structural rules of
  /// `typeCharacter`.
  void typeTextAware(String character) {
    if (character == '}') {
      final stepped = stepOutOfText(value);
      if (stepped != null) {
        applyEdit(stepped);
        return;
      }
    }
    // With text nodes rejected, typing `\text{` stays literal math
    // instead of opening a construct the policy forbids.
    if (character == '{' && constructPolicy.allowTextNodes) {
      final opened = openTextFromLiteral(value, ids: ids);
      if (opened != null) {
        applyEdit(opened);
        return;
      }
    }
    if (character.length == 1 && isInTextMode) {
      applyEdit(
        insertTextCharacter(value, character, ids: ids),
        coalescible: true,
      );
      return;
    }
    typeCharacter(character);
  }
}
