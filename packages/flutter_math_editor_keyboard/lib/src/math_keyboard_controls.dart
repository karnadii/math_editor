/// The pointing stick and the radial menu: where they sit on the keys and what
/// they do.
///
/// Both come from `flutter_layered_keyboard` and are off until the person turns
/// them on. This library decides which keys they stand between, so it works for
/// any layout, and which keys make room for them.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:meta/meta.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        DirectionBinding,
        FloatingSensor,
        KeyboardAction,
        KeyboardSensor,
        PointingStickSensor,
        RadialMenuBinding,
        RadialMenuItem,
        RadialMenuSensor,
        SensorBinding;

import 'math_key_config.dart'
    show MathKeyBehavior, MathKeyConfig, MathKeyboardTab;
import 'math_key_dispatcher.dart' show MathKeyDispatchTarget, MathKeyDispatcher;
import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_keyboard_preferences.dart'
    show
        MathKeyboardControlPlace,
        MathKeyboardControlSize,
        MathKeyboardPreferences;
import 'math_keyboard_presets.dart'
    show arrowSubstitute, radialMenuFaces, radialMenuKeys;

/// The sensor id of the pointing stick.
const String stickSensorId = 'math-stick';

/// The sensor id of the radial menu.
const String menuSensorId = 'math-menu';

/// Stands in a row for the pointing stick's own key.
final MathKeyConfig stickKeySlot = MathKeyConfig.gap(flex: 2);

/// Stands in a row for the radial menu's own key.
final MathKeyConfig menuKeySlot = MathKeyConfig.gap(flex: 1);

/// How big the keys are drawn, which decides how much room there is between
/// them.
@immutable
final class KeySpace {
  /// Creates the space of keys drawn [width] across.
  const KeySpace({
    required this.width,
    required this.rowPitch,
    this.sf = 1,
    this.textScale = 1,
  });

  /// The width of a whole row.
  final double width;

  /// The height of a row, with the gap to the next one.
  final double rowPitch;

  /// Width scale of the keyboard.
  final double sf;

  /// How much larger than normal the labels are.
  final double textScale;

  @override
  bool operator ==(Object other) =>
      other is KeySpace &&
      other.width == width &&
      other.rowPitch == rowPitch &&
      other.sf == sf &&
      other.textScale == textScale;

  @override
  int get hashCode => Object.hash(width, rowPitch, sf, textScale);
}

/// A control between the keys: which keys, where, and how big.
@immutable
final class FloatingControl {
  const FloatingControl._({
    required this.id,
    required this.size,
    required this.keys,
  });

  /// Its sensor id.
  final String id;

  /// The diameter, as a share of the shorter side of the smallest key it cuts.
  final double size;

  /// The keys it cuts.
  final Map<({int row, int column}), ControlCut> keys;

  /// The engine's description of it.
  FloatingSensor get sensor => FloatingSensor(
    id,
    between: <String>[
      for (final key in keys.keys) 'auto:${key.row}:${key.column}',
    ],
    size: size,
  );
}

/// What a floating control takes from one of the keys around it.
@immutable
final class ControlCut {
  /// Creates the cut of a control whose middle is at [center] of the key.
  const ControlCut({
    required this.center,
    required this.diameter,
    required this.touchDiameter,
    this.labelShift = 0,
    this.coversHint = false,
  });

  /// The middle of the control, as a share of the key's size.
  final Offset center;

  /// How big the control is drawn.
  final double diameter;

  /// How big the control is to a finger.
  ///
  /// Never more than the hole it stands in, so the keys around it lose no
  /// touch.
  final double touchDiameter;

  /// How far the key's label moves down to stay clear of the control.
  final double labelShift;

  /// Whether the control reaches the corner where the key's hint is.
  final bool coversHint;
}

/// The controls that are on, each in a place of its own.
@immutable
final class KeyboardControls {
  /// Creates a set of controls; null leaves one out.
  const KeyboardControls({
    this.stick,
    this.menu,
    this.hasArrowSubstitutes = false,
    this.stickSize = MathKeyboardControlSize.medium,
    this.menuSize = MathKeyboardControlSize.medium,
    this.space = const KeySpace(width: 352, rowPitch: 50),
  });

  /// What [preferences] ask for, on keys as big as [space] says.
  ///
  /// Two controls between the same keys would cover one another, so then the
  /// radial menu gets its own key.
  factory KeyboardControls.of(
    MathKeyboardPreferences preferences, {
    KeySpace? space,
  }) {
    final stick = preferences.showPointingStick
        ? preferences.pointingStickPlace
        : null;
    var menu = preferences.showRadialMenu ? preferences.radialMenuPlace : null;
    if (menu == stick && menu != null) menu = MathKeyboardControlPlace.key;
    bool floats(MathKeyboardControlPlace? place) =>
        place != null && place != MathKeyboardControlPlace.key;
    const none = KeyboardControls();
    return KeyboardControls(
      stick: stick,
      menu: menu,
      hasArrowSubstitutes: stick != null && preferences.replaceArrowKeys,
      stickSize: floats(stick)
          ? preferences.pointingStickSize
          : MathKeyboardControlSize.medium,
      menuSize: floats(menu)
          ? preferences.radialMenuSize
          : MathKeyboardControlSize.medium,
      space: floats(stick) || floats(menu) ? space ?? none.space : none.space,
    );
  }

  /// No control at all.
  static const KeyboardControls none = KeyboardControls();

  /// Where the pointing stick sits, on every tab.
  final MathKeyboardControlPlace? stick;

  /// Where the radial menu sits, on the tabs with letters.
  final MathKeyboardControlPlace? menu;

  /// Whether the arrow keys of the shipped tabs type something else.
  final bool hasArrowSubstitutes;

  /// How big the pointing stick is between the keys.
  final MathKeyboardControlSize stickSize;

  /// How big the radial menu is between the keys.
  final MathKeyboardControlSize menuSize;

  /// The keys the controls stand between.
  final KeySpace space;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KeyboardControls &&
          other.stick == stick &&
          other.menu == menu &&
          other.hasArrowSubstitutes == hasArrowSubstitutes &&
          other.stickSize == stickSize &&
          other.menuSize == menuSize &&
          other.space == space;

  @override
  int get hashCode =>
      Object.hash(stick, menu, hasArrowSubstitutes, stickSize, menuSize, space);

  /// Whether the radial menu is on [tab].
  bool hasMenuOn(MathKeyboardTab tab) =>
      menu != null && (tab.shiftable ?? false);

  /// The rows of [tab] with the keys that make room for the controls gone.
  List<List<MathKeyConfig>> rowsOf(MathKeyboardTab tab) {
    if (tab.rows.isEmpty || stick == null && !hasMenuOn(tab)) return tab.rows;
    final rows = <List<MathKeyConfig>>[
      for (final row in tab.rows) List<MathKeyConfig>.of(row),
    ];
    if (stick == MathKeyboardControlPlace.key) _placeStickKey(rows.last);
    if (hasArrowSubstitutes) {
      for (final row in rows) {
        for (var i = 0; i < row.length; i++) {
          row[i] = arrowSubstitute(tab.id, row[i]) ?? row[i];
        }
      }
    }
    if (hasMenuOn(tab) && menu == MathKeyboardControlPlace.key) {
      _placeMenuKey(rows.last);
    }
    return rows;
  }

  static void _placeStickKey(List<MathKeyConfig> row) {
    bool isSideArrow(MathKeyConfig key) =>
        key.behavior == MathKeyBehavior.moveLeft ||
        key.behavior == MathKeyBehavior.moveRight;
    final at = row.indexWhere(isSideArrow);
    row.removeWhere(isSideArrow);
    row.insert(at < 0 ? _beforeEnter(row) : at, stickKeySlot);
  }

  static void _placeMenuKey(List<MathKeyConfig> row) {
    final power = row.indexWhere((key) => key.id == 'power');
    if (power >= 0) {
      row[power] = menuKeySlot;
      return;
    }
    row.insert(_beforeEnter(row), menuKeySlot);
  }

  static int _beforeEnter(List<MathKeyConfig> row) {
    final enter = row.indexWhere(
      (key) => key.behavior == MathKeyBehavior.enter,
    );
    return enter < 0 ? row.length : enter;
  }

  /// The controls that float between the keys of [rows] on [tab].
  ///
  /// [rows] are those of [rowsOf]. A row counts its gaps, as the engine does.
  List<FloatingControl> floatingOn(
    MathKeyboardTab tab,
    List<List<MathKeyConfig>> rows,
  ) => <FloatingControl>[
    for (final (id, place, size)
        in <(String, MathKeyboardControlPlace?, MathKeyboardControlSize)>[
          (stickSensorId, stick, stickSize),
          (menuSensorId, hasMenuOn(tab) ? menu : null, menuSize),
        ])
      if (_targetOf(place) case final target?)
        ?_floatingAt(id, rows, target, size),
  ];

  /// How far from the left a place is, as a share of the keys' width.
  static double? _targetOf(MathKeyboardControlPlace? place) => switch (place) {
    MathKeyboardControlPlace.middle => 0.5,
    MathKeyboardControlPlace.left => 0.3,
    MathKeyboardControlPlace.right => 0.7,
    _ => null,
  };

  /// The row above a floating control; the next one is below it.
  static int upperRowOf(int rowCount) => (rowCount - 1) ~/ 2;

  /// The control [id] where keys meet nearest to [target] on the border of the
  /// middle rows.
  FloatingControl? _floatingAt(
    String id,
    List<List<MathKeyConfig>> rows,
    double target,
    MathKeyboardControlSize size,
  ) {
    if (rows.length < 2) return null;
    final upper = upperRowOf(rows.length);
    final above = _spansOf(rows[upper]);
    final below = _spansOf(rows[upper + 1]);
    (int, double)? best;
    var bestDistance = double.infinity;
    for (var i = 0; i + 1 < above.length; i++) {
      final x = (above[i].end + above[i + 1].start) / 2;
      // A gap between two groups of keys has room to spare.
      final hasGap = above[i + 1].start - above[i].end > 0.01;
      final distance = (x - target).abs() - (hasGap ? 0.05 : 0);
      if (distance < bestDistance - 1e-9) {
        bestDistance = distance;
        best = (i, x);
      }
    }
    if (best == null || below.isEmpty) return null;
    final (index, x) = best;
    final near = below.where(
      (key) => key.start - 0.02 < x && x < key.end + 0.02,
    );
    final lower = (near.isEmpty ? _closest(below, x) : near).toList();
    Offset on(_Span key, double y) =>
        Offset((x - key.start) / (key.end - key.start), y);
    double widthOf(_Span key) => (key.end - key.start) * space.width;
    final upperKeys = <_Span>[above[index], above[index + 1]];
    final smallestSide = <_Span>[
      ...upperKeys,
      ...lower,
    ].map(widthOf).fold(space.rowPitch, math.min);
    final diameter = _diameterOf(size, smallestSide);
    final touchDiameter = math.min(
      math.max(diameter + 4 * space.sf, _leastTouch),
      diameter + 2 * MathKeyboardMetrics.keyGap(sf: space.sf),
    );
    final radius = diameter / 2;
    return FloatingControl._(
      id: id,
      size: diameter / smallestSide,
      keys: <({int row, int column}), ControlCut>{
        for (final key in upperKeys)
          (row: upper, column: key.column): ControlCut(
            center: on(key, 1),
            diameter: diameter,
            touchDiameter: touchDiameter,
          ),
        for (final key in lower)
          (row: upper + 1, column: key.column): ControlCut(
            center: on(key, 0),
            diameter: diameter,
            touchDiameter: touchDiameter,
            labelShift: (on(key, 0).dx - 0.5).abs() < 0.25
                ? _labelShiftUnder(radius)
                : 0,
            coversHint: _reachesHint(
              radius,
              (1 - on(key, 0).dx) * widthOf(key),
            ),
          ),
      },
    );
  }

  /// The least a finger can hit well.
  static const double _leastTouch = 32;

  /// Half the height of a capital on a key.
  double get _halfLabel => 9 * space.sf * space.textScale;

  /// How far a label straight below a control of [radius] has to move.
  double _labelShiftUnder(double radius) {
    final top = space.rowPitch / 2 - _halfLabel;
    return math.max(0, radius + 2 * space.sf - top);
  }

  /// Whether a control of [radius] reaches the hint in the top right corner of
  /// a key that goes on for [width] to the right of it.
  bool _reachesHint(double radius, double width) {
    final gap = MathKeyboardMetrics.keyGap(sf: space.sf);
    final hint = Offset(width - gap / 2 - 5 * space.sf, gap / 2 + 7 * space.sf);
    return hint.dx > 0 && hint.distance < radius + 4 * space.sf;
  }

  /// How big a control of [size] is drawn between keys whose shorter side is
  /// at least [smallestSide].
  ///
  /// The smaller sizes are shares of the largest one there is room for, so on
  /// narrow keys they still differ.
  double _diameterOf(MathKeyboardControlSize size, double smallestSide) {
    final gap = MathKeyboardMetrics.keyGap(sf: space.sf);
    // Half a gap below the label, and as much as a label can move above it.
    final room = 2 * (space.rowPitch - gap - 2 * _halfLabel - 2 * space.sf);
    // Its hole ends where the next key begins.
    final largest = math.max(
      20 * space.sf,
      math.min(34 * space.sf, math.min(room, smallestSide - gap)),
    );
    return largest *
        switch (size) {
          MathKeyboardControlSize.small => 0.6,
          MathKeyboardControlSize.large => 1,
          _ => 0.8,
        };
  }

  /// The keys on both sides of a gap at [x].
  static Iterable<_Span> _closest(List<_Span> keys, double x) {
    final after = keys.indexWhere((key) => key.start > x);
    return <_Span>[
      if (after != 0) keys[math.max(0, (after < 0 ? keys.length : after) - 1)],
      if (after >= 0) keys[after],
    ];
  }

  static List<_Span> _spansOf(List<MathKeyConfig> row) {
    final total = row.fold<double>(0, (sum, key) => sum + key.flex);
    final spans = <_Span>[];
    var x = 0.0;
    for (final (column, key) in row.indexed) {
      final end = x + key.flex / total;
      if (key.behavior != MathKeyBehavior.gap) {
        spans.add((column: column, start: x, end: end));
      }
      x = end;
    }
    return spans;
  }

  /// The sensors of the engine's keymap.
  Map<String, KeyboardSensor> get sensors => <String, KeyboardSensor>{
    if (stick != null)
      stickSensorId: const PointingStickSensor(semanticLabel: 'Pointing stick'),
    if (menu != null)
      menuSensorId: const RadialMenuSensor(
        semanticLabel: 'Structures',
        radius: 84,
      ),
  };

  /// What the controls on [tab] do.
  Map<String, SensorBinding> bindingsOn(MathKeyboardTab tab) =>
      <String, SensorBinding>{
        if (stick != null) stickSensorId: const DirectionBinding.arrows(),
        if (hasMenuOn(tab)) menuSensorId: _menuBinding,
      };

  static final RadialMenuBinding _menuBinding = RadialMenuBinding(
    <RadialMenuItem>[
      for (final (index, key) in radialMenuKeys.indexed)
        RadialMenuItem(
          action: KeyboardAction.custom(
            'math-key',
            data: <String, Object?>{
              MathKeyDispatcher.dispatchIdDataKey: _menuDispatchId(index),
            },
          ),
          label: radialMenuFaces[index].label,
          icon: radialMenuFaces[index].icon,
          semanticLabel: key.effectiveSemanticLabel,
        ),
    ],
  );

  static String _menuDispatchId(int index) => 'radial:$index';

  /// The dispatch targets of the radial menu's choices.
  Map<String, MathKeyDispatchTarget> get dispatchTargets =>
      <String, MathKeyDispatchTarget>{
        if (menu != null)
          for (final (index, key) in radialMenuKeys.indexed)
            _menuDispatchId(index): (
              config: key,
              shiftable: false,
              isAlternate: false,
            ),
      };
}

/// One key of a row: its place in the row and where it starts and ends.
typedef _Span = ({int column, double start, double end});
