/// Which keyboard a `MathField` requests when focused.
///
/// This value type lives in `foundation/` so the controller, input and keyboard
/// layers can all share it without importing `widgets/`.
library;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, immutable;

/// Selects the on-screen keyboard mode for a math field.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathKeyboardType {
  const MathKeyboardType._(this.name);

  /// Custom on Android/iOS (including mobile web), none elsewhere. Default.
  static const MathKeyboardType platformDefault = MathKeyboardType._(
    'platformDefault',
  );

  /// The built-in `MathKeyboard`, hosted by `MathKeyboardViewInsets`.
  static const MathKeyboardType custom = MathKeyboardType._('custom');

  /// The OS soft keyboard through a `TextInputClient`.
  static const MathKeyboardType system = MathKeyboardType._('system');

  /// No on-screen keyboard; hardware keyboard only.
  static const MathKeyboardType none = MathKeyboardType._('none');

  /// Every value of this release, in display order. The list can grow.
  static const List<MathKeyboardType> values = <MathKeyboardType>[
    platformDefault,
    custom,
    system,
    none,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  /// Resolves [platform] (defaulting to the current platform) to a concrete
  /// keyboard mode.
  ///
  /// [platformDefault] becomes [custom] on Android and iOS and [none]
  /// everywhere else; the other values are already concrete.
  MathKeyboardType resolve({TargetPlatform? platform}) {
    final target = platform ?? defaultTargetPlatform;
    return switch (this) {
      MathKeyboardType.platformDefault =>
        target == TargetPlatform.android || target == TargetPlatform.iOS
            ? MathKeyboardType.custom
            : MathKeyboardType.none,
      _ => this,
    };
  }

  @override
  String toString() => 'MathKeyboardType.$name';
}
