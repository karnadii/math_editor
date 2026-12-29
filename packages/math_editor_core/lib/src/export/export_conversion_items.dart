part of 'math_export_converter.dart';

extension _ItemFraming on _Conversion {
  List<_Item> _readItems(List<MathNode> nodes) {
    final stack = <_Frame>[_Frame()];
    for (final node in nodes) {
      if (node is ScriptNode) {
        final frame = stack.last;
        if (frame.items.isNotEmpty && frame.items.last is _PostfixItem) {
          final postfix = frame.items.last as _PostfixItem;
          if (postfix.script != null) {
            error(
              MathExportErrorCode.malformedScript,
              'A script already has a base',
              nodeId: node.id,
            );
            continue;
          }
          frame.items[frame.items.length - 1] = _PostfixItem(
            postfix.nodeId,
            script: node,
          );
          continue;
        }
        if (frame.items.isEmpty || frame.items.last is! _ValueItem) {
          error(
            MathExportErrorCode.malformedScript,
            'A script has no base',
            nodeId: node.id,
          );
          continue;
        }
        final value = frame.items.removeLast() as _ValueItem;
        if (value.script != null) {
          error(
            MathExportErrorCode.malformedScript,
            'A script already has a base',
            nodeId: node.id,
          );
          continue;
        }
        frame.items.add(_ValueItem(value.primary, script: node));
        continue;
      }
      if (node is SymbolNode && _isOpen(node.value)) {
        stack.add(
          _Frame(
            open: node.value,
            close: _matchingClose(node.value),
            openId: node.id,
          ),
        );
        continue;
      }
      if (node is SymbolNode && _isClose(node.value)) {
        if (stack.length == 1 || stack.last.close != node.value) {
          error(
            MathExportErrorCode.unmatchedDelimiter,
            'Closing delimiter "${node.value}" has no matching opener',
            nodeId: node.id,
          );
          continue;
        }
        final frame = stack.removeLast();
        stack.last.items.add(
          _ValueItem(
            _GroupPrimary(
              open: frame.open!,
              close: frame.close!,
              items: frame.items,
              nodeId: frame.openId!,
            ),
          ),
        );
        continue;
      }
      if (node is SymbolNode && node.value == '|') {
        if (stack.length > 1 && stack.last.open == '|') {
          final frame = stack.removeLast();
          stack.last.items.add(
            _ValueItem(
              _GroupPrimary(
                open: '|',
                close: '|',
                items: frame.items,
                nodeId: frame.openId!,
              ),
            ),
          );
        } else {
          stack.add(_Frame(open: '|', close: '|', openId: node.id));
        }
        continue;
      }
      final item = _itemFor(node);
      if (item != null) stack.last.items.add(item);
    }
    for (final frame in stack.skip(1)) {
      if (frame.openId != null) {
        error(
          MathExportErrorCode.unmatchedDelimiter,
          'Opening delimiter "${frame.open}" has no matching closer',
          nodeId: frame.openId,
        );
      }
    }
    return stack.first.items;
  }

  _Item? _itemFor(MathNode node) {
    if (node is SymbolNode) {
      final value = registry.canonicalize(node.value);
      if (value == ',') return _CommaItem(node.id);
      if (value == '!') return _PostfixItem(node.id);
      if (value == '^' || value == '_') {
        return _OperatorItem(value, node.id);
      }
      if (_Conversion._isBinaryOperator(value)) {
        return _OperatorItem(value, node.id);
      }
      if (node.kind == SymbolKind.relation ||
          registry.lookup(value)?.category == MathSymbolCategory.relation) {
        return _RelationItem(MathRelation.fromLatex(value), node.id);
      }
      if (node.kind == SymbolKind.operator ||
          registry.lookup(value)?.category == MathSymbolCategory.operator) {
        return _OperatorItem(value, node.id);
      }
      return _ValueItem(_NodePrimary(node));
    }
    return _ValueItem(_NodePrimary(node));
  }

  static bool _isOpen(String value) =>
      value == '(' ||
      value == '[' ||
      value == r'\{' ||
      value == r'\lbrace' ||
      value == r'\langle' ||
      value == r'\lceil' ||
      value == r'\lfloor';

  static bool _isClose(String value) =>
      value == ')' ||
      value == ']' ||
      value == r'\}' ||
      value == r'\rbrace' ||
      value == r'\rangle' ||
      value == r'\rceil' ||
      value == r'\rfloor';

  static String _matchingClose(String open) => switch (open) {
    '(' => ')',
    '[' => ']',
    r'\{' => r'\}',
    r'\lbrace' => r'\rbrace',
    r'\langle' => r'\rangle',
    r'\lceil' => r'\rceil',
    r'\lfloor' => r'\rfloor',
    _ => open,
  };
}

// -------------------------------------------------------------------------
// Internal items
// -------------------------------------------------------------------------

sealed class _Item {
  const _Item(this.nodeId);
  final String nodeId;
  String get label;
}

final class _ValueItem extends _Item {
  _ValueItem(this.primary, {this.script}) : super(primary.nodeId);
  final _Primary primary;
  final ScriptNode? script;
  @override
  String get label => primary.label;
}

final class _OperatorItem extends _Item {
  const _OperatorItem(this.value, super.nodeId);
  final String value;
  @override
  String get label => value;
}

final class _RelationItem extends _Item {
  const _RelationItem(this.relation, super.nodeId);
  final MathRelation relation;
  @override
  String get label => relation.latex;
}

final class _CommaItem extends _Item {
  const _CommaItem(super.nodeId);
  @override
  String get label => ',';
}

final class _PostfixItem extends _Item {
  const _PostfixItem(super.nodeId, {this.script});
  final ScriptNode? script;
  @override
  String get label => '!';
}

sealed class _Primary {
  const _Primary(this.nodeId);
  final String nodeId;
  String get label;
}

final class _NodePrimary extends _Primary {
  _NodePrimary(this.node) : super(node.id);
  final MathNode node;
  @override
  String get label => switch (node) {
    SymbolNode(:final value) => value,
    FunctionNode(:final name) => name,
    FractionNode() => r'\frac',
    RadicalNode() => r'\sqrt',
    DelimiterNode(:final left, :final right) => '$left…$right',
    BigOpNode(:final operator) => operator,
    MatrixNode(:final environment) => environment,
    TextNode() => r'\text',
    RawLatexNode() => r'\raw',
    ChemistryNode() => r'\ce',
    CommandBufferNode() => r'\command',
    _ => node.runtimeType.toString(),
  };
}

final class _GroupPrimary extends _Primary {
  _GroupPrimary({
    required this.open,
    required this.close,
    required this.items,
    required String nodeId,
  }) : super(nodeId);
  final String open;
  final String close;
  final List<_Item> items;
  @override
  String get label => '$open…$close';
}

final class _Frame {
  _Frame({this.open, this.close, this.openId});
  final String? open;
  final String? close;
  final String? openId;
  final List<_Item> items = <_Item>[];
}

final class _ParenArgument {
  const _ParenArgument(this.group, this.script);
  final _GroupPrimary group;
  final ScriptNode? script;
}

final class _Argument {
  const _Argument(this.expression, {this.script});
  final MathExpression expression;
  final ScriptNode? script;
}

final class _Arguments {
  const _Arguments(this.expressions, {this.script});
  final List<MathExpression> expressions;
  final ScriptNode? script;
}
