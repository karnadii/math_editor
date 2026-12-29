/// Pure raw-LaTeX source-buffer and edit-session operations.
///
/// The shared controller owns history and invalidation. This helper owns the
/// source representation: locating a selected raw node, replacing it with a
/// same-id grapheme text node, validating transient states, and producing the
/// exact state for commit or cancel.
library;

import 'package:flutter/services.dart' show TextSelection;
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:math_editor_core/math_editor_core.dart';

typedef _Target = ({List<SlotSegment> path, int index, MathNode node});
typedef _RawTarget = ({List<SlotSegment> path, int index, MathNode node});

/// A grapheme-offset selection in one raw LaTeX source buffer.
///
/// Offsets are normalized only when an operation requests it; the raw direction
/// is retained so selection extension has the same anchor behavior as a text
/// field.
final class RawLatexSourceSelection {
  /// Creates a selection from grapheme offsets [base] and [extent].
  const RawLatexSourceSelection({required this.base, required this.extent});

  /// The selection anchor in grapheme offsets.
  final int base;

  /// The moving selection endpoint in grapheme offsets.
  final int extent;

  /// Whether the selection has no selected graphemes.
  bool get isCollapsed => base == extent;

  /// Returns a clamped, forward-ordered selection within `0..length`.
  RawLatexSourceSelection normalized(int length) {
    final first = base.clamp(0, length);
    final second = extent.clamp(0, length);
    return RawLatexSourceSelection(
      base: first <= second ? first : second,
      extent: first <= second ? second : first,
    );
  }

  /// Converts platform UTF-16 offsets, rejecting offsets inside a grapheme.
  static RawLatexSourceSelection? fromTextSelection(
    String source,
    TextSelection selection,
  ) {
    final buffer = RawLatexSourceBuffer(source);
    final base = buffer.utf16OffsetToGrapheme(selection.baseOffset);
    final extent = buffer.utf16OffsetToGrapheme(selection.extentOffset);
    if (base == null || extent == null) return null;
    return RawLatexSourceSelection(base: base, extent: extent);
  }

  /// Converts this selection to platform UTF-16 offsets.
  TextSelection toTextSelection(String source) {
    final buffer = RawLatexSourceBuffer(source);
    return TextSelection(
      baseOffset: buffer.graphemeOffsetToUtf16(base.clamp(0, buffer.length))!,
      extentOffset: buffer.graphemeOffsetToUtf16(
        extent.clamp(0, buffer.length),
      )!,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RawLatexSourceSelection &&
      other.base == base &&
      other.extent == extent;

  @override
  int get hashCode => Object.hash(base, extent);
}

/// The immutable result of one source-buffer edit.
typedef RawLatexSourceEdit = ({
  String source,
  RawLatexSourceSelection selection,
});

/// Pure literal editing operations over one raw LaTeX source string.
///
/// Every offset is a grapheme offset. No operation parses LaTeX or leaves the
/// buffer, and UTF-16 conversion rejects positions inside a grapheme.
final class RawLatexSourceBuffer {
  /// Creates a buffer over [source].
  const RawLatexSourceBuffer(this.source);

  /// The verbatim source text.
  final String source;

  /// The number of grapheme clusters in [source].
  int get length => source.characters.length;

  /// Returns the selected plain source, or an empty string for no selection.
  String selectedText(RawLatexSourceSelection selection) {
    final normalized = selection.normalized(length);
    if (normalized.isCollapsed) return '';
    return source.characters
        .toList()
        .sublist(normalized.base, normalized.extent)
        .join();
  }

  /// Replaces [selection] with literal [text] and collapses after the insertion.
  RawLatexSourceEdit replace(RawLatexSourceSelection selection, String text) {
    final normalized = selection.normalized(length);
    final graphemes = source.characters.toList();
    final inserted = text.characters.toList();
    graphemes.replaceRange(normalized.base, normalized.extent, inserted);
    final caret = normalized.base + inserted.length;
    return (
      source: graphemes.join(),
      selection: RawLatexSourceSelection(base: caret, extent: caret),
    );
  }

  /// Inserts literal [text] at [selection], replacing selected source.
  RawLatexSourceEdit insert(RawLatexSourceSelection selection, String text) =>
      replace(selection, text);

  /// Deletes the selection or one grapheme before a collapsed caret.
  RawLatexSourceEdit backspace(RawLatexSourceSelection selection) =>
      _delete(selection, forward: false);

  /// Deletes the selection or one grapheme after a collapsed caret.
  RawLatexSourceEdit delete(RawLatexSourceSelection selection) =>
      _delete(selection, forward: true);

  RawLatexSourceEdit _delete(
    RawLatexSourceSelection selection, {
    required bool forward,
  }) {
    final normalized = selection.normalized(length);
    var start = normalized.base;
    var end = normalized.extent;
    if (normalized.isCollapsed) {
      if (forward) {
        if (start == length) return _unchanged(selection);
        end = start + 1;
      } else {
        if (start == 0) return _unchanged(selection);
        start--;
      }
    }
    return replace(RawLatexSourceSelection(base: start, extent: end), '');
  }

  RawLatexSourceEdit _unchanged(RawLatexSourceSelection selection) => (
    source: source,
    selection: RawLatexSourceSelection(
      base: selection.base.clamp(0, length),
      extent: selection.extent.clamp(0, length),
    ),
  );

  /// Moves left by one grapheme, or to the start of a selected range.
  RawLatexSourceSelection moveLeft(
    RawLatexSourceSelection selection, {
    bool extend = false,
  }) {
    final normalized = selection.normalized(length);
    final target = selection.isCollapsed
        ? (normalized.base > 0 ? normalized.base - 1 : 0)
        : extend
        ? (selection.extent > 0 ? selection.extent - 1 : 0)
        : normalized.base;
    return _moveTo(selection, target, extend: extend);
  }

  /// Moves right by one grapheme, or to the end of a selected range.
  RawLatexSourceSelection moveRight(
    RawLatexSourceSelection selection, {
    bool extend = false,
  }) {
    final normalized = selection.normalized(length);
    final target = selection.isCollapsed
        ? (normalized.extent < length ? normalized.extent + 1 : length)
        : extend
        ? (selection.extent < length ? selection.extent + 1 : length)
        : normalized.extent;
    return _moveTo(selection, target, extend: extend);
  }

  /// Moves to the source start, optionally extending the selection.
  RawLatexSourceSelection home(
    RawLatexSourceSelection selection, {
    bool extend = false,
  }) => _moveTo(selection, 0, extend: extend);

  /// Moves to the source end, optionally extending the selection.
  RawLatexSourceSelection end(
    RawLatexSourceSelection selection, {
    bool extend = false,
  }) => _moveTo(selection, length, extend: extend);

  /// Consumes an Up action without changing the source selection.
  RawLatexSourceSelection up(RawLatexSourceSelection selection) => selection;

  /// Consumes a Down action without changing the source selection.
  RawLatexSourceSelection down(RawLatexSourceSelection selection) => selection;

  /// Selects the complete source buffer.
  RawLatexSourceSelection selectAll() =>
      RawLatexSourceSelection(base: 0, extent: length);

  RawLatexSourceSelection _moveTo(
    RawLatexSourceSelection selection,
    int target, {
    required bool extend,
  }) {
    if (!extend) {
      return RawLatexSourceSelection(base: target, extent: target);
    }
    return RawLatexSourceSelection(base: selection.base, extent: target);
  }

  /// Converts a grapheme offset to a UTF-16 offset, or returns null if invalid.
  int? graphemeOffsetToUtf16(int offset) {
    if (offset < 0 || offset > length) return null;
    var utf16 = 0;
    var grapheme = 0;
    for (final value in source.characters) {
      if (grapheme == offset) return utf16;
      utf16 += value.length;
      grapheme++;
    }
    return grapheme == offset ? utf16 : null;
  }

  /// Converts a UTF-16 offset to a grapheme offset, rejecting split clusters.
  int? utf16OffsetToGrapheme(int offset) {
    if (offset < 0 || offset > source.length) return null;
    var utf16 = 0;
    var grapheme = 0;
    for (final value in source.characters) {
      if (utf16 == offset) return grapheme;
      utf16 += value.length;
      grapheme++;
    }
    return utf16 == offset ? grapheme : null;
  }
}

/// An immutable description of one raw-LaTeX source edit.
///
/// Create a session with [RawLatexEditSession.start]. All operations are pure:
/// callers apply the returned [EditorState] through the owning controller's
/// transient transaction so entry and intermediate edits remain outside undo.
final class RawLatexEditSession {
  const RawLatexEditSession._({
    required this.baseline,
    required this.transientState,
    required this.nodeId,
    required this.source,
    required this.parentPath,
    required this.index,
  });

  /// Starts a source session for the selected raw node identified by [nodeId].
  ///
  /// The current normalized selection must cover exactly that node in its
  /// immediate parent slot. Returns null for a missing, unselected, or non-raw
  /// target. The transient text node keeps the raw id and receives one fresh
  /// controller-owned symbol id per source grapheme.
  static RawLatexEditSession? start({
    required EditorState state,
    required String nodeId,
    required IdGenerator ids,
  }) {
    final target = _findRaw(state.document, nodeId);
    if (target == null || !_selectsTarget(state, target)) return null;
    return _startTarget(state, target, ids);
  }

  /// Starts a source session when the normalized selection is exactly one raw
  /// node in its immediate parent slot.
  ///
  /// Returns null for a collapsed, cross-slot, structured, or stale selection.
  static RawLatexEditSession? startForSelection({
    required EditorState state,
    required IdGenerator ids,
  }) {
    final selection = state.selection.normalized(state.document);
    if (!_samePath(selection.base.slotPath, selection.extent.slotPath)) {
      return null;
    }
    final first = selection.base.offset;
    final second = selection.extent.offset;
    if ((first - second).abs() != 1) return null;
    final slot = _safeSlotAtPath(state.document, selection.base.slotPath);
    if (slot == null) return null;
    final index = first < second ? first : second;
    if (index < 0 || index >= slot.length) return null;
    final node = slot.children[index];
    if (node is! EditableSourceNode) return null;
    return _startTarget(state, (
      path: List<SlotSegment>.unmodifiable(selection.base.slotPath),
      index: index,
      node: node,
    ), ids);
  }

  static RawLatexEditSession _startTarget(
    EditorState state,
    _RawTarget target,
    IdGenerator ids,
  ) {
    final source = (target.node as EditableSourceNode).editableSource;
    final text = TextNode(id: target.node.id, body: _textBody(source, ids));
    final path = <SlotSegment>[...target.path, SlotSegment(target.node.id, 0)];
    final length = source.characters.length;
    return RawLatexEditSession._(
      baseline: state,
      transientState: EditorState(
        document: _replaceTarget(state.document, target, <MathNode>[text]),
        selection: MathSelection(
          base: MathPosition(slotPath: path, offset: 0),
          extent: MathPosition(slotPath: path, offset: length),
        ),
      ),
      nodeId: target.node.id,
      source: source,
      parentPath: target.path,
      index: target.index,
    );
  }

  /// The exact editor snapshot restored by cancel or an unchanged commit.
  final EditorState baseline;

  /// The same-id text snapshot produced when the session started.
  final EditorState transientState;

  /// The original raw node id, reused by the transient and first committed root.
  final String nodeId;

  /// The original verbatim raw source.
  final String source;

  /// The immediate parent slot path containing the edited node.
  final List<SlotSegment> parentPath;

  /// The target node's index in [parentPath].
  final int index;

  /// The transient text-body path used by source selections.
  List<SlotSegment> get textPath => <SlotSegment>[
    ...parentPath,
    SlotSegment(nodeId, 0),
  ];

  /// Whether [state] still contains this session's valid transient text node.
  ///
  /// A replacement, moved target, duplicate id, malformed symbol body, or
  /// non-grapheme symbol makes the session stale.
  bool isValid(EditorState state) => sourceIn(state) != null;

  /// Whether [selection] addresses only this session's transient text body.
  ///
  /// The current state's selection is checked when [selection] omitted.
  bool isSelectionValid(EditorState state, [MathSelection? selection]) {
    final source = sourceIn(state);
    if (source == null) return false;
    return _addressesText(
      selection ?? state.selection,
      textPath,
      source.characters.length,
    );
  }

  /// Reads the current source, or returns null when the session is stale.
  String? sourceIn(EditorState state) {
    if (!_uniqueIds(state.document)) return null;
    final target = _findText(state.document, nodeId);
    if (target == null ||
        target.node.id != nodeId ||
        !_samePath(target.path, parentPath) ||
        target.index != index) {
      return null;
    }
    final body = target.node.body;
    final source = StringBuffer();
    for (final child in body.children) {
      if (child is! SymbolNode ||
          child.kind != SymbolKind.text ||
          child.value.characters.length != 1) {
        return null;
      }
      source.write(child.value);
    }
    final result = source.toString();
    return result.characters.length == body.length ? result : null;
  }

  /// Reads the current source selection in grapheme offsets.
  ///
  /// Returns null when the session or selection is outside its transient body.
  RawLatexSourceSelection? sourceSelectionIn(EditorState state) {
    if (!isSelectionValid(state)) return null;
    return RawLatexSourceSelection(
      base: state.selection.base.offset,
      extent: state.selection.extent.offset,
    );
  }

  /// Applies literal [source] and a grapheme [selection] to the transient body.
  ///
  /// Returns null for a stale session or a selection outside the replacement.
  EditorState? applySource(
    EditorState state,
    String source,
    RawLatexSourceSelection selection, {
    required IdGenerator ids,
  }) {
    if (!isValid(state)) return null;
    final length = source.characters.length;
    if (selection.base < 0 ||
        selection.base > length ||
        selection.extent < 0 ||
        selection.extent > length) {
      return null;
    }
    return apply(
      state,
      source,
      selection: MathSelection(
        base: MathPosition(slotPath: textPath, offset: selection.base),
        extent: MathPosition(slotPath: textPath, offset: selection.extent),
      ),
      ids: ids,
    );
  }

  /// Produces a transient state containing [source] without adding history.
  ///
  /// A supplied [selection] must address the replacement text body. When it is
  /// omitted the caret lands at the source end. Returns null for a stale session
  /// or invalid selection.
  EditorState? apply(
    EditorState state,
    String source, {
    MathSelection? selection,
    required IdGenerator ids,
  }) {
    if (!isValid(state)) return null;
    final target = _findText(state.document, nodeId);
    if (target == null) return null;
    final text = TextNode(id: nodeId, body: _textBody(source, ids));
    final length = source.characters.length;
    if (selection != null && !_addressesText(selection, textPath, length)) {
      return null;
    }
    return EditorState(
      document: _replaceTarget(state.document, target, <MathNode>[text]),
      selection:
          selection ??
          MathSelection.collapsed(
            MathPosition(slotPath: textPath, offset: length),
          ),
    );
  }

  /// Produces the committed state and whether content changed.
  ///
  /// Unchanged source restores [baseline] with `changed == false`. Truly empty
  /// source removes only the target. Non-empty source that decodes to zero roots
  /// remains an exact raw node, as does [LatexDecodeException]. Valid structured
  /// roots reuse [nodeId] for the first root. A non-collapsed source selection
  /// selects all roots; otherwise the caret lands immediately after them.
  /// Returns null when stale.
  ({EditorState state, bool changed})? commit(
    EditorState state, {
    required IdGenerator ids,
  }) {
    final source = sourceIn(state);
    if (source == null) return null;
    if (source == this.source) {
      return (state: baseline, changed: false);
    }

    List<MathNode> roots;
    if (source.isEmpty) {
      roots = <MathNode>[];
    } else {
      try {
        roots = List<MathNode>.of(
          mathDocumentFromLatex(source, ids: ids).root.children,
        );
      } on LatexDecodeException {
        roots = <MathNode>[];
      }
      // Comments and whitespace can be accepted by the codec while producing
      // no atoms. They are still non-empty source and must remain recoverable.
      if (roots.isEmpty) {
        roots = <MathNode>[RawLatexNode(id: nodeId, latex: source)];
      }
    }
    if (roots.isNotEmpty) roots[0] = roots.first.withId(nodeId);

    final target = _findText(state.document, nodeId);
    if (target == null) return null;
    final document = _replaceTarget(state.document, target, roots);
    final selection = isSelectionValid(state) ? state.selection : null;
    final MathSelection nextSelection;
    if (roots.isEmpty) {
      nextSelection = MathSelection.collapsed(
        MathPosition(slotPath: parentPath, offset: index),
      );
    } else if (selection != null && !selection.isCollapsed) {
      nextSelection = MathSelection(
        base: MathPosition(slotPath: parentPath, offset: index),
        extent: MathPosition(
          slotPath: parentPath,
          offset: index + roots.length,
        ),
      );
    } else {
      nextSelection = MathSelection.collapsed(
        MathPosition(slotPath: parentPath, offset: index + roots.length),
      );
    }
    return (
      state: EditorState(document: document, selection: nextSelection),
      changed: true,
    );
  }

  /// Returns the exact [baseline] for cancellation.
  EditorState cancel() => baseline;
}

MathSlot _textBody(String source, IdGenerator ids) => MathSlot(<MathNode>[
  for (final grapheme in source.characters)
    SymbolNode(id: ids.next(), value: grapheme, kind: SymbolKind.text),
]);

_RawTarget? _findRaw(MathDocument document, String nodeId) {
  _RawTarget? visit(MathSlot slot, List<SlotSegment> path) {
    for (var i = 0; i < slot.length; i++) {
      final node = slot.children[i];
      if (node is EditableSourceNode && node.id == nodeId) {
        return (
          path: List<SlotSegment>.unmodifiable(path),
          index: i,
          node: node,
        );
      }
      for (var s = 0; s < node.slots.length; s++) {
        final found = visit(node.slots[s], <SlotSegment>[
          ...path,
          SlotSegment(node.id, s),
        ]);
        if (found != null) return found;
      }
    }
    return null;
  }

  return visit(document.root, const <SlotSegment>[]);
}

({List<SlotSegment> path, int index, TextNode node})? _findText(
  MathDocument document,
  String nodeId,
) {
  ({List<SlotSegment> path, int index, TextNode node})? visit(
    MathSlot slot,
    List<SlotSegment> path,
  ) {
    for (var i = 0; i < slot.length; i++) {
      final node = slot.children[i];
      if (node is TextNode && node.id == nodeId) {
        return (
          path: List<SlotSegment>.unmodifiable(path),
          index: i,
          node: node,
        );
      }
      for (var s = 0; s < node.slots.length; s++) {
        final found = visit(node.slots[s], <SlotSegment>[
          ...path,
          SlotSegment(node.id, s),
        ]);
        if (found != null) return found;
      }
    }
    return null;
  }

  return visit(document.root, const <SlotSegment>[]);
}

bool _selectsTarget(EditorState state, _RawTarget target) {
  final selection = state.selection.normalized(state.document);
  if (!_samePath(selection.base.slotPath, target.path) ||
      !_samePath(selection.extent.slotPath, target.path)) {
    return false;
  }
  final first = selection.base.offset;
  final second = selection.extent.offset;
  return (first == target.index && second == target.index + 1) ||
      (second == target.index && first == target.index + 1);
}

bool _addressesText(
  MathSelection selection,
  List<SlotSegment> path,
  int length,
) =>
    _samePath(selection.base.slotPath, path) &&
    _samePath(selection.extent.slotPath, path) &&
    selection.base.offset >= 0 &&
    selection.base.offset <= length &&
    selection.extent.offset >= 0 &&
    selection.extent.offset <= length;

MathDocument _replaceTarget(
  MathDocument document,
  _Target target,
  Iterable<MathNode> replacements,
) {
  final slot = _slotAtPath(document, target.path);
  final updated = slot.replaceRange(
    target.index,
    target.index + 1,
    replacements,
  );
  final root = _replaceInSlot(
    document.root,
    target.path,
    updated.withNormalizedScriptBases(),
  );
  assert(_uniqueIds(MathDocument(root: root)), 'Duplicate node id');
  return MathDocument(root: root);
}

MathSlot? _safeSlotAtPath(MathDocument document, List<SlotSegment> path) {
  var slot = document.root;
  for (final segment in path) {
    final index = slot.children.indexWhere(
      (child) => child.id == segment.nodeId,
    );
    if (index < 0) return null;
    final slots = slot.children[index].slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) return null;
    slot = slots[segment.slotIndex];
  }
  return slot;
}

MathSlot _slotAtPath(MathDocument document, List<SlotSegment> path) {
  var slot = document.root;
  for (final segment in path) {
    final index = slot.children.indexWhere(
      (child) => child.id == segment.nodeId,
    );
    if (index < 0) {
      throw ArgumentError.value(
        segment.nodeId,
        'nodeId',
        'Node not found in slot',
      );
    }
    final slots = slot.children[index].slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) {
      throw RangeError.range(
        segment.slotIndex,
        0,
        slots.length - 1,
        'slotIndex',
      );
    }
    slot = slots[segment.slotIndex];
  }
  return slot;
}

MathSlot _replaceInSlot(
  MathSlot slot,
  List<SlotSegment> path,
  MathSlot replacement,
) {
  if (path.isEmpty) return replacement;
  final segment = path.first;
  final index = slot.children.indexWhere((child) => child.id == segment.nodeId);
  if (index < 0) {
    throw ArgumentError.value(
      segment.nodeId,
      'nodeId',
      'Node not found in slot',
    );
  }
  final node = slot.children[index];
  if (segment.slotIndex < 0 || segment.slotIndex >= node.slots.length) {
    throw RangeError.range(
      segment.slotIndex,
      0,
      node.slots.length - 1,
      'slotIndex',
    );
  }
  final child = _replaceInSlot(
    node.slots[segment.slotIndex],
    path.sublist(1),
    replacement,
  );
  return slot.replaceRange(index, index + 1, <MathNode>[
    node.withSlot(segment.slotIndex, child),
  ]);
}

bool _uniqueIds(MathDocument document) {
  final ids = <String>{};
  bool visit(MathSlot slot) {
    for (final node in slot.children) {
      if (!ids.add(node.id)) return false;
      for (final child in node.slots) {
        if (!visit(child)) return false;
      }
    }
    return true;
  }

  return visit(document.root);
}

bool _samePath(List<SlotSegment> first, List<SlotSegment> second) {
  if (first.length != second.length) return false;
  for (var i = 0; i < first.length; i++) {
    if (first[i] != second[i]) return false;
  }
  return true;
}
