import 'dart:ui' show TextDirection, Tristate;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemChannels;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathPosition, MathSelection, SlotSegment;

/// Records messages sent to the platform accessibility channel.
List<String> _recordAnnouncements(WidgetTester tester) {
  final messages = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
        dynamic message,
      ) async {
        if (message is Map && message['type'] == 'announce') {
          final data = message['data'] as Map;
          messages.add(data['message'] as String);
        }
        return null;
      });
  return messages;
}

void _stopRecording(WidgetTester tester) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        null,
      );
}

/// Clipboard whose platform side holds text the in-process mirror has not
/// seen yet (copied by another app). `getPlainText` refreshes the mirror,
/// mirroring `SystemMathClipboard`.
final class _ExternalClipboard extends MathClipboard {
  String? _mirror;
  String platformText = 'x';

  @override
  String? read() => _mirror;

  @override
  void write(String text) => _mirror = text;

  @override
  void clear() => _mirror = null;

  @override
  Future<void> setPlainText(String text) async {
    _mirror = text;
    platformText = text;
  }

  @override
  Future<String?> getPlainText() async {
    _mirror = platformText;
    return platformText;
  }
}

Widget _field(
  MathEditingController controller, {
  FocusNode? focusNode,
  MathClipboard? clipboard,
  InputDecoration decoration = const InputDecoration(),
  String? semanticLabel,
  TextDirection textDirection = TextDirection.ltr,
}) {
  return MaterialApp(
    home: Directionality(
      textDirection: textDirection,
      child: Scaffold(
        body: MathField(
          key: const Key('field'),
          controller: controller,
          focusNode: focusNode,
          clipboard: clipboard,
          decoration: decoration,
          semanticLabel: semanticLabel,
          // Text-field semantics are claimed when the system input is
          // active; the OS keyboard is irrelevant to the widget test itself.
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

SemanticsData _data(WidgetTester tester) => tester
    .getSemantics(find.byKey(const ValueKey<String>('math-field-semantics')))
    .getSemanticsData();

void _perform(WidgetTester tester, SemanticsAction action, [Object? args]) {
  final node = tester.getSemantics(
    find.byKey(const ValueKey<String>('math-field-semantics')),
  );
  node.owner!.performAction(node.id, action, args);
}

void main() {
  group('text-field semantics', () {
    testWidgets('the field exposes a focused text-field node with actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: 'ab');
      final focusNode = FocusNode();
      await tester.pumpWidget(_field(controller, focusNode: focusNode));
      focusNode.requestFocus();
      await tester.pump();

      final data = _data(tester);
      check(data.flagsCollection.isTextField).isTrue;
      check(data.flagsCollection.isFocused).equals(Tristate.isTrue);
      check(data.hasAction(SemanticsAction.setSelection)).isTrue;
      check(data.value).equals('a b');
      handle.dispose();
    });

    testWidgets('outgoing text selection uses the normalized effective range', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      final fraction = controller.document.root.children.single as FractionNode;
      final raw = MathSelection(
        base: MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 1,
        ),
        extent: MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
          offset: 0,
        ),
      );
      await tester.pumpWidget(_field(controller));
      controller.selection = raw;
      await tester.pump();
      await tester.pump();

      final data = _data(tester);
      check(data.value).equals('a over b');
      check(data.textSelection!.baseOffset).equals(0);
      check(data.textSelection!.extentOffset).equals(data.value.length);
      check(controller.selection).equals(raw);
      handle.dispose();
    });

    testWidgets('incoming text selection keeps raw cross-slot endpoints', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      final fraction = controller.document.root.children.single as FractionNode;
      await tester.pumpWidget(_field(controller));
      await tester.pump();

      _perform(tester, SemanticsAction.setSelection, <String, int>{
        'base': 1,
        'extent': 7,
      });
      await tester.pump();

      check(controller.selection.base).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 1,
        ),
      );
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
          offset: 0,
        ),
      );
      handle.dispose();
    });

    testWidgets('the accessible name follows the visual label and helper', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: '42');
      await tester.pumpWidget(
        _field(
          controller,
          decoration: const InputDecoration(
            labelText: 'Number-only math field',
            helperText: 'Digits only',
          ),
        ),
      );

      final data = _data(tester);
      check(data.label).equals('Number-only math field');
      check(data.hint).equals('Digits only');
      check(data.textDirection).equals(TextDirection.ltr);
      handle.dispose();
    });

    testWidgets('validation errors are announced instead of helper text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: 'x');
      await tester.pumpWidget(
        _field(
          controller,
          decoration: const InputDecoration(
            labelText: 'Number-only math field',
            helperText: 'Digits only',
            errorText: 'Enter a number',
          ),
        ),
      );

      check(_data(tester).hint).equals('Enter a number');
      handle.dispose();
    });

    testWidgets('semanticLabel overrides the visual label and follows RTL', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: '42');
      await tester.pumpWidget(
        _field(
          controller,
          decoration: const InputDecoration(labelText: 'Number'),
          semanticLabel: 'العدد',
          textDirection: TextDirection.rtl,
        ),
      );

      final data = _data(tester);
      check(data.label).equals('العدد');
      check(data.textDirection).equals(TextDirection.rtl);
      handle.dispose();
    });

    testWidgets('cut and copy appear only with a selection', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: 'ab');
      await tester.pumpWidget(_field(controller));

      var data = _data(tester);
      check(data.hasAction(SemanticsAction.copy)).isFalse;
      check(data.hasAction(SemanticsAction.cut)).isFalse;

      final focusNode = FocusNode();
      await tester.pumpWidget(_field(controller, focusNode: focusNode));
      focusNode.requestFocus();
      await tester.pump();
      await _press(
        tester,
        LogicalKeyboardKey.keyA,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      data = _data(tester);
      check(data.hasAction(SemanticsAction.copy)).isTrue;
      check(data.hasAction(SemanticsAction.cut)).isTrue;
      handle.dispose();
    });

    testWidgets('paste appears only when the clipboard has content', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: 'ab');
      await tester.pumpWidget(_field(controller));
      var data = _data(tester);
      check(data.hasAction(SemanticsAction.paste)).isFalse;

      await tester.pumpWidget(
        _field(controller, clipboard: InMemoryMathClipboard(initialText: 'x')),
      );
      data = _data(tester);
      check(data.hasAction(SemanticsAction.paste)).isTrue;
      handle.dispose();
    });

    testWidgets('focus refreshes the clipboard mirror for external copies', (
      tester,
    ) async {
      // The synchronous mirror only knows writes made through this
      // instance, so text copied by another app never enabled Paste until
      // focus re-read the platform clipboard.
      final handle = tester.ensureSemantics();
      final clipboard = _ExternalClipboard();
      final controller = MathEditingController(initialLatex: 'ab');
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _field(controller, focusNode: focus, clipboard: clipboard),
      );
      check(_data(tester).hasAction(SemanticsAction.paste)).isFalse;

      focus.requestFocus();
      await tester.pump();
      await tester.pump();

      check(_data(tester).hasAction(SemanticsAction.paste)).isTrue;
      handle.dispose();
    });

    testWidgets('focus refresh drops stale platform clipboard text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final messenger = tester.binding.defaultBinaryMessenger;
      var hasStrings = true;
      var getDataCalls = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.hasStrings') {
          return <String, Object?>{'value': hasStrings};
        }
        if (call.method == 'Clipboard.getData') {
          getDataCalls++;
          return hasStrings ? <String, Object?>{'text': 'x'} : null;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final clipboard = SystemMathClipboard();
      final controller = MathEditingController(initialLatex: 'ab');
      addTearDown(controller.dispose);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _field(controller, focusNode: focus, clipboard: clipboard),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.pump();
      check(getDataCalls).equals(0);
      check(_data(tester).hasAction(SemanticsAction.paste)).isTrue;

      // An external clear/non-text copy leaves no plain text on the platform.
      clipboard.write('stale');
      focus.unfocus();
      await tester.pump();
      hasStrings = false;
      focus.requestFocus();
      await tester.pump();
      await tester.pump();
      check(getDataCalls).equals(0);
      check(clipboard.read()).isNull;
      check(_data(tester).hasAction(SemanticsAction.paste)).isFalse;
      handle.dispose();
    });

    testWidgets('readOnly keeps selection and copy but drops cut and paste', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final clipboard = InMemoryMathClipboard(initialText: 'x');
      final controller = MathEditingController(initialLatex: 'ab');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(
              controller: controller,
              clipboard: clipboard,
              readOnly: true,
            ),
          ),
        ),
      );

      // Spoken value is "a b"; [0, 1) selects the first atom.
      _perform(tester, SemanticsAction.setSelection, <String, int>{
        'base': 0,
        'extent': 1,
      });
      await tester.pump();
      final data = _data(tester);
      check(data.hasAction(SemanticsAction.setSelection)).isTrue;
      check(data.hasAction(SemanticsAction.copy)).isTrue;
      check(data.hasAction(SemanticsAction.cut)).isFalse;
      check(data.hasAction(SemanticsAction.paste)).isFalse;
      handle.dispose();
    });

    testWidgets(
      'set-selection, copy, cut and paste actions edit the document',
      (tester) async {
        final handle = tester.ensureSemantics();
        final clipboard = InMemoryMathClipboard();
        final controller = MathEditingController(initialLatex: 'abcd');
        await tester.pumpWidget(_field(controller, clipboard: clipboard));

        // Offsets index the spoken value "a b c d", so the range for
        // "bc" is [1, 5) — not the old linear caret-list indices [1, 3].
        _perform(tester, SemanticsAction.setSelection, <String, int>{
          'base': 1,
          'extent': 5,
        });
        await tester.pump();
        check(controller.selectedLatex).equals('bc');

        _perform(tester, SemanticsAction.copy);
        await tester.pump();
        check(clipboard.read()).equals('bc');

        _perform(tester, SemanticsAction.cut);
        await tester.pump();
        check(controller.latex).equals('ad');

        _perform(tester, SemanticsAction.paste);
        await tester.pump();
        await tester.pump();
        check(controller.latex).equals('abcd');
        handle.dispose();
      },
    );
  });

  group('debounced caret announcements', () {
    testWidgets('the active raw extent announces its enclosing slot', (
      tester,
    ) async {
      final messages = _recordAnnouncements(tester);
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      final fraction = controller.document.root.children.single as FractionNode;
      final focusNode = FocusNode();
      await tester.pumpWidget(_field(controller, focusNode: focusNode));
      focusNode.requestFocus();
      await tester.pump();

      controller.selection = MathSelection(
        base: MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 1,
        ),
        extent: MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
          offset: 0,
        ),
      );
      await tester.pump();
      check(messages.isEmpty).isTrue;
      await tester.pump(const Duration(milliseconds: 300));
      check(messages)
          .deepEquals(<String>['in denominator, start of container']);

      _stopRecording(tester);
      handle.dispose();
    });

    testWidgets('a caret move into a slot is announced once', (tester) async {
      final messages = _recordAnnouncements(tester);
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      final focusNode = FocusNode();
      await tester.pumpWidget(_field(controller, focusNode: focusNode));
      focusNode.requestFocus();
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      check(messages.isEmpty).isTrue;
      await tester.pump(const Duration(milliseconds: 299));
      check(messages.isEmpty).isTrue;
      await tester.pump(const Duration(milliseconds: 1));
      check(messages).deepEquals(<String>['in denominator, end of container']);

      _stopRecording(tester);
      handle.dispose();
    });

    testWidgets('rapid moves collapse into one announcement', (tester) async {
      final messages = _recordAnnouncements(tester);
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      final focusNode = FocusNode();
      await tester.pumpWidget(_field(controller, focusNode: focusNode));
      focusNode.requestFocus();
      await tester.pump();

      // Four lefts from the root end land at the start of the numerator,
      // crossing the denominator on the way. Only the final slot is spoken.
      for (var i = 0; i < 4; i++) {
        await _press(tester, LogicalKeyboardKey.arrowLeft);
      }
      check(messages.isEmpty).isTrue;
      await tester.pump(const Duration(milliseconds: 300));
      check(messages).deepEquals(<String>['in numerator, start of container']);

      _stopRecording(tester);
      handle.dispose();
    });

    testWidgets('leaving a slot cancels a pending announcement', (
      tester,
    ) async {
      final messages = _recordAnnouncements(tester);
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      final focusNode = FocusNode();
      await tester.pumpWidget(_field(controller, focusNode: focusNode));
      focusNode.requestFocus();
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 400));
      check(messages.isEmpty).isTrue;

      _stopRecording(tester);
      handle.dispose();
    });
  });
}
