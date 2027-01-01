/// Hardware key bindings that enable inline `\command` typing.
///
/// The base map does not assign the unshifted backslash key or Space, so
/// this file layers just those two bindings on top without editing the shared
/// shortcut map. Both are delivered as insert-character intents and routed by
/// the command-mode input delegate.
library;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart'
    show Intent, ShortcutActivator, SingleActivator;

import 'math_shortcuts.dart'
    show MathInsertCharacterIntent, ShortcutMap, mathShortcuts;

/// The complete shortcut map plus backslash and Space for command mode.
ShortcutMap commandModeShortcuts({
  TargetPlatform? platform,
  bool webNativePaste = false,
}) => Map.unmodifiable(<ShortcutActivator, Intent>{
  ...mathShortcuts(platform: platform, webNativePaste: webNativePaste),
  const SingleActivator(LogicalKeyboardKey.backslash):
      const MathInsertCharacterIntent('\\'),
  const SingleActivator(LogicalKeyboardKey.space):
      const MathInsertCharacterIntent(' '),
});
