import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart'
    show
        IconFace,
        LatexFace,
        MathKeyAction,
        MathKeyBehavior,
        MathKeyCharacterAction,
        MathKeyConfig,
        MathKeyControllerAction,
        MathKeyFace,
        MathKeyboardLayout,
        MathKeyboardTab,
        TextFace,
        buildLegacyStandardLayout;
import 'package:flutter_math_editor_keyboard/src/math_key_label.dart'
    show mathKeyMoreHint;
import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        ArrowDownAction,
        ArrowLeftAction,
        ArrowRightAction,
        ArrowUpAction,
        BackspaceAction,
        NamedCustomAction,
        EnterAction,
        KeyBinding,
        KeyboardAction,
        LayeredKeyboardController,
        ModifierAction,
        RowGap,
        RowItem,
        RowSpan;

import 'support/engine_rows.dart' show bindingOf, bindingsOf;

MathKeyConfig _legacy(
  String latex, {
  String? semantic,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
}) => MathKeyConfig(
  face: LatexFace(latex),
  action: MathKeyControllerAction((_) {}),
  semanticLabel: semantic,
  alternates: alternates,
);

MathKeyConfig _modern(
  MathKeyFace face, {
  String? id,
  String? hint,
  bool? showPressPopup,
  double flex = 1.0,
  MathKeyConfig? shifted,
  MathKeyRole role = MathKeyRole.neutral,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  MathKeyAction? action,
  String? semanticLabel,
  MathKeyBehavior behavior = MathKeyBehavior.input,
}) => MathKeyConfig(
  face: face,
  action: behavior == MathKeyBehavior.input || behavior == MathKeyBehavior.tab
      ? action ?? MathKeyControllerAction((_) {})
      : null,
  behavior: behavior,
  id: id,
  hint: hint,
  showPressPopup: showPressPopup,
  flex: flex,
  shifted: shifted,
  role: role,
  alternates: alternates,
  semanticLabel: semanticLabel,
);

String _actionName(KeyboardAction action) => switch (action) {
  NamedCustomAction(:final data, :final id) =>
    data?['mathKeyId'] as String? ?? id,
  ModifierAction() => 'modifier',
  BackspaceAction() => 'backspace',
  EnterAction() => 'enter',
  ArrowLeftAction() => 'ArrowLeftAction',
  ArrowRightAction() => 'ArrowRightAction',
  ArrowUpAction() => 'ArrowUpAction',
  ArrowDownAction() => 'ArrowDownAction',
  _ => action.runtimeType.toString(),
};

/// The thousandth weight of [item], mirroring the engine's rounding.
double _flexOf(RowItem item) => switch (item) {
  RowSpan(:final flex) || RowGap(:final flex) => flex,
  _ => 1.0,
};

/// The legacy layout's expected structure under 2.0 explicit semantics,
/// written independently of the translator. Visual compatibility and stable
/// dispatch identities are both pinned here.
String _legacyStructure(MathKeyboardLayout layout) {
  final out = StringBuffer();
  final usedNames = <String>{};
  out.writeln('tabs:${layout.tabs.length}');
  for (var t = 0; t < layout.tabs.length; t++) {
    final tab = layout.tabs[t];
    var name = tab.label;
    if (usedNames.contains(name)) {
      var suffix = 2;
      while (usedNames.contains('$name ($suffix)')) {
        suffix++;
      }
      name = '$name ($suffix)';
    }
    usedNames.add(name);
    out.writeln('layer:$name rows:${tab.rows.length}');
    for (var r = 0; r < tab.rows.length; r++) {
      out.writeln('row:$r keys:${tab.rows[r].length}');
      for (var c = 0; c < tab.rows[r].length; c++) {
        final key = tab.rows[r][c];
        final shiftable =
            (tab.shiftable ?? false) &&
            (key.shifted != null ||
                (key.alternates.isNotEmpty &&
                    (key.semanticLabel?.length ?? 0) == 1));
        final finderId = '${tab.id ?? '$t'}.${key.id ?? 'r${r}c$c'}';
        final character = switch (key.action) {
          MathKeyCharacterAction(:final character) => character,
          _ => null,
        };
        final label = switch (key.face) {
          TextFace(:final text) => text,
          _ => character,
        };
        final icon = switch (key.face) {
          IconFace(:final icon) => icon,
          _ => null,
        };
        final hint = switch (key) {
          MathKeyConfig(hint: final explicit?) => explicit,
          MathKeyConfig(:final alternates) when alternates.isNotEmpty =>
            switch (alternates.first) {
              MathKeyConfig(face: TextFace(:final text)) when text.isNotEmpty =>
                text,
              MathKeyConfig(action: MathKeyCharacterAction(:final character))
                  when character.length == 1 =>
                character,
              _ => null,
            },
          _ => null,
        };
        final action = switch (key.behavior) {
          MathKeyBehavior.shift => 'ShiftAction',
          MathKeyBehavior.backspace => 'backspace',
          MathKeyBehavior.enter => 'enter',
          MathKeyBehavior.gap => 'spacer',
          MathKeyBehavior.moveLeft => 'ArrowLeftAction',
          MathKeyBehavior.moveRight => 'ArrowRightAction',
          MathKeyBehavior.moveUp => 'ArrowUpAction',
          MathKeyBehavior.moveDown => 'ArrowDownAction',
          _ => 'key:$finderId',
        };
        out.writeln(
          'key:$action'
          '|${key.effectiveSemanticLabel}'
          '|alt:${key.alternates.length}'
          '|label:$label|icon:$icon|flex:${key.flex}'
          '|builder:yes|style:null|path:$t-$r-$c'
          '|shift:${shiftable ? (key.shifted ?? key.alternates.first).effectiveSemanticLabel : '-'}',
        );
        for (var a = 0; a < key.alternates.length; a++) {
          out.writeln(
            'alt:alternate:$finderId:$a|${key.alternates[a].effectiveSemanticLabel}'
            '|label:${a == 0 && hint != null && hint.isNotEmpty && hint != mathKeyMoreHint ? hint : null}'
            '|builder:yes',
          );
        }
      }
    }
  }
  out.writeln('action:backspace|Backspace|action-backspace');
  out.writeln('action:enter|Enter|action-enter');
  return out.toString();
}

String _actualStructure(MathKeymapTranslation translation) {
  final out = StringBuffer();
  out.writeln('tabs:${translation.layerNames.length}');
  for (var t = 0; t < translation.layerNames.length; t++) {
    final name = translation.layerNames[t];
    final allRows = translation.rowsByLayer[name]!;
    final tailStart = translation.tailStarts[t];
    final scrollEnd = tailStart < 0 ? allRows.length : tailStart;
    out.writeln('layer:$name rows:$scrollEnd');
    for (var r = 0; r < scrollEnd; r++) {
      out.writeln('row:$r keys:${allRows[r].length}');
      for (var c = 0; c < allRows[r].length; c++) {
        final item = allRows[r][c];
        final key = bindingOf(item);
        if (key == null) {
          out.writeln(
            'key:spacer||alt:0|label:null|icon:null|flex:${_flexOf(item)}'
            '|builder:no|style:null|path:-|shift:-',
          );
          continue;
        }
        out.writeln(
          'key:${_actionName(key.action)}'
          '|${key.semanticLabel}'
          '|alt:${key.alternates.length}'
          '|label:${key.label}|icon:${key.icon}'
          '|flex:${_flexOf(item)}'
          '|builder:${key.labelBuilder == null ? 'no' : 'yes'}'
          '|style:${key.style}'
          '|path:${translation.keyPaths[key]}'
          '|shift:${translation.shiftedLabels[key] ?? '-'}',
        );
        for (final alt in key.alternates) {
          out.writeln(
            'alt:${_actionName(alt.action)}|${alt.semanticLabel}'
            '|label:${alt.label}'
            '|builder:${alt.labelBuilder == null ? 'no' : 'yes'}',
          );
        }
      }
    }
  }
  for (final key in translation.actionRow) {
    out.writeln(
      'action:${_actionName(key.action)}|${key.semanticLabel}'
      '|${translation.keyPaths[key]}',
    );
  }
  return out.toString();
}

MathKeyboardLayout _tailLayout() => MathKeyboardLayout(<MathKeyboardTab>[
  MathKeyboardTab(
    label: '123',
    id: 'num',
    rows: <List<MathKeyConfig>>[
      <MathKeyConfig>[_modern(const TextFace('1'), id: 'one')],
      <MathKeyConfig>[_modern(const TextFace('2'), id: 'two')],
      <MathKeyConfig>[MathKeyConfig.backspace(id: 'backspace')],
      <MathKeyConfig>[MathKeyConfig.enter(id: 'enter')],
    ],
  ),
]);

void main() {
  group('legacy regression', () {
    // Flipped the shipped presets. The legacy visual path is still
    // pinned here using the pre-redesign inventory with explicit 2.0 behavior.
    test('legacy standard layout preserves its visual structure', () {
      final layout = buildLegacyStandardLayout();
      final translation = translateMathLayout(layout)!;
      check(_actualStructure(translation)).equals(_legacyStructure(layout));
    });

    test('legacy basic layout preserves its visual structure', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        buildLegacyStandardLayout().tabs.first,
      ]);
      final translation = translateMathLayout(layout)!;
      check(_actualStructure(translation)).equals(_legacyStructure(layout));
    });

    test('a custom legacy layout keeps the appended action row and paths', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[_legacy('x', semantic: 'x')],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      check(_actualStructure(translation)).equals(_legacyStructure(layout));
      check(translation.pinnedTails.length).equals(1);
      check(translation.pinnedTails.single.single)
          .deepEquals(translation.actionRow);
      check(translation.rowsByLayer['Mine']!.length).equals(1);
    });
  });

  group('additive translator fields', () {
    test('flex and gaps round-trip into the engine definitions', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              _modern(const TextFace('x'), flex: 2.5),
              MathKeyConfig.gap(flex: 0.3),
            ],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final row = translation.rowsByLayer['Mine']!.single;
      check(row.length).equals(2);
      final spanned = row[0] as RowSpan;
      check(spanned.flex).equals(2.5);
      check(spanned.binding.action).isA<NamedCustomAction>();
      final gap = row[1] as RowGap;
      check(gap.flex).equals(0.3);
    });

    test('no definition bakes a role colour into themeOverride', () {
      final translation = translateMathLayout(_tailLayout())!;
      final keys = <KeyBinding>[
        ...translation.keymap.layers.expand((layer) => layer.bindings.values),
        ...bindingsOf(
          translation.pinnedTails.expand((tail) => tail.expand((row) => row)),
        ),
        ...translation.actionRow,
      ];
      check(keys.every((key) => key.style == null)).isTrue;
    });

    test('roles map covers every non-gap key', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              _modern(const TextFace('x'), role: MathKeyRole.function),
              MathKeyConfig.gap(),
              _modern(const TextFace('y')),
            ],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final row = translation.rowsByLayer['Mine']!.single;
      check(translation.roles[bindingOf(row[0])]).equals(MathKeyRole.function);
      check(translation.roles[bindingOf(row[2])]).equals(MathKeyRole.neutral);
      // A gap is a RowGap, not a key, so it cannot have a role entry at all.
      check(row[1]).isA<RowGap>();
    });

    test('icons and active icons are forwarded to the engine', () {
      final key = MathKeyConfig(
        face: const IconFace(
          Icons.arrow_upward,
          activeIcon: Icons.keyboard_capslock,
        ),
        action: MathKeyControllerAction((_) {}),
        semanticLabel: 'Icon key',
      );
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[key],
          ],
        ),
      ]);
      final definition = bindingOf(
        translateMathLayout(layout)!.rowsByLayer['Mine']![0][0],
      )!;
      check(definition.icon).equals(Icons.arrow_upward);
      check(definition.activeIcon).equals(Icons.keyboard_capslock);
      check(definition.label).isNull;
    });

    test('behaviors map to the engine actions', () {
      KeyboardAction actionOf(MathKeyConfig config) {
        final layout = MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'Mine',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[config],
            ],
          ),
        ]);
        return bindingOf(
          translateMathLayout(layout)!.rowsByLayer['Mine']![0][0],
        )!.action;
      }

      check(actionOf(MathKeyConfig.shift()))
          .equals(const KeyboardAction.shift());
      check(actionOf(MathKeyConfig.backspace()))
          .equals(KeyboardAction.backspace());
      check(actionOf(MathKeyConfig.enter())).equals(KeyboardAction.enter());
      check(
        actionOf(
          _modern(const TextFace('←'), behavior: MathKeyBehavior.moveLeft),
        ),
      ).equals(KeyboardAction.arrowLeft());
    });

    test('a tab without tail keys gets the shared action row', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              _modern(const TextFace('←'), behavior: MathKeyBehavior.moveLeft),
              _modern(const LatexFace('x'), semanticLabel: 'x'),
            ],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final row = translation.rowsByLayer['Mine']!.single;
      check(bindingOf(row[0])!.action).equals(KeyboardAction.arrowLeft());
      check(bindingOf(row[1])!.action).isA<NamedCustomAction>();
      check(translation.pinnedTails.single.single)
          .deepEquals(translation.actionRow);
    });

    test('a spoken Shift label alone remains an ordinary custom key', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[_legacy('Shift', semantic: 'Shift')],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final definition = bindingOf(translation.rowsByLayer['Mine']![0][0])!;
      check(definition.action).isA<NamedCustomAction>();
      check((definition.action as NamedCustomAction).data?['mathKeyId'])
          .equals('key:0.r0c0');
    });
  });

  group('gesture and press-balloon policies', () {
    KeyBinding definitionOf(MathKeyConfig key) {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[key],
          ],
        ),
      ]);
      return bindingOf(
        translateMathLayout(layout)!.rowsByLayer['Mine']![0][0],
      )!;
    }

    test(
      'keys with alternates opt into base activation on a still release',
      () {
        final withAlternate = definitionOf(
          _modern(
            const TextFace('a'),
            alternates: <MathKeyConfig>[_modern(const TextFace('A'))],
          ),
        );
        check(withAlternate.shouldTypeKeyOnReleaseWithoutMoving).equals(true);
        check(
          definitionOf(_modern(const TextFace('a')))
              .shouldTypeKeyOnReleaseWithoutMoving,
        ).equals(false);
      },
    );

    test('every translated Backspace disables word-swipe', () {
      final translation = translateMathLayout(_tailLayout())!;
      final declared = bindingOf(translation.pinnedTails.single.first.single)!;
      check(declared.action).isA<BackspaceAction>();
      check(declared.enableBackspaceWordSwipe).equals(false);
      check(translation.actionRow.first.action).isA<BackspaceAction>();
      check(translation.actionRow.first.enableBackspaceWordSwipe).equals(false);
      check(translation.actionRow.last.enableBackspaceWordSwipe).equals(true);
    });

    test('null popup policy follows the effective text face', () {
      check(definitionOf(_modern(const TextFace('x'))).showPressPopup)
          .equals(true);
      check(definitionOf(_modern(const LatexFace(r'\alpha'))).showPressPopup)
          .isNull;
      final icon = MathKeyConfig(
        face: const IconFace(Icons.abc),
        action: MathKeyControllerAction((_) {}),
        semanticLabel: 'Icon key',
      );
      check(definitionOf(icon).showPressPopup).isNull;
    });

    test('explicit popup policy wins over the face fallback', () {
      check(
        definitionOf(_modern(const LatexFace(r'\alpha'), showPressPopup: true))
            .showPressPopup,
      ).equals(true);
      check(
        definitionOf(_modern(const TextFace('x'), showPressPopup: false))
            .showPressPopup,
      ).equals(false);
    });
  });

  group('hint derivation', () {
    MathKeyConfig keyWithAlternate(MathKeyConfig alternate, {String? hint}) =>
        _modern(
          const TextFace('a'),
          hint: hint,
          alternates: <MathKeyConfig>[alternate],
        );

    KeyBinding definitionOf(MathKeyConfig key) {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'abc',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[key],
          ],
        ),
      ]);
      return bindingOf(translateMathLayout(layout)!.rowsByLayer['abc']![0][0])!;
    }

    test('null hint derives from the first alternate labelText', () {
      final key = keyWithAlternate(_modern(const TextFace('A')));
      check(definitionOf(key).alternates.single.label).equals('A');
    });

    test('null hint derives from a single-character alternate character', () {
      final alternate = MathKeyConfig(
        face: const LatexFace('Q'),
        action: const MathKeyCharacterAction('Q'),
      );
      check(definitionOf(keyWithAlternate(alternate)).alternates.single.label)
          .equals('Q');
    });

    test('an empty hint suppresses the engine badge', () {
      final key = keyWithAlternate(_modern(const TextFace('A')), hint: '');
      check(definitionOf(key).alternates.single.label).isNull;
    });

    test('an explicit hint overrides the alternate label', () {
      final key = keyWithAlternate(_modern(const TextFace('A')), hint: 'shift');
      check(definitionOf(key).alternates.single.label).equals('shift');
    });

    test('the more-hint sentinel suppresses the engine badge', () {
      final key = keyWithAlternate(
        _modern(const TextFace('A')),
        hint: mathKeyMoreHint,
      );
      check(definitionOf(key).alternates.single.label).isNull;
    });
  });

  group('pinned tail', () {
    MathKeyboardLayout tailLayoutWithAlternates() =>
        MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'Mine',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[
                _modern(
                  const TextFace('x'),
                  alternates: <MathKeyConfig>[_modern(const TextFace('X'))],
                ),
              ],
              <MathKeyConfig>[
                _modern(
                  const TextFace('y'),
                  alternates: <MathKeyConfig>[_modern(const TextFace('Y'))],
                ),
                MathKeyConfig.backspace(),
              ],
            ],
          ),
        ]);

    test('keys of a pinned row keep their alternates', () {
      final translation = translateMathLayout(tailLayoutWithAlternates())!;
      final tailKey = bindingOf(translation.pinnedTails.single.single.first)!;
      check(tailKey.alternates.length).equals(1);
    });

    test('declared backspace and enter rows are pinned below the grid', () {
      final translation = translateMathLayout(_tailLayout())!;
      final engineLayout = translation.keymap.layoutFor('123')!;
      check(engineLayout.intrinsicUnits).equals(2);
      check(engineLayout.pinnedUnits).equals(2);
      check(translation.pinnedTails.length).equals(1);
      final tail = translation.pinnedTails.single;
      check(tail.length).equals(2);
      check(bindingOf(tail[0].single)!.action)
          .equals(KeyboardAction.backspace());
      check(bindingOf(tail[1].single)!.action).equals(KeyboardAction.enter());
      check(
        bindingsOf(tail.expand((row) => row))
            .every((key) => key.alternates.isEmpty),
      ).isTrue;
      check(translation.keyPaths[bindingOf(tail[0].single)!]).equals('0-2-0');
      check(translation.keyPaths[bindingOf(tail[1].single)!]).equals('0-3-0');
      // The legacy action row keeps today's meaning for the current widget.
      check(translation.actionRow.length).equals(2);
    });

    test(
      'empty keymap rows are accepted by the layer, keymap and controller',
      () {
        final layout = MathKeyboardLayout(<MathKeyboardTab>[
          MathKeyboardTab(
            label: 'tail only',
            rows: <List<MathKeyConfig>>[
              <MathKeyConfig>[MathKeyConfig.backspace()],
              <MathKeyConfig>[MathKeyConfig.enter()],
            ],
          ),
        ]);
        final translation = translateMathLayout(layout)!;
        final engineLayout = translation.keymap.layoutFor('tail only')!;
        check(engineLayout.intrinsicUnits).equals(0);
        check(engineLayout.pinnedUnits).equals(2);
        final controller = LayeredKeyboardController(
          keymap: translation.keymap,
        );
        addTearDown(controller.dispose);
        check(controller.currentLayer.bindings.length).equals(2);
        check(() => controller.switchLayer('tail only')).returnsNormally();
        check(
          () => controller.tapBinding(
            bindingOf(translation.pinnedTails.single.first.single)!,
          ),
        ).returnsNormally();
      },
    );
  });

  group('stable finder ids', () {
    test('tab and key ids form <tabId>.<keyId>', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Numbers',
          id: 'num',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[_modern(const TextFace('7'), id: 'digit-7')],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final key = bindingOf(translation.rowsByLayer['Numbers']![0][0])!;
      check(translation.finderIds[key]).equals('num.digit-7');
      check(translation.keyPaths[key]).equals('0-0-0');
    });

    test('missing ids fall back to tab index and row/column', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'Mine',
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              _modern(const LatexFace('a')),
              _modern(const LatexFace('b')),
            ],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final row = translation.rowsByLayer['Mine']!.single;
      check(translation.finderIds[bindingOf(row[1])]).equals('0.r0c1');
    });

    test('shifted config supplies the upper-case semantic label', () {
      final layout = MathKeyboardLayout(<MathKeyboardTab>[
        MathKeyboardTab(
          label: 'abc',
          shiftable: true,
          rows: <List<MathKeyConfig>>[
            <MathKeyConfig>[
              _modern(
                const TextFace('a'),
                shifted: MathKeyConfig(
                  face: const TextFace('A'),
                  action: MathKeyControllerAction((_) {}),
                  semanticLabel: 'Capital A',
                ),
              ),
            ],
          ],
        ),
      ]);
      final translation = translateMathLayout(layout)!;
      final key = bindingOf(translation.rowsByLayer['abc']![0][0])!;
      check(translation.shiftedLabels[key]).equals('Capital A');
    });
  });
}
