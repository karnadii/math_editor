/// `MathField` decorates through `InputDecorator`, so the full
/// `InputDecoration` — label, hint, helper, error, prefix/suffix, fill and
/// focused/error borders — is honoured.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/widgets/math_field_decoration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _field(
  InputDecoration decoration, {
  required FocusNode focus,
  MathFieldStyle? style,
  double width = 360,
  double height = 160,
}) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: width,
        height: height,
        child: MathField(
          decoration: decoration,
          focusNode: focus,
          style: style,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
}

InputDecorator _decorator(WidgetTester tester) =>
    tester.widget<InputDecorator>(find.byType(InputDecorator));

void main() {
  testWidgets('label, hint, helper and prefix/suffix are rendered', (
    tester,
  ) async {
    await tester.pumpWidget(
      _field(
        const InputDecoration(
          labelText: 'Expression',
          hintText: 'Type a formula',
          helperText: 'LaTeX supported',
          prefixText: 'f=',
          suffixText: 'dx',
        ),
        focus: FocusNode(),
      ),
    );

    expect(find.text('Expression'), findsOneWidget);
    expect(find.text('Type a formula'), findsOneWidget);
    expect(find.text('LaTeX supported'), findsOneWidget);
    expect(find.text('f='), findsOneWidget);
    expect(find.text('dx'), findsOneWidget);
  });

  testWidgets('error text and the error border are honoured', (tester) async {
    await tester.pumpWidget(
      _field(
        const InputDecoration(
          errorText: 'Required',
          errorBorder: OutlineInputBorder(),
          focusedErrorBorder: OutlineInputBorder(),
        ),
        focus: FocusNode(),
      ),
    );

    expect(find.text('Required'), findsOneWidget);
    final decoration = _decorator(tester).decoration;
    check(decoration.errorBorder).isNotNull;
    check(decoration.focusedErrorBorder).isNotNull;
  });

  testWidgets('fill colour comes from the decoration', (tester) async {
    const fill = Color(0xFF112233);
    await tester.pumpWidget(
      _field(
        const InputDecoration(filled: true, fillColor: fill),
        focus: FocusNode(),
      ),
    );

    final decoration = _decorator(tester).decoration;
    check(decoration.filled).equals(true);
    check(decoration.fillColor).equals(fill);
  });

  testWidgets('the focused border follows the field focus node', (
    tester,
  ) async {
    final focus = FocusNode();
    await tester.pumpWidget(
      _field(
        const InputDecoration(
          border: OutlineInputBorder(),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: Color(0xFF0000FF)),
          ),
        ),
        focus: focus,
      ),
    );

    check(_decorator(tester).isFocused).isFalse;
    focus.requestFocus();
    await tester.pump();
    check(_decorator(tester).isFocused).isTrue;
  });

  testWidgets('the style content padding is used as the fallback', (
    tester,
  ) async {
    const padding = EdgeInsets.symmetric(horizontal: 20, vertical: 14);
    await tester.pumpWidget(
      _field(
        const InputDecoration(),
        focus: FocusNode(),
        style: const MathFieldStyle(contentPadding: padding),
      ),
    );

    check(_decorator(tester).decoration.contentPadding).equals(padding);
  });

  testWidgets('an explicit decoration padding overrides the style fallback', (
    tester,
  ) async {
    const decorationPadding = EdgeInsets.all(7);
    await tester.pumpWidget(
      _field(
        const InputDecoration(contentPadding: decorationPadding),
        focus: FocusNode(),
        style: const MathFieldStyle(
          contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
    );

    check(_decorator(tester).decoration.contentPadding)
        .equals(decorationPadding);
  });

  testWidgets('the field is empty only before any atoms are typed', (
    tester,
  ) async {
    final controller = MathEditingController();
    final focus = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 160,
            child: MathField(
              controller: controller,
              decoration: const InputDecoration(hintText: 'Hint'),
              focusNode: focus,
              keyboardType: MathKeyboardType.system,
            ),
          ),
        ),
      ),
    );

    check(_decorator(tester).isEmpty).isTrue;
    controller.insertLatex('x');
    await tester.pump();
    check(_decorator(tester).isEmpty).isFalse;
  });

  testWidgets('isHovering follows pointer hover', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 160,
            child: MathField(
              controller: controller,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              keyboardType: MathKeyboardType.system,
            ),
          ),
        ),
      ),
    );

    check(_decorator(tester).isHovering).isFalse;
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(500, 500));
    await tester.pump();
    check(_decorator(tester).isHovering).isFalse;

    await gesture.moveTo(tester.getCenter(find.byType(InputDecorator)));
    await tester.pump();
    check(_decorator(tester).isHovering).isTrue;

    await gesture.moveTo(const Offset(500, 500));
    await tester.pump();
    check(_decorator(tester).isHovering).isFalse;
  });

  testWidgets('an outline label inset balances the formula gaps', (
    tester,
  ) async {
    const childKey = ValueKey<String>('decorated_child');
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            child: MathFieldDecoration(
              decoration: const InputDecoration(
                labelText: 'Expression',
                border: OutlineInputBorder(),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
              isFocused: false,
              isEmpty: false,
              child: const SizedBox(key: childKey, height: 40),
            ),
          ),
        ),
      ),
    );

    final decorator = tester.getRect(find.byType(InputDecorator));
    final child = tester.getRect(find.byKey(childKey));
    final label = tester.getRect(find.text('Expression'));

    // The floating label's lower half sits in the content area, so the child
    // is shifted down by that half to leave matching visible gaps.
    check(child.top - label.bottom)
        .isCloseTo(decorator.bottom - child.bottom, 0.5);
    check(child.top - decorator.top).isGreaterThan(14);
  });

  testWidgets('the floating label inset animates with the label', (
    tester,
  ) async {
    const childKey = ValueKey<String>('animated_child');
    late StateSetter setFloating;
    var floating = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: StatefulBuilder(
            builder: (context, setState) {
              setFloating = setState;
              return SizedBox(
                width: 320,
                child: MathFieldDecoration(
                  decoration: const InputDecoration(
                    labelText: 'Expression',
                    border: OutlineInputBorder(),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  isFocused: floating,
                  isEmpty: !floating,
                  child: const SizedBox(key: childKey, height: 40),
                ),
              );
            },
          ),
        ),
      ),
    );
    final before = tester.getRect(find.byKey(childKey)).top;

    setFloating(() => floating = true);
    await tester.pump();
    final firstFrame = tester.getRect(find.byKey(childKey)).top;
    await tester.pump(const Duration(milliseconds: 83));
    final midpoint = tester.getRect(find.byKey(childKey)).top;
    await tester.pump(const Duration(milliseconds: 84));
    final settled = tester.getRect(find.byKey(childKey)).top;

    check(settled).isGreaterThan(before);
    check(midpoint).isGreaterThan(firstFrame);
    check(midpoint).isLessThan(settled);
  });

  testWidgets('an unlabelled outline field adds no label inset', (
    tester,
  ) async {
    const childKey = ValueKey<String>('plain_child');
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            child: MathFieldDecoration(
              decoration: const InputDecoration(border: OutlineInputBorder()),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
              isFocused: false,
              isEmpty: false,
              child: const SizedBox(key: childKey, height: 40),
            ),
          ),
        ),
      ),
    );

    final decorator = tester.getRect(find.byType(InputDecorator));
    final child = tester.getRect(find.byKey(childKey));
    check(child.top - decorator.top).isCloseTo(14, 0.5);
    check(decorator.bottom - child.bottom).isCloseTo(14, 0.5);
  });

  testWidgets('an inline outline label adds no floating inset', (tester) async {
    const labelledKey = ValueKey<String>('labelled_field');
    const plainKey = ValueKey<String>('plain_field');
    const labelledChildKey = ValueKey<String>('labelled_child');
    const plainChildKey = ValueKey<String>('plain_child');
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 14);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: Row(
            children: [
              SizedBox(
                width: 160,
                child: MathFieldDecoration(
                  key: labelledKey,
                  decoration: const InputDecoration(
                    labelText: 'Expression',
                    border: OutlineInputBorder(),
                  ),
                  contentPadding: padding,
                  isFocused: false,
                  isEmpty: true,
                  child: const SizedBox(key: labelledChildKey, height: 40),
                ),
              ),
              SizedBox(
                width: 160,
                child: MathFieldDecoration(
                  key: plainKey,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                  contentPadding: padding,
                  isFocused: false,
                  isEmpty: true,
                  child: const SizedBox(key: plainChildKey, height: 40),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final labelledDecorator = tester.getRect(
      find.descendant(
        of: find.byKey(labelledKey),
        matching: find.byType(InputDecorator),
      ),
    );
    final plainDecorator = tester.getRect(
      find.descendant(
        of: find.byKey(plainKey),
        matching: find.byType(InputDecorator),
      ),
    );
    final labelledChild = tester.getRect(find.byKey(labelledChildKey));
    final plainChild = tester.getRect(find.byKey(plainChildKey));
    check(labelledChild.top - labelledDecorator.top)
        .isCloseTo(plainChild.top - plainDecorator.top, 0.001);
  });

  testWidgets('the label inset follows the inherited outline and style', (
    tester,
  ) async {
    const childKey = ValueKey<String>('themed_child');
    await tester.pumpWidget(
      MaterialApp(
        home: InputDecorationTheme(
          data: const InputDecorationThemeData(
            border: OutlineInputBorder(),
            floatingLabelStyle: TextStyle(fontSize: 20),
          ),
          child: Center(
            child: SizedBox(
              width: 320,
              child: MathFieldDecoration(
                decoration: const InputDecoration(labelText: 'Expression'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                isFocused: false,
                isEmpty: false,
                child: const SizedBox(key: childKey, height: 40),
              ),
            ),
          ),
        ),
      ),
    );

    final decorator = tester.getRect(find.byType(InputDecorator));
    final child = tester.getRect(find.byKey(childKey));
    final label = tester.getRect(find.text('Expression'));
    check(child.top - label.bottom)
        .isCloseTo(decorator.bottom - child.bottom, 0.5);
    check(child.top - decorator.top).isGreaterThan(20);
  });
}
