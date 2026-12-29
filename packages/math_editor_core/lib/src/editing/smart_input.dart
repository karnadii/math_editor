/// Smart structural input rules.
///
/// Every function is a pure `EditorState → EditorState` transform layered on
/// top of [EditorActions]; input is never mutated. The term-aware
/// `/`, script creation, delimiter pairs, structure-aware Backspace/Delete
/// and placeholder `Tab` all live here so the shared editor
/// primitives and the Flutter controller stay small.
library;

import 'package:meta/meta.dart';

import '../model/fallback_ids.dart' show fallbackIdGenerator;
import '../model/ast.dart';
import '../model/construct_policy.dart';
import '../model/id_generator.dart';
import '../model/math_document.dart';
import '../model/symbol_registry.dart'
    show MathSymbolCategory, MathSymbolRegistry, canonicalSymbolSource;
import '../selection/caret_order.dart' show compareCaretPositions, resolveCaret;
import '../selection/math_position.dart';
import '../selection/math_selection.dart';
import '../selection/slot_path.dart';
import '../selection/slot_segment.dart';
import 'editor_actions.dart';
import 'editor_state.dart';

/// Result of a `Tab` press on an [EditorState].
///
/// [state] is the state after jumping to the next empty placeholder. When no
/// placeholder follows the caret the state is unchanged and
/// [moveFocusToNextField] is true, telling the Flutter layer to move focus.
@immutable
final class TabResult {
  /// Creates a tab result from [state] and [moveFocusToNextField].
  const TabResult({required this.state, required this.moveFocusToNextField});

  /// The editor state after the tab press.
  final EditorState state;

  /// Whether focus should move to the next field.
  final bool moveFocusToNextField;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TabResult &&
          other.state == state &&
          other.moveFocusToNextField == moveFocusToNextField;

  @override
  int get hashCode => Object.hash(state, moveFocusToNextField);

  @override
  String toString() =>
      'TabResult(state: $state, '
      'moveFocusToNextField: $moveFocusToNextField)';
}

/// A normalized, same-slot span of children.
class _Range {
  const _Range(this.path, this.start, this.end, this.slot);

  final List<SlotSegment> path;
  final int start;
  final int end;
  final MathSlot slot;
}

bool _pathsEqual(List<SlotSegment> first, List<SlotSegment> second) {
  if (first.length != second.length) return false;
  for (var i = 0; i < first.length; i++) {
    if (first[i] != second[i]) return false;
  }
  return true;
}

_Range? _sameSlotRange(EditorState state) {
  final selection = state.selection.normalized(state.document);
  if (!_pathsEqual(selection.base.slotPath, selection.extent.slotPath)) {
    return null;
  }
  final path = selection.base.slotPath;
  final slot = slotAtPath(state.document, path);
  final base = selection.base.offset;
  final extent = selection.extent.offset;
  final start = base < extent ? base : extent;
  final end = base < extent ? extent : base;
  if (start < 0 || end > slot.length || start > end) return null;
  return _Range(path, start, end, slot);
}

/// Path-copies [document], replacing the slot at [path].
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
  final child = _replaceInSlot(
    slots[segment.slotIndex],
    path.sublist(1),
    replacement,
  );
  final updated = node.withSlot(segment.slotIndex, child);
  return slot.replaceRange(index, index + 1, <MathNode>[updated]);
}

/// A symbol that ends the term preceding a `/`.
///
/// Only a binary operator, a relation or an *open* delimiter symbol breaks a
/// term. A complete [DelimiterNode] is a closed group, so `(a+b)/` wraps the
/// whole group into the numerator.
///
/// A sum, an integral or a limit applies to the whole fraction after it, and a
/// comma or a word separates two terms, so none of them joins the numerator.
bool _isTermBreaker(MathNode node) => switch (node) {
  SymbolNode(:final kind) =>
    kind == SymbolKind.operator ||
        kind == SymbolKind.relation ||
        kind == SymbolKind.open ||
        kind == SymbolKind.punctuation,
  BigOpNode() || TextNode() => true,
  _ => false,
};

/// A node with editable slots is a structure.
bool _isStructure(MathNode node) => node.slots.isNotEmpty;

/// A collapsed caret at [offset] in the slot addressed by [path].
EditorState _caretAt(EditorState state, List<SlotSegment> path, int offset) =>
    EditorState(
      document: state.document,
      selection: MathSelection.collapsed(
        MathPosition(slotPath: path, offset: offset),
      ),
    );

/// The editable structure owning the slot addressed by [path], if any.
({List<SlotSegment> parentPath, MathSlot parentSlot, int index, MathNode node})?
_enclosingStructure(EditorState state, List<SlotSegment> path) {
  if (path.isEmpty) return null;
  final parentPath = path.sublist(0, path.length - 1);
  final parentSlot = slotAtPath(state.document, parentPath);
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

/// Replaces a structure with the content of its first slot.
///
/// Only called when every other slot is empty, so no content is lost. The
/// caret lands at the start of the content now in the parent slot, except
/// when the unwrap came from an empty last slot: there the caret stays after
/// the recovered content (the clarification).
EditorState _unwrapToFirstSlot(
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

/// Whether a script inserted at [offset] will be encoded with a leading `{}`
/// base by the codec (a script first in a slot or after another
/// script). Decode records that as [ScriptNode.explicitBase], so the flag must
/// be set when the node is created for structural equality to stay lossless.
bool _needsExplicitBase(MathSlot slot, int offset) =>
    offset == 0 ||
    (offset > 0 &&
        offset <= slot.length &&
        slot.children[offset - 1] is ScriptNode);

(String, String) _delimiterPair(String key) => switch (key) {
  '(' => ('(', ')'),
  '[' => ('[', ']'),
  '{' => (r'\{', r'\}'),
  '|' => ('|', '|'),
  _ => throw ArgumentError.value(key, 'key', 'Unsupported opening delimiter'),
};

String _canonicalCloser(String value) => value == r'\}' ? '}' : value;

bool _closerMatches(String typed, String right) =>
    _canonicalCloser(typed) == _canonicalCloser(right);

/// Stateless collection of the smart structural input transforms.
abstract final class SmartInput {
  /// Whether [operator] is a summation or product big operator whose
  /// lower limit hosts usually prefill with `n=`.
  static bool isSummationOperator(String operator) =>
      operator == r'\sum' || operator == r'\prod';

  /// The `n=` lower-limit prefill for a summation/product.
  ///
  /// Used only on typed/inserted input when the host policy enables
  /// [MathConstructPolicy.prefillSumLowerLimit]; decoded documents are
  /// never prefilled.
  static MathSlot summationLowerPrefill(IdGenerator ids) => MathSlot(<MathNode>[
    SymbolNode(id: ids.next(), value: 'n', kind: SymbolKind.variable),
    SymbolNode(id: ids.next(), value: '=', kind: SymbolKind.relation),
  ]);

  /// The `/` rule: wrap the preceding term in a fraction.
  ///
  /// The term is the maximal run of atoms before the caret, stopping at a
  /// binary operator, relation, open delimiter or the slot start. When the
  /// selection is non-empty, that selection is wrapped instead and the caret
  /// goes to the empty denominator. When there is no term to grab (slot
  /// start, right after an operator, or an empty field) the empty numerator
  /// is created and the caret goes there, ready for the first digit.
  static EditorState wrapTermInFraction(EditorState state, {IdGenerator? ids}) {
    final range = _sameSlotRange(state);
    if (range != null && range.start != range.end) {
      return EditorActions.wrapInFraction(state, ids: ids);
    }
    final caret = state.selection.normalized(state.document).extent;
    final path = caret.slotPath;
    final slot = slotAtPath(state.document, path);
    var start = caret.offset > slot.length ? slot.length : caret.offset;
    var i = start - 1;
    while (i >= 0) {
      final child = slot.children[i];
      if (_isTermBreaker(child)) break;
      // A matching closer is not a term boundary — include the whole
      // balanced group so `a+(b)/` wraps `(b)`, not just `b`.
      if (child is SymbolNode && child.kind == SymbolKind.close) {
        var depth = 0;
        var j = i;
        for (; j >= 0; j--) {
          final candidate = slot.children[j];
          if (candidate is SymbolNode && candidate.kind == SymbolKind.close) {
            depth++;
          }
          if (candidate is SymbolNode && candidate.kind == SymbolKind.open) {
            depth--;
            if (depth == 0) break;
          }
        }
        if (j >= 0) {
          start = j;
          i = j - 1;
          continue;
        }
      }
      start = i;
      i--;
    }
    if (start == caret.offset) {
      // Nothing to grab. Insert an empty fraction and enter its numerator
      // instead of landing in the denominator. EditorActions.wrapInFraction
      // keeps its documented denominator behaviour for collapsed callers;
      // only the `/` smart rule needs this numerator variant.
      final fractionId = (ids ?? fallbackIdGenerator(state.document)).next();
      final fraction = FractionNode(
        id: fractionId,
        numerator: MathSlot.empty,
        denominator: MathSlot.empty,
      );
      final newSlot = slot.replaceRange(start, start, <MathNode>[fraction]);
      return EditorState(
        document: _withSlot(state.document, path, newSlot),
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[...path, SlotSegment(fractionId, 0)],
            offset: 0,
          ),
        ),
      );
    }
    final termSelection = MathSelection(
      base: MathPosition(slotPath: path, offset: start),
      extent: MathPosition(slotPath: path, offset: caret.offset),
    );
    return EditorActions.wrapInFraction(
      EditorState(document: state.document, selection: termSelection),
      ids: ids,
    );
  }

  /// The square rule: attach an exponent `2` to a real base, atomically.
  ///
  /// A collapsed caret after a base atom appends a superscript script
  /// holding `2` and lands after it. An already powered term (`x^3`, the
  /// caret inside its exponent or right after it) is grouped first, so
  /// squaring yields `(x^3)^2` instead of editing the old exponent into
  /// `x^32`. A non-collapsed same-slot selection is wrapped in parentheses
  /// and squared, never deleted. A caret with no base before it — at the
  /// start of a slot, or right after an operator, relation, opening
  /// delimiter or punctuation — instead inserts an editable placeholder
  /// base (an empty parenthesised group) squared, `\left(\right)^2`, with
  /// the caret inside the empty base ready for the first typed atom, so a
  /// square key tap on an empty field never leaves a bare stray `2`. The
  /// whole transform is one pure state change, which the controller
  /// records as one undo group.
  static EditorState square(EditorState state, {IdGenerator? ids}) {
    final normalized = state.selection.normalized(state.document);
    if (resolveCaret(state.document, normalized.base) == null ||
        resolveCaret(state.document, normalized.extent) == null) {
      return state;
    }
    final generator = ids ?? fallbackIdGenerator(state.document);

    // A same-slot selection is grouped and squared as one term.
    final range = _sameSlotRange(state);
    if (range != null && range.start < range.end) {
      final delimiter = DelimiterNode(
        id: generator.next(),
        left: '(',
        right: ')',
        body: MathSlot(
          List<MathNode>.of(
            range.slot.children.sublist(range.start, range.end),
          ),
        ),
      );
      final script = _squareScript(generator);
      final newSlot = range.slot.replaceRange(range.start, range.end, [
        delimiter,
        script,
      ]);
      return EditorState(
        document: _withSlot(state.document, range.path, newSlot),
        selection: MathSelection.collapsed(
          MathPosition(slotPath: range.path, offset: range.start + 2),
        ),
      );
    }
    if (!state.selection.isCollapsed) return state;

    final caret = normalized.extent;
    final path = caret.slotPath;

    // The caret inside a superscript belongs to the whole powered term in
    // the parent slot: group that term instead of appending to the exponent.
    if (path.isNotEmpty) {
      final segment = path.last;
      final parentPath = path.sublist(0, path.length - 1);
      final parentSlot = slotAtPath(state.document, parentPath);
      final index = childIndexInSlot(parentSlot, segment.nodeId);
      final owner = parentSlot.children[index];
      if (owner is ScriptNode &&
          segment.slotIndex == 0 &&
          owner.superscript != null) {
        return _squarePoweredTerm(
          state,
          parentPath,
          parentSlot,
          index,
          generator,
        );
      }
    }

    final slot = slotAtPath(state.document, path);
    final offset = caret.offset > slot.length ? slot.length : caret.offset;
    if (offset == 0) {
      return _squarePlaceholder(state, path, slot, offset, generator);
    }
    final previousIndex = offset - 1;
    final previous = slot.children[previousIndex];
    if (previous is ScriptNode) {
      return _squarePoweredTerm(state, path, slot, previousIndex, generator);
    }
    if (!_isSquareBase(previous)) {
      // No base to attach to, but only a separator predecessor gets the
      // placeholder base: after an operator, relation, opening delimiter
      // or punctuation the user is plainly starting a new term. Other
      // non-bases (a big operator whose script would read as a limit, a
      // text/raw/command node) keep declining unchanged.
      if (previous is SymbolNode &&
          (previous.kind == SymbolKind.operator ||
              previous.kind == SymbolKind.relation ||
              previous.kind == SymbolKind.open ||
              previous.kind == SymbolKind.punctuation)) {
        return _squarePlaceholder(state, path, slot, offset, generator);
      }
      return state;
    }
    final script = _squareScript(generator);
    final newSlot = slot.replaceRange(offset, offset, <MathNode>[script]);
    return EditorState(
      document: _withSlot(state.document, path, newSlot),
      selection: MathSelection.collapsed(
        MathPosition(slotPath: path, offset: offset + 1),
      ),
    );
  }

  /// The `2` superscript [square] attaches after its base.
  static ScriptNode _squareScript(IdGenerator generator) => ScriptNode(
    id: generator.next(),
    superscript: MathSlot(<MathNode>[
      SymbolNode(id: generator.next(), value: '2', kind: SymbolKind.number),
    ]),
  );

  /// Inserts the placeholder base [square] creates when no real base
  /// precedes the caret: an empty parenthesised group followed by the
  /// square script, with the caret inside the empty body. The group is a
  /// DelimiterNode body slot, so it renders as the usual empty-slot
  /// placeholder, `Tab` can find it, and the first typed atom simply
  /// fills it (`\left(x\right)^2`).
  static EditorState _squarePlaceholder(
    EditorState state,
    List<SlotSegment> path,
    MathSlot slot,
    int offset,
    IdGenerator generator,
  ) {
    final baseId = generator.next();
    final base = DelimiterNode(
      id: baseId,
      left: '(',
      right: ')',
      body: MathSlot.empty,
    );
    final script = _squareScript(generator);
    final newSlot = slot.replaceRange(offset, offset, <MathNode>[base, script]);
    return EditorState(
      document: _withSlot(state.document, path, newSlot),
      selection: MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[...path, SlotSegment(baseId, 0)],
          offset: 0,
        ),
      ),
    );
  }

  /// Whether [node] can carry a square exponent directly.
  static bool _isSquareBase(MathNode node) {
    if (node is SymbolNode) {
      return node.kind == SymbolKind.variable ||
          node.kind == SymbolKind.number ||
          node.kind == SymbolKind.close;
    }
    // Scripts are handled by grouping, big operators would read their
    // script as a limit, and text/raw/command nodes are not math bases.
    return node is! ScriptNode &&
        node is! BigOpNode &&
        node is! TextNode &&
        node is! RawLatexNode &&
        node is! CommandBufferNode;
  }

  /// The start index of the base [ScriptNode] at [scriptIndex] squares, or
  /// null when the script has no single base atom before it. A flat closing
  /// fence balances back to its opener so `(x+1)^2` groups the whole pair.
  static int? _poweredBaseStart(MathSlot slot, int scriptIndex) {
    final script = slot.children[scriptIndex] as ScriptNode;
    if (script.explicitBase || scriptIndex == 0) return null;
    final baseIndex = scriptIndex - 1;
    final base = slot.children[baseIndex];
    if (base is SymbolNode && base.kind == SymbolKind.number) {
      // A script follows the last digit, but the entire number is its base.
      var start = baseIndex;
      while (start > 0) {
        final previous = slot.children[start - 1];
        if (previous is! SymbolNode || previous.kind != SymbolKind.number) {
          break;
        }
        start--;
      }
      return start;
    }
    if (base is SymbolNode && base.kind == SymbolKind.close) {
      var depth = 0;
      for (var j = baseIndex; j >= 0; j--) {
        final candidate = slot.children[j];
        if (candidate is! SymbolNode) continue;
        if (candidate.kind == SymbolKind.close) depth++;
        if (candidate.kind == SymbolKind.open) {
          depth--;
          if (depth == 0) return j;
        }
      }
      return null;
    }
    return _isSquareBase(base) ? baseIndex : null;
  }

  /// Groups the powered term ending at [scriptIndex] in [slot] and squares
  /// the group: `(x^3)^2`. Returns [state] unchanged when the script has no
  /// groupable base.
  static EditorState _squarePoweredTerm(
    EditorState state,
    List<SlotSegment> path,
    MathSlot slot,
    int scriptIndex,
    IdGenerator generator,
  ) {
    final start = _poweredBaseStart(slot, scriptIndex);
    if (start == null) return state;
    final delimiter = DelimiterNode(
      id: generator.next(),
      left: '(',
      right: ')',
      body: MathSlot(
        List<MathNode>.of(slot.children.sublist(start, scriptIndex + 1)),
      ),
    );
    final script = _squareScript(generator);
    final newSlot = slot.replaceRange(start, scriptIndex + 1, <MathNode>[
      delimiter,
      script,
    ]);
    return EditorState(
      document: _withSlot(state.document, path, newSlot),
      selection: MathSelection.collapsed(
        MathPosition(slotPath: path, offset: start + 2),
      ),
    );
  }

  /// Whether a script character at the caret would have no operand:
  /// slot start, or preceded by an operator, relation, opening delimiter
  /// or punctuation. Mirrors the caret choice in [applyScript] (the later
  /// selection end); script/big-operator predecessors count as operands
  /// because [applyScript] enters them instead of creating a new script.
  static bool scriptOperandMissing(EditorState state) {
    final normalized = state.selection.normalized(state.document);
    if (resolveCaret(state.document, normalized.base) == null ||
        resolveCaret(state.document, normalized.extent) == null) {
      return true;
    }
    final caret =
        compareCaretPositions(
              state.document,
              normalized.base,
              normalized.extent,
            ) >=
            0
        ? normalized.base
        : normalized.extent;
    final slot = slotAtPath(state.document, caret.slotPath);
    final offset = caret.offset > slot.length ? slot.length : caret.offset;
    if (offset == 0) return true;
    final previous = slot.children[offset - 1];
    if (previous is ScriptNode || previous is BigOpNode) return false;
    if (previous is SymbolNode) {
      final kind = previous.kind;
      return kind == SymbolKind.operator ||
          kind == SymbolKind.relation ||
          kind == SymbolKind.open ||
          kind == SymbolKind.punctuation;
    }
    return false;
  }

  /// The `^` / `_` rule: create or enter a script.
  ///
  /// A [ScriptNode] already preceding the caret is entered; a [BigOpNode]
  /// is given (or entered through) its upper/lower limit. Otherwise a new
  /// sibling [ScriptNode] is inserted after the preceding atom. With a
  /// selection the content is kept and the script attaches to the atom
  /// just before the selection's extent.
  static EditorState applyScript(
    EditorState state, {
    required bool superscript,
    IdGenerator? ids,
    bool prefillSumLowerLimit = false,
    bool supSubsRequireOperand = false,
  }) {
    // Normalized().extent is not always the later end for a backward
    // selection. Pick the later of the two ends explicitly. Compare
    // the two carets directly instead of rebuilding and searching the whole
    // caret list (quadratic on wide documents).
    final normalized = state.selection.normalized(state.document);
    // A caret left over from an older document is a no-op.
    if (resolveCaret(state.document, normalized.base) == null ||
        resolveCaret(state.document, normalized.extent) == null) {
      return state;
    }
    final caret =
        compareCaretPositions(
              state.document,
              normalized.base,
              normalized.extent,
            ) >=
            0
        ? normalized.base
        : normalized.extent;
    final path = caret.slotPath;
    final slot = slotAtPath(state.document, path);
    final offset = caret.offset > slot.length ? slot.length : caret.offset;

    if (offset > 0) {
      final previous = slot.children[offset - 1];
      if (previous is ScriptNode) {
        return _enterScript(
          state,
          path,
          slot,
          offset - 1,
          previous,
          superscript,
        );
      }
      if (previous is BigOpNode) {
        return _enterBigOpLimit(
          state,
          path,
          slot,
          offset - 1,
          previous,
          superscript,
          prefillSumLowerLimit: prefillSumLowerLimit,
          ids: ids,
        );
      }
      // Small backlog: with supSubsRequireOperand, a script needs a real
      // operand before the caret — not a slot start, operator, relation,
      // opening delimiter or punctuation. (Script/BigOp predecessors were
      // handled above and always count as operands.)
      if (supSubsRequireOperand && previous is SymbolNode) {
        final kind = previous.kind;
        if (kind == SymbolKind.operator ||
            kind == SymbolKind.relation ||
            kind == SymbolKind.open ||
            kind == SymbolKind.punctuation) {
          return state;
        }
      }
    } else if (supSubsRequireOperand) {
      return state;
    }

    final id = (ids ?? fallbackIdGenerator(state.document)).next();
    // The codec prefixes a script that is first in a slot (or directly
    // after another script) with an explicit `{}` base, which decode records
    // on the node. Set that flag at creation so encode/decode stays lossless
    // under structural equality.
    final explicitBase = _needsExplicitBase(slot, offset);
    final script = superscript
        ? ScriptNode(
            id: id,
            superscript: MathSlot.empty,
            explicitBase: explicitBase,
          )
        : ScriptNode(
            id: id,
            subscript: MathSlot.empty,
            explicitBase: explicitBase,
          );
    final newSlot = slot.replaceRange(offset, offset, <MathNode>[script]);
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

  /// The script break-out rule: leave a non-empty script slot before typing a
  /// function argument, operator, relation or (optionally) a digit.
  ///
  /// A collapsed caret at the end of a non-empty [ScriptNode] slot steps to the
  /// parent slot just after the script, so `x^2+1` types as `x^2 + 1` in the
  /// calculator sense instead of appending `+1` to the exponent. An empty slot
  /// stays put (`10^-3` keeps `-3` in the exponent). [digitExitsSuperscript] is
  /// a separate opt-in for digits and only applies to superscripts, so the
  /// default keeps `x^23` as a two-digit exponent.
  ///
  /// A letter or opening parenthesis after a complete numeric token or
  /// parenthesised group starts the next factor, matching paste.
  /// Examples include a numeric token
  /// (`12`, `0.5`) or a sole parenthesised group (the typed `^(2y)` form).
  /// That aligns calculator typing with plain paste — `x^12y`, `x^2y`,
  /// `e^2x` and `x^0.5y` type as `x^{12}y` and friends, and a factor after
  /// a closed `^(2y)` exponent lands outside it — while a letter after
  /// any other exponent content (`x^{2y}`, an in-progress `x^n`) stays
  /// inside, so standard in-exponent editing is unchanged. Digits never
  /// exit through this rule: `x^23` keeps its two-digit exponent.
  static EditorState breakOutOfScript(
    EditorState state, {
    required String character,
    bool digitExitsSuperscript = false,
  }) {
    if (!state.selection.isCollapsed) return state;
    final caret = state.selection.normalized(state.document).extent;
    final path = caret.slotPath;
    if (path.isEmpty) return state;
    final segment = path.last;
    final parentPath = path.sublist(0, path.length - 1);
    final parentSlot = slotAtPath(state.document, parentPath);
    final index = childIndexInSlot(parentSlot, segment.nodeId);
    if (index < 0 || index >= parentSlot.length) return state;
    final owner = parentSlot.children[index];
    if (owner is! ScriptNode) return state;
    if (segment.slotIndex < 0 || segment.slotIndex >= owner.slots.length) {
      return state;
    }
    final slot = owner.slots[segment.slotIndex];
    if (slot.isEmpty || caret.offset != slot.length) return state;
    final isSuperscript = owner.superscript != null && segment.slotIndex == 0;
    // An explicit argument follows a scripted function (sin^2(x), log_2(8)).
    // Group compound exponents explicitly, as in x^(2(x+1)).
    final opensArgument =
        character == '(' &&
        index > 0 &&
        parentSlot.children[index - 1] is FunctionNode;
    final plainTokenExits =
        character.length == 1 &&
        (character == '(' || _isAsciiLetterCode(character.codeUnitAt(0))) &&
        _isPlainScriptToken(slot);
    final exits =
        opensArgument ||
        plainTokenExits ||
        _isScriptBreakingCharacter(character) ||
        (digitExitsSuperscript && isSuperscript && _isAsciiDigit(character));
    if (!exits) return state;
    return EditorState(
      document: state.document,
      selection: MathSelection.collapsed(
        MathPosition(slotPath: parentPath, offset: index + 1),
      ),
    );
  }

  /// Typed two-character sequences that collapse into one relation symbol.
  ///
  /// The values use the canonical spelling. `~` is included because it
  /// already has the single-character identity `\sim`; completion applies the
  /// same table to it.
  static const Map<String, String> relationCompletions = <String, String>{
    '>=': r'\ge',
    '<=': r'\le',
    '!=': r'\ne',
    '->': r'\to',
    '~': r'\sim',
  };

  /// The relation-completion rule: collapse a typed sequence into one symbol.
  ///
  /// When [character] completes the last typed character of the same slot,
  /// both are replaced by the canonical relation. Returns null when
  /// no sequence matches, so the caller keeps its normal insertion path.
  /// The caller is responsible for disabling this in text, raw-source and
  /// command modes.
  static EditorState? completeRelation(
    EditorState state,
    String character, {
    IdGenerator? ids,
  }) {
    if (!state.selection.isCollapsed) return null;
    final caret = state.selection.normalized(state.document).extent;
    final path = caret.slotPath;
    final slot = slotAtPath(state.document, path);
    final offset = caret.offset > slot.length ? slot.length : caret.offset;
    if (offset != slot.length) return null;
    final previous = offset > 0 ? slot.children[offset - 1] : null;
    final pair =
        previous is SymbolNode &&
            previous.value.length == 1 &&
            previous.kind != SymbolKind.text
        ? relationCompletions[previous.value + character]
        : null;
    if (pair != null) {
      final generator = ids ?? fallbackIdGenerator(state.document);
      final replacement = SymbolNode(
        id: generator.next(),
        value: pair,
        kind: classifySymbolKind(pair),
      );
      final updated = slot.replaceRange(offset - 1, offset, <MathNode>[
        replacement,
      ]);
      return EditorState(
        document: _withSlot(state.document, path, updated),
        selection: MathSelection.collapsed(
          MathPosition(slotPath: path, offset: offset),
        ),
      );
    }
    // A single-character identity such as `~` -> `\sim` needs no replacement:
    // normal insertion canonicalizes it through `kCanonicalSymbolLatex`.
    return null;
  }

  static EditorState _enterScript(
    EditorState state,
    List<SlotSegment> path,
    MathSlot slot,
    int index,
    ScriptNode script,
    bool superscript,
  ) {
    final existing = superscript ? script.superscript : script.subscript;
    if (existing != null) {
      final slotIndex = superscript ? 0 : script.slots.length - 1;
      return EditorState(
        document: state.document,
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[...path, SlotSegment(script.id, slotIndex)],
            offset: existing.length,
          ),
        ),
      );
    }
    final updated = superscript
        ? ScriptNode(
            id: script.id,
            superscript: MathSlot.empty,
            subscript: script.subscript,
            explicitBase: script.explicitBase,
          )
        : ScriptNode(
            id: script.id,
            superscript: script.superscript,
            subscript: MathSlot.empty,
            explicitBase: script.explicitBase,
            explicitPrimeGroup: script.explicitPrimeGroup,
          );
    final newSlot = slot.replaceRange(index, index + 1, <MathNode>[updated]);
    final slotIndex = superscript ? 0 : updated.slots.length - 1;
    return EditorState(
      document: _withSlot(state.document, path, newSlot),
      selection: MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[...path, SlotSegment(script.id, slotIndex)],
          offset: 0,
        ),
      ),
    );
  }

  static EditorState _enterBigOpLimit(
    EditorState state,
    List<SlotSegment> path,
    MathSlot slot,
    int index,
    BigOpNode op,
    bool superscript, {
    required bool prefillSumLowerLimit,
    IdGenerator? ids,
  }) {
    final existing = superscript ? op.upper : op.lower;
    final slotIndex = superscript ? (op.lower != null ? 1 : 0) : 0;
    if (existing != null) {
      return EditorState(
        document: state.document,
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[...path, SlotSegment(op.id, slotIndex)],
            offset: existing.length,
          ),
        ),
      );
    }
    // Entering a fresh `\sum`/`\prod` lower limit prefills `n=`
    // when the host opted in; the caret lands after the prefill.
    final prefill =
        !superscript && prefillSumLowerLimit && isSummationOperator(op.operator)
        ? summationLowerPrefill(ids ?? fallbackIdGenerator(state.document))
        : null;
    final updated = superscript
        ? BigOpNode(
            id: op.id,
            operator: op.operator,
            lower: op.lower,
            upper: MathSlot.empty,
          )
        : BigOpNode(
            id: op.id,
            operator: op.operator,
            lower: prefill ?? MathSlot.empty,
            upper: op.upper,
          );
    final newSlot = slot.replaceRange(index, index + 1, <MathNode>[updated]);
    return EditorState(
      document: _withSlot(state.document, path, newSlot),
      selection: MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[...path, SlotSegment(op.id, slotIndex)],
          offset: prefill?.length ?? 0,
        ),
      ),
    );
  }

  /// The delimiter rule: insert a stretchy pair with the caret inside.
  ///
  /// [left] and [right] are KaTeX fence sources; use [_delimiterPair] or
  /// [applyCharacter] to get the pair for a typed `(`, `[`, `{` or `|`.
  static EditorState openDelimiter(
    EditorState state,
    String left,
    String right, {
    IdGenerator? ids,
  }) {
    final generator = ids ?? fallbackIdGenerator(state.document);
    final id = generator.next();
    // Typing `(` with a selection wraps it instead of replacing it. The
    // caret lands after the closing delimiter, so a following `^2` applies to
    // the group, not to its last atom.
    final range = _sameSlotRange(state);
    if (range != null && range.start < range.end) {
      final selected = range.slot.children.sublist(range.start, range.end);
      final node = DelimiterNode(
        id: id,
        left: left,
        right: right,
        body: MathSlot(List<MathNode>.of(selected)),
      );
      final newSlot = range.slot.replaceRange(
        range.start,
        range.end,
        <MathNode>[node],
      );
      return EditorState(
        document: _withSlot(state.document, range.path, newSlot),
        selection: MathSelection.collapsed(
          MathPosition(slotPath: range.path, offset: range.start + 1),
        ),
      );
    }
    final node = DelimiterNode(
      id: id,
      left: left,
      right: right,
      body: MathSlot.empty,
    );
    final inserted = EditorActions.insertNode(state, node);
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

  /// Types a closing fence.
  ///
  /// At the end of a matching delimiter body the caret steps out instead of
  /// inserting; otherwise a plain close [SymbolNode] is inserted. With
  /// [MathConstructPolicy.allowIntervalBrackets] a `[` body also accepts `)`
  /// and a `(` body accepts `]`, rewriting the right fence to the typed closer.
  static EditorState applyCloser(
    EditorState state,
    String closer, {
    MathConstructPolicy policy = MathConstructPolicy.all,
  }) =>
      _tryStepOut(state, closer, policy: policy) ??
      _tryLeaveCall(state, closer) ??
      EditorActions.insertSymbol(state, closer);

  /// A `)` at the end of a root or of bars leaves them, as it would close the
  /// `sqrt(` or `abs(` they were typed as.
  ///
  /// A `(` that is still open in there is closed first.
  static EditorState? _tryLeaveCall(EditorState state, String closer) {
    if (closer != ')' || !state.selection.isCollapsed) return null;
    final caret = state.selection.normalized(state.document).extent;
    if (caret.slotPath.isEmpty) return null;
    final slot = slotAtPath(state.document, caret.slotPath);
    if (caret.offset != slot.length) return null;
    var open = 0;
    for (final child in slot.children.whereType<SymbolNode>()) {
      if (child.value == '(') open++;
      if (child.value == ')' && open > 0) open--;
    }
    if (open > 0) return null;
    final enclosing = _enclosingStructure(state, caret.slotPath);
    if (enclosing == null) return null;
    final node = enclosing.node;
    final isCall = switch (node) {
      RadicalNode() => caret.slotPath.last.slotIndex == node.slots.length - 1,
      DelimiterNode(:final left, :final right) => left == '|' && right == '|',
      _ => false,
    };
    return isCall
        ? _caretAt(state, enclosing.parentPath, enclosing.index + 1)
        : null;
  }

  static EditorState? _tryStepOut(
    EditorState state,
    String closer, {
    MathConstructPolicy policy = MathConstructPolicy.all,
  }) {
    final caret = state.selection.normalized(state.document).extent;
    if (!state.selection.isCollapsed) return null;
    final path = caret.slotPath;
    if (path.isEmpty) return null;
    final slot = slotAtPath(state.document, path);
    if (caret.offset != slot.length) return null;

    final segment = path.last;
    final parentPath = path.sublist(0, path.length - 1);
    final parentSlot = slotAtPath(state.document, parentPath);
    final index = childIndexInSlot(parentSlot, segment.nodeId);
    final owner = parentSlot.children[index];
    if (owner is! DelimiterNode || segment.slotIndex != 0) return null;

    final stepped = EditorState(
      document: state.document,
      selection: MathSelection.collapsed(
        MathPosition(slotPath: parentPath, offset: index + 1),
      ),
    );
    if (_closerMatches(closer, owner.right)) return stepped;

    if (!policy.allowIntervalBrackets ||
        !_isIntervalClose(owner.left, closer)) {
      return null;
    }
    // A half-open interval keeps the typed closer as its right fence, so
    // `[a,b)` encodes as `\left[a,b\right)` and round-trips losslessly.
    final updated = DelimiterNode(
      id: owner.id,
      left: owner.left,
      right: closer,
      body: owner.body,
    );
    final newSlot = parentSlot.replaceRange(index, index + 1, <MathNode>[
      updated,
    ]);
    return EditorState(
      document: _withSlot(state.document, parentPath, newSlot),
      selection: stepped.selection,
    );
  }

  /// The Backspace rule: move left, deleting plain characters.
  ///
  /// 1. Right after a structure, move to the end of its last slot; nothing is
  ///    deleted. 2. At the start of slot k > 0, move to the end of slot k-1.
  /// 3. At the start of the first slot, unwrap only when every other slot is
  ///    empty and step out to just before the structure otherwise. Scripts, big
  ///    operators and indexed radicals never unwrap (their first slot holds the
  ///    exponent, lower limit or root degree); an entirely empty one disappears.
  ///    An empty text node disappears too, while a non-empty one steps out to
  ///    just before it. A non-collapsed selection is deleted as in any text
  ///    editor (rule 4). Plain characters and atoms inside a slot are deleted
  ///    one at a time.
  static EditorState backspace(EditorState state) {
    if (!state.selection.isCollapsed) {
      return EditorActions.deleteBackward(state);
    }

    final caret = state.selection.normalized(state.document).extent;
    final path = caret.slotPath;
    final slot = slotAtPath(state.document, path);
    if (caret.offset > 0) {
      if (caret.offset <= slot.length) {
        final previous = slot.children[caret.offset - 1];
        if (_isStructure(previous)) {
          // Rule 1: enter the last slot; this press deletes nothing.
          final last = previous.slots.length - 1;
          return _caretAt(state, <SlotSegment>[
            ...path,
            SlotSegment(previous.id, last),
          ], previous.slots[last].length);
        }
      }
      return EditorActions.deleteBackward(state);
    }

    final enclosing = _enclosingStructure(state, path);
    if (enclosing == null) return state;
    final node = enclosing.node;
    final slots = node.slots;
    final slotIndex = path.last.slotIndex;
    final allSlotsEmpty = slots.every((childSlot) => childSlot.isEmpty);

    // Scripts, big operators and indexed radicals keep their slots: slot 0 is
    // the exponent, lower limit or root degree, so "unwrap to slot 0" would
    // silently turn that semantic content into plain parent content. The
    // reachable sequence removes the slot content first, then the now-empty
    // structure.
    if (node is ScriptNode ||
        node is BigOpNode ||
        (node is RadicalNode && node.index != null)) {
      if (allSlotsEmpty) return _deleteStructureNode(state, enclosing);
      if (slotIndex > 0) {
        return _caretAt(state, <SlotSegment>[
          ...enclosing.parentPath,
          SlotSegment(node.id, slotIndex - 1),
        ], slots[slotIndex - 1].length);
      }
      return _caretAt(state, enclosing.parentPath, enclosing.index);
    }

    // Text-kind symbols must stay escaped. An empty text node can be
    // deleted; a non-empty one steps out to just BEFORE it so another
    // Backspace can keep making progress instead of cycling around the node.
    if (node is TextNode) {
      if (allSlotsEmpty) return _deleteStructureNode(state, enclosing);
      return _caretAt(state, enclosing.parentPath, enclosing.index);
    }

    // An empty last slot unwinds to the only slot
    // that holds content. No content is removed and the step is visible.
    if (slotIndex > 0 &&
        slotIndex == slots.length - 1 &&
        slot.isEmpty &&
        slots
            .asMap()
            .entries
            .where((entry) => entry.key != 0)
            .every((entry) => entry.value.isEmpty)) {
      return _unwrapToFirstSlot(state, enclosing, caretAtEnd: true);
    }

    if (slotIndex > 0) {
      // Rule 2: move to the end of the previous slot.
      return _caretAt(state, <SlotSegment>[
        ...enclosing.parentPath,
        SlotSegment(node.id, slotIndex - 1),
      ], slots[slotIndex - 1].length);
    }

    // Rule 3: at the start of the first slot.
    if (slots.skip(1).every((childSlot) => childSlot.isEmpty)) {
      return _unwrapToFirstSlot(state, enclosing);
    }
    // A later slot holds content: step out to just before the structure.
    return _caretAt(state, enclosing.parentPath, enclosing.index);
  }

  /// The `Tab` rule: jump to the next empty placeholder in document order.
  static EditorState tab(EditorState state) =>
      EditorActions.jumpToNextPlaceholder(state);

  /// Like [tab], but also reports when focus should move to the next field.
  static TabResult tabWithFocus(EditorState state) {
    final next = tab(state);
    return TabResult(state: next, moveFocusToNextField: next == state);
  }

  /// Whether [character] ends a typed-name run.
  ///
  /// A run is a maximal sequence of ASCII letters. Any other committed
  /// character, including a digit, operator, delimiter, whitespace or a
  /// multi-character grapheme, is a boundary.
  static bool isTypedNameBoundary(String character) =>
      character.codeUnits.any((code) => !_isAsciiLetterCode(code));

  /// Materializes the typed name immediately before the caret.
  ///
  /// The run is matched as a whole, from its first letter, against the
  /// registry's typed names and the structural `sqrt` template. A match
  /// replaces every letter with one atom: a [FunctionNode] for functions, a
  /// [SymbolNode] for symbols and constants, or an empty [RadicalNode] for
  /// `sqrt`. The caret stays after a symbol/function and moves into the
  /// radicand for `sqrt`. An unknown run, a non-collapsed selection or a
  /// non-variable run is left unchanged.
  static EditorState materializeTypedName(
    EditorState state, {
    IdGenerator? ids,
    MathSymbolRegistry? registry,
    bool autoParenthesizeFunctions = false,
  }) {
    final run = _typedRun(state);
    if (run == null) return state;
    final (:path, :slot, :start, :end, :name) = run;
    final match = _TypedNameLexer.match(
      name,
      registry ?? MathSymbolRegistry.standard,
    );
    if (match == null) return state;

    final generator = ids ?? fallbackIdGenerator(state.document);
    final MathNode replacement;
    final MathPosition after;
    if (match.kind == _TypedNameKind.radical) {
      final id = generator.next();
      replacement = RadicalNode(id: id, radicand: MathSlot.empty);
      after = MathPosition(
        slotPath: <SlotSegment>[...path, SlotSegment(id, 0)],
        offset: 0,
      );
    } else if (match.kind == _TypedNameKind.function &&
        autoParenthesizeFunctions) {
      // Small backlog: `sin` materializes to `\sin()` with the caret
      // inside the empty argument group.
      final function = FunctionNode(id: generator.next(), name: match.value);
      final delimiterId = generator.next();
      final pair = _delimiterPair('(');
      final delimiter = DelimiterNode(
        id: delimiterId,
        left: pair.$1,
        right: pair.$2,
        body: MathSlot.empty,
      );
      final updated = slot.replaceRange(start, end, <MathNode>[
        function,
        delimiter,
      ]);
      return EditorState(
        document: _withSlot(state.document, path, updated),
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[...path, SlotSegment(delimiterId, 0)],
            offset: 0,
          ),
        ),
      );
    } else if (match.kind == _TypedNameKind.function) {
      replacement = FunctionNode(id: generator.next(), name: match.value);
      after = MathPosition(slotPath: path, offset: start + 1);
    } else {
      replacement = SymbolNode(
        id: generator.next(),
        value: match.value,
        kind: match.symbolKind,
      );
      after = MathPosition(slotPath: path, offset: start + 1);
    }
    final updated = slot.replaceRange(start, end, <MathNode>[replacement]);
    return EditorState(
      document: _withSlot(state.document, path, updated),
      selection: MathSelection.collapsed(after),
    );
  }

  /// Turns a typed name and the [character] after it into a structure, when
  /// the two together ask for one.
  ///
  /// `sqrt(`, `cbrt(` and `abs(` open the root or the bars with the caret
  /// inside, in place of the parenthesis. `sum`, `prod`, `int` and `lim` become
  /// the big operator before `_`, `^` or a space, and a script marker enters
  /// its limit. Returns null otherwise, so `int+1` stays three variables.
  static EditorState? openTypedStructure(
    EditorState state,
    String character, {
    IdGenerator? ids,
    bool prefillSumLowerLimit = false,
  }) {
    final run = _typedRun(state);
    if (run == null) return null;
    final generator = ids ?? fallbackIdGenerator(state.document);
    EditorState replaceWith(MathNode node, {int? slotIndex}) => EditorState(
      document: _withSlot(
        state.document,
        run.path,
        run.slot.replaceRange(run.start, run.end, <MathNode>[node]),
      ),
      selection: MathSelection.collapsed(
        slotIndex == null
            ? MathPosition(slotPath: run.path, offset: run.start + 1)
            : MathPosition(
                slotPath: <SlotSegment>[
                  ...run.path,
                  SlotSegment(node.id, slotIndex),
                ],
                offset: 0,
              ),
      ),
    );

    if (character == '(') {
      return switch (run.name) {
        'sqrt' => replaceWith(
          RadicalNode(id: generator.next(), radicand: MathSlot.empty),
          slotIndex: 0,
        ),
        'cbrt' => replaceWith(
          RadicalNode(
            id: generator.next(),
            index: MathSlot(<MathNode>[
              SymbolNode(
                id: generator.next(),
                value: '3',
                kind: SymbolKind.number,
              ),
            ]),
            radicand: MathSlot.empty,
          ),
          slotIndex: 1,
        ),
        'abs' => replaceWith(
          DelimiterNode(
            id: generator.next(),
            left: '|',
            right: '|',
            body: MathSlot.empty,
          ),
          slotIndex: 0,
        ),
        _ => null,
      };
    }
    final operator = _kTypedOperators[run.name];
    if (operator == null ||
        character != '_' && character != '^' && character != ' ') {
      return null;
    }
    final inserted = replaceWith(
      BigOpNode(id: generator.next(), operator: operator),
    );
    return character == ' '
        ? inserted
        : applyScript(
            inserted,
            superscript: character == '^',
            ids: generator,
            prefillSumLowerLimit: prefillSumLowerLimit,
          );
  }

  /// The id of the last letter of the typed run before the caret, if any.
  ///
  /// It names a run whose letters the person wants to keep: another letter
  /// after it makes another run, which can be converted again.
  static String? typedRunEndId(EditorState state) {
    final run = _typedRun(state);
    return run?.slot.children[run.end - 1].id;
  }

  /// Whether [candidate] stays inside the pending typed-name run before the
  /// current caret.
  ///
  /// A pointer tap that lands inside the run (including its end) is not a name
  /// boundary; a tap before the first letter or in another slot is. The check returns
  /// false when there is no convertible run, so callers can treat false as
  /// "commit as usual". A non-collapsed [candidate] is a selection gesture,
  /// not a caret move, and therefore also returns false.
  static bool isInsideTypedNameRun(
    EditorState state,
    MathSelection candidate, {
    MathSymbolRegistry? registry,
  }) {
    if (!candidate.isCollapsed) return false;
    final run = _typedRun(state);
    if (run == null) return false;
    final (:path, slot: _, :start, end: _, :name) = run;
    if (_TypedNameLexer.match(name, registry ?? MathSymbolRegistry.standard) ==
        null) {
      return false;
    }
    final target = candidate.base;
    if (target.slotPath.length != path.length) return false;
    for (var i = 0; i < path.length; i++) {
      if (target.slotPath[i] != path[i]) return false;
    }
    return target.offset > start;
  }

  /// Whether a comma typed at the caret is unambiguously a decimal point.
  ///
  /// This is the predicate behind [MathConstructPolicy.acceptDecimalComma], a
  /// separate, off-by-default policy from the display separator. A comma is
  /// also a function-argument, coordinate and matrix separator, so it is
  /// accepted only when all of these hold:
  ///
  /// - the selection is collapsed and the caret directly follows a digit;
  /// - no enclosing slot belongs to a [TextNode], [MatrixNode] or
  ///   [DelimiterNode];
  /// - no opening delimiter precedes the caret in the current slot, so
  ///   `f(1` and `(1` keep their comma;
  /// - the current number run has no decimal point yet on either side of
  ///   the caret, so `1.2` never becomes `1.2.3` and a comma after the `1`
  ///   in `12.34` never becomes `1.2.34`.
  static bool isUnambiguousDecimalComma(EditorState state) {
    final selection = state.selection.normalized(state.document);
    if (!selection.isCollapsed) return false;
    final caret = selection.extent;
    final path = caret.slotPath;
    final slot = slotAtPath(state.document, path);
    if (caret.offset <= 0 || caret.offset > slot.length) return false;
    final previous = slot.children[caret.offset - 1];
    if (previous is! SymbolNode ||
        previous.kind != SymbolKind.number ||
        !_isAsciiDigit(previous.value)) {
      return false;
    }
    if (_blocksDecimalComma(state.document, path)) return false;
    if (_hasOpenDelimiter(slot, caret.offset)) return false;
    // Only the first decimal point of a number run is accepted, so scan
    // the digits on both sides of the caret for an existing point.
    for (var i = caret.offset - 1; i >= 0; i--) {
      final child = slot.children[i];
      if (child is! SymbolNode || child.kind != SymbolKind.number) break;
      if (child.value == '.') return false;
    }
    for (var i = caret.offset; i < slot.length; i++) {
      final child = slot.children[i];
      if (child is! SymbolNode || child.kind != SymbolKind.number) break;
      if (child.value == '.') return false;
    }
    return true;
  }

  /// Whether the slot at [path] sits inside a separator-bearing construct.
  static bool _blocksDecimalComma(
    MathDocument document,
    List<SlotSegment> path,
  ) {
    for (var i = 0; i < path.length; i++) {
      final parent = slotAtPath(document, path.sublist(0, i));
      final index = childIndexInSlot(parent, path[i].nodeId);
      final owner = parent.children[index];
      if (owner is TextNode || owner is MatrixNode || owner is DelimiterNode) {
        return true;
      }
    }
    return false;
  }

  /// Whether an unmatched opening delimiter precedes [offset] in [slot].
  static bool _hasOpenDelimiter(MathSlot slot, int offset) {
    var depth = 0;
    for (var i = 0; i < offset; i++) {
      final child = slot.children[i];
      if (child is! SymbolNode) continue;
      if (child.kind == SymbolKind.open) {
        depth++;
      } else if (child.kind == SymbolKind.close && depth > 0) {
        depth--;
      }
    }
    return depth > 0;
  }

  /// Dispatches one typed smart-input character to the matching rule.
  ///
  /// Ordinary characters are returned unchanged; inserting them is the
  /// responsibility of the input layer. [policy] gates the
  /// interval-bracket closer rule.
  static EditorState applyCharacter(
    EditorState state,
    String character, {
    IdGenerator? ids,
    MathConstructPolicy policy = MathConstructPolicy.all,
  }) {
    switch (character) {
      case '/':
        return wrapTermInFraction(state, ids: ids);
      case '^':
        return applyScript(
          state,
          superscript: true,
          ids: ids,
          prefillSumLowerLimit: policy.prefillSumLowerLimit,
          supSubsRequireOperand: policy.supSubsRequireOperand,
        );
      case '_':
        return applyScript(
          state,
          superscript: false,
          ids: ids,
          prefillSumLowerLimit: policy.prefillSumLowerLimit,
          supSubsRequireOperand: policy.supSubsRequireOperand,
        );
      case '(':
      case '[':
      case '{':
        final pair = _delimiterPair(character);
        return openDelimiter(state, pair.$1, pair.$2, ids: ids);
      case '|':
        final stepped = _tryStepOut(state, character, policy: policy);
        return stepped ?? openDelimiter(state, '|', '|', ids: ids);
      case ')':
      case ']':
      case '}':
        return applyCloser(state, character, policy: policy);
      default:
        return state;
    }
  }
}

bool _isAsciiDigit(String value) =>
    value.length == 1 &&
    value.codeUnitAt(0) >= 0x30 &&
    value.codeUnitAt(0) <= 0x39;

/// Whether a script [slot] holds exactly one plain calculator token that
/// plain paste terminates at a following letter.
///
/// Paste reads `x^12y` as `x^{12}y` and `x^(2y)z` as `x^{2y}z`: the token
/// is either a numeric literal (digits with at most one decimal point,
/// mirroring the paste numeric-token rule) or a sole `(...)` delimiter
/// group — the typed form of paste's `^(...)` grouping, whose explicit
/// fences are preserved. Any other content (a letter, an operator, a
/// factor group after digits) is still being edited and does not exit.
bool _isPlainScriptToken(MathSlot slot) {
  if (slot.length == 1) {
    final only = slot.children.single;
    if (only is DelimiterNode && only.left == '(' && only.right == ')') {
      return true;
    }
  }
  if (slot.isEmpty) return false;
  var digits = 0;
  var points = 0;
  for (final child in slot.children) {
    if (child is! SymbolNode || child.kind != SymbolKind.number) return false;
    for (final code in child.value.codeUnits) {
      if (code >= 0x30 && code <= 0x39) {
        digits++;
      } else if (code == 0x2e) {
        points++;
      } else {
        return false;
      }
    }
  }
  return digits > 0 && points <= 1;
}

bool _isScriptBreakingCharacter(String character) {
  // `^` is the script key itself: keep it inside the current slot so `x^2^3`
  // can nest an exponent instead of leaving the script.
  if (character == '^') return false;
  final kind = classifySymbolKind(canonicalSymbolSource(character));
  return kind == SymbolKind.operator || kind == SymbolKind.relation;
}

/// Whether [closer] is the interval partner of [left].
///
/// Only the square/round pair is a half-open interval: `[a,b)` and `(a,b]`.
/// Braces and bars are never interval partners, so `[x}` and `\langle x|`
/// stay rejected.
bool _isIntervalClose(String left, String closer) =>
    (left == '[' && closer == ')') || (left == '(' && closer == ']');

bool _isAsciiLetterCode(int code) =>
    (code >= 0x41 && code <= 0x5a) || (code >= 0x61 && code <= 0x7a);

bool _isAsciiLetters(String value) =>
    value.isNotEmpty && value.codeUnits.every(_isAsciiLetterCode);

/// The unbroken run of typed letters that ends at the caret, or null.
({List<SlotSegment> path, MathSlot slot, int start, int end, String name})?
_typedRun(EditorState state) {
  if (!state.selection.isCollapsed) return null;
  final caret = state.selection.normalized(state.document).extent;
  final slot = slotAtPath(state.document, caret.slotPath);
  final end = caret.offset > slot.length ? slot.length : caret.offset;
  var start = end;
  while (start > 0) {
    final child = slot.children[start - 1];
    if (child is! SymbolNode ||
        child.kind != SymbolKind.variable ||
        !_isAsciiLetters(child.value)) {
      break;
    }
    start--;
  }
  if (start == end) return null;
  return (
    path: caret.slotPath,
    slot: slot,
    start: start,
    end: end,
    name: slot.children
        .sublist(start, end)
        .map((child) => (child as SymbolNode).value)
        .join(),
  );
}

/// The big operators that can be typed by name.
///
/// They are everyday letters too, so only `_`, `^` or a space converts them.
const _kTypedOperators = <String, String>{
  'sum': r'\sum',
  'prod': r'\prod',
  'int': r'\int',
  'lim': r'\lim',
};

enum _TypedNameKind { symbol, function, radical }

@immutable
class _TypedNameMatch {
  const _TypedNameMatch.symbol(this.value, this.symbolKind)
    : kind = _TypedNameKind.symbol;

  const _TypedNameMatch.function(this.value)
    : kind = _TypedNameKind.function,
      symbolKind = SymbolKind.variable;

  const _TypedNameMatch.radical()
    : kind = _TypedNameKind.radical,
      value = '',
      symbolKind = SymbolKind.variable;

  final _TypedNameKind kind;
  final String value;
  final SymbolKind symbolKind;
}

/// Whole-run recognition for typed names.
///
/// Recognition is anchored at the first letter and the complete run must be
/// one name. That is what keeps `sin` from stealing `sinh`, `epsilon` from
/// being read as `e` + `psi` + `lon`, and `theta` from being read as `eta`
/// with a prefix.
abstract final class _TypedNameLexer {
  static _TypedNameMatch? match(String name, MathSymbolRegistry registry) {
    final canonical = registry.typedName(name);
    if (canonical != null) {
      final definition = registry.lookup(canonical);
      if (definition?.category == MathSymbolCategory.function) {
        return _TypedNameMatch.function(
          canonical.startsWith(r'\') ? canonical.substring(1) : canonical,
        );
      }
      return _TypedNameMatch.symbol(
        canonical,
        definition?.kind ?? registry.classify(canonical),
      );
    }
    if (name == 'sqrt') return const _TypedNameMatch.radical();
    return null;
  }
}
