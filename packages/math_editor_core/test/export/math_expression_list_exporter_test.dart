import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

// Functions declared in any expression row resolve in every row,
// including rows above the definition, without turning ordinary implicit
// multiplication (`x(x+1)`, `2(x+1)`) into calls.

MathDocument _doc(String latex) => LatexCodec.decode(latex);

/// Types [input] through the real smart-input path, so `(` becomes a
/// `DelimiterNode` exactly as it does in a `MathField` (mirrors the helper
/// in `math_export_converter_test.dart`).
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

T _as<T extends MathExportNode>(Object? node) {
  check(node).isA<T>();
  return node as T;
}

MathExpression _rowExpression(MathExpressionListExportResult result, int row) {
  final statement = _as<ExpressionStatement>(result.rows[row].node);
  return statement.expression;
}

void main() {
  group('cross-row declared functions', () {
    test('a definition resolves calls in later rows', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x)=x^2'), _doc('f(2)+1')],
      );

      check(result.isSuccess).isTrue;
      check(result.declaredFunctionNames).deepEquals(<String>{'f'});
      check(result.declarations.single.parameters).deepEquals(<String>['x']);
      check(result.declarations.single.rowIndex).equals(0);

      final definition = _as<FunctionDefinitionStatement>(result.rows[0].node);
      check(definition.name).equals('f');
      check(definition.parameters).deepEquals(<String>['x']);

      final sum = _as<BinaryExpression>(_rowExpression(result, 1));
      check(sum.operator).equals(MathBinaryOperator.add);
      final call = _as<HostFunctionExpression>(sum.left);
      check(call.name).equals('f');
      check(call.arguments).length.equals(1);
      check(_as<NumberExpression>(call.arguments.single).value).equals(2);
    });

    test('forward references resolve calls above the definition', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(2)'), _doc('g(x)=f(x)+1'), _doc('f(x)=x^2')],
      );

      check(result.isSuccess).isTrue;
      check(
        result.declarations.map((d) => d.name),
      ).deepEquals(<String>['g', 'f']);
      check(result.declarations.map((d) => d.rowIndex)).deepEquals(<int>[1, 2]);

      final forwardCall = _as<HostFunctionExpression>(
        _rowExpression(result, 0),
      );
      check(forwardCall.name).equals('f');

      final definition = _as<FunctionDefinitionStatement>(result.rows[1].node);
      final body = _as<BinaryExpression>(definition.body);
      check(_as<HostFunctionExpression>(body.left).name).equals('f');
    });

    test('removing the definition row makes the call a product again', () {
      final call = _doc('f(2)');
      final withDefinition = MathExpressionListExporter().exportDocuments(
        <MathDocument>[call, _doc('f(x)=x^2')],
      );
      check(_rowExpression(withDefinition, 0)).isA<HostFunctionExpression>();

      // Re-exporting without the defining row is the edit/removal path:
      // the exporter is stateless, so nothing is remembered.
      final withoutDefinition = MathExpressionListExporter().exportDocuments(
        <MathDocument>[call],
      );
      check(withoutDefinition.declarations).isEmpty;
      check(withoutDefinition.diagnostics).isEmpty;
      final product = _as<BinaryExpression>(
        _rowExpression(withoutDefinition, 0),
      );
      check(product.operator).equals(MathBinaryOperator.multiply);
      check(_as<VariableExpression>(product.left).name).equals('f');
    });

    test('editing a definition name is picked up by the next export', () {
      final exporter = MathExpressionListExporter();
      final renamed = exporter.exportDocuments(<MathDocument>[
        _doc('h(x)=x^2'),
        _doc('f(2)'),
        _doc('h(3)'),
      ]);

      check(renamed.declaredFunctionNames).deepEquals(<String>{'h'});
      check(_rowExpression(renamed, 1)).isA<BinaryExpression>();
      check(
        _as<HostFunctionExpression>(_rowExpression(renamed, 2)).name,
      ).equals('h');
    });

    test('ordinary implicit multiplication is not a call', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[
          _doc('x(x+1)'),
          _doc('2(x+1)'),
          _doc('q(x)=x'),
          _doc('x(x+1)'),
        ],
      );

      check(result.isSuccess).isTrue;
      check(result.declaredFunctionNames).deepEquals(<String>{'q'});
      for (final row in <int>[0, 1, 3]) {
        final product = _as<BinaryExpression>(_rowExpression(result, row));
        check(
          product.operator,
          because: 'row $row',
        ).equals(MathBinaryOperator.multiply);
      }
      final first = _as<BinaryExpression>(_rowExpression(result, 0));
      check(_as<VariableExpression>(first.left).name).equals('x');
      final second = _as<BinaryExpression>(_rowExpression(result, 1));
      check(_as<NumberExpression>(second.left).value).equals(2);
    });

    test('typed delimiter definitions and calls resolve', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[
          _typedState('f(x)=x^2').document,
          _typedState('f(3)').document,
        ],
      );

      check(result.isSuccess).isTrue;
      check(result.rows[0].node).isA<FunctionDefinitionStatement>();
      final call = _as<HostFunctionExpression>(_rowExpression(result, 1));
      check(call.name).equals('f');
      check(_as<NumberExpression>(call.arguments.single).value).equals(3);
    });

    test(r'delimited \left( calls and definitions resolve', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc(r'f\left(x\right)=x^2'), _doc(r'f\left(4\right)')],
      );

      check(result.isSuccess).isTrue;
      check(result.rows[0].node).isA<FunctionDefinitionStatement>();
      check(
        _as<HostFunctionExpression>(_rowExpression(result, 1)).name,
      ).equals('f');
    });

    test(r'\operatorname names declare and call', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[
          _doc(r'\operatorname{myFunc}(x)=x^2'),
          _doc(r'\operatorname{myFunc}(4)'),
        ],
      );

      check(result.isSuccess).isTrue;
      check(result.declaredFunctionNames).deepEquals(<String>{'myFunc'});
      final definition = _as<FunctionDefinitionStatement>(result.rows[0].node);
      check(definition.name).equals('myFunc');
      check(
        _as<HostFunctionExpression>(_rowExpression(result, 1)).name,
      ).equals('myFunc');
    });

    test('built-in names never declare over their meaning', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc(r'\sin(x)=x'), _doc(r'\sin(1)')],
      );

      check(result.declarations).isEmpty;
      check(result.diagnostics).isEmpty;
      check(result.rows[0].node).isA<RelationStatement>();
      final call = _as<FunctionExpression>(_rowExpression(result, 1));
      check(call.function).equals(MathFunctionKind.sin);
    });

    test('a scripted head is an expression, not a definition', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f^2(x)=x^2')],
      );

      check(result.declarations).isEmpty;
      check(result.rows[0].node).isA<RelationStatement>();
    });
  });

  group('diagnostics', () {
    test('duplicate definitions are reported on the later row', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x)=x'), _doc('f(x)=x^2')],
      );

      // Both rows still convert; the host decides how to present the clash.
      check(result.rows.every((row) => row.isSuccess)).isTrue;
      check(result.diagnostics).length.equals(1);
      final diagnostic = result.diagnostics.single;
      check(
        diagnostic.code,
      ).equals(MathExpressionListDiagnosticCode.duplicateFunction);
      check(diagnostic.rowIndex).equals(1);
      check(diagnostic.functionName).equals('f');
      check(diagnostic.nodeId).equals(result.declarations[1].nodeId);
      check(result.isSuccess).isFalse;
    });

    test('a call with the wrong argument count is reported', () {
      final call = _doc('f(1,2)');
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x)=x'), call],
      );

      check(result.rows[1].isSuccess).isTrue;
      check(result.diagnostics).length.equals(1);
      final diagnostic = result.diagnostics.single;
      check(
        diagnostic.code,
      ).equals(MathExpressionListDiagnosticCode.functionArityMismatch);
      check(diagnostic.rowIndex).equals(1);
      check(diagnostic.nodeId).equals(call.root.children.first.id);
    });

    test('arity is checked after editing the parameters', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x,y)=x+y'), _doc('f(1)')],
      );

      check(
        result.declarations.single.parameters,
      ).deepEquals(<String>['x', 'y']);
      check(
        result.diagnostics.single.code,
      ).equals(MathExpressionListDiagnosticCode.functionArityMismatch);
      check(result.diagnostics.single.message).contains('takes 2 argument');
    });

    test('arity mismatches inside nested slots and bodies are reported', () {
      final nested = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x)=x'), _doc(r'\frac{f(1,2)}{2}')],
      );
      check(nested.diagnostics.single.rowIndex).equals(1);

      final inBody = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x)=f(x,x)')],
      );
      check(inBody.rows[0].isSuccess).isTrue;
      check(
        inBody.diagnostics.single.code,
      ).equals(MathExpressionListDiagnosticCode.functionArityMismatch);
      check(inBody.diagnostics.single.rowIndex).equals(0);
    });

    test('ambiguous duplicates suppress arity checks for that name', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x)=x'), _doc('f(x,y)=x+y'), _doc('f(1,2,3)')],
      );

      check(result.diagnostics.map((d) => d.code)).deepEquals(
        <MathExpressionListDiagnosticCode>[
          MathExpressionListDiagnosticCode.duplicateFunction,
        ],
      );
    });
  });

  group('row failure isolation and host options', () {
    test('a definition with an empty body fails alone but still declares', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x)='), _doc('f(2)')],
      );

      check(result.declarations.single.name).equals('f');
      check(result.rows[0].node).isNull;
      check(
        result.rows[0].errors.single.code,
      ).equals(MathExportErrorCode.malformedRelation);
      check(result.hasRowErrors).isTrue;
      check(result.resultAt(1).isSuccess).isTrue;
      check(
        _as<HostFunctionExpression>(_rowExpression(result, 1)).name,
      ).equals('f');
    });

    test('duplicate parameters cannot silently overwrite a binding', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(x,x)=x'), _doc('f(2,3)')],
      );
      check(
        result.rows.first.errors.single.code,
      ).equals(MathExportErrorCode.invalidFunctionParameters);
    });

    test('a non-variable parameter is marked and fails the defining row', () {
      final result = MathExpressionListExporter().exportDocuments(
        <MathDocument>[_doc('f(2)=x'), _doc('f(3)')],
      );

      check(result.declarations.single.parameters).deepEquals(<String>['']);
      check(
        result.rows[0].errors.single.code,
      ).equals(MathExportErrorCode.invalidFunctionParameters);
      check(result.rows[1].isSuccess).isTrue;
    });

    test('host names are snapshotted at construction', () {
      final names = <String>{'h'};
      final exporter = MathExpressionListExporter(
        options: MathExportOptions(knownFunctions: names),
      );
      names.add('f');

      final result = exporter.exportDocuments(<MathDocument>[
        _doc('f(2)'),
        _doc(r'\operatorname{h}(3)'),
      ]);

      check(result.rows[0].isSuccess).isTrue;
      check(_rowExpression(result, 0)).isA<BinaryExpression>();
      check(
        _as<HostFunctionExpression>(_rowExpression(result, 1)).name,
      ).equals('h');
    });

    test('an empty list exports to an empty successful result', () {
      final result = MathExpressionListExporter().exportDocuments(
        const <MathDocument>[],
      );
      check(result.isSuccess).isTrue;
      check(result.rows).isEmpty;
      check(result.declarations).isEmpty;
      check(result.diagnostics).isEmpty;
    });

    test('declaredFunctionsIn scans without converting', () {
      final declarations = MathExpressionListExporter().declaredFunctionsIn(
        <MathDocument>[_doc('y=2x'), _doc('f(a,b)=a'), _doc(r'\sin(x)=x')],
      );
      check(declarations).length.equals(1);
      check(declarations.single.name).equals('f');
      check(declarations.single.parameters).deepEquals(<String>['a', 'b']);
      check(declarations.single.rowIndex).equals(1);
    });
  });
}
