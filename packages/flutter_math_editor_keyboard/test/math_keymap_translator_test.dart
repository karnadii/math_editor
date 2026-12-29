/// Tests for the pure MathKeyboardLayout -> Keymap translator.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';
import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart';
import 'package:flutter_math_editor_keyboard/src/math_keycap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';

import 'support/engine_rows.dart' show bindingOf, bindingsOf, layerBindings;

MathKeyConfig _config(
  String label, {
  String? semantic,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
}) => MathKeyConfig(
  face: LatexFace(label),
  action: MathKeyControllerAction((_) {}),
  semanticLabel: semantic,
  alternates: alternates,
);

List<KeyBinding> _allKeys(Keymap map) =>
    map.layers.expand(layerBindings).toList();

List<String> _customIds(Keymap map) => _allKeys(map).expand((key) {
  final ids = <String>[];
  void addAction(KeyboardAction action) {
    if (action is NamedCustomAction) {
      final id = action.data?['mathKeyId'];
      if (id is String) ids.add(id);
    }
  }

  addAction(key.action);
  for (final alternate in key.alternates) {
    addAction(alternate.action);
  }
  return ids;
}).toList();

Future<void> _pumpLabel(
  WidgetTester tester,
  KeyLabelBuilder builder, {
  Color color = const Color(0xFF000000),
  double scaleFactor = 1.0,
  bool isUpperCase = false,
}) => tester.pumpWidget(
  MediaQuery(
    data: const MediaQueryData(),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Builder(
        builder: (context) => builder(
          context,
          KeyLabelInfo(
            color: color,
            scaleFactor: scaleFactor,
            isUpperCase: isUpperCase,
          ),
        ),
      ),
    ),
  ),
);

Future<MathKeycap> _builtKeycap(
  WidgetTester tester,
  KeyLabelBuilder builder, {
  Color color = const Color(0xFF000000),
  double scaleFactor = 1.0,
  bool isUpperCase = false,
}) async {
  await _pumpLabel(
    tester,
    builder,
    color: color,
    scaleFactor: scaleFactor,
    isUpperCase: isUpperCase,
  );
  return tester.widget<MathKeycap>(find.byType(MathKeycap));
}

Future<String> _builtLabelText(
  WidgetTester tester,
  KeyLabelBuilder builder, {
  bool isUpperCase = false,
}) async {
  await _pumpLabel(tester, builder, isUpperCase: isUpperCase);
  final keycap = find.byType(MathKeycap);
  if (keycap.evaluate().isNotEmpty) {
    return tester.widget<MathKeycap>(keycap).latex;
  }
  return tester.widget<Text>(find.byType(Text)).data!;
}

void main() {
  group('translateMathLayout', () {
    /// Row index at which a tab declares its pinned tail.
    int tailStart(MathKeyboardTab tab) {
      for (var row = 0; row < tab.rows.length; row++) {
        if (tab.rows[row].any(
          (key) =>
              key.behavior == MathKeyBehavior.backspace ||
              key.behavior == MathKeyBehavior.enter,
        )) {
          return row;
        }
      }
      return tab.rows.length;
    }

    test('standard layout yields one layer per tab, named after the tabs', () {
      final layout = MathKeyboardLayout.standard;
      final translation = translateMathLayout(layout);
      check(translation).isNotNull;
      final map = translation!.keymap;
      // The shipped preset has four tabs.
      check(layout.tabs.length).equals(4);
      check(map.layers.length).equals(layout.tabs.length);
      check(map.layers.map((layer) => layer.name).toList())
          .deepEquals(layout.tabs.map((tab) => tab.label).toList());
      check(map.layers.map((layer) => layer.name).toList())
          .deepEquals(<String>['123', 'f(x)', 'abc', 'αβγ']);
      check(map.defaultLayerName).equals('123');
    });

    test('the layer holds every row and pins the tail below the grid', () {
      final layout = MathKeyboardLayout.standard;
      final translation = translateMathLayout(layout)!;
      for (var tabIndex = 0; tabIndex < layout.tabs.length; tabIndex++) {
        final tab = layout.tabs[tabIndex];
        final rows = translation.rowsByLayer[tab.label]!;
        final start = tailStart(tab);
        check(rows.length).equals(tab.rows.length);
        final tail = translation.pinnedTails[tabIndex];
        check(translation.tailStarts[tabIndex]).equals(start);
        check(tail.length).equals(tab.rows.length - start);
        for (var row = 0; row < tail.length; row++) {
          check(tail[row]).deepEquals(rows[start + row]);
        }
        final engineLayout = translation.keymap.layoutFor(tab.label)!;
        check(engineLayout.pinnedUnits).equals(tail.length.toDouble());
        check(engineLayout.intrinsicUnits)
            .equals((rows.length - tail.length).toDouble());
        // Every source entry is represented: a binding or a gap.
        check(translation.keymap.layer(tab.label)!.bindings.length).equals(
          rows
              .expand((row) => row)
              .where((item) => bindingOf(item) != null)
              .length,
        );
      }
      // The legacy action row stays available for custom layouts with no tail.
      final actions = translation.actionRow;
      check(actions.length).equals(2);
      check(actions[0].action).equals(KeyboardAction.backspace());
      check(actions[1].action).equals(KeyboardAction.enter());
      check(actions[0].semanticLabel).equals('Backspace');
      check(actions[1].semanticLabel).equals('Enter');
      // A plain binding is one row unit wide; the layout carries the width.
      final legacy = translateMathLayout(
        MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'legacy',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[_config('x')],
            ],
          ),
        ]),
      )!;
      check(legacy.pinnedTails.single.single)
          .deepEquals(<Object>[legacy.actionRow[0], legacy.actionRow[1]]);
      check(legacy.keymap.layoutFor('legacy')!.pinnedUnits).equals(1);
    });

    test('identity-keyed maps follow the bindings the layout holds', () {
      final translation = translateMathLayout(MathKeyboardLayout.standard)!;
      for (final entry in translation.keymap.layers) {
        for (final binding in entry.bindings.values) {
          check(
            translation.finderIds.keys.any((key) => identical(key, binding)),
            because: '${entry.name} finder id by identity',
          ).isTrue;
          check(
            translation.roles.keys.any((key) => identical(key, binding)),
            because: '${entry.name} role by identity',
          ).isTrue;
        }
      }

      // A legacy layer's pinned action row is the same two objects in every
      // layer, so one identity-keyed map serves all of them.
      final legacy = translateMathLayout(
        MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'one',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[_config('1')],
            ],
          ),
          MathKeyboardTab(
            label: 'two',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[_config('2')],
            ],
          ),
        ]),
      )!;
      for (final name in <String>['one', 'two']) {
        final bindings = legacy.keymap.layer(name)!.bindings.values;
        check(
          bindings.any((key) => identical(key, legacy.actionRow[0])),
          because: '$name shares the pinned Backspace',
        ).isTrue;
        check(
          bindings.any((key) => identical(key, legacy.actionRow[1])),
          because: '$name shares the pinned Enter',
        ).isTrue;
      }

      // A gap is layout only: it produces no binding and no map entry.
      final withGap = translateMathLayout(
        MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'gap',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[_config('x'), MathKeyConfig.gap()],
            ],
          ),
        ]),
      )!;
      check(withGap.rowsByLayer['gap']!.single.length).equals(2);
      check(withGap.rowsByLayer['gap']!.single.last).isA<RowGap>();
      // One real key plus the two shared action-row keys.
      check(withGap.finderIds.length).equals(3);
    });

    test('every key and popup alternate gets a unique stable dispatch id', () {
      final map = translateMathLayout(MathKeyboardLayout.standard)!.keymap;
      final ids = _customIds(map);
      check(ids, because: 'custom dispatch ids').isNotEmpty;
      check(ids.toSet().length).equals(ids.length);
      check(
        ids.every((id) => id.startsWith('key:') || id.startsWith('alternate:')),
      ).isTrue;
      check(ids).contains('key:123.lparen');
      // Tab 0 row 0 (`(`) carries alternates in the redesigned preset.
      check(ids).contains('alternate:123.lparen:0');
    });

    test('duplicate stable key ids are rejected in debug builds', () {
      MathKeyConfig duplicated(String label) => MathKeyConfig(
        face: LatexFace(label),
        action: MathKeyControllerAction((_) {}),
        semanticLabel: label,
        id: 'duplicate',
      );
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          id: 'mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[duplicated('a')],
            <MathKeyConfig>[duplicated('b')],
          ],
        ),
      ]);
      check(() => translateMathLayout(layout)).throws<AssertionError>();
    });

    test('semantic labels and alternates are preserved', () {
      final layout = MathKeyboardLayout.standard;
      final translation = translateMathLayout(layout)!;
      for (var tabIndex = 0; tabIndex < layout.tabs.length; tabIndex++) {
        final tab = layout.tabs[tabIndex];
        final scrollEnd = tailStart(tab);
        // Scrolling rows live in the layer; the pinned tail lives alongside it.
        final groups = <List<List<RowItem>>>[
          translation.rowsByLayer[tab.label]!.sublist(0, scrollEnd),
          translation.pinnedTails[tabIndex],
        ];
        for (var groupIndex = 0; groupIndex < groups.length; groupIndex++) {
          final group = groups[groupIndex];
          for (var row = 0; row < group.length; row++) {
            final sourceRow = groupIndex == 0 ? row : scrollEnd + row;
            for (var col = 0; col < group[row].length; col++) {
              final config = tab.rows[sourceRow][col];
              final key = bindingOf(group[row][col]);
              if (key == null) {
                check(config.behavior).equals(MathKeyBehavior.gap);
                continue;
              }
              check(key.semanticLabel).equals(config.effectiveSemanticLabel);
              check(key.alternates.length).equals(config.alternates.length);
              for (var j = 0; j < config.alternates.length; j++) {
                check(key.alternates[j].semanticLabel)
                    .equals(config.alternates[j].effectiveSemanticLabel);
              }
            }
          }
        }
      }
    });

    test('the Shift key becomes the one-shot Shift, not a dispatcher id', () {
      final translation = translateMathLayout(MathKeyboardLayout.standard)!;
      // The redesigned presets put Shift in the pinned tail of the shiftable
      // tabs, so look there rather than in a scrolling layer row.
      final abcIndex = translation.layerNames.indexOf('abc');
      final shift = translation.pinnedTails[abcIndex]
          .expand((row) => bindingsOf(row))
          .firstWhere((key) => key.action is ShiftAction);
      check(shift.semanticLabel).equals('Shift');
      check(shift.action is NamedCustomAction).isFalse;
      check(_customIds(translation.keymap).any((id) => id.contains('Shift')))
          .isFalse;
    });

    test('preset navigation keys translate to native repeating arrows', () {
      final translation = translateMathLayout(MathKeyboardLayout.standard)!;
      final definitions = translation.pinnedTails.first.expand((row) => row);
      final actions = <String, KeyboardAction>{
        for (final key in bindingsOf(definitions))
          key.semanticLabel!: key.action,
      };
      check(actions['Left arrow']).equals(KeyboardAction.arrowLeft());
      check(actions['Right arrow']).equals(KeyboardAction.arrowRight());
      check(actions['Up arrow']).equals(KeyboardAction.arrowUp());
      check(actions['Down arrow']).equals(KeyboardAction.arrowDown());
    });

    testWidgets('label builders render MathKeycaps with info forwarded', (
      tester,
    ) async {
      final translation = translateMathLayout(MathKeyboardLayout.standard)!;
      final backspace = translation.actionRow[0];
      final enter = translation.actionRow[1];
      check(backspace.labelBuilder).isNotNull;
      final color = const Color(0xFF112233);
      final cap = await _builtKeycap(
        tester,
        backspace.labelBuilder!,
        color: color,
        scaleFactor: 1.5,
      );
      check(cap.latex).equals(r'\leftarrow');
      check(cap.color).equals(color);
      check(cap.scale).equals(1.5);
      check((await _builtKeycap(tester, enter.labelBuilder!)).latex)
          .equals(r'\downarrow');
    });

    testWidgets('shiftable keys swap labels only in the abc tab', (
      tester,
    ) async {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'abc',
          shiftable: true,
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              _config(
                'q',
                semantic: 'q',
                alternates: <MathKeyConfig>[_config('Q', semantic: 'Q')],
              ),
            ],
            <MathKeyConfig>[
              _config(
                '!',
                semantic: 'Bang',
                alternates: <MathKeyConfig>[_config('?', semantic: '?')],
              ),
            ],
            <MathKeyConfig>[_config('k', semantic: 'k')],
            <MathKeyConfig>[_config('m')],
          ],
        ),
        MathKeyboardTab(
          label: 'Basic',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              _config(
                'n',
                semantic: 'n',
                alternates: <MathKeyConfig>[_config('N', semantic: 'N')],
              ),
            ],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final shiftable = bindingOf(translation.rowsByLayer['abc']![0][0])!;
      check((await _builtLabelText(tester, shiftable.labelBuilder!)))
          .equals('q');
      check(
        (await _builtLabelText(
          tester,
          shiftable.labelBuilder!,
          isUpperCase: true,
        )),
      ).equals('Q');
      check(shiftable.alternates.single.semanticLabel).equals('Q');

      // A long semantic label, no alternates, a null semantic label and a
      // different tab are all non-shiftable.
      final longSemantic = bindingOf(translation.rowsByLayer['abc']![1][0])!;
      check(
        (await _builtLabelText(
          tester,
          longSemantic.labelBuilder!,
          isUpperCase: true,
        )),
      ).equals('!');
      final noAlternates = bindingOf(translation.rowsByLayer['abc']![2][0])!;
      check(
        (await _builtLabelText(
          tester,
          noAlternates.labelBuilder!,
          isUpperCase: true,
        )),
      ).equals('k');
      final nullSemantic = bindingOf(translation.rowsByLayer['abc']![3][0])!;
      check(
        (await _builtLabelText(
          tester,
          nullSemantic.labelBuilder!,
          isUpperCase: true,
        )),
      ).equals('m');
      final otherTab = bindingOf(translation.rowsByLayer['Basic']![0][0])!;
      check(
        (await _builtLabelText(
          tester,
          otherTab.labelBuilder!,
          isUpperCase: true,
        )),
      ).equals('n');
    });

    testWidgets('an abc label without shiftable does not enable Shift', (
      tester,
    ) async {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'abc',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              _config(
                'q',
                semantic: 'q',
                alternates: <MathKeyConfig>[_config('Q', semantic: 'Q')],
              ),
            ],
          ],
        ),
      ]);
      final key = bindingOf(
        translateMathLayout(layout)!.rowsByLayer['abc']![0][0],
      )!;
      check((await _builtLabelText(tester, key.labelBuilder!))).equals('q');
      check(
        (await _builtLabelText(tester, key.labelBuilder!, isUpperCase: true)),
      ).equals('q');
    });

    test('duplicate tab labels get numeric suffixes', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'abc',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[_config('a')],
          ],
        ),
        MathKeyboardTab(
          label: 'abc',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[_config('b')],
          ],
        ),
        MathKeyboardTab(
          label: 'abc',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[_config('c')],
          ],
        ),
      ]);
      final map = translateMathLayout(layout)!.keymap;
      check(map.layers.map((layer) => layer.name).toList())
          .deepEquals(<String>['abc', 'abc (2)', 'abc (3)']);
      check(map.defaultLayerName).equals('abc');
      check(_customIds(map).toSet().length).equals(_customIds(map).length);
    });

    test('an empty layout returns null', () {
      check(translateMathLayout(const MathKeyboardLayout(<MathKeyboardTab>[])))
          .isNull;
    });

    test('a custom one-tab layout translates independently', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[_config('x', semantic: 'x')],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout);
      check(translation).isNotNull;
      final map = translation!.keymap;
      check(map.layers.map((layer) => layer.name).toList())
          .deepEquals(<String>['Mine']);
      check(map.defaultLayerName).equals('Mine');
      check(translation.rowsByLayer['Mine']!.length).equals(1);
      check(_customIds(map)).deepEquals(<String>['key:0.r0c0']);
      final repeated = translateMathLayout(layout)!.keymap;
      check(_customIds(repeated)).deepEquals(<String>['key:0.r0c0']);
    });

    test('two translations do not share a dispatcher', () {
      final layout = MathKeyboardLayout.basic;
      final first = translateMathLayout(layout)!;
      final second = translateMathLayout(layout)!;
      check(identical(first.dispatcher, second.dispatcher)).isFalse;
      check(identical(first.keymap, second.keymap)).isFalse;
    });

    test('the source layout is untouched', () {
      final layout = MathKeyboardLayout.standard;
      final before = layout.tabs
          .map(
            (tab) => tab.rows
                .map((row) => row.map((key) => identityHashCode(key)).toList())
                .toList(),
          )
          .toList();
      final tabIds = layout.tabs.map((tab) => identityHashCode(tab)).toList();
      translateMathLayout(layout);
      translateMathLayout(layout);
      final after = layout.tabs
          .map(
            (tab) => tab.rows
                .map((row) => row.map((key) => identityHashCode(key)).toList())
                .toList(),
          )
          .toList();
      check(after).deepEquals(before);
      check(layout.tabs.map((tab) => identityHashCode(tab)).toList())
          .deepEquals(tabIds);
    });
  });
}
