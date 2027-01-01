/// Web clipboard and input behavior scope (internal, not exported).
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart' show BuildContext, InheritedWidget;

/// Overrides whether descendant `MathField`s use web clipboard behavior.
///
/// Defaults to [kIsWeb] when no scope is installed so tests can exercise the
/// web no-probe and native-paste paths on the VM.
final class MathFieldWebBehavior extends InheritedWidget {
  /// Creates a scope enabling or disabling web clipboard behavior.
  const MathFieldWebBehavior({
    super.key,
    required this.enabled,
    required super.child,
  });

  /// Whether descendant fields should use web clipboard behavior.
  final bool enabled;

  /// The nearest scope's value, or [kIsWeb] when no scope is installed.
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MathFieldWebBehavior>()
          ?.enabled ??
      kIsWeb;

  @override
  bool updateShouldNotify(MathFieldWebBehavior oldWidget) =>
      enabled != oldWidget.enabled;
}
