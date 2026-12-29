/// The panels that take the place of the keys (options and languages), and the
/// one-handed layout.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show KeyboardLanguage;
import 'package:material_ui/material_ui.dart'
    show Icons, InkWell, Material, MaterialType, Theme;

import 'math_key_role_styles.dart' show MathKeyRoleStyles;
import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_keyboard_preferences.dart'
    show MathKeyboardHand, MathKeyboardOption, MathKeyboardPreferences;

/// The options panel, shown in place of the keys like a stock keyboard's menu.
class MathKeyboardOptions extends StatelessWidget {
  /// Creates the panel over [preferences].
  const MathKeyboardOptions({
    super.key,
    required this.preferences,
    required this.isHapticFeedbackOn,
    required this.onChanged,
    required this.onClose,
    required this.styles,
    required this.sf,
    this.hiddenOptions = const <MathKeyboardOption>{},
    this.onSwitchToDeviceKeyboard,
    this.onEditing,
    this.onClipboard,
    this.onLanguages,
    this.onControls,
  });

  /// The choices shown as they are now.
  final MathKeyboardPreferences preferences;

  /// Whether keys vibrate now, with the platform's default resolved.
  final bool isHapticFeedbackOn;

  /// Called with the preferences after a choice.
  final ValueChanged<MathKeyboardPreferences> onChanged;

  /// Goes back to the keys.
  final VoidCallback onClose;

  /// Switches to the phone's keyboard; the choice is hidden when null.
  final VoidCallback? onSwitchToDeviceKeyboard;

  /// The choices the app keeps to itself.
  final Set<MathKeyboardOption> hiddenOptions;

  /// Shows the panel for the caret and the selection; hidden when null.
  final VoidCallback? onEditing;

  /// Shows what was copied last; hidden when null.
  final VoidCallback? onClipboard;

  /// Shows the settings of the pointing stick and the radial menu; hidden when
  /// null.
  final VoidCallback? onControls;

  /// Shows the languages of the regular keyboard; the choice is hidden when
  /// null. Holding the spacebar shows them too, but not everyone can hold it.
  final VoidCallback? onLanguages;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// Width scale of the keyboard.
  final double sf;

  @override
  Widget build(BuildContext context) {
    void chooseHand(MathKeyboardHand hand) {
      onChanged(
        preferences.copyWith(
          hand: preferences.hand == hand ? MathKeyboardHand.both : hand,
        ),
      );
      onClose();
    }

    final tiles = <Widget>[
      _tile(
        id: 'back',
        icon: Icons.arrow_back,
        label: 'Back to keys',
        onTap: onClose,
      ),
      if (onSwitchToDeviceKeyboard case final onSwitch?)
        _tile(
          id: 'device',
          icon: Icons.keyboard,
          label: 'Phone keyboard',
          onTap: () {
            onClose();
            onSwitch();
          },
        ),
      if (onEditing case final onEditing?
          when _offers(MathKeyboardOption.textEditing))
        _tile(
          id: 'editing',
          icon: Icons.open_with,
          label: 'Text editing',
          onTap: onEditing,
        ),
      if (onClipboard case final onClipboard?
          when _offers(MathKeyboardOption.clipboard))
        _tile(
          id: 'clipboard',
          icon: Icons.content_paste,
          label: 'Clipboard',
          onTap: onClipboard,
        ),
      if (onControls case final onControls?
          when _offers(MathKeyboardOption.pointingStick) ||
              _offers(MathKeyboardOption.radialMenu))
        _tile(
          id: 'controls',
          icon: Icons.control_camera,
          label: 'Stick and menu',
          onTap: onControls,
        ),
      if (onLanguages case final onLanguages?
          when _offers(MathKeyboardOption.languages))
        _tile(
          id: 'languages',
          icon: Icons.language,
          label: 'Languages',
          onTap: onLanguages,
        ),
      if (_offers(MathKeyboardOption.hand)) ...<Widget>[
        _tile(
          id: 'left',
          icon: Icons.align_horizontal_left,
          label: 'Left hand',
          isOn: preferences.hand == MathKeyboardHand.left,
          onTap: () => chooseHand(MathKeyboardHand.left),
        ),
        _tile(
          id: 'right',
          icon: Icons.align_horizontal_right,
          label: 'Right hand',
          isOn: preferences.hand == MathKeyboardHand.right,
          onTap: () => chooseHand(MathKeyboardHand.right),
        ),
      ],
      if (_offers(MathKeyboardOption.hapticFeedback))
        _tile(
          id: 'haptics',
          icon: Icons.vibration,
          label: 'Vibration',
          isOn: isHapticFeedbackOn,
          onTap: () => onChanged(
            preferences.copyWith(enableHapticFeedback: !isHapticFeedbackOn),
          ),
        ),
      if (_offers(MathKeyboardOption.sounds))
        _tile(
          id: 'sounds',
          icon: Icons.volume_up_outlined,
          label: 'Key sounds',
          isOn: preferences.enableSounds,
          onTap: () => onChanged(
            preferences.copyWith(enableSounds: !preferences.enableSounds),
          ),
        ),
    ];
    return _PanelGrid(
      key: const ValueKey<String>('math-keyboard-options-panel'),
      tiles: tiles,
    );
  }

  bool _offers(MathKeyboardOption option) => !hiddenOptions.contains(option);

  Widget _tile({
    required String id,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool? isOn,
  }) => _PanelTile(
    key: ValueKey<String>('math-keyboard-option-$id'),
    top: (color) => Icon(icon, size: 22 * sf, color: color),
    label: label,
    isOn: isOn,
    styles: styles,
    onTap: onTap,
  );
}

/// The languages of the regular keyboard, shown in place of the keys.
class MathKeyboardLanguagePanel extends StatelessWidget {
  /// Creates a panel over [languages], with [selectedId] marked.
  const MathKeyboardLanguagePanel({
    super.key,
    required this.languages,
    required this.selectedId,
    required this.onSelected,
    required this.onClose,
    required this.styles,
    required this.sf,
  });

  /// The languages to choose from.
  final List<KeyboardLanguage> languages;

  /// The id of the language the keyboard types now.
  final String selectedId;

  /// Called with the id of the language that was picked.
  final ValueChanged<String> onSelected;

  /// Goes back to the keys without a choice.
  final VoidCallback onClose;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// Width scale of the keyboard.
  final double sf;

  @override
  Widget build(BuildContext context) => _PanelGrid(
    key: const ValueKey<String>('math-keyboard-languages-panel'),
    tiles: <Widget>[
      _PanelTile(
        key: const ValueKey<String>('math-keyboard-languages-back'),
        top: (color) => Icon(Icons.arrow_back, size: 22 * sf, color: color),
        label: 'Back to keys',
        styles: styles,
        onTap: onClose,
      ),
      for (final language in languages)
        _PanelTile(
          key: ValueKey<String>('math-keyboard-language-${language.id}'),
          // The name in its own script first: who reads the language finds it.
          top: (color) => SizedBox(
            height: 22 * sf,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                language.nativeName ?? language.name,
                maxLines: 1,
                style: TextStyle(fontSize: 16 * sf, color: color),
              ),
            ),
          ),
          label: switch (language.nativeName) {
            null => language.id.toUpperCase(),
            final native when native == language.name =>
              language.id.toUpperCase(),
            _ => language.name,
          },
          semanticLabel: language.name,
          isOn: language.id == selectedId,
          styles: styles,
          onTap: () => onSelected(language.id),
        ),
    ],
  );
}

/// Tiles in as many columns as fit, scrolling when there are many.
class _PanelGrid extends StatelessWidget {
  const _PanelGrid({super.key, required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = math.max(2, (constraints.maxWidth / 110).floor());
          return Wrap(
            children: <Widget>[
              for (final tile in tiles)
                SizedBox(width: constraints.maxWidth / columns, child: tile),
            ],
          );
        },
      ),
    ),
  );
}

/// One choice of a panel: something to recognise it by, and its name.
class _PanelTile extends StatelessWidget {
  const _PanelTile({
    super.key,
    required this.top,
    required this.label,
    required this.styles,
    required this.onTap,
    this.semanticLabel,
    this.isOn,
  });

  /// Builds what stands above [label], in the given colour.
  final Widget Function(Color color) top;
  final String label;

  /// What a screen reader says; null says [label].
  final String? semanticLabel;
  final MathKeyRoleStyles styles;
  final VoidCallback onTap;
  final bool? isOn;

  @override
  Widget build(BuildContext context) {
    final style = isOn ?? false ? styles.active : styles.neutral;
    final radius = BorderRadius.circular(MathKeyboardMetrics.baseRadius);
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Semantics(
        button: true,
        toggled: isOn,
        label: semanticLabel ?? label,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: style.fill,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  top(style.glyph),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style:
                          (Theme.of(context).textTheme.labelMedium ??
                                  const TextStyle())
                              .copyWith(color: style.glyph),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Narrows the keys towards one edge, with a strip to undo or mirror it.
class OneHandedKeys extends StatelessWidget {
  /// Places [child] for [hand].
  const OneHandedKeys({
    super.key,
    required this.hand,
    required this.onHandChanged,
    required this.styles,
    required this.sf,
    required this.child,
  });

  /// The edge the keys sit at, or both for the whole width.
  final MathKeyboardHand hand;

  /// Called by the strip's buttons.
  final ValueChanged<MathKeyboardHand> onHandChanged;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// Width scale of the keyboard.
  final double sf;

  /// The keys.
  final Widget child;

  /// The share of a phone's width the keys keep.
  static const double _widthShare = 0.85;

  /// The widest the keys get: what a thumb reaches.
  static const double _maxKeysWidth = 360;

  /// How wide the keys are for [hand] where [available] is there.
  static double widthOf(MathKeyboardHand hand, double available) =>
      hand == MathKeyboardHand.both
      ? available
      : math.min(_maxKeysWidth, available * _widthShare);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final isLeft = hand == MathKeyboardHand.left;
      final isNarrow = hand != MathKeyboardHand.both;
      final width = widthOf(hand, constraints.maxWidth);
      final keys = SizedBox(
        key: const ValueKey<String>('math-keyboard-keys'),
        width: width,
        child: child,
      );
      // The keys keep their place in the tree, so a word being composed and a
      // pressed key survive the change.
      return Stack(
        children: <Widget>[
          Positioned(
            top: 0,
            bottom: 0,
            left: isNarrow && !isLeft ? constraints.maxWidth - width : 0,
            child: keys,
          ),
          if (isNarrow)
            Positioned(
              top: 0,
              bottom: 0,
              left: isLeft ? width : 0,
              right: isLeft ? 0 : width,
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: <Widget>[
                    _button(
                      id: 'mirror',
                      icon: isLeft ? Icons.chevron_right : Icons.chevron_left,
                      label: isLeft
                          ? 'Move keys to the right'
                          : 'Move keys to the left',
                      onTap: () => onHandChanged(
                        isLeft ? MathKeyboardHand.right : MathKeyboardHand.left,
                      ),
                    ),
                    _button(
                      id: 'expand',
                      icon: Icons.open_in_full,
                      label: 'Full width',
                      onTap: () => onHandChanged(MathKeyboardHand.both),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _button({
    required String id,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: InkWell(
      key: ValueKey<String>('math-keyboard-one-handed-$id'),
      onTap: onTap,
      child: SizedBox(
        width: double.infinity,
        height: 56,
        child: Icon(icon, size: 22 * sf, color: styles.headerUtilityColor),
      ),
    ),
  );
}
