/// A symbol that names nothing is an error, not a variable called `%`.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathExportResult _export(String latex, {MathSymbolRegistry? registry}) =>
    MathExportConverter(
      registry: registry,
      options: const MathExportOptions(userFunctionNames: <String>{'f'}),
    ).convertDocument(LatexCodec.decode(latex));

/// Every variable name in [node].
Set<String> _variables(Object? json) => switch (json) {
  final String name => <String>{name},
  [final String _, ...final arguments] => <String>{
    for (final argument in arguments) ..._variables(argument),
  },
  _ => <String>{},
};

void main() {
  test('a symbol without a value is reported where it stands', () {
    const symbols = <String, String>{
      r'50\%': r'\%',
      r'5\%2': r'\%',
      r'\#1': r'\#',
      r'\$5': r'\$',
      r'a\&b': r'\&',
      r'1+\ldots+n': r'\ldots',
      r'\angle A': r'\angle',
      r'\partial x': r'\partial',
      r'\nabla x': r'\nabla',
      r'\forall x': r'\forall',
      r'\emptyset': r'\emptyset',
      r'\Re z': r'\Re',
      r'\square': r'\square',
      r'x?': '?',
    };
    for (final MapEntry(key: latex, value: symbol) in symbols.entries) {
      final document = LatexCodec.decode(latex);
      final error = MathExportConverter()
          .convertDocument(document)
          .errors
          .single;
      check(
        error.code,
        because: latex,
      ).equals(MathExportErrorCode.unsupportedConstruct);
      final node = document.root.children.singleWhere(
        (child) => child is SymbolNode && child.value == symbol,
      );
      check(error.nodeId, because: latex).equals(node.id);
    }
  });

  test('a prime is reported, on a variable and on a function', () {
    for (final latex in <String>[
      "x'",
      "x''",
      "f'(x)",
      "f'(x)=2x",
      r"30^\circ15'",
    ]) {
      final result = _export(latex);
      check(result.node, because: latex).isNull;
      check(
        result.errors.single.code,
        because: latex,
      ).equals(MathExportErrorCode.unsupportedConstruct);
    }
  });

  test('letters of every kind are still variables', () {
    const letters = <String, String>{
      'x': 'x',
      'Z': 'Z',
      'ж': 'ж',
      'ش': 'ش',
      r'\alpha': 'alpha',
      r'\Omega': 'Omega',
      r'\varpi': 'varpi',
      r'\hbar': 'hbar',
      r'\ell': 'ell',
      r'\aleph': 'aleph',
      r'\pi': 'pi',
      r'\infty': 'infinity',
      r'\degree': 'degree',
    };
    for (final MapEntry(key: latex, value: name) in letters.entries) {
      final result = _export('2$latex');
      check(result.errors, because: latex).isEmpty;
      check(
        _variables((MathExportJson.toJson(result.node!)! as List<Object?>)[1]),
        because: latex,
      ).deepEquals(<String>{name});
    }
  });

  test('a host can give a symbol a value', () {
    final registry = MathSymbolRegistry.standard.extend(<MathSymbolDefinition>[
      MathSymbolDefinition(
        canonicalLatex: r'\square',
        kind: SymbolKind.variable,
        category: MathSymbolCategory.variable,
        spokenKey: 'answer',
        typedNames: const <String>['answer'],
      ),
    ]);
    final result = _export(r'\square+1', registry: registry);
    check(result.errors).isEmpty;
    check(
      _variables((MathExportJson.toJson(result.node!)! as List<Object?>)[1]),
    ).deepEquals(<String>{'answer'});
  });
}
