// Part of the LaTeX codec library.
part of 'latex_codec.dart';

// Public LaTeX is always valid and marker-free. Editor transients
// are published as valid LaTeX text; decode never creates editor-only nodes
// from user input.
/// Which bound an input-limit preflight rejected.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class InputLimitKind {
  const InputLimitKind._(this.name);

  /// The input holds more characters than the limit allows.
  static const InputLimitKind tooLong = InputLimitKind._('tooLong');

  /// The input nests groups/environments/delimiters deeper than allowed.
  static const InputLimitKind tooDeep = InputLimitKind._('tooDeep');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'InputLimitKind.$name';
}

/// A recoverable rejection of oversized or over-nested input.
///
/// Produced by the iterative preflight in `LatexCodec.checkInputLimits`
/// before any recursive parse runs, and by the paste normalizer on top of
/// it. Carrying the bare facts ([kind], [limit], [actual] and the source
/// [offset] where the depth was exceeded) lets a host show its own wording
/// while [message] stays a ready-to-display fallback. A diagnostic never
/// throws on its own: the codec wraps it in a [LatexDecodeException] and
/// the paste layer returns it on `MathPasteDocument.diagnostic`, so callers
/// can recover (keep the current document/selection, invite a smaller
/// paste) instead of crashing.
@immutable
final class InputLimitDiagnostic {
  /// Creates a diagnostic for one rejected bound.
  const InputLimitDiagnostic({
    required this.kind,
    required this.limit,
    required this.actual,
    this.offset,
  });

  /// Which bound was exceeded.
  final InputLimitKind kind;

  /// The maximum allowed value for [kind].
  final int limit;

  /// The observed value that exceeded [limit].
  final int actual;

  /// Offset of the opening token that exceeded a depth limit, or `null`
  /// for a length rejection (the whole input is the offender).
  final int? offset;

  /// A short, actionable explanation suitable for display as-is.
  String get message => switch (kind) {
    InputLimitKind.tooLong =>
      'Input is too large ($actual characters; limit $limit). '
          'Paste a shorter expression, or split the input across fields.',
    _ =>
      'Input is nested too deeply (depth $actual; limit $limit'
          '${offset == null ? '' : ' at character $offset'}). '
          'Flatten nested groups, or split the input across fields.',
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InputLimitDiagnostic &&
          other.kind == kind &&
          other.limit == limit &&
          other.actual == actual &&
          other.offset == offset;

  @override
  int get hashCode => Object.hash(kind, limit, actual, offset);

  @override
  String toString() =>
      'InputLimitDiagnostic($kind, '
      'limit: $limit, actual: $actual, offset: $offset)';
}

/// Thrown by [LatexCodec.decode] when KaTeX rejects the input LaTeX.
///
/// Wraps KaTeX's `KatexParseException` so callers do not need to import the bridge's
/// dependency. [offset] is the zero-based source position reported by KaTeX.
///
/// When the input-limit preflight rejects the source before any parsing,
/// [limitDiagnostic] carries the [InputLimitDiagnostic] and [isInputLimit]
/// is true, so a caller can tell a bound rejection (keep the current
/// document and selection untouched) from a syntax error.
@immutable
final class LatexDecodeException implements Exception {
  /// Creates an exception with a human-readable [message] and source [offset].
  const LatexDecodeException(this.message, this.offset, {this.limitDiagnostic});

  /// The contextualized KaTeX error message.
  final String message;

  /// Zero-based offset into the source string, or `null` if unavailable.
  final int? offset;

  /// Why an input-limit preflight rejected the source, or `null` when the
  /// failure came from parsing itself.
  final InputLimitDiagnostic? limitDiagnostic;

  /// Whether the input-limit preflight rejected the source.
  bool get isInputLimit => limitDiagnostic != null;

  @override
  String toString() => offset == null
      ? 'LatexDecodeException: $message'
      : 'LatexDecodeException at offset $offset: $message';
}
