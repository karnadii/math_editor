/// Repeating-ticker driver for the blinking caret.
///
/// The controller owns a single [Ticker] obtained from a [TickerProvider] and
/// invokes its callback once every [kCaretBlinkPeriod] (500 ms). It is used by
/// `RenderMathEditableBox`, which flips its `caretVisible` flag and calls
/// `markNeedsPaint()` in response: blinking never triggers layout.
library;

import 'package:flutter/scheduler.dart';

/// One caret blink half-cycle: visible for 500 ms, hidden for 500 ms, and so
/// on. The caret completes a full on/off cycle every 1000 ms.
const Duration kCaretBlinkPeriod = Duration(milliseconds: 500);

/// Drives caret blinking with one repeating [Ticker].
///
/// Create a single controller per render object and call [dispose] from that
/// object's `dispose()`. The ticker is created once and only started/stopped,
/// so the controller works with both `SingleTickerProviderStateMixin` and
/// `TickerProviderStateMixin`.
class CaretBlinkController {
  /// Creates a controller that ticks through [provider].
  ///
  /// [onBlink] runs once at the end of every [period] while the ticker runs.
  CaretBlinkController({
    required TickerProvider provider,
    this.period = kCaretBlinkPeriod,
    required this.onBlink,
  }) {
    _ticker = provider.createTicker(_onTick);
  }

  /// Length of one blink half-cycle.
  final Duration period;

  /// Called once per completed [period] while the ticker is running.
  final VoidCallback onBlink;

  Ticker? _ticker;
  Duration _lastElapsed = Duration.zero;

  /// Whether the underlying [Ticker] is currently running.
  bool get isRunning => _ticker?.isActive ?? false;

  /// Starts (or resumes) the repeating ticker.
  void start() {
    if (isRunning) return;
    // A restarted Ticker reports elapsed from zero again.
    _lastElapsed = Duration.zero;
    _ticker?.start();
  }

  /// Restarts the blink period from zero.
  void restart() {
    _ticker?.stop();
    _lastElapsed = Duration.zero;
    _ticker?.start();
  }

  /// Stops the repeating ticker without disposing it.
  void stop() => _ticker?.stop();

  void _onTick(Duration elapsed) {
    final milliseconds = period.inMilliseconds;
    if (milliseconds <= 0) return;
    final delta = elapsed - _lastElapsed;
    if (delta.inMilliseconds < milliseconds) return;
    // A long frame gap may span several half-cycles. Keep the leftover time
    // so the blink phase stays aligned with the 500 ms cadence.
    final cycles = delta.inMilliseconds ~/ milliseconds;
    _lastElapsed += Duration(milliseconds: cycles * milliseconds);
    if (cycles.isOdd) onBlink();
  }

  /// Releases the underlying [Ticker]. Call once during disposal.
  void dispose() {
    final ticker = _ticker;
    if (ticker == null) return;
    ticker
      ..stop()
      ..dispose();
    _ticker = null;
  }
}
