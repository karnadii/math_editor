import 'package:math_editor_core/math_editor_core.dart';

/// A deeply nested document shared by selection and traversal tests.
///
/// Structure (slot indices follow `MathNode.slots`):
///
/// ```text
/// root: [ a, f, s, big, delim ]
///   f/0 (numerator):  [ b ]
///   f/1 (denominator): [ r ]
///     f/1/r/0 (radicand): [ c ]
///   s/0 (superscript):  []
///   s/1 (subscript):    [ d ]
///   big/0 (lower):      []
///   big/1 (upper):      []
///   delim/0 (body):     []
/// ```
final MathDocument nestedDocument = MathDocument(
  root: MathSlot([
    SymbolNode(id: 'a', value: 'a', kind: SymbolKind.variable),
    FractionNode(
      id: 'f',
      numerator: MathSlot([
        SymbolNode(id: 'b', value: 'b', kind: SymbolKind.variable),
      ]),
      denominator: MathSlot([
        RadicalNode(
          id: 'r',
          radicand: MathSlot([
            SymbolNode(id: 'c', value: 'c', kind: SymbolKind.variable),
          ]),
        ),
      ]),
    ),
    ScriptNode(
      id: 's',
      superscript: MathSlot.empty,
      subscript: MathSlot([
        SymbolNode(id: 'd', value: 'd', kind: SymbolKind.variable),
      ]),
    ),
    BigOpNode(
      id: 'big',
      operator: r'\sum',
      lower: MathSlot.empty,
      upper: MathSlot.empty,
    ),
    DelimiterNode(
      id: 'delim',
      left: r'\left(',
      right: r'\right)',
      body: MathSlot.empty,
    ),
  ]),
);

/// The numerator slot of [nestedDocument]'s fraction.
final SlotSegment fNum = SlotSegment('f', 0);

/// The denominator slot of [nestedDocument]'s fraction.
final SlotSegment fDen = SlotSegment('f', 1);

/// The radicand slot of the radical inside the denominator.
final SlotSegment rRad = SlotSegment('r', 0);

/// The superscript slot of [nestedDocument]'s script node.
final SlotSegment sSup = SlotSegment('s', 0);

/// The subscript slot of [nestedDocument]'s script node.
final SlotSegment sSub = SlotSegment('s', 1);

/// The lower-limit slot of [nestedDocument]'s big operator.
final SlotSegment bigLower = SlotSegment('big', 0);

/// The upper-limit slot of [nestedDocument]'s big operator.
final SlotSegment bigUpper = SlotSegment('big', 1);

/// The body slot of [nestedDocument]'s delimiter.
final SlotSegment delimBody = SlotSegment('delim', 0);

MathPosition _root(int offset) => MathPosition(offset: offset);

MathPosition _at(List<SlotSegment> path, int offset) =>
    MathPosition(slotPath: path, offset: offset);

/// Every caret position of [nestedDocument] in linear traversal order.
///
/// Written by hand (not derived from the implementation) so traversal tests
/// are an independent oracle. Moving right from the first entry yields this
/// exact list; moving left from the last entry yields its reverse.
final List<MathPosition> nestedCaretOrder = <MathPosition>[
  _root(0),
  _root(1),
  _at(<SlotSegment>[fNum], 0),
  _at(<SlotSegment>[fNum], 1),
  _at(<SlotSegment>[fDen], 0),
  _at(<SlotSegment>[fDen, rRad], 0),
  _at(<SlotSegment>[fDen, rRad], 1),
  _at(<SlotSegment>[fDen], 1),
  _root(2),
  _at(<SlotSegment>[sSup], 0),
  _at(<SlotSegment>[sSub], 0),
  _at(<SlotSegment>[sSub], 1),
  _root(3),
  _at(<SlotSegment>[bigLower], 0),
  _at(<SlotSegment>[bigUpper], 0),
  _root(4),
  _at(<SlotSegment>[delimBody], 0),
  _root(5),
];
