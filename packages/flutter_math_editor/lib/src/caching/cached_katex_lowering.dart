/// Identity-checked cache of lowered KaTeX parse nodes.
///
/// Editing a document path-copies only the changed node, so every untouched
/// node keeps its object identity. Lowering those nodes again is redundant:
/// [CachedKatexLowering] remembers the lowered subtree for each node id and
/// reuses it while the node instance is unchanged. When a node is replaced the
/// cache lowers just that node and forgets the old subtree.
///
/// Scripts are sibling-attached: a `ScriptNode`'s parse node wraps
/// the lowered node before it. The cache therefore stores a whole group —
/// one base node plus its following scripts — keyed by the base node's id.
/// A document containing scripts is fully cacheable, and an edit elsewhere
/// still reuses the untouched groups. Nodes that disappear from
/// the document are evicted on the next call.
library;

import 'package:katex_layout/katex_layout.dart'
    show
        BoxNode,
        KatexOptions,
        KatexParseException,
        ParseNode,
        renderNodesToBox;
import 'package:math_editor_core/editor_internals.dart'
    show KatexLowering, SoftWrapMarker;
import 'package:math_editor_core/math_editor_core.dart'
    show MathDecimalSeparator, MathDocument, MathNode, MathSlot, ScriptNode;

/// Lowers a [MathDocument], reusing parse subtrees for unchanged nodes.
///
/// Instances keep their own cache, so one cache per editor is appropriate: the
/// identity check is what makes a reused subtree safe.
final class CachedKatexLowering {
  /// Creates an empty cache.
  CachedKatexLowering({this.forEditing = false});

  /// Whether editor-specific adjustments (e.g. trailing binary spacing) apply.
  final bool forEditing;

  final Map<String, _Entry> _entries = <String, _Entry>{};

  /// Number of node groups currently held by the cache.
  int get cachedNodeCount => _entries.length;

  /// Forgets every cached subtree.
  void clearCache() => _entries.clear();

  /// Retry with literal raw atoms if the complete layout rejects a size or
  /// delimiter. The original document, selection and cached groups survive.
  BoxNode render(
    MathDocument document, {
    required KatexOptions options,
    required bool softWrap,
    required MathDecimalSeparator decimalSeparator,
    bool groupDigits = false,
    bool visualCasesComma = false,
  }) {
    try {
      return renderNodesToBox(
        lower(
          document,
          softWrap: softWrap,
          decimalSeparator: decimalSeparator,
          groupDigits: groupDigits,
          visualCasesComma: visualCasesComma,
        ),
        options: options,
      );
    } on KatexParseException {
      try {
        return renderNodesToBox(
          KatexLowering.lower(
            document,
            forEditing: forEditing,
            literalRaw: true,
            softWrap: softWrap,
            decimalSeparator: decimalSeparator,
            groupDigits: groupDigits,
            visualCasesComma: visualCasesComma,
          ),
          options: options,
        );
      } on KatexParseException {
        return renderNodesToBox(const <ParseNode>[], options: options);
      }
    }
  }

  /// Lowers [document] to parse nodes, reusing unchanged node subtrees.
  ///
  /// [decimalSeparator] is part of the cache key: a subtree lowered with the
  /// dot is never reused after the host switches to the comma, and vice versa. An unchanged separator keeps every cached subtree.
  /// [visualCasesComma] and [groupDigits] are part of the cache key the
  /// same way: nested-slot grouping paint lives inside subtrees,
  /// while root-level grouping spaces are assembled between groups below
  /// and never enter a cached subtree.
  ///
  /// The result is identical to [KatexLowering.lower] for every document,
  /// [softWrap] mode, [decimalSeparator], [groupDigits] and
  /// [visualCasesComma]: each cached subtree was itself
  /// produced by lowering that single marker-free group. Root markers are
  /// assembled fresh on every call, so switching modes cannot reuse a layout
  /// with missing or stale markers.
  List<ParseNode> lower(
    MathDocument document, {
    bool softWrap = false,
    MathDecimalSeparator decimalSeparator = MathDecimalSeparator.dot,
    bool groupDigits = false,
    bool visualCasesComma = false,
  }) {
    // An empty root slot lowers to the phantom placeholder; there are
    // no groups to cache, so take the same uncached path as before.
    if (document.root.isEmpty) {
      clearCache();
      return KatexLowering.lower(
        document,
        forEditing: forEditing,
        softWrap: softWrap,
        decimalSeparator: decimalSeparator,
        groupDigits: groupDigits,
        visualCasesComma: visualCasesComma,
      );
    }

    final groups = SoftWrapMarker.rootLayoutGroups(document.root);
    // Grouping thin spaces belong between root groups (a digit run
    // spans groups), so they are assembled here like the wrap markers and
    // never cached inside a subtree. The nodes come from lowering a
    // one-group document through the identical code path as the session.
    final groupingBoundaries = groupDigits
        ? KatexLowering.digitGroupingBoundaries(document.root)
        : const <int>{};
    final result = <ParseNode>[];
    final liveIds = <String>{};
    var boundaryIndex = 0;
    for (var i = 0; i < groups.length; i++) {
      final group = groups[i];
      if (softWrap && i > 0) {
        result.add(
          SoftWrapMarker.parseNode(
            boundaryIndex,
            penalty: SoftWrapMarker.breakPenaltyBetween(
              groups[i - 1],
              groups[i],
            ),
          ),
        );
      }
      if (groupingBoundaries.contains(boundaryIndex)) {
        result.addAll(KatexLowering.thinSpaceNodes());
      }
      final first = group.first;
      if (first is ScriptNode) {
        // Leading scripts have an empty base. They remain uncached, matching
        // the existing policy while still forming one atomic layout group.
        result.addAll(
          KatexLowering.lower(
            MathDocument(root: MathSlot(group)),
            forEditing: forEditing,
            decimalSeparator: decimalSeparator,
            groupDigits: groupDigits,
            visualCasesComma: visualCasesComma,
          ),
        );
      } else {
        final scripts = group.skip(1).whereType<ScriptNode>().toList();
        liveIds.add(first.id);
        final entry = _entries[first.id];
        if (entry != null &&
            identical(entry.node, first) &&
            entry.decimalSeparator == decimalSeparator &&
            entry.groupDigits == groupDigits &&
            entry.visualCasesComma == visualCasesComma &&
            _sameScripts(entry.scripts, scripts)) {
          result.addAll(entry.lowered);
        } else {
          final lowered = KatexLowering.lower(
            MathDocument(root: MathSlot(<MathNode>[first, ...scripts])),
            forEditing: forEditing,
            decimalSeparator: decimalSeparator,
            groupDigits: groupDigits,
            visualCasesComma: visualCasesComma,
          );
          _entries[first.id] = _Entry(
            first,
            scripts,
            lowered,
            decimalSeparator,
            groupDigits,
            visualCasesComma,
          );
          result.addAll(lowered);
        }
      }
      boundaryIndex += group.length;
    }

    if (forEditing && KatexLowering.isTrailingBin(document.root)) {
      result.add(KatexLowering.trailingBinNode(document.root.children.last.id));
    }

    // Deleted groups must not keep their (possibly large) parse trees alive.
    _entries.removeWhere((id, _) => !liveIds.contains(id));
    return result;
  }

  static bool _sameScripts(List<ScriptNode> a, List<ScriptNode> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }
}

/// One cached node group and the parse nodes it lowered to.
final class _Entry {
  const _Entry(
    this.node,
    this.scripts,
    this.lowered,
    this.decimalSeparator,
    this.groupDigits,
    this.visualCasesComma,
  );

  final MathNode node;
  final List<ScriptNode> scripts;
  final List<ParseNode> lowered;
  final MathDecimalSeparator decimalSeparator;
  final bool groupDigits;
  final bool visualCasesComma;
}
