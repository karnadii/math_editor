/// The regular keyboard built into the math keyboard.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show MathConstructPolicy;

import 'support/test_fonts.dart' show loadKeyboardFonts;
import 'support/keyboard_pages.dart' show showPage;
import 'support/timed_touch.dart' show touchAt;

Finder _math(String id) => find.byKey(ValueKey<String>('math-key-$id'));
Finder _text(String id) => find.byKey(ValueKey<String>('math-text-key-$id'));
Finder _language(String id) =>
    find.byKey(ValueKey<String>('math-keyboard-language-$id'));
final Finder _languages = find.byKey(
  const ValueKey<String>('math-keyboard-languages-panel'),
);
final Finder _textKeyboard = find.byKey(
  const ValueKey<String>('math-text-keyboard'),
);

/// Runs the transitions out. The blinking caret never lets the tree settle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, Finder key) async {
  await tester.tap(key);
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    await _tap(tester, _text(character == ' ' ? 'space' : character));
  }
}

class _Harness {
  _Harness(this.controller, this.focus);

  final MathEditingController controller;
  final FocusNode focus;
  double inset = 0;
}

Future<_Harness> _pumpHost(
  WidgetTester tester, {
  String latex = '',
  List<Locale> locales = const <Locale>[Locale('en')],
  MathKeyboardPreferences preferences = const MathKeyboardPreferences(),
  ValueChanged<MathKeyboardPreferences>? onPreferencesChanged,
  bool allowTextKeyboard = true,
  MathKeyboardLayout? layout,
  VoidCallback? onSubmitted,
  Size size = const Size(390, 844),
  MathConstructPolicy? policy,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final harness = _Harness(
    MathEditingController(initialLatex: latex),
    FocusNode(),
  );
  addTearDown(harness.controller.dispose);
  addTearDown(harness.focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        layout: layout,
        textLocales: locales,
        preferences: preferences,
        onPreferencesChanged: onPreferencesChanged,
        allowTextKeyboard: allowTextKeyboard,
        child: Builder(
          builder: (context) {
            harness.inset = MediaQuery.viewInsetsOf(context).bottom;
            return Scaffold(
              body: MathField(
                controller: harness.controller,
                focusNode: harness.focus,
                keyboardType: MathKeyboardType.custom,
                constructPolicy: policy,
                onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
              ),
            );
          },
        ),
      ),
    ),
  );
  harness.focus.requestFocus();
  await _settle(tester);
  return harness;
}

void main() {
  // The tabs fit a phone in the real font only.
  setUpAll(loadKeyboardFonts);

  testWidgets('one tap opens it, one tap goes back to math', (tester) async {
    final field = await _pumpHost(tester, latex: 'x');
    final mathInset = field.inset;

    await _tap(tester, _math('123.text'));
    check(_textKeyboard.evaluate()).isNotEmpty;
    // The page above must not move: both keyboards are equally tall.
    check(field.inset).equals(mathInset);

    await _type(tester, 'if');
    check(field.controller.latex).equals(r'x\text{if}');

    await _tap(tester, _text('math'));
    check(_textKeyboard.evaluate()).isEmpty;
    check(field.inset).equals(mathInset);
    await _tap(tester, _math('123.digit-7'));
    check(field.controller.latex).equals(r'x\text{if}7');
  });

  testWidgets('opening it and going back leaves nothing behind', (
    tester,
  ) async {
    final field = await _pumpHost(tester, latex: 'x');
    await _tap(tester, _math('123.text'));
    await _tap(tester, _text('math'));
    check(field.controller.latex).equals('x');
  });

  testWidgets('replacing the focused field keeps the keyboard alive', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    Widget app(Key fieldKey) => MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: MathField(
            key: fieldKey,
            controller: controller,
            focusNode: focus,
            keyboardType: MathKeyboardType.custom,
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(const ValueKey<int>(1)));
    focus.requestFocus();
    await _settle(tester);

    await tester.pumpWidget(app(const ValueKey<int>(2)));
    await _settle(tester);
    check(tester.takeException()).isNull;

    await _tap(tester, _math('123.text'));
    await _type(tester, 'if');
    check(controller.latex).equals(r'\text{If}');
  });

  testWidgets('it follows the caret into and out of words', (tester) async {
    final field = await _pumpHost(tester, latex: r'\text{ab}x');
    check(_textKeyboard.evaluate()).isEmpty;

    // The caret starts after x: two steps left enter the words.
    await _tap(tester, _math('123.left'));
    await _tap(tester, _math('123.left'));
    check(field.controller.isInTextMode).isTrue;
    check(_textKeyboard.evaluate()).isNotEmpty;
    await _type(tester, 'c');
    check(field.controller.latex).equals(r'\text{abc}x');
  });

  testWidgets('√x leaves the words, and every page is a key away', (
    tester,
  ) async {
    final field = await _pumpHost(tester);
    await _tap(tester, _math('123.text'));
    await _tap(tester, _text('shift'));
    await _type(tester, 'if');
    await showPage(tester, 'greek', settles: false);
    await _settle(tester);
    check(_textKeyboard.evaluate()).isEmpty;
    await _tap(tester, _math('greek.alpha'));
    check(field.controller.latex).equals(r'\text{if}\alpha');
  });

  group('stock typing', () {
    testWidgets('a field that starts with words starts with a capital', (
      tester,
    ) async {
      final field = await _pumpHost(tester);
      await _tap(tester, _math('123.text'));
      await _type(tester, 'hi');
      check(field.controller.latex).equals(r'\text{Hi}');
    });

    testWidgets('words after math stay small', (tester) async {
      final field = await _pumpHost(tester, latex: 'x');
      await _tap(tester, _math('123.text'));
      await _type(tester, 'if');
      check(field.controller.latex).equals(r'x\text{if}');
    });

    testWidgets('Shift is for one letter, a double tap locks it', (
      tester,
    ) async {
      final field = await _pumpHost(tester, latex: 'x');
      await _tap(tester, _math('123.text'));
      await _tap(tester, _text('shift'));
      await _type(tester, 'ab');
      check(field.controller.latex).equals(r'x\text{Ab}');

      await touchAt(tester, _text('shift'), at: 5000);
      await touchAt(tester, _text('shift'), at: 5100);
      await _settle(tester);
      await _type(tester, 'cd');
      check(field.controller.latex).equals(r'x\text{AbCD}');
    });

    testWidgets('a double space ends the sentence', (tester) async {
      final field = await _pumpHost(tester, latex: 'x');
      await _tap(tester, _math('123.text'));
      await _type(tester, 'ok');
      await touchAt(tester, _text('space'), at: 5000);
      await touchAt(tester, _text('space'), at: 5100);
      await _type(tester, 'a');
      check(field.controller.textEditingText).equals('ok. A');
    });

    testWidgets('symbols are one page away and Space returns', (tester) async {
      final field = await _pumpHost(tester, latex: 'x');
      await _tap(tester, _math('123.text'));
      await _type(tester, 'a');
      await _tap(tester, _text('page').first);
      await _type(tester, '1');
      await _type(tester, '2');
      await _type(tester, ' ');
      await _type(tester, 'b');
      check(field.controller.textEditingText).equals('a12 b');
    });

    testWidgets('dragging the spacebar moves the caret', (tester) async {
      final field = await _pumpHost(tester, latex: 'x');
      await _tap(tester, _math('123.text'));
      await _type(tester, 'abcd');
      final gesture = await tester.startGesture(
        tester.getCenter(_text('space')),
      );
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(-6, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await _settle(tester);
      await _type(tester, 'z');
      final text = field.controller.textEditingText;
      check(text.replaceAll('z', '')).equals('abcd');
      check(text.indexOf('z')).isLessThan(4);
    });

    testWidgets('Backspace deletes letters, then what is before the words', (
      tester,
    ) async {
      final field = await _pumpHost(tester, latex: 'x');
      await _tap(tester, _math('123.text'));
      await _type(tester, 'ab');
      await _tap(tester, _text('backspace'));
      check(field.controller.latex).equals(r'x\text{a}');
      await _tap(tester, _text('backspace'));
      await _tap(tester, _text('backspace'));
      check(field.controller.latex).equals('x');
      check(_textKeyboard.evaluate()).isEmpty;
    });

    testWidgets('Enter submits the field', (tester) async {
      var submitted = 0;
      final field = await _pumpHost(
        tester,
        latex: 'x',
        onSubmitted: () => submitted++,
      );
      await _tap(tester, _math('123.text'));
      await _type(tester, 'a');
      await _tap(tester, _text('enter'));
      check(submitted).equals(1);
      check(field.controller.latex).equals(r'x\text{a}');
    });

    testWidgets('undo takes words back and Shift follows', (tester) async {
      final field = await _pumpHost(tester, latex: 'x');
      await _tap(tester, _math('123.text'));
      await _type(tester, 'ab');
      field.controller.undo();
      await _settle(tester);
      check(tester.takeException()).isNull;
      check(field.controller.latex.contains('ab')).isFalse;
    });
  });

  group('languages', () {
    /// Holds the spacebar until the languages open.
    Future<void> holdSpace(WidgetTester tester) async {
      await tester.longPress(_text('space'));
      await _settle(tester);
    }

    testWidgets('there is no key for them, so the spacebar stays wide', (
      tester,
    ) async {
      await _pumpHost(
        tester,
        locales: const <Locale>[Locale('id'), Locale('ar')],
      );
      await _tap(tester, _math('123.text'));
      check(_text('language').evaluate()).isEmpty;
      check(find.textContaining('Indonesia').evaluate()).isNotEmpty;
      // About four letters wide, as with one language.
      check(tester.getSize(_text('space')).width)
          .isGreaterThan(4 * tester.getSize(_text('g')).width);
    });

    testWidgets('with a single one, holding the spacebar opens nothing', (
      tester,
    ) async {
      final field = await _pumpHost(tester, latex: 'x');
      await _tap(tester, _math('123.text'));
      await _type(tester, 'a');
      await holdSpace(tester);
      check(_languages.evaluate()).isEmpty;
      check(field.controller.textEditingText).startsWith('a');
    });

    testWidgets('holding the spacebar offers them, and the choice is kept', (
      tester,
    ) async {
      final saved = <MathKeyboardPreferences>[];
      final field = await _pumpHost(
        tester,
        latex: 'x',
        locales: const <Locale>[Locale('id'), Locale('ar')],
        onPreferencesChanged: saved.add,
      );
      await _tap(tester, _math('123.text'));
      final inset = field.inset;
      await _type(tester, 'a');
      await holdSpace(tester);
      check(_languages.evaluate()).isNotEmpty;
      // Nothing is typed by the hold, nothing above the keyboard moves, and
      // the field keeps the focus.
      check(field.controller.textEditingText).equals('a');
      check(field.inset).equals(inset);
      check(field.focus.hasPrimaryFocus).isTrue;

      await _tap(tester, _language('ar'));
      check(_languages.evaluate()).isEmpty;
      check(saved.single.textLanguage).equals('ar');
      await _type(tester, 'سل');
      check(field.controller.textEditingText).equals('aسل');
    });

    testWidgets('going back from them changes nothing', (tester) async {
      final saved = <MathKeyboardPreferences>[];
      await _pumpHost(
        tester,
        latex: 'x',
        locales: const <Locale>[Locale('en'), Locale('ru')],
        onPreferencesChanged: saved.add,
      );
      await _tap(tester, _math('123.text'));
      await holdSpace(tester);
      await _tap(
        tester,
        find.byKey(const ValueKey<String>('math-keyboard-languages-back')),
      );
      check(_languages.evaluate()).isEmpty;
      check(_text('q').evaluate()).isNotEmpty;
      check(saved).isEmpty;
    });

    testWidgets('the spacebar still types a space and moves the caret', (
      tester,
    ) async {
      final field = await _pumpHost(
        tester,
        latex: 'x',
        locales: const <Locale>[Locale('en'), Locale('ru')],
      );
      await _tap(tester, _math('123.text'));
      await _type(tester, 'ab cd');
      check(field.controller.textEditingText).equals('ab cd');

      await tester.timedDrag(
        _text('space'),
        const Offset(-60, 0),
        const Duration(milliseconds: 200),
      );
      await _settle(tester);
      check(_languages.evaluate()).isEmpty;
      await _type(tester, 'e');
      // The caret moved into the words, so the letter isn't at their end.
      check(field.controller.textEditingText).length.equals(6);
      check(field.controller.textEditingText.endsWith('e')).isFalse;
    });

    testWidgets('the symbol pages have the same spacebar', (tester) async {
      await _pumpHost(
        tester,
        latex: 'x',
        locales: const <Locale>[Locale('en'), Locale('ru')],
      );
      await _tap(tester, _math('123.text'));
      await _tap(tester, _text('page').first);
      await holdSpace(tester);
      check(_languages.evaluate()).isNotEmpty;
    });

    testWidgets('a screen reader opens them with its own long press', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpHost(
        tester,
        latex: 'x',
        locales: const <Locale>[Locale('en'), Locale('ru')],
      );
      await _tap(tester, _math('123.text'));
      tester.semantics.longPress(
        find.semantics.byLabel('Space, hold for languages'),
      );
      await _settle(tester);
      check(_languages.evaluate()).isNotEmpty;
      semantics.dispose();
    });

    testWidgets('the options have them too, also from the math keys', (
      tester,
    ) async {
      final saved = <MathKeyboardPreferences>[];
      final field = await _pumpHost(
        tester,
        latex: 'x',
        locales: const <Locale>[Locale('en'), Locale('ru')],
        onPreferencesChanged: saved.add,
      );
      await _tap(
        tester,
        find.byKey(const ValueKey<String>('math-keyboard-options')),
      );
      await _tap(
        tester,
        find.byKey(const ValueKey<String>('math-keyboard-option-languages')),
      );
      await _tap(tester, _language('ru'));
      check(_languages.evaluate()).isEmpty;
      check(_math('123.digit-7').evaluate()).isNotEmpty;
      check(saved.single.textLanguage).equals('ru');

      await _tap(tester, _math('123.text'));
      await _type(tester, 'да');
      check(field.controller.textEditingText).equals('да');
    });

    testWidgets('it opens in the language chosen last', (tester) async {
      await _pumpHost(
        tester,
        latex: 'x',
        locales: const <Locale>[Locale('en'), Locale('ru')],
        preferences: const MathKeyboardPreferences(textLanguage: 'ru'),
      );
      await _tap(tester, _math('123.text'));
      check(_text('д').evaluate()).isNotEmpty;
    });

    for (final (id, word) in const <(String, String)>[
      ('th', 'พื้นที่ วงกลม'),
      ('ar', 'مساحة الدائرة'),
      ('jv-Java', 'ꦲꦏ꧀ꦱꦫ'),
    ]) {
      testWidgets('whole words in $id, and undo brings a letter back', (
        tester,
      ) async {
        final field = await _pumpHost(
          tester,
          locales: const <Locale>[
            Locale('en'),
            Locale('th'),
            Locale('ar'),
            Locale.fromSubtags(languageCode: 'jv', scriptCode: 'Java'),
          ],
          preferences: MathKeyboardPreferences(textLanguage: id),
        );
        await _tap(tester, _math('123.text'));
        for (final rune in word.runes) {
          final character = String.fromCharCode(rune);
          await _tap(
            tester,
            _text(character == ' ' ? 'space' : character).first,
          );
        }
        final typed = '\\text{${word.replaceAll(' ', r'\ ')}}';
        check(field.controller.latex).equals(typed);

        await _tap(tester, _text('backspace').first);
        check(field.controller.latex.length).isLessThan(typed.length);
        field.controller.undo();
        await _settle(tester);
        check(field.controller.latex).equals(typed);
      });
    }

    testWidgets('a language that composes its letters does so in the field', (
      tester,
    ) async {
      final field = await _pumpHost(
        tester,
        latex: 'x',
        locales: const <Locale>[Locale('ko')],
      );
      await _tap(tester, _math('123.text'));
      await _type(tester, 'ㅎㅏㄴ');
      check(field.controller.textEditingText).equals('한');
    });
  });

  testWidgets('a field that allows no words has no key for them', (
    tester,
  ) async {
    await _pumpHost(
      tester,
      policy: const MathConstructPolicy(allowTextNodes: false),
    );
    check(_math('123.text').evaluate()).isEmpty;
    check(_math('123.digit-0').evaluate()).isNotEmpty;
  });

  testWidgets('an app can leave the regular keyboard out', (tester) async {
    final field = await _pumpHost(
      tester,
      latex: r'\text{ab}',
      allowTextKeyboard: false,
    );
    check(_math('123.text').evaluate()).isEmpty;
    await _tap(tester, _math('123.left'));
    check(field.controller.isInTextMode).isTrue;
    check(_textKeyboard.evaluate()).isEmpty;
  });

  testWidgets('a hardware key still types into the field', (tester) async {
    final field = await _pumpHost(tester, latex: 'x');
    await _tap(tester, _math('123.text'));
    await _type(tester, 'ab');
    check(field.focus.hasFocus).isTrue;
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await _settle(tester);
    check(field.controller.latex).equals(r'x\text{a}');
  });
}

extension on MathEditingController {
  /// What a reader sees in the `\text{}` body, without LaTeX escapes.
  String get textEditingText =>
      RegExp(r'\\text\{(.*?)\}')
          .firstMatch(latex)!
          .group(1)!
          .replaceAll(r'\ ', ' ')
          .replaceAll('~', ' ');
}
