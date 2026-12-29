part of 'math_export_converter.dart';

extension _ExpressionStructures on _ExpressionParser {
  MathExpression? _parseGroup(_GroupPrimary group) {
    // Half-open intervals (`(0,1]`, `[0,1)`) have no neutral node yet.
    // A `\left…\right` pair whose fences disagree must not be read as the
    // matched point/list/group its opener suggests.
    final expectedClose = _expectedFenceClose(group.open);
    if (expectedClose != null && group.close != expectedClose) {
      conversion.error(
        MathExportErrorCode.unmatchedDelimiter,
        'Delimiter "${group.open}…${group.close}" has mismatched fences',
        nodeId: group.nodeId,
      );
      return null;
    }
    if (group.open == '(') {
      final segments = _segments(group);
      if (segments == null) return null;
      if (segments.length > 1) {
        final coordinates = <MathExpression>[];
        for (final segment in segments) {
          final coordinate = conversion._parseItemExpression(
            segment,
            nodeId: group.nodeId,
          );
          if (coordinate == null) return null;
          coordinates.add(coordinate);
        }
        return PointExpression(coordinates, nodeId: group.nodeId);
      }
      return conversion._parseItemExpression(
        segments.single,
        nodeId: group.nodeId,
      );
    }
    if (group.open == '[') {
      final segments = _segments(group);
      if (segments == null) return null;
      final elements = <MathExpression>[];
      for (final segment in segments) {
        final element = conversion._parseItemExpression(
          segment,
          nodeId: group.nodeId,
        );
        if (element == null) return null;
        elements.add(element);
      }
      return VectorExpression(elements, nodeId: group.nodeId);
    }
    if (group.open == r'\{') {
      final segments = _segments(group);
      if (segments == null) return null;
      if (segments.length > 1) {
        conversion.error(
          MathExportErrorCode.unsupportedConstruct,
          'Set literals have no numeric export',
          nodeId: group.nodeId,
        );
        return null;
      }
      return conversion._parseItemExpression(
        segments.single,
        nodeId: group.nodeId,
      );
    }
    if (group.open == r'\lceil' || group.open == r'\lfloor') {
      final inner = _singleGroupExpression(group);
      if (inner == null) return null;
      return FunctionExpression(
        group.open == r'\lceil'
            ? MathFunctionKind.ceil
            : MathFunctionKind.floor,
        inner,
        nodeId: group.nodeId,
      );
    }
    if (group.open == '|') {
      final inner = _singleGroupExpression(group);
      if (inner == null) return null;
      return FunctionExpression(
        MathFunctionKind.abs,
        inner,
        nodeId: group.nodeId,
      );
    }
    conversion.error(
      MathExportErrorCode.unsupportedConstruct,
      'Delimiter "${group.open}…${group.close}" has no numeric export',
      nodeId: group.nodeId,
    );
    return null;
  }

  MathExpression? _singleGroupExpression(_GroupPrimary group) {
    final segments = _segments(group);
    if (segments == null) return null;
    if (segments.length != 1) {
      conversion.error(
        MathExportErrorCode.unsupportedConstruct,
        'Delimiter "${group.open}…${group.close}" expects one expression',
        nodeId: group.nodeId,
      );
      return null;
    }
    return conversion._parseItemExpression(
      segments.single,
      nodeId: group.nodeId,
    );
  }

  MathExpression? _parseDelimiter(DelimiterNode node, ScriptNode? script) {
    final items = conversion._readItems(node.body.children);
    final group = _GroupPrimary(
      open: node.left,
      close: node.right,
      items: items,
      nodeId: node.id,
    );
    final value = _parseGroup(group);
    if (value == null) return null;
    return _applyScript(value, script);
  }

  MathExpression? _parseFraction(FractionNode node, ScriptNode? script) {
    final derivativeVariable = _derivativeVariable(node);
    if (derivativeVariable != null) {
      final body = _startsArgument(peek)
          ? _parseBinary(0, implicitOnly: true)
          : null;
      if (body == null) {
        if (conversion.errors.isEmpty) {
          conversion.error(
            MathExportErrorCode.missingDerivativeBody,
            'A derivative prefix needs a body',
            nodeId: node.id,
          );
        }
        return null;
      }
      return _applyScript(
        DerivativeExpression(
          variable: derivativeVariable,
          body: body,
          nodeId: node.id,
        ),
        script,
      );
    }
    final numerator = conversion._parseSlot(node.numerator, node.id, 0);
    if (numerator == null) return null;
    final denominator = conversion._parseSlot(node.denominator, node.id, 1);
    if (denominator == null) return null;
    return _applyScript(
      BinaryExpression(
        MathBinaryOperator.divide,
        numerator,
        denominator,
        nodeId: node.id,
      ),
      script,
    );
  }

  /// The next item when it makes a mixed number with the whole number that
  /// stands right before it: `3\frac{1}{2}`.
  ///
  /// The fraction has to be a proper one of plain whole numbers. `3\frac{5}{2}`,
  /// `3\frac{x}{2}` and `2.5\frac{1}{2}` are products.
  _ValueItem? _mixedNumberFraction() {
    final item = peek;
    if (item is! _ValueItem) return null;
    final primary = item.primary;
    if (primary is! _NodePrimary) return null;
    final node = primary.node;
    if (node is! FractionNode) return null;
    final numerator = _wholeNumber(node.numerator);
    final denominator = _wholeNumber(node.denominator);
    if (numerator == null || denominator == null) return null;
    return 0 < numerator && numerator < denominator ? item : null;
  }

  /// The value of a slot that holds only digits, or null.
  int? _wholeNumber(MathSlot slot) {
    final digits = StringBuffer();
    for (final node in slot.children) {
      if (node is! SymbolNode) return null;
      digits.write(registry.canonicalize(node.value));
    }
    final text = digits.toString();
    if (!RegExp(r'^[0-9]+$').hasMatch(text)) return null;
    return _exactNumberValue(text)?.toInt();
  }

  /// Reads [whole] with the [fraction] after it as the host asked
  /// and reports that it has a second reading. The parser stands right before
  /// [fraction], and stays there when the two are factors.
  ///
  /// A mixed number is one number, as a run of digits is: a script on it
  /// applies to all of it, so `3\frac{1}{2}^2` is `(7/2)^2`.
  MathExpression? _parseMixedNumber(
    NumberExpression whole,
    _ValueItem fraction,
  ) {
    final node = (fraction.primary as _NodePrimary).node as FractionNode;
    final part = _parseFraction(node, null);
    if (part == null) return null;
    final sum = _applyScript(
      BinaryExpression(MathBinaryOperator.add, whole, part, nodeId: node.id),
      fraction.script,
    );
    if (sum == null) return null;
    final readsProduct =
        options.mixedNumberNotation == MathMixedNumberNotation.product;
    if (options.implicitMultiplication) {
      final factor = _applyScript(part, fraction.script);
      if (factor == null) return null;
      final product = BinaryExpression(
        MathBinaryOperator.multiply,
        whole,
        factor,
        nodeId: factor.nodeId,
      );
      conversion.ambiguity(
        MathExportAmbiguity(
          kind: MathExportAmbiguityKind.mixedNumber,
          reading: readsProduct ? product : sum,
          alternatives: <MathExpression>[if (readsProduct) sum else product],
          nodeId: node.id,
        ),
      );
    }
    if (readsProduct) return whole;
    index++;
    return sum;
  }

  String? _derivativeVariable(FractionNode node) {
    if (node.numerator.length != 1 || node.denominator.length != 2) return null;
    final numerator = node.numerator.children.single;
    final denominator = node.denominator.children;
    if (numerator is! SymbolNode || numerator.value != 'd') return null;
    final first = denominator[0];
    final second = denominator[1];
    if (first is! SymbolNode || first.value != 'd') return null;
    if (second is! SymbolNode || second.kind != SymbolKind.variable) {
      return null;
    }
    if (_isFunctionLike(second.value)) return null;
    return conversion.variableName(second.value);
  }

  bool _isFunctionLike(String value) {
    final canonical = registry.canonicalize(value);
    return canonical.startsWith(r'\') &&
        registry.lookup(canonical)?.category == MathSymbolCategory.function;
  }

  MathExpression? _parseRadical(RadicalNode node, ScriptNode? script) {
    final radicandIndex = node.index == null ? 0 : 1;
    final radicand = conversion._parseSlot(
      node.radicand,
      node.id,
      radicandIndex,
    );
    if (radicand == null) return null;
    MathExpression? indexExpression;
    if (node.index != null) {
      indexExpression = conversion._parseSlot(node.index!, node.id, 0);
      if (indexExpression == null) return null;
    }
    return _applyScript(
      RootExpression(
        index: indexExpression,
        radicand: radicand,
        nodeId: node.id,
      ),
      script,
    );
  }
}

/// The matched closer for a known opener, or null for an opener this
/// converter does not pair (those keep the unsupported-delimiter path).
String? _expectedFenceClose(String open) => switch (open) {
  '(' => ')',
  '[' => ']',
  r'\{' => r'\}',
  r'\lbrace' => r'\rbrace',
  r'\langle' => r'\rangle',
  r'\lceil' => r'\rceil',
  r'\lfloor' => r'\rfloor',
  '|' => '|',
  _ => null,
};
