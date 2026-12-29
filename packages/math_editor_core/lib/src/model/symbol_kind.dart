/// Category of a [SymbolNode], used for spacing and input behavior.
///
/// Kept in its own library so the symbol registry and the AST can share it
/// without an import cycle.
library;

import 'package:meta/meta.dart';

/// Category of a [SymbolNode], used for spacing and input behavior.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class SymbolKind {
  const SymbolKind._(this.name);

  /// A numeric literal such as `2`.
  static const SymbolKind number = SymbolKind._('number');

  /// A variable such as `x`.
  static const SymbolKind variable = SymbolKind._('variable');

  /// An operator such as `+`.
  static const SymbolKind operator = SymbolKind._('operator');

  /// A relation such as `=`.
  static const SymbolKind relation = SymbolKind._('relation');

  /// An opening delimiter such as `(`.
  static const SymbolKind open = SymbolKind._('open');

  /// A closing delimiter such as `)`.
  static const SymbolKind close = SymbolKind._('close');

  /// Punctuation such as `,`.
  static const SymbolKind punctuation = SymbolKind._('punctuation');

  /// A character inside [TextNode].
  static const SymbolKind text = SymbolKind._('text');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'SymbolKind.$name';
}
