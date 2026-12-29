/// Stable string tags that connect a box-tree span back to an AST location.
///
/// A reference is one of three shapes:
///
/// * `"<nodeId>"` — an editable atom.
/// * `"<nodeId>/<slotIndex>"` — an empty slot owned by that node.
/// * `"root"` — the empty root slot.
library;

import 'package:meta/meta.dart';

import 'soft_wrap_marker.dart';

/// An immutable box-tree tag identifying an atom, an empty slot, or the empty
/// root slot.
///
/// The [format] string is what is placed in an `HtmlNode`'s `id` attribute and
/// is carried back out on `SpanNode.sourceId`. Use [parse] to turn a tag read
/// from the box tree back into its structured form.
@immutable
final class SourceRef {
  const SourceRef._(this.nodeId, this.slotIndex, this.isRoot, this._formatted);

  /// Creates a reference to the atom with id [nodeId].
  ///
  /// Throws an [ArgumentError] if [nodeId] is empty, contains whitespace, or
  /// contains a `/` (the separator used by slot references), or belongs to the
  /// reserved soft-wrap marker namespace.
  factory SourceRef.atom(String nodeId) {
    _checkNodeId(nodeId);
    return SourceRef._(nodeId, null, false, nodeId);
  }

  /// Creates a reference to empty slot [slotIndex] of the node [nodeId].
  ///
  /// Throws an [ArgumentError] if [nodeId] is empty, contains whitespace or a
  /// `/`, belongs to the reserved soft-wrap marker namespace, or if [slotIndex]
  /// is negative.
  factory SourceRef.slot(String nodeId, int slotIndex) {
    _checkNodeId(nodeId);
    if (slotIndex < 0) {
      throw ArgumentError.value(slotIndex, 'slotIndex', 'must be non-negative');
    }
    return SourceRef._(nodeId, slotIndex, false, '$nodeId/$slotIndex');
  }

  /// The reference for the empty root slot.
  static const SourceRef root = SourceRef._('', null, true, 'root');

  /// Parses a [format]ted reference back into a [SourceRef].
  ///
  /// Throws a [FormatException] for malformed input, including an empty
  /// string, a bare `/`, a missing node id or slot index, a non-numeric or
  /// negative slot index, a slot index with a leading `root` node id, more than
  /// one `/`, or a reserved soft-wrap marker id.
  factory SourceRef.parse(String value) {
    if (SoftWrapMarker.isReservedSourceId(value)) {
      throw FormatException(
        'Soft-wrap markers are not editable source references',
        value,
        0,
      );
    }
    if (value == 'root') return root;
    final parts = value.split('/');
    if (parts.length == 1) {
      if (parts.first.isEmpty) {
        throw FormatException('Empty atom source reference', value, 0);
      }
      try {
        return SourceRef.atom(parts.first);
      } on ArgumentError {
        throw FormatException('Invalid atom source reference', value, 0);
      }
    }
    if (parts.length != 2) {
      throw FormatException(
        'Expected "<nodeId>" or "<nodeId>/<slotIndex>"',
        value,
        value.indexOf('/', value.indexOf('/') + 1),
      );
    }
    final nodeId = parts.first;
    // `int.tryParse` accepts surrounding whitespace, a leading `+`, and even
    // hex literals; a source ref must contain plain decimal digits only.
    if (!RegExp(r'^[0-9]+$').hasMatch(parts.last)) {
      throw FormatException(
        'Invalid slot index in source reference',
        value,
        value.indexOf('/') + 1,
      );
    }
    if (nodeId == 'root') {
      throw FormatException(
        '"root" is reserved for the empty root slot',
        value,
        0,
      );
    }
    final slotIndex = int.parse(parts.last);
    try {
      return SourceRef.slot(nodeId, slotIndex);
    } on ArgumentError {
      throw FormatException('Invalid node id in source reference', value, 0);
    }
  }

  static void _checkNodeId(String nodeId) {
    // The format uses '/' as the field separator, so it cannot appear in an
    // id; whitespace is rejected as well so `parse` stays unambiguous.
    // "root" is reserved for the root sentinel and would make an
    // atom ref indistinguishable from it.
    if (nodeId == 'root' ||
        SoftWrapMarker.isReservedSourceId(nodeId) ||
        !RegExp(r'^[^\s/]+$').hasMatch(nodeId)) {
      throw ArgumentError.value(
        nodeId,
        'nodeId',
        'must be non-empty, contain no whitespace or "/", and be outside '
            'the reserved soft-wrap marker namespace',
      );
    }
  }

  /// The owning node's id; empty for [root].
  final String nodeId;

  /// The zero-based slot index for a slot reference, or `null` for an atom or
  /// [root].
  final int? slotIndex;

  /// Whether this is the [root] reference (the empty root slot).
  final bool isRoot;

  final String _formatted;

  /// Returns the canonical string form placed in an `HtmlNode` `id`
  /// attribute.
  String format() => _formatted;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SourceRef &&
          other.nodeId == nodeId &&
          other.slotIndex == slotIndex &&
          other.isRoot == isRoot;

  @override
  int get hashCode => Object.hash(nodeId, slotIndex, isRoot);

  @override
  String toString() => 'SourceRef(${format()})';
}
