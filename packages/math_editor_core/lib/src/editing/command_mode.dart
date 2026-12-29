/// Inline `\command` mode model.
///
/// The command buffer itself is an ordinary [CommandBufferNode] in the
/// document, so undo, rendering and serialization keep working while the user
/// types. Every function here is a pure `EditorState → EditorState` transform; no Flutter types are involved.
library;

import 'package:meta/meta.dart';

// DOCUMENTED ONE-WAY PORT: command-mode commits need the structured
// command table to build a node from a command name. The bridge never imports
// `editing/`, so this is a strict one-way edge. The architecture guard in
// `test/architecture/boundaries_test.dart` allows exactly this import and fails
// on any other `editing/ → katex_bridge/` reference.
import '../katex_bridge/latex_codec.dart'
    show buildStructuredLatexNode, kStructuredLatexCommands;
import '../model/fallback_ids.dart' show fallbackIdGenerator;
import '../model/ast.dart';
import '../model/id_generator.dart';
import '../model/math_document.dart';
import '../model/math_node_factory.dart';
import '../selection/math_position.dart';
import '../selection/math_selection.dart';
import '../selection/slot_path.dart';
import '../selection/slot_segment.dart';
import 'editor_actions.dart';
import 'editor_state.dart';
import 'smart_input.dart' show SmartInput;

/// One command name and the structured node it commits to.
@immutable
final class CommandEntry {
  /// Creates an entry for [name] (without a leading backslash).
  ///
  /// [frequency] is an optional host-supplied popularity hint: it
  /// breaks ties between same-quality fuzzy matches and orders the
  /// empty-query suggestion list. It never outranks match quality and
  /// never changes which name an exact commit selects.
  const CommandEntry({
    required this.name,
    required this.build,
    this.frequency = 0,
  });

  /// The command name without its leading backslash.
  final String name;

  /// Builds the committed node, drawing every id from the given factory.
  final MathNodeBuilder build;

  /// Popularity hint used only for suggestion ordering.
  final int frequency;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CommandEntry && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'CommandEntry($name)';
}

/// The built-in catalogue of commands recognized by inline command mode.
///
/// Names are stored without their leading backslash. Unknown names commit as
/// [RawLatexNode] instead. The default catalogue lists every name in
/// the codec's structured-command table; the completeness test enumerates
/// that table, so adding a codec command without a catalogue entry fails.
@immutable
final class CommandCatalogue {
  /// Creates the built-in catalogue from the codec's structured commands.
  CommandCatalogue()
    : _entries = List<CommandEntry>.unmodifiable(<CommandEntry>[
        for (final command in kStructuredLatexCommands)
          CommandEntry(
            name: command.name,
            build: (nodes) =>
                buildStructuredLatexNode(command.name, nodes.ids.next())!,
          ),
      ]);

  /// Creates a catalogue from an explicit set of [entries].
  ///
  /// Used for injection through a controller or [MathField].
  CommandCatalogue.explicit(Iterable<CommandEntry> entries)
    : _entries = List<CommandEntry>.unmodifiable(entries);

  final List<CommandEntry> _entries;

  /// All catalogue names, in stable display order.
  List<String> get names => <String>[for (final entry in _entries) entry.name];

  /// All catalogue entries, in stable display order.
  List<CommandEntry> get entries => _entries;

  /// Returns the entry for [name], or null when the command is unknown.
  CommandEntry? find(String name) {
    for (final entry in _entries) {
      if (entry.name == name) return entry;
    }
    return null;
  }
}

/// The default catalogue used by the editor and its tests.
final CommandCatalogue defaultCommandCatalogue = CommandCatalogue();

/// The category of a fuzzy match; smaller ranks sort first.
int? _matchRank(String candidate, String query) {
  if (candidate.startsWith(query)) return 0;
  if (candidate.contains(query)) return 1;
  if (_isSubsequence(query, candidate)) return 2;
  return null;
}

bool _isSubsequence(String query, String candidate) {
  var matched = 0;
  for (var i = 0; i < candidate.length && matched < query.length; i++) {
    if (candidate.codeUnitAt(i) == query.codeUnitAt(matched)) matched++;
  }
  return matched == query.length;
}

int _firstMatchIndex(String candidate, String query) {
  final direct = candidate.indexOf(query);
  if (direct >= 0) return direct;
  for (var i = 0; i < candidate.length; i++) {
    if (candidate.codeUnitAt(i) == query.codeUnitAt(0)) return i;
  }
  return candidate.length;
}

final class _Ranked {
  const _Ranked(this.name, this.rank, this.start, this.length, this.index);

  final String name;
  final int rank;
  final int start;
  final int length;

  /// Position in the caller's list (stable tie-break for empty queries).
  final int index;
}

/// Ranks [candidates] by how well they match [query].
///
/// A prefix match outranks a substring match, which outranks a subsequence
/// match. Within one category, descending [frequencies] break the
/// tie before the match position, then the candidate length, then
/// alphabetical order, so the result is deterministic. Frequency never
/// outranks match category. Candidates that do not match at all are
/// omitted. An empty [query] returns the candidates in frequency order
/// (original order when no frequencies are supplied). Matching is
/// case-sensitive: `G` matches `Gamma` but not `gamma`.
List<String> fuzzyRank(
  String query,
  Iterable<String> candidates, {
  Map<String, int> frequencies = const <String, int>{},
}) {
  final names = List<String>.of(candidates);
  if (query.isEmpty) {
    if (frequencies.isEmpty) return names;
    final order = List<int>.generate(names.length, (i) => i)
      ..sort((a, b) {
        final byFrequency = (frequencies[names[b]] ?? 0).compareTo(
          frequencies[names[a]] ?? 0,
        );
        return byFrequency != 0 ? byFrequency : a.compareTo(b);
      });
    return <String>[for (final i in order) names[i]];
  }
  final matches = <_Ranked>[];
  for (var i = 0; i < names.length; i++) {
    final candidate = names[i];
    final rank = _matchRank(candidate, query);
    if (rank == null) continue;
    matches.add(
      _Ranked(
        candidate,
        rank,
        _firstMatchIndex(candidate, query),
        candidate.length,
        i,
      ),
    );
  }
  matches.sort((a, b) {
    final byRank = a.rank.compareTo(b.rank);
    if (byRank != 0) return byRank;
    final byFrequency = (frequencies[b.name] ?? 0).compareTo(
      frequencies[a.name] ?? 0,
    );
    if (byFrequency != 0) return byFrequency;
    final byStart = a.start.compareTo(b.start);
    if (byStart != 0) return byStart;
    final byLength = a.length.compareTo(b.length);
    if (byLength != 0) return byLength;
    final byName = a.name.compareTo(b.name);
    return byName != 0 ? byName : a.index.compareTo(b.index);
  });
  return <String>[for (final match in matches) match.name];
}

/// Ranks catalogue [entries] for [query], best first.
///
/// This is [fuzzyRank] over entries: match category first, then descending
/// [CommandEntry.frequency], then match position, length and name. An
/// empty [query] ranks by frequency with stable catalogue order inside
/// each frequency. Non-matching entries are omitted.
List<CommandEntry> rankCommandEntries(
  String query,
  Iterable<CommandEntry> entries,
) {
  final list = List<CommandEntry>.of(entries);
  if (query.isEmpty) {
    final order = List<int>.generate(list.length, (i) => i)
      ..sort((a, b) {
        final byFrequency = list[b].frequency.compareTo(list[a].frequency);
        return byFrequency != 0 ? byFrequency : a.compareTo(b);
      });
    return <CommandEntry>[for (final i in order) list[i]];
  }
  final frequencies = <String, int>{
    for (final entry in list) entry.name: entry.frequency,
  };
  final ranked = fuzzyRank(query, <String>[
    for (final e in list) e.name,
  ], frequencies: frequencies);
  final byName = <String, CommandEntry>{for (final e in list) e.name: e};
  return <CommandEntry>[for (final name in ranked) byName[name]!];
}

/// The ghost-completion suffix for [query] over [entries].
///
/// Returns the text beyond [query] in the top-ranked entry when that entry
/// starts with [query] — the dimmed completion a field renders after the
/// caret. Returns null for an empty query, an exact command name, no
/// prefix match, or no match at all: a ghost never invents a completion
/// the ranking did not earn.
String? ghostCompletionSuffix(String query, Iterable<CommandEntry> entries) {
  if (query.isEmpty) return null;
  final list = List<CommandEntry>.of(entries);
  if (list.any((entry) => entry.name == query)) return null;
  final ranked = rankCommandEntries(query, list);
  if (ranked.isEmpty) return null;
  final top = ranked.first.name;
  if (!top.startsWith(query) || top.length <= query.length) return null;
  return top.substring(query.length);
}

final class _BufferLocation {
  const _BufferLocation(this.path, this.slot, this.index, this.node);

  final List<SlotSegment> path;
  final MathSlot slot;
  final int index;
  final CommandBufferNode node;
}

_BufferLocation? _bufferAtCaret(EditorState state) {
  if (!state.selection.isCollapsed) return null;
  final caret = state.selection.normalized(state.document).extent;
  final path = caret.slotPath;
  final slot = slotAtPath(state.document, path);
  final offset = caret.offset > slot.length ? slot.length : caret.offset;
  if (offset <= 0) return null;
  final node = slot.children[offset - 1];
  if (node is! CommandBufferNode) return null;
  return _BufferLocation(path, slot, offset - 1, node);
}

/// Returns the active command buffer directly before the caret, if any.
CommandBufferNode? findCommandBuffer(EditorState state) =>
    _bufferAtCaret(state)?.node;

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
  final index = childIndexInSlot(slot, segment.nodeId);
  final node = slot.children[index];
  final slots = node.slots;
  if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) {
    throw RangeError.range(segment.slotIndex, 0, slots.length - 1, 'slotIndex');
  }
  final updated = _replaceInSlot(
    slots[segment.slotIndex],
    path.sublist(1),
    replacement,
  );
  return slot.replaceRange(index, index + 1, <MathNode>[
    node.withSlot(segment.slotIndex, updated),
  ]);
}

EditorState _removeBuffer(EditorState state, _BufferLocation location) {
  final slot = location.slot.replaceRange(
    location.index,
    location.index + 1,
    const <MathNode>[],
  );
  return EditorState(
    document: _withSlot(state.document, location.path, slot),
    selection: MathSelection.collapsed(
      MathPosition(slotPath: location.path, offset: location.index),
    ),
  );
}

/// Opens an empty command buffer at the caret in response to `\`.
EditorState startCommand(EditorState state, {IdGenerator? ids}) {
  final node = CommandBufferNode(
    id: (ids ?? fallbackIdGenerator(state.document)).next(),
    buffer: '',
  );
  return EditorActions.insertNode(state, node);
}

/// Appends [text] to the active command buffer.
///
/// Characters are appended only when a buffer is active, so letter keys typed
/// outside command mode keep their normal symbol-insertion behavior.
EditorState appendToCommand(EditorState state, String text) {
  final location = _bufferAtCaret(state);
  if (location == null || text.isEmpty) return state;
  final updated = CommandBufferNode(
    id: location.node.id,
    buffer: '${location.node.buffer}$text',
  );
  final slot = location.slot.replaceRange(
    location.index,
    location.index + 1,
    <MathNode>[updated],
  );
  return EditorState(
    document: _withSlot(state.document, location.path, slot),
    selection: state.selection,
  );
}

/// Commits the active buffer to an exact catalogue match when one exists, or
/// to a [RawLatexNode] when no catalogue command matches.
///
/// An exact name always wins: `\in` is `\in`, never the fuzzy neighbour
/// `\int`. A popover pick is honoured only when the caller supplies
/// [selectedName]. Every structure puts the caret in its first editable slot;
/// leaf nodes leave the caret directly after the node.
EditorState commitCommand(
  EditorState state, {
  IdGenerator? ids,
  CommandCatalogue? catalogue,
  String? selectedName,
  bool prefillSumLowerLimit = false,
}) {
  final location = _bufferAtCaret(state);
  if (location == null) return state;
  final query = location.node.buffer;
  if (query.isEmpty) return _removeBuffer(state, location);

  final generator = ids ?? fallbackIdGenerator(state.document);
  final commands = catalogue ?? defaultCommandCatalogue;
  // A highlighted suggestion from the popover wins; otherwise fall
  // back to the exact name. There is no silent fuzzy substitution.
  final highlighted = selectedName == null ? null : commands.find(selectedName);
  final exact = commands.find(query);
  // Without an explicit popover pick, only an exact command name may
  // commit. A fuzzy match is a *suggestion*, not a silent substitution. A
  // pick that the catalogue does not contain falls back to the exact name.
  final entry = highlighted ?? exact;
  MathNode replacement;
  final int? innerSlot;
  var caretOffset = 0;
  if (entry == null) {
    replacement = RawLatexNode(id: generator.next(), latex: '\\$query');
    innerSlot = null;
  } else {
    final built = entry.build(MathNodeFactory(generator));
    // A bare `\sum`, `\int`, `\lim` or `\prod` has no limits yet. Give it an
    // empty lower limit so the caret has a first slot to enter.
    replacement = built is BigOpNode && built.slots.isEmpty
        ? BigOpNode(
            id: built.id,
            operator: built.operator,
            lower: MathSlot.empty,
            upper: built.upper,
            limits: built.limits,
          )
        : built;
    // An opt-in host prefills a fresh summation/product lower
    // limit with `n=`; the caret lands after the prefill.
    if (prefillSumLowerLimit &&
        replacement is BigOpNode &&
        SmartInput.isSummationOperator(replacement.operator) &&
        (replacement.lower == null || replacement.lower!.isEmpty)) {
      final op = replacement;
      final prefill = SmartInput.summationLowerPrefill(generator);
      replacement = BigOpNode(
        id: op.id,
        operator: op.operator,
        lower: prefill,
        upper: op.upper,
        limits: op.limits,
      );
      caretOffset = prefill.length;
    }
    innerSlot = replacement.slots.isEmpty ? null : 0;
  }

  final slot = location.slot.replaceRange(
    location.index,
    location.index + 1,
    <MathNode>[replacement],
  );
  final caret = innerSlot == null
      ? MathPosition(slotPath: location.path, offset: location.index + 1)
      : MathPosition(
          slotPath: <SlotSegment>[
            ...location.path,
            SlotSegment(replacement.id, innerSlot),
          ],
          offset: caretOffset,
        );
  return EditorState(
    document: _withSlot(state.document, location.path, slot),
    selection: MathSelection.collapsed(caret),
  );
}

/// Deletes one character from the active buffer, or cancels an empty buffer.
///
/// Backspace edits the command text: it removes the last
/// character while one is present and only removes the buffer itself once the
/// buffer is empty. A second Backspace on an empty buffer therefore cancels it.
EditorState backspaceInCommand(EditorState state) {
  final location = _bufferAtCaret(state);
  if (location == null) return state;
  final buffer = location.node.buffer;
  if (buffer.isEmpty) return _removeBuffer(state, location);
  final updated = CommandBufferNode(
    id: location.node.id,
    buffer: buffer.substring(0, buffer.length - 1),
  );
  final slot = location.slot.replaceRange(
    location.index,
    location.index + 1,
    <MathNode>[updated],
  );
  return EditorState(
    document: _withSlot(state.document, location.path, slot),
    selection: state.selection,
  );
}

/// Cancels the active buffer, removing it and restoring the plain text that
/// surrounded it.
EditorState cancelCommand(EditorState state) {
  final location = _bufferAtCaret(state);
  if (location == null) return state;
  return _removeBuffer(state, location);
}
