import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart'
    show HtmlParseNode, SpacingParseNode, renderNodesToBox;
import 'package:math_editor_core/editor_internals.dart' show SourceRef;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/katex_bridge/soft_wrap_marker.dart';
import 'package:test/test.dart';

SymbolNode _symbol(String id, String value) =>
    SymbolNode(id: id, value: value, kind: SymbolKind.variable);

ScriptNode _script(String id, String value) => ScriptNode(
  id: id,
  superscript: MathSlot([
    SymbolNode(id: value, value: value, kind: SymbolKind.variable),
  ]),
);

void main() {
  group('SoftWrapMarker source ids', () {
    test('constructs and parses a canonical boundary id', () {
      final id = SoftWrapMarker.sourceId(3);
      check(
        id,
      ).equals('__math_editor_soft_wrap__:3:${SoftWrapMarker.ordinaryPenalty}');
      check(SoftWrapMarker.parseBoundaryIndex(id)).equals(3);
      check(
        SoftWrapMarker.parsePenalty(id),
      ).equals(SoftWrapMarker.ordinaryPenalty);
      check(SoftWrapMarker.isReservedSourceId(id)).isTrue;
    });

    test('carries an explicit penalty', () {
      final id = SoftWrapMarker.sourceId(
        2,
        penalty: SoftWrapMarker.relationPenalty,
      );
      check(id).equals('__math_editor_soft_wrap__:2:0');
      check(SoftWrapMarker.parseBoundaryIndex(id)).equals(2);
      check(SoftWrapMarker.parsePenalty(id)).equals(0);
    });

    test('does not recognize ordinary refs or user allowbreak text', () {
      for (final value in <String>['n1', 'n1/0', 'root', r'\allowbreak']) {
        check(SoftWrapMarker.parseBoundaryIndex(value)).isNull;
        check(SoftWrapMarker.parsePenalty(value)).isNull;
        check(SoftWrapMarker.isReservedSourceId(value)).isFalse;
      }
    });

    test('rejects malformed and non-canonical reserved ids as markers', () {
      for (final value in <String>[
        '__math_editor_soft_wrap__:',
        '__math_editor_soft_wrap__:x',
        '__math_editor_soft_wrap__:-1',
        '__math_editor_soft_wrap__:01',
        '__math_editor_soft_wrap__:1/0',
        '__math_editor_soft_wrap__:1',
        '__math_editor_soft_wrap__:1:',
        '__math_editor_soft_wrap__:1:01',
        '__math_editor_soft_wrap__:1:x',
        '__math_editor_soft_wrap__:1:2:3',
      ]) {
        check(SoftWrapMarker.parseBoundaryIndex(value)).isNull;
        check(SoftWrapMarker.parsePenalty(value)).isNull;
        check(SoftWrapMarker.isReservedSourceId(value)).isTrue;
      }
    });

    test('marker ids are not editable SourceRefs', () {
      final marker = SoftWrapMarker.sourceId(0);
      check(() => SourceRef.parse(marker)).throws<FormatException>();
      check(() => SourceRef.parse('$marker/0')).throws<FormatException>();
      check(
        () => SourceRef.parse('__math_editor_soft_wrap__:invalid'),
      ).throws<FormatException>();
      check(() => SourceRef.atom(marker)).throws<ArgumentError>();
      check(() => SourceRef.slot(marker, 0)).throws<ArgumentError>();
    });

    test('negative boundary indices and penalties are rejected', () {
      check(() => SoftWrapMarker.sourceId(-1)).throws<ArgumentError>();
      check(
        () => SoftWrapMarker.sourceId(0, penalty: -1),
      ).throws<ArgumentError>();
    });
  });

  group('SoftWrapMarker parse node', () {
    test('is a reserved, zero-width allowbreak node', () {
      final marker = SoftWrapMarker.parseNode(2);
      check(marker).isA<HtmlParseNode>();
      final html = marker as HtmlParseNode;
      check(html.attributes['id']).equals(SoftWrapMarker.sourceId(2));
      check(html.body.length).equals(1);
      check(html.body.single).isA<SpacingParseNode>();
      check((html.body.single as SpacingParseNode).text).equals(r'\allowbreak');

      final box = renderNodesToBox([marker]);
      check(box.width).equals(0.0);
      check(box.height).equals(0.0);
      check(box.depth).equals(0.0);
    });

    test('carries its penalty while staying zero-width', () {
      final marker = SoftWrapMarker.parseNode(
        1,
        penalty: SoftWrapMarker.operatorPenalty,
      );
      final html = marker as HtmlParseNode;
      check(SoftWrapMarker.parseBoundaryIndex(html.attributes['id'])).equals(1);
      check(
        SoftWrapMarker.parsePenalty(html.attributes['id']),
      ).equals(SoftWrapMarker.operatorPenalty);
      final box = renderNodesToBox([marker]);
      check(box.width).equals(0.0);
    });
  });

  group('break penalty classes', () {
    MathNode symbol(String id, String value, SymbolKind kind) =>
        SymbolNode(id: id, value: value, kind: kind);

    List<MathNode> ordinary() => [symbol('x', 'x', SymbolKind.variable)];
    List<MathNode> relation() => [symbol('r', '=', SymbolKind.relation)];
    List<MathNode> binary() => [symbol('b', '+', SymbolKind.operator)];
    List<MathNode> punctuation() => [symbol('p', ',', SymbolKind.punctuation)];

    test('orders relations before binary operators and punctuation', () {
      final beforeRelation = SoftWrapMarker.breakPenaltyBetween(
        ordinary(),
        relation(),
      );
      final beforeBinary = SoftWrapMarker.breakPenaltyBetween(
        ordinary(),
        binary(),
      );
      final afterPunctuation = SoftWrapMarker.breakPenaltyBetween(
        punctuation(),
        ordinary(),
      );
      final neutral = SoftWrapMarker.breakPenaltyBetween(
        ordinary(),
        ordinary(),
      );
      final trailingOperator = SoftWrapMarker.breakPenaltyBetween(
        binary(),
        ordinary(),
      );
      final leadingPunctuation = SoftWrapMarker.breakPenaltyBetween(
        ordinary(),
        punctuation(),
      );
      check(beforeRelation).equals(SoftWrapMarker.relationPenalty);
      check(beforeBinary).equals(SoftWrapMarker.operatorPenalty);
      check(afterPunctuation).equals(SoftWrapMarker.punctuationPenalty);
      check(neutral).equals(SoftWrapMarker.ordinaryPenalty);
      check(trailingOperator).equals(SoftWrapMarker.trailingOperatorPenalty);
      check(
        leadingPunctuation,
      ).equals(SoftWrapMarker.leadingPunctuationPenalty);
      check(beforeRelation < beforeBinary).isTrue;
      check(beforeBinary < afterPunctuation).isTrue;
      check(afterPunctuation < neutral).isTrue;
      check(neutral < trailingOperator).isTrue;
      check(trailingOperator < leadingPunctuation).isTrue;
    });

    test('scripts keep their base class', () {
      final scripted = <MathNode>[
        symbol('x', 'x', SymbolKind.variable),
        _script('s', '2'),
      ];
      check(
        SoftWrapMarker.breakPenaltyBetween(scripted, ordinary()),
      ).equals(SoftWrapMarker.ordinaryPenalty);
      check(
        SoftWrapMarker.breakPenaltyBetween(ordinary(), scripted),
      ).equals(SoftWrapMarker.ordinaryPenalty);
      final relationGroup = <MathNode>[
        symbol('r', '=', SymbolKind.relation),
        _script('s', '2'),
      ];
      check(
        SoftWrapMarker.breakPenaltyBetween(relationGroup, ordinary()),
      ).equals(SoftWrapMarker.trailingOperatorPenalty);
      check(
        SoftWrapMarker.breakPenaltyBetween(ordinary(), relationGroup),
      ).equals(SoftWrapMarker.relationPenalty);
    });

    test('structures, raw LaTeX and leading scripts are ordinary', () {
      for (final group in <List<MathNode>>[
        [
          FractionNode(
            id: 'fraction',
            numerator: MathSlot([_symbol('a', 'a')]),
            denominator: MathSlot([_symbol('b', 'b')]),
          ),
        ],
        [RawLatexNode(id: 'raw', latex: 'a=b')],
        [_script('leading', '2')],
        <MathNode>[],
      ]) {
        check(
          SoftWrapMarker.breakPenaltyBetween(group, ordinary()),
        ).equals(SoftWrapMarker.ordinaryPenalty);
        check(
          SoftWrapMarker.breakPenaltyBetween(ordinary(), group),
        ).equals(SoftWrapMarker.ordinaryPenalty);
      }
    });
  });

  group('safe root layout-group policy', () {
    test('groups leading scripts and each base with following scripts', () {
      final fraction = FractionNode(
        id: 'fraction',
        numerator: MathSlot([_symbol('a', 'a'), _symbol('b', 'b')]),
        denominator: MathSlot([_symbol('c', 'c')]),
      );
      final root = MathSlot([
        _script('leadingSup', 'p'),
        _script('leadingSub', 'q'),
        _symbol('x', 'x'),
        _script('xScript', 'r'),
        RawLatexNode(id: 'raw', latex: 'yz'),
        _script('rawScript', 's'),
        fraction,
      ]);

      final groups = SoftWrapMarker.rootLayoutGroups(root);
      check(
        groups.map((group) => group.map((node) => node.id).toList()).toList(),
      ).deepEquals([
        ['leadingSup', 'leadingSub'],
        ['x', 'xScript'],
        ['raw', 'rawScript'],
        ['fraction'],
      ]);
    });

    test('never descends into a structured node', () {
      final fraction = FractionNode(
        id: 'fraction',
        numerator: MathSlot([_symbol('a', 'a'), _symbol('b', 'b')]),
        denominator: MathSlot([_symbol('c', 'c'), _symbol('d', 'd')]),
      );
      final groups = SoftWrapMarker.rootLayoutGroups(MathSlot([fraction]));
      check(groups.length).equals(1);
      check(
        groups.single.map((node) => node.id).toList(),
      ).deepEquals(['fraction']);
    });

    test('empty, single-group, and all-script roots have no boundary', () {
      check(SoftWrapMarker.rootLayoutGroups(MathSlot.empty)).isEmpty;
      check(
        SoftWrapMarker.rootLayoutGroups(
          MathSlot([_symbol('x', 'x'), _script('script', 'y')]),
        ).length,
      ).equals(1);
      check(
        SoftWrapMarker.rootLayoutGroups(
          MathSlot([_script('first', 'x'), _script('second', 'y')]),
        ).length,
      ).equals(1);
    });
  });
}
