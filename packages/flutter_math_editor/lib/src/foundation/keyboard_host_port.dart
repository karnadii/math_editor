/// Port between a math field and the hosted-keyboard host.
///
/// This is the seam that lets `lib/src/widgets/` talk to the keyboard host
/// without importing `lib/src/keyboard/`: the host implements
/// [MathKeyboardHostPort] and publishes it through [MathKeyboardHostScope],
/// and an interested field reads the published [MathKeyboardOccupancy].
/// Neither type here depends on `material_ui` or
/// `package:flutter_layered_keyboard`.
///
/// DOCUMENTED ONE-WAY EDGE (file level): the port files in this directory
/// reference `MathEditingController` from `controller/`, while the
/// controller only references leaf value types (`math_clipboard.dart`,
/// `math_keyboard_type.dart`) from this directory, never a port file. The
/// file graph stays acyclic even though the coarse module graph shows a
/// `foundation <-> controller` pair.
library;

import 'package:flutter/widgets.dart';

import 'keyboard_field_port.dart' show MathKeyboardFieldPort;
import 'math_keyboard_type.dart' show MathKeyboardType;

/// Message shown by the debug assertion when a custom keyboard has no host.
const String kNoMathKeyboardHostMessage =
    'MathKeyboardType.custom (or platformDefault on Android/iOS) requires a '
    'MathKeyboardViewInsets ancestor above the Scaffold. Wrap the Scaffold '
    'with MathKeyboardViewInsets, or use MathKeyboardType.system/none.';

/// Resolves the effective keyboard type for a field in [context].
///
/// When [type] resolves to `custom` but no keyboard host is an ancestor of
/// [context], debug builds assert with a fix-it message and release builds
/// fall back to `system`. When a host is present the resolution is
/// delegated to [MathKeyboardHostPort.resolveType].
MathKeyboardType resolveKeyboardTypeForField(
  BuildContext context,
  MathKeyboardType type,
) {
  final host = MathKeyboardHostScope.maybeOf(context);
  if (host == null) {
    final resolved = type.resolve();
    if (resolved == MathKeyboardType.custom) {
      assert(false, kNoMathKeyboardHostMessage);
      return MathKeyboardType.system;
    }
    return resolved;
  }
  return host.resolveType(type);
}

/// The slice of the keyboard host a math field needs.
///
/// Implemented by the hosted keyboard's state; fields reach it only through
/// [MathKeyboardHostScope], never by importing the host widget.
abstract interface class MathKeyboardHostPort {
  /// Re-evaluates hosted-keyboard visibility after a widget-only change.
  void resync();

  /// Resolves [requested] against this host. A host is mounted, so a
  /// `custom` request stays `custom`.
  MathKeyboardType resolveType(MathKeyboardType requested);

  /// Whether [field] was handed to the device keyboard by the host's
  /// device-keyboard button.
  bool isDeviceKeyboardForcedFor(MathKeyboardFieldPort? field);
}

/// Makes the keyboard host discoverable to descendant fields without
/// importing `keyboard/`. The host wraps its subtree in this widget.
class MathKeyboardHostScope extends InheritedWidget {
  /// Creates a scope exposing [host] to descendants.
  const MathKeyboardHostScope({
    super.key,
    required this.host,
    required super.child,
  });

  /// The host this scope exposes.
  final MathKeyboardHostPort host;

  /// Returns the nearest enclosing host port, or null when there is none.
  ///
  /// Uses [BuildContext.getInheritedWidgetOfExactType] (not a dependency
  /// registration), matching the lookup the former private host scope used.
  static MathKeyboardHostPort? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MathKeyboardHostScope>()?.host;

  @override
  bool updateShouldNotify(MathKeyboardHostScope oldWidget) =>
      host != oldWidget.host;
}

/// Internal geometry of the hosted keyboard, published to the focused
/// field's command popover.
///
/// The command popover lives in the app `Overlay`, above the keyboard host,
/// so it cannot see the enlarged `MediaQuery.viewInsets` the host adds, and
/// a `Scaffold` that consumes that inset hides it from the field as well.
/// This scope carries the animated geometry across that boundary. It is not
/// exported from the package barrel and is not public API.
class MathKeyboardOccupancy extends InheritedWidget {
  /// Creates a scope publishing the hosted keyboard's [geometry] and top edge.
  const MathKeyboardOccupancy({
    super.key,
    required this.geometry,
    required this.keyboardTop,
    required super.child,
  });

  /// Ticks whenever the keyboard's on-screen geometry changes.
  ///
  /// Consumers outside this subtree listen to it to reposition while the
  /// keyboard slides in or out.
  final Listenable geometry;

  /// The keyboard's current top edge in global coordinates.
  final double Function() keyboardTop;

  /// Returns the nearest hosted-keyboard geometry, or null outside a host.
  ///
  /// Registers an inherited dependency, so a field sees a host inserted
  /// above it later. The scope only notifies when [geometry] changes, so
  /// depending on it does not cause a rebuild loop with the host's
  /// animation.
  static MathKeyboardOccupancy? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MathKeyboardOccupancy>();

  @override
  bool updateShouldNotify(MathKeyboardOccupancy oldWidget) =>
      geometry != oldWidget.geometry;
}
