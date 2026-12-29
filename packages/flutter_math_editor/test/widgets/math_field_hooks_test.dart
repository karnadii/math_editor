/// Hooks: `SpokenMathConfig` plus the standard Flutter
/// text-field parameters on `MathField` (and their forwarding through
/// `MathFormField`).
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

MouseCursor _fieldCursor(WidgetTester tester) {
  final regions = tester.widgetList<MouseRegion>(
    find.descendant(
      of: find.byType(MathField),
      matching: find.byType(MouseRegion),
    ),
  );
  // The field's own region is the outermost one it builds; any other
  // region below it (for example a scrollbar's) is a descendant of it.
  return regions.first.cursor;
}

ScrollController? _horizontalController(WidgetTester tester) => tester
    .widgetList<SingleChildScrollView>(
      find.descendant(
        of: find.byType(MathField),
        matching: find.byType(SingleChildScrollView),
      ),
    )
    .single
    .controller;

void main() {
  group('SpokenMathConfig value semantics', () {
    test('equality and hashCode compare pronunciation contents', () {
      const strings = SpokenMathStrings();
      final a = SpokenMathConfig(
        strings: strings,
        verbosity: SpokenMathVerbosity.brief,
        pronunciations: <String, String>{r'\pi': 'pee', 'x': 'ex'},
      );
      final b = SpokenMathConfig(
        strings: strings,
        verbosity: SpokenMathVerbosity.brief,
        pronunciations: <String, String>{'x': 'ex', r'\pi': 'pee'},
      );
      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
      check(
        a ==
            SpokenMathConfig(
              strings: strings,
              verbosity: SpokenMathVerbosity.brief,
              pronunciations: <String, String>{r'\pi': 'pi'},
            ),
      ).isFalse;
      check(a == a.copyWith(verbosity: SpokenMathVerbosity.verbose)).isFalse;
      check(const SpokenMathConfig())
          .equals(const SpokenMathConfig(pronunciations: <String, String>{}));
      check(const SpokenMathConfig().hashCode).equals(
        const SpokenMathConfig(pronunciations: <String, String>{}).hashCode,
      );
    });

    test('copyWith replaces only the supplied settings', () {
      const strings = SpokenMathStrings();
      const base = SpokenMathConfig(
        strings: strings,
        verbosity: SpokenMathVerbosity.brief,
        pronunciations: <String, String>{'x': 'ex'},
      );
      check(base.copyWith()).equals(base);

      final copied = base.copyWith(
        verbosity: SpokenMathVerbosity.verbose,
        pronunciations: <String, String>{'y': 'why'},
      );
      check(copied.strings).identicalTo(strings);
      check(copied.verbosity).equals(SpokenMathVerbosity.verbose);
      check(copied.pronunciations?.length).equals(1);
      check(copied.pronunciations?['y']).equals('why');
      check(base.verbosity).equals(SpokenMathVerbosity.brief);
      check(base.pronunciations?['x']).equals('ex');
    });

    testWidgets('the config reaches the field semantics', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(
        initialLatex: r'\frac{\pi}{x+1}',
      );
      await tester.pumpWidget(
        _app(
          MathField(
            controller: controller,
            keyboardType: MathKeyboardType.system,
            spokenMath: const SpokenMathConfig(
              verbosity: SpokenMathVerbosity.brief,
              pronunciations: <String, String>{r'\pi': 'pee'},
            ),
          ),
        ),
      );
      await tester.pump();
      final data = tester
          .getSemantics(
            find.byKey(const ValueKey<String>('math-field-semantics')),
          )
          .getSemanticsData();
      check(data.value).contains('pee over x plus 1');
      handle.dispose();
    });
  });

  group('textInputAction', () {
    testWidgets('onEditingComplete alone responds to Enter and platform Done', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var completed = 0;
      await tester.pumpWidget(
        _app(
          MathField(
            focusNode: focus,
            keyboardType: MathKeyboardType.system,
            onEditingComplete: () => completed++,
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      check(completed).equals(1);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      check(completed).equals(2);
    });

    testWidgets('defaults to done, forwards, and updates live', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      addTearDown(focus.dispose);

      Widget fieldFor(TextInputAction? action) => _app(
        MathField(
          controller: controller,
          focusNode: focus,
          keyboardType: MathKeyboardType.system,
          textInputAction: action,
        ),
      );

      await tester.pumpWidget(fieldFor(TextInputAction.search));
      focus.requestFocus();
      await tester.pump();
      check(tester.testTextInput.setClientArgs!['inputAction'])
          .equals('TextInputAction.search');

      // A change while focused goes through updateConfig, which the
      // test stub records over the setClient args.
      await tester.pumpWidget(fieldFor(TextInputAction.send));
      await tester.pump();
      check(tester.testTextInput.setClientArgs!['inputAction'])
          .equals('TextInputAction.send');

      await tester.pumpWidget(fieldFor(null));
      await tester.pump();
      check(tester.testTextInput.setClientArgs!['inputAction'])
          .equals('TextInputAction.done');
    });
  });

  group('mouseCursor', () {
    testWidgets('defaults by readOnly and honours an override', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');

      await tester.pumpWidget(_app(MathField(controller: controller)));
      check(_fieldCursor(tester)).identicalTo(SystemMouseCursors.text);

      await tester.pumpWidget(
        _app(MathField(controller: controller, readOnly: true)),
      );
      await tester.pump();
      check(_fieldCursor(tester)).identicalTo(SystemMouseCursors.basic);

      await tester.pumpWidget(
        _app(
          MathField(
            controller: controller,
            readOnly: true,
            mouseCursor: SystemMouseCursors.click,
          ),
        ),
      );
      await tester.pump();
      check(_fieldCursor(tester)).identicalTo(SystemMouseCursors.click);
    });
  });

  group('onTapOutside', () {
    Widget outsideField(FocusNode focus, {TapRegionCallback? callback}) => _app(
      Column(
        children: <Widget>[
          MathField(focusNode: focus, onTapOutside: callback),
          const Text('outside'),
        ],
      ),
    );

    testWidgets('a supplied callback replaces the default unfocus', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final events = <PointerDownEvent>[];
      await tester.pumpWidget(outsideField(focus, callback: events.add));
      focus.requestFocus();
      await tester.pump();
      check(focus.hasFocus).isTrue;

      await tester.tap(find.text('outside'));
      await tester.pump();
      await tester.pump();

      check(events.length).equals(1);
      check(focus.hasFocus).isTrue;
    });

    testWidgets('null keeps the default unfocus', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(outsideField(focus));
      focus.requestFocus();
      await tester.pump();
      check(focus.hasFocus).isTrue;

      await tester.tap(find.text('outside'));
      await tester.pump();

      check(focus.hasFocus).isFalse;
    });
  });

  group('scrollController', () {
    testWidgets('external controller is used, swapped, not disposed', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'x');
      final first = ScrollController();
      final second = ScrollController();
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      Widget fieldFor(ScrollController? scroll) =>
          _app(MathField(controller: controller, scrollController: scroll));

      await tester.pumpWidget(fieldFor(first));
      check(_horizontalController(tester)).identicalTo(first);

      await tester.pumpWidget(fieldFor(second));
      await tester.pump();
      check(_horizontalController(tester)).identicalTo(second);

      await tester.pumpWidget(fieldFor(null));
      await tester.pump();
      check(_horizontalController(tester)).isNotNull();
      check(
        identical(_horizontalController(tester), first) ||
            identical(_horizontalController(tester), second),
      ).isFalse;

      // Unmount the field, then prove both external controllers are
      // still alive by attaching them to fresh scroll views: a disposed
      // controller throws when attached.
      await tester.pumpWidget(_app(const SizedBox.shrink()));
      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            controller: second,
            scrollDirection: Axis.horizontal,
            child: const SizedBox(width: 200, height: 50),
          ),
        ),
      );
      await tester.pump();
      check(second.hasClients).isTrue;

      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            controller: first,
            scrollDirection: Axis.horizontal,
            child: const SizedBox(width: 200, height: 50),
          ),
        ),
      );
      await tester.pump();
      check(first.hasClients).isTrue;
    });
  });

  group('MathFormField forwarding', () {
    testWidgets('hooks reach the inner MathField', (tester) async {
      const spoken = SpokenMathConfig(
        verbosity: SpokenMathVerbosity.brief,
        pronunciations: <String, String>{'x': 'ex'},
      );
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final events = <PointerDownEvent>[];

      await tester.pumpWidget(
        _app(
          Form(
            child: MathFormField(
              spokenMath: spoken,
              textInputAction: TextInputAction.search,
              mouseCursor: SystemMouseCursors.click,
              onTapOutside: events.add,
              scrollController: scroll,
            ),
          ),
        ),
      );

      final field = tester.widget<MathField>(find.byType(MathField));
      check(field.spokenMath).identicalTo(spoken);
      check(field.textInputAction).equals(TextInputAction.search);
      check(field.mouseCursor).identicalTo(SystemMouseCursors.click);
      check(field.onTapOutside).isNotNull();
      check(field.scrollController).identicalTo(scroll);
    });
  });
}
