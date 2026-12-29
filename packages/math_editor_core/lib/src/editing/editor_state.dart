/// The immutable unit of editor state used for snapshot undo.
library;

import 'package:meta/meta.dart';

import '../model/math_document.dart';
import '../selection/math_selection.dart';

/// A complete editor snapshot: the document plus the caret/selection.
///
/// Every edit is a pure `EditorState → EditorState` function, so a
/// state can be stored directly on an undo stack and restored exactly,
/// including the selection. Both fields are deeply immutable.
@immutable
final class EditorState {
  /// Creates a state from [document] and [selection].
  const EditorState({required this.document, required this.selection});

  /// The immutable math AST at this point in time.
  final MathDocument document;

  /// The collapsed caret or range into [document].
  final MathSelection selection;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EditorState &&
          other.document == document &&
          other.selection == selection;

  @override
  int get hashCode => Object.hash(document, selection);

  @override
  String toString() =>
      'EditorState(document: $document, '
      'selection: $selection)';
}
