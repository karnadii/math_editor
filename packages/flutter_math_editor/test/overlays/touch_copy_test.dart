import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart' show MathPosition;

void main() {
  testWidgets('long-press a fraction then Copy writes it, focus stays', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final first = MathEditingController(initialLatex: r'\frac{1}{2}+x');
    final second = MathEditingController(initialLatex: 'y');
    final clipboard = InMemoryMathClipboard();
    final firstFocus = FocusNode();
    final secondFocus = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              MathField(
                key: const Key('a'),
                controller: first,
                focusNode: firstFocus,
                clipboard: clipboard,
              ),
              MathField(
                key: const Key('b'),
                controller: second,
                focusNode: secondFocus,
                clipboard: clipboard,
              ),
            ],
          ),
        ),
      ),
    );
    final box = tester.renderObject<RenderMathEditableBox>(
      find.descendant(
        of: find.byKey(const Key('a')),
        matching: find.byType(RenderMathEditable),
      ),
    );
    final target = box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: 0)).center + const Offset(8, 0),
    );
    await tester.longPressAt(target);
    await tester.pump();
    await tester.pump();

    check(firstFocus.hasFocus).equals(true);
    check(secondFocus.hasFocus).equals(false);
    check(first.selectedLatex.isNotEmpty).equals(true);

    await tester.tap(find.text('Copy'));
    await tester.pump();
    check(clipboard.text).equals(r'\frac{1}{2}');
  });

  testWidgets('double-tap a fraction then Copy', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController(initialLatex: r'\frac{1}{2}+x');
    final clipboard = InMemoryMathClipboard();
    final focus = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MathField(
            controller: controller,
            focusNode: focus,
            clipboard: clipboard,
            autofocus: true,
          ),
        ),
      ),
    );
    final box = tester.renderObject<RenderMathEditableBox>(
      find.byType(RenderMathEditable),
    );
    final target = box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: 0)).center + const Offset(8, 0),
    );
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(target);
    await tester.pump();
    await tester.pump();
    check(focus.hasFocus).equals(true);
    check(find.text('Copy').evaluate().length).equals(1);
    await tester.tap(find.text('Copy'));
    await tester.pump();
    check(clipboard.text).equals(r'\frac{1}{2}');
  });
}
