/// The text editing and clipboard panels of the options.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodCall, SystemChannels;
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import 'package:flutter_math_editor_keyboard/src/math_keyboard_panels.dart'
    show CopiedFormulas;

import 'support/test_fonts.dart' show loadKeyboardFonts;

Finder _byId(String id) => find.byKey(ValueKey<String>(id));

/// The caret of the field blinks for ever, so the frames are counted.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.ensureVisible(_byId(id).first);
  await tester.tap(_byId(id).first);
  await _settle(tester);
}

class _Field {
  final FocusNode focus = FocusNode();
  final MathEditingController controller = MathEditingController();
  String? clipboard;
}

Future<_Field> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  String latex = '',
  bool isPrivate = false,
  Set<MathKeyboardOption> hiddenOptions = const <MathKeyboardOption>{},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final field = _Field()..controller.latex = latex;
  addTearDown(field.focus.dispose);
  addTearDown(field.controller.dispose);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (
    MethodCall call,
  ) async {
    switch (call.method) {
      case 'Clipboard.setData':
        field.clipboard =
            (call.arguments as Map<Object?, Object?>)['text']! as String;
      case 'Clipboard.getData':
        return <String, Object?>{'text': field.clipboard};
      case 'Clipboard.hasStrings':
        return <String, Object?>{'value': field.clipboard != null};
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: MathKeyboardViewInsets(
        hiddenOptions: hiddenOptions,
        child: Scaffold(
          body: MathField(
            controller: field.controller,
            focusNode: field.focus,
            isPrivate: isPrivate,
            keyboardType: MathKeyboardType.custom,
          ),
        ),
      ),
    ),
  );
  field.focus.requestFocus();
  await _settle(tester);
  return field;
}

Future<void> _open(WidgetTester tester, String option) async {
  await _tap(tester, 'math-keyboard-options');
  await _tap(tester, 'math-keyboard-option-$option');
}

void main() {
  setUpAll(loadKeyboardFonts);

  group('text editing', () {
    testWidgets('moves, selects, copies and pastes', (tester) async {
      final field = await _pump(tester, latex: 'abc');
      final controller = field.controller;
      await _open(tester, 'editing');

      await _tap(tester, 'math-keyboard-edit-left');
      check(controller.selection.extent.offset).equals(2);
      await _tap(tester, 'math-keyboard-edit-select');
      await _tap(tester, 'math-keyboard-edit-left');
      check(controller.selection.isCollapsed).isFalse;
      check(controller.selectedLatex).equals('b');

      await _tap(tester, 'math-keyboard-edit-copy');
      check(field.clipboard).equals('b');
      await _tap(tester, 'math-keyboard-edit-end');
      check(controller.selection.isCollapsed).isTrue;
      await _tap(tester, 'math-keyboard-edit-paste');
      check(controller.latex).equals('abcb');

      await _tap(tester, 'math-keyboard-edit-select-all');
      await _tap(tester, 'math-keyboard-edit-cut');
      check(controller.latex).isEmpty;
      check(field.clipboard).equals('abcb');

      await _tap(tester, 'math-keyboard-edit-back');
      expect(_byId('math-key-123.digit-7'), findsOneWidget);
      check(field.focus.hasFocus).isTrue;
    });

    testWidgets('goes up and down through a fraction', (tester) async {
      final field = await _pump(tester, latex: r'\frac{a}{b}');
      final controller = field.controller;
      await _open(tester, 'editing');
      await _tap(tester, 'math-keyboard-edit-start');
      await _tap(tester, 'math-keyboard-edit-right');
      check(controller.selection.extent.slotPath.single.slotIndex).equals(0);
      await _tap(tester, 'math-keyboard-edit-down');
      check(controller.selection.extent.slotPath.single.slotIndex).equals(1);
      await _tap(tester, 'math-keyboard-edit-up');
      check(controller.selection.extent.slotPath.single.slotIndex).equals(0);
    });

    testWidgets('an arrow repeats while it is held', (tester) async {
      final field = await _pump(tester, latex: '123456789123456789');
      await _open(tester, 'editing');
      final gesture = await tester.startGesture(
        tester.getCenter(_byId('math-keyboard-edit-left')),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await gesture.up();
      await _settle(tester);
      final offset = field.controller.selection.extent.offset;
      check(offset).isLessThan(15);
      await tester.pump(const Duration(seconds: 1));
      check(field.controller.selection.extent.offset).equals(offset);
    });

    testWidgets('copy and cut wait for a selection', (tester) async {
      final handle = tester.ensureSemantics();
      final field = await _pump(tester, latex: 'ab');
      await _open(tester, 'editing');
      await _tap(tester, 'math-keyboard-edit-copy');
      await _tap(tester, 'math-keyboard-edit-cut');
      check(field.clipboard).isNull;
      check(field.controller.latex).equals('ab');
      expect(
        tester.getSemantics(find.bySemanticsLabel('Copy')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      handle.dispose();
    });

    testWidgets('a hardware keyboard still types into the formula', (
      tester,
    ) async {
      final field = await _pump(tester, latex: 'a');
      await _open(tester, 'editing');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyB, character: 'b');
      await _settle(tester);
      check(field.controller.latex).equals('ab');
    });

    for (final (size, scale) in const <(Size, double)>[
      (Size(320, 568), 1),
      (Size(360, 640), 2),
      (Size(640, 360), 1.3),
      (Size(1024, 768), 1),
    ]) {
      testWidgets('fits $size at ${scale}x', (tester) async {
        await _pump(tester, size: size, textScale: scale, latex: 'a');
        await _open(tester, 'editing');
        for (final id in const <String>['left', 'paste', 'back', 'delete']) {
          expect(
            _byId('math-keyboard-edit-$id').hitTestable(),
            findsOneWidget,
            reason: id,
          );
        }
      });
    }
  });

  group('clipboard', () {
    Future<void> copyAll(WidgetTester tester) async {
      await _open(tester, 'editing');
      await _tap(tester, 'math-keyboard-edit-select-all');
      await _tap(tester, 'math-keyboard-edit-copy');
      await _tap(tester, 'math-keyboard-edit-back');
    }

    testWidgets('lists what was copied and inserts it again', (tester) async {
      final field = await _pump(tester, latex: r'\frac{1}{2}');
      await copyAll(tester);
      field.controller.latex = 'x+';
      await _settle(tester);
      await _open(tester, 'clipboard');
      await _tap(tester, 'math-keyboard-copied-0');
      check(field.controller.latex).equals(r'x+\frac{1}{2}');
    });

    testWidgets('a hardware copy is there too', (tester) async {
      await _pump(tester, latex: 'y');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settle(tester);
      await _open(tester, 'clipboard');
      expect(_byId('math-keyboard-copied-0'), findsOneWidget);
    });

    testWidgets('can be cleared', (tester) async {
      await _pump(tester, latex: 'y');
      await copyAll(tester);
      await _open(tester, 'clipboard');
      await _tap(tester, 'math-keyboard-clipboard-clear');
      expect(_byId('math-keyboard-copied-0'), findsNothing);
      expect(find.textContaining('stay here for an hour'), findsOneWidget);
    });

    testWidgets('pastes what another app copied', (tester) async {
      final field = await _pump(tester);
      field.clipboard = r'\sqrt{2}';
      await _open(tester, 'clipboard');
      await _tap(tester, 'math-keyboard-clipboard-paste');
      check(field.controller.latex).equals(r'\sqrt{2}');
      // It may be a password, so only copies made here are listed.
      expect(_byId('math-keyboard-copied-0'), findsNothing);
    });

    testWidgets('keeps nothing from a private field, and says so', (
      tester,
    ) async {
      final field = await _pump(tester, latex: '42', isPrivate: true);
      await copyAll(tester);
      check(field.clipboard).equals('42');
      await _open(tester, 'clipboard');
      expect(_byId('math-keyboard-copied-0'), findsNothing);
      expect(find.textContaining('This field is private'), findsOneWidget);
    });

    test('keeps the last twenty for an hour, each once', () {
      var now = DateTime(2026);
      final copied = CopiedFormulas(() => now);
      for (var i = 0; i < 25; i++) {
        copied.add('$i');
      }
      copied
        ..add('20')
        ..add(' ');
      check(copied.values.length).equals(20);
      check(copied.values.take(2)).deepEquals(<String>['20', '24']);
      now = now.add(const Duration(minutes: 59));
      copied.add('new');
      now = now.add(const Duration(minutes: 2));
      check(copied.values).deepEquals(<String>['new']);
    });
  });

  testWidgets('an app can leave both out', (tester) async {
    await _pump(
      tester,
      hiddenOptions: const <MathKeyboardOption>{
        MathKeyboardOption.textEditing,
        MathKeyboardOption.clipboard,
      },
    );
    await _tap(tester, 'math-keyboard-options');
    expect(_byId('math-keyboard-option-editing'), findsNothing);
    expect(_byId('math-keyboard-option-clipboard'), findsNothing);
    expect(_byId('math-keyboard-option-controls'), findsOneWidget);
  });
}
