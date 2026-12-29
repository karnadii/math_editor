import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Returns Chrome's used JS heap size, or `null` when the non-standard
/// `performance.memory` API is unavailable.
int? readResidentBytes() {
  final performance = globalContext['performance'] as JSObject?;
  if (performance == null) return null;
  final memory = performance['memory'] as JSObject?;
  if (memory == null) return null;
  final used = memory['usedJSHeapSize'] as JSNumber?;
  return used?.toDartInt;
}
