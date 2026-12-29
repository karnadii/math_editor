/// `\sin^{-1}x`: the inverse function, or the reciprocal.
library;

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathExportResult _export(
  String latex, {
  MathExportOptions options = const MathExportOptions(
    entryPoint: MathExportEntryPoint.expression,
  ),
}) => MathExportConverter(
  options: options,
).convertDocument(LatexCodec.decode(latex));

String _json(MathExportNode? node) =>
    node == null ? 'null' : jsonEncode(MathExportJson.toJson(node));

const _reciprocal = MathExportOptions(
  entryPoint: MathExportEntryPoint.expression,
  inverseNotation: MathInverseNotation.reciprocal,
);

void main() {
  group('the inverse function is the default reading', () {
    const inverses = <String, String>{
      'sin': 'Asin',
      'cos': 'Acos',
      'tan': 'Atan',
      'sec': 'Asec',
      'csc': 'Acsc',
      'cot': 'Acot',
      'sinh': 'Asinh',
      'cosh': 'Acosh',
      'tanh': 'Atanh',
      'coth': 'Acoth',
    };
    for (final MapEntry(key: name, value: operation) in inverses.entries) {
      test('\\$name^{-1}x', () {
        final result = _export('\\$name^{-1}x');
        check(result.errors).isEmpty;
        check(_json(result.node)).equals('["$operation","x"]');
      });
    }

    test('every way to write the argument', () {
      const argument = '["Asin",["Multiply",2,"x"]]';
      for (final latex in <String>[
        r'\sin^{-1}2x',
        r'\sin^{-1}(2x)',
        r'\sin^{-1}\left(2x\right)',
      ]) {
        check(_json(_export(latex).node), because: latex).equals(argument);
      }
    });

    test('it is the same export as the spelled-out name', () {
      check(
        _json(_export(r'\sin^{-1}x+1').node),
      ).equals(_json(_export(r'\arcsin x+1').node));
    });

    test('a power after the argument applies to the inverse', () {
      check(
        _json(_export(r'\sin^{-1}(x)^2').node),
      ).equals('["Power",["Asin","x"],2]');
    });

    test('a symbol that a host made reads the same', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          SymbolNode(id: 'f', value: 'sin', kind: SymbolKind.variable),
          ScriptNode(
            id: 's',
            superscript: MathSlot(<MathNode>[
              // The typographic minus is an alias of the hyphen.
              SymbolNode(id: 'm', value: '−', kind: SymbolKind.operator),
              SymbolNode(id: 'o', value: '1', kind: SymbolKind.number),
            ]),
          ),
          DelimiterNode(
            id: 'd',
            left: '(',
            right: ')',
            body: MathSlot(<MathNode>[
              SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
            ]),
          ),
        ]),
      );
      final result = MathExportConverter().convertDocument(document);
      check(_json(result.node)).equals('["Expression",["Asin","x"]]');
      check(result.ambiguities.single.nodeId).equals('s');
    });
  });

  group('everything else keeps its one meaning', () {
    const unchanged = <String, String>{
      r'\sin(x)^{-1}': '["Power",["Sin","x"],["Negate",1]]',
      r'\sin\left(x\right)^{-1}': '["Power",["Sin","x"],["Negate",1]]',
      r'(\sin x)^{-1}': '["Power",["Sin","x"],["Negate",1]]',
      r'\left(\sin x\right)^{-1}': '["Power",["Sin","x"],["Negate",1]]',
      r'\frac{1}{\sin x}': '["Divide",1,["Sin","x"]]',
      r'\sin^2x': '["Power",["Sin","x"],2]',
      r'\sin^{-2}x': '["Power",["Sin","x"],["Negate",2]]',
      r'\sin^{-10}x': '["Power",["Sin","x"],["Negate",10]]',
      r'\sin^{1}x': '["Power",["Sin","x"],1]',
      r'\sin^{-n}x': '["Power",["Sin","x"],["Negate","n"]]',
      r'\sin^{n-1}x': '["Power",["Sin","x"],["Subtract","n",1]]',
      r'\sin_a^{-1}x': '["Power",["Subscript",["Sin","x"],"a"],["Negate",1]]',
      r'\arcsin x': '["Asin","x"]',
      r'\arcsin^{-1}x': '["Power",["Asin","x"],["Negate",1]]',
      r'\ln^{-1}x': '["Power",["Ln","x"],["Negate",1]]',
      r'\log^{-1}x': '["Power",["Log",10,"x"],["Negate",1]]',
      r'x^{-1}': '["Power","x",["Negate",1]]',
    };
    for (final MapEntry(key: latex, value: json) in unchanged.entries) {
      test(latex, () {
        for (final options in <MathExportOptions>[
          const MathExportOptions(entryPoint: MathExportEntryPoint.expression),
          _reciprocal,
        ]) {
          final result = _export(latex, options: options);
          check(_json(result.node)).equals(json);
          check(result.ambiguities).isEmpty;
        }
      });
    }

    test("a host's own function", () {
      final result = _export(
        'f^{-1}(x)',
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
          knownFunctions: <String>{'f'},
        ),
      );
      check(
        _json(result.node),
      ).equals('["Power",["Call","f","x"],["Negate",1]]');
      check(result.ambiguities).isEmpty;
    });
  });

  group('the result reports the other reading', () {
    test('for the default', () {
      final result = _export(r'2\cos^{-1}x');
      final ambiguity = result.ambiguities.single;
      check(ambiguity.kind).equals(MathExportAmbiguityKind.inverseNotation);
      check(_json(ambiguity.reading)).equals('["Acos","x"]');
      check(
        _json(ambiguity.alternatives.single),
      ).equals('["Power",["Cos","x"],["Negate",1]]');
      check(result.isSuccess).isTrue;
      // The reading is the very part of the exported tree.
      final product = result.node! as BinaryExpression;
      check(identical(product.right, ambiguity.reading)).isTrue;
    });

    test('for the reciprocal, when the host chose that', () {
      final result = _export(r'\sin^{-1}x', options: _reciprocal);
      check(_json(result.node)).equals('["Power",["Sin","x"],["Negate",1]]');
      final ambiguity = result.ambiguities.single;
      check(identical(result.node, ambiguity.reading)).isTrue;
      check(_json(ambiguity.alternatives.single)).equals('["Asin","x"]');
    });

    test('at the superscript', () {
      final document = LatexCodec.decode(r'\tan^{-1}x');
      final script = document.root.children[1] as ScriptNode;
      final result = MathExportConverter().convertDocument(document);
      check(result.ambiguities.single.nodeId).equals(script.id);
    });

    test('once for each place, the inner one first', () {
      final result = _export(
        r'\sin^{-1}(\cos^{-1}x)=\tan^{-1}y',
        options: const MathExportOptions(),
      );
      check(result.ambiguities.map((a) => _json(a.reading))).deepEquals(
        <String>['["Acos","x"]', '["Asin",["Acos","x"]]', '["Atan","y"]'],
      );
    });

    test('not when the export failed', () {
      final result = _export(r'\sin^{-1}x+');
      check(result.isSuccess).isFalse;
      check(result.ambiguities).isEmpty;
      check(
        _export(r'\sin^{-1}').errors.single.code,
      ).equals(MathExportErrorCode.missingFunctionArgument);
    });

    test('the lists cannot be changed', () {
      final result = _export(r'\sin^{-1}x');
      check(result.ambiguities.clear).throws<UnsupportedError>();
      check(
        result.ambiguities.single.alternatives.clear,
      ).throws<UnsupportedError>();
    });
  });

  group('the option', () {
    test('survives a copy and declared functions', () {
      check(
        _reciprocal.copyWith().inverseNotation,
      ).equals(MathInverseNotation.reciprocal);
      check(
        _reciprocal.withDeclaredFunctions(<String>{'f'}).inverseNotation,
      ).equals(MathInverseNotation.reciprocal);
      check(
        _reciprocal
            .copyWith(inverseNotation: MathInverseNotation.inverseFunction)
            .inverseNotation,
      ).equals(MathInverseNotation.inverseFunction);
    });

    test('holds for a list of expressions too', () {
      final documents = <MathDocument>[
        LatexCodec.decode(r'f\left(x\right)=x^2'),
        LatexCodec.decode(r'f\left(\sin^{-1}x\right)'),
      ];
      final byDefault = MathExpressionListExporter().exportDocuments(documents);
      check(byDefault.rows[0].ambiguities).isEmpty;
      check(
        _json(byDefault.rows[1].node),
      ).equals('["Expression",["Call","f",["Asin","x"]]]');
      check(byDefault.rows[1].ambiguities).length.equals(1);

      final chosen = MathExpressionListExporter(
        options: _reciprocal,
      ).exportDocuments(documents);
      check(
        _json(chosen.rows[1].node),
      ).equals('["Call","f",["Power",["Sin","x"],["Negate",1]]]');
    });
  });

  group('saving and opening again', () {
    test('LaTeX comes back the way it was typed', () {
      for (final latex in <String>[
        r'\sin^{-1}x',
        r'\arcsin x',
        r'\sinh^{-1}\left(x\right)',
        r'\operatorname{arsinh}x',
      ]) {
        final saved = LatexCodec.decode(latex).toLatex();
        check(saved, because: latex).equals(latex);
        check(
          _json(_export(saved).node),
          because: latex,
        ).equals(_json(_export(latex).node));
      }
    });

    test('a saved JSON export names the reading that was used', () {
      for (final options in <MathExportOptions>[
        const MathExportOptions(),
        _reciprocal,
      ]) {
        final node = _export(r'\sin^{-1}x', options: options).node!;
        final opened = MathExportJson.fromJson(
          jsonDecode(jsonEncode(MathExportJson.toJson(node))),
        );
        check(opened.equalsIgnoringIds(node)).isTrue;
      }
    });

    test('every function kind can be written and read', () {
      for (final kind in MathFunctionKind.values) {
        final node = FunctionExpression(kind, const VariableExpression('x'));
        check(
          MathExportJson.fromJson(MathExportJson.toJson(node)),
          because: kind.name,
        ).equals(node);
        check(
          () => MathExportJson.fromJson(<Object?>[
            (MathExportJson.toJson(node)! as List<Object?>).first,
            'x',
            'y',
          ]),
          because: kind.name,
        ).throws<FormatException>();
      }
    });
  });

  test('the usual names of the inverse functions are read', () {
    const names = <String, String>{
      'arcsec': 'Asec',
      'asec': 'Asec',
      'arccsc': 'Acsc',
      'acsc': 'Acsc',
      'arccot': 'Acot',
      'acot': 'Acot',
      'arsinh': 'Asinh',
      'arcsinh': 'Asinh',
      'asinh': 'Asinh',
      'arcosh': 'Acosh',
      'arccosh': 'Acosh',
      'acosh': 'Acosh',
      'artanh': 'Atanh',
      'arctanh': 'Atanh',
      'atanh': 'Atanh',
      'arcoth': 'Acoth',
      'arccoth': 'Acoth',
      'acoth': 'Acoth',
    };
    for (final MapEntry(key: name, value: operation) in names.entries) {
      final result = _export('\\operatorname{$name}(x)');
      check(result.errors, because: name).isEmpty;
      check(_json(result.node), because: name).equals('["$operation","x"]');
    }
  });
}
