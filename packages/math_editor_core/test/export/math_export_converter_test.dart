import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

// The computation-ready converter. These tests build the visual AST
// through the public codec (the test may use LaTeX; the converter must not) and
// assert the neutral tree, the positioned errors and the JSON form.

MathExportResult _export(
  String latex, {
  MathExportOptions options = const MathExportOptions(),
  MathSymbolRegistry? registry,
}) {
  final document = LatexCodec.decode(latex);
  return MathExportConverter(
    registry: registry,
    options: options,
  ).convertDocument(document);
}

MathExpression _expression(
  String latex, {
  MathExportOptions options = const MathExportOptions(),
  MathSymbolRegistry? registry,
}) {
  final result = _export(
    latex,
    options: options.copyWith(entryPoint: MathExportEntryPoint.expression),
    registry: registry,
  );
  check(result.errors).isEmpty;
  final node = result.node;
  check(node).isA<MathExpression>();
  return node as MathExpression;
}

MathStatement _statement(
  String latex, {
  MathExportOptions options = const MathExportOptions(),
  MathSymbolRegistry? registry,
}) {
  final result = _export(latex, options: options, registry: registry);
  check(result.errors).isEmpty;
  final node = result.node;
  check(node).isA<MathStatement>();
  return node as MathStatement;
}

T _as<T extends MathExportNode>(Object? node) {
  check(node).isA<T>();
  return node as T;
}

/// Types [input] through the real smart-input path, so `(` becomes a
/// `DelimiterNode` exactly as it does in a `MathField`.
EditorState _typedState(String input) {
  var state = EditorState(
    document: const MathDocument(),
    selection: MathSelection.collapsed(MathPosition(offset: 0)),
  );
  for (final character in input.split('')) {
    final smart = SmartInput.applyCharacter(state, character);
    if (!identical(smart, state)) {
      state = smart;
    } else {
      state = EditorActions.insertSymbol(state, character);
    }
  }
  return state;
}

MathExportResult _typedExport(
  String input, {
  MathExportOptions options = const MathExportOptions(),
}) {
  return MathExportConverter(
    options: options,
  ).convertDocument(_typedState(input).document);
}

/// A copy of the standard registry with selected operator binding strengths.
MathSymbolRegistry _registryWith({
  Map<String, int> precedence = const <String, int>{},
  Map<String, MathAssociativity> associativity =
      const <String, MathAssociativity>{},
}) {
  final standard = MathSymbolRegistry.standard;
  return MathSymbolRegistry(<MathSymbolDefinition>[
    for (final definition in standard.definitions)
      if (precedence.containsKey(definition.canonicalLatex) ||
          associativity.containsKey(definition.canonicalLatex))
        MathSymbolDefinition(
          canonicalLatex: definition.canonicalLatex,
          kind: definition.kind,
          category: definition.category,
          spokenKey: definition.spokenKey,
          aliases: definition.aliases,
          typedNames: definition.typedNames,
          precedence:
              precedence[definition.canonicalLatex] ?? definition.precedence,
          associativity:
              associativity[definition.canonicalLatex] ??
              definition.associativity,
        )
      else
        definition,
  ]);
}

void main() {
  group('expressions', () {
    test('coalesces numbers and multiplies adjacent values', () {
      final add = _as<BinaryExpression>(_expression('2x+1'));
      check(add.operator).equals(MathBinaryOperator.add);
      final product = _as<BinaryExpression>(add.left);
      check(product.operator).equals(MathBinaryOperator.multiply);
      check(_as<NumberExpression>(product.left).value).equals(2);
      check(_as<VariableExpression>(product.right).name).equals('x');
      check(_as<NumberExpression>(add.right).value).equals(1);
    });

    test('multiplies adjacent variables', () {
      final product = _as<BinaryExpression>(_expression('xy'));
      check(product.operator).equals(MathBinaryOperator.multiply);
      check(_as<VariableExpression>(product.left).name).equals('x');
      check(_as<VariableExpression>(product.right).name).equals('y');
    });

    test('coalesces decimals', () {
      final product = _as<BinaryExpression>(_expression('1.5x'));
      check(product.operator).equals(MathBinaryOperator.multiply);
      final number = _as<NumberExpression>(product.left);
      check(number.value).equals(1.5);
      check(number.source).equals('1.5');
    });

    test('subtracts and negates', () {
      final subtract = _as<BinaryExpression>(_expression('x-y'));
      check(subtract.operator).equals(MathBinaryOperator.subtract);
      final negate = _as<NegateExpression>(_expression('-x'));
      check(_as<VariableExpression>(negate.operand).name).equals('x');
      final doubleNegate = _as<NegateExpression>(_expression('--x'));
      check(doubleNegate.operand).isA<NegateExpression>();
    });

    test('powers are right associative and scripts hold expressions', () {
      final power = _as<BinaryExpression>(_expression('x^2'));
      check(power.operator).equals(MathBinaryOperator.power);
      check(_as<VariableExpression>(power.left).name).equals('x');
      check(_as<NumberExpression>(power.right).value).equals(2);

      final nested = _as<BinaryExpression>(_expression('x^{2y}'));
      final exponent = _as<BinaryExpression>(nested.right);
      check(exponent.operator).equals(MathBinaryOperator.multiply);
    });

    test('subscripts are explicit CAS nodes and script bases stack', () {
      final subscript = _as<SubscriptExpression>(_expression('x_i'));
      check(_as<VariableExpression>(subscript.base).name).equals('x');
      check(_as<VariableExpression>(subscript.index).name).equals('i');

      final power = _as<BinaryExpression>(_expression('x_i^2'));
      check(power.operator).equals(MathBinaryOperator.power);
      check(power.left).isA<SubscriptExpression>();
    });

    test('a function argument is the following implicit product', () {
      final sin = _as<FunctionExpression>(_expression(r'\sin x^2'));
      check(sin.function).equals(MathFunctionKind.sin);
      final power = _as<BinaryExpression>(sin.argument);
      check(power.operator).equals(MathBinaryOperator.power);

      final sinProduct = _as<FunctionExpression>(_expression(r'\sin 2x'));
      final product = _as<BinaryExpression>(sinProduct.argument);
      check(product.operator).equals(MathBinaryOperator.multiply);

      final sinSum = _as<BinaryExpression>(_expression(r'\sin x+1'));
      check(sinSum.operator).equals(MathBinaryOperator.add);
      check(sinSum.left).isA<FunctionExpression>();
    });

    test('an explicit product ends a function argument', () {
      final product = _as<BinaryExpression>(_expression(r'\sin x*y'));
      check(product.operator).equals(MathBinaryOperator.multiply);
      check(product.left).isA<FunctionExpression>();
    });

    test('a function superscript applies to the result', () {
      final power = _as<BinaryExpression>(_expression(r'\sin^2 x'));
      check(power.operator).equals(MathBinaryOperator.power);
      final sin = _as<FunctionExpression>(power.left);
      check(_as<VariableExpression>(sin.argument).name).equals('x');
      check(_as<NumberExpression>(power.right).value).equals(2);
    });

    test('parentheses group flat symbols', () {
      final product = _as<BinaryExpression>(_expression('x(x+1)'));
      check(product.operator).equals(MathBinaryOperator.multiply);
      final sum = _as<BinaryExpression>(product.right);
      check(sum.operator).equals(MathBinaryOperator.add);
    });

    test('implicit multiplication can be disabled', () {
      final result = _export(
        '2x',
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
          implicitMultiplication: false,
        ),
      );
      check(result.node).isNull;
      check(result.errors).length.equals(1);
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.implicitMultiplicationDisabled);
      check(result.errors.single.nodeId).isNotNull;
    });

    test('a declared name is a call; an undeclared one multiplies', () {
      final call = _as<HostFunctionExpression>(
        _expression(
          'f(x)',
          options: const MathExportOptions(knownFunctions: <String>{'f'}),
        ),
      );
      check(call.name).equals('f');
      check(call.arguments).length.equals(1);
      check(_as<VariableExpression>(call.arguments.single).name).equals('x');

      final product = _as<BinaryExpression>(_expression('f(x)'));
      check(product.operator).equals(MathBinaryOperator.multiply);
    });

    test('an undeclared call is an error when multiplication is off', () {
      final document = LatexCodec.decode('f(x)');
      final f = document.root.children.first;
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
          implicitMultiplication: false,
        ),
      ).convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.unknownFunction);
      check(result.errors.single.nodeId).equals(f.id);
    });

    test('a user function definition becomes a statement', () {
      final definition = _as<FunctionDefinitionStatement>(
        _statement(
          'f(x)=x^2',
          options: const MathExportOptions(userFunctionNames: <String>{'f'}),
        ),
      );
      check(definition.name).equals('f');
      check(definition.parameters).deepEquals(<String>['x']);
      final body = _as<BinaryExpression>(definition.body);
      check(body.operator).equals(MathBinaryOperator.power);
    });

    test('logarithms carry their base and ln/exp stay distinct', () {
      final log = _as<LogExpression>(_expression(r'\log_2 x'));
      check(_as<NumberExpression>(log.base).value).equals(2);
      check(_as<VariableExpression>(log.argument).name).equals('x');

      final common = _as<LogExpression>(_expression(r'\log x'));
      check(_as<NumberExpression>(common.base).value).equals(10);

      final ln = _as<FunctionExpression>(_expression(r'\ln x'));
      check(ln.function).equals(MathFunctionKind.ln);

      final exp = _as<ExponentialExpression>(_expression(r'\exp x'));
      check(_as<VariableExpression>(exp.argument).name).equals('x');
    });

    test('roots, absolute value, ceil, floor and factorial', () {
      final sqrt = _as<RootExpression>(_expression(r'\sqrt{x}'));
      check(sqrt.index).isNull;
      final root = _as<RootExpression>(_expression(r'\sqrt[3]{x}'));
      check(_as<NumberExpression>(root.index!).value).equals(3);

      final abs = _as<FunctionExpression>(_expression(r'\left|x\right|'));
      check(abs.function).equals(MathFunctionKind.abs);
      final ceil = _as<FunctionExpression>(_expression(r'\lceil x\rceil'));
      check(ceil.function).equals(MathFunctionKind.ceil);
      final floor = _as<FunctionExpression>(_expression(r'\lfloor x\rfloor'));
      check(floor.function).equals(MathFunctionKind.floor);
      final factorial = _as<FactorialExpression>(_expression('3!'));
      check(_as<NumberExpression>(factorial.operand).value).equals(3);
    });

    test('round is semantic while calculator calls stay host functions', () {
      final round = _as<FunctionExpression>(
        _expression(r'\operatorname{round}(1.5)'),
      );
      check(round.function).equals(MathFunctionKind.round);
      final json = MathExportJson.toJson(round);
      check(json as List<Object?>).deepEquals(<Object?>['Round', 1.5]);
      check(MathExportJson.fromJson(json).equalsIgnoringIds(round)).isTrue;

      for (final name in <String>['mean', 'median', 'stdev', 'nCr', 'nPr']) {
        final document = LatexCodec.decode('\\operatorname{$name}(x)');
        final result = MathExportConverter().convertDocument(document);
        check(result.node, because: name).isNull;
        check(
          result.errors.single.code,
          because: name,
        ).equals(MathExportErrorCode.unknownFunction);
        check(
          result.errors.single.nodeId,
          because: name,
        ).equals(document.root.children.first.id);

        final declared = _as<HostFunctionExpression>(
          _expression(
            '\\operatorname{$name}(x)',
            options: const MathExportOptions(
              knownFunctions: <String>{'mean', 'median', 'stdev', 'nCr', 'nPr'},
            ),
          ),
        );
        check(declared.name, because: name).equals(name);
        check(declared.arguments, because: name).length.equals(1);
      }
    });

    test('fractions divide and do not become derivatives by accident', () {
      final divide = _as<BinaryExpression>(_expression(r'\frac{1}{2}'));
      check(divide.operator).equals(MathBinaryOperator.divide);
      final product = _as<BinaryExpression>(_expression(r'\frac{1}{2}x'));
      check(product.operator).equals(MathBinaryOperator.multiply);

      final plain = _as<BinaryExpression>(_expression(r'\frac{a}{b}'));
      check(plain.operator).equals(MathBinaryOperator.divide);
    });

    test('the d/dx prefix is a derivative only with a body', () {
      final derivative = _as<DerivativeExpression>(
        _expression(r'\frac{d}{dx} x^2'),
      );
      check(derivative.variable).equals('x');
      final body = _as<BinaryExpression>(derivative.body);
      check(body.operator).equals(MathBinaryOperator.power);

      final document = LatexCodec.decode(r'\frac{d}{dx}');
      final fraction = document.root.children.single;
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.missingDerivativeBody);
      check(result.errors.single.nodeId).equals(fraction.id);
    });

    test('constants use stable names', () {
      check(_as<VariableExpression>(_expression(r'\pi')).name).equals('pi');
      check(
        _as<VariableExpression>(_expression(r'\infty')).name,
      ).equals('infinity');
      check(
        _as<VariableExpression>(_expression(r'\alpha')).name,
      ).equals('alpha');
      final degree = _as<BinaryExpression>(_expression(r'90\degree'));
      check(degree.operator).equals(MathBinaryOperator.multiply);
      check(_as<VariableExpression>(degree.right).name).equals('degree');
    });

    test('known host functions and semantic operator names', () {
      final call = _as<HostFunctionExpression>(
        _expression(
          r'\operatorname{foo}(x,y)',
          options: const MathExportOptions(knownFunctions: <String>{'foo'}),
        ),
      );
      check(call.name).equals('foo');
      check(call.arguments).length.equals(2);

      final abs = _as<FunctionExpression>(
        _expression(r'\operatorname{abs}(x)'),
      );
      check(abs.function).equals(MathFunctionKind.abs);

      final modulo = _as<BinaryExpression>(
        _expression(r'\operatorname{mod}(a,b)'),
      );
      check(modulo.operator).equals(MathBinaryOperator.modulo);
    });
  });

  group('statements', () {
    test('a bare expression wraps in an expression statement', () {
      final statement = _as<ExpressionStatement>(_statement('x+1'));
      check(statement.expression).isA<BinaryExpression>();
    });

    test('equations and inequality chains keep their relations', () {
      final equation = _as<RelationStatement>(_statement('y=x^2'));
      check(equation.operands).length.equals(2);
      check(equation.relations.single.kind).equals(MathRelationKind.equal);

      final chain = _as<RelationStatement>(_statement(r'a<b\le c'));
      check(chain.operands).length.equals(3);
      check(chain.relations).length.equals(2);
      check(chain.relations.first.kind).equals(MathRelationKind.lessThan);
      check(chain.relations.last.kind).equals(MathRelationKind.lessThanOrEqual);
      check(chain.relations.last.latex).equals(r'\le');
    });

    test('the registry canonicalizes relation spellings', () {
      final statement = _as<RelationStatement>(_statement(r'a\leq b'));
      check(statement.relations.single.latex).equals(r'\le');
    });

    test('points and lists are statements, vectors are expressions', () {
      final point = _as<PointStatement>(_statement(r'\left(1,2\right)'));
      check(point.coordinates).length.equals(2);
      final pointExpression = _expression(r'\left(1,2\right)');
      check(pointExpression).isA<PointExpression>();

      final list = _as<ListStatement>(_statement('[1,2,3]'));
      check(list.elements).length.equals(3);
      final vector = _expression('[1,2,3]');
      check(vector).isA<VectorExpression>();
    });

    test('cases becomes a piecewise statement', () {
      final piecewise = _as<PiecewiseStatement>(
        _statement(r'\begin{cases} x & x>0 \\ -x & x\le 0 \end{cases}'),
      );
      check(piecewise.branches).length.equals(2);
      final first = piecewise.branches.first;
      check(first.value).isA<VariableExpression>();
      check(first.condition).isA<RelationStatement>();
      check(
        (first.condition! as RelationStatement).relations.single.kind,
      ).equals(MathRelationKind.greaterThan);
    });
  });

  group('big operators', () {
    test('sum and product carry bounds and a body', () {
      final sum = _as<SumExpression>(_expression(r'\sum_{i=1}^{n} i^2'));
      check(sum.variable).equals('i');
      check(_as<NumberExpression>(sum.lower!).value).equals(1);
      check(_as<VariableExpression>(sum.upper!).name).equals('n');
      check(sum.body).isA<BinaryExpression>();

      final product = _as<ProductExpression>(_expression(r'\prod_{i=1}^n i'));
      check(product.variable).equals('i');
    });

    test('integrals strip the differential and keep definite bounds', () {
      final integral = _as<IntegralExpression>(_expression(r'\int_0^1 x^2 dx'));
      check(integral.variable).equals('x');
      check(_as<NumberExpression>(integral.lower!).value).equals(0);
      check(_as<NumberExpression>(integral.upper!).value).equals(1);
      final body = _as<BinaryExpression>(integral.body);
      check(body.operator).equals(MathBinaryOperator.power);
    });

    test('limits keep the variable, target and body', () {
      final limit = _as<LimitExpression>(
        _expression(r'\lim_{x \to 0} \frac{\sin x}{x}'),
      );
      check(limit.variable).equals('x');
      check(_as<NumberExpression>(limit.target).value).equals(0);
      check(limit.body).isA<BinaryExpression>();
    });
  });

  group('positioned errors', () {
    test('raw LaTeX, chemistry and matrices are unsupported', () {
      for (final latex in <String>[
        r'\text{hello}',
        r'\ce{H2O}',
        r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
      ]) {
        final document = LatexCodec.decode(latex);
        final cause = document.root.children.first;
        final result = MathExportConverter(
          options: const MathExportOptions(
            entryPoint: MathExportEntryPoint.expression,
          ),
        ).convertDocument(document);
        check(result.node).isNull;
        check(result.errors).length.equals(1);
        check(
          result.errors.single.code,
        ).equals(MathExportErrorCode.unsupportedConstruct);
        check(result.errors.single.nodeId).equals(cause.id);
      }
    });

    test('an unknown operatorname is positioned at the function', () {
      final document = LatexCodec.decode(r'\operatorname{foo}(x)');
      final function = document.root.children.first;
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.unknownFunction);
      check(result.errors.single.nodeId).equals(function.id);
    });

    test(
      'malformed numbers, scripts, delimiters and operands are positioned',
      () {
        final numberDocument = LatexCodec.decode('1.2.3');
        final secondDot = numberDocument.root.children[3];
        final numberResult = MathExportConverter(
          options: const MathExportOptions(
            entryPoint: MathExportEntryPoint.expression,
          ),
        ).convertDocument(numberDocument);
        check(
          numberResult.errors.single.code,
        ).equals(MathExportErrorCode.malformedNumber);
        check(numberResult.errors.single.nodeId).equals(secondDot.id);

        for (final latex in <String>['x^{}', 'x+', '(x+1', 'x)']) {
          final document = LatexCodec.decode(latex);
          final result = MathExportConverter(
            options: const MathExportOptions(
              entryPoint: MathExportEntryPoint.expression,
            ),
          ).convertDocument(document);
          check(result.node).isNull;
          check(result.errors).isNotEmpty;
        }
      },
    );

    test('empty required slots report the owner node and slot', () {
      final document = LatexCodec.decode(r'\frac{}{2}');
      final fraction = document.root.children.single;
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(document);
      check(result.node).isNull;
      check(result.errors.single.code).equals(MathExportErrorCode.emptySlot);
      check(result.errors.single.nodeId).equals(fraction.id);
      check(result.errors.single.slotIndex).equals(0);
    });

    test('unsupported operators are reported, not guessed', () {
      final document = LatexCodec.decode(r'a \pm b');
      final pm = document.root.children[1];
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.unsupportedOperator);
      check(result.errors.single.nodeId).equals(pm.id);
    });
  });

  group('calls and argument runs', () {
    test('typed and delimited calls both become host calls', () {
      const options = MathExportOptions(knownFunctions: <String>{'f'});
      for (final result in <MathExportResult>[
        _typedExport('f(x)', options: options),
        _export(r'f\left(x\right)', options: options),
      ]) {
        check(result.errors).isEmpty;
        final statement = _as<ExpressionStatement>(result.node);
        final call = _as<HostFunctionExpression>(statement.expression);
        check(call.name).equals('f');
        check(call.arguments).length.equals(1);
      }
    });

    test('a typed definition is not a relation', () {
      const options = MathExportOptions(userFunctionNames: <String>{'f'});
      final definition = _as<FunctionDefinitionStatement>(
        _typedExport('f(x)=x^2', options: options).node,
      );
      check(definition.name).equals('f');
      check(definition.parameters).deepEquals(<String>['x']);
      check(definition.body).isA<BinaryExpression>();
    });

    test('a delimited call splits comma arguments', () {
      final modulo = _as<BinaryExpression>(
        _as<ExpressionStatement>(
          _export(r'\operatorname{mod}\left(x,3\right)').node,
        ).expression,
      );
      check(modulo.operator).equals(MathBinaryOperator.modulo);

      final mismatch = _export(r'\sin\left(1,2\right)');
      check(mismatch.node).isNull;
      check(
        mismatch.errors.single.code,
      ).equals(MathExportErrorCode.invalidFunctionArgument);
    });

    test('a plus is not the start of a function argument', () {
      for (final latex in <String>[r'\sin + 1', r'\log + 1']) {
        final result = _export(latex);
        check(result.node, because: latex).isNull;
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExportErrorCode.missingFunctionArgument);
      }
    });

    test('a plus leaves a derivative with no body', () {
      final result = _export(r'\frac{d}{dx} + x');
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.missingDerivativeBody);
    });

    test('a script on a call group applies to the call result', () {
      for (final latex in <String>[r'\sin(x)^2', r'\sin\left(x\right)^2']) {
        final power = _as<BinaryExpression>(_expression(latex));
        check(power.operator, because: latex).equals(MathBinaryOperator.power);
        check(power.left, because: latex).isA<FunctionExpression>();
        check(
          _as<NumberExpression>(power.right).value,
          because: latex,
        ).equals(2);
      }
      final hostPower = _as<BinaryExpression>(
        _expression(
          'f(x)^2',
          options: const MathExportOptions(knownFunctions: <String>{'f'}),
        ),
      );
      check(hostPower.left).isA<HostFunctionExpression>();
    });

    test('a lone unary plus is a positioned error', () {
      final result = _export('+');
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.missingOperand);
      check(result.errors.single.nodeId).isNotNull;
    });

    test('a one-sided limit keeps its direction', () {
      final right = _as<LimitExpression>(
        _expression(r'\lim_{x \to 0^+} \frac{\sin x}{x}'),
      );
      check(right.direction).equals(MathLimitDirection.right);
      final left = _as<LimitExpression>(_expression(r'\lim_{x \to 2^-} x'));
      check(left.direction).equals(MathLimitDirection.left);
    });
  });

  group('registry-driven framing', () {
    test('operator precedence and associativity come from the registry', () {
      final custom = _registryWith(precedence: <String, int>{'+': 3, '*': 1});
      final product = _as<BinaryExpression>(
        _expression('2+3*4', registry: custom),
      );
      check(product.operator).equals(MathBinaryOperator.multiply);
      final sum = _as<BinaryExpression>(product.left);
      check(sum.operator).equals(MathBinaryOperator.add);
      check(_as<NumberExpression>(sum.left).value).equals(2);
      check(_as<NumberExpression>(sum.right).value).equals(3);
      check(_as<NumberExpression>(product.right).value).equals(4);

      final rightAssociative = _registryWith(
        associativity: <String, MathAssociativity>{
          '+': MathAssociativity.right,
        },
      );
      final chain = _as<BinaryExpression>(
        _expression('1+2+3', registry: rightAssociative),
      );
      check(_as<NumberExpression>(chain.left).value).equals(1);
      check(
        _as<BinaryExpression>(chain.right).operator,
      ).equals(MathBinaryOperator.add);
    });

    test('disabled implicit multiplication applies inside arguments', () {
      for (final latex in <String>[
        r'\sin 2x',
        r'\log 2x',
        r'\frac{d}{dx} 2x',
      ]) {
        final result = _export(
          latex,
          options: const MathExportOptions(implicitMultiplication: false),
        );
        check(result.node, because: latex).isNull;
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExportErrorCode.implicitMultiplicationDisabled);
      }
      final sine = _as<FunctionExpression>(
        _expression(
          r'\sin x',
          options: const MathExportOptions(implicitMultiplication: false),
        ),
      );
      check(sine.function).equals(MathFunctionKind.sin);
    });
  });

  group('postfix scripts and piecewise scripts', () {
    test('a script after factorial applies to the factorial value', () {
      for (final latex in <String>['3!^2', 'x!^2', '1.5!^2']) {
        final power = _as<BinaryExpression>(
          _expression(
            latex,
            options: const MathExportOptions(
              entryPoint: MathExportEntryPoint.expression,
            ),
          ),
        );
        check(power.operator, because: latex).equals(MathBinaryOperator.power);
        check(power.left, because: latex).isA<FactorialExpression>();
        check(
          _as<NumberExpression>(power.right).value,
          because: latex,
        ).equals(2);
      }
      final typed = _typedExport(
        '3!^{2}',
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      );
      check(typed.errors).isEmpty;
      final typedPower = _as<BinaryExpression>(typed.node);
      check(typedPower.left).isA<FactorialExpression>();
      check(_as<NumberExpression>(typedPower.right).value).equals(2);
    });

    test('a script on a piecewise statement is a positioned error', () {
      for (final latex in <String>[
        r'\begin{cases} x & x>0 \end{cases}^2',
        r'\begin{cases} x & x>0 \end{cases}_1',
      ]) {
        final document = LatexCodec.decode(latex);
        final script = document.root.children.whereType<ScriptNode>().single;
        final result = MathExportConverter().convertDocument(document);
        check(result.node, because: latex).isNull;
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExportErrorCode.unsupportedConstruct);
        check(result.errors.single.nodeId, because: latex).equals(script.id);
      }
    });
  });

  group('JSON statement tags', () {
    test('points and lists use the documented statement tags', () {
      final point = _statement(r'\left(1,2\right)');
      check(
        MathExportJson.toJson(point) as List<Object?>,
      ).deepEquals(<Object?>['Point', 1, 2]);
      check(
        MathExportJson.fromJson(<Object?>['Point', 1, 2]),
      ).isA<PointStatement>();

      final list = _statement('[1,2,3]');
      check(
        MathExportJson.toJson(list) as List<Object?>,
      ).deepEquals(<Object?>['List', 1, 2, 3]);
      check(
        MathExportJson.fromJson(<Object?>['List', 1, 2, 3]),
      ).isA<ListStatement>();
    });

    test('JSON accepts Unicode relation aliases', () {
      final chain = _as<RelationStatement>(
        MathExportJson.fromJson(<Object?>[
          'RelationChain',
          <Object?>['≤'],
          <Object?>[1, 2],
        ]),
      );
      check(
        chain.relations.single.kind,
      ).equals(MathRelationKind.lessThanOrEqual);
    });

    test('a point expression uses its own tag', () {
      final point = _expression(r'\left(1,2\right)');
      check(
        MathExportJson.toJson(point) as List<Object?>,
      ).deepEquals(<Object?>['PointExpression', 1, 2]);
    });

    test(
      'malformed relation chains and empty piecewise values are rejected',
      () {
        check(
          () => MathExportJson.fromJson(<Object?>[
            'RelationChain',
            <Object?>['='],
            <Object?>[1, 2, 3],
          ]),
        ).throws<FormatException>();
        check(
          () => MathExportJson.fromJson(<Object?>['Piecewise']),
        ).throws<FormatException>();
        for (final json in <Object?>[
          <Object?>['Point'],
          <Object?>['Point', 1],
          <Object?>['PointExpression', 1],
          <Object?>['List'],
        ]) {
          check(() => MathExportJson.fromJson(json)).throws<FormatException>();
        }
      },
    );
  });

  group('numeric edge cases', () {
    test('leading and trailing decimal points are valid numbers', () {
      check(_as<NumberExpression>(_expression('.5')).value).equals(0.5);
      check(_as<NumberExpression>(_expression('5.')).value).equals(5);
      final bad = _export('1.2.3');
      check(bad.errors.single.code).equals(MathExportErrorCode.malformedNumber);
    });

    test('raw LaTeX is an unsupported positioned construct', () {
      final raw = RawLatexNode(id: 'raw', latex: r'\zzz');
      final document = MathDocument(root: MathSlot(<MathNode>[raw]));
      final result = MathExportConverter().convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.unsupportedConstruct);
      check(result.errors.single.nodeId).equals(raw.id);
    });
  });

  group('JSON form', () {
    test('an expression uses MathJSON-style lists', () {
      final expression = _expression('2x+1');
      final json = MathExportJson.toJson(expression);
      check(json as List<Object?>).deepEquals(<Object?>[
        'Add',
        <Object?>['Multiply', 2, 'x'],
        1,
      ]);
      final restored = MathExportJson.fromJson(json);
      check(restored.equalsIgnoringIds(expression)).isTrue;
    });

    test('statements round-trip through JSON', () {
      for (final statement in <MathStatement>[
        _statement(r'a<b\le c'),
        _statement(r'\left(1,2\right)'),
        _statement('[1,2,3]'),
        _statement(r'\begin{cases} x & x>0 \\ -x & x\le 0 \end{cases}'),
        _statement(
          'f(x)=x^2',
          options: const MathExportOptions(userFunctionNames: <String>{'f'}),
        ),
      ]) {
        final json = MathExportJson.toJson(statement);
        final restored = MathExportJson.fromJson(json);
        check(restored.equalsIgnoringIds(statement)).isTrue;
        check(
          MathExportJson.toJson(restored) as List<Object?>,
        ).deepEquals(json as List<Object?>);
      }
    });

    test('CAS-only nodes round-trip through JSON', () {
      for (final expression in <MathExpression>[
        _expression(r'\sum_{i=1}^{n} i^2'),
        _expression(r'\int_0^1 x^2 dx'),
        _expression(r'\lim_{x \to 0} \frac{\sin x}{x}'),
        _expression(r'\frac{d}{dx} x^2'),
        _expression('x_i'),
      ]) {
        final json = MathExportJson.toJson(expression);
        final restored = MathExportJson.fromJson(json);
        check(restored.equalsIgnoringIds(expression)).isTrue;
      }
    });
  });
}
