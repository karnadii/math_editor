/// Stateless id fallback for pure core editing functions.
///
/// Pure `EditorState → EditorState` transforms mint ids for the nodes they
/// create. They must not reach for a process-wide mutable counter: that would
/// make ids depend on call order, other editors and test order. This helper
/// derives a fresh, document-local generator instead.
library;

import 'ast.dart' show MathNode;
import 'id_generator.dart'
    show IdGenerator, MonotonicIdGenerator, NamespacedIdGenerator;
import 'math_document.dart' show MathDocument;

/// Returns the trailing decimal run of [id], or 0 when it has none.
///
/// Avoids allocating a [RegExp] match for every node: this helper is called
/// for each node of a document whenever an editing operation needs a fresh id.
int _trailingNumber(String id) {
  var start = id.length;
  while (start > 0) {
    final code = id.codeUnitAt(start - 1);
    if (code < 48 || code > 57) break;
    start--;
  }
  if (start == id.length) return 0;
  return int.tryParse(id.substring(start)) ?? 0;
}

/// Returns a deterministic [IdGenerator] whose first id cannot collide with any
/// id already present in [document].
///
/// Replaces the old `defaultIdGenerator` global as the fallback for callers
/// that do not inject a generator. It owns no mutable global state: the ids it
/// emits depend only on [document], never on call order. Production
/// callers always inject a per-controller `NamespacedIdGenerator`.
IdGenerator fallbackIdGenerator(MathDocument document) {
  var max = 0;
  void visit(MathNode node) {
    final value = _trailingNumber(node.id);
    if (value > max) max = value;
    for (final slot in node.slots) {
      for (final child in slot.children) {
        visit(child);
      }
    }
  }

  for (final node in document.root.children) {
    visit(node);
  }
  // The `auto_` prefix keeps fallback ids disjoint from both the plain `n…`
  // ids of a caller's SequentialIdGenerator and the per-controller
  // NamespacedIdGenerator namespaces.
  return NamespacedIdGenerator(
    'auto',
    delegate: MonotonicIdGenerator(start: max),
  );
}
