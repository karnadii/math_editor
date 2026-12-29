part of 'math_export_converter.dart';

extension _BigOpParsing on _ExpressionParser {
  MathExpression? _parseBigOp(BigOpNode node) {
    final operator = registry.canonicalize(node.operator);
    if (operator == r'\sum' || operator == r'\prod') {
      final bounds = _sumBounds(node);
      if (bounds == null) return null;
      final body = _parseTermRange(requiredNodeId: node.id);
      if (body == null) return null;
      return operator == r'\sum'
          ? SumExpression(
              variable: bounds.variable,
              lower: bounds.lower,
              upper: bounds.upper,
              body: body.expression,
              nodeId: node.id,
            )
          : ProductExpression(
              variable: bounds.variable,
              lower: bounds.lower,
              upper: bounds.upper,
              body: body.expression,
              nodeId: node.id,
            );
    }
    if (operator == r'\int') {
      final lower = node.lower == null || node.lower!.isEmpty
          ? null
          : conversion._parseSlot(node.lower!, node.id, 0);
      if (node.lower != null && !node.lower!.isEmpty && lower == null) {
        return null;
      }
      MathExpression? upper;
      if (node.upper != null && !node.upper!.isEmpty) {
        upper = conversion._parseSlot(node.upper!, node.id, 1);
        if (upper == null) return null;
      }
      final body = _parseTermRange(
        requiredNodeId: node.id,
        stripDifferential: true,
      );
      if (body == null) return null;
      return IntegralExpression(
        body: body.expression,
        variable: body.variable,
        lower: lower,
        upper: upper,
        nodeId: node.id,
      );
    }
    if (operator == r'\lim') {
      final bounds = _limitBounds(node);
      if (bounds == null) return null;
      final body = _parseTermRange(requiredNodeId: node.id);
      if (body == null) return null;
      return LimitExpression(
        variable: bounds.variable,
        target: bounds.target,
        body: body.expression,
        direction: bounds.direction,
        nodeId: node.id,
      );
    }
    conversion.error(
      MathExportErrorCode.unsupportedConstruct,
      'Big operator "$operator" has no numeric export',
      nodeId: node.id,
    );
    return null;
  }

  _Bounds? _sumBounds(BigOpNode node) {
    final lowerSlot = node.lower;
    MathExpression? lower;
    String? variable;
    if (lowerSlot != null && !lowerSlot.isEmpty) {
      final items = conversion._readItems(lowerSlot.children);
      final equalIndices = <int>[
        for (var i = 0; i < items.length; i++)
          if (items[i] is _RelationItem &&
              (items[i] as _RelationItem).relation.kind ==
                  MathRelationKind.equal)
            i,
      ];
      if (equalIndices.length > 1 ||
          (equalIndices.length == 1 &&
              (equalIndices.single == 0 ||
                  equalIndices.single == items.length - 1))) {
        conversion.error(
          MathExportErrorCode.malformedBounds,
          'A bound needs both a variable and a value',
          nodeId: node.id,
        );
        return null;
      }
      if (equalIndices.length == 1) {
        final leftItems = items.sublist(0, equalIndices.single);
        final variableName = _singleVariable(leftItems);
        if (variableName == null) {
          conversion.error(
            MathExportErrorCode.malformedBounds,
            'A bound variable must be a plain variable',
            nodeId: node.id,
          );
          return null;
        }
        variable = variableName;
        lower = conversion._parseItemExpression(
          items.sublist(equalIndices.single + 1),
          nodeId: node.id,
        );
        if (lower == null) return null;
      } else {
        variable = _singleVariable(items);
        if (variable == null) {
          conversion.error(
            MathExportErrorCode.malformedBounds,
            'A bound variable must be a plain variable',
            nodeId: node.id,
          );
          return null;
        }
      }
    }
    if (variable == null) {
      conversion.error(
        MathExportErrorCode.malformedBounds,
        'A sum or product needs a bound variable',
        nodeId: node.id,
      );
      return null;
    }
    MathExpression? upper;
    if (node.upper != null && !node.upper!.isEmpty) {
      upper = conversion._parseSlot(node.upper!, node.id, 1);
      if (upper == null) return null;
    }
    return _Bounds(variable: variable, lower: lower, upper: upper);
  }

  _LimitBounds? _limitBounds(BigOpNode node) {
    // A limit has no upper slot in the neutral tree: `\lim_{x\to0}^2 x`
    // would silently drop the `2`, so reject it instead of guessing.
    if (node.upper != null && !node.upper!.isEmpty) {
      conversion.error(
        MathExportErrorCode.malformedBounds,
        'A limit has no upper bound',
        nodeId: node.id,
      );
      return null;
    }
    final lowerSlot = node.lower;
    if (lowerSlot == null || lowerSlot.isEmpty) {
      conversion.error(
        MathExportErrorCode.malformedBounds,
        'A limit needs a variable and a target',
        nodeId: node.id,
      );
      return null;
    }
    final items = conversion._readItems(lowerSlot.children);
    final relationIndices = <int>[
      for (var i = 0; i < items.length; i++)
        if (items[i] is _RelationItem) i,
    ];
    if (relationIndices.length != 1) {
      conversion.error(
        MathExportErrorCode.malformedBounds,
        'A limit needs exactly one relation',
        nodeId: node.id,
      );
      return null;
    }
    final relationIndex = relationIndices.single;
    if (relationIndex == 0 || relationIndex == items.length - 1) {
      conversion.error(
        MathExportErrorCode.malformedBounds,
        'A limit relation needs both sides',
        nodeId: node.id,
      );
      return null;
    }
    final relation = items[relationIndex] as _RelationItem;
    if (relation.relation.kind != MathRelationKind.approaches) {
      conversion.error(
        MathExportErrorCode.malformedBounds,
        'A limit needs an arrow (\\to)',
        nodeId: relation.nodeId,
      );
      return null;
    }
    final variable = _singleVariable(items.sublist(0, relationIndex));
    if (variable == null) {
      conversion.error(
        MathExportErrorCode.malformedBounds,
        'A limit variable must be a plain variable',
        nodeId: node.id,
      );
      return null;
    }
    final targetItems = items.sublist(relationIndex + 1);
    var direction = MathLimitDirection.both;
    if (targetItems.isNotEmpty) {
      final last = targetItems.last;
      if (last is _ValueItem && last.script != null) {
        final script = last.script!;
        if (script.subscript == null && script.superscript != null) {
          final superItems = conversion._readItems(
            script.superscript!.children,
          );
          if (superItems.length == 1 && superItems.single is _OperatorItem) {
            final side = (superItems.single as _OperatorItem).value;
            if (side == '+' || side == '-') {
              direction = side == '+'
                  ? MathLimitDirection.right
                  : MathLimitDirection.left;
              targetItems[targetItems.length - 1] = _ValueItem(last.primary);
            }
          }
        }
      }
    }
    final target = conversion._parseItemExpression(
      targetItems,
      nodeId: node.id,
    );
    if (target == null) return null;
    return _LimitBounds(
      variable: variable,
      target: target,
      direction: direction,
    );
  }

  String? _singleVariable(List<_Item> items) {
    if (items.length != 1) return null;
    final item = items.single;
    // A scripted variable (`i^2`, `i_k`) is not a plain bound variable:
    // keeping only its name would silently change the bound.
    if (item is! _ValueItem || item.script != null) return null;
    if (item.primary is! _NodePrimary) return null;
    final node = (item.primary as _NodePrimary).node;
    if (node is! SymbolNode) return null;
    if (node.kind == SymbolKind.number ||
        node.kind == SymbolKind.operator ||
        node.kind == SymbolKind.relation ||
        node.kind == SymbolKind.open ||
        node.kind == SymbolKind.close ||
        node.kind == SymbolKind.punctuation) {
      return null;
    }
    return conversion.variableName(node.value);
  }

  _TermResult? _parseTermRange({
    required String requiredNodeId,
    bool stripDifferential = false,
  }) {
    final end = _findTermEnd(index);
    var bodyItems = items.sublist(index, end);
    String? variable;
    if (stripDifferential && bodyItems.length >= 2) {
      final last = bodyItems[bodyItems.length - 1];
      final before = bodyItems[bodyItems.length - 2];
      final lastVariable = _simpleVariableItem(last);
      if (lastVariable != null &&
          before is _ValueItem &&
          before.primary is _NodePrimary &&
          (before.primary as _NodePrimary).node is SymbolNode &&
          ((before.primary as _NodePrimary).node as SymbolNode).value == 'd' &&
          before.script == null) {
        variable = lastVariable;
        bodyItems = bodyItems.sublist(0, bodyItems.length - 2);
      }
    }
    if (bodyItems.isEmpty) {
      conversion.error(
        MathExportErrorCode.missingBody,
        'This operator needs a body',
        nodeId: requiredNodeId,
      );
      return null;
    }
    final body = conversion._parseItemExpression(
      bodyItems,
      nodeId: requiredNodeId,
    );
    if (body == null) return null;
    index = end;
    return _TermResult(body, variable);
  }

  String? _simpleVariableItem(_Item item) {
    if (item is! _ValueItem || item.script != null) return null;
    if (item.primary is! _NodePrimary) return null;
    final node = (item.primary as _NodePrimary).node;
    if (node is! SymbolNode) return null;
    if (node.kind != SymbolKind.variable) return null;
    if (node.value.startsWith(r'\')) {
      final category = registry
          .lookup(registry.canonicalize(node.value))
          ?.category;
      if (category == MathSymbolCategory.function ||
          category == MathSymbolCategory.constant) {
        return null;
      }
    }
    return conversion.variableName(node.value);
  }

  int _findTermEnd(int start) {
    var expectValue = true;
    var i = start;
    while (i < items.length) {
      final item = items[i];
      if (item is _RelationItem || item is _CommaItem) break;
      if (expectValue) {
        if (item is _OperatorItem && (item.value == '-' || item.value == '+')) {
          i++;
          continue;
        }
        if (item is _ValueItem) {
          expectValue = false;
          i++;
          continue;
        }
        break;
      }
      if (item is _PostfixItem) {
        i++;
        continue;
      }
      if (item is _OperatorItem &&
          (item.value == '*' ||
              item.value == '/' ||
              item.value == r'\times' ||
              item.value == r'\cdot' ||
              item.value == r'\div')) {
        expectValue = true;
        i++;
        continue;
      }
      if (item is _ValueItem) {
        i++;
        continue;
      }
      break;
    }
    return i;
  }
}

final class _Bounds {
  const _Bounds({required this.variable, this.lower, this.upper});
  final String variable;
  final MathExpression? lower;
  final MathExpression? upper;
}

final class _LimitBounds {
  const _LimitBounds({
    required this.variable,
    required this.target,
    required this.direction,
  });
  final String variable;
  final MathExpression target;
  final MathLimitDirection direction;
}

final class _TermResult {
  const _TermResult(this.expression, this.variable);
  final MathExpression expression;
  final String? variable;
}
