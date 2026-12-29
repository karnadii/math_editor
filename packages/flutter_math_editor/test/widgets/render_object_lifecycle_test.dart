import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

String _longLatex() => List<String>.generate(64, (_) => 'x').join(' + ');

Widget _app(Widget body, {TextDirection textDirection = TextDirection.ltr}) =>
    MaterialApp(
      home: Directionality(
        textDirection: textDirection,
        child: Scaffold(body: body),
      ),
    );

final class _CountingStrings extends SpokenMathStrings {
  int fractionCalls = 0;

  @override
  String simpleFraction(String numerator, String denominator) {
    fractionCalls++;
    return super.simpleFraction(numerator, denominator);
  }
}

void main() {
  testWidgets(
    'unmounting one of two fields sharing a controller keeps the other '
    'attached',
    (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      Widget fields(List<String> keys) => _app(
        Column(
          children: [
            for (final key in keys)
              SizedBox(
                height: 100,
                child: MathField(
                  key: ValueKey<String>(key),
                  controller: controller,
                ),
              ),
          ],
        ),
      );

      await tester.pumpWidget(fields(<String>['a', 'b']));
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('a')),
          matching: find.byType(RenderMathEditable),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(fields(<String>['b']));
      await tester.pump();

      final survivingAfter = tester.renderObject<RenderMathEditableBox>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('b')),
          matching: find.byType(RenderMathEditable),
        ),
      );
      check(survivingAfter.attached).isTrue;
      final binding = ControllerHostBinding.of(controller);
      check(binding.attachedFieldCount).equals(1);
      check(
        identical(
          binding.activeGeometry,
          tester.state<MathFieldState>(find.byKey(const ValueKey<String>('b'))),
        ),
      ).isTrue;
    },
  );

  testWidgets(
    'unmounting the second of two shared fields keeps the first attached '
    '',
    (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      Widget fields(List<String> keys) => _app(
        Column(
          children: [
            for (final key in keys)
              SizedBox(
                height: 100,
                child: MathField(
                  key: ValueKey<String>(key),
                  controller: controller,
                ),
              ),
          ],
        ),
      );
      await tester.pumpWidget(fields(<String>['a', 'b']));
      await tester.pump();

      await tester.pumpWidget(fields(<String>['a']));
      await tester.pump();
      final firstBox = tester.renderObject<RenderMathEditableBox>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('a')),
          matching: find.byType(RenderMathEditable),
        ),
      );
      check(firstBox.attached).isTrue;
      final binding = ControllerHostBinding.of(controller);
      check(binding.attachedFieldCount).equals(1);
      check(
        identical(
          binding.activeGeometry,
          tester.state<MathFieldState>(find.byKey(const ValueKey<String>('a'))),
        ),
      ).isTrue;
    },
  );

  testWidgets(
    'swapping the controller detaches the old one and attaches the new '
    '',
    (tester) async {
      final first = MathEditingController(initialLatex: 'x');
      final second = MathEditingController(initialLatex: 'y');
      await tester.pumpWidget(
        _app(SizedBox(width: 300, child: MathField(controller: first))),
      );
      await tester.pump();
      check(find.byType(RenderMathEditable).evaluate()).length.equals(1);
      check(ControllerHostBinding.of(first).attachedFieldCount).equals(1);

      await tester.pumpWidget(
        _app(SizedBox(width: 300, child: MathField(controller: second))),
      );
      await tester.pump();

      check(ControllerHostBinding.of(first).attachedFieldCount).equals(0);
      check(ControllerHostBinding.of(second).attachedFieldCount).equals(1);
      final box = tester.renderObject<RenderMathEditableBox>(
        find.byType(RenderMathEditable),
      );
      check(box.attached).isTrue;
    },
  );

  testWidgets(
    'RTL caret is visible at the start, middle and end of a long document '
    '',
    (tester) async {
      final controller = MathEditingController(initialLatex: _longLatex());
      final focusNode = FocusNode();
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 120,
            child: MathField(controller: controller, focusNode: focusNode),
          ),
          textDirection: TextDirection.rtl,
        ),
      );
      focusNode.requestFocus();
      await tester.pump();
      await tester.pump();

      final box = tester.renderObject<RenderMathEditableBox>(
        find.byType(RenderMathEditable),
      );
      final length = controller.document.root.length;
      for (final offset in <int>[0, length ~/ 2, length]) {
        controller.selection = MathSelection.collapsed(
          MathPosition(offset: offset),
        );
        await tester.pump();
        await tester.pump();
        final caret = box.hitMap.caretRect(controller.selection.extent);
        final globalX = box.localToGlobal(caret.center).dx;
        check(
          globalX >= 0 && globalX <= 120,
          because: 'RTL caret at offset $offset is at global x = $globalX',
        ).isTrue;
      }
    },
  );

  testWidgets('one keystroke causes one setState and one spoken pass', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    final focusNode = FocusNode();
    final strings = _CountingStrings();
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 400,
          child: MathField(
            controller: controller,
            focusNode: focusNode,
            spokenMath: SpokenMathConfig(strings: strings),
          ),
        ),
      ),
    );
    focusNode.requestFocus();
    await tester.pump();

    final state = tester.state<MathFieldState>(find.byType(MathField));
    final setStateBefore = state.debugSetStateCalls;
    final verbalizeBefore = strings.fractionCalls;

    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.pump();

    check(state.debugSetStateCalls - setStateBefore).equals(1);
    // One document change runs exactly one verbalization plus one cached
    // caret-anchor derivation (its offsets into the spoken value).
    // A duplicate rebuild would double both counts.
    check(strings.fractionCalls - verbalizeBefore).equals(2);
  });

  testWidgets('a rebuild with an unchanged document does not re-verbalize', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    final strings = _CountingStrings();
    Widget app({required Color color}) => _app(
      SizedBox(
        width: 400,
        child: MathField(
          controller: controller,
          spokenMath: SpokenMathConfig(strings: strings),
          style: MathFieldStyle(color: color),
        ),
      ),
    );

    await tester.pumpWidget(app(color: const Color(0xFF000000)));
    final before = strings.fractionCalls;
    check(before).isGreaterThan(0);

    // A colour-only theme change rebuilds the field but leaves the AST alone.
    await tester.pumpWidget(app(color: const Color(0xFF112233)));
    await tester.pump();
    check(strings.fractionCalls).equals(before);
  });
}
