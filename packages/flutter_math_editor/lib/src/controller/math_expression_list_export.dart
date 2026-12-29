/// Expression-row export for graphing hosts.
///
/// A graphing host keeps one [MathEditingController] per expression row.
/// [MathExpressionListExporter] (in `math_editor_core`) resolves functions
/// declared in any row — including rows below their first use — when the
/// rows are exported together. This file is the Flutter-side glue:
///
/// * [MathExpressionListExportX] exports the controllers' current
///   documents in one stateless call, and
/// * [MathExpressionListExportController] tracks a changing list of
///   controllers, re-exporting (and notifying its own listeners) whenever
///   any tracked controller changes, a definition is edited, a defined
///   row is removed, or the tracked list itself is replaced.
///
/// Typical host use:
///
/// ```dart
/// final rows = MathExpressionListExportController(
///   controllers: [first, second],
/// );
/// rows.addListener(repaintGraph);
/// // A row edit, `rows.setControllers([...])` after removing a row, or
/// // disposing the tracker and its controllers keeps the graph honest:
/// final result = rows.result;
/// ```
///
/// The tracker never disposes the controllers it tracks; their lifecycle
/// stays with the fields that own them.
library;

import 'package:flutter/foundation.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';

import 'math_editing_controller.dart';

/// Stateless export of a list of row controllers' current documents.
extension MathExpressionListExportX on Iterable<MathEditingController> {
  /// Exports these controllers' current documents with the
  /// cross-row declared-function resolution of [MathExpressionListExporter].
  ///
  /// The documents are read at call time, so edits and removals since the
  /// last call are reflected. [registry] and [options] are forwarded to
  /// the exporter; the default options keep implicit multiplication on,
  /// so an undeclared `x(x+1)` still exports as a product.
  MathExpressionListExportResult exportExpressionRows({
    MathSymbolRegistry? registry,
    MathExportOptions options = const MathExportOptions(),
  }) {
    return MathExpressionListExporter(
      registry: registry,
      options: options,
    ).exportDocuments(<MathDocument>[for (final row in this) row.document]);
  }
}

/// Tracks a list of expression-row controllers and keeps their combined
/// export (see [MathExpressionListExporter]) current.
///
/// Every tracked controller is listened to once (even when the same
/// instance appears twice as two rows). Any change recomputes [result]
/// from the controllers' current documents and notifies listeners, so a
/// host can rebuild its graph from [result] alone. [setControllers]
/// replaces the tracked list — removing a defining row therefore makes
/// its calls fall back to ordinary variables/multiplication on the next
/// recomputation, and adding one resolves them again.
final class MathExpressionListExportController extends ChangeNotifier {
  /// Creates a tracker for [controllers] rows, exported with host
  /// [options] and [registry].
  ///
  /// The options are snapshotted by the exporter at construction, as with
  /// `MathExportConverter`; build a new tracker to pick up new host names.
  MathExpressionListExportController({
    MathSymbolRegistry? registry,
    MathExportOptions options = const MathExportOptions(),
    Iterable<MathEditingController>? controllers,
  }) : _exporter = MathExpressionListExporter(
         registry: registry,
         options: options,
       ) {
    if (controllers != null) setControllers(controllers);
  }

  final MathExpressionListExporter _exporter;
  List<MathEditingController> _controllers = const <MathEditingController>[];
  Set<MathEditingController> _listening = <MathEditingController>{};
  MathExpressionListExportResult _result =
      const MathExpressionListExportResult.empty();
  bool _disposed = false;

  /// The tracked controllers, in row order (a copy; the same instance may
  /// appear more than once when a host shows one document in two rows).
  List<MathEditingController> get controllers =>
      List<MathEditingController>.unmodifiable(_controllers);

  /// The latest combined export, recomputed on every tracked change.
  MathExpressionListExportResult get result => _result;

  /// Replaces the tracked rows, subscribes to the new controllers,
  /// unsubscribes from the old ones, recomputes [result], and notifies.
  void setControllers(Iterable<MathEditingController> controllers) {
    if (_disposed) return;
    for (final controller in _listening) {
      controller.removeListener(_handleControllerChange);
    }
    _controllers = List<MathEditingController>.of(controllers);
    _listening = _controllers.toSet();
    for (final controller in _listening) {
      controller.addListener(_handleControllerChange);
    }
    _recompute();
  }

  /// Recomputes [result] from the controllers' current documents and
  /// notifies listeners.
  void refresh() {
    if (_disposed) return;
    _recompute();
  }

  void _handleControllerChange() {
    if (_disposed) return;
    _recompute();
  }

  void _recompute() {
    _result = _exporter.exportDocuments(<MathDocument>[
      for (final controller in _controllers) controller.document,
    ]);
    notifyListeners();
  }

  @override
  void dispose() {
    for (final controller in _listening) {
      controller.removeListener(_handleControllerChange);
    }
    _listening = <MathEditingController>{};
    _disposed = true;
    super.dispose();
  }
}
