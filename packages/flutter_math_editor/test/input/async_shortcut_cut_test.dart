import 'dart:async';

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey, TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';

import 'raw_latex_test_support.dart';

final class _GatedClipboard extends MathClipboard {
  final pending = Completer<void>();
  String? _text;
  String? attempted;

  @override
  String? read() => _text;

  @override
  void write(String text) => _text = text;

  @override
  void clear() => _text = null;

  @override
  Future<String?> getPlainText() async => _text;

  @override
  Future<void> setPlainText(String text) async {
    attempted = text;
    await pending.future;
    _text = text;
  }
}

Future<void> _shortcut(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool mac = false,
}) => pressKey(
  tester,
  key,
  modifier: mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft,
);

void main() {
  for (final mac in [false, true]) {
    testWidgets('${mac ? 'Cmd' : 'Ctrl'}+X waits for success and undoes once', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = mac
          ? TargetPlatform.macOS
          : TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = MathEditingController(initialLatex: 'abc');
      final clipboard = _GatedClipboard();
      await pumpRawField(tester, controller, clipboard: clipboard);
      await _shortcut(tester, LogicalKeyboardKey.keyA, mac: mac);
      await _shortcut(tester, LogicalKeyboardKey.keyX, mac: mac);
      final beforeWrite = controller.latex;
      clipboard.pending.complete();
      await tester.pump();
      check(beforeWrite).equals('abc');
      check(clipboard.attempted).equals('abc');
      check(controller.latex).isEmpty;
      await _shortcut(tester, LogicalKeyboardKey.keyZ, mac: mac);
      check(controller.latex).equals('abc');
      check(controller.canUndo).isFalse;
    });
  }

  testWidgets('cut undo is separate from the preceding typing burst', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = _GatedClipboard();
    await pumpRawField(tester, controller, clipboard: clipboard);
    await pressKey(tester, LogicalKeyboardKey.keyC, character: 'c');
    check(controller.latex).equals('abc');
    await _shortcut(tester, LogicalKeyboardKey.keyA);
    await _shortcut(tester, LogicalKeyboardKey.keyX);
    clipboard.pending.complete();
    await tester.pump();
    check(controller.latex).isEmpty;
    await _shortcut(tester, LogicalKeyboardKey.keyZ);
    check(controller.latex).equals('abc');
    await _shortcut(tester, LogicalKeyboardKey.keyZ);
    check(controller.latex).equals('ab');
  });

  testWidgets('failed structured cut preserves selection and history', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'abc');
    final clipboard = _GatedClipboard();
    await pumpRawField(tester, controller, clipboard: clipboard);
    await _shortcut(tester, LogicalKeyboardKey.keyA);
    final baseline = controller.value;
    await _shortcut(tester, LogicalKeyboardKey.keyX);
    clipboard.pending.completeError(StateError('clipboard unavailable'));
    await tester.pump();
    check(controller.value).equals(baseline);
    check(controller.canUndo).isFalse;
    check(tester.takeException()).isNull;
  });

  testWidgets('pending structured cut never deletes a changed selection', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'abc');
    final clipboard = _GatedClipboard();
    await pumpRawField(tester, controller, clipboard: clipboard);
    await _shortcut(tester, LogicalKeyboardKey.keyA);
    await _shortcut(tester, LogicalKeyboardKey.keyX);
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    clipboard.pending.complete();
    await tester.pump();
    check(clipboard.attempted).equals('abc');
    check(controller.latex).equals('abc');
    check(controller.canUndo).isFalse;
  });

  const rawSource = r'\mathbb{R}';
  for (final outcome in ['success', 'failure', 'selection', 'session']) {
    testWidgets('raw-source cut handles delayed $outcome', (tester) async {
      final clipboard = _GatedClipboard();
      final controller = MathEditingController(initialLatex: '$rawSource+x');
      final raw = firstRaw(controller);
      await pumpRawField(tester, controller, clipboard: clipboard);
      final baseline = controller.latex;
      await doubleTapRaw(tester, raw);
      await updatePlatform(
        tester,
        rawSource,
        selection: const TextSelection(baseOffset: 2, extentOffset: 4),
      );
      await _shortcut(tester, LogicalKeyboardKey.keyX);
      final beforeWrite = sourceOf(controller, raw.id);
      if (outcome == 'selection') {
        await updatePlatform(
          tester,
          rawSource,
          selection: TextSelection.collapsed(offset: rawSource.length),
        );
      } else if (outcome == 'session') {
        await pressKey(tester, LogicalKeyboardKey.escape);
      }

      if (outcome == 'failure') {
        clipboard.pending.completeError(StateError('clipboard unavailable'));
      } else {
        clipboard.pending.complete();
      }
      await tester.pump();
      check(beforeWrite).equals(rawSource);
      check(clipboard.attempted).equals('at');
      if (outcome == 'session') {
        check(controller.latex).equals(baseline);
      } else if (outcome == 'success') {
        check(sourceOf(controller, raw.id)).equals(r'\mhbb{R}');
        await pressKey(tester, LogicalKeyboardKey.enter);
        await _shortcut(tester, LogicalKeyboardKey.keyZ);
        check(controller.latex).equals(baseline);
      } else {
        check(sourceOf(controller, raw.id)).equals(rawSource);
      }
      check(tester.takeException()).isNull;
    });
  }
}
