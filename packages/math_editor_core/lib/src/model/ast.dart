import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'symbol_kind.dart';
import 'symbol_registry.dart' show isValidFunctionName, MathSymbolRegistry;

export 'symbol_kind.dart' show SymbolKind;

final DeepCollectionEquality _listEquality = DeepCollectionEquality();

Never _throwSlotRange(int index, int slotCount) {
  if (slotCount == 0) {
    throw RangeError('No editable slot at index $index');
  }
  throw RangeError.range(index, 0, slotCount - 1, 'index');
}

bool _slotsEqualIgnoringIds(MathSlot? first, MathSlot? second) {
  if (first == null || second == null) return first == null && second == null;
  return first.equalsIgnoringIds(second);
}

/// Recursively normalizes the script bases inside [node]'s own slots.
MathNode _normalizeNodeSlots(MathNode node) {
  var result = node;
  for (var i = 0; i < result.slots.length; i++) {
    final before = result.slots[i];
    final after = before.withNormalizedScriptBases();
    if (!identical(after, before)) result = result.withSlot(i, after);
  }
  return result;
}

/// An ordered sequence of sibling nodes (root, numerator, exponent, …).
///
/// Slots have no id; they are addressed by (owner node id, slot index). Every [MathSlot] is deeply immutable: its [children] list is a
/// defensive, unmodifiable copy of the list passed to the constructor.
@immutable
final class MathSlot {
  /// Creates a slot containing [children].
  ///
  /// The list is copied, so later mutations of [children] do not affect this
  /// slot. Prefer [empty] for an empty slot.
  factory MathSlot([List<MathNode> children = const []]) {
    if (children.isEmpty) return empty;
    return MathSlot._(List<MathNode>.unmodifiable(children));
  }

  const MathSlot._(this._children);

  /// The single shared empty slot.
  static const MathSlot empty = MathSlot._(<MathNode>[]);

  final List<MathNode> _children;

  /// The child nodes in navigation order; the list is unmodifiable.
  List<MathNode> get children => _children;

  /// Whether this slot has no children.
  bool get isEmpty => _children.isEmpty;

  /// The number of children in this slot.
  int get length => _children.length;

  /// Returns a new slot with the children in `[start, end)` replaced.
  ///
  /// The original slot is never modified. [start] and [end] follow the same
  /// rules as `List.replaceRange`.
  MathSlot replaceRange(int start, int end, Iterable<MathNode> nodes) {
    final updated = <MathNode>[..._children];
    updated.replaceRange(start, end, nodes);
    return MathSlot(updated);
  }

  /// Returns a slot with positional `{}` script bases recorded on the nodes.
  ///
  /// The encoder prefixes a [ScriptNode] that is first in a slot, or directly
  /// after another script, with an empty `{}` base. When editing moves a
  /// script into such a position, decode would record `explicitBase: true`
  /// while the AST still says false. Editing paths call this so the
  /// two representations stay consistent. A node already marked explicit is
  /// never cleared: it was either decoded from a real `{}^` source or moved
  /// into a position where the encoder still emits the base.
  MathSlot withNormalizedScriptBases() {
    var changed = false;
    final updated = <MathNode>[];
    for (var i = 0; i < _children.length; i++) {
      var placed = _children[i];
      if (placed is ScriptNode &&
          !placed.explicitBase &&
          (i == 0 || _children[i - 1] is ScriptNode)) {
        placed = ScriptNode(
          id: placed.id,
          superscript: placed.superscript,
          subscript: placed.subscript,
          explicitBase: true,
          explicitPrimeGroup: placed.explicitPrimeGroup,
        );
        changed = true;
      }
      final nested = _normalizeNodeSlots(placed);
      if (!identical(nested, placed)) {
        placed = nested;
        changed = true;
      }
      updated.add(placed);
    }
    return changed ? MathSlot(updated) : this;
  }

  /// Structural equality that ignores node ids at every depth.
  bool equalsIgnoringIds(MathSlot other) {
    if (identical(this, other)) return true;
    if (length != other.length) return false;
    for (var i = 0; i < length; i++) {
      if (!_children[i].equalsIgnoringIds(other._children[i])) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathSlot && _listEquality.equals(_children, other._children);

  @override
  int get hashCode => _listEquality.hash(_children);
}

/// The nesting depth of [slot]: 1 for a childless slot, plus one per
/// level of nested child slots below it.
///
/// The root slot of a flat document is depth 1; a fraction in the root
/// makes it 2; a fraction inside that fraction's numerator makes it 3.
/// Used by the construct-depth guard (`MathConstructPolicy.maxConstructDepth`).
int slotDepth(MathSlot slot) {
  var deepest = 0;
  for (final child in slot.children) {
    var childDepth = 0;
    for (final childSlot in child.slots) {
      final depth = slotDepth(childSlot);
      if (depth > childDepth) childDepth = depth;
    }
    if (childDepth > deepest) deepest = childDepth;
  }
  return deepest + 1;
}

/// An atomic node whose public representation is editable LaTeX source.
abstract final class EditableSourceNode {
  /// The exact source edited by the shared raw-source transaction.
  String get editableSource;
}

/// The AST node hierarchy.
///
/// Later releases add node types, so a `switch` over this type outside the
/// editor's own packages needs a `_` case.
///
/// Nodes are deeply immutable. Equality and hashCode are structural and
/// include [id]; use [equalsIgnoringIds] to compare two documents or nodes
/// whose ids were assigned by different generators.
sealed class MathNode {
  /// Creates a node with the document-unique id [id].
  const MathNode({required this.id});

  /// The document-unique id of this node.
  final String id;

  /// Editable child slots in navigation order (empty for leaves).
  List<MathSlot> get slots;

  /// Returns a copy with slot [index] replaced, path-copying this node only.
  ///
  /// The node's [id] and all other slots are preserved by identity. Throws a
  /// [RangeError] if [index] is not a valid index into [slots].
  MathNode withSlot(int index, MathSlot slot);

  /// Returns a copy with [id] replaced and every other field (including
  /// slots, by identity) preserved.
  ///
  /// Used to deep-copy a subtree under fresh ids (for example duplicating
  /// a matrix row) without disturbing the original.
  MathNode withId(String id);

  /// Structural equality that ignores node ids at every depth.
  bool equalsIgnoringIds(MathNode other) {
    if (identical(this, other)) return true;
    if (runtimeType != other.runtimeType) return false;
    return _equalsIgnoringIds(other);
  }

  /// Compares the fields of two nodes known to have the same runtime type.
  bool _equalsIgnoringIds(MathNode other);
}

/// Never created. Keeps a `switch` over [MathNode] in a host app from being
/// exhaustive.
///
/// The editor's own packages name this type in their switches, so the compiler
/// still lists every place that has to handle a new node.
abstract final class FutureMathNode extends MathNode {
  FutureMathNode._() : super(id: '');
}

/// A single symbol such as `x`, `2`, `+` or `\alpha`.
@immutable
final class SymbolNode extends MathNode {
  /// Creates a symbol node with the given id, [value] and [kind].
  SymbolNode({required super.id, required this.value, required this.kind});

  /// KaTeX source of the symbol.
  final String value;

  /// How the symbol is categorized.
  final SymbolKind kind;

  @override
  List<MathSlot> get slots => const [];

  @override
  MathNode withSlot(int index, MathSlot slot) => _throwSlotRange(index, 0);

  @override
  MathNode withId(String id) => SymbolNode(id: id, value: value, kind: kind);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SymbolNode &&
          other.id == id &&
          other.value == value &&
          other.kind == kind;

  @override
  int get hashCode => Object.hash(id, value, kind);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is SymbolNode && other.value == value && other.kind == kind;
}

/// A fraction with a numerator and a denominator.
@immutable
final class FractionNode extends MathNode {
  /// Creates a fraction node with the given id and slots.
  FractionNode({
    required super.id,
    required this.numerator,
    required this.denominator,
  }) : _slots = List<MathSlot>.unmodifiable(<MathSlot>[numerator, denominator]);

  /// The numerator slot.
  final MathSlot numerator;

  /// The denominator slot.
  final MathSlot denominator;

  /// Cached once at construction; slots are immutable.
  final List<MathSlot> _slots;

  @override
  List<MathSlot> get slots => _slots;

  @override
  MathNode withSlot(int index, MathSlot slot) {
    switch (index) {
      case 0:
        return FractionNode(id: id, numerator: slot, denominator: denominator);
      case 1:
        return FractionNode(id: id, numerator: numerator, denominator: slot);
      default:
        _throwSlotRange(index, 2);
    }
  }

  @override
  MathNode withId(String id) =>
      FractionNode(id: id, numerator: numerator, denominator: denominator);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FractionNode &&
          other.id == id &&
          other.numerator == numerator &&
          other.denominator == denominator;

  @override
  int get hashCode => Object.hash(id, numerator, denominator);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is FractionNode &&
      _slotsEqualIgnoringIds(other.numerator, numerator) &&
      _slotsEqualIgnoringIds(other.denominator, denominator);
}

/// A square root or nth root.
@immutable
final class RadicalNode extends MathNode {
  /// Creates a radical node; a null [index] means a square root.
  RadicalNode({required super.id, this.index, required this.radicand})
    : _slots = List<MathSlot>.unmodifiable(<MathSlot>[?index, radicand]);

  /// The optional index of an nth root; null for a square root.
  final MathSlot? index;

  /// The radicand slot.
  final MathSlot radicand;

  /// Cached once at construction; slots are immutable.
  final List<MathSlot> _slots;

  @override
  List<MathSlot> get slots => _slots;

  @override
  MathNode withSlot(int slotIndex, MathSlot slot) {
    final count = slots.length;
    if (slotIndex == 0 && index != null) {
      return RadicalNode(id: id, index: slot, radicand: radicand);
    }
    if (slotIndex >= 0 && slotIndex == count - 1) {
      return RadicalNode(id: id, index: index, radicand: slot);
    }
    _throwSlotRange(slotIndex, count);
  }

  @override
  MathNode withId(String id) =>
      RadicalNode(id: id, index: index, radicand: radicand);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RadicalNode &&
          other.id == id &&
          other.index == index &&
          other.radicand == radicand;

  @override
  int get hashCode => Object.hash(id, index, radicand);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is RadicalNode &&
      _slotsEqualIgnoringIds(other.index, index) &&
      _slotsEqualIgnoringIds(other.radicand, radicand);
}

/// Classifies a [value] for a [SymbolNode].
///
/// This is a view over [MathSymbolRegistry.standard]: digit runs are numbers,
/// canonical symbols use their registered kind, and every other value is a
/// variable.
SymbolKind classifySymbolKind(String value) =>
    MathSymbolRegistry.standard.classify(value);

/// Whether [slot] is a mixed leading-prime run: one or more `\prime` atoms
/// followed by some other content.
///
/// The explicit `^{\prime...}` spelling and the apostrophe shorthand only
/// differ for that shape, so the style flag is meaningful only for it. Keeping the check here makes every [ScriptNode] reconstruction
/// self-normalizing: clearing a superscript or dropping its primes cannot
/// leave stale style metadata behind (round 8).
bool _hasMixedPrimePrefix(MathSlot? slot) {
  if (slot == null) return false;
  var index = 0;
  for (final child in slot.children) {
    if (child is! SymbolNode || child.value != r'\prime') break;
    index++;
  }
  return index > 0 && index < slot.children.length;
}

/// Superscript and/or subscript attached to the preceding sibling.
@immutable
final class ScriptNode extends MathNode {
  /// Creates a script node; at least one script slot must be provided.
  ///
  /// [explicitPrimeGroup] is normalized against [superscript]: a value of
  /// `true` is retained only while the superscript keeps a mixed leading-prime
  /// prefix. Pure prime runs use the shorthand spelling.
  ScriptNode({
    required super.id,
    this.superscript,
    this.subscript,
    this.explicitBase = false,
    bool explicitPrimeGroup = false,
  }) : explicitPrimeGroup =
           explicitPrimeGroup && _hasMixedPrimePrefix(superscript),
       _slots = List<MathSlot>.unmodifiable(<MathSlot>[
         ?superscript,
         ?subscript,
       ]) {
    if (superscript == null && subscript == null) {
      throw ArgumentError(
        'A ScriptNode needs a superscript and/or a subscript slot',
      );
    }
  }

  /// The optional superscript slot.
  final MathSlot? superscript;

  /// The optional subscript slot.
  final MathSlot? subscript;

  /// Whether the script was written with an explicit `{}` base.
  /// `\sin{}^2` and `\sin^2` render at different sizes, so the distinction
  /// must survive a decode/encode cycle.
  final bool explicitBase;

  /// Whether a mixed leading-prime superscript was written as one explicit
  /// `^{\prime...}` group rather than apostrophe shorthand.
  ///
  /// The two spellings can produce different boxes for function, big-operator,
  /// delimiter and matrix remainders. Pure prime runs keep their established
  /// shorthand behavior and leave this false. The flag is normalized to the
  /// superscript shape on every construction, so editing cannot leave it set
  /// after the mixed prefix is gone.
  final bool explicitPrimeGroup;

  /// Cached once at construction; slots are immutable.
  final List<MathSlot> _slots;

  @override
  List<MathSlot> get slots => _slots;

  @override
  MathNode withSlot(int slotIndex, MathSlot slot) {
    final count = slots.length;
    if (slotIndex == 0 && superscript != null) {
      return ScriptNode(
        id: id,
        superscript: slot,
        subscript: subscript,
        explicitBase: explicitBase,
        explicitPrimeGroup: explicitPrimeGroup,
      );
    }
    if (slotIndex >= 0 && slotIndex == count - 1) {
      return ScriptNode(
        id: id,
        superscript: superscript,
        subscript: slot,
        explicitBase: explicitBase,
        explicitPrimeGroup: explicitPrimeGroup,
      );
    }
    _throwSlotRange(slotIndex, count);
  }

  @override
  MathNode withId(String id) => ScriptNode(
    id: id,
    superscript: superscript,
    subscript: subscript,
    explicitBase: explicitBase,
    explicitPrimeGroup: explicitPrimeGroup,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScriptNode &&
          other.id == id &&
          other.superscript == superscript &&
          other.subscript == subscript &&
          other.explicitBase == explicitBase &&
          other.explicitPrimeGroup == explicitPrimeGroup;

  @override
  int get hashCode =>
      Object.hash(id, superscript, subscript, explicitBase, explicitPrimeGroup);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is ScriptNode &&
      // `explicitBase` changes what the node renders (`\sin{}^2` vs
      // `\sin^2`), so documents that differ in it must not compare equal.
      other.explicitBase == explicitBase &&
      other.explicitPrimeGroup == explicitPrimeGroup &&
      _slotsEqualIgnoringIds(other.superscript, superscript) &&
      _slotsEqualIgnoringIds(other.subscript, subscript);
}

/// A `\left … \right` stretchy delimiter pair.
@immutable
final class DelimiterNode extends MathNode {
  /// Creates a delimiter node with the given id, fences and body.
  DelimiterNode({
    required super.id,
    required this.left,
    required this.right,
    required this.body,
  }) : _slots = List<MathSlot>.unmodifiable(<MathSlot>[body]);

  /// KaTeX source of the left fence.
  final String left;

  /// KaTeX source of the right fence.
  final String right;

  /// The delimited body slot.
  final MathSlot body;

  /// Cached once at construction; slots are immutable.
  final List<MathSlot> _slots;

  @override
  List<MathSlot> get slots => _slots;

  @override
  MathNode withSlot(int slotIndex, MathSlot slot) {
    if (slotIndex == 0) {
      return DelimiterNode(id: id, left: left, right: right, body: slot);
    }
    _throwSlotRange(slotIndex, 1);
  }

  @override
  MathNode withId(String id) =>
      DelimiterNode(id: id, left: left, right: right, body: body);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DelimiterNode &&
          other.id == id &&
          other.left == left &&
          other.right == right &&
          other.body == body;

  @override
  int get hashCode => Object.hash(id, left, right, body);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is DelimiterNode &&
      other.left == left &&
      other.right == right &&
      _slotsEqualIgnoringIds(other.body, body);
}

/// A big operator such as `\sum`, `\int`, `\prod` or `\lim`.
@immutable
final class BigOpNode extends MathNode {
  /// Creates a big operator with optional lower and upper limit slots.
  BigOpNode({
    required super.id,
    required this.operator,
    this.lower,
    this.upper,
    this.limits,
  }) : _slots = List<MathSlot>.unmodifiable(<MathSlot>[?lower, ?upper]);

  /// KaTeX source of the operator.
  final String operator;

  /// The optional lower-limit slot.
  final MathSlot? lower;

  /// The optional upper-limit slot.
  final MathSlot? upper;

  /// An explicit limit modifier: `true` for `\limits`, `false` for
  /// `\nolimits`, or `null` for the operator's default.
  final bool? limits;

  /// Cached once at construction; slots are immutable.
  final List<MathSlot> _slots;

  @override
  List<MathSlot> get slots => _slots;

  @override
  MathNode withSlot(int slotIndex, MathSlot slot) {
    final count = slots.length;
    if (slotIndex == 0 && lower != null) {
      return BigOpNode(
        id: id,
        operator: operator,
        lower: slot,
        upper: upper,
        limits: limits,
      );
    }
    if (slotIndex >= 0 && slotIndex == count - 1) {
      return BigOpNode(
        id: id,
        operator: operator,
        lower: lower,
        upper: slot,
        limits: limits,
      );
    }
    _throwSlotRange(slotIndex, count);
  }

  @override
  MathNode withId(String id) => BigOpNode(
    id: id,
    operator: operator,
    lower: lower,
    upper: upper,
    limits: limits,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BigOpNode &&
          other.id == id &&
          other.operator == operator &&
          other.lower == lower &&
          other.upper == upper &&
          other.limits == limits;

  @override
  int get hashCode => Object.hash(id, operator, lower, upper, limits);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is BigOpNode &&
      other.operator == operator &&
      other.limits == limits &&
      _slotsEqualIgnoringIds(other.lower, lower) &&
      _slotsEqualIgnoringIds(other.upper, upper);
}

/// An upright function name such as `sin`, `cos`, `log` or `ln`.
///
/// The argument is represented by ordinary following siblings, so both
/// `\sin x` and `\sin(x)` round-trip.
@immutable
final class FunctionNode extends MathNode {
  /// Creates a function node with the given id and name.
  ///
  /// [name] is the function name without a leading backslash. It must be
  /// non-empty and must not contain a character that would break the
  /// `\operatorname{...}` encoding (see [isValidFunctionName]). A single
  /// internal space is allowed (`lim sup`); leading, trailing and repeated
  /// spaces are rejected so the decoded name cannot change.
  FunctionNode({required super.id, required this.name}) {
    if (!isValidFunctionName(name)) {
      throw ArgumentError.value(name, 'name', 'Invalid function name');
    }
  }

  /// The function name without a leading backslash.
  final String name;

  @override
  List<MathSlot> get slots => const [];

  @override
  MathNode withSlot(int index, MathSlot slot) => _throwSlotRange(index, 0);

  @override
  MathNode withId(String id) => FunctionNode(id: id, name: name);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FunctionNode && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is FunctionNode && other.name == name;
}

/// A `\text{…}` node whose body holds text-kind [SymbolNode]s.
@immutable
final class TextNode extends MathNode {
  /// Creates a text node with the given id and body.
  TextNode({required super.id, required this.body})
    : _slots = List<MathSlot>.unmodifiable(<MathSlot>[body]);

  /// The text content slot.
  final MathSlot body;

  /// Cached once at construction; slots are immutable.
  final List<MathSlot> _slots;

  @override
  List<MathSlot> get slots => _slots;

  @override
  MathNode withSlot(int slotIndex, MathSlot slot) {
    if (slotIndex == 0) {
      return TextNode(id: id, body: slot);
    }
    _throwSlotRange(slotIndex, 1);
  }

  @override
  MathNode withId(String id) => TextNode(id: id, body: body);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TextNode && other.id == id && other.body == body;

  @override
  int get hashCode => Object.hash(id, body);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is TextNode && _slotsEqualIgnoringIds(other.body, body);
}

/// A tabular environment such as `pmatrix`, `bmatrix`, `cases`, `aligned` or
/// `matrix`.
///
/// [rows] is stored row-major: each inner list is one rendered row and each of
/// its [MathSlot]s is one editable cell. Ragged rows are allowed — trailing
/// missing cells simply render as absent — so a freshly added row can be short.
/// Cells are exposed as a single flattened, row-major list through [slots],
/// which makes linear navigation (left/right, Tab) cross cells in reading order
/// without any matrix-specific code in the selection layer.
@immutable
final class MatrixNode extends MathNode {
  /// Creates a matrix node with the given [environment] and [rows].
  ///
  /// Both the outer row list and every inner row are defensively copied into
  /// unmodifiable lists, keeping the node deeply immutable.
  MatrixNode({
    required super.id,
    required this.environment,
    required List<List<MathSlot>> rows,
  }) : _rows = List<List<MathSlot>>.unmodifiable([
         for (final row in rows) List<MathSlot>.unmodifiable(row),
       ]),
       _slots = List<MathSlot>.unmodifiable([for (final row in rows) ...row]) {
    // An empty grid has no editable cell and encodes as an empty
    // environment, which KaTeX may not even parse back. Reject it up front.
    if (rows.isEmpty || rows.any((row) => row.isEmpty)) {
      throw ArgumentError.value(
        rows,
        'rows',
        'A matrix needs at least one row with at least one cell',
      );
    }
  }

  /// The LaTeX environment name, e.g. `pmatrix`, `bmatrix`, `cases`, `aligned`
  /// or `matrix`.
  final String environment;

  final List<List<MathSlot>> _rows;

  /// Cached once at construction; slots are immutable.
  final List<MathSlot> _slots;

  /// The rows of editable cells, in render order; each row is unmodifiable.
  List<List<MathSlot>> get rows => _rows;

  /// All cells flattened in row-major navigation order.
  @override
  List<MathSlot> get slots => _slots;

  @override
  MathNode withSlot(int index, MathSlot slot) {
    final count = slots.length;
    if (index < 0 || index >= count) _throwSlotRange(index, count);
    var remaining = index;
    var replaced = false;
    final newRows = <List<MathSlot>>[];
    for (final row in _rows) {
      if (!replaced && remaining < row.length) {
        final newRow = List<MathSlot>.of(row)..[remaining] = slot;
        newRows.add(List<MathSlot>.unmodifiable(newRow));
        replaced = true;
      } else {
        if (!replaced) remaining -= row.length;
        newRows.add(row);
      }
    }
    return MatrixNode(id: id, environment: environment, rows: newRows);
  }

  @override
  MathNode withId(String id) =>
      MatrixNode(id: id, environment: environment, rows: _rows);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MatrixNode &&
          other.id == id &&
          other.environment == environment &&
          _listEquality.equals(other._rows, _rows);

  @override
  int get hashCode => Object.hash(id, environment, _listEquality.hash(_rows));

  @override
  bool _equalsIgnoringIds(MathNode other) {
    if (other is! MatrixNode || other.environment != environment) return false;
    if (other._rows.length != _rows.length) return false;
    for (var r = 0; r < _rows.length; r++) {
      final a = _rows[r];
      final b = other._rows[r];
      if (a.length != b.length) return false;
      for (var c = 0; c < a.length; c++) {
        if (!_slotsEqualIgnoringIds(a[c], b[c])) return false;
      }
    }
    return true;
  }
}

/// Transient inline `\command` buffer while the user types.
///
/// [buffer] holds the typed characters without the leading backslash. The node
/// is never produced by decode; the codec emits its raw text and lowering shows
/// it as one literal token. Committing replaces it with a structured node (or
/// a [RawLatexNode] for an unknown command), and cancelling removes it.
@immutable
final class CommandBufferNode extends MathNode {
  /// Creates a buffer node with the given id and typed [buffer].
  CommandBufferNode({required super.id, required this.buffer});

  /// The typed command text, without the leading backslash.
  final String buffer;

  @override
  List<MathSlot> get slots => const [];

  @override
  MathNode withSlot(int index, MathSlot slot) => _throwSlotRange(index, 0);

  @override
  MathNode withId(String id) => CommandBufferNode(id: id, buffer: buffer);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommandBufferNode && other.id == id && other.buffer == buffer;

  @override
  int get hashCode => Object.hash(id, buffer);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is CommandBufferNode && other.buffer == buffer;
}

/// Fallback for LaTeX constructs without a structured node.
///
/// It renders through KaTeX, is navigated as one atom and encodes verbatim.
@immutable
final class RawLatexNode extends MathNode implements EditableSourceNode {
  /// Creates a raw-LaTeX node with the given id and LaTeX source.
  RawLatexNode({required super.id, required this.latex});

  /// The LaTeX source, stored verbatim.
  final String latex;

  @override
  String get editableSource => latex;

  @override
  List<MathSlot> get slots => const [];

  @override
  MathNode withSlot(int index, MathSlot slot) => _throwSlotRange(index, 0);

  @override
  MathNode withId(String id) => RawLatexNode(id: id, latex: latex);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RawLatexNode && other.id == id && other.latex == latex;

  @override
  int get hashCode => Object.hash(id, latex);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is RawLatexNode && other.latex == latex;
}

/// A supported, source-atomic `\ce{...}` formula or reaction.
///
/// The exact full [latex] is retained and the node has no editable child slots.
@immutable
final class ChemistryNode extends MathNode implements EditableSourceNode {
  /// Creates a chemistry node with the given id and exact full source.
  ChemistryNode({required super.id, required this.latex});

  /// The exact full `\ce{...}` source, stored verbatim.
  final String latex;

  @override
  String get editableSource => latex;

  @override
  List<MathSlot> get slots => const [];

  @override
  MathNode withSlot(int index, MathSlot slot) => _throwSlotRange(index, 0);

  @override
  MathNode withId(String id) => ChemistryNode(id: id, latex: latex);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChemistryNode && other.id == id && other.latex == latex;

  @override
  int get hashCode => Object.hash(id, latex);

  @override
  bool _equalsIgnoringIds(MathNode other) =>
      other is ChemistryNode && other.latex == latex;
}
