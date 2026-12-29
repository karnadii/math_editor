import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/model/ast.dart' show classifySymbolKind;
import 'package:test/test.dart';

import 'lowering_dimensions_test.dart' show checkLoweringMatchesDirectRender;

void main() {
  group('embedded ellipses keep KaTeX dimensions', () {
    test(r'a\cdots b is as wide as KaTeX', () {
      checkLoweringMatchesDirectRender(r'a\cdots b');
    });
    test(r'x_1+\cdots+x_n is as wide as KaTeX', () {
      checkLoweringMatchesDirectRender(r'x_1+\cdots+x_n');
    });

    for (final source in <String>[
      r'\cdots',
      r'\ddots',
      r'\mathellipsis',
      '…',
      '⋯',
      '⋱',
      r'a\ldots b',
      r'a\ddots b',
      r'a\mathellipsis b',
      'a…b',
      'a⋯b',
      'a⋱b',
      r'a\cdots b\vdots c',
      r'\sum_{i=1}^n a_i\cdots b_i',
    ]) {
      test('lowered dimensions match direct render: $source', () {
        checkLoweringMatchesDirectRender(source);
      });
    }
  });

  group('typed and decoded symbol kinds agree', () {
    test(r'\cdots typed kind equals decoded kind', () {
      const source = r'\cdots';
      final typed = classifySymbolKind(source);
      final decoded = LatexCodec.decode(source).root.children.single;
      check(decoded).isA<SymbolNode>();
      check((decoded as SymbolNode).kind).equals(typed);

      final committed = defaultCommandCatalogue
          .find('cdots')!
          .build(MathNodeFactory(SequentialIdGenerator()));
      check(committed).isA<SymbolNode>();
      check((committed as SymbolNode).kind).equals(typed);
    });
  });
}
