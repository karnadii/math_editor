/// Hardware key bindings that enable inline `\command` typing.
///
/// The base map does not assign the unshifted backslash key or Space, so
/// this file layers just those two bindings on top without editing the shared
/// shortcut map. Both are delivered as insert-character intents and routed by
/// the command-mode input delegate.
library;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Intent, LogicalKeySet;

import 'math_shortcuts.dart'
    show MathInsertCharacterIntent, ShortcutMap, defaultMathShortcuts;

/// The complete shortcut map plus backslash and Space for command mode.
ShortcutMap commandModeShortcuts() => Map.unmodifiable(<LogicalKeySet, Intent>{
  ...defaultMathShortcuts(),
  LogicalKeySet(LogicalKeyboardKey.backslash): const MathInsertCharacterIntent(
    '\\',
  ),
  LogicalKeySet(LogicalKeyboardKey.space): const MathInsertCharacterIntent(' '),
});
