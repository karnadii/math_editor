import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show CaretNavigation;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

SymbolNode _symbol(String id, String value) =>
    SymbolNode(id: id, value: value, kind: SymbolKind.variable);

EditorState _nestedState({required int innerOffset}) {
  final inner = FractionNode(
    id: 'inner',
    numerator: MathSlot(<MathNode>[_symbol('a', 'a'), _symbol('b', 'b')]),
    denominator: MathSlot(<MathNode>[_symbol('c', 'c'), _symbol('d', 'd')]),
  );
  final outer = FractionNode(
    id: 'outer',
    numerator: MathSlot(<MathNode>[inner]),
    denominator: MathSlot(<MathNode>[_symbol('e', 'e')]),
  );
  return EditorState(
    document: MathDocument(root: MathSlot(<MathNode>[outer])),
    selection: MathSelection.collapsed(
      MathPosition(
        slotPath: const <SlotSegment>[
          SlotSegment('outer', 0),
          SlotSegment('inner', 0),
        ],
        offset: innerOffset,
      ),
    ),
  );
}

EditorState _atInnerDenominatorStart() {
  final state = _nestedState(innerOffset: 2);
  return EditorState(
    document: state.document,
    selection: MathSelection.collapsed(
      MathPosition(
        slotPath: const <SlotSegment>[
          SlotSegment('outer', 0),
          SlotSegment('inner', 1),
        ],
        offset: 0,
      ),
    ),
  );
}

void main() {
  group('CaretNavigation Tab', () {
    test('keeps document-order placeholder jumps', () {
      final document = LatexCodec.decode(r'\frac{a}{}');
      final fraction = document.root.children.single;
      final state = EditorState(
        document: document,
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );

      final next = CaretNavigation.tab(state);

      check(next.document).equals(state.document);
      check(
        next.selection.extent.slotPath,
      ).deepEquals(<SlotSegment>[SlotSegment(fraction.id, 1)]);
      check(next.selection.extent.offset).equals(0);
      check(CaretNavigation.tabWithFocus(state).moveFocusToNextField).isFalse;
    });

    test('exits the innermost structure when no placeholder follows', () {
      final state = _nestedState(innerOffset: 2);

      final next = CaretNavigation.tab(state);

      check(next.document).equals(state.document);
      check(
        next.selection.extent.slotPath,
      ).deepEquals(const <SlotSegment>[SlotSegment('outer', 0)]);
      check(next.selection.extent.offset).equals(1);
      check(CaretNavigation.tabWithFocus(state).moveFocusToNextField).isFalse;
    });

    test('repeated Tab climbs one structure at a time', () {
      final once = CaretNavigation.tab(_nestedState(innerOffset: 2));
      final twice = CaretNavigation.tab(once);

      check(twice.selection.extent).equals(MathPosition(offset: 1));
      check(CaretNavigation.tab(twice)).equals(twice);
      check(CaretNavigation.tabWithFocus(twice).moveFocusToNextField).isTrue;
    });

    test('Shift+Tab jumps back to the previous empty placeholder', () {
      final document = LatexCodec.decode(r'\frac{}{x}');
      final fraction = document.root.children.single as FractionNode;
      final emptyIndex = fraction.slots.indexWhere((slot) => slot.isEmpty);
      final state = EditorState(
        document: document,
        selection: MathSelection.collapsed(MathPosition(offset: 1)),
      );

      final previous = CaretNavigation.shiftTab(state);

      check(
        previous.selection.extent.slotPath,
      ).deepEquals(<SlotSegment>[SlotSegment(fraction.id, emptyIndex)]);
      check(previous.selection.extent.offset).equals(0);
      check(
        CaretNavigation.shiftTabWithFocus(state).moveFocusToNextField,
      ).isFalse;
    });

    test('Shift+Tab exits the innermost structure backwards', () {
      final state = _nestedState(innerOffset: 0);

      final previous = CaretNavigation.shiftTab(state);

      check(
        previous.selection.extent.slotPath,
      ).deepEquals(const <SlotSegment>[SlotSegment('outer', 0)]);
      check(previous.selection.extent.offset).equals(0);
      check(
        CaretNavigation.shiftTabWithFocus(state).moveFocusToNextField,
      ).isFalse;
    });

    test('repeated Shift+Tab climbs one structure at a time', () {
      final once = CaretNavigation.shiftTab(_nestedState(innerOffset: 0));
      final twice = CaretNavigation.shiftTab(once);

      check(twice.selection.extent).equals(MathPosition(offset: 0));
      check(CaretNavigation.shiftTab(twice)).equals(twice);
      check(
        CaretNavigation.shiftTabWithFocus(twice).moveFocusToNextField,
      ).isTrue;
    });

    test('root navigation without a structural move requests focus', () {
      final state = EditorState(
        document: MathDocument(root: MathSlot(<MathNode>[_symbol('x', 'x')])),
        selection: MathSelection.collapsed(MathPosition(offset: 1)),
      );

      check(CaretNavigation.tab(state)).equals(state);
      check(CaretNavigation.tabWithFocus(state).moveFocusToNextField).isTrue;
      check(CaretNavigation.shiftTab(state)).equals(state);
      check(
        CaretNavigation.shiftTabWithFocus(state).moveFocusToNextField,
      ).isTrue;
    });

    test('stale positions are no-ops', () {
      final state = EditorState(
        document: MathDocument(root: MathSlot(<MathNode>[_symbol('x', 'x')])),
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: const <SlotSegment>[SlotSegment('missing', 0)],
            offset: 0,
          ),
        ),
      );

      check(CaretNavigation.tab(state)).equals(state);
      check(CaretNavigation.shiftTab(state)).equals(state);
      check(CaretNavigation.home(state)).equals(state);
      check(CaretNavigation.end(state)).equals(state);
    });
  });

  group('CaretNavigation Home and End', () {
    test('Home reaches the current slot start before moving outward', () {
      final first = CaretNavigation.home(_nestedState(innerOffset: 1));
      check(first.selection.extent.slotPath).deepEquals(const <SlotSegment>[
        SlotSegment('outer', 0),
        SlotSegment('inner', 0),
      ]);
      check(first.selection.extent.offset).equals(0);

      final second = CaretNavigation.home(first);
      check(
        second.selection.extent.slotPath,
      ).deepEquals(const <SlotSegment>[SlotSegment('outer', 0)]);
      check(second.selection.extent.offset).equals(0);

      final third = CaretNavigation.home(second);
      check(third.selection.extent).equals(MathPosition(offset: 0));
    });

    test('End reaches the current slot end before moving outward', () {
      final first = CaretNavigation.end(_atInnerDenominatorStart());
      check(first.selection.extent.slotPath).deepEquals(const <SlotSegment>[
        SlotSegment('outer', 0),
        SlotSegment('inner', 1),
      ]);
      check(first.selection.extent.offset).equals(2);

      final second = CaretNavigation.end(first);
      check(
        second.selection.extent.slotPath,
      ).deepEquals(const <SlotSegment>[SlotSegment('outer', 0)]);
      check(second.selection.extent.offset).equals(1);

      final third = CaretNavigation.end(second);
      check(third.selection.extent).equals(MathPosition(offset: 1));
    });

    test('Home and End extend the selection within the current slot', () {
      final home = CaretNavigation.home(
        _nestedState(innerOffset: 1),
        extend: true,
      );
      check(home.selection.base.offset).equals(1);
      check(home.selection.extent.offset).equals(0);
      check(home.selection.isCollapsed).equals(false);

      final end = CaretNavigation.end(_atInnerDenominatorStart(), extend: true);
      check(end.selection.base.offset).equals(0);
      check(end.selection.extent.offset).equals(2);
      check(end.selection.isCollapsed).equals(false);
    });

    test('Home and End extend with raw cross-slot endpoints', () {
      final homeState = _nestedState(innerOffset: 1);
      final home = CaretNavigation.home(
        EditorState(
          document: homeState.document,
          selection: MathSelection(
            base: MathPosition(offset: 0),
            extent: homeState.selection.extent,
          ),
        ),
        extend: true,
      );
      check(home.selection.base).equals(MathPosition(offset: 0));
      check(home.selection.extent).equals(
        MathPosition(
          slotPath: const <SlotSegment>[
            SlotSegment('outer', 0),
            SlotSegment('inner', 0),
          ],
          offset: 0,
        ),
      );
      check(home.selection.isCollapsed).isFalse;

      final endState = _atInnerDenominatorStart();
      final end = CaretNavigation.end(
        EditorState(
          document: endState.document,
          selection: MathSelection(
            base: MathPosition(offset: 1),
            extent: endState.selection.extent,
          ),
        ),
        extend: true,
      );
      check(end.selection.base).equals(MathPosition(offset: 1));
      check(end.selection.extent).equals(
        MathPosition(
          slotPath: const <SlotSegment>[
            SlotSegment('outer', 0),
            SlotSegment('inner', 1),
          ],
          offset: 2,
        ),
      );
      check(end.selection.isCollapsed).isFalse;
    });

    test('Home and End stop at the root edges', () {
      final state = _nestedState(innerOffset: 1);
      final rootStart = CaretNavigation.home(
        CaretNavigation.home(CaretNavigation.home(state)),
      );
      final rootEnd = CaretNavigation.end(
        CaretNavigation.end(CaretNavigation.end(_atInnerDenominatorStart())),
      );

      check(CaretNavigation.home(rootStart)).equals(rootStart);
      check(CaretNavigation.end(rootEnd)).equals(rootEnd);
      check(rootStart.document).equals(state.document);
      check(rootEnd.document).equals(state.document);
    });
  });
}
