import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A tall surface so the 200% keyboard is never clipped by the test viewport.
Future<void> _tallSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1200, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// The virtual keyboard must honour the ambient text scaler without overflow.
Widget _keyboard({TextScaler? textScaler}) {
  Widget app = MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 480,
          child: MathKeyboard(controller: MathEditingController()),
        ),
      ),
    ),
  );
  if (textScaler != null) {
    app = MediaQuery(
      data: MediaQueryData(
        size: const Size(1200, 1600),
        textScaler: textScaler,
      ),
      child: app,
    );
  }
  return app;
}

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(MathKeyboard)).height;

void main() {
  testWidgets('the keyboard grows at 200% text scale without overflow', (
    tester,
  ) async {
    await _tallSurface(tester);
    await tester.pumpWidget(_keyboard());
    final normal = _height(tester);
    check(normal).isGreaterThan(0);

    await tester.pumpWidget(_keyboard(textScaler: TextScaler.linear(2)));
    final scaled = _height(tester);
    check(scaled).isGreaterThan(normal);
    check(tester.takeException()).isNull;
  });

  testWidgets('keycaps remain tappable at 200% text scale', (tester) async {
    await _tallSurface(tester);
    final controller = MathEditingController();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(1200, 1600),
          textScaler: TextScaler.linear(2),
        ),
        child: MaterialApp(
          home: Scaffold(body: MathKeyboard(controller: controller)),
        ),
      ),
    );

    final key = find.descendant(
      of: find.byWidgetPredicate(
        (widget) =>
            widget is KeyedSubtree &&
            widget.key is ValueKey<String> &&
            (widget.key as ValueKey<String>).value.startsWith('math-key-'),
      ),
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == '7',
      ),
    );
    await tester.tap(key);
    await tester.pump();
    check(controller.latex).equals('7');
    check(tester.takeException()).isNull;
  });
}
