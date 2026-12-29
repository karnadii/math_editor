part of 'math_export_converter.dart';

extension _ExpressionCalls on _ExpressionParser {
  bool _isCallable(String value) {
    if (value.startsWith(r'\')) return false;
    if (_semanticFunction(value) != null) return true;
    if (registry.builtInFunctionNames.contains(value)) return true;
    return options.knownFunctions.contains(value) ||
        options.userFunctionNames.contains(value);
  }

  bool _peekIsParenGroup() {
    final item = peek;
    return item is _ValueItem && _groupFromValue(item) != null;
  }

  /// A flat `( … )` group or a typed/pasted `DelimiterNode` as a call group.
  _GroupPrimary? _groupFromValue(_ValueItem item) {
    final primary = item.primary;
    if (primary is _GroupPrimary &&
        primary.open == '(' &&
        primary.close == ')') {
      return primary;
    }
    if (primary is _NodePrimary) {
      final node = primary.node;
      // Both fences must agree: `\sin\left(0\right]` is not a call group.
      // Returning null routes the delimiter through `_parseGroup`, which
      // reports the mismatched fences at the delimiter node.
      if (node is DelimiterNode && node.left == '(' && node.right == ')') {
        return _GroupPrimary(
          open: node.left,
          close: node.right,
          items: conversion._readItems(node.body.children),
          nodeId: node.id,
        );
      }
    }
    return null;
  }

  _ParenArgument? _takeParenArgument() {
    final item = peek;
    if (item is! _ValueItem) return null;
    final group = _groupFromValue(item);
    if (group == null) return null;
    index++;
    return _ParenArgument(group, item.script);
  }

  /// Parses `name(…)`, where [script] sits on the name (`f^2(x)`).
  MathExpression? _parseCall(String name, String nodeId, ScriptNode? script) {
    final paren = _takeParenArgument();
    if (paren == null) return null;
    final group = paren.group;
    final segments = _segments(group);
    if (segments == null) return null;
    final arguments = <MathExpression>[];
    for (final segment in segments) {
      final argument = conversion._parseItemExpression(
        segment,
        nodeId: group.nodeId,
      );
      if (argument == null) return null;
      arguments.add(argument);
    }
    if (arguments.isEmpty) {
      conversion.error(
        MathExportErrorCode.missingFunctionArgument,
        'Function "$name" has no argument',
        nodeId: nodeId,
      );
      return null;
    }
    final semantic = _semanticFunction(name);
    if (semantic != null) {
      if (arguments.length != 1) {
        conversion.error(
          MathExportErrorCode.invalidFunctionArgument,
          'Function "$name" takes one argument',
          nodeId: nodeId,
        );
        return null;
      }
      final function = FunctionExpression(
        semantic,
        arguments.single,
        nodeId: nodeId,
      );
      if (_inverseNotation(function, script)) {
        final reading = _readInverseNotation(function, script!);
        return reading == null ? null : _applyScript(reading, paren.script);
      }
      return _applyScripts(function, paren.script, script);
    }
    return _applyScripts(
      HostFunctionExpression(name, arguments, nodeId: nodeId),
      paren.script,
      script,
    );
  }

  /// Whether [script] is exactly the superscript −1 on a [function] that has
  /// an inverse: `\sin^{-1}x`. `\sin(x)^{-1}` and `\sin^{-2}x` are powers.
  bool _inverseNotation(FunctionExpression function, ScriptNode? script) {
    if (script == null || script.subscript != null) return false;
    if (inverseFunction(function.function) == null) return false;
    final exponent = script.superscript?.children;
    if (exponent == null || exponent.length != 2) return false;
    final [sign, digit] = exponent;
    return sign is SymbolNode &&
        registry.canonicalize(sign.value) == '-' &&
        digit is SymbolNode &&
        digit.value == '1';
  }

  /// Reads `\sin^{-1}x` as the host asked and reports that it has a
  /// second reading. Call it only when [_inverseNotation] holds.
  MathExpression? _readInverseNotation(
    FunctionExpression function,
    ScriptNode script,
  ) {
    final reciprocal = _applyScript(function, script);
    if (reciprocal == null) return null;
    final inverse = FunctionExpression(
      inverseFunction(function.function)!,
      function.argument,
      nodeId: function.nodeId,
    );
    final readsReciprocal =
        options.inverseNotation == MathInverseNotation.reciprocal;
    final reading = readsReciprocal ? reciprocal : inverse;
    conversion.ambiguity(
      MathExportAmbiguity(
        kind: MathExportAmbiguityKind.inverseNotation,
        reading: reading,
        alternatives: <MathExpression>[
          if (readsReciprocal) inverse else reciprocal,
        ],
        nodeId: script.id,
      ),
    );
    return reading;
  }

  /// Splits a parenthesized group into comma-separated segments.
  List<List<_Item>>? _segments(_GroupPrimary group) {
    if (group.items.isEmpty) {
      conversion.error(
        MathExportErrorCode.emptySlot,
        'A parenthesized group is empty',
        nodeId: group.nodeId,
      );
      return null;
    }
    final segments = <List<_Item>>[];
    var start = 0;
    for (var i = 0; i < group.items.length; i++) {
      if (group.items[i] is _CommaItem) {
        if (i == start) {
          conversion.error(
            MathExportErrorCode.missingOperand,
            'A function argument is empty',
            nodeId: group.items[i].nodeId,
          );
          return null;
        }
        segments.add(group.items.sublist(start, i));
        start = i + 1;
      }
    }
    if (start == group.items.length) {
      conversion.error(
        MathExportErrorCode.missingOperand,
        'A function argument is empty',
        nodeId: group.items.last.nodeId,
      );
      return null;
    }
    segments.add(group.items.sublist(start));
    return segments;
  }

  MathExpression? _parseFunction(FunctionNode node, ScriptNode? script) {
    final name = node.name;
    if (name == 'log') {
      MathExpression? base;
      if (script != null && script.subscript != null) {
        base = conversion._parseSlot(
          script.subscript!,
          script.id,
          script.superscript == null ? 0 : 1,
        );
        if (base == null) return null;
      }
      if (script != null &&
          script.subscript == null &&
          script.superscript == null) {
        conversion.error(
          MathExportErrorCode.malformedScript,
          'A log script is empty',
          nodeId: script.id,
        );
        return null;
      }
      final argument = _parseUnaryArgument(node.id);
      if (argument == null) return null;
      MathExpression result = LogExpression(
        base: base ?? const NumberExpression(10, source: '10'),
        argument: argument.expression,
        nodeId: node.id,
      );
      if (script != null && script.superscript != null) {
        final degreeNodeId = _loneDegreeCircleId(script.superscript!);
        if (degreeNodeId != null) {
          result = BinaryExpression(
            MathBinaryOperator.multiply,
            result,
            VariableExpression('degree', nodeId: degreeNodeId),
            nodeId: script.id,
          );
        } else {
          final exponent = conversion._parseSlot(
            script.superscript!,
            script.id,
            0,
          );
          if (exponent == null) return null;
          result = BinaryExpression(
            MathBinaryOperator.power,
            result,
            exponent,
            nodeId: script.id,
          );
        }
      }
      return _applyScript(result, argument.script);
    }
    if (name == 'exp') {
      final argument = _parseUnaryArgument(node.id);
      if (argument == null) return null;
      return _applyScripts(
        ExponentialExpression(argument.expression, nodeId: node.id),
        script,
        argument.script,
      );
    }
    if (name == 'ln') {
      final argument = _parseUnaryArgument(node.id);
      if (argument == null) return null;
      return _applyScripts(
        FunctionExpression(
          MathFunctionKind.ln,
          argument.expression,
          nodeId: node.id,
        ),
        script,
        argument.script,
      );
    }
    if (name == 'mod') {
      final call = _parseCallArguments(name, node.id);
      if (call == null) return null;
      if (call.expressions.length != 2) {
        conversion.error(
          MathExportErrorCode.invalidFunctionArgument,
          'Function "mod" takes two arguments',
          nodeId: node.id,
        );
        return null;
      }
      return _applyScripts(
        BinaryExpression(
          MathBinaryOperator.modulo,
          call.expressions[0],
          call.expressions[1],
          nodeId: node.id,
        ),
        script,
        call.script,
      );
    }
    if (name == 'root') {
      final arguments = _parseCallArguments(name, node.id);
      if (arguments == null) return null;
      if (arguments.expressions.length != 2) {
        conversion.error(
          MathExportErrorCode.invalidFunctionArgument,
          'Function "root" takes two arguments',
          nodeId: node.id,
        );
        return null;
      }
      return _applyScripts(
        RootExpression(
          index: arguments.expressions[0],
          radicand: arguments.expressions[1],
          nodeId: node.id,
        ),
        script,
        arguments.script,
      );
    }
    if (name == 'sqrt') {
      final argument = _parseUnaryArgument(node.id);
      if (argument == null) return null;
      return _applyScripts(
        RootExpression(radicand: argument.expression, nodeId: node.id),
        script,
        argument.script,
      );
    }
    if (name == 'factorial') {
      final argument = _parseUnaryArgument(node.id);
      if (argument == null) return null;
      return _applyScripts(
        FactorialExpression(argument.expression, nodeId: node.id),
        script,
        argument.script,
      );
    }
    final semantic = _semanticFunction(name);
    if (semantic != null) {
      final argument = _parseUnaryArgument(node.id);
      if (argument == null) return null;
      final function = FunctionExpression(
        semantic,
        argument.expression,
        nodeId: node.id,
      );
      if (_inverseNotation(function, script)) {
        final reading = _readInverseNotation(function, script!);
        return reading == null ? null : _applyScript(reading, argument.script);
      }
      return _applyScripts(function, script, argument.script);
    }
    if (_isHostCallable(name)) {
      final arguments = _parseCallArguments(name, node.id);
      if (arguments == null) return null;
      return _applyScripts(
        HostFunctionExpression(name, arguments.expressions, nodeId: node.id),
        script,
        arguments.script,
      );
    }
    conversion.error(
      MathExportErrorCode.unknownFunction,
      'Function "$name" is not declared',
      nodeId: node.id,
    );
    return null;
  }

  bool _isHostCallable(String name) =>
      options.knownFunctions.contains(name) ||
      options.userFunctionNames.contains(name);

  _Argument? _parseUnaryArgument(String functionNodeId) {
    final paren = _takeParenArgument();
    if (paren != null) {
      final segments = _segments(paren.group);
      if (segments == null) return null;
      if (segments.length != 1) {
        conversion.error(
          MathExportErrorCode.invalidFunctionArgument,
          'A unary function takes one argument',
          nodeId: paren.group.nodeId,
        );
        return null;
      }
      final expression = conversion._parseItemExpression(
        segments.single,
        nodeId: paren.group.nodeId,
      );
      if (expression == null) return null;
      return _Argument(expression, script: paren.script);
    }
    // A function consumes an implicit product, never an explicit
    // `+`, `-`, `*`, `/` or relation. A leading minus belongs to the argument
    // (Amendment 2). A leading plus does not: `sin + 1` is unfinished.
    if (!_startsArgument(peek)) {
      conversion.error(
        MathExportErrorCode.missingFunctionArgument,
        'A function has no argument',
        nodeId: functionNodeId,
      );
      return null;
    }
    final argument = _parseBinary(0, implicitOnly: true, stopAtFunction: true);
    if (argument == null) {
      if (conversion.errors.isEmpty) {
        conversion.error(
          MathExportErrorCode.missingFunctionArgument,
          'A function has no argument',
          nodeId: functionNodeId,
        );
      }
      return null;
    }
    return _Argument(argument);
  }

  _Arguments? _parseCallArguments(String name, String nodeId) {
    final paren = _takeParenArgument();
    if (paren != null) {
      final segments = _segments(paren.group);
      if (segments == null) return null;
      final arguments = <MathExpression>[];
      for (final segment in segments) {
        final argument = conversion._parseItemExpression(
          segment,
          nodeId: paren.group.nodeId,
        );
        if (argument == null) return null;
        arguments.add(argument);
      }
      return _Arguments(arguments, script: paren.script);
    }
    if (!_startsArgument(peek)) {
      conversion.error(
        MathExportErrorCode.missingFunctionArgument,
        'Function "$name" has no argument',
        nodeId: nodeId,
      );
      return null;
    }
    final argument = _parseBinary(0, implicitOnly: true, stopAtFunction: true);
    if (argument == null) {
      if (conversion.errors.isEmpty) {
        conversion.error(
          MathExportErrorCode.missingFunctionArgument,
          'Function "$name" has no argument',
          nodeId: nodeId,
        );
      }
      return null;
    }
    return _Arguments(<MathExpression>[argument]);
  }
}

MathFunctionKind? _semanticFunction(String name) => semanticFunctions[name];
