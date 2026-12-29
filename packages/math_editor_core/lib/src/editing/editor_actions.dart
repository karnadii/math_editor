/// Pure edit operations over an immutable `EditorState`.
///
/// Each function returns a new state and never mutates its input. These are
/// deliberately simple; the smart structural rules (term-aware `/`,
/// script creation, delimiter pairs) and the structure-aware
/// Backspace/Delete rules are layered on with these primitives.
library;

import '../model/fallback_ids.dart' show fallbackIdGenerator;
import '../model/ast.dart';
import '../model/id_generator.dart';
import '../model/math_document.dart';
import '../model/symbol_registry.dart' show canonicalSymbolSource;
import '../model/text_letters.dart' show joinLetters;
import '../selection/caret_order.dart' show nextPlaceholderAfter;
import '../selection/math_position.dart';
import '../selection/math_selection.dart';
import '../selection/slot_path.dart';
import '../selection/slot_segment.dart';
import '../selection/traversal.dart';
import 'editor_state.dart';
import 'text_body.dart' show asTextCharacters, isInTextBody, leaveTextBody;

/// A same-slot span of children addressed by its slot path and offsets.
class _SlotRange {
  const _SlotRange(this.path, this.start, this.end, this.slot);

  final List<SlotSegment> path;
  final int start;
  final int end;
  final MathSlot slot;
}

bool _samePath(List<SlotSegment> first, List<SlotSegment> second) {
  if (first.length != second.length) return false;
  for (var i = 0; i < first.length; i++) {
    if (first[i] != second[i]) return false;
  }
  return true;
}

/// Returns the normalized selection's span when it lives in a single slot.
_SlotRange? _affectedRange(EditorState state) {
  final selection = state.selection.normalized(state.document);
  if (!_samePath(selection.base.slotPath, selection.extent.slotPath)) {
    return null;
  }
  final slot = slotAtPath(state.document, selection.base.slotPath);
  final first = selection.base.offset;
  final second = selection.extent.offset;
  final start = first < second ? first : second;
  final end = first < second ? second : first;
  if (start < 0 || end > slot.length || start > end) return null;
  return _SlotRange(selection.base.slotPath, start, end, slot);
}

/// A collapsed caret at [offset] in the slot addressed by [path].
EditorState _deleteCaretAt(
  EditorState state,
  List<SlotSegment> path,
  int offset,
) => EditorState(
  document: state.document,
  selection: MathSelection.collapsed(
    MathPosition(slotPath: path, offset: offset),
  ),
);

/// The editable structure owning the slot addressed by [path], if any.
({List<SlotSegment> parentPath, MathSlot parentSlot, int index, MathNode node})?
_structureOwningSlot(MathDocument document, List<SlotSegment> path) {
  if (path.isEmpty) return null;
  final parentPath = path.sublist(0, path.length - 1);
  final parentSlot = slotAtPath(document, parentPath);
  final segment = path.last;
  final index = childIndexInSlot(parentSlot, segment.nodeId);
  final node = parentSlot.children[index];
  if (node.slots.isEmpty) return null;
  return (
    parentPath: parentPath,
    parentSlot: parentSlot,
    index: index,
    node: node,
  );
}

/// Replaces a structure with its first slot's content.
///
/// With [caretAtEnd], the caret stays after the recovered content instead of
/// at its start (the clarification for an empty last slot).
EditorState _unwrapFirstSlot(
  EditorState state,
  ({
    List<SlotSegment> parentPath,
    MathSlot parentSlot,
    int index,
    MathNode node,
  })
  enclosing, {
  bool caretAtEnd = false,
}) {
  final node = enclosing.node;
  if (node is TextNode) {
    // Keep the wrapper so text stays escaped; step out instead.
    return _deleteCaretAt(state, enclosing.parentPath, enclosing.index + 1);
  }
  final first = node.slots.first;
  final newSlot = enclosing.parentSlot.replaceRange(
    enclosing.index,
    enclosing.index + 1,
    first.children,
  );
  return EditorState(
    document: _withSlot(state.document, enclosing.parentPath, newSlot),
    selection: MathSelection.collapsed(
      MathPosition(
        slotPath: enclosing.parentPath,
        offset: caretAtEnd ? enclosing.index + first.length : enclosing.index,
      ),
    ),
  );
}

/// Removes a structure whose slots are all empty, keeping the caret where the
/// node used to be (no visible content is lost by this press).
EditorState _deleteStructureNode(
  EditorState state,
  ({
    List<SlotSegment> parentPath,
    MathSlot parentSlot,
    int index,
    MathNode node,
  })
  enclosing,
) {
  final newSlot = enclosing.parentSlot.replaceRange(
    enclosing.index,
    enclosing.index + 1,
    const <MathNode>[],
  );
  return EditorState(
    document: _withSlot(state.document, enclosing.parentPath, newSlot),
    selection: MathSelection.collapsed(
      MathPosition(slotPath: enclosing.parentPath, offset: enclosing.index),
    ),
  );
}

/// Path-copies [document], replacing the slot at [path] with [replacement].
MathDocument _withSlot(
  MathDocument document,
  List<SlotSegment> path,
  MathSlot replacement,
) => MathDocument(
  root: _replaceInSlot(
    document.root,
    path,
    replacement.withNormalizedScriptBases(),
  ),
);

MathSlot _replaceInSlot(
  MathSlot slot,
  List<SlotSegment> path,
  MathSlot replacement,
) {
  if (path.isEmpty) return replacement;
  final segment = path.first;
  final index = childIndexInSlot(slot, segment.nodeId);
  final node = slot.children[index];
  final slots = node.slots;
  if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) {
    throw RangeError.range(segment.slotIndex, 0, slots.length - 1, 'slotIndex');
  }
  final childReplacement = _replaceInSlot(
    slots[segment.slotIndex],
    path.sublist(1),
    replacement,
  );
  final newNode = node.withSlot(segment.slotIndex, childReplacement);
  return slot.replaceRange(index, index + 1, <MathNode>[newNode]);
}

/// Whether [document] already contains a node with [id].
bool _documentHasId(MathDocument document, String id) {
  bool visitSlot(MathSlot slot) {
    for (final node in slot.children) {
      if (node.id == id) return true;
      for (final child in node.slots) {
        if (visitSlot(child)) return true;
      }
    }
    return false;
  }

  return visitSlot(document.root);
}

/// Stateless collection of pure editing functions.
abstract final class EditorActions {
  /// Inserts [node] at the caret, replacing any non-empty selection.
  static EditorState insertNode(EditorState state, MathNode node) =>
      insertNodes(state, <MathNode>[node]);

  /// Inserts [nodes] in order at the caret, replacing any selection.
  ///
  /// The caret is placed just after the last inserted node. The raw selection
  /// is normalized locally to find its effective range; a stale selection that
  /// still cannot share a slot falls back to inserting at its active extent.
  /// The smart-input rules refine this for structural keys.
  ///
  /// Inside a `\text{…}` body plain characters become text. Anything LaTeX
  /// allows only in math goes just after the text instead, because the body
  /// could not be decoded again with it inside.
  static EditorState insertNodes(EditorState state, List<MathNode> nodes) {
    if (nodes.isEmpty) return state;
    // Duplicate ids break path addressing. Reject them in debug.
    assert(
      nodes.every((node) => !_documentHasId(state.document, node.id)),
      'Duplicate node id',
    );
    final range = _affectedRange(state);
    final extent = state.selection.extent;
    final path = range?.path ?? extent.slotPath;
    final slot = range?.slot ?? slotAtPath(state.document, path);
    var start =
        range?.start ??
        (extent.offset > slot.length ? slot.length : extent.offset);
    final end = range?.end ?? start;
    if (isInTextBody(state.document, path)) {
      final characters = asTextCharacters(nodes);
      if (characters == null) {
        final outside = leaveTextBody(state);
        // Endpoints in two different bodies cannot be collapsed to one of
        // them; inserting at the extent is the documented fallback.
        if (outside != state) return insertNodes(outside, nodes);
      } else if (start > 0) {
        // A vowel sign, tone mark or accent typed on its own joins its letter.
        start--;
        nodes = joinLetters(<MathNode>[slot.children[start], ...characters]);
      } else {
        nodes = joinLetters(characters);
      }
    }
    final caret = MathPosition(slotPath: path, offset: start + nodes.length);
    return EditorState(
      document: _withSlot(
        state.document,
        path,
        slot.replaceRange(start, end, nodes),
      ),
      selection: MathSelection.collapsed(caret),
    );
  }

  /// Inserts a new [SymbolNode] carrying [symbol].
  ///
  /// The node id comes from [ids], or the default generator when omitted. A small heuristic assigns the symbol's [SymbolKind].
  static EditorState insertSymbol(
    EditorState state,
    String symbol, {
    IdGenerator? ids,
  }) {
    final generator = ids ?? fallbackIdGenerator(state.document);
    final canonical = canonicalSymbolSource(symbol);
    final node = SymbolNode(
      id: generator.next(),
      value: canonical,
      kind: classifySymbolKind(canonical),
    );
    return insertNode(state, node);
  }

  /// Wraps the current selection in a new [FractionNode] (the `/` behaviour).
  ///
  /// The selected children become the numerator and the denominator is empty;
  /// the caret moves into the denominator. On a collapsed caret an empty
  /// fraction is inserted and the caret still moves into its denominator.
  /// The term-selection rule for `/` lives in the smart-input layer.
  static EditorState wrapInFraction(EditorState state, {IdGenerator? ids}) {
    // A fraction cannot live inside `\text{…}`; see [insertNodes].
    state = leaveTextBody(state);
    final generator = ids ?? fallbackIdGenerator(state.document);
    final id = generator.next();
    final range = _affectedRange(state);
    if (range == null) {
      final path = state.selection.extent.slotPath;
      final slot = slotAtPath(state.document, path);
      final extent = state.selection.extent.offset;
      final offset = extent > slot.length ? slot.length : extent;
      final fraction = FractionNode(
        id: id,
        numerator: MathSlot.empty,
        denominator: MathSlot.empty,
      );
      final newSlot = slot.replaceRange(offset, offset, <MathNode>[fraction]);
      final caret = MathPosition(
        slotPath: <SlotSegment>[...path, SlotSegment(id, 1)],
        offset: 0,
      );
      return EditorState(
        document: _withSlot(state.document, path, newSlot),
        selection: MathSelection.collapsed(caret),
      );
    }
    final selected = range.slot.children.sublist(range.start, range.end);
    final fraction = FractionNode(
      id: id,
      numerator: MathSlot(List<MathNode>.of(selected)),
      denominator: MathSlot.empty,
    );
    final newSlot = range.slot.replaceRange(range.start, range.end, <MathNode>[
      fraction,
    ]);
    final caret = MathPosition(
      slotPath: <SlotSegment>[...range.path, SlotSegment(id, 1)],
      offset: 0,
    );
    return EditorState(
      document: _withSlot(state.document, range.path, newSlot),
      selection: MathSelection.collapsed(caret),
    );
  }

  /// Deletes the selection, or the single node to the left of the caret.
  ///
  /// At the start of a slot this is a no-op; unwrapping an enclosing structure
  /// belongs to the smart-backspace rule.
  static EditorState deleteBackward(EditorState state) {
    final range = _affectedRange(state);
    if (range == null || (range.start == range.end && range.start == 0)) {
      return state;
    }
    final start = range.start == range.end ? range.start - 1 : range.start;
    final end = range.end;
    final newSlot = range.slot.replaceRange(start, end, const <MathNode>[]);
    final caret = MathPosition(slotPath: range.path, offset: start);
    return EditorState(
      document: _withSlot(state.document, range.path, newSlot),
      selection: MathSelection.collapsed(caret),
    );
  }

  /// Deletes the selection or the single plain atom to the right of the caret.
  ///
  /// Mirrors Backspace: before a structure the caret enters its
  /// first slot; at the end of slot k < last it moves to the start of slot k+1;
  /// at the end of the last slot it unwraps when every other slot is empty and
  /// otherwise steps out to just after the structure. Scripts, big operators
  /// and indexed radicals never unwrap; an entirely empty one is deleted
  /// instead. Empty text nodes are deleted as well. No press removes a
  /// non-empty slot's content in one step.
  static EditorState deleteForward(EditorState state) {
    if (!state.selection.isCollapsed) {
      return _deleteForwardPlain(state);
    }
    final caret = state.selection.normalized(state.document).extent;
    final path = caret.slotPath;
    final slot = slotAtPath(state.document, path);
    if (caret.offset < slot.length) {
      final next = slot.children[caret.offset];
      if (next.slots.isNotEmpty) {
        // Before a structure: enter its first slot, deleting nothing.
        return _deleteCaretAt(state, <SlotSegment>[
          ...path,
          SlotSegment(next.id, 0),
        ], 0);
      }
      return _deleteForwardPlain(state);
    }

    final enclosing = _structureOwningSlot(state.document, path);
    if (enclosing == null) return state;
    final node = enclosing.node;
    final slots = node.slots;
    final slotIndex = path.last.slotIndex;

    // Scripts, big operators and indexed radicals never flatten into
    // the parent — slot 0 is the exponent, lower limit or root degree. Step
    // between slots, then remove the structure only once all its slots are
    // empty.
    if (node is ScriptNode ||
        node is BigOpNode ||
        (node is RadicalNode && node.index != null)) {
      if (slots.every((childSlot) => childSlot.isEmpty)) {
        return _deleteStructureNode(state, enclosing);
      }
      if (slotIndex < slots.length - 1) {
        return _deleteCaretAt(state, <SlotSegment>[
          ...enclosing.parentPath,
          SlotSegment(node.id, slotIndex + 1),
        ], 0);
      }
      return _deleteCaretAt(state, enclosing.parentPath, enclosing.index + 1);
    }

    // Text is a single-slot wrapper, but an empty one is a placeholder atom,
    // not content to preserve. Delete mirrors Backspace by removing it.
    if (node is TextNode && slots.every((childSlot) => childSlot.isEmpty)) {
      return _deleteStructureNode(state, enclosing);
    }

    if (slotIndex < slots.length - 1) {
      return _deleteCaretAt(state, <SlotSegment>[
        ...enclosing.parentPath,
        SlotSegment(node.id, slotIndex + 1),
      ], 0);
    }
    // Unwrapping replaces the structure with its FIRST slot's content, so
    // every slot after the first must be empty or content would be lost.
    if (slots.skip(1).every((childSlot) => childSlot.isEmpty)) {
      return _unwrapFirstSlot(state, enclosing, caretAtEnd: true);
    }
    return _deleteCaretAt(state, enclosing.parentPath, enclosing.index + 1);
  }

  /// Deletes the selection, or the single node after the caret, in one slot.
  static EditorState _deleteForwardPlain(EditorState state) {
    final range = _affectedRange(state);
    if (range == null ||
        (range.start == range.end && range.end == range.slot.length)) {
      return state;
    }
    final start = range.start;
    final end = range.start == range.end ? range.end + 1 : range.end;
    final newSlot = range.slot.replaceRange(start, end, const <MathNode>[]);
    final caret = MathPosition(slotPath: range.path, offset: start);
    return EditorState(
      document: _withSlot(state.document, range.path, newSlot),
      selection: MathSelection.collapsed(caret),
    );
  }

  /// Deletes from the caret to the start of its slot (Ctrl+Backspace).
  ///
  /// With a collapsed caret, everything from the slot start to the caret is
  /// deleted. A non-collapsed selection is deleted instead, exactly as plain
  /// Backspace would delete it: the selection is normalized first, so a
  /// cross-slot selection deletes the whole siblings it covers. Stale
  /// carets/selections and a caret already at the slot start are no-ops. The
  /// caret lands at the range start.
  static EditorState deleteToSlotStart(EditorState state) {
    final range = _affectedRange(state);
    if (range == null) return state;
    final start = range.start == range.end ? 0 : range.start;
    if (range.start == range.end && range.end == 0) return state;
    final newSlot = range.slot.replaceRange(
      start,
      range.end,
      const <MathNode>[],
    );
    return EditorState(
      document: _withSlot(state.document, range.path, newSlot),
      selection: MathSelection.collapsed(
        MathPosition(slotPath: range.path, offset: start),
      ),
    );
  }

  /// Deletes from the caret to the end of its slot (Ctrl+Delete).
  ///
  /// With a collapsed caret, everything from the caret to the slot end is
  /// deleted. With a non-collapsed selection, deletion runs from the
  /// normalized range start to the slot end (a cross-slot selection is
  /// normalized first, covering whole siblings). Stale carets/selections
  /// and a caret already at the slot end are no-ops. The caret lands at the
  /// range start.
  static EditorState deleteToSlotEnd(EditorState state) {
    final range = _affectedRange(state);
    if (range == null) return state;
    final end = range.slot.length;
    if (range.start == range.end && range.start == end) return state;
    final newSlot = range.slot.replaceRange(
      range.start,
      end,
      const <MathNode>[],
    );
    return EditorState(
      document: _withSlot(state.document, range.path, newSlot),
      selection: MathSelection.collapsed(
        MathPosition(slotPath: range.path, offset: range.start),
      ),
    );
  }

  /// Moves the caret one position left, optionally [extend]ing the selection.
  ///
  /// [intoTopSlot] selects the visual rule (Left into a fraction
  /// goes up into its numerator).
  static EditorState moveLeft(
    EditorState state, {
    bool extend = false,
    bool intoTopSlot = false,
  }) => EditorState(
    document: state.document,
    selection: moveLeftSelection(
      state.document,
      state.selection,
      extend: extend,
      intoTopSlot: intoTopSlot,
    ),
  );

  /// Moves the caret one position right, optionally [extend]ing the selection.
  ///
  /// [intoTopSlot] selects the visual rule (Right out of a
  /// fraction's numerator skips its denominator).
  static EditorState moveRight(
    EditorState state, {
    bool extend = false,
    bool intoTopSlot = false,
  }) => EditorState(
    document: state.document,
    selection: moveRightSelection(
      state.document,
      state.selection,
      extend: extend,
      intoTopSlot: intoTopSlot,
    ),
  );

  /// Moves the caret to the next empty slot in document order.
  ///
  /// Returns [state] unchanged when no placeholder follows the caret; moving
  /// focus to the next field in that case is handled by the Flutter layer.
  static EditorState jumpToNextPlaceholder(EditorState state) {
    final found = nextPlaceholderAfter(state.document, state.selection.extent);
    if (found == null) return state;
    return EditorState(
      document: state.document,
      selection: MathSelection.collapsed(found),
    );
  }

  /// Returns the whole nodes covered by the selection's normalized effective
  /// range. The list is empty for a collapsed caret or a stale range that still
  /// cannot be lifted to one slot. It is used by the controller's
  /// `selectedLatex` getter.
  static List<MathNode> selectedNodes(EditorState state) {
    final range = _affectedRange(state);
    if (range == null || range.start == range.end) {
      return const <MathNode>[];
    }
    return List<MathNode>.unmodifiable(
      range.slot.children.sublist(range.start, range.end),
    );
  }
}
