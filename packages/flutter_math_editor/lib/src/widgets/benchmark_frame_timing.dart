/// Frame timing scope for benchmarks (internal, not exported).
library;

import 'package:flutter/widgets.dart' show BuildContext, InheritedWidget;

/// Enables the per-frame timing clocks for descendant `MathField`s.
///
/// It changes no layout, paint or input. No `Stopwatch` runs without it.
final class BenchmarkFrameTiming extends InheritedWidget {
  /// Creates a scope that enables the clocks when [enabled] is true.
  const BenchmarkFrameTiming({
    super.key,
    required this.enabled,
    required super.child,
  });

  /// Whether descendant fields should run their phase clocks.
  final bool enabled;

  /// The nearest scope's value, or false when no scope is installed.
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<BenchmarkFrameTiming>()
          ?.enabled ??
      false;

  @override
  bool updateShouldNotify(BenchmarkFrameTiming oldWidget) =>
      enabled != oldWidget.enabled;
}
