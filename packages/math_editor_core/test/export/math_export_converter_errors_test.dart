import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

// Targeted coverage for the export converter's rejection paths.
// Each test pins the exact [MathExportErrorCode] and the AST node that caused
// the failure, so malformed input can never silently produce a wrong tree.

var _nextId = 0;

String _id(String name) => '$name-${_nextId++}';

SymbolNode _symbol(String value, SymbolKind kind) =>
    SymbolNode(id: _id(value), value: value, kind: kind);

SymbolNode _number(String value) => _symbol(value, SymbolKind.number);

SymbolNode _variable(String value) => _symbol(value, SymbolKind.variable);

MathSlot _slot(List<MathNode> children) => MathSlot(children);

MathExportResult _convert(
  MathSlot root, {
  MathExportEntryPoint entryPoint = MathExportEntryPoint.auto,
  MathExportOptions options = const MathExportOptions(),
}) {
  return MathExportConverter(
    options: options.copyWith(entryPoint: entryPoint),
  ).convertDocument(MathDocument(root: root));
}

MathExportResult _convertLatex(
  String latex, {
  MathExportEntryPoint entryPoint = MathExportEntryPoint.auto,
  MathExportOptions options = const MathExportOptions(),
}) {
  return MathExportConverter(
    options: options.copyWith(entryPoint: entryPoint),
  ).convertDocument(LatexCodec.decode(latex));
}

MathExportError _singleError(MathExportResult result) {
  check(result.errors, because: 'expected exactly one error').length.equals(1);
  return result.errors.single;
}

void main() {
  group('public entry points', () {
    test('converts a standalone slot and a standalone node', () {
      final converter = MathExportConverter();
      final slotResult = converter.convertSlot(
        _slot(<MathNode>[_variable('x')]),
      );
      check(slotResult.isSuccess).isTrue;
      check(slotResult.node).isA<ExpressionStatement>();

      final nodeResult = converter.convertNode(_number('2'));
      check(nodeResult.isSuccess).isTrue;
      final statement = nodeResult.node as ExpressionStatement;
      check((statement.expression as NumberExpression).value).equals(2);
    });
  });

  group('script placement', () {
    test('a second script on a factorial has already a base', () {
      final first = ScriptNode(
        id: _id('script'),
        superscript: _slot(<MathNode>[_number('2')]),
      );
      final second = ScriptNode(
        id: _id('script'),
        superscript: _slot(<MathNode>[_number('3')]),
      );
      final result = _convert(
        _slot(<MathNode>[
          _number('1'),
          _symbol('!', SymbolKind.punctuation),
          first,
          second,
        ]),
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.malformedScript);
      check(error.nodeId).equals(second.id);
    });

    test('a second script on a value has already a base', () {
      final first = ScriptNode(
        id: _id('script'),
        superscript: _slot(<MathNode>[_number('2')]),
      );
      final second = ScriptNode(
        id: _id('script'),
        superscript: _slot(<MathNode>[_number('3')]),
      );
      final result = _convert(
        _slot(<MathNode>[_number('1'), first, second]),
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.malformedScript);
      check(error.nodeId).equals(second.id);
    });

    test('a leading script has no base', () {
      final script = ScriptNode(
        id: _id('script'),
        superscript: _slot(<MathNode>[_number('2')]),
      );
      final result = _convert(
        _slot(<MathNode>[script]),
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.malformedScript);
      check(error.nodeId).equals(script.id);
    });
  });

  group('delimiters', () {
    test('every matched fence pair exports', () {
      const pairs = <List<String>>[
        <String>['(', ')'],
        <String>['[', ']'],
        <String>[r'\{', r'\}'],
        <String>[r'\lceil', r'\rceil'],
        <String>[r'\lfloor', r'\rfloor'],
      ];
      for (final pair in pairs) {
        final result = _convert(
          _slot(<MathNode>[
            _symbol(pair[0], SymbolKind.open),
            _number('1'),
            _symbol(pair[1], SymbolKind.close),
          ]),
          entryPoint: MathExportEntryPoint.expression,
        );
        check(result.isSuccess, because: pair.join()).isTrue;
      }
    });

    test('a vertical bar pair exports absolute value', () {
      final result = _convert(
        _slot(<MathNode>[
          _symbol('|', SymbolKind.operator),
          _variable('x'),
          _symbol('|', SymbolKind.operator),
        ]),
        entryPoint: MathExportEntryPoint.expression,
      );
      final statement = result.node as FunctionExpression;
      check(statement.function).equals(MathFunctionKind.abs);
    });

    test('a mismatched closer and an unclosed opener are positioned', () {
      final mismatched = _convert(
        _slot(<MathNode>[
          _symbol('(', SymbolKind.open),
          _number('1'),
          _symbol(']', SymbolKind.close),
        ]),
        entryPoint: MathExportEntryPoint.expression,
      );
      check(mismatched.errors).length.equals(2);
      check(
        mismatched.errors.map((error) => error.code),
      ).deepEquals(<MathExportErrorCode>[
        MathExportErrorCode.unmatchedDelimiter,
        MathExportErrorCode.unmatchedDelimiter,
      ]);

      final unclosed = _convert(
        _slot(<MathNode>[_symbol('(', SymbolKind.open), _number('1')]),
        entryPoint: MathExportEntryPoint.expression,
      );
      check(
        _singleError(unclosed).code,
      ).equals(MathExportErrorCode.unmatchedDelimiter);

      final orphan = _convert(
        _slot(<MathNode>[_number('1'), _symbol(')', SymbolKind.close)]),
        entryPoint: MathExportEntryPoint.expression,
      );
      check(
        _singleError(orphan).code,
      ).equals(MathExportErrorCode.unmatchedDelimiter);
    });
  });

  group('expression framing', () {
    test('empty and relation-only expressions are rejected', () {
      final empty = _convert(
        MathSlot.empty,
        entryPoint: MathExportEntryPoint.expression,
      );
      check(_singleError(empty).code).equals(MathExportErrorCode.emptySlot);

      final document = LatexCodec.decode('a=b');
      final relation = document.root.children
          .whereType<SymbolNode>()
          .singleWhere((node) => node.value == '=');
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(document);
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.statementInExpression);
      check(error.nodeId).equals(relation.id);
    });

    test('leftover tokens are positioned', () {
      final result = _convertLatex(
        '1,2',
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.unexpectedToken);

      final slotDocument = LatexCodec.decode(r'\frac{1,2}{3}');
      final fraction = slotDocument.root.children.single as FractionNode;
      final slotResult = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(slotDocument);
      final slotError = _singleError(slotResult);
      check(slotError.code).equals(MathExportErrorCode.unexpectedToken);
      check(slotError.slotOwnerId).equals(fraction.id);
      check(slotError.slotIndex).equals(0);

      final relationOperand = _convertLatex(
        '1,2=3',
        entryPoint: MathExportEntryPoint.statement,
      );
      check(
        _singleError(relationOperand).code,
      ).equals(MathExportErrorCode.unexpectedToken);
    });

    test('a cases block inside an expression is a positioned error', () {
      final result = _convertLatex(
        r'\begin{cases} x & x>0 \end{cases}',
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.piecewiseInExpression);
      check(error.nodeId).isNotNull;
    });

    test('an open command buffer is an incomplete command', () {
      final buffer = CommandBufferNode(id: _id('cmd'), buffer: 'al');
      final result = _convert(
        _slot(<MathNode>[buffer]),
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.incompleteCommand);
      check(error.nodeId).equals(buffer.id);
    });

    test('a scripted big operator is rejected before its bounds', () {
      final bigOp = BigOpNode(id: _id('sum'), operator: r'\sum');
      final script = ScriptNode(
        id: _id('script'),
        superscript: _slot(<MathNode>[_number('2')]),
      );
      final result = _convert(
        _slot(<MathNode>[bigOp, script]),
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.malformedScript);
      check(error.nodeId).equals(script.id);
    });

    test('a lone unary minus is a positioned error', () {
      final result = _convertLatex(
        '-',
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.missingOperand);
      check(error.nodeId).isNotNull;
    });
  });

  group('function calls and arguments', () {
    test('an empty argument group and empty segments are rejected', () {
      const options = MathExportOptions(knownFunctions: <String>{'f'});
      for (final latex in <String>['f()', 'f(,1)', 'f(1,)']) {
        final result = _convertLatex(
          latex,
          entryPoint: MathExportEntryPoint.expression,
          options: options,
        );
        final error = _singleError(result);
        check(error.code, because: latex).equals(
          latex == 'f()'
              ? MathExportErrorCode.emptySlot
              : MathExportErrorCode.missingOperand,
        );
      }
    });

    test('a semantic name called with two arguments is rejected', () {
      final name = SymbolNode(
        id: _id('sin'),
        value: 'sin',
        kind: SymbolKind.variable,
      );
      final group = DelimiterNode(
        id: _id('group'),
        left: '(',
        right: ')',
        body: _slot(<MathNode>[
          _number('1'),
          _symbol(',', SymbolKind.punctuation),
          _number('2'),
        ]),
      );
      final result = _convert(
        _slot(<MathNode>[name, group]),
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.invalidFunctionArgument);
      check(error.nodeId).equals(name.id);
    });

    test('a semantic name called with one argument becomes a function', () {
      final name = SymbolNode(
        id: _id('sin'),
        value: 'sin',
        kind: SymbolKind.variable,
      );
      final group = DelimiterNode(
        id: _id('group'),
        left: '(',
        right: ')',
        body: _slot(<MathNode>[_variable('x')]),
      );
      final result = _convert(
        _slot(<MathNode>[name, group]),
        entryPoint: MathExportEntryPoint.expression,
      );
      check(result.isSuccess).isTrue;
      final statement = result.node as FunctionExpression;
      check(statement.function).equals(MathFunctionKind.sin);
    });

    test('mod and root require their exact argument count', () {
      for (final latex in <String>[
        r'\operatorname{mod}(1)',
        r'\operatorname{root}(2)',
      ]) {
        final result = _convertLatex(
          latex,
          entryPoint: MathExportEntryPoint.expression,
        );
        check(
          _singleError(result).code,
          because: latex,
        ).equals(MathExportErrorCode.invalidFunctionArgument);
      }
    });

    test('root with two arguments exports its index', () {
      final result = _convertLatex(
        r'\operatorname{root}(2,x)',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(result.isSuccess).isTrue;
      final statement = result.node as RootExpression;
      check((statement.index! as NumberExpression).value).equals(2);
    });

    test('sqrt and factorial spelled as functions export', () {
      final sqrt = _convertLatex(
        r'\operatorname{sqrt}(x)',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(sqrt.isSuccess).isTrue;
      check((sqrt.node as RootExpression).radicand).isA<VariableExpression>();

      final factorial = _convertLatex(
        r'\operatorname{factorial}(x)',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(factorial.isSuccess).isTrue;
      check(factorial.node).isA<FactorialExpression>();
    });

    test('log carries a superscript exponent and a base', () {
      final power = _convertLatex(
        r'\log_2^3 x',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(power.isSuccess).isTrue;
      final binary = power.node as BinaryExpression;
      check(binary.operator).equals(MathBinaryOperator.power);
      check(binary.left).isA<LogExpression>();
      check((binary.right as NumberExpression).value).equals(3);
    });

    test('implicit arguments are accepted without parentheses', () {
      final result = _convertLatex(
        r'\operatorname{mod} 2',
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.invalidFunctionArgument);
      check(error.nodeId).isNotNull;

      final noArgument = _convertLatex(
        r'\operatorname{mod} + 1',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(
        _singleError(noArgument).code,
      ).equals(MathExportErrorCode.missingFunctionArgument);
    });
  });

  group('group framing', () {
    test('set literals with several elements have no numeric export', () {
      final result = _convertLatex(
        r'\{1,2\}',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(
        _singleError(result).code,
      ).equals(MathExportErrorCode.unsupportedConstruct);
    });

    test('unsupported fences and multi-expression single fences fail', () {
      final angle = _convertLatex(
        r'\langle x \rangle',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(
        _singleError(angle).code,
      ).equals(MathExportErrorCode.unsupportedConstruct);

      final ceil = _convertLatex(
        r'\lceil 1,2\rceil',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(
        _singleError(ceil).code,
      ).equals(MathExportErrorCode.unsupportedConstruct);
    });
  });

  group('statements', () {
    test('an empty document is an empty statement', () {
      final result = _convert(MathSlot.empty);
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.emptySlot);
      check(error.slotOwnerId).isNull;
    });

    test('a relation without an operand is positioned', () {
      for (final latex in <String>['=1', '1=', 'a==b']) {
        final result = _convertLatex(latex);
        check(
          _singleError(result).code,
          because: latex,
        ).equals(MathExportErrorCode.malformedRelation);
      }
    });

    test('comma lists export as list statements', () {
      final two = _convertLatex('1,2');
      check(two.isSuccess).isTrue;
      check((two.node as ListStatement).elements).length.equals(2);

      final three = _convertLatex('1,2,3');
      check(three.isSuccess).isTrue;
      check((three.node as ListStatement).elements).length.equals(3);
    });

    test('empty list elements are rejected on every side', () {
      for (final latex in <String>[',1', '1,', '1,,2']) {
        final result = _convertLatex(latex);
        check(
          _singleError(result).code,
          because: latex,
        ).equals(MathExportErrorCode.missingOperand);
      }
    });

    test('function definitions need plain variable parameters', () {
      final result = _convertLatex(
        'f(2)=x',
        options: const MathExportOptions(userFunctionNames: <String>{'f'}),
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.invalidFunctionParameters);
      check(error.nodeId).isNotNull;
    });
  });

  group('piecewise rows', () {
    test('a row with more than two cells is rejected', () {
      final result = _convertLatex(r'\begin{cases} x & y & z \end{cases}');
      check(
        _singleError(result).code,
      ).equals(MathExportErrorCode.unsupportedConstruct);
    });

    test('a text condition must be "otherwise"', () {
      final rejected = _convertLatex(
        r'\begin{cases} x & \text{maybe} \end{cases}',
      );
      check(
        _singleError(rejected).code,
      ).equals(MathExportErrorCode.unsupportedConstruct);

      final accepted = _convertLatex(
        r'\begin{cases} x & \text{otherwise} \end{cases}',
      );
      check(accepted.isSuccess).isTrue;
      final piecewise = accepted.node as PiecewiseStatement;
      check(piecewise.branches.single.condition).isNull;
    });

    test('a non-relation condition is rejected', () {
      final result = _convertLatex(r'\begin{cases} x & y \end{cases}');
      check(
        _singleError(result).code,
      ).equals(MathExportErrorCode.malformedRelation);
    });
  });

  group('big operator bounds', () {
    test('malformed sum bounds are positioned', () {
      for (final latex in <String>[
        r'\sum_{i=1=2}^{n} i',
        r'\sum_{2}^{n} i',
        r'\sum_{i+j}^{n} i',
        r'\sum i',
      ]) {
        final result = _convertLatex(
          latex,
          entryPoint: MathExportEntryPoint.expression,
        );
        check(
          _singleError(result).code,
          because: latex,
        ).equals(MathExportErrorCode.malformedBounds);
      }
    });

    test('an unsupported big operator is reported', () {
      final bigOp = BigOpNode(id: _id('bigop'), operator: r'\bigoplus');
      final result = _convert(
        _slot(<MathNode>[bigOp, _number('2')]),
        entryPoint: MathExportEntryPoint.expression,
      );
      final error = _singleError(result);
      check(error.code).equals(MathExportErrorCode.unsupportedConstruct);
      check(error.nodeId).equals(bigOp.id);
    });

    test('a sum without a body is missing a body', () {
      final result = _convertLatex(
        r'\sum_{i=1}^{n}',
        entryPoint: MathExportEntryPoint.expression,
      );
      check(_singleError(result).code).equals(MathExportErrorCode.missingBody);
    });

    test('sum term scanning accepts signs, postfix and explicit products', () {
      for (final latex in <String>[
        r'\sum_{i=1}^{n} -i',
        r'\sum_{i=1}^{n} i!',
        r'\sum_{i=1}^{n} 2*i',
      ]) {
        final result = _convertLatex(
          latex,
          entryPoint: MathExportEntryPoint.expression,
        );
        check(result.isSuccess, because: latex).isTrue;
        check(result.node, because: latex).isA<SumExpression>();
      }
    });

    test('malformed limit bounds are positioned', () {
      for (final latex in <String>[
        r'\lim x',
        r'\lim_{x} x',
        r'\lim_{x=0} x',
        r'\lim_{1\to0} x',
      ]) {
        final result = _convertLatex(
          latex,
          entryPoint: MathExportEntryPoint.expression,
        );
        check(
          _singleError(result).code,
          because: latex,
        ).equals(MathExportErrorCode.malformedBounds);
      }
    });
  });

  group('derivatives and integrals', () {
    test('a function-like differential is not a derivative variable', () {
      final numerator = _slot(<MathNode>[_variable('d')]);
      final denominator = _slot(<MathNode>[_variable('d'), _variable(r'\sin')]);
      final fraction = FractionNode(
        id: _id('frac'),
        numerator: numerator,
        denominator: denominator,
      );
      final result = _convert(
        _slot(<MathNode>[fraction, _variable('x')]),
        entryPoint: MathExportEntryPoint.expression,
      );
      // It is a fraction, and its `\sin` has no argument.
      check(
        _singleError(result).code,
      ).equals(MathExportErrorCode.missingFunctionArgument);
    });

    test('a constant differential leaves the integral variable null', () {
      final document = LatexCodec.decode(r'\int x d\pi');
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(document);
      check(result.isSuccess).isTrue;
      final integral = result.node as IntegralExpression;
      check(integral.variable).isNull;
    });
  });
}
