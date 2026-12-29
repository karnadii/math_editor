/// Boundary events a host expression list needs from a [MathField].
library;

import 'package:meta/meta.dart';

/// A navigation or deletion action that reached the edge of a [MathField].
///
/// The host owns expression lists and row switching. When a
/// field reports one of these events, the host can move focus to another row or
/// delete the empty row; the field itself never changes its document or focus.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathFieldBoundaryEvent {
  const MathFieldBoundaryEvent._(this.name);

  /// Up was pressed with no caret target above the first line.
  static const MathFieldBoundaryEvent upAtTop = MathFieldBoundaryEvent._(
    'upAtTop',
  );

  /// Down was pressed with no caret target below the last line.
  static const MathFieldBoundaryEvent downAtBottom = MathFieldBoundaryEvent._(
    'downAtBottom',
  );

  /// Backspace was pressed in an empty, editable field.
  static const MathFieldBoundaryEvent backspaceAtStart =
      MathFieldBoundaryEvent._('backspaceAtStart');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathFieldBoundaryEvent.$name';
}
