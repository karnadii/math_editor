/// Port between the virtual-keyboard host and a focused math field.
///
/// `MathKeyboardViewInsets` previously imported the concrete `MathFieldState`
/// from `widgets/`, creating a `keyboard ↔ widgets` cycle. The host now sees
/// only this interface and discovers the focused field through
/// [MathKeyboardFieldScope]. The port lives in `foundation/` so
/// neither `widgets/` nor `keyboard/` needs to import the other for it.
/// DOCUMENTED ONE-WAY EDGE (file level): this file references the
/// controller type; the controller never references this port file.
library;

import 'package:flutter/widgets.dart';

import '../controller/math_editing_controller.dart' show MathEditingController;
import '../foundation/math_keyboard_type.dart' show MathKeyboardType;
import 'math_key_input.dart' show MathKeyboardInput;

/// The slice of a focused math field the keyboard host needs.
abstract interface class MathKeyboardFieldPort {
  /// The field's controller (source of truth for keyboard-mode decisions).
  MathEditingController get effectiveController;

  /// Sink that reuses the field's hardware input pipeline for virtual keys.
  MathKeyboardInput get keyboardInput;

  /// Fires the field's submit callbacks.
  void submit();

  /// Re-resolves the platform input connection after the host changed the
  /// field's temporary keyboard mode (device keyboard on or off).
  void syncKeyboardMode();

  /// The keyboard mode requested by the field.
  MathKeyboardType get keyboardType;

  /// Whether the field currently accepts editing input.
  ///
  /// Read-only fields remain focusable and selectable, but do not open the
  /// hosted editing keyboard.
  bool get isEditingEnabled;

  /// Whether what is copied from the field must not be kept by the keyboard.
  bool get isPrivate;

  /// This field's private tap-region group.
  ///
  /// The virtual keyboard joins the focused field's group so a key tap is an
  /// "inside" tap for that field and never blurs it. Each field owns a unique
  /// group; there is no shared legacy group.
  Object get tapRegionGroupId;
}

/// Makes the focused field discoverable to the keyboard host without
/// importing `widgets/`. `MathFieldState` wraps its subtree in this widget.
class MathKeyboardFieldScope extends InheritedWidget {
  /// Creates a scope exposing [field] to descendants.
  const MathKeyboardFieldScope({
    super.key,
    required this.field,
    required super.child,
  });

  /// The field this scope exposes.
  final MathKeyboardFieldPort field;

  /// Returns the nearest enclosing field port, or null when there is none.
  static MathKeyboardFieldPort? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MathKeyboardFieldScope>()?.field;

  @override
  bool updateShouldNotify(MathKeyboardFieldScope oldWidget) =>
      field != oldWidget.field;
}
