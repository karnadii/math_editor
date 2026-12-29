/// What a page key and Shift do while a finger stays on them.
///
/// On stock keyboards a finger can go down on `?123`, slide to a digit and
/// lift: the digit is typed and the letters are back. Shift works the same,
/// and either can be held while other fingers type. The engine acts on a tap
/// of these keys only, so this library adds the gestures around it.
library;

import 'dart:async' show scheduleMicrotask;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        KeyBinding,
        KeyboardAction,
        LayeredKeyboardController,
        LayeredKeyboardEvent,
        ShiftAction;

/// Marks the area of one key, so a finger that slid there can be found.
class HeldKeyTarget extends StatelessWidget {
  /// Marks [child] as the key [binding].
  const HeldKeyTarget({super.key, required this.binding, required this.child});

  /// The key drawn by [child].
  final KeyBinding binding;

  /// The key itself.
  final Widget child;

  @override
  Widget build(BuildContext context) => MetaData(
    metaData: binding,
    behavior: HitTestBehavior.translucent,
    child: child,
  );
}

/// Lets the page keys and Shift of [controller]'s keyboard be held.
///
/// A page opens as the finger goes down on its key. Lifting there keeps it.
/// Sliding to another key and lifting there types that key and goes back, and
/// so does typing with another finger meanwhile. A held Shift gives capitals
/// the same two ways.
class HeldKeyGestures extends StatefulWidget {
  /// Adds the gestures to the keyboard in [child].
  const HeldKeyGestures({
    super.key,
    required this.controller,
    required this.pageOf,
    required this.child,
  });

  /// The controller of the keyboard in [child].
  final LayeredKeyboardController controller;

  /// The layer a key shows, or null for a key that is not a page key.
  final String? Function(KeyBinding binding) pageOf;

  /// The keyboard, whose keys are wrapped in [HeldKeyTarget].
  final Widget child;

  @override
  State<HeldKeyGestures> createState() => _HeldKeyGesturesState();
}

/// What the held key does, and what to put back when it is let go.
sealed class _Held {}

class _HeldPage extends _Held {
  _HeldPage({required this.page, required this.cameFrom});

  final String page;
  final String cameFrom;
}

class _HeldShift extends _Held {
  _HeldShift({required this.wasShifted, required this.wasCapsLocked});

  final bool wasShifted;
  final bool wasCapsLocked;
}

class _HeldKeyGesturesState extends State<HeldKeyGestures> {
  _Held? _held;
  int? _pointer;
  Offset _origin = Offset.zero;
  bool _hasLeftKey = false;
  bool _hasTypedElsewhere = false;
  String? _targetSlot;

  LayeredKeyboardController get _controller => widget.controller;

  @override
  void didUpdateWidget(HeldKeyGestures oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeActivationListener(_handleOtherKey);
      _held = null;
      _pointer = null;
      _targetSlot = null;
    }
  }

  @override
  void dispose() {
    _controller.removeActivationListener(_handleOtherKey);
    super.dispose();
  }

  KeyBinding? _keyAt(Offset position) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final result = BoxHitTestResult();
    box.hitTest(result, position: box.globalToLocal(position));
    for (final entry in result.path) {
      if (entry.target case RenderMetaData(metaData: final KeyBinding key)) {
        return key;
      }
    }
    return null;
  }

  String? _slotOf(KeyBinding key) {
    for (final entry in _controller.currentLayer.bindings.entries) {
      if (identical(entry.value, key)) return entry.key;
    }
    return null;
  }

  void _handleDown(PointerDownEvent event) {
    if (_pointer != null) {
      // Another finger types while Shift is held, one capital after another.
      if (_held is _HeldShift) _shiftForNextKey();
      return;
    }
    final key = _keyAt(event.position);
    if (key == null) return;
    if (key.action is ShiftAction) {
      _held = _HeldShift(
        wasShifted: _controller.isShifted,
        wasCapsLocked: _controller.isCapsLocked,
      );
    } else {
      final page = widget.pageOf(key);
      if (page == null || page == _controller.currentLayerName) return;
      _held = _HeldPage(page: page, cameFrom: _controller.baseLayerName);
      _controller.switchLayer(page);
    }
    _pointer = event.pointer;
    _origin = event.position;
    _hasLeftKey = false;
    _hasTypedElsewhere = false;
    _controller.addActivationListener(_handleOtherKey);
  }

  void _shiftForNextKey() {
    if (!_controller.isShifted && !_controller.isCapsLocked) {
      _controller.setShift(true);
    }
  }

  void _handleOtherKey(LayeredKeyboardEvent event) {
    if (event.binding.action is! ShiftAction) _hasTypedElsewhere = true;
  }

  void _handleMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if (!_hasLeftKey &&
        (event.position - _origin).distance <= kTouchSlop * 1.5) {
      return;
    }
    _hasLeftKey = true;
    final key = _keyAt(event.position);
    final isTarget =
        key != null && widget.pageOf(key) == null && key.action is! ShiftAction;
    if (isTarget && _held is _HeldShift) _shiftForNextKey();
    _highlight(isTarget ? _slotOf(key) : null);
  }

  void _highlight(String? slot) {
    if (slot == _targetSlot) return;
    if (_targetSlot case final old?) {
      _controller.showPressed(old, isPressed: false);
    }
    _targetSlot = slot;
    if (slot != null) _controller.showPressed(slot, isPressed: true);
  }

  void _handleUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final held = _held;
    final slot = _targetSlot;
    final hasLeftKey = _hasLeftKey;
    final hasTypedElsewhere = _hasTypedElsewhere;
    _finish();
    if (slot != null) {
      final key = _controller.currentLayer.bindings[slot];
      if (key != null) _controller.tapBinding(key);
    }
    final isDone = slot != null || hasTypedElsewhere;
    switch (held) {
      case _HeldPage():
        if (isDone) _goBack(held);
      case _HeldShift():
        // The engine handles its own tap on Shift after this event.
        scheduleMicrotask(
          () => _releaseShift(held, isDone: isDone, isTap: !hasLeftKey),
        );
      case null:
        break;
    }
  }

  void _handleCancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _finish();
  }

  void _finish() {
    _held = null;
    _pointer = null;
    _highlight(null);
    _controller.removeActivationListener(_handleOtherKey);
  }

  /// Back to the page before, unless the typed key already went somewhere.
  void _goBack(_HeldPage held) {
    if (mounted && _controller.baseLayerName == held.page) {
      _controller.switchLayer(held.cameFrom);
    }
  }

  void _releaseShift(
    _HeldShift held, {
    required bool isDone,
    required bool isTap,
  }) {
    if (!mounted || held.wasCapsLocked) return;
    if (isDone) {
      // A held Shift was for the keys typed meanwhile, not for the next one.
      if (_controller.isCapsLocked) {
        _controller.tapAction(const KeyboardAction.capsLock());
      }
      if (_controller.isShifted) _controller.setShift(false);
    } else if (isTap &&
        !_controller.isCapsLocked &&
        _controller.isShifted == held.wasShifted) {
      // Between a tap and the hold that locks capitals the engine does
      // nothing, but a slow tap is still a tap.
      _controller.setShift(!held.wasShifted);
    } else if (!isTap && !held.wasShifted && _controller.isShifted) {
      _controller.setShift(false);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _handleDown,
    onPointerMove: _handleMove,
    onPointerUp: _handleUp,
    onPointerCancel: _handleCancel,
    child: widget.child,
  );
}
