import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/editor_internals.dart'
    show CachedKatexLowering;
import 'package:flutter_math_editor/flutter_math_editor.dart'
    show
        MathEditingController,
        MathField,
        MathFormField,
        SpokenMathConfig,
        SpokenMathStrings;
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart' show renderNodesToBox;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/render/render_math_editable.dart'
    show RenderMathEditable, RenderMathEditableBox;
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart'
    show
        LatexCodec,
        MathDocument,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot;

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
  testWidgets('shared: unmounting one field keeps the other attached', (
    tester,
  ) async {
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
    check(
      survivingAfter.attached,
      because: 'field A must not detach field B\'s render box',
    ).isTrue;
    check(ControllerHostBinding.of(controller).attachedFieldCount).equals(1);
  });

  testWidgets('RTL caret is visible at 0, middle and end', (tester) async {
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
      final x = box.localToGlobal(caret.center).dx;
      check(
        x >= 0 && x <= 120,
        because: 'RTL caret at offset $offset is at global x = $x',
      ).isTrue;
    }
  });

  testWidgets('reset restores editor content', (tester) async {
    final formKey = GlobalKey<FormState>();
    final controller = MathEditingController();
    await tester.pumpWidget(
      _app(
        Form(
          key: formKey,
          child: MathFormField(
            controller: controller,
            initialValue: r'\frac{a}{b}',
          ),
        ),
      ),
    );
    await tester.pump();
    controller.latex = r'x^2 + 1';
    await tester.pump();
    formKey.currentState!.reset();
    await tester.pump();
    check(controller.latex).equals(r'\frac{a}{b}');
  });

  testWidgets('a keystroke runs one spoken pass', (tester) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    final focus = FocusNode();
    final strings = _CountingStrings();
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 400,
          child: MathField(
            controller: controller,
            focusNode: focus,
            spokenMath: SpokenMathConfig(strings: strings),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    final before = strings.fractionCalls;
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.pump();
    // One verbalization plus one cached caret-anchor derivation;
    // a duplicate rebuild would double both counts.
    check(strings.fractionCalls - before).equals(2);
  });

  test('cache survives scripts and evicts deleted nodes', () {
    final document = LatexCodec.decode(r'x^2+\frac{a}{b}+y_1');
    final cache = CachedKatexLowering();
    final first = cache.lower(document);
    check(cache.cachedNodeCount).isGreaterThan(0);

    final replacement = LatexCodec.decode(r'\frac{c}{d}').root.children.single;
    final edited = MathDocument(
      root: MathSlot(<MathNode>[
        document.root.children[0],
        document.root.children[1],
        replacement,
        document.root.children[4],
        document.root.children[5],
        document.root.children[6],
      ]),
    );
    final second = cache.lower(edited);
    check(identical(first.first, second.first)).isTrue;
    final cachedBox = renderNodesToBox(second);
    final plainBox = renderNodesToBox(KatexLowering.lower(edited));
    check(cachedBox.width).isCloseTo(plainBox.width, 1e-6);

    final one = MathDocument(
      root: MathSlot(<MathNode>[document.root.children[0]]),
    );
    cache.lower(one);
    check(cache.cachedNodeCount).equals(1);
  });

  test('latex= clears undo history', () {
    final controller = MathEditingController(initialLatex: 'x');
    controller.insertSymbol('y');
    check(controller.canUndo).isTrue;
    controller.latex = 'z';
    check(controller.canUndo).isFalse;
  });

  test('two controllers have disjoint node ids', () {
    final first = MathEditingController(initialLatex: r'x+1+\frac{a}{b}');
    final second = MathEditingController(initialLatex: r'x+1+\frac{a}{b}');
    final a = first.document.root.children.map((node) => node.id).toSet();
    final b = second.document.root.children.map((node) => node.id).toSet();
    check(a.intersection(b)).isEmpty;
  });
}
