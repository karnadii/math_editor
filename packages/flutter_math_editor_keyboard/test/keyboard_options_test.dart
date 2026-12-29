/// The keyboard's own options: how they open, what they change, and that they
/// are kept.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import 'support/test_fonts.dart' show loadKeyboardFonts;

Finder _byId(String id) => find.byKey(ValueKey<String>(id));
Finder _option(String id) => _byId('math-keyboard-option-$id');

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _Harness {
  final FocusNode focus = FocusNode();
  final MathEditingController controller = MathEditingController();
  final List<MathKeyboardPreferences> saved = <MathKeyboardPreferences>[];
  double inset = 0;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  MathKeyboardPreferences preferences = const MathKeyboardPreferences(),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final harness = _Harness();
  addTearDown(harness.focus.dispose);
  addTearDown(harness.controller.dispose);
  await tester.pumpWidget(_app(harness, preferences));
  harness.focus.requestFocus();
  await _settle(tester);
  return harness;
}

Widget _app(_Harness harness, MathKeyboardPreferences preferences) =>
    MaterialApp(
      home: MathKeyboardViewInsets(
        preferences: preferences,
        onPreferencesChanged: harness.saved.add,
        child: Builder(
          builder: (context) {
            harness.inset = MediaQuery.viewInsetsOf(context).bottom;
            return Scaffold(
              body: MathField(
                controller: harness.controller,
                focusNode: harness.focus,
                keyboardType: MathKeyboardType.custom,
              ),
            );
          },
        ),
      ),
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(_byId('math-keyboard-options'));
  await _settle(tester);
}

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('their button opens them in place of the keys', (tester) async {
    final harness = await _pump(tester);
    final inset = harness.inset;
    await _open(tester);
    expect(_option('right'), findsOneWidget);
    expect(_byId('math-key-123.digit-7'), findsNothing);
    check(harness.inset).equals(inset);

    await tester.tap(_option('back'));
    await _settle(tester);
    expect(_byId('math-key-123.digit-7'), findsOneWidget);
  });

  testWidgets('the button closes them too', (tester) async {
    await _pump(tester, size: const Size(1024, 768));
    await _open(tester);
    expect(_option('right'), findsOneWidget);
    await tester.tap(_byId('math-keyboard-options'));
    await _settle(tester);
    expect(_option('right'), findsNothing);
  });

  testWidgets('the keys move to one hand and back', (tester) async {
    final harness = await _pump(tester);
    final full = tester.getRect(_byId('math-keyboard-keys'));
    final inset = harness.inset;

    await _open(tester);
    await tester.tap(_option('right'));
    await _settle(tester);
    final right = tester.getRect(_byId('math-keyboard-keys'));
    check(right.right).equals(full.right);
    check(right.width).isLessThan(full.width);
    check(harness.inset).equals(inset);
    check(harness.saved.last.hand).equals(MathKeyboardHand.right);
    // The keys still type.
    await tester.tap(_byId('math-key-123.digit-7'));
    await _settle(tester);
    check(harness.controller.latex).equals('7');

    await tester.tap(_byId('math-keyboard-one-handed-mirror'));
    await _settle(tester);
    check(tester.getRect(_byId('math-keyboard-keys')).left).equals(full.left);
    check(harness.saved.last.hand).equals(MathKeyboardHand.left);

    await tester.tap(_byId('math-keyboard-one-handed-expand'));
    await _settle(tester);
    check(tester.getRect(_byId('math-keyboard-keys'))).equals(full);
    check(harness.saved.last.hand).equals(MathKeyboardHand.both);
  });

  testWidgets('sounds and vibration follow their switches', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate' ||
            call.method == 'SystemSound.play') {
          calls.add(call.method);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(tester);
    await tester.tap(_byId('math-key-123.digit-7'));
    await _settle(tester);
    check(calls.toSet()).deepEquals(<String>{'HapticFeedback.vibrate'});

    await _open(tester);
    await tester.ensureVisible(_option('sounds'));
    await tester.tap(_option('haptics'));
    await _settle(tester);
    await tester.tap(_option('sounds'));
    await _settle(tester);
    await _open(tester);
    calls.clear();
    await tester.tap(_byId('math-key-123.digit-7'));
    await _settle(tester);
    check(calls.toSet()).deepEquals(<String>{'SystemSound.play'});
  });

  testWidgets('saved preferences are there at the start', (tester) async {
    final harness = await _pump(
      tester,
      preferences: const MathKeyboardPreferences(
        useDeviceKeyboard: true,
        hand: MathKeyboardHand.left,
      ),
    );
    expect(find.byType(MathKeyboard), findsNothing);
    check(tester.testTextInput.isVisible).isTrue;

    await tester.tap(_byId('math-keyboard-device-back'));
    await _settle(tester);
    expect(_byId('math-keyboard-one-handed-expand'), findsOneWidget);
    check(harness.saved.single)
        .equals(const MathKeyboardPreferences(hand: MathKeyboardHand.left));
  });

  testWidgets('new preferences from the app replace the current ones', (
    tester,
  ) async {
    final harness = await _pump(tester);
    await tester.pumpWidget(
      _app(harness, const MathKeyboardPreferences(useDeviceKeyboard: true)),
    );
    await _settle(tester);
    expect(find.byType(MathKeyboard), findsNothing);
    check(tester.testTextInput.isVisible).isTrue;
    check(harness.saved).isEmpty;
  });

  group('MathKeyboardPreferences', () {
    test('survive JSON', () {
      const preferences = MathKeyboardPreferences(
        useDeviceKeyboard: true,
        hand: MathKeyboardHand.right,
        textLanguage: 'id',
        enableHapticFeedback: false,
        enableSounds: true,
      );
      check(MathKeyboardPreferences.fromJson(preferences.toJson()))
          .equals(preferences);
      check(MathKeyboardPreferences.fromJson(const <String, Object?>{}))
          .equals(const MathKeyboardPreferences());
    });

    test('unknown values fall back to the defaults', () {
      check(
        MathKeyboardPreferences.fromJson(const <String, Object?>{
          'hand': 'third',
          'enableHapticFeedback': 'yes',
          'later': 1,
        }),
      ).equals(const MathKeyboardPreferences());
    });

    test('copyWith can go back to the automatic choice', () {
      const preferences = MathKeyboardPreferences(
        textLanguage: 'id',
        enableHapticFeedback: true,
      );
      check(
        preferences.copyWith(textLanguage: null, enableHapticFeedback: null),
      ).equals(const MathKeyboardPreferences());
      check(preferences.copyWith(enableSounds: true).textLanguage).equals('id');
    });
  });
}
