/// Keyboard-mode resolution and re-attachment for `MathField`.
///
/// Extracted from `math_field.dart`. The field's requested
/// [MathKeyboardType] is resolved against the ambient keyboard host
/// (`MathKeyboardViewInsets`); a change while focused closes and re-attaches
/// the platform connection
/// so it can switch between `none` and the OS keyboard.
library;

import 'package:flutter/widgets.dart' show BuildContext;

import '../foundation/keyboard_host_port.dart'
    show MathKeyboardHostScope, resolveKeyboardTypeForField;
import 'math_field_input_connection.dart' show MathFieldInputConnection;
import '../foundation/math_keyboard_type.dart' show MathKeyboardType;

/// Resolves and synchronises the effective keyboard type of a field.
///
/// The field's current controller, requested type, build context, focus state
/// and input connection are read through getters so this helper never needs to
/// be rebuilt when a controller or focus node is swapped.
class MathFieldKeyboardSync {
  /// Creates a resolver over the field's live state.
  MathFieldKeyboardSync({
    required this.getRequestedType,
    required this.getContext,
    required this.input,
    required this.isFocused,
    required this.isDeviceKeyboardRequested,
  });

  /// Returns the field's requested (unresolved) keyboard type.
  final MathKeyboardType Function() getRequestedType;

  /// Returns the field's current build context.
  final BuildContext Function() getContext;

  /// The connection this helper opens and synchronises.
  final MathFieldInputConnection input;

  /// Whether the field currently has primary focus.
  final bool Function() isFocused;

  /// Whether the keyboard host temporarily switched this field to the device
  /// keyboard (the hosted keyboard's device-keyboard button).
  final bool Function() isDeviceKeyboardRequested;

  /// The keyboard type the field should actually use.
  ///
  /// Resolves the requested mode. A resolved `custom` needs a
  /// `MathKeyboardViewInsets` host: an explicitly requested `custom` asserts
  /// in debug without one and falls back to `system`, while
  /// `platformDefault` falls back silently. A caret inside a `TextNode` no
  /// longer forces the system keyboard; only an explicit `system` request, or
  /// the host's temporary device-keyboard switch, does.
  MathKeyboardType effectiveType() {
    final requested = getRequestedType();
    final resolved = requested.resolve();
    if (resolved != MathKeyboardType.custom) return resolved;
    final context = getContext();
    final host = MathKeyboardHostScope.maybeOf(context);
    if (host == null) {
      if (requested == MathKeyboardType.custom) {
        return resolveKeyboardTypeForField(context, requested);
      }
      return MathKeyboardType.system;
    }
    final hostResolved = host.resolveType(requested);
    if (hostResolved != MathKeyboardType.custom) return hostResolved;
    if (isDeviceKeyboardRequested()) return MathKeyboardType.system;
    return MathKeyboardType.custom;
  }

  /// Whether the effective mode needs the visible OS soft keyboard.
  bool get isSystem => effectiveType() == MathKeyboardType.system;

  /// Opens the connection if it is not already attached.
  void openInput() {
    if (input.isAttached) return;
    input.open(effectiveType());
  }

  /// Re-attaches the connection when the effective mode has changed.
  void sync() {
    if (!input.isAttached || !isFocused()) return;
    final effective = effectiveType();
    if (effective == input.openKeyboardType) return;
    input.close();
    openInput();
    // The host's visibility follows primary focus and the field's
    // mode, so it does not see this widget-only change. Tell it to re-evaluate
    // the virtual keyboard (custom <-> system) after the connection was
    // swapped.
    resyncHost();
  }

  /// Re-evaluates hosted-keyboard visibility after a widget-only state change
  /// such as `readOnly` or `enabled`.
  void resyncHost() => MathKeyboardHostScope.maybeOf(getContext())?.resync();
}
