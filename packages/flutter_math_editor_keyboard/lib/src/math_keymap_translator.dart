/// Pure translation of a [MathKeyboardLayout] into a generic keymap.
///
/// The translator builds a `Keymap` for `flutter_layered_keyboard`
/// and the matching [MathKeyDispatcher], without touching the source layout or
/// any widget state. It takes no theme and no brightness: colours are deliberately **not** baked into `KeyBinding.style`,
/// because the role theme can change at rebuild time (light/dark, custom `ColorScheme`). The widget
/// resolves [MathKeyRole] to a `KeyboardTheme` and hands it to
/// `LayeredKeyboardKey(theme: ...)` at build time, so no per-build `copyWith`
/// and no retranslation on a theme change is needed.
library;

import 'dart:math' as math;

import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        BackspaceAction,
        FloatingSensor,
        KeyAlternate,
        KeyBinding,
        KeyLabelBuilder,
        KeyRole,
        KeyboardAction,
        KeyboardLayer,
        Keymap,
        RowGap,
        RowItem,
        RowSensor,
        RowSpan;

import 'math_key_config.dart'
    show
        IconFace,
        MathKeyBehavior,
        MathKeyCharacterAction,
        MathKeyConfig,
        MathKeyShowTabAction,
        MathKeyShowTextKeyboardAction,
        MathKeyboardLayout,
        MathKeyboardTab,
        TextFace;
import 'math_key_dispatcher.dart' show MathKeyDispatchTarget, MathKeyDispatcher;
import 'math_key_label.dart' show MathKeyLabel, mathKeyMoreHint;
import 'math_key_role_styles.dart' show MathKeyRole;
import 'math_keyboard_controls.dart'
    show
        ControlCut,
        KeyboardControls,
        menuKeySlot,
        menuSensorId,
        stickKeySlot,
        stickSensorId;
import 'math_keycap.dart' show MathKeycap;

/// A keymap together with the dispatcher that runs its custom actions.
final class MathKeymapTranslation {
  /// Creates a translation result.
  const MathKeymapTranslation({
    required this.keymap,
    required this.rowsByLayer,
    required this.dispatcher,
    required this.layerNames,
    required this.keyPaths,
    required this.shiftedLabels,
    required this.moreKeys,
    required this.actionRow,
    required this.roles,
    required this.pinnedTails,
    required this.tailStarts,
    required this.finderIds,
    required this.tooltips,
    required this.pageKeys,
    required this.controlCuts,
    required this.returningLayers,
    required this._layerByTabId,
  });

  /// The keymap to hand to `LayeredKeyboard`.
  ///
  /// Every tab row is here, including the pinned tail, which the engine keeps
  /// below the scrolling grid ([KeyboardLayout.pinnedRoot]). Legacy tabs get
  /// the shared [actionRow] appended as their one pinned row.
  final Keymap keymap;

  /// The rows each layer was built from, gaps included, by layer name.
  ///
  /// The engine keeps only bindings on a layout; this keeps the row structure
  /// the translator produced so the widget and tests can count rows, find a
  /// key's column and read a gap's flex without re-parsing slot ids.
  final Map<String, List<List<RowItem>>> rowsByLayer;

  /// The dispatcher for this keymap's custom action ids.
  final MathKeyDispatcher dispatcher;

  /// Resolved layer names in tab order (duplicates carry numeric suffixes).
  ///
  /// The tab bar uses these to switch layers through the controller while it
  /// keeps showing the original tab labels.
  final List<String> layerNames;

  /// Maps every key binding to its `tab/row/column` finder path.
  ///
  /// Identity-keyed: equal-but-distinct bindings must not share a finder.
  /// Kept for the current widget; the redesign switches to [finderIds].
  final Map<KeyBinding, String> keyPaths;

  /// Uppercase semantic labels for keys whose glyph changes under Shift.
  ///
  /// Identity-keyed, like [keyPaths]. Keys absent from this map keep their
  /// original label.
  final Map<KeyBinding, String> shiftedLabels;

  /// Bindings whose in-label dots need an audible list of alternatives.
  final Set<KeyBinding> moreKeys;

  /// The Backspace and Enter keys, in that order.
  ///
  /// Hosted outside the engine's keymap so they stay visible while the grid
  /// scrolls; the key bindings still carry their `BackspaceAction` and
  /// `EnterAction`, so engine key repeat works on the standalone Backspace.
  /// Kept with today's meaning for the current widget even when a tab
  /// declares its own tail keys.
  final List<KeyBinding> actionRow;

  /// Colour role of every non-gap key binding produced here.
  ///
  /// Identity-keyed. Covers keymap rows, declared pinned tails and the legacy
  /// [actionRow]; neutral unless the layout explicitly chose another role.
  /// This map carries **no colours**: the widget applies the role theme at
  /// build time.
  final Map<KeyBinding, MathKeyRole> roles;

  /// The rows pinned below the scrolling grid, indexed by tab/layer.
  ///
  /// A tab that declares a Backspace or Enter key gets every row from the
  /// first such row down to its last row. A legacy tab gets one row — the
  /// [actionRow]. The same rows are part of [keymap] as the layer's pinned
  /// root; this keeps them readable without walking the layout tree.
  ///
  final List<List<List<RowItem>>> pinnedTails;

  /// The row a tab's declared tail starts at, or -1 for a legacy tab.
  ///
  /// Parallel to [pinnedTails]: a declared tail is a suffix of that tab's
  /// rows, while a legacy tail is the extra [actionRow].
  final List<int> tailStarts;

  /// Stable finder ids of the form `<tabId>.<keyId>`.
  ///
  /// `tabId` is `MathKeyboardTab.id` or the tab index; `keyId` is
  /// `MathKeyConfig.id` or `r<row>c<col>`. Identity-keyed, like [keyPaths].
  final Map<KeyBinding, String> finderIds;

  /// Plain-language tooltips for keys that declare one.
  ///
  /// Identity-keyed, like [finderIds].
  final Map<KeyBinding, String> tooltips;

  /// The layer each page key shows (a key with a [MathKeyShowTabAction]).
  ///
  /// Identity-keyed, like [finderIds]. A key whose tab does not exist is
  /// absent, and does nothing.
  final Map<KeyBinding, String> pageKeys;

  /// What the floating controls take from the keys around them.
  ///
  /// Identity-keyed, like [finderIds].
  final Map<KeyBinding, List<ControlCut>> controlCuts;

  /// The layers that go back after one input ([MathKeyboardTab.returnsAfterInput]).
  final Set<String> returningLayers;

  final Map<String, String> _layerByTabId;

  /// The layer of the tab whose [MathKeyboardTab.id] is [tabId], if any.
  String? layerOfTab(String tabId) => _layerByTabId[tabId];
}

/// Translates [layout] into a keymap and its dispatcher.
///
/// Returns null when the layout has no tabs. Each tab becomes one layer named
/// after the tab; layer identity and every existing finder/id scheme are
/// preserved for layouts that opt into none of the new fields. Translating the
/// same layout twice produces independent dispatchers and never mutates
/// [layout].
MathKeymapTranslation? translateMathLayout(
  MathKeyboardLayout layout, {
  bool templateLongPress = false,
  KeyboardControls controls = KeyboardControls.none,
}) {
  final tabs = layout.tabs;
  if (tabs.isEmpty) return null;

  final usedNames = <String>{};
  final layers = <String, KeyboardLayer>{};
  final rowsByLayer = <String, List<List<RowItem>>>{};
  final layerNames = <String>[];
  final keyPaths = Map<KeyBinding, String>.identity();
  final shiftedLabels = Map<KeyBinding, String>.identity();
  final moreKeys = Set<KeyBinding>.identity();
  final roles = Map<KeyBinding, MathKeyRole>.identity();
  final finderIds = Map<KeyBinding, String>.identity();
  final tooltips = Map<KeyBinding, String>.identity();
  final pageTabIds = Map<KeyBinding, String>.identity();
  final layerByTabId = <String, String>{};
  final returningLayers = <String>{};
  final controlCuts = Map<KeyBinding, List<ControlCut>>.identity();
  final dispatchTargets = <String, MathKeyDispatchTarget>{
    ...controls.dispatchTargets,
  };
  final claimedDispatchIds = <String>{};
  final pinnedTails = <List<List<RowItem>>>[];
  final tailStarts = <int>[];
  final actionRow = <KeyBinding>[
    _actionKey(
      action: KeyboardAction.backspace(),
      latex: r'\leftarrow',
      semanticLabel: 'Backspace',
    ),
    _actionKey(
      action: KeyboardAction.enter(),
      latex: r'\downarrow',
      semanticLabel: 'Enter',
    ),
  ];
  keyPaths[actionRow[0]] = 'action-backspace';
  keyPaths[actionRow[1]] = 'action-enter';
  roles[actionRow[0]] = MathKeyRole.function;
  roles[actionRow[1]] = MathKeyRole.primary;
  finderIds[actionRow[0]] = 'action.backspace';
  finderIds[actionRow[1]] = 'action.enter';
  late String defaultLayerName;

  for (var tabIndex = 0; tabIndex < tabs.length; tabIndex++) {
    final tab = tabs[tabIndex];
    var name = tab.label;
    if (usedNames.contains(name)) {
      var suffix = 2;
      while (usedNames.contains('$name ($suffix)')) {
        suffix++;
      }
      name = '$name ($suffix)';
    }
    usedNames.add(name);
    layerNames.add(name);
    if (tabIndex == 0) defaultLayerName = name;

    final tabId = tab.id ?? '$tabIndex';
    layerByTabId.putIfAbsent(tabId, () => name);
    if (tab.returnsAfterInput) returningLayers.add(name);
    final tailStart = _tailStart(tab);
    final allRows = <List<RowItem>>[];
    final configRows = controls.rowsOf(tab);

    for (var row = 0; row < configRows.length; row++) {
      final items = <RowItem>[];
      for (var col = 0; col < configRows[row].length; col++) {
        final config = configRows[row][col];
        if (identical(config, stickKeySlot) || identical(config, menuKeySlot)) {
          items.add(
            RowSensor(
              identical(config, stickKeySlot) ? stickSensorId : menuSensorId,
              flex: config.flex,
            ),
          );
          continue;
        }
        if (config.behavior == MathKeyBehavior.gap) {
          // A gap is layout, not a key: it has no binding, finder or role.
          items.add(RowGap(flex: config.flex));
          continue;
        }
        final keyId = config.id ?? 'r${row}c$col';
        final finderId = '$tabId.$keyId';
        final dispatchId = 'key:$finderId';
        assert(
          claimedDispatchIds.add(dispatchId),
          'Duplicate math key dispatch id: $dispatchId',
        );
        final shiftable = _isShiftable(tab, config);
        if (config.behavior == MathKeyBehavior.input ||
            config.behavior == MathKeyBehavior.tab) {
          dispatchTargets[dispatchId] = (
            config: config,
            shiftable: shiftable,
            isAlternate: false,
          );
        }
        for (var j = 0; j < config.alternates.length; j++) {
          final alternateId = 'alternate:$finderId:$j';
          assert(
            claimedDispatchIds.add(alternateId),
            'Duplicate math key dispatch id: $alternateId',
          );
          dispatchTargets[alternateId] = (
            config: config.alternates[j],
            shiftable: false,
            isAlternate: true,
          );
        }
        final binding = _translateKey(
          tab: tab,
          config: config,
          finderId: finderId,
          dispatchId: dispatchId,
          templateLongPress: templateLongPress,
        );
        keyPaths[binding] = '$tabIndex-$row-$col';
        finderIds[binding] = finderId;
        if (config.tooltip != null) {
          tooltips[binding] = config.tooltip!;
        }
        roles[binding] = config.role;
        if (config.action case MathKeyShowTabAction(tabId: final target)) {
          pageTabIds[binding] = target;
        }
        if (config.hint == mathKeyMoreHint) moreKeys.add(binding);
        final uppercase = _uppercaseLabel(tab, config);
        if (uppercase != null) shiftedLabels[binding] = uppercase;
        items.add(config.flex == 1.0 ? binding : RowSpan(binding, config.flex));
      }
      allRows.add(items);
    }

    // Every row belongs to the engine keymap. Declared tails keep their rows
    // as the layer's pinned root; a legacy tab gets the shared action row
    // appended as its one pinned row.
    tailStarts.add(tailStart);
    if (tailStart < 0) {
      pinnedTails.add(<List<RowItem>>[actionRow]);
    } else {
      pinnedTails.add(allRows.sublist(tailStart));
    }
    final layerRows = <List<RowItem>>[...allRows, if (tailStart < 0) actionRow];
    final floating = controls.floatingOn(tab, configRows);
    for (final control in floating) {
      for (final MapEntry(key: place, value: cut) in control.keys.entries) {
        final binding = switch (allRows[place.row][place.column]) {
          final KeyBinding key => key,
          RowSpan(binding: final key) => key,
          _ => null,
        };
        if (binding == null) continue;
        controlCuts[binding] = <ControlCut>[...?controlCuts[binding], cut];
      }
    }
    // A floating control cuts the keys of two rows, which the engine allows in
    // one part of the layout only. Then the tail starts below them.
    final lowerRow = KeyboardControls.upperRowOf(allRows.length) + 1;
    layers[name] = KeyboardLayer.rows(
      name,
      layerRows,
      pinnedRowCount: floating.isEmpty
          ? pinnedTails.last.length
          : math.min(pinnedTails.last.length, layerRows.length - lowerRow - 1),
      floatingSensors: <FloatingSensor>[
        for (final control in floating) control.sensor,
      ],
      sensorBindings: controls.bindingsOn(tab),
    );
    rowsByLayer[name] = List<List<RowItem>>.unmodifiable(
      allRows.map(List<RowItem>.unmodifiable),
    );
  }

  return MathKeymapTranslation(
    keymap: Keymap(
      name: 'math',
      layers: List<KeyboardLayer>.unmodifiable(layers.values),
      defaultLayerName: defaultLayerName,
      sensors: controls.sensors,
    ),
    rowsByLayer: Map<String, List<List<RowItem>>>.unmodifiable(rowsByLayer),
    dispatcher: MathKeyDispatcher(dispatchTargets),
    layerNames: layerNames,
    keyPaths: keyPaths,
    shiftedLabels: shiftedLabels,
    moreKeys: moreKeys,
    actionRow: actionRow,
    roles: roles,
    pinnedTails: pinnedTails,
    tailStarts: tailStarts,
    finderIds: finderIds,
    tooltips: tooltips,
    pageKeys: Map<KeyBinding, String>.identity()
      ..addAll(<KeyBinding, String>{
        for (final MapEntry(key: binding, value: tabId) in pageTabIds.entries)
          binding: ?layerByTabId[tabId],
      }),
    controlCuts: controlCuts,
    returningLayers: Set<String>.unmodifiable(returningLayers),
    layerByTabId: Map<String, String>.unmodifiable(layerByTabId),
  );
}

/// [layout] without its keys to the regular keyboard, for a field that cannot
/// hold text.
///
/// The neighbour of a removed key takes its room, so nothing else in the row
/// moves.
MathKeyboardLayout withoutTextKeyboardKeys(MathKeyboardLayout layout) {
  bool isTextKey(MathKeyConfig key) =>
      key.action is MathKeyShowTextKeyboardAction;
  if (!layout.tabs.any((tab) => tab.rows.any((row) => row.any(isTextKey)))) {
    return layout;
  }
  List<MathKeyConfig> filtered(List<MathKeyConfig> row) {
    final result = <MathKeyConfig>[];
    var room = 0.0;
    for (final key in row) {
      if (!isTextKey(key)) {
        result.add(room == 0 ? key : key.copyWith(flex: key.flex + room));
        room = 0;
      } else if (result.isEmpty) {
        room += key.flex;
      } else {
        result.last = result.last.copyWith(flex: result.last.flex + key.flex);
      }
    }
    return List<MathKeyConfig>.unmodifiable(result);
  }

  return MathKeyboardLayout(<MathKeyboardTab>[
    for (final tab in layout.tabs)
      MathKeyboardTab(
        label: tab.label,
        rows: List<List<MathKeyConfig>>.unmodifiable(tab.rows.map(filtered)),
        id: tab.id,
        semanticLabel: tab.semanticLabel,
        shiftable: tab.shiftable,
        returnsAfterInput: tab.returnsAfterInput,
      ),
  ]);
}

/// Index of the first row declaring a Backspace or Enter key, or -1.
int _tailStart(MathKeyboardTab tab) {
  for (var row = 0; row < tab.rows.length; row++) {
    for (final key in tab.rows[row]) {
      if (key.behavior == MathKeyBehavior.backspace ||
          key.behavior == MathKeyBehavior.enter) {
        return row;
      }
    }
  }
  return -1;
}

KeyBinding _actionKey({
  required KeyboardAction action,
  required String latex,
  required String semanticLabel,
}) => KeyBinding(
  action: action,
  // The role theme supplies every colour, so the engine's action-key styling
  // must stay off (the math keyboard styles each role itself).
  role: KeyRole.character,
  labelBuilder: (context, info) =>
      MathKeycap(latex, color: info.color, scale: info.scaleFactor),
  semanticLabel: semanticLabel,
  enableBackspaceWordSwipe: action is! BackspaceAction,
);

/// The face of [MathKeyConfig.shift] when a layout does not choose one.
final _stockShiftFace = const MathKeyConfig.shift().face;

KeyBinding _translateKey({
  required MathKeyboardTab tab,
  required MathKeyConfig config,
  required String finderId,
  required String dispatchId,
  required bool templateLongPress,
}) {
  final behavior = config.behavior;
  final shiftable = _isShiftable(tab, config);
  final shifted =
      config.shifted ??
      (shiftable && config.alternates.isNotEmpty
          ? config.alternates.first
          : null);

  final action = switch (behavior) {
    MathKeyBehavior.gap => KeyboardAction.noop(),
    MathKeyBehavior.backspace => KeyboardAction.backspace(),
    MathKeyBehavior.enter => KeyboardAction.enter(),
    MathKeyBehavior.shift => KeyboardAction.shift(),
    MathKeyBehavior.moveLeft => KeyboardAction.arrowLeft(),
    MathKeyBehavior.moveRight => KeyboardAction.arrowRight(),
    MathKeyBehavior.moveUp => KeyboardAction.arrowUp(),
    MathKeyBehavior.moveDown => KeyboardAction.arrowDown(),
    _ => KeyboardAction.custom(
      'math-key',
      data: <String, Object?>{MathKeyDispatcher.dispatchIdDataKey: dispatchId},
    ),
  };

  final face = config.face;
  // The engine draws the stock Shift arrow, which fills when it is on for one
  // letter and gets a bar under Caps Lock. A host's own face stays its own.
  final drawsShiftArrow =
      behavior == MathKeyBehavior.shift && face == _stockShiftFace;
  final KeyLabelBuilder? labelBuilder =
      behavior == MathKeyBehavior.gap || drawsShiftArrow
      ? null
      : (context, info) => MathKeyLabel(
          config: config,
          shifted: shifted,
          isUpperCase: info.isUpperCase,
          color: info.color,
          scaleFactor: info.scaleFactor,
        );

  final hint = _resolvedHint(config);
  final alternates = <KeyAlternate>[
    for (var j = 0; j < config.alternates.length; j++)
      _translateAlternate(
        finderId: finderId,
        index: j,
        config: config.alternates[j],
        hint: hint,
      ),
  ];

  // A press balloon appears on a plain-text face but not on an
  // icon or KaTeX face. Keys with an explicit showPressPopup keep their choice.
  final plainText =
      behavior == MathKeyBehavior.input &&
      config.action is! MathKeyShowTabAction &&
      config.action is! MathKeyShowTextKeyboardAction &&
      face is TextFace &&
      face.text.isNotEmpty;
  final character = switch (config.action) {
    MathKeyCharacterAction(:final character) => character,
    _ => null,
  };

  return KeyBinding(
    action: action,
    // The role theme supplies every colour, so the engine's action-key styling
    // must stay off (the math keyboard styles each role itself).
    role: KeyRole.character,
    label: (face is TextFace ? face.text : null) ?? character,
    icon: face is IconFace && !drawsShiftArrow ? face.icon : null,
    activeIcon: face is IconFace && !drawsShiftArrow ? face.activeIcon : null,
    labelBuilder: labelBuilder,
    semanticLabel: config.effectiveSemanticLabel,
    alternates: alternates,
    showPressPopup: config.showPressPopup ?? (plainText ? true : null),
    shouldTypeKeyOnReleaseWithoutMoving: alternates.isNotEmpty,
    enableBackspaceWordSwipe: behavior != MathKeyBehavior.backspace,
    // The math engine routes every key through one dispatcher that ignores
    // longPress (alternates are the only long-press behaviour), so a key
    // without alternates must not advertise a long-press action to screen
    // readers. A structure key with a template group does have one when the
    // keyboard hosts a template picker.
    showLongPressSemantics: templateLongPress && config.templateGroup != null,
  );
}

KeyAlternate _translateAlternate({
  required String finderId,
  required int index,
  required MathKeyConfig config,
  required String? hint,
}) => KeyAlternate(
  action: KeyboardAction.custom(
    'math-key-alternate',
    data: <String, Object?>{
      MathKeyDispatcher.dispatchIdDataKey: 'alternate:$finderId:$index',
    },
  ),
  // Setting a label makes the engine draw the corner hint badge. The
  // [mathKeyMoreHint] sentinel instead asks the label widget to draw its own
  // dots row, so no engine badge is emitted for it.
  label:
      index == 0 && hint != null && hint.isNotEmpty && hint != mathKeyMoreHint
      ? hint
      : null,
  labelBuilder: (context, info) => MathKeyLabel(
    config: config,
    color: info.color,
    scaleFactor: info.scaleFactor,
  ),
  semanticLabel: config.effectiveSemanticLabel,
);

/// Resolves the corner hint for [config]: an explicit value (including `''`)
/// wins, otherwise the first alternate's text face or single character.
String? _resolvedHint(MathKeyConfig config) {
  final explicit = config.hint;
  if (explicit != null) return explicit;
  if (config.alternates.isEmpty) return null;
  final first = config.alternates.first;
  final face = first.face;
  if (face is TextFace && face.text.isNotEmpty) return face.text;
  final action = first.action;
  if (action is MathKeyCharacterAction && action.character.length == 1) {
    return action.character;
  }
  return null;
}

/// The spoken label used while Shift is latched, when one exists.
String? _uppercaseLabel(MathKeyboardTab tab, MathKeyConfig config) {
  if (!_isShiftable(tab, config)) return null;
  final shifted = config.shifted;
  if (shifted != null) return shifted.effectiveSemanticLabel;
  if (config.alternates.isEmpty) return null;
  return config.alternates.first.effectiveSemanticLabel;
}

bool _isShiftable(MathKeyboardTab tab, MathKeyConfig config) {
  final tabShiftable = tab.shiftable ?? false;
  if (!tabShiftable) return false;
  if (config.shifted != null) return true;
  return config.alternates.isNotEmpty &&
      (config.semanticLabel?.length ?? 0) == 1;
}
