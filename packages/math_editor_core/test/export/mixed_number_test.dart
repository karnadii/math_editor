/// `3\frac{1}{2}`: a mixed number, or a product.
library;

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

const _expression = MathExportOptions(
  entryPoint: MathExportEntryPoint.expression,
);
const _product = MathExportOptions(
  entryPoint: MathExportEntryPoint.expression,
  mixedNumberNotation: MathMixedNumberNotation.product,
);

MathExportResult _export(
  String latex, {
  MathExportOptions options = _expression,
}) => MathExportConverter(
  options: options,
).convertDocument(LatexCodec.decode(latex));

String _json(MathExportNode? node) =>
    node == null ? 'null' : jsonEncode(MathExportJson.toJson(node));

void main() {
  group('a whole number before a proper fraction is one number', () {
    const mixed = <String, String>{
      r'3\frac{1}{2}': '["Add",3,["Divide",1,2]]',
      r'12\frac{3}{16}': '["Add",12,["Divide",3,16]]',
      r'3 \frac{1}{2}': '["Add",3,["Divide",1,2]]',
      r'0\frac{1}{2}': '["Add",0,["Divide",1,2]]',
      // The sign belongs to the whole number, not only to the 3.
      r'-3\frac{1}{2}': '["Negate",["Add",3,["Divide",1,2]]]',
      r'1-3\frac{1}{2}': '["Subtract",1,["Add",3,["Divide",1,2]]]',
      r'3\frac{1}{2}+1\frac{1}{4}':
          '["Add",["Add",3,["Divide",1,2]],["Add",1,["Divide",1,4]]]',
      r'3\frac{1}{2}x': '["Multiply",["Add",3,["Divide",1,2]],"x"]',
      r'x3\frac{1}{2}': '["Multiply","x",["Add",3,["Divide",1,2]]]',
      r'2\cdot3\frac{1}{2}': '["Multiply",2,["Add",3,["Divide",1,2]]]',
      r'7\div3\frac{1}{2}': '["Divide",7,["Add",3,["Divide",1,2]]]',
      r'3\frac{1}{2}/7': '["Divide",["Add",3,["Divide",1,2]],7]',
      r'3\frac{1}{2}\frac{1}{4}':
          '["Multiply",["Add",3,["Divide",1,2]],["Divide",1,4]]',
      r'2^{3\frac{1}{2}}': '["Power",2,["Add",3,["Divide",1,2]]]',
      r'\sqrt{2\frac{1}{4}}': '["Sqrt",["Add",2,["Divide",1,4]]]',
      r'\sin 3\frac{1}{2}': '["Sin",["Add",3,["Divide",1,2]]]',
      r'\sin -3\frac{1}{2}': '["Sin",["Negate",["Add",3,["Divide",1,2]]]]',
      // Like the digits of 12^2, all of it is the base.
      r'3\frac{1}{2}^2': '["Power",["Add",3,["Divide",1,2]],2]',
      r'3\frac{1}{2}^{\circ}': '["Multiply",["Add",3,["Divide",1,2]],"degree"]',
      r'3\frac{1}{2}!': '["Factorial",["Add",3,["Divide",1,2]]]',
    };
    for (final MapEntry(key: latex, value: json) in mixed.entries) {
      test(latex, () {
        final result = _export(latex);
        check(result.errors).isEmpty;
        check(_json(result.node)).equals(json);
        check(result.ambiguities).isNotEmpty;
      });
    }
  });

  group('everything else is still a product', () {
    const products = <String, String>{
      r'3\cdot\frac{1}{2}': '["Multiply",3,["Divide",1,2]]',
      r'3\times\frac{1}{2}': '["Multiply",3,["Divide",1,2]]',
      r'3(\frac{1}{2})': '["Multiply",3,["Divide",1,2]]',
      r'(3)\frac{1}{2}': '["Multiply",3,["Divide",1,2]]',
      r'3\left(\frac{1}{2}\right)': '["Multiply",3,["Divide",1,2]]',
      // Not a proper fraction.
      r'3\frac{5}{2}': '["Multiply",3,["Divide",5,2]]',
      r'3\frac{2}{2}': '["Multiply",3,["Divide",2,2]]',
      r'3\frac{0}{2}': '["Multiply",3,["Divide",0,2]]',
      // Not whole numbers.
      r'2.5\frac{1}{2}': '["Multiply",2.5,["Divide",1,2]]',
      r'3\frac{1.5}{2}': '["Multiply",3,["Divide",1.5,2]]',
      r'3\frac{x}{2}': '["Multiply",3,["Divide","x",2]]',
      r'3\frac{1}{x}': '["Multiply",3,["Divide",1,"x"]]',
      r'3\frac{-1}{2}': '["Multiply",3,["Divide",["Negate",1],2]]',
      r'3\frac{1}{2+3}': '["Multiply",3,["Divide",1,["Add",2,3]]]',
      r'3\frac{1}{2^3}': '["Multiply",3,["Divide",1,["Power",2,3]]]',
      // Not a number right before it.
      r'x\frac{1}{2}': '["Multiply","x",["Divide",1,2]]',
      r'3^2\frac{1}{2}': '["Multiply",["Power",3,2],["Divide",1,2]]',
      r'3x\frac{1}{2}': '["Multiply",["Multiply",3,"x"],["Divide",1,2]]',
      r'\frac{1}{2}3': '["Multiply",["Divide",1,2],3]',
      r'\frac{1}{3}\frac{1}{2}': '["Multiply",["Divide",1,3],["Divide",1,2]]',
      r'3\frac{d}{dx}x': '["Multiply",3,["Derivative","x","x"]]',
    };
    for (final MapEntry(key: latex, value: json) in products.entries) {
      test(latex, () {
        for (final options in <MathExportOptions>[_expression, _product]) {
          final result = _export(latex, options: options);
          check(result.errors).isEmpty;
          check(_json(result.node)).equals(json);
          check(result.ambiguities).isEmpty;
        }
      });
    }
  });

  group('a host can choose the product', () {
    // These are the trees that every earlier version exported.
    const products = <String, String>{
      r'3\frac{1}{2}': '["Multiply",3,["Divide",1,2]]',
      r'-3\frac{1}{2}': '["Multiply",["Negate",3],["Divide",1,2]]',
      r'3\frac{1}{2}x': '["Multiply",["Multiply",3,["Divide",1,2]],"x"]',
      r'7\div3\frac{1}{2}': '["Multiply",["Divide",7,3],["Divide",1,2]]',
      r'3\frac{1}{2}^2': '["Multiply",3,["Power",["Divide",1,2],2]]',
      r'3\frac{1}{2}!': '["Multiply",3,["Factorial",["Divide",1,2]]]',
    };
    for (final MapEntry(key: latex, value: json) in products.entries) {
      test(latex, () {
        final result = _export(latex, options: _product);
        check(result.errors).isEmpty;
        check(_json(result.node)).equals(json);
        check(
          result.ambiguities.single.kind,
        ).equals(MathExportAmbiguityKind.mixedNumber);
      });
    }

    test('copyWith keeps the choice and can change it', () {
      check(
        _product.copyWith().mixedNumberNotation,
      ).equals(MathMixedNumberNotation.product);
      check(
        const MathExportOptions()
            .copyWith(mixedNumberNotation: MathMixedNumberNotation.product)
            .mixedNumberNotation,
      ).equals(MathMixedNumberNotation.product);
      check(
        _product.withDeclaredFunctions(<String>{'f'}).mixedNumberNotation,
      ).equals(MathMixedNumberNotation.product);
    });
  });

  group('the result reports the other reading', () {
    test('for the default', () {
      final result = _export(r'2+3\frac{1}{2}');
      final ambiguity = result.ambiguities.single;
      check(ambiguity.kind).equals(MathExportAmbiguityKind.mixedNumber);
      check(_json(ambiguity.reading)).equals('["Add",3,["Divide",1,2]]');
      check(
        _json(ambiguity.alternatives.single),
      ).equals('["Multiply",3,["Divide",1,2]]');
      check(
        identical((result.node! as BinaryExpression).right, ambiguity.reading),
      ).isTrue;
    });

    test('for the product, when the host chose that', () {
      final ambiguity = _export(
        r'3\frac{1}{2}',
        options: _product,
      ).ambiguities.single;
      check(_json(ambiguity.reading)).equals('["Multiply",3,["Divide",1,2]]');
      check(
        _json(ambiguity.alternatives.single),
      ).equals('["Add",3,["Divide",1,2]]');
    });

    test('with the power on the part that each reading gives it to', () {
      final ambiguity = _export(r'3\frac{1}{2}^2').ambiguities.single;
      check(
        _json(ambiguity.reading),
      ).equals('["Power",["Add",3,["Divide",1,2]],2]');
      check(
        _json(ambiguity.alternatives.single),
      ).equals('["Multiply",3,["Power",["Divide",1,2],2]]');
    });

    test('at the fraction, once for each place', () {
      final document = LatexCodec.decode(r'1\frac{1}{2}+2\frac{1}{3}');
      final fractions = document.root.children.whereType<FractionNode>();
      for (final options in <MathExportOptions>[_expression, _product]) {
        final result = MathExportConverter(
          options: options,
        ).convertDocument(document);
        check(
          result.ambiguities.map((ambiguity) => ambiguity.nodeId),
        ).deepEquals(fractions.map((node) => node.id));
      }
    });

    test('beside another notation inside its power', () {
      for (final options in <MathExportOptions>[_expression, _product]) {
        final result = _export(r'3\frac{1}{2}^{\sin^{-1}x}', options: options);
        check(result.isSuccess).isTrue;
        check(
          result.ambiguities.map((ambiguity) => ambiguity.kind),
        ).unorderedEquals(<MathExportAmbiguityKind>[
          MathExportAmbiguityKind.inverseNotation,
          MathExportAmbiguityKind.mixedNumber,
        ]);
      }
    });

    test('not when the export failed', () {
      for (final options in <MathExportOptions>[_expression, _product]) {
        final result = _export(r'3\frac{1}{2}^{x+}', options: options);
        check(result.isSuccess).isFalse;
        check(result.errors).length.equals(1);
        check(result.ambiguities).isEmpty;
      }
    });
  });

  test('it is not a multiplication, so it needs no permission for one', () {
    final result = _export(
      r'3\frac{1}{2}',
      options: const MathExportOptions(
        entryPoint: MathExportEntryPoint.expression,
        implicitMultiplication: false,
      ),
    );
    check(_json(result.node)).equals('["Add",3,["Divide",1,2]]');
    // Without implicit multiplication there is no other reading.
    check(result.ambiguities).isEmpty;
    check(
      _export(
        r'3\frac{1}{2}',
        options: _product.copyWith(implicitMultiplication: false),
      ).errors.single.code,
    ).equals(MathExportErrorCode.implicitMultiplicationDisabled);
  });

  test('a number that is too long is reported once, where it is', () {
    final document = LatexCodec.decode(
      '3\\frac{1}{99999999999999999999999999}',
    );
    final result = MathExportConverter().convertDocument(document);
    check(
      result.errors.single.code,
    ).equals(MathExportErrorCode.malformedNumber);
  });

  test('statements, points and rows read it the same', () {
    const auto = MathExportOptions();
    check(
      _json(_export(r'y=1\frac{1}{2}x', options: auto).node),
    ).equals('["Equal","y",["Multiply",["Add",1,["Divide",1,2]],"x"]]');
    check(
      _json(_export(r'(1\frac{1}{2},2)', options: auto).node),
    ).contains('["Add",1,["Divide",1,2]]');
    check(
      _json(
        _export(
          r'\begin{cases}1\frac{1}{2}&x>0\\2&x<0\end{cases}',
          options: auto,
        ).node,
      ),
    ).contains('["Add",1,["Divide",1,2]]');
  });

  test('the formula itself does not change', () {
    final document = LatexCodec.decode(r'3\frac{1}{2}');
    MathExportConverter().convertDocument(document);
    check(LatexCodec.encode(document)).equals(r'3\frac{1}{2}');
  });
}
