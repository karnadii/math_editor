/// Text-input connection, bridge and hardware-input wiring for `MathField`.
///
/// Extracted from `math_field.dart`. This file owns the
/// [TextInputConnection] and the [MathTextInputBridge] it talks to, plus the
/// `Shortcuts`/`Actions` maps that route hardware keys into the input pipeline.
/// All state is held here so `MathFieldState` only orchestrates lifecycle.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart'
    show
        KeyEvent,
        TextEditingValue,
        TextInput,
        TextInputAction,
        TextInputConfiguration,
        TextInputConnection,
        TextInputType;
// KeyEventResult, ShortcutActivator, SingleActivator, Intent, Action and
// CallbackAction come from widgets.dart (alongside FocusNode elsewhere).
import 'package:flutter/widgets.dart';

import '../input/character_input.dart' show handlePrintableCharacterKey;
import '../input/command_mode_controller.dart' show CommandModeController;
import '../input/command_mode_shortcuts.dart' show commandModeShortcuts;
import '../input/math_actions.dart' show mathInputActions;
import '../input/math_input_facade.dart' show MathInputDelegate;
import '../input/math_shortcuts.dart'
    show MathInsertCharacterIntent, MathWebNativePasteIntent;
import '../input/matrix_shortcuts.dart'
    show matrixInputActions, matrixShortcuts;
import '../input/text_input_bridge.dart' show MathTextInputBridge;
import '../input/text_mode_input.dart' show TextModeEditingX;
import '../foundation/math_keyboard_type.dart' show MathKeyboardType;

/// Owns the platform text connection and its input bridge.
///
/// The bridge is created lazily through [createBridge] so it always closes over
/// the field's *current* controller and command mode, even after a controller
/// swap. The connection itself is re-attachable: closing it keeps the bridge for
/// reuse, while [discard] drops both (used when the controller changes).
class MathFieldInputConnection {
  /// Creates a connection holder that builds a bridge with [createBridge].
  ///
  /// [getTextInputAction] supplies the keyboard action button's current
  /// setting on every attach and update, so it always reflects the
  /// field's latest widget configuration.
  MathFieldInputConnection({
    required this.createBridge,
    required this.getTextInputAction,
    this.showDomInputOnWeb,
  });

  /// Builds a fresh bridge for the field's current controller/command mode.
  final MathTextInputBridge Function() createBridge;

  /// Returns the keyboard action to send to the platform.
  final TextInputAction Function() getTextInputAction;

  /// Whether to call `TextInputConnection.show()` even for
  /// `TextInputType.none` so web browsers mount a live DOM `<input>` paste
  /// target. Defaults to [kIsWeb].
  final bool Function()? showDomInputOnWeb;

  MathTextInputBridge? _bridge;
  TextInputConnection? _connection;
  MathKeyboardType? _openKeyboardType;
  bool _suggestionsEnabled = false;

  /// The keyboard action last sent to the platform, or null while no
  /// connection is attached. Lets [syncInputAction] skip redundant
  /// `updateConfig` calls and detect a change made while focused.
  TextInputAction? _sentInputAction;

  /// The mirror scope last sent to the platform (see
  /// [MathTextInputBridge.textMirrorScopeKey]). A caret move that changes it
  /// — entering or leaving a `\text{…}` body, or moving between two text
  /// nodes — must switch the platform buffer between the plain body and the
  /// math mirror even when the suggestions flag does not change.
  String? _syncedScopeKey;

  /// Whether a platform connection is currently attached.
  bool get isAttached => _connection != null;

  /// The keyboard type the attached connection was opened with, if any.
  MathKeyboardType? get openKeyboardType => _openKeyboardType;

  /// Attaches a connection configured for [effective].
  ///
  /// A `system` keyboard uses [TextInputType.text] and is shown; every other
  /// mode uses [TextInputType.none], which keeps the OS keyboard hidden while
  /// still delivering IME and dead-key events.
  void open(MathKeyboardType effective) {
    if (_connection != null) return;
    final isSystem = effective == MathKeyboardType.system;
    _bridge ??= createBridge();
    _suggestionsEnabled = isSystem && _bridge!.caretInTextMode;
    final inputAction = getTextInputAction();
    _connection = TextInput.attach(
      _bridge!,
      _configuration(
        isSystem,
        suggestions: _suggestionsEnabled,
        inputAction: inputAction,
      ),
    );
    if (isSystem || (showDomInputOnWeb?.call() ?? kIsWeb)) _connection!.show();
    _sendMirror();
    _syncedScopeKey = _bridge!.textMirrorScopeKey;
    _openKeyboardType = effective;
    _sentInputAction = inputAction;
  }

  /// Math input is symbolic, so autocorrect and suggestions stay off; only a
  /// caret inside `\text{}` may turn suggestions (and with them Gboard's
  /// suggestion strip and glide typing) on.
  static TextInputConfiguration _configuration(
    bool isSystem, {
    required bool suggestions,
    required TextInputAction inputAction,
  }) => TextInputConfiguration(
    inputType: isSystem ? TextInputType.text : TextInputType.none,
    autocorrect: false,
    enableSuggestions: suggestions,
    inputAction: inputAction,
    enableIMEPersonalizedLearning: false,
    // Granular deltas carry exact offsets, so an IME edit inside `\text{…}`
    // lands where reported even for repeated characters. The legacy
    // whole-value channel stays implemented for `testTextInput`.
    enableDeltaModel: true,
  );

  /// Enables IME suggestions while the caret is inside a text body of a
  /// `system` keyboard connection and disables them again outside it, and
  /// switches the platform mirror whenever the caret crosses a text-body
  /// boundary (entering or leaving `\text{…}`, or moving into a different
  /// text node) so the platform buffer immediately holds the plain body
  /// instead of the whole-document LaTeX, and vice versa.
  ///
  /// Uses `TextInputConnection.updateConfig` so the keyboard is neither
  /// hidden nor re-attached when the caret crosses the boundary, followed by
  /// a mirror re-send (`setEditingState`). A no-op when neither the
  /// suggestions flag nor the mirror scope changed, or when no connection is
  /// attached. For a non-system keyboard the mirror still switches on a
  /// scope change (its hidden IME edits the scoped buffer); only the
  /// suggestions config is system-only.
  void syncTextMode() {
    final connection = _connection;
    final bridge = _bridge;
    if (connection == null || bridge == null) return;
    final isSystem = _openKeyboardType == MathKeyboardType.system;
    final wanted = bridge.caretInTextMode;
    final scopeKey = bridge.textMirrorScopeKey;
    final suggestionsChanged = isSystem && wanted != _suggestionsEnabled;
    final scopeChanged = scopeKey != _syncedScopeKey;
    if (!suggestionsChanged && !scopeChanged) return;
    if (isSystem) {
      _suggestionsEnabled = wanted;
      final inputAction = getTextInputAction();
      _sentInputAction = inputAction;
      connection.updateConfig(
        _configuration(true, suggestions: wanted, inputAction: inputAction),
      );
    }
    _syncedScopeKey = scopeKey;
    _sendMirror();
  }

  /// Sends a changed keyboard action to an attached connection.
  ///
  /// Uses `TextInputConnection.updateConfig` so the keyboard is neither
  /// hidden nor re-attached, preserving the suggestions flag. A no-op
  /// when the action is unchanged or no connection is attached (the next
  /// [open] reads the current action).
  void syncInputAction() {
    final connection = _connection;
    if (connection == null) return;
    final inputAction = getTextInputAction();
    if (inputAction == _sentInputAction) return;
    _sentInputAction = inputAction;
    final isSystem = _openKeyboardType == MathKeyboardType.system;
    connection.updateConfig(
      _configuration(
        isSystem,
        suggestions: _suggestionsEnabled,
        inputAction: inputAction,
      ),
    );
  }

  /// Closes the connection but keeps the bridge for reuse.
  void close() {
    _connection?.close();
    _connection = null;
    _openKeyboardType = null;
    _syncedScopeKey = null;
    _sentInputAction = null;
    _bridge?.connectionClosed();
  }

  /// Closes the connection and drops the bridge (controller swap).
  void discard() {
    close();
    _bridge = null;
  }

  /// Re-sends the LaTeX mirror after a programmatic edit.
  ///
  /// Sending the mirror is also the moment the bridge's diff baseline must be
  /// refreshed: the very next platform delta is computed against this
  /// value, so a structural edit that rewrites the LaTeX must not leave the old
  /// text as the baseline.
  void refreshEditingState() {
    // Refresh the bridge's diff baseline even when no connection is attached
    //: the baseline is the last platform value, and a paste, undo or
    // virtual-key edit can arrive while the connection is being re-attached.
    _bridge?.syncPlatformState();
    _sendMirror();
  }

  void _sendMirror() {
    final connection = _connection;
    if (connection == null) return;
    connection.setEditingState(_bridge!.currentTextEditingValue);
    _bridge!.syncPlatformState();
    _syncedScopeKey = _bridge!.textMirrorScopeKey;
  }

  /// The text around the caret as the platform would see it, or null before
  /// the first focus.
  TextEditingValue? get textEditingValue => _bridge?.currentTextEditingValue;

  /// Applies an edit of the app's own text keyboard
  /// ([MathTextInputBridge.applyLiteralValue]).
  void applyLiteralValue(TextEditingValue value) {
    final bridge = _bridge;
    if (bridge == null) return;
    bridge.applyLiteralValue(value);
    refreshEditingState();
  }

  /// Arms the next platform text delta to be routed to the bridge's paste
  /// handler.
  void armNativePaste() => _bridge?.armNativePaste();

  /// Routes one printable hardware character into the bridge.
  void insertCharacterFromKey(String character) {
    _bridge?.insertCharacterFromKey(character);
  }

  /// Handles a printable key event, leaving other keys to `Shortcuts`.
  KeyEventResult handleKeyEvent(FocusNode node, KeyEvent event) {
    return handlePrintableCharacterKey(
      event,
      onCharacter: insertCharacterFromKey,
    );
  }
}

/// Builds the `Shortcuts` and `Actions` maps for a math field.
///
/// The maps are rebuilt on each `build` (they close over live state through the
/// supplied getters), matching the previous inline construction exactly.
class MathFieldInputActions {
  /// Creates an action factory over [getDelegate] and [getCommandMode].
  MathFieldInputActions({
    required this.getDelegate,
    required this.getCommandMode,
    required this.commitRawBeforeMatrixAction,
    this.useWebNativePaste,
    this.onArmNativePaste,
  });

  /// Returns the input delegate for the field's current controller.
  final MathInputDelegate Function() getDelegate;

  /// Returns the field's current command-mode controller.
  final CommandModeController Function() getCommandMode;

  /// Commits active raw source before a matrix intent changes document state.
  final VoidCallback commitRawBeforeMatrixAction;

  /// Whether the native paste chord should delegate to the browser's DOM
  /// `<input>` paste event instead of invoking `Clipboard.getData`.
  final bool Function()? useWebNativePaste;

  /// Arms the bridge before letting a web native paste chord reach the DOM.
  final VoidCallback? onArmNativePaste;

  /// The hardware-key bindings for math editing, command mode and matrices.
  Map<ShortcutActivator, Intent> get shortcuts => <ShortcutActivator, Intent>{
    ...commandModeShortcuts(webNativePaste: useWebNativePaste?.call() ?? false),
    ...matrixShortcuts(),
  };

  /// The actions that implement [shortcuts].
  Map<Type, Action<Intent>> get actions {
    final delegate = getDelegate();
    final commandMode = getCommandMode();
    void runMatrixAction(VoidCallback action) {
      commitRawBeforeMatrixAction();
      action();
    }

    final actions = <Type, Action<Intent>>{
      ...mathInputActions(delegate),
      ...matrixInputActions(
        onAddRow: () => runMatrixAction(delegate.controller.addMatrixRow),
        onRemoveRow: () => runMatrixAction(delegate.controller.removeMatrixRow),
        onAddColumn: () => runMatrixAction(delegate.controller.addMatrixColumn),
        onRemoveColumn: () =>
            runMatrixAction(delegate.controller.removeMatrixColumn),
        onNextCell: () => runMatrixAction(delegate.controller.nextMatrixCell),
        onPreviousCell: () =>
            runMatrixAction(delegate.controller.previousMatrixCell),
      ),
    };
    // Command typing and text-aware characters are composed here: `}` steps
    // out of `\text{…}` and a literal `\text{` opens a node, so neither path
    // overwrites the other.
    actions[MathInsertCharacterIntent] =
        CallbackAction<MathInsertCharacterIntent>(
          onInvoke: (intent) {
            if (delegate.hasTransientInput) {
              delegate.insertCharacter(intent.character);
              return null;
            }
            if (commandMode.handleCharacter(intent.character)) return;
            if (intent.character == ' ') return null;
            delegate.controller.typeTextAware(intent.character);
            return null;
          },
        );
    actions[MathWebNativePasteIntent] =
        _NonConsumingCallbackAction<MathWebNativePasteIntent>(
          () => onArmNativePaste?.call(),
        );
    return actions;
  }
}

/// An [Action] that runs [onInvoke] without consuming the key event, letting
/// the platform/browser handle the chord natively (for example firing a DOM
/// `paste` event on web).
class _NonConsumingCallbackAction<T extends Intent> extends Action<T> {
  _NonConsumingCallbackAction(this._callback);

  final VoidCallback _callback;

  @override
  bool consumesKey(T intent) => false;

  @override
  Object? invoke(T intent) {
    _callback();
    return null;
  }
}
