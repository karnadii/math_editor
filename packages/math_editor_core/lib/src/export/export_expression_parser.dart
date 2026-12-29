part of 'math_export_converter.dart';

/// Letters with a command of their own that the symbol registry doesn't list.
const Set<String> _kLetterCommands = <String>{
  r'\@imath',
  r'\@jmath',
  r'\aleph',
  r'\beth',
  r'\daleth',
  r'\digamma',
  r'\ell',
  r'\eth',
  r'\gimel',
  r'\hbar',
  r'\hslash',
  r'\imath',
  r'\jmath',
  r'\mho',
  r'\wp',
};

/// One or more letters of any script, with their marks.
final RegExp _kLetters = RegExp(r'^[\p{L}\p{M}\p{N}_]+$', unicode: true);

final class _ExpressionParser {
  _ExpressionParser(this.conversion, List<_Item> items)
    : items = List<_Item>.of(items);

  final _Conversion conversion;
  final List<_Item> items;
  int index = 0;

  MathSymbolRegistry get registry => conversion.registry;
  MathExportOptions get options => conversion.options;

  bool get isAtEnd => index >= items.length;
  _Item? get peek => isAtEnd ? null : items[index];

  _Item? _next() {
    if (isAtEnd) return null;
    return items[index++];
  }

  MathExpression? parseExpression() => _parseBinary(0);

  /// Precedence-climbing parser for explicit operators and adjacency.
  ///
  /// Operator binding strength and associativity come from
  /// [MathSymbolRegistry]; adjacency uses the registry's multiplication
  /// precedence. When [implicitOnly] is set (function and derivative
  /// arguments), only powers and adjacency are consumed; every other explicit
  /// operator ends the argument.
  MathExpression? _parseBinary(
    num minPrecedence, {
    bool implicitOnly = false,
    bool stopAtFunction = false,
  }) {
    final first = _parseUnary();
    if (first == null) return null;
    var left = first;
    while (true) {
      final item = peek;
      if (item is _OperatorItem) {
        final operator = _binaryOperator(item.value);
        if (implicitOnly && operator != MathBinaryOperator.power) break;
        final definition = registry.lookup(item.value);
        final precedence = definition?.precedence;
        if (precedence == null || operator == null) {
          conversion.error(
            MathExportErrorCode.unsupportedOperator,
            'Operator "${item.value}" has no numeric export',
            nodeId: item.nodeId,
          );
          return null;
        }
        if (precedence < minPrecedence) break;
        index++;
        final right = _parseBinary(
          (definition?.associativity ?? MathAssociativity.left) ==
                  MathAssociativity.right
              ? precedence
              : precedence + 1,
          implicitOnly: implicitOnly,
        );
        if (right == null) {
          if (conversion.errors.isEmpty) {
            conversion.error(
              MathExportErrorCode.missingOperand,
              'Operator "${item.value}" has no right operand',
              nodeId: item.nodeId,
            );
          }
          return null;
        }
        left = BinaryExpression(operator, left, right, nodeId: item.nodeId);
        continue;
      }
      if (_startsValue(item)) {
        final precedence = _implicitPrecedence;
        if (precedence < minPrecedence) break;
        if (stopAtFunction && _endsImplicitFunctionArgument(item)) break;
        if (!options.implicitMultiplication) {
          conversion.error(
            MathExportErrorCode.implicitMultiplicationDisabled,
            'Adjacent values need an explicit operator',
            nodeId: item!.nodeId,
          );
          return null;
        }
        final right = _parseBinary(
          precedence + 1,
          implicitOnly: implicitOnly,
          stopAtFunction: stopAtFunction,
        );
        if (right == null) return null;
        left = BinaryExpression(
          MathBinaryOperator.multiply,
          left,
          right,
          nodeId: right.nodeId ?? left.nodeId,
        );
        continue;
      }
      break;
    }
    return left;
  }

  bool _startsValue(_Item? item) => item is _ValueItem;

  bool _isParenItem(_Item? item) {
    if (item is! _ValueItem) return false;
    final primary = item.primary;
    if (primary is _GroupPrimary) {
      return primary.open == '(' && primary.close == ')';
    }
    final node = (primary as _NodePrimary).node;
    return node is DelimiterNode && node.left == '(' && node.right == ')';
  }

  /// Whether [item] terminates an unparenthesised function argument's implicit
  /// product. `\sin x\cos x` and `\sin x(x+1)` multiply `\sin(x)` by what
  /// follows rather than swallowing the next function or parenthesised factor.
  bool _endsImplicitFunctionArgument(_Item? item) {
    if (item is! _ValueItem) return false;
    final primary = item.primary;
    if (primary is _GroupPrimary) {
      return primary.open == '(' && primary.close == ')';
    }
    final node = (primary as _NodePrimary).node;
    if (node is FunctionNode || node is BigOpNode) return true;
    if (node is DelimiterNode && node.left == '(' && node.right == ')') {
      return true;
    }
    if (node is SymbolNode &&
        _isHostCallable(node.value) &&
        index + 1 < items.length &&
        _isParenItem(items[index + 1])) {
      return true;
    }
    return false;
  }

  /// Whether [item] can begin the argument of a function that has no
  /// parentheses: a value, or the minus of `\sin -x`. Nothing stands before
  /// that minus to subtract from, so it can only be a sign.
  bool _startsArgument(_Item? item) =>
      _startsValue(item) || (item is _OperatorItem && item.value == '-');

  MathExpression? _parseUnary() {
    final item = peek;
    if (item is _OperatorItem && item.value == '-') {
      index++;
      final operand = _parseBinary(_powerPrecedence);
      if (operand == null) {
        if (conversion.errors.isEmpty) {
          conversion.error(
            MathExportErrorCode.missingOperand,
            'Unary minus has no operand',
            nodeId: item.nodeId,
          );
        }
        return null;
      }
      return NegateExpression(operand, nodeId: item.nodeId);
    }
    if (item is _OperatorItem && item.value == '+') {
      index++;
      final operand = _parseBinary(_powerPrecedence);
      if (operand == null) {
        if (conversion.errors.isEmpty) {
          conversion.error(
            MathExportErrorCode.missingOperand,
            'Unary plus has no operand',
            nodeId: item.nodeId,
          );
        }
        return null;
      }
      return operand;
    }
    return _parsePostfix();
  }

  MathExpression? _parsePostfix() {
    final first = _parsePrimary();
    if (first == null) return null;
    var value = first;
    while (peek is _PostfixItem) {
      final item = _next() as _PostfixItem;
      // Two adjacent, unscripted `!` items are the double factorial
      // (`3!!` = 3), not `(3!)!`. The grouped form never reaches this
      // branch as a pair: its inner `!` is consumed while parsing the
      // group, so the outer `!` stays a plain factorial. A script on the
      // first `!` breaks adjacency, so `x!^2!` applies the last `!` to
      // `x!^2` instead of forming a double factorial of `x`.
      MathExpression applied;
      _PostfixItem? second;
      if (item.script == null && peek is _PostfixItem) {
        second = _next() as _PostfixItem;
        if (second.script == null && peek is _PostfixItem) {
          conversion.error(
            MathExportErrorCode.unsupportedConstruct,
            'Triple factorial "!!!" is ambiguous: group it explicitly, '
            'for example "(x!)!!" or "(x!!)!"',
            nodeId: peek!.nodeId,
          );
          return null;
        }
        applied = DoubleFactorialExpression(value, nodeId: second.nodeId);
      } else {
        applied = FactorialExpression(value, nodeId: item.nodeId);
      }
      final script = second?.script ?? item.script;
      if (script != null) {
        final scripted = _applyScript(applied, script);
        if (scripted == null) return null;
        applied = scripted;
      }
      value = applied;
    }
    return value;
  }

  /// The registry's binding strength for explicit [value], or null when the
  /// parser has no neutral operation for it.
  MathBinaryOperator? _binaryOperator(String value) => switch (value) {
    '+' => MathBinaryOperator.add,
    '-' => MathBinaryOperator.subtract,
    '*' || r'\times' || r'\cdot' => MathBinaryOperator.multiply,
    '/' || r'\div' => MathBinaryOperator.divide,
    '^' => MathBinaryOperator.power,
    _ => null,
  };

  /// The registry's power precedence, used as the unary-operand floor so
  /// `-x^2` still negates the power rather than the base.
  num get _powerPrecedence => registry.lookup('^')?.precedence ?? 3;

  /// Adjacent values multiply with the registry's multiplication precedence.
  num get _implicitPrecedence =>
      registry.lookup('*')?.precedence ??
      registry.lookup(r'\cdot')?.precedence ??
      2;
  MathExpression? _parsePrimary() {
    final item = _next();
    if (item == null) return null;
    if (item is _ValueItem) {
      final primary = item.primary;
      if (primary is _GroupPrimary) {
        final group = _parseGroup(primary);
        if (group == null) return null;
        return _applyScript(group, item.script);
      }
      final node = (primary as _NodePrimary).node;
      switch (node) {
        case SymbolNode():
          return _parseSymbol(node, item.script);
        case FunctionNode():
          return _parseFunction(node, item.script);
        case FractionNode():
          return _parseFraction(node, item.script);
        case RadicalNode():
          return _parseRadical(node, item.script);
        case DelimiterNode():
          return _parseDelimiter(node, item.script);
        case BigOpNode():
          if (item.script != null) {
            conversion.error(
              MathExportErrorCode.malformedScript,
              'A big operator cannot take a script here',
              nodeId: item.script!.id,
            );
            return null;
          }
          return _parseBigOp(node);
        case MatrixNode():
          if (node.environment == 'cases') {
            conversion.error(
              MathExportErrorCode.piecewiseInExpression,
              'A piecewise function is a statement',
              nodeId: node.id,
            );
          } else {
            conversion.error(
              MathExportErrorCode.unsupportedConstruct,
              'Matrix "${node.environment}" has no numeric export',
              nodeId: node.id,
            );
          }
          return null;
        case TextNode():
          conversion.error(
            MathExportErrorCode.unsupportedConstruct,
            'Text has no numeric export',
            nodeId: node.id,
          );
          return null;
        case RawLatexNode():
          conversion.error(
            MathExportErrorCode.unsupportedConstruct,
            'Raw LaTeX has no structured export',
            nodeId: node.id,
          );
          return null;
        case ChemistryNode():
          conversion.error(
            MathExportErrorCode.unsupportedConstruct,
            'Chemistry has no numeric export',
            nodeId: node.id,
          );
          return null;
        case CommandBufferNode():
          conversion.error(
            MathExportErrorCode.incompleteCommand,
            'An open command buffer cannot be exported',
            nodeId: node.id,
          );
          return null;
        default:
          conversion.error(
            MathExportErrorCode.unsupportedConstruct,
            'Unsupported node ${node.runtimeType}',
            nodeId: node.id,
          );
          return null;
      }
    }
    conversion.error(
      MathExportErrorCode.unexpectedToken,
      'Unexpected "${item.label}"',
      nodeId: item.nodeId,
    );
    return null;
  }

  MathExpression? _parseSymbol(SymbolNode node, ScriptNode? script) {
    final value = registry.canonicalize(node.value);
    if (value == '.' ||
        node.kind == SymbolKind.number ||
        isNumericSymbolText(value)) {
      return _parseNumberRun(node);
    }
    if (value == '|') {
      conversion.error(
        MathExportErrorCode.unmatchedDelimiter,
        'A lone "|" has no partner',
        nodeId: node.id,
      );
      return null;
    }
    if (value == '^' || value == '_') {
      conversion.error(
        MathExportErrorCode.malformedScript,
        'A script needs a base',
        nodeId: node.id,
      );
      return null;
    }
    if (_Conversion._isBinaryOperator(value)) {
      conversion.error(
        MathExportErrorCode.unexpectedToken,
        'Unexpected operator "$value"',
        nodeId: node.id,
      );
      return null;
    }
    if (node.kind == SymbolKind.relation ||
        registry.lookup(value)?.category == MathSymbolCategory.relation) {
      conversion.error(
        MathExportErrorCode.statementInExpression,
        'A relation needs statement entry',
        nodeId: node.id,
      );
      return null;
    }
    if (node.kind == SymbolKind.operator ||
        registry.lookup(value)?.category == MathSymbolCategory.operator) {
      conversion.error(
        MathExportErrorCode.unsupportedOperator,
        'Operator "$value" has no numeric export',
        nodeId: node.id,
      );
      return null;
    }
    // A declared or built-in plain name followed by a parenthesized group is a
    // call. The visual AST normally uses FunctionNode for built-ins; this path
    // covers host-created symbols and host-declared names.
    if (_peekIsParenGroup()) {
      if (_isCallable(value)) {
        return _parseCall(value, node.id, script);
      }
      if (!options.implicitMultiplication) {
        conversion.error(
          MathExportErrorCode.unknownFunction,
          'Name "$value" is not a declared function',
          nodeId: node.id,
        );
        return null;
      }
    }
    if (registry.lookup(value)?.category == MathSymbolCategory.function) {
      conversion.error(
        MathExportErrorCode.missingFunctionArgument,
        'A function has no argument',
        nodeId: node.id,
      );
      return null;
    }
    if (!_namesValue(value)) {
      conversion.error(
        MathExportErrorCode.unsupportedConstruct,
        value == r'\prime'
            ? 'A prime has no numeric export'
            : 'Symbol "$value" has no value',
        nodeId: node.id,
      );
      return null;
    }
    return _applyScript(
      VariableExpression(conversion.variableName(value), nodeId: node.id),
      script,
    );
  }

  /// Whether [value] can stand for a number: a letter of any script, a letter
  /// command such as `\alpha` or `\hbar`, or a variable or constant that the
  /// host registered.
  ///
  /// The rest (`%`, `\prime`, `\ldots`, `\forall`) would only become a variable
  /// that nobody can bind. As an error it stays free for a real meaning later.
  bool _namesValue(String value) {
    final category = registry.lookup(value)?.category;
    if (category != null) {
      return category == MathSymbolCategory.variable ||
          category == MathSymbolCategory.constant;
    }
    if (value.startsWith(r'\')) return _kLetterCommands.contains(value);
    return _kLetters.hasMatch(value);
  }

  MathExpression? _parseNumberRun(SymbolNode first) {
    final start = index - 1;
    var end = start;
    while (end < items.length) {
      final item = items[end];
      if (item is! _ValueItem ||
          item.primary is! _NodePrimary ||
          (item.primary as _NodePrimary).node is! SymbolNode) {
        break;
      }
      final symbol = (item.primary as _NodePrimary).node as SymbolNode;
      final value = registry.canonicalize(symbol.value);
      if (value != '.' &&
          symbol.kind != SymbolKind.number &&
          !isNumericSymbolText(value)) {
        break;
      }
      end++;
      if (item.script != null) break;
    }
    final run = items.sublist(start, end);
    final source = StringBuffer();
    String? badDotId;
    var seenDot = false;
    for (final item in run) {
      final value =
          ((item as _ValueItem).primary as _NodePrimary).node is SymbolNode
          ? ((item.primary as _NodePrimary).node as SymbolNode).value
          : '';
      if (value == '.') {
        if (seenDot) badDotId ??= item.nodeId;
        seenDot = true;
      }
      source.write(value);
    }
    final text = source.toString();
    if (badDotId != null ||
        !RegExp(r'^(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$').hasMatch(text)) {
      final bad = run.firstWhere(
        (item) =>
            ((item as _ValueItem).primary as _NodePrimary).node is SymbolNode &&
            (((item).primary as _NodePrimary).node as SymbolNode).value == '.',
        orElse: () => run.first,
      );
      conversion.error(
        MathExportErrorCode.malformedNumber,
        'Malformed number "$text"',
        nodeId: badDotId ?? bad.nodeId,
      );
      return null;
    }
    final value = _exactNumberValue(text);
    if (value == null) {
      conversion.error(
        MathExportErrorCode.malformedNumber,
        'Number "$text" is not finite or cannot be represented exactly',
        nodeId: run.first.nodeId,
      );
      return null;
    }
    index = end;
    final last = run.last as _ValueItem;
    final number = NumberExpression(
      value,
      source: text,
      nodeId: run.first.nodeId,
    );
    if (last.script == null && !text.contains('.')) {
      final fraction = _mixedNumberFraction();
      if (fraction != null) return _parseMixedNumber(number, fraction);
    }
    return _applyScript(number, last.script);
  }

  /// The value of a validated number run, or null when it has no finite,
  /// exact representation on this platform.
  ///
  /// An integer must round-trip through `int` digit for digit: `int.tryParse`
  /// overflows on the VM past the signed 64-bit range, and rounds on the web
  /// where integers are double-backed, so both paths are caught by comparing
  /// the parsed value's digits with the source (leading zeros aside). A
  /// dotted literal becomes a `double`, whose integer part must stay within
  /// the safe-integer range (2^53 - 1) that every platform represents
  /// exactly; a nonzero literal that underflows to zero is also rejected.
  num? _exactNumberValue(String text) {
    if (!text.contains('.')) {
      final value = int.tryParse(text);
      if (value == null) return null;
      return value.toString() == _stripLeadingZeros(text) ? value : null;
    }
    final dot = text.indexOf('.');
    final integerDigits = _stripLeadingZeros(text.substring(0, dot));
    if (!_isSafeIntegerDigits(integerDigits.isEmpty ? '0' : integerDigits)) {
      return null;
    }
    final value = double.parse(text);
    if (!value.isFinite) return null;
    if (value == 0 && _hasNonzeroDigit(text)) return null;
    return value;
  }

  static String _stripLeadingZeros(String digits) {
    var first = 0;
    while (first < digits.length - 1 && digits.codeUnitAt(first) == 0x30) {
      first++;
    }
    return first == 0 ? digits : digits.substring(first);
  }

  /// Whether [digits] (no leading zeros) is at most 2^53 - 1, the largest
  /// integer every Dart platform represents exactly as a `double`.
  static bool _isSafeIntegerDigits(String digits) {
    const maxSafeInteger = '9007199254740991';
    if (digits.length != maxSafeInteger.length) {
      return digits.length < maxSafeInteger.length;
    }
    return digits.compareTo(maxSafeInteger) <= 0;
  }

  static bool _hasNonzeroDigit(String text) {
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit > 0x30 && unit <= 0x39) return true;
    }
    return false;
  }

  /// The node id when [superscript] is exactly one degree circle
  /// (`^{\circ}`, `^°`), else null.
  String? _loneDegreeCircleId(MathSlot superscript) {
    if (superscript.children.length != 1) return null;
    final node = superscript.children.single;
    if (node is! SymbolNode) return null;
    final canonical = registry.canonicalize(node.value);
    if (canonical == r'\circ' || canonical == r'\degree' || canonical == '∘') {
      return node.id;
    }
    return null;
  }

  MathExpression? _applyScripts(
    MathExpression base,
    ScriptNode? inner,
    ScriptNode? outer,
  ) {
    final once = _applyScript(base, inner);
    return once == null ? null : _applyScript(once, outer);
  }

  MathExpression? _applyScript(MathExpression base, ScriptNode? script) {
    if (script == null) return base;
    if (script.superscript == null && script.subscript == null) {
      conversion.error(
        MathExportErrorCode.malformedScript,
        'A script has no content',
        nodeId: script.id,
      );
      return null;
    }
    // The degree key inserts `^{\circ}`. A lone superscript circle is the
    // degree conversion (`90^{\circ}` = `90\degree`), not a power: emit the
    // same implicit multiplication the infix `\degree` form produces, so
    // `90^{\circ} + 1` and `\sin(90^{\circ})` keep their composition.
    final degreeNodeId = script.superscript == null
        ? null
        : _loneDegreeCircleId(script.superscript!);
    if (degreeNodeId != null) {
      var degreeBase = base;
      if (script.subscript != null) {
        final subscript = conversion._parseSlot(
          script.subscript!,
          script.id,
          1,
        );
        if (subscript == null) return null;
        degreeBase = SubscriptExpression(base, subscript, nodeId: script.id);
      }
      return BinaryExpression(
        MathBinaryOperator.multiply,
        degreeBase,
        VariableExpression('degree', nodeId: degreeNodeId),
        nodeId: script.id,
      );
    }
    MathExpression? superscript;
    if (script.superscript != null) {
      superscript = conversion._parseSlot(script.superscript!, script.id, 0);
      if (superscript == null) return null;
    }
    MathExpression? subscript;
    if (script.subscript != null) {
      subscript = conversion._parseSlot(
        script.subscript!,
        script.id,
        script.superscript == null ? 0 : 1,
      );
      if (subscript == null) return null;
    }
    if (subscript != null) {
      final indexed = SubscriptExpression(base, subscript, nodeId: script.id);
      if (superscript == null) return indexed;
      return BinaryExpression(
        MathBinaryOperator.power,
        indexed,
        superscript,
        nodeId: script.id,
      );
    }
    return BinaryExpression(
      MathBinaryOperator.power,
      base,
      superscript!,
      nodeId: script.id,
    );
  }
}
