part of 'math_export_converter.dart';

extension _StatementConversion on _Conversion {
  MathStatement? _convertStatement(List<_Item> items) {
    if (items.isEmpty) {
      error(
        MathExportErrorCode.emptySlot,
        'The document is empty',
        slotOwnerId: null,
      );
      return null;
    }
    final relationIndices = <int>[
      for (var i = 0; i < items.length; i++)
        if (items[i] is _RelationItem) i,
    ];
    if (relationIndices.isNotEmpty) {
      return _convertRelation(items, relationIndices);
    }
    if (items.length == 1) {
      final item = items.first;
      if (item is _ValueItem) {
        final primary = item.primary;
        if (primary is _NodePrimary && primary.node is MatrixNode) {
          final matrix = primary.node as MatrixNode;
          if (matrix.environment == 'cases') {
            if (item.script != null) {
              error(
                MathExportErrorCode.unsupportedConstruct,
                'A script on a piecewise statement has no export',
                nodeId: item.script!.id,
              );
              return null;
            }
            return _convertCases(matrix);
          }
        }
      }
    }
    final commaIndices = <int>[
      for (var i = 0; i < items.length; i++)
        if (items[i] is _CommaItem) i,
    ];
    if (commaIndices.isNotEmpty) {
      return _convertList(items, commaIndices);
    }
    final expression = _convertExpression(items);
    if (expression == null) return null;
    if (expression is PointExpression) {
      return PointStatement(expression.coordinates, nodeId: expression.nodeId);
    }
    if (expression is VectorExpression) {
      return ListStatement(expression.elements, nodeId: expression.nodeId);
    }
    return ExpressionStatement(expression, nodeId: expression.nodeId);
  }

  MathStatement? _convertRelation(
    List<_Item> items,
    List<int> relationIndices,
  ) {
    if (relationIndices.first == 0 ||
        relationIndices.last == items.length - 1) {
      final relation =
          items[relationIndices.first == 0
                  ? relationIndices.first
                  : relationIndices.last]
              as _RelationItem;
      error(
        MathExportErrorCode.malformedRelation,
        'A relation has no operand',
        nodeId: relation.nodeId,
      );
      return null;
    }
    for (var i = 1; i < relationIndices.length; i++) {
      if (relationIndices[i] == relationIndices[i - 1] + 1) {
        error(
          MathExportErrorCode.malformedRelation,
          'Two relations have no operand between them',
          nodeId: (items[relationIndices[i]] as _RelationItem).nodeId,
        );
        return null;
      }
    }

    final segments = <List<_Item>>[];
    var start = 0;
    for (final index in relationIndices) {
      segments.add(items.sublist(start, index));
      start = index + 1;
    }
    segments.add(items.sublist(start));

    final relations = <MathRelation>[
      for (final index in relationIndices)
        (items[index] as _RelationItem).relation,
    ];
    final relationNodeIds = <String>[
      for (final index in relationIndices)
        (items[index] as _RelationItem).nodeId,
    ];

    if (relations.length == 1 &&
        relations.single.kind == MathRelationKind.equal) {
      final definition = _tryFunctionDefinition(
        segments.first,
        segments[1],
        relationNodeIds.single,
      );
      if (definition != null) return definition;
      if (errors.isNotEmpty) return null;
    }

    final operands = <MathExpression>[];
    for (final segment in segments) {
      final operand = _parseItemExpression(
        segment,
        nodeId: relationNodeIds.first,
      );
      if (operand == null) return null;
      operands.add(operand);
    }
    return RelationStatement(
      operands: operands,
      relations: relations,
      nodeId: relationNodeIds.first,
    );
  }

  MathStatement? _tryFunctionDefinition(
    List<_Item> leftItems,
    List<_Item> rightItems,
    String relationNodeId,
  ) {
    final leftParser = _ExpressionParser(this, leftItems);
    final left = leftParser.parseExpression();
    if (left == null || !leftParser.isAtEnd) return null;
    if (left is! HostFunctionExpression ||
        !options.userFunctionNames.contains(left.name)) {
      return null;
    }
    final parameters = <String>[];
    for (final argument in left.arguments) {
      if (argument is! VariableExpression || argument.name.isEmpty) {
        error(
          MathExportErrorCode.invalidFunctionParameters,
          'Function parameters must be plain variables',
          nodeId: left.nodeId ?? relationNodeId,
        );
        return null;
      }
      if (parameters.contains(argument.name)) {
        error(
          MathExportErrorCode.invalidFunctionParameters,
          'Use a different name for each function parameter',
          nodeId: argument.nodeId ?? left.nodeId ?? relationNodeId,
        );
        return null;
      }
      parameters.add(argument.name);
    }
    final body = _parseItemExpression(rightItems, nodeId: relationNodeId);
    if (body == null) return null;
    return FunctionDefinitionStatement(
      name: left.name,
      parameters: parameters,
      body: body,
      nodeId: left.nodeId ?? relationNodeId,
    );
  }

  MathStatement? _convertList(List<_Item> items, List<int> commaIndices) {
    if (commaIndices.first == 0 || commaIndices.last == items.length - 1) {
      final comma =
          items[commaIndices.first == 0
                  ? commaIndices.first
                  : commaIndices.last]
              as _CommaItem;
      error(
        MathExportErrorCode.missingOperand,
        'A list has an empty element',
        nodeId: comma.nodeId,
      );
      return null;
    }
    for (var i = 1; i < commaIndices.length; i++) {
      if (commaIndices[i] == commaIndices[i - 1] + 1) {
        error(
          MathExportErrorCode.missingOperand,
          'A list has an empty element',
          nodeId: (items[commaIndices[i]] as _CommaItem).nodeId,
        );
        return null;
      }
    }
    final elements = <MathExpression>[];
    var start = 0;
    for (final index in <int>[...commaIndices, items.length]) {
      final segment = items.sublist(start, index);
      final element = _parseItemExpression(
        segment,
        nodeId: (items[commaIndices.first] as _CommaItem).nodeId,
      );
      if (element == null) return null;
      elements.add(element);
      start = index + 1;
    }
    return ListStatement(
      elements,
      nodeId: (items[commaIndices.first] as _CommaItem).nodeId,
    );
  }

  MathStatement? _convertCases(MatrixNode node) {
    final branches = <MathPiecewiseBranch>[];
    // Cells flatten row-major (see `MatrixNode.slots`), so a slot error in
    // the second row must name its flattened index, not cell 0 of the row.
    var slotOffset = 0;
    for (final row in node.rows) {
      if (row.length > 2 || row.isEmpty) {
        error(
          MathExportErrorCode.unsupportedConstruct,
          'A cases row needs a value and an optional condition',
          nodeId: node.id,
        );
        return null;
      }
      final value = _parseSlot(row.first, node.id, slotOffset);
      if (value == null) return null;
      MathStatement? condition;
      if (row.length == 2 && !row[1].isEmpty) {
        final conditionItems = _readItems(row[1].children);
        if (conditionItems.length == 1 &&
            conditionItems.single is _ValueItem &&
            (conditionItems.single as _ValueItem).primary is _NodePrimary &&
            ((conditionItems.single as _ValueItem).primary as _NodePrimary).node
                is TextNode) {
          final conditionItem = conditionItems.single as _ValueItem;
          // `\text{otherwise}^2` must not drop the square and become an
          // unconditional branch: a scripted text condition is rejected.
          if (conditionItem.script != null) {
            error(
              MathExportErrorCode.unsupportedConstruct,
              'A script on a text condition has no export',
              nodeId: conditionItem.script!.id,
            );
            return null;
          }
          final text = (conditionItem.primary as _NodePrimary).node as TextNode;
          if (_textOf(text).toLowerCase() != 'otherwise') {
            error(
              MathExportErrorCode.unsupportedConstruct,
              'A text condition is only supported for "otherwise"',
              nodeId: text.id,
            );
            return null;
          }
        } else {
          final parsed = _convertCondition(row[1], node.id);
          if (parsed == null) return null;
          condition = parsed;
        }
      }
      branches.add(MathPiecewiseBranch(value: value, condition: condition));
      slotOffset += row.length;
    }
    return PiecewiseStatement(branches, nodeId: node.id);
  }

  MathStatement? _convertCondition(MathSlot slot, String ownerId) {
    final items = _readItems(slot.children);
    final indices = <int>[
      for (var i = 0; i < items.length; i++)
        if (items[i] is _RelationItem) i,
    ];
    if (indices.isEmpty) {
      error(
        MathExportErrorCode.malformedRelation,
        'A piecewise condition needs a relation',
        nodeId: ownerId,
      );
      return null;
    }
    return _convertRelation(items, indices);
  }

  String _textOf(TextNode node) => node.body.children
      .whereType<SymbolNode>()
      .map((symbol) => symbol.value)
      .join();
}
