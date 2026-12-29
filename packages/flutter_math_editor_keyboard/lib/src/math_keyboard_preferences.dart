/// What a person chose on the keyboard itself, in one value an app can save.
library;

import 'package:flutter/foundation.dart' show immutable;

/// Where the keys sit on a phone held in one hand.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathKeyboardHand {
  const MathKeyboardHand._(this.name);

  /// Across the whole width.
  static const MathKeyboardHand both = MathKeyboardHand._('both');

  /// Narrower, against the left edge.
  static const MathKeyboardHand left = MathKeyboardHand._('left');

  /// Narrower, against the right edge.
  static const MathKeyboardHand right = MathKeyboardHand._('right');

  /// Every value of this release, in display order. The list can grow.
  static const List<MathKeyboardHand> values = <MathKeyboardHand>[
    both,
    left,
    right,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathKeyboardHand.$name';
}

/// Where the pointing stick or the radial menu sits on the keyboard.
///
/// Every place is relative to the keys, so it moves with them in the
/// one-handed layouts and is the same on every tab.
///
/// A class with constants rather than an enum: a later release can add a
/// place without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathKeyboardControlPlace {
  const MathKeyboardControlPlace._(this.name);

  /// Between the keys in the middle: under `g` and `h` on the letters.
  static const MathKeyboardControlPlace middle = MathKeyboardControlPlace._(
    'middle',
  );

  /// Between the keys on the left, for the left thumb.
  static const MathKeyboardControlPlace left = MathKeyboardControlPlace._(
    'left',
  );

  /// Between the keys on the right, for the right thumb.
  static const MathKeyboardControlPlace right = MathKeyboardControlPlace._(
    'right',
  );

  /// A key of its own in the bottom row.
  ///
  /// The pointing stick takes the place of the left and right arrows there, and
  /// the radial menu that of the power key, which is one of its choices.
  static const MathKeyboardControlPlace key = MathKeyboardControlPlace._('key');

  /// Every value of this release, in display order. The list can grow.
  static const List<MathKeyboardControlPlace> values =
      <MathKeyboardControlPlace>[middle, left, right, key];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathKeyboardControlPlace.$name';
}

/// How big the pointing stick or the radial menu is between the keys.
///
/// It has no effect at [MathKeyboardControlPlace.key], where the key sets the
/// size.
///
/// A class with constants rather than an enum: a later release can add a
/// size without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathKeyboardControlSize {
  const MathKeyboardControlSize._(this.name);

  /// Leaves the keys around it nearly whole.
  static const MathKeyboardControlSize small = MathKeyboardControlSize._(
    'small',
  );

  /// The default.
  static const MathKeyboardControlSize medium = MathKeyboardControlSize._(
    'medium',
  );

  /// The easiest to hit.
  static const MathKeyboardControlSize large = MathKeyboardControlSize._(
    'large',
  );

  /// Every value of this release, in display order. The list can grow.
  static const List<MathKeyboardControlSize> values = <MathKeyboardControlSize>[
    small,
    medium,
    large,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathKeyboardControlSize.$name';
}

/// One thing the options panel of the keyboard offers.
///
/// Name the ones a person should not see in `MathKeyboard.hiddenOptions`. What
/// the app set for them in [MathKeyboardPreferences] still counts.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathKeyboardOption {
  const MathKeyboardOption._(this.name);

  /// The buttons that move the caret, select, copy and paste.
  static const MathKeyboardOption textEditing = MathKeyboardOption._(
    'textEditing',
  );

  /// The formulas that were copied last.
  static const MathKeyboardOption clipboard = MathKeyboardOption._('clipboard');

  /// The languages of the regular keyboard.
  static const MathKeyboardOption languages = MathKeyboardOption._('languages');

  /// The one-handed layouts.
  static const MathKeyboardOption hand = MathKeyboardOption._('hand');

  /// The pointing stick, where it sits and how big it is.
  static const MathKeyboardOption pointingStick = MathKeyboardOption._(
    'pointingStick',
  );

  /// The radial menu, where it sits and how big it is.
  static const MathKeyboardOption radialMenu = MathKeyboardOption._(
    'radialMenu',
  );

  /// Vibration.
  static const MathKeyboardOption hapticFeedback = MathKeyboardOption._(
    'hapticFeedback',
  );

  /// Key sounds.
  static const MathKeyboardOption sounds = MathKeyboardOption._('sounds');

  /// Every value of this release, in display order. The list can grow.
  static const List<MathKeyboardOption> values = <MathKeyboardOption>[
    textEditing,
    clipboard,
    languages,
    hand,
    pointingStick,
    radialMenu,
    hapticFeedback,
    sounds,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathKeyboardOption.$name';
}

/// The choices a person makes on the keyboard: which keyboard to type with,
/// which hand holds the phone, the language of the regular keyboard, what a key
/// press feels and sounds like, and the extra controls between the keys.
///
/// `MathKeyboardViewInsets` keeps them while it is mounted and reports every
/// change to `onPreferencesChanged`. Save the value there and pass it back as
/// `preferences` on the next start:
///
/// ```dart
/// MathKeyboardViewInsets(
///   preferences: MathKeyboardPreferences.fromJson(saved),
///   onPreferencesChanged: (value) => save(value.toJson()),
///   child: child,
/// )
/// ```
@immutable
final class MathKeyboardPreferences {
  /// Creates preferences; every one left out keeps its default.
  const MathKeyboardPreferences({
    this.useDeviceKeyboard = false,
    this.hand = MathKeyboardHand.both,
    this.textLanguage,
    this.enableHapticFeedback,
    this.enableSounds = false,
    this.showPointingStick = false,
    this.pointingStickPlace = MathKeyboardControlPlace.middle,
    this.pointingStickSize = MathKeyboardControlSize.medium,
    this.replaceArrowKeys = false,
    this.showRadialMenu = false,
    this.radialMenuPlace = MathKeyboardControlPlace.key,
    this.radialMenuSize = MathKeyboardControlSize.medium,
  });

  /// Restores what [toJson] saved.
  ///
  /// Anything missing or unknown keeps its default, so a value saved by a
  /// newer or older version still loads.
  factory MathKeyboardPreferences.fromJson(Map<String, Object?> json) {
    final hand = json['hand'];
    final textLanguage = json['textLanguage'];
    final haptics = json['enableHapticFeedback'];
    return MathKeyboardPreferences(
      useDeviceKeyboard: json['useDeviceKeyboard'] == true,
      hand: MathKeyboardHand.values.firstWhere(
        (value) => value.name == hand,
        orElse: () => MathKeyboardHand.both,
      ),
      textLanguage: textLanguage is String ? textLanguage : null,
      enableHapticFeedback: haptics is bool ? haptics : null,
      enableSounds: json['enableSounds'] == true,
      showPointingStick: json['showPointingStick'] == true,
      pointingStickPlace: _placeFrom(
        json['pointingStickPlace'],
        MathKeyboardControlPlace.middle,
      ),
      pointingStickSize: _sizeFrom(json['pointingStickSize']),
      replaceArrowKeys: json['replaceArrowKeys'] == true,
      showRadialMenu: json['showRadialMenu'] == true,
      radialMenuPlace: _placeFrom(
        json['radialMenuPlace'],
        MathKeyboardControlPlace.key,
      ),
      radialMenuSize: _sizeFrom(json['radialMenuSize']),
    );
  }

  static MathKeyboardControlPlace _placeFrom(
    Object? name,
    MathKeyboardControlPlace fallback,
  ) => MathKeyboardControlPlace.values.firstWhere(
    (value) => value.name == name,
    orElse: () => fallback,
  );

  static MathKeyboardControlSize _sizeFrom(Object? name) =>
      MathKeyboardControlSize.values.firstWhere(
        (value) => value.name == name,
        orElse: () => MathKeyboardControlSize.medium,
      );

  /// Whether math fields open the phone's own keyboard, such as Gboard.
  ///
  /// A strip above it leads back to the math keyboard.
  final bool useDeviceKeyboard;

  /// Which side the keys sit on.
  final MathKeyboardHand hand;

  /// The language of the regular keyboard, as a language code such as `id`.
  ///
  /// Null uses the first of the languages the keyboard offers.
  final String? textLanguage;

  /// Whether a key press vibrates. Null follows the platform.
  final bool? enableHapticFeedback;

  /// Whether a key press plays the system's key click.
  final bool enableSounds;

  /// Whether a pointing stick moves the caret in four directions.
  ///
  /// It is a small round control on every math tab: push it and hold, further
  /// for more speed.
  final bool showPointingStick;

  /// Where the pointing stick sits.
  final MathKeyboardControlPlace pointingStickPlace;

  /// How big the pointing stick is between the keys.
  final MathKeyboardControlSize pointingStickSize;

  /// Whether the arrow keys type something else while the pointing stick shows.
  ///
  /// Only the shipped layouts have keys to put there. It does nothing without
  /// [showPointingStick], so the caret can always be moved.
  final bool replaceArrowKeys;

  /// Whether the letter tabs have a radial menu: a flick to a side adds a root,
  /// a fraction, a power or a subscript.
  final bool showRadialMenu;

  /// Where the radial menu sits.
  ///
  /// Where it would share a place with the pointing stick, it gets
  /// [MathKeyboardControlPlace.key].
  final MathKeyboardControlPlace radialMenuPlace;

  /// How big the button of the radial menu is between the keys.
  final MathKeyboardControlSize radialMenuSize;

  static const Object _unset = Object();

  /// A copy with the given preferences replaced.
  ///
  /// Pass null for [textLanguage] or [enableHapticFeedback] to go back to the
  /// automatic choice.
  MathKeyboardPreferences copyWith({
    bool? useDeviceKeyboard,
    MathKeyboardHand? hand,
    Object? textLanguage = _unset,
    Object? enableHapticFeedback = _unset,
    bool? enableSounds,
    bool? showPointingStick,
    MathKeyboardControlPlace? pointingStickPlace,
    MathKeyboardControlSize? pointingStickSize,
    bool? replaceArrowKeys,
    bool? showRadialMenu,
    MathKeyboardControlPlace? radialMenuPlace,
    MathKeyboardControlSize? radialMenuSize,
  }) => MathKeyboardPreferences(
    useDeviceKeyboard: useDeviceKeyboard ?? this.useDeviceKeyboard,
    hand: hand ?? this.hand,
    textLanguage: identical(textLanguage, _unset)
        ? this.textLanguage
        : textLanguage as String?,
    enableHapticFeedback: identical(enableHapticFeedback, _unset)
        ? this.enableHapticFeedback
        : enableHapticFeedback as bool?,
    enableSounds: enableSounds ?? this.enableSounds,
    showPointingStick: showPointingStick ?? this.showPointingStick,
    pointingStickPlace: pointingStickPlace ?? this.pointingStickPlace,
    pointingStickSize: pointingStickSize ?? this.pointingStickSize,
    replaceArrowKeys: replaceArrowKeys ?? this.replaceArrowKeys,
    showRadialMenu: showRadialMenu ?? this.showRadialMenu,
    radialMenuPlace: radialMenuPlace ?? this.radialMenuPlace,
    radialMenuSize: radialMenuSize ?? this.radialMenuSize,
  );

  /// The preferences as plain values, for the app's own storage.
  Map<String, Object?> toJson() => <String, Object?>{
    'useDeviceKeyboard': useDeviceKeyboard,
    'hand': hand.name,
    'textLanguage': ?textLanguage,
    'enableHapticFeedback': ?enableHapticFeedback,
    'enableSounds': enableSounds,
    'showPointingStick': showPointingStick,
    'pointingStickPlace': pointingStickPlace.name,
    'pointingStickSize': pointingStickSize.name,
    'replaceArrowKeys': replaceArrowKeys,
    'showRadialMenu': showRadialMenu,
    'radialMenuPlace': radialMenuPlace.name,
    'radialMenuSize': radialMenuSize.name,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathKeyboardPreferences &&
          other.useDeviceKeyboard == useDeviceKeyboard &&
          other.hand == hand &&
          other.textLanguage == textLanguage &&
          other.enableHapticFeedback == enableHapticFeedback &&
          other.enableSounds == enableSounds &&
          other.showPointingStick == showPointingStick &&
          other.pointingStickPlace == pointingStickPlace &&
          other.pointingStickSize == pointingStickSize &&
          other.replaceArrowKeys == replaceArrowKeys &&
          other.showRadialMenu == showRadialMenu &&
          other.radialMenuPlace == radialMenuPlace &&
          other.radialMenuSize == radialMenuSize;

  @override
  int get hashCode => Object.hash(
    useDeviceKeyboard,
    hand,
    textLanguage,
    enableHapticFeedback,
    enableSounds,
    showPointingStick,
    pointingStickPlace,
    pointingStickSize,
    replaceArrowKeys,
    showRadialMenu,
    radialMenuPlace,
    radialMenuSize,
  );

  @override
  String toString() => 'MathKeyboardPreferences(${toJson()})';
}
