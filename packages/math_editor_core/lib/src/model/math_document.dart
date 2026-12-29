import 'package:meta/meta.dart';

import 'ast.dart';

/// Root container for an editable math expression.
///
/// A document is deeply immutable; edits produce a new document by
/// path-copying from the root to the changed slot.
@immutable
final class MathDocument {
  /// Creates a document with [root] as its root slot.
  const MathDocument({this.root = MathSlot.empty});

  /// The root slot of the expression.
  final MathSlot root;

  /// Structural equality that ignores node ids.
  bool equalsIgnoringIds(MathDocument other) =>
      root.equalsIgnoringIds(other.root);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is MathDocument && other.root == root;

  @override
  int get hashCode => root.hashCode;
}

/// The nesting depth of [document] (see [slotDepth]): 1 for a flat or
/// empty document, plus one per level of nested structure.
int documentDepth(MathDocument document) => slotDepth(document.root);
