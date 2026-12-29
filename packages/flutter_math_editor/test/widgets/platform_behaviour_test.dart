import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show LogicalKeySet;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_editor/src/input/math_shortcuts.dart';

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
      check(
        shortcuts.containsKey(
          LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyA),
        ),
      ).equals(entry.$2);
    }
  });
}
