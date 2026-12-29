/// Internal zero-width break markers and root layout-group policy.
///
/// Marker ids occupy a namespace that `SourceRef` rejects. A user-authored
/// `\allowbreak` has no reserved id, so it remains an ordinary raw LaTeX atom
/// and can never be mistaken for an editor break opportunity.
///
/// A canonical marker id is `prefix + boundaryIndex + ':' + penalty`. The
/// penalty orders the opportunities without forbidding any of them: lower is
/// more attractive.
library;

import 'package:katex_layout/katex_layout.dart';

import '../model/ast.dart';

/// Constructs and recognizes the editor's reserved soft-wrap marker channel.
abstract final class SoftWrapMarker {
  /// The reserved prefix for every editor marker source id.
  static const sourceIdPrefix = '__math_editor_soft_wrap__:';

  /// Penalty of a break before a relation such as `=` (most preferred).
  static const int relationPenalty = 0;

  /// Penalty of a break before a binary operator such as `+`.
  static const int operatorPenalty = 1;

  /// Penalty of a break after punctuation such as `,`.
  static const int punctuationPenalty = 2;

  /// Penalty of a break between two ordinary root groups.
  static const int ordinaryPenalty = 3;

  /// Penalty of a break directly after a relation or binary operator.
  ///
  /// Such a break leaves the operator at the end of the line, so it is worse
  /// than an ordinary boundary even though TeX permits it.
  static const int trailingOperatorPenalty = 4;

  /// Penalty of a break directly before punctuation.
  ///
  /// The worst class: a line never starts with a comma or similar.
  static const int leadingPunctuationPenalty = 5;

  /// Returns the marker id for the root child index [boundaryIndex].
  ///
  /// The index identifies the first child after a safe root-group boundary and
  /// [penalty] orders this opportunity against the others (lower is better).
  /// Throws an [ArgumentError] when [boundaryIndex] or [penalty] is negative.
  static String sourceId(int boundaryIndex, {int penalty = ordinaryPenalty}) {
    if (boundaryIndex < 0) {
      throw ArgumentError.value(
        boundaryIndex,
        'boundaryIndex',
        'must be non-negative',
      );
    }
    if (penalty < 0) {
      throw ArgumentError.value(penalty, 'penalty', 'must be non-negative');
    }
    return '$sourceIdPrefix$boundaryIndex:$penalty';
  }

  /// Returns whether [value] belongs to the reserved marker namespace.
  ///
  /// Malformed reserved values are still reserved so `SourceRef` cannot accept
  /// them as editable atom or slot ids.
  static bool isReservedSourceId(String value) =>
      value.startsWith(sourceIdPrefix);

  /// Parses a canonical marker id into its root child index.
  ///
  /// Returns `null` for ordinary source ids, user raw `\allowbreak`, and
  /// malformed or non-canonical values in the reserved namespace.
  static int? parseBoundaryIndex(String? value) => _parse(value)?.$1;

  /// Parses a canonical marker id into its break penalty.
  ///
  /// Returns `null` exactly when [parseBoundaryIndex] does.
  static int? parsePenalty(String? value) => _parse(value)?.$2;

  static final RegExp _digits = RegExp(r'^[0-9]+$');

  /// Parses the canonical `index:penalty` pair, rejecting non-canonical digits.
  static (int, int)? _parse(String? value) {
    if (value == null || !isReservedSourceId(value)) return null;
    final parts = value.substring(sourceIdPrefix.length).split(':');
    if (parts.length != 2) return null;
    final parsed = <int>[];
    for (final part in parts) {
      if (part.isEmpty) return null;
      if (part.length > 1 && part.startsWith('0')) return null;
      if (!_digits.hasMatch(part)) return null;
      final number = int.tryParse(part);
      if (number == null) return null;
      parsed.add(number);
    }
    return (parsed[0], parsed[1]);
  }

  /// Builds a spacing-neutral `\allowbreak` node carrying a reserved id.
  static ParseNode parseNode(
    int boundaryIndex, {
    int penalty = ordinaryPenalty,
  }) => HtmlParseNode(
    mode: ParseMode.math,
    attributes: <String, String>{
      'id': sourceId(boundaryIndex, penalty: penalty),
    },
    body: const <ParseNode>[
      SpacingParseNode(mode: ParseMode.math, text: r'\allowbreak'),
    ],
  );

  /// Splits [root] into the atomic layout groups that a line can break between.
  ///
  /// One group contains a non-[ScriptNode] child and every immediately
  /// following script. Consecutive leading scripts form one empty-base group.
  /// Structured nodes and [RawLatexNode] are atomic; this policy never descends
  /// into their editable slots. Breaks are permitted only between the returned
  /// groups, never before the first or after the last.
  static List<List<MathNode>> rootLayoutGroups(MathSlot root) {
    final groups = <List<MathNode>>[];
    final children = root.children;
    var i = 0;
    while (i < children.length) {
      final group = <MathNode>[];
      if (children[i] is ScriptNode) {
        while (i < children.length && children[i] is ScriptNode) {
          group.add(children[i]);
          i++;
        }
      } else {
        group.add(children[i]);
        i++;
        while (i < children.length && children[i] is ScriptNode) {
          group.add(children[i]);
          i++;
        }
      }
      groups.add(group);
    }
    return List<List<MathNode>>.unmodifiable(<List<MathNode>>[
      for (final group in groups) List<MathNode>.unmodifiable(group),
    ]);
  }

  /// Penalty of the break opportunity between two adjacent root groups.
  ///
  /// Each group's base atom decides its class, so a script keeps its base's
  /// class. A break before a relation is most preferred, then before a binary
  /// operator, then after punctuation; a break that leaves an operator at the
  /// line end or starts a line with punctuation is demoted. Structured nodes,
  /// raw LaTeX and leading scripts have no operator class, so they stay
  /// ordinary: this never inspects a group's internals.
  static int breakPenaltyBetween(List<MathNode> before, List<MathNode> after) {
    final previous = _atomKind(before);
    final next = _atomKind(after);
    if (next == SymbolKind.relation) return relationPenalty;
    if (next == SymbolKind.operator) return operatorPenalty;
    if (next == SymbolKind.punctuation) return leadingPunctuationPenalty;
    if (previous == SymbolKind.punctuation) return punctuationPenalty;
    if (previous == SymbolKind.relation || previous == SymbolKind.operator) {
      return trailingOperatorPenalty;
    }
    return ordinaryPenalty;
  }

  /// The kind of [group]'s base atom, or null for atomic/scripted groups.
  static SymbolKind? _atomKind(List<MathNode> group) {
    if (group.isEmpty) return null;
    final base = group.first;
    return base is SymbolNode ? base.kind : null;
  }
}
