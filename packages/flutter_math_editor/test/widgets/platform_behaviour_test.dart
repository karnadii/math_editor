import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_editor/src/input/math_shortcuts.dart';

bool _hasActivator(
  ShortcutMap shortcuts,
  LogicalKeyboardKey trigger, {
  bool control = false,
  bool meta = false,
  bool shift = false,
  bool alt = false,
}) => shortcuts.keys.any(
  (activator) =>
      activator is SingleActivator &&
      activator.trigger == trigger &&
      activator.control == control &&
      activator.meta == meta &&
      activator.shift == shift &&
      activator.alt == alt,
);

void main() {
  test('Cmd is only bound on Apple platforms', () {
    for (final entry in <(TargetPlatform, bool)>[
      (TargetPlatform.macOS, true),
      (TargetPlatform.iOS, true),
      (TargetPlatform.linux, false),
      (TargetPlatform.windows, false),
      (TargetPlatform.android, false),
    ]) {
      final shortcuts = mathShortcuts(platform: entry.$1);
      check(_hasActivator(shortcuts, LogicalKeyboardKey.keyA, meta: true))
          .equals(entry.$2);
    }
  });
}
