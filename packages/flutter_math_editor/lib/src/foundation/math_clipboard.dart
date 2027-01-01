/// Clipboard ports used by math copy/cut/paste.
///
/// Kept in `foundation/` so both the controller and the input layer can depend
/// on the port without importing each other. Two fronts are exposed: a
/// synchronous in-process surface used by the hardware-key input actions
/// and an asynchronous platform surface used by the controller's
/// clipboard methods. Every clipboard instance owns its own mirror;
/// there is no process-wide singleton.
library;

import 'package:flutter/services.dart' show Clipboard, ClipboardData;

/// The minimum clipboard surface the math editor needs.
///
/// Extend this class and implement [setPlainText] and [getPlainText]. The
/// synchronous copy that [read], [write] and [clear] work on is kept here. A
/// method added in a later release, such as one for a richer format, always
/// has a default body, so an existing subclass keeps compiling. That is why
/// this class cannot be implemented.
abstract base class MathClipboard {
  String? _text;

  /// Reads the last text written through this clipboard, or `null` when empty.
  String? read() => _text;

  /// Stores [text] synchronously for the input action path.
  void write(String text) => _text = text;

  /// Discards the stored text.
  void clear() => _text = null;

  /// Writes [text] to the platform clipboard.
  Future<void> setPlainText(String text);

  /// Reads the platform clipboard, returning `null` when empty/unavailable.
  Future<String?> getPlainText();
}

/// A [MathClipboard] backed by Flutter's platform clipboard.
///
/// The synchronous [read]/[write]/[clear] methods use a per-instance mirror;
/// [getPlainText] refreshes that mirror from the platform. Input callers await
/// (or chain) [getPlainText] before pasting so text copied by another app is
/// visible; the synchronous surface exists only for callers that manage the
/// refresh themselves.
final class SystemMathClipboard extends MathClipboard {
  @override
  Future<void> setPlainText(String text) async {
    _text = text;
    await Clipboard.setData(ClipboardData(text: text));
  }

  @override
  Future<String?> getPlainText() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    // An external clear or non-text copy invalidates old local text.
    _text = data?.text;
    return data?.text;
  }
}

/// An in-memory [MathClipboard] for tests and headless use.
final class InMemoryMathClipboard extends MathClipboard {
  /// Creates a clipboard, optionally seeded with [initialText].
  InMemoryMathClipboard({String? initialText}) {
    _text = initialText;
  }

  /// The current contents, exposed for tests and diagnostics.
  String? get text => _text;

  @override
  Future<void> setPlainText(String text) async => _text = text;

  @override
  Future<String?> getPlainText() async => _text;
}

/// Reports whether [clipboard] currently holds non-empty plain text without
/// reading clipboard contents on platforms where full reads trigger a
/// paste-access prompt or toast (such as iOS 16+ and Android 12+).
Future<bool> mathClipboardHasPlainText(MathClipboard clipboard) async {
  if (clipboard is SystemMathClipboard) {
    return Clipboard.hasStrings();
  }
  if (clipboard is InMemoryMathClipboard) {
    return clipboard.read()?.isNotEmpty ?? false;
  }
  final text = await clipboard.getPlainText();
  return text != null && text.isNotEmpty;
}
