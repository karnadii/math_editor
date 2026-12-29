/// Supplies document-unique node ids.
///
/// Extend it to supply your own ids. It cannot be implemented, so that a method
/// added later comes with a default.
abstract base class IdGenerator {
  /// Allows subclasses to have a const constructor.
  const IdGenerator();

  /// Returns the next id, which must be unique within its document.
  String next();
}

/// Deterministic [IdGenerator] that emits `n1`, `n2`, `n3`, …
///
/// Intended for tests and other places that need reproducible ids. Each
/// instance owns its own counter; the starting value can be adjusted with
/// [start].
final class SequentialIdGenerator extends IdGenerator {
  /// Creates a generator whose first id is `n$start`.
  SequentialIdGenerator({int start = 1}) : _next = start;

  int _next;

  @override
  String next() {
    final id = 'n$_next';
    _next++;
    return id;
  }
}

/// [IdGenerator] with an instance-owned monotonic counter.
///
/// Each editor receives its own generator, so ids depend only on that
/// editor's edit sequence, not on test order or other editors.
final class MonotonicIdGenerator extends IdGenerator {
  /// Creates a generator whose first id is `n${start + 1}`.
  MonotonicIdGenerator({this.start = 0});

  /// Offset added to every emitted id.
  final int start;
  int _counter = 0;

  @override
  String next() => 'n${start + ++_counter}';
}

/// Namespaces every emitted id with a caller-supplied prefix.
///
/// Two generators with different namespaces can never emit the same id, even
/// though each wraps its own monotonic counter. The prefix contains no
/// whitespace or `/`, so ids remain valid [SourceRef] node ids.
final class NamespacedIdGenerator extends IdGenerator {
  /// Wraps [delegate] (a fresh [MonotonicIdGenerator] by default) so every id
  /// is prefixed with `namespace_`.
  NamespacedIdGenerator(String namespace, {IdGenerator? delegate})
    : _prefix = '${namespace}_',
      _delegate = delegate ?? MonotonicIdGenerator();

  final String _prefix;
  final IdGenerator _delegate;

  @override
  String next() => '$_prefix${_delegate.next()}';
}
