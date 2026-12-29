/// Convenience factories for AST nodes with fresh ids.
library;

import 'package:characters/characters.dart';

import 'ast.dart';
import 'id_generator.dart';

/// Builds one node, or one nested construct, from [nodes].
///
/// Command catalogue entries and insertable templates share this shape.
typedef MathNodeBuilder = MathNode Function(MathNodeFactory nodes);

/// Creates structured nodes with fresh ids from one [IdGenerator].
///
/// Exposed as `MathEditingController.nodes`, so callers can write
/// `controller.nodes.fraction()` without managing ids themselves. Passing
/// explicit slots lets callers build nested templates; omitted slots are empty.
final class MathNodeFactory {
  /// Creates a factory that draws ids from [ids].
  const MathNodeFactory(this.ids);

  /// Where the ids come from. Use it to construct a node that has no method
  /// here yet: `OperatorNode(id: nodes.ids.next(), …)`.
  final IdGenerator ids;

  /// Creates a [SymbolNode] holding [value].
  SymbolNode symbol(String value, {SymbolKind kind = SymbolKind.variable}) =>
      SymbolNode(id: ids.next(), value: value, kind: kind);

  /// Creates an empty [FractionNode], or one with explicit slots.
  FractionNode fraction({MathSlot? numerator, MathSlot? denominator}) =>
      FractionNode(
        id: ids.next(),
        numerator: numerator ?? MathSlot.empty,
        denominator: denominator ?? MathSlot.empty,
      );

  /// Creates a [RadicalNode] around [radicand], optionally with an index.
  RadicalNode radical(MathSlot radicand, {MathSlot? index}) =>
      RadicalNode(id: ids.next(), index: index, radicand: radicand);

  /// Creates a [ScriptNode] with optional superscript and subscript slots.
  ScriptNode script({MathSlot? superscript, MathSlot? subscript}) => ScriptNode(
    id: ids.next(),
    superscript: superscript,
    subscript: subscript,
  );

  /// Creates a stretchy [DelimiterNode] with the given fences.
  DelimiterNode delimiter({
    String left = '(',
    String right = ')',
    MathSlot? body,
  }) => DelimiterNode(
    id: ids.next(),
    left: left,
    right: right,
    body: body ?? MathSlot.empty,
  );

  /// Creates a [MatrixNode] with [rows] × [cols] empty cells.
  ///
  /// [environment] is the LaTeX environment name (`pmatrix`, `bmatrix`,
  /// `cases`, `aligned`, `matrix`, …). The first cell is slot 0, so
  /// `insertStructure(matrix)` enters the top-left cell.
  MatrixNode matrix(String environment, {int rows = 2, int cols = 2}) {
    if (rows < 1 || cols < 1) {
      throw ArgumentError.value(
        (rows, cols),
        '(rows, cols)',
        'A matrix needs at least one row and one column',
      );
    }
    return MatrixNode(
      id: ids.next(),
      environment: environment,
      rows: <List<MathSlot>>[
        for (var row = 0; row < rows; row++)
          List<MathSlot>.filled(cols, MathSlot.empty),
      ],
    );
  }

  /// Creates a [BigOpNode] with optional limit slots.
  BigOpNode bigOp(String operator, {MathSlot? lower, MathSlot? upper}) =>
      BigOpNode(id: ids.next(), operator: operator, lower: lower, upper: upper);

  /// Creates a [RawLatexNode] storing [latex] verbatim.
  RawLatexNode rawLatex(String latex) =>
      RawLatexNode(id: ids.next(), latex: latex);

  /// Creates a source-atomic [ChemistryNode] storing [latex] verbatim.
  ChemistryNode chemistry(String latex) =>
      ChemistryNode(id: ids.next(), latex: latex);

  /// Creates a [TextNode] holding [content] as text-kind symbols.
  ///
  /// Used by the invalid-paste fallback: each letter becomes a
  /// [SymbolNode] with [SymbolKind.text], so the raw string is preserved
  /// inside a `\text{…}` node. An accent or a vowel sign stays with its letter.
  TextNode text(String content) {
    final id = ids.next();
    final children = <MathNode>[
      for (final letter in content.characters)
        SymbolNode(id: ids.next(), value: letter, kind: SymbolKind.text),
    ];
    return TextNode(id: id, body: MathSlot(children));
  }
}
