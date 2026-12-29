import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('moving focus between fields never replays the slide '
      '', (tester) async {
    final first = MathEditingController();
    final second = MathEditingController();
    final firstFocus = FocusNode();
    final secondFocus = FocusNode();
    var inset = 0.0;

    await tester.pumpWidget(
      MaterialApp(
        home: MathKeyboardViewInsets(
          child: Builder(
            builder: (context) {
              inset = MediaQuery.of(context).viewInsets.bottom;
              return Scaffold(
                body: Column(
                  children: <Widget>[
                    MathField(
                      controller: first,
                      focusNode: firstFocus,
                      keyboardType: MathKeyboardType.custom,
                    ),
                    MathField(
                      controller: second,
                      focusNode: secondFocus,
                      keyboardType: MathKeyboardType.custom,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );

    firstFocus.requestFocus();
    await tester.pump();
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final h = tester.getSize(find.byType(MathKeyboard)).height;
    check((inset - h).abs() < 0.5).isTrue;
    final top = tester.getTopLeft(find.byType(MathKeyboard)).dy;

    secondFocus.requestFocus();
    await tester.pump();
    check((inset - h).abs() < 0.5).isTrue;
    check((tester.getTopLeft(find.byType(MathKeyboard)).dy - top).abs() < 0.5)
        .isTrue;

    // No delayed replay on later frames either.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    check((inset - h).abs() < 0.5).isTrue;
    check((tester.getTopLeft(find.byType(MathKeyboard)).dy - top).abs() < 0.5)
        .isTrue;
  });

  testWidgets('a hidden keyboard still replays its slide when focus returns', (
    tester,
  ) async {
    final controller = MathEditingController();
    final focus = FocusNode();
    final samples = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MathKeyboardViewInsets(
          child: Builder(
            builder: (context) {
              samples.add(MediaQuery.of(context).viewInsets.bottom);
              return Scaffold(
                body: MathField(
                  controller: controller,
                  focusNode: focus,
                  keyboardType: MathKeyboardType.custom,
                ),
              );
            },
          ),
        ),
      ),
    );

    focus.requestFocus();
    await tester.pump();
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final h = tester.getSize(find.byType(MathKeyboard)).height;

    focus.unfocus();
    await tester.pump();
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    check(samples.last).equals(0.0);
    expect(find.byType(MathKeyboard), findsNothing);

    focus.requestFocus();
    await tester.pump();
    await tester.pump();
    check(samples.last < h).isTrue;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    check((samples.last - h).abs() < 0.5).isTrue;
  });
}
