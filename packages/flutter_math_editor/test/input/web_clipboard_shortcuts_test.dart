/// Regression tests for macOS overlapping shortcuts and web clipboard/paste
/// behavior (no probing on focus/right-click, DOM input mounted under
/// `TextInputType.none`, and native paste delivery via text deltas).
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodCall, SystemChannels, TextInputType;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_math_editor/src/widgets/math_field_web_behavior.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        FractionNode,
        MathPosition,
        MathSelection,
        RawLatexNode,
        SlotSegment,
        SymbolNode,
        TextNode;

final class _CountingClipboard extends MathClipboard {
  _CountingClipboard({String? initialText}) : _text = initialText;

  String? _text;
  int getPlainTextCalls = 0;
  int setPlainTextCalls = 0;

  @override
  String? read() => _text;

  @override
  void write(String text) => _text = text;

  @override
  void clear() => _text = null;

  @override
  Future<void> setPlainText(String text) async {
    setPlainTextCalls++;
    _text = text;
  }

  @override
  Future<String?> getPlainText() async {
    getPlainTextCalls++;
    return _text;
  }
}

void _usePlatform(TargetPlatform platform) {
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

Widget _wrapField(
  MathEditingController controller, {
  bool webBehavior = true,
  MathClipboard? clipboard,
  FocusNode? focusNode,
  bool autofocus = false,
  bool readOnly = false,
  MathKeyboardType keyboardType = MathKeyboardType.system,
}) => MaterialApp(
  home: Scaffold(
    body: MathFieldWebBehavior(
      enabled: webBehavior,
      child: MathField(
        key: const Key('field'),
        controller: controller,
        clipboard: clipboard,
        focusNode: focusNode,
        autofocus: autofocus,
        readOnly: readOnly,
        keyboardType: keyboardType,
      ),
    ),
  ),
);

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

Offset _glyphPoint(RenderMathEditableBox box, int offset) => box.localToGlobal(
  box.hitMap.caretRect(MathPosition(offset: offset)).center,
);

Future<void> _rightClick(WidgetTester tester, Offset point) async {
  final gesture = await tester.startGesture(
    point,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryButton,
  );
  await gesture.up();
  await tester.pump();
  await tester.pump();
}

final class _FakeTextInput {
  _FakeTextInput(this.tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.textInput,
      _handleCall,
    );
    addTearDown(tester.testTextInput.register);
  }

  final WidgetTester tester;
  int? clientId;
  bool isVisible = false;
  Map<String, dynamic>? setClientArgs;
  Map<String, dynamic>? editingState;

  Future<Object?> _handleCall(MethodCall call) async {
    switch (call.method) {
      case 'TextInput.setClient':
        final args = call.arguments as List<dynamic>;
        clientId = args[0] as int;
        setClientArgs = args[1] as Map<String, dynamic>;
      case 'TextInput.clearClient':
        clientId = null;
        isVisible = false;
      case 'TextInput.show':
        isVisible = true;
      case 'TextInput.hide':
        isVisible = false;
      case 'TextInput.updateConfig':
        setClientArgs = call.arguments as Map<String, dynamic>;
      case 'TextInput.setEditingState':
        editingState = call.arguments as Map<String, dynamic>;
    }
    return null;
  }

  Future<void> sendInsertionDelta({
    required String oldText,
    required String inserted,
    required int offset,
  }) async {
    final caret = offset + inserted.length;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall('TextInputClient.updateEditingStateWithDeltas', <dynamic>[
          clientId ?? -1,
          <String, dynamic>{
            'deltas': <Map<String, dynamic>>[
              <String, dynamic>{
                'oldText': oldText,
                'deltaStart': offset,
                'deltaEnd': offset,
                'deltaText': inserted,
                'selectionBase': caret,
                'selectionExtent': caret,
                'composingBase': -1,
                'composingExtent': -1,
              },
            ],
          },
        ]),
      ),
      (_) {},
    );
    await tester.pump();
  }
}

Future<void> _sendChordWithoutKeyUp(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

void main() {
  group('overlapping and macOS key-guard chords', () {
    testWidgets(
      'Cmd+A without keyA up followed by Cmd+C, Cmd+X, Ctrl+C and Ctrl+X work',
      (tester) async {
        _usePlatform(TargetPlatform.macOS);
        for (final (modifier, actionKey, cuts)
            in <(LogicalKeyboardKey, LogicalKeyboardKey, bool)>[
              (LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.keyC, false),
              (LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.keyX, true),
              (LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyC, false),
              (LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyX, true),
            ]) {
          final controller = MathEditingController(initialLatex: 'ab');
          final clipboard = _CountingClipboard();
          final focus = FocusNode();
          addTearDown(controller.dispose);
          addTearDown(focus.dispose);

          await tester.pumpWidget(
            _wrapField(
              controller,
              webBehavior: false,
              clipboard: clipboard,
              focusNode: focus,
            ),
          );
          focus.requestFocus();
          await tester.pump();

          // Simulate macOS suppressing keyup for 'a' after Cmd+A.
          await _sendChordWithoutKeyUp(
            tester,
            LogicalKeyboardKey.metaLeft,
            LogicalKeyboardKey.keyA,
          );
          check(controller.selectedLatex).equals('ab');

          await _sendChordWithoutKeyUp(tester, modifier, actionKey);
          await tester.pump();
          check(clipboard.read()).equals('ab');
          check(controller.latex).equals(cuts ? '' : 'ab');

          // Release synthesized held keys so the next iteration starts clean.
          await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(actionKey);
          await tester.pump();
        }
      },
    );

    testWidgets('overlapping Ctrl+A -> Ctrl+C and Ctrl+X work', (tester) async {
      _usePlatform(TargetPlatform.linux);
      for (final (actionKey, cuts) in <(LogicalKeyboardKey, bool)>[
        (LogicalKeyboardKey.keyC, false),
        (LogicalKeyboardKey.keyX, true),
      ]) {
        final controller = MathEditingController(initialLatex: 'xy');
        final clipboard = _CountingClipboard();
        final focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);

        await tester.pumpWidget(
          _wrapField(
            controller,
            webBehavior: false,
            clipboard: clipboard,
            focusNode: focus,
          ),
        );
        focus.requestFocus();
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
        await tester.pump();
        await tester.sendKeyDownEvent(actionKey);
        await tester.pump();
        await tester.sendKeyUpEvent(actionKey);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        check(clipboard.read()).equals('xy');
        check(controller.latex).equals(cuts ? '' : 'xy');
      }
    });
  });

  group('web no-probe clipboard behavior', () {
    testWidgets('focus and autofocus never call getPlainText on web', (
      tester,
    ) async {
      _usePlatform(TargetPlatform.macOS);
      final handle = tester.ensureSemantics();

      final controller = MathEditingController(initialLatex: 'ab');
      final clipboard = _CountingClipboard();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await tester.pumpWidget(
        _wrapField(
          controller,
          clipboard: clipboard,
          focusNode: focus,
          autofocus: true,
        ),
      );
      await tester.pump();
      await tester.pump();

      check(clipboard.getPlainTextCalls).equals(0);
      final node = tester.getSemantics(
        find.byKey(const ValueKey<String>('math-field-semantics')),
      );
      check(node.getSemanticsData().hasAction(SemanticsAction.paste)).isTrue;

      focus.unfocus();
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      await tester.pump();
      check(clipboard.getPlainTextCalls).equals(0);

      await tester.pumpWidget(
        _wrapField(
          controller,
          clipboard: clipboard,
          focusNode: focus,
          readOnly: true,
        ),
      );
      await tester.pump();
      final roNode = tester.getSemantics(
        find.byKey(const ValueKey<String>('math-field-semantics')),
      );
      check(roNode.getSemanticsData().hasAction(SemanticsAction.paste)).isFalse;
      handle.dispose();
    });

    testWidgets(
      'right-click shows menu immediately without calling getPlainText on web',
      (tester) async {
        _usePlatform(TargetPlatform.macOS);
        final controller = MathEditingController(initialLatex: 'ab');
        final clipboard = _CountingClipboard();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapField(controller, clipboard: clipboard, autofocus: true),
        );
        await tester.pump();
        await tester.pump();

        await _rightClick(tester, _glyphPoint(_box(tester), 1));
        check(clipboard.getPlainTextCalls).equals(0);
        expect(find.text('Paste'), findsOneWidget);
        expect(find.text('Select all'), findsOneWidget);

        await tester.tapAt(_glyphPoint(_box(tester), 0));
        await tester.pump();

        controller.selection = MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 2),
        );
        await tester.pump();
        await tester.pump();

        await _rightClick(tester, _glyphPoint(_box(tester), 1));
        check(clipboard.getPlainTextCalls).equals(0);
        expect(find.text('Cut'), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);
        expect(find.text('Paste'), findsOneWidget);
        expect(find.text('Select all'), findsOneWidget);
      },
    );

    testWidgets(
      'touch long-press shows Paste immediately without probing on web',
      (tester) async {
        _usePlatform(TargetPlatform.android);
        final controller = MathEditingController();
        final clipboard = _CountingClipboard();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapField(controller, clipboard: clipboard, autofocus: true),
        );
        await tester.pump();
        await tester.pump();

        await tester.longPressAt(_glyphPoint(_box(tester), 0));
        await tester.pump();
        await tester.pump();

        check(clipboard.getPlainTextCalls).equals(0);
        expect(find.text('Paste'), findsOneWidget);
      },
    );
  });

  group('web DOM input and native paste', () {
    testWidgets('TextInputType.none calls TextInput.show on web', (
      tester,
    ) async {
      _usePlatform(TargetPlatform.macOS);
      final input = _FakeTextInput(tester);
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await tester.pumpWidget(
        _wrapField(
          controller,
          focusNode: focus,
          keyboardType: MathKeyboardType.none,
        ),
      );
      focus.requestFocus();
      await tester.pump();

      check(input.isVisible).isTrue;
      final inputType =
          input.setClientArgs!['inputType'] as Map<String, dynamic>;
      check(inputType['name']).equals(TextInputType.none.toJson()['name']);
    });

    testWidgets(
      'Cmd+V on macOS web skips Clipboard.getData and decodes delta as LaTeX',
      (tester) async {
        _usePlatform(TargetPlatform.macOS);
        final input = _FakeTextInput(tester);
        var clipboardGetCalls = 0;
        var clipboardHasStringsCalls = 0;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.getData') clipboardGetCalls++;
          if (call.method == 'Clipboard.hasStrings') {
            clipboardHasStringsCalls++;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final controller = MathEditingController(initialLatex: 'ab');
        final focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);

        await tester.pumpWidget(_wrapField(controller, focusNode: focus));
        focus.requestFocus();
        await tester.pump();

        controller.selection = MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 2),
        );
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        final handled = await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();

        check(handled).isFalse;
        check(clipboardGetCalls).equals(0);
        check(clipboardHasStringsCalls).equals(0);

        await input.sendInsertionDelta(
          oldText: 'ab',
          inserted: r'\frac{1}{2}',
          offset: 2,
        );

        check(controller.latex).equals(r'\frac{1}{2}');
        check(controller.document.root.children.single).isA<FractionNode>();
        check(input.editingState!['text']).equals(r'\frac{1}{2}');

        controller.undo();
        await tester.pump();
        check(controller.latex).equals('ab');
      },
    );

    testWidgets(
      'Ctrl+V on Linux web skips Clipboard.getData and decodes delta',
      (tester) async {
        _usePlatform(TargetPlatform.linux);
        final input = _FakeTextInput(tester);
        var clipboardGetCalls = 0;
        var clipboardHasStringsCalls = 0;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.getData') clipboardGetCalls++;
          if (call.method == 'Clipboard.hasStrings') {
            clipboardHasStringsCalls++;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final controller = MathEditingController(initialLatex: 'x');
        final focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);

        await tester.pumpWidget(_wrapField(controller, focusNode: focus));
        focus.requestFocus();
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        final handled = await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        check(handled).isFalse;
        check(clipboardGetCalls).equals(0);
        check(clipboardHasStringsCalls).equals(0);

        await input.sendInsertionDelta(oldText: 'x', inserted: '+1', offset: 1);

        check(controller.latex).equals('x+1');
      },
    );

    testWidgets(
      'native paste works in text mode and raw-LaTeX mode and is blocked in readOnly',
      (tester) async {
        _usePlatform(TargetPlatform.macOS);
        final input = _FakeTextInput(tester);

        // Text mode
        final textController = MathEditingController(
          initialLatex: r'\text{hi}',
        );
        final textFocus = FocusNode();
        addTearDown(textController.dispose);
        addTearDown(textFocus.dispose);
        final textNode =
            textController.document.root.children.single as TextNode;
        textController.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: [SlotSegment(textNode.id, 0)],
            offset: textNode.body.length,
          ),
        );

        await tester.pumpWidget(
          _wrapField(textController, focusNode: textFocus),
        );
        textFocus.requestFocus();
        await tester.pump();

        await _sendChordWithoutKeyUp(
          tester,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.keyV,
        );
        await input.sendInsertionDelta(
          oldText: 'hi',
          inserted: ' there',
          offset: 2,
        );
        check(textController.latex).equals(r'\text{hi\ there}');

        // Read-only blocks edits and resyncs mirror
        final roController = MathEditingController(initialLatex: 'xy');
        final roFocus = FocusNode();
        addTearDown(roController.dispose);
        addTearDown(roFocus.dispose);
        await tester.pumpWidget(
          _wrapField(roController, focusNode: roFocus, readOnly: true),
        );
        roFocus.requestFocus();
        await tester.pump();

        await _sendChordWithoutKeyUp(
          tester,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.keyV,
        );
        await input.sendInsertionDelta(oldText: 'xy', inserted: 'z', offset: 2);
        check(roController.latex).equals('xy');
        check(input.editingState!['text']).equals('xy');

        // Raw-LaTeX edit mode
        final rawController = MathEditingController(
          initialLatex: r'\mathbb{R}+x',
        );
        final rawFocus = FocusNode();
        addTearDown(rawController.dispose);
        addTearDown(rawFocus.dispose);
        await tester.pumpWidget(_wrapField(rawController, focusNode: rawFocus));
        rawFocus.requestFocus();
        await tester.pump();

        final box = _box(tester);
        final raw = rawController.document.root.children.first as RawLatexNode;
        final rawHit = box.hitMap.hitBoxes.firstWhere(
          (hit) => hit.ref.nodeId == raw.id,
        );
        final rawPoint = box.localToGlobal(rawHit.rect.center);
        await tester.tapAt(rawPoint);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(rawPoint);
        await tester.pump();

        rawController.selection = MathSelection(
          base: MathPosition(
            slotPath: rawController.selection.base.slotPath,
            offset: 2,
          ),
          extent: MathPosition(
            slotPath: rawController.selection.extent.slotPath,
            offset: 4,
          ),
        );
        await tester.pump();

        await _sendChordWithoutKeyUp(
          tester,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.keyV,
        );
        await input.sendInsertionDelta(
          oldText: r'\mathbb{R}',
          inserted: 'Z',
          offset: 10,
        );
        final textBody = rawController.document.root.children.first as TextNode;
        check(
          textBody.body.children
              .whereType<SymbolNode>()
              .map((n) => n.value)
              .join(),
        ).equals(r'\mZhbb{R}');
      },
    );

    testWidgets(
      'empty paste disarms after timeout and typing disarms immediately',
      (tester) async {
        _usePlatform(TargetPlatform.macOS);
        final input = _FakeTextInput(tester);
        final controller = MathEditingController(initialLatex: 'a');
        final focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);

        await tester.pumpWidget(_wrapField(controller, focusNode: focus));
        focus.requestFocus();
        await tester.pump();

        // Armed paste followed immediately by typing inserts literally (not as paste).
        await _sendChordWithoutKeyUp(
          tester,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.keyV,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.keyB, character: 'b');
        await tester.pump();
        check(controller.latex).equals('ab');

        // Armed paste with no delta expires cleanly after 100ms.
        await _sendChordWithoutKeyUp(
          tester,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.keyV,
        );
        await tester.pump(const Duration(milliseconds: 120));
        await input.sendInsertionDelta(
          oldText: 'ab',
          inserted: r'\frac{1}{2}',
          offset: 2,
        );
        // Disarmed: delta goes through normal literal commit, not LaTeX decode.
        check(controller.document.root.children.whereType<FractionNode>())
            .isEmpty;
      },
    );

    testWidgets(
      'non-system custom MathClipboard still uses MathPasteIntent on web',
      (tester) async {
        _usePlatform(TargetPlatform.macOS);
        final controller = MathEditingController(initialLatex: 'a');
        final clipboard = _CountingClipboard(initialText: r'\frac{1}{2}');
        final focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);

        await tester.pumpWidget(
          _wrapField(controller, clipboard: clipboard, focusNode: focus),
        );
        focus.requestFocus();
        await tester.pump();

        await _sendChordWithoutKeyUp(
          tester,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.keyV,
        );
        await tester.pump();

        check(clipboard.getPlainTextCalls).equals(1);
        check(controller.latex).equals(r'a\frac{1}{2}');
      },
    );

    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      testWidgets(
        'native ${platform.name} probes via Clipboard.hasStrings until Paste is tapped',
        (tester) async {
          _usePlatform(platform);
          var hasStringsCalls = 0;
          var getDataCalls = 0;
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(SystemChannels.platform, (
            call,
          ) async {
            if (call.method == 'Clipboard.hasStrings') {
              hasStringsCalls++;
              return <String, Object?>{'value': true};
            }
            if (call.method == 'Clipboard.getData') {
              getDataCalls++;
              return <String, Object?>{'text': 'x'};
            }
            return null;
          });
          addTearDown(
            () => messenger.setMockMethodCallHandler(
              SystemChannels.platform,
              null,
            ),
          );

          final controller = MathEditingController();
          final clipboard = SystemMathClipboard();
          final focus = FocusNode();
          addTearDown(controller.dispose);
          addTearDown(focus.dispose);

          await tester.pumpWidget(
            _wrapField(
              controller,
              webBehavior: false,
              clipboard: clipboard,
              focusNode: focus,
            ),
          );
          focus.requestFocus();
          await tester.pump();
          await tester.pump();

          check(hasStringsCalls).isGreaterThan(0);
          check(getDataCalls).equals(0);

          final box = _box(tester);
          await tester.longPressAt(_glyphPoint(box, 0));
          await tester.pump();
          await tester.pump();

          expect(find.text('Paste'), findsOneWidget);
          check(hasStringsCalls).isGreaterThan(1);
          check(getDataCalls).equals(0);

          await tester.tap(find.text('Paste'));
          await tester.pump();
          await tester.pump();

          check(getDataCalls).equals(1);
          check(controller.latex).equals('x');
        },
      );
    }
  });
}
