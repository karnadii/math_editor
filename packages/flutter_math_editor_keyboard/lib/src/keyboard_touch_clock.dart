/// When the keys were touched, rather than when the app got to it.
///
/// The engine tells a double tap by the time between two taps, and it reads a
/// clock as it handles each one. On a busy phone the second tap waits for the
/// frame the first one asked for: two quick taps then look slow, and two slow
/// ones can look quick. Every touch carries the time it happened, so this
/// clock shows that time while a touch is handled.
library;

import 'dart:async' show scheduleMicrotask;

import 'package:flutter/widgets.dart';

/// A clock that stands at the time of a touch while the touch is handled.
class KeyTouchClock {
  /// Touches of two fingers can arrive a little out of order. A bigger step
  /// back means that the times count from another start.
  static const Duration _restart = Duration(seconds: 1);

  final Stopwatch _sinceStart = Stopwatch()..start();

  /// From the times of the touches to [_sinceStart]. It stays the same, so the
  /// time between two touches is exactly theirs.
  Duration? _offset;
  Duration _lastTimeStamp = Duration.zero;
  Duration? _touchTime;

  /// The time of the touch being handled, or else the time now.
  ///
  /// Only the difference between two readings means anything.
  DateTime now() => DateTime.fromMicrosecondsSinceEpoch(
    (_touchTime ?? _sinceStart.elapsed).inMicroseconds,
    isUtc: true,
  );

  /// Stands at the time of [event] until everything has handled it.
  void follow(PointerEvent event) {
    final timeStamp = event.timeStamp;
    if (timeStamp == Duration.zero) {
      // A made up touch, as in most tests. It happens as it arrives.
      _touchTime = null;
      return;
    }
    var offset = _offset;
    if (offset == null || _lastTimeStamp - timeStamp > _restart) {
      offset = _offset = _sinceStart.elapsed - timeStamp;
    }
    _lastTimeStamp = timeStamp;
    _touchTime = timeStamp + offset;
    scheduleMicrotask(() => _touchTime = null);
  }
}

/// Sets [clock] by the touches of the keyboards in [child].
class KeyTouchTimes extends StatelessWidget {
  /// Follows the touches of [child].
  const KeyTouchTimes({super.key, required this.clock, required this.child});

  /// The clock of the keyboards in [child].
  final KeyTouchClock clock;

  /// The keyboards.
  final Widget child;

  // The engine's keys are gesture recognizers, and those hear of a touch after
  // every `Listener`: the clock is set by then.
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: clock.follow,
    onPointerMove: clock.follow,
    onPointerUp: clock.follow,
    child: child,
  );
}
