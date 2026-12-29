/// Neutral computation-ready tree for calculator hosts.
///
/// This is an output model. It is never stored in a [MathDocument] and it never
/// feeds the editor. The converter consumes the visual AST and the symbol
/// registry; hosts consume these statements and expressions.
library;

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

part 'export_expressions.dart';
part 'export_statements.dart';

/// A node in the neutral export tree.
///
/// [nodeId] is the id of the visual AST node that produced this value, or null
/// for a tree decoded from JSON. Hosts use it to mark the exact node that
/// caused an error.
///
/// Later releases may add kinds of nodes, so a `switch` over this type outside
/// this package needs a `_` case.
@immutable
sealed class MathExportNode {
  /// Creates a node with an optional visual-AST [nodeId].
  const MathExportNode({this.nodeId});

  /// The id of the source AST node, or null for a JSON-decoded node.
  final String? nodeId;

  /// The MathJSON-style JSON form of this node.
  ///
  /// Editor node ids are deliberately not serialized; [MathExportJson.fromJson]
  /// produces nodes with a null [nodeId].
  Object? toJson();

  /// Structural equality that ignores [nodeId].
  bool equalsIgnoringIds(MathExportNode other) =>
      const DeepCollectionEquality().equals(toJson(), other.toJson());
}

/// An expression the adapters consume.
///
/// Later releases add expressions, so a `switch` over this type outside this
/// package needs a `_` case. The adapters report such a node as unsupported.
@immutable
sealed class MathExpression extends MathExportNode {
  /// Creates an expression with an optional source [nodeId].
  const MathExpression({super.nodeId});
}

/// Never created. Keeps a `switch` over [MathExportNode] in another package
/// from being exhaustive, while one in this package still is.
abstract final class FutureMathExportNode extends MathExportNode {}

/// Never created; see [FutureMathExportNode].
abstract final class FutureMathExpression extends MathExpression {}

/// The MathJSON operation of [function]: `sin` is `Sin`.
String functionOperationName(MathFunctionKind function) =>
    _operationName(function.name);

/// The MathJSON operation of a built-in named [name]: `sin` is `Sin`.
String _operationName(String name) =>
    '${name[0].toUpperCase()}${name.substring(1)}';
