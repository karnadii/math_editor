/// The settings of the pointing stick and the radial menu.
///
/// The bar stands above the live keys, so every choice shows on them at once
/// and can be tried before the bar is closed.
library;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, InkWell, Material, Theme;

import 'math_key_role_styles.dart' show MathKeyRoleStyles, MathKeyStyle;
import 'math_keyboard_controls.dart' show KeyboardControls;
import 'math_keyboard_preferences.dart'
    show
        MathKeyboardControlPlace,
        MathKeyboardControlSize,
        MathKeyboardPreferences;

/// Turns the two controls on and off and places them.
class MathKeyboardControlsBar extends StatelessWidget {
  /// Creates the bar over [preferences].
  const MathKeyboardControlsBar({
    super.key,
    required this.preferences,
    required this.onChanged,
    required this.onClose,
    required this.styles,
    required this.rowHeight,
    this.hasPointingStick = true,
    this.hasRadialMenu = true,
    this.canReplaceArrows = true,
    this.hasLiveKeys = true,
  });

  /// The choices shown as they are now.
  final MathKeyboardPreferences preferences;

  /// Called with the preferences after a choice.
  final ValueChanged<MathKeyboardPreferences> onChanged;

  /// Goes back to the plain keyboard.
  final VoidCallback onClose;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// The height of each row.
  final double rowHeight;

  /// Whether the pointing stick is offered.
  final bool hasPointingStick;

  /// Whether the radial menu is offered.
  final bool hasRadialMenu;

  /// Whether the layout has something to put in place of its arrow keys.
  final bool canReplaceArrows;

  /// Whether the keys show below the bar.
  final bool hasLiveKeys;

  /// How many rows the bar has.
  static int rowCountOf({
    required bool hasPointingStick,
    required bool hasRadialMenu,
    required bool canReplaceArrows,
  }) =>
      1 +
      (hasPointingStick ? 1 : 0) +
      (hasRadialMenu ? 1 : 0) +
      (hasPointingStick || hasRadialMenu ? 1 : 0) +
      (hasPointingStick && canReplaceArrows ? 1 : 0);

  /// Puts the pointing stick at [place]. A radial menu there takes its place.
  void _placeStick(MathKeyboardControlPlace place) {
    final controls = KeyboardControls.of(preferences);
    onChanged(
      preferences.copyWith(
        showPointingStick: true,
        pointingStickPlace: place,
        radialMenuPlace: _afterMove(
          moved: place,
          from: preferences.pointingStickPlace,
          other: controls.menu ?? preferences.radialMenuPlace,
        ),
      ),
    );
  }

  /// Puts the radial menu at [place]. A pointing stick there takes its place.
  void _placeMenu(MathKeyboardControlPlace place) => onChanged(
    preferences.copyWith(
      showRadialMenu: true,
      radialMenuPlace: place,
      pointingStickPlace: _afterMove(
        moved: place,
        from: preferences.radialMenuPlace,
        other: preferences.pointingStickPlace,
      ),
    ),
  );

  /// Where the [other] control goes when one moves [from] its place to [moved].
  static MathKeyboardControlPlace _afterMove({
    required MathKeyboardControlPlace moved,
    required MathKeyboardControlPlace from,
    required MathKeyboardControlPlace other,
  }) {
    // Each has a key of its own, so there the two never meet.
    if (moved != other || moved == MathKeyboardControlPlace.key) return other;
    if (from != moved) return from;
    return MathKeyboardControlPlace.key;
  }

  @override
  Widget build(BuildContext context) {
    final controls = KeyboardControls.of(preferences);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Stick and menu',
      child: Column(
        key: const ValueKey<String>('math-keyboard-controls-bar'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            height: rowHeight,
            child: Row(
              children: <Widget>[
                Semantics(
                  button: true,
                  label: 'Done',
                  onTap: onClose,
                  excludeSemantics: true,
                  child: InkWell(
                    key: const ValueKey<String>('math-keyboard-controls-back'),
                    onTap: onClose,
                    child: SizedBox(
                      width: 44,
                      height: rowHeight,
                      child: Icon(
                        Icons.arrow_back,
                        size: 22,
                        color: styles.headerUtilityColor,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    hasLiveKeys
                        ? 'Try them on the keys below'
                        : 'Stick and menu',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        (Theme.of(context).textTheme.labelLarge ??
                                const TextStyle())
                            .copyWith(color: styles.headerUtilityColor),
                  ),
                ),
              ],
            ),
          ),
          if (hasPointingStick)
            _row(
              id: 'stick',
              label: 'Stick',
              semanticLabel: 'Pointing stick',
              isOn: preferences.showPointingStick,
              onToggle: () => onChanged(
                preferences.copyWith(
                  showPointingStick: !preferences.showPointingStick,
                ),
              ),
              place: controls.stick,
              takenPlace: controls.menu,
              takenBy: 'radial menu',
              onPlace: _placeStick,
            ),
          if (hasRadialMenu)
            _row(
              id: 'menu',
              label: 'Menu',
              semanticLabel: 'Radial menu',
              isOn: preferences.showRadialMenu,
              onToggle: () => onChanged(
                preferences.copyWith(
                  showRadialMenu: !preferences.showRadialMenu,
                ),
              ),
              place: controls.menu,
              takenPlace: controls.stick,
              takenBy: 'pointing stick',
              onPlace: _placeMenu,
            ),
          if (hasPointingStick || hasRadialMenu)
            SizedBox(
              height: rowHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SizedBox(width: 2),
                  if (hasPointingStick)
                    ..._sizes(
                      id: 'stick',
                      label: 'Stick size',
                      semanticLabel: 'Pointing stick size',
                      floats: _floats(controls.stick),
                      size: preferences.pointingStickSize,
                      onSize: (size) => onChanged(
                        preferences.copyWith(pointingStickSize: size),
                      ),
                    ),
                  if (hasPointingStick && hasRadialMenu)
                    const SizedBox(width: 8),
                  if (hasRadialMenu)
                    ..._sizes(
                      id: 'menu',
                      label: 'Menu size',
                      semanticLabel: 'Radial menu size',
                      floats: _floats(controls.menu),
                      size: preferences.radialMenuSize,
                      onSize: (size) =>
                          onChanged(preferences.copyWith(radialMenuSize: size)),
                    ),
                  const SizedBox(width: 2),
                ],
              ),
            ),
          if (hasPointingStick && canReplaceArrows)
            SizedBox(
              height: rowHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SizedBox(width: 2),
                  Expanded(
                    child: _Choice(
                      key: const ValueKey<String>(
                        'math-keyboard-controls-arrows',
                      ),
                      label: 'More keys in place of the arrows',
                      isOn:
                          preferences.showPointingStick &&
                          preferences.replaceArrowKeys,
                      isToggle: true,
                      styles: styles,
                      onTap: preferences.showPointingStick
                          ? () => onChanged(
                              preferences.copyWith(
                                replaceArrowKeys: !preferences.replaceArrowKeys,
                              ),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(width: 2),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static bool _floats(MathKeyboardControlPlace? place) =>
      place != null && place != MathKeyboardControlPlace.key;

  /// The sizes of one control, which only count while it [floats].
  List<Widget> _sizes({
    required String id,
    required String label,
    required String semanticLabel,
    required bool floats,
    required MathKeyboardControlSize size,
    required ValueChanged<MathKeyboardControlSize> onSize,
  }) => <Widget>[
    Expanded(
      flex: 5,
      child: ExcludeSemantics(
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: floats
                      ? styles.headerUtilityColor
                      : styles.disabledForeground,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    for (final (value, name, dot) in _sizeChoices)
      Expanded(
        flex: 3,
        child: _Choice(
          key: ValueKey<String>(
            'math-keyboard-controls-$id-size-${value.name}',
          ),
          label: name,
          semanticLabel: '$semanticLabel, $name',
          dot: dot,
          isOn: floats && value == size,
          styles: styles,
          onTap: floats ? () => onSize(value) : null,
        ),
      ),
  ];

  static const List<(MathKeyboardControlSize, String, double)> _sizeChoices =
      <(MathKeyboardControlSize, String, double)>[
        (MathKeyboardControlSize.small, 'Small', 8),
        (MathKeyboardControlSize.medium, 'Medium', 13),
        (MathKeyboardControlSize.large, 'Large', 18),
      ];

  Widget _row({
    required String id,
    required String label,
    required String semanticLabel,
    required bool isOn,
    required VoidCallback onToggle,
    required MathKeyboardControlPlace? place,
    required MathKeyboardControlPlace? takenPlace,
    required String takenBy,
    required ValueChanged<MathKeyboardControlPlace> onPlace,
  }) => SizedBox(
    height: rowHeight,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(width: 2),
        Expanded(
          flex: 4,
          child: _Choice(
            key: ValueKey<String>('math-keyboard-controls-$id'),
            label: isOn ? '$label on' : '$label off',
            semanticLabel: semanticLabel,
            isOn: isOn,
            isToggle: true,
            styles: styles,
            onTap: onToggle,
          ),
        ),
        const SizedBox(width: 8),
        for (final (value, name) in _places)
          Expanded(
            flex: 3,
            child: _Choice(
              key: ValueKey<String>('math-keyboard-controls-$id-${value.name}'),
              label: name,
              semanticLabel: '$semanticLabel, $name',
              hint: value == takenPlace && value != MathKeyboardControlPlace.key
                  ? 'Swaps places with the $takenBy'
                  : null,
              isTaken:
                  value == takenPlace && value != MathKeyboardControlPlace.key,
              isOn: value == place,
              styles: styles,
              onTap: () => onPlace(value),
            ),
          ),
        const SizedBox(width: 2),
      ],
    ),
  );

  static const List<(MathKeyboardControlPlace, String)> _places =
      <(MathKeyboardControlPlace, String)>[
        (MathKeyboardControlPlace.left, 'Left'),
        (MathKeyboardControlPlace.middle, 'Middle'),
        (MathKeyboardControlPlace.right, 'Right'),
        (MathKeyboardControlPlace.key, 'Own key'),
      ];
}

/// One button of the bar.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.label,
    required this.isOn,
    required this.styles,
    required this.onTap,
    this.semanticLabel,
    this.hint,
    this.isToggle = false,
    this.isTaken = false,
    this.dot,
  });

  final String label;

  /// The diameter of a dot that stands for the [label].
  final double? dot;
  final String? semanticLabel;
  final String? hint;
  final bool isOn;

  /// Whether this turns something on and off instead of being one of several.
  final bool isToggle;

  /// Whether the other control is there now.
  final bool isTaken;
  final MathKeyRoleStyles styles;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final MathKeyStyle style = isOn
        ? styles.active
        : isTaken
        ? styles.function
        : styles.neutral;
    final color = onTap == null ? styles.disabledForeground : style.glyph;
    final radius = BorderRadius.circular(8);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: true,
        enabled: onTap != null,
        toggled: isToggle ? isOn : null,
        selected: isToggle ? null : isOn,
        label: semanticLabel ?? label,
        hint: hint,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: style.fill,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: dot != null
                      ? Container(
                          width: dot,
                          height: dot,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        )
                      : Text(
                          label,
                          maxLines: 1,
                          style:
                              (Theme.of(context).textTheme.labelMedium ??
                                      const TextStyle())
                                  .copyWith(color: color),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
