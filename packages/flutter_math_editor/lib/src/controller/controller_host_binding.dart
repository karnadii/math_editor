part of 'math_editing_controller.dart';

/// Internal snapshot of the document that requested an asynchronous Paste.
///
/// Not exported from the editor or advanced entrypoints. A caret-only move
/// keeps the revision, while any document replacement (even edit then undo)
/// supersedes the request.
final class PendingPasteDocument {
  /// Captures the revision before starting the clipboard read.
  PendingPasteDocument(MathEditingController controller)
    : _controller = controller,
      _revision = controller._documentRevision;

  final MathEditingController _controller;
  final int _revision;

  /// Whether the live, editable document still matches the request.
  bool get isCurrent =>
      !_controller._disposed &&
      !_controller.effectiveReadOnly &&
      _revision == _controller._documentRevision;
}

/// Geometry a mounted field supplies to controller-level navigation.
///
/// `MathFieldState` implements this by forwarding to the laid-out render box.
/// Declaring the port here keeps `controller/` independent of `render/`
///: the controller asks for a caret target, never for a render type.
abstract interface class MathFieldGeometry {
  /// Whether a vertical move from [from] has a target.
  bool canMoveVertically(MathPosition from, {required bool up});

  /// The caret target above or below [from], or null at the edge.
  MathPosition? resolveVerticalMove(MathPosition from, {required bool up});
}

/// Per-controller host state owned by the fields that share the controller.
///
/// This is package-internal plumbing, not public API: the package barrel only
/// exports [MathEditingController]. A `MathFieldState` obtains the binding
/// with [of] and keeps field registrations, focus, the tap-region group, render
/// geometry and the transient-edit transaction in step with its widget
/// lifecycle. Render types never cross into `controller/`; a field
/// attaches itself as a [MathFieldGeometry] instead.
class ControllerHostBinding {
  ControllerHostBinding._(this.controller);

  /// Bindings keyed weakly by their controller.
  static final Expando<ControllerHostBinding> _bindings =
      Expando<ControllerHostBinding>('ControllerHostBinding');

  /// The binding for [controller], created on first use.
  static ControllerHostBinding of(MathEditingController controller) =>
      _bindings[controller] ??= ControllerHostBinding._(controller);

  /// Releases [controller]'s binding, if one was created.
  ///
  /// The disposed binding stays keyed to [controller]: a later [of] call must
  /// return an inert binding, never mint a fresh one whose notifier is never
  /// disposed. [Expando] drops the entry together with the controller.
  static void disposeFor(MathEditingController controller) {
    final binding = _bindings[controller];
    if (binding == null) return;
    binding._dispose();
  }

  /// The controller this binding belongs to.
  final MathEditingController controller;

  /// The focused field's tap-region group.
  ///
  /// A standalone `MathKeyboard` listens so its key taps join the focused
  /// field's group. Scoped to one controller: never process-wide state.
  final ValueNotifier<Object?> focusedTapRegionGroup = ValueNotifier<Object?>(
    null,
  );

  /// Called with the LaTeX of every copy and cut made with [controller].
  ///
  /// A keyboard with a clipboard panel listens here, so it never has to read
  /// the system clipboard.
  void Function(String latex)? onCopied;

  final Map<Object, MathFieldGeometry> _geometry =
      <Object, MathFieldGeometry>{};
  final Map<Object, bool> _fieldReadOnly = <Object, bool>{};
  Object? _focusedOwner;
  EditorState? _transientBaseline;
  bool _disposed = false;

  /// Number of fields currently registered.
  int get fieldCount => _fieldReadOnly.length;

  /// Number of fields whose render geometry is attached.
  int get attachedFieldCount => _geometry.length;

  /// Whether any mounted field supplied geometry.
  bool get hasGeometry => _geometry.isNotEmpty;

  /// The geometry used for controller-level navigation.
  ///
  /// The focused field wins; before a field takes focus the most recently
  /// attached one is used, in the order they attached.
  MathFieldGeometry? get activeGeometry {
    final owner = _focusedOwner;
    if (owner != null) {
      final focused = _geometry[owner];
      if (focused != null) return focused;
    }
    return _geometry.isEmpty ? null : _geometry.values.last;
  }

  /// The effective read-only gate for controller-level operations.
  ///
  /// Exactly `controller.readOnly || focused field.readOnly`. The removed
  /// "one registered field gates everything" fallback is deliberately absent:
  /// a field that is not focused gates only the paths that originate from it.
  bool get effectiveReadOnly {
    if (controller.readOnly) return true;
    final owner = _focusedOwner;
    return owner != null && (_fieldReadOnly[owner] ?? false);
  }

  /// The effective gate for an operation that originates from [owner].
  bool readOnlyFor(Object owner) =>
      controller.readOnly || (_fieldReadOnly[owner] ?? false);

  /// Commits the pending typed name when a pointer selection leaves it.
  ///
  /// A tap inside the run (including the current caret) is not a name
  /// boundary and leaves the letters as typed; the caret is now inside the
  /// run, so a later boundary only sees the prefix. A drag selection is a
  /// selection gesture, not a caret move, and is left to the next character
  /// or command.
  void commitTypedNameOnPointer(MathSelection next) {
    if (!next.isCollapsed) return;
    if (SmartInput.isInsideTypedNameRun(
      controller.value,
      next,
      registry: controller.symbolRegistry,
    )) {
      return;
    }
    controller.commitTypedName();
  }

  /// Registers [owner]'s per-field read-only value.
  void registerField(Object owner, {required bool readOnly}) {
    if (_disposed) return;
    _fieldReadOnly[owner] = readOnly;
    _cancelTransientIfReadOnly();
  }

  /// Updates a registered field's read-only value.
  void updateFieldReadOnly(Object owner, bool readOnly) {
    if (_disposed) return;
    _fieldReadOnly[owner] = readOnly;
    _cancelTransientIfReadOnly();
  }

  /// Removes [owner]'s registration and geometry.
  void unregisterField(Object owner) {
    if (_disposed) return;
    _fieldReadOnly.remove(owner);
    _geometry.remove(owner);
    if (identical(_focusedOwner, owner)) _focusedOwner = null;
    _cancelTransientIfReadOnly();
  }

  /// Records whether [owner]'s field has focus.
  void setFieldFocus(Object owner, {required bool focused}) {
    if (_disposed) return;
    if (focused) {
      _focusedOwner = owner;
    } else if (identical(_focusedOwner, owner)) {
      _focusedOwner = null;
    }
    _cancelTransientIfReadOnly();
  }

  /// Attaches [owner]'s render geometry.
  void attachGeometry(Object owner, MathFieldGeometry geometry) {
    if (_disposed) return;
    _geometry[owner] = geometry;
  }

  /// Detaches [owner]'s render geometry.
  void detachGeometry(Object owner) {
    if (_disposed) return;
    _geometry.remove(owner);
  }

  /// Updates the focused field's tap-region group.
  void setFocusedTapRegionGroup(Object? group) {
    if (_disposed) return;
    focusedTapRegionGroup.value = group;
  }

  /// Whether a vertical move from [from] has a target in the active field.
  bool canMoveVertically(MathPosition from, {required bool up}) =>
      activeGeometry?.canMoveVertically(from, up: up) ?? false;

  /// Resolves a vertical move against the active field's hit geometry.
  MathPosition? resolveVerticalMove(MathPosition from, {required bool up}) =>
      activeGeometry?.resolveVerticalMove(from, up: up);

  /// Whether a transient-edit transaction is active.
  ///
  /// The binding stores only the exact pre-edit baseline; the caller owns the
  /// draft and any domain-specific session metadata.
  bool get hasTransientEdit => _transientBaseline != null;

  /// Starts a transaction using [draft] as the editable state.
  ///
  /// The exact current value becomes the baseline. Entry creates no undo
  /// snapshot. Returns false when a transaction is active or the effective
  /// gate is read-only.
  bool beginTransientEdit(EditorState draft) {
    if (_disposed || effectiveReadOnly || _transientBaseline != null) {
      return false;
    }
    _transientBaseline = controller._value;
    controller._value = draft;
    controller._notifyAll();
    return true;
  }

  /// Installs [next] as the transient draft without adding history.
  bool applyTransientEdit(EditorState next) {
    if (_disposed || effectiveReadOnly || _transientBaseline == null) {
      return false;
    }
    controller._value = next;
    controller._notifyAll();
    return true;
  }

  /// Commits [committed] and clears the transaction before notifying.
  ///
  /// When the committed document differs from the baseline document, the exact
  /// baseline is pushed once as a non-coalescible undo entry. An unchanged
  /// document installs the committed selection without touching undo or redo.
  ///
  /// A document-changing commit that would exceed the construct-depth limit
  /// is refused: the transaction stays active so the caller can
  /// cancel back to the baseline, exactly as the raw-source commit path does.
  bool commitTransientEdit(EditorState committed) {
    if (_disposed || effectiveReadOnly) return false;
    final baseline = _transientBaseline;
    if (baseline == null) return false;
    if (committed.document != baseline.document &&
        controller._exceedsDepthLimit(committed)) {
      return false;
    }
    _transientBaseline = null;
    if (committed.document != baseline.document) {
      controller._undo.push(baseline);
    }
    controller._value = committed;
    controller._notifyAll();
    return true;
  }

  /// Cancels the transaction and restores its exact baseline.
  ///
  /// Undo and redo stacks are left untouched. Returns false when no transaction
  /// is active.
  bool cancelTransientEdit() {
    if (_disposed) return false;
    final baseline = _transientBaseline;
    if (baseline == null) return false;
    _transientBaseline = null;
    controller._value = baseline;
    controller._notifyAll();
    return true;
  }

  /// Drops the transaction, restoring its baseline without notifying.
  ///
  /// Used by document operations that are about to install their own state;
  /// the returned baseline tells them whether a notification is still needed
  /// when their action turns out to be a no-op.
  EditorState? discardTransientEdit() {
    final baseline = _transientBaseline;
    if (baseline == null) return null;
    _transientBaseline = null;
    controller._value = baseline;
    return baseline;
  }

  /// Forgets the transaction because a real document replacement supersedes
  /// it. The replacement is responsible for the new state and notification.
  void supersedeTransientEdit() {
    _transientBaseline = null;
  }

  void _cancelTransientIfReadOnly() {
    if (_disposed) return;
    if (effectiveReadOnly) cancelTransientEdit();
  }

  void _dispose() {
    _disposed = true;
    _geometry.clear();
    _fieldReadOnly.clear();
    _focusedOwner = null;
    _transientBaseline = null;
    onCopied = null;
    focusedTapRegionGroup.dispose();
  }
}
