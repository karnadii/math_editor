@Tags(['golden'])
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, PhysicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show InputDecoration, MaterialApp, OutlineInputBorder, Scaffold, ThemeData;
import 'package:math_editor_core/math_editor_core.dart' show RawLatexNode;

/// Linux-only visual coverage for real wrapped fields.
const _fieldKey = ValueKey<String>('soft-wrap-golden-field');
const _fieldWidth = 210.0;
const _source = r'\frac{a+b}{c}+x^2+\mathbb{R}+\sqrt{y}+z_1+w_2';

Future<RenderMathEditableBox> _pumpWrappedField(
  WidgetTester tester, {
  required ThemeData theme,
  double textScale = 1,
}) async {
  // Touch selection handles and their context menu are covered separately;
  // this golden isolates the field's line, glyph, selection and caret paint.
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  final controller = MathEditingController(initialLatex: _source);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  addTearDown(controller.dispose);
  addTearDown(() => debugDefaultTargetPlatformOverride = null);

  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: _fieldKey,
              child: SizedBox(
                width: _fieldWidth,
                child: MathField(
                  controller: controller,
                  focusNode: focus,
                  softWrap: true,
                  style: const MathFieldStyle(fontSize: 20),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.all(4),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  await tester.pump();

  // Start at the document end and select the final two root groups through
  // real keys. Both endpoints, the active highlight and the caret stay on a
  // lower wrapped line at each of the three theme/scale configurations.
  await tester.sendKeyDownEvent(
    LogicalKeyboardKey.shiftLeft,
    platform: 'linux',
    physicalKey: PhysicalKeyboardKey.shiftLeft,
  );
  for (var i = 0; i < 2; i++) {
    await tester.sendKeyEvent(
      LogicalKeyboardKey.arrowLeft,
      platform: 'linux',
      physicalKey: PhysicalKeyboardKey.arrowLeft,
    );
  }
  await tester.sendKeyUpEvent(
    LogicalKeyboardKey.shiftLeft,
    platform: 'linux',
    physicalKey: PhysicalKeyboardKey.shiftLeft,
  );
  await tester.pump();
  await tester.pump();

  final box = tester.renderObject<RenderMathEditableBox>(
    find.byType(RenderMathEditable),
  );
  check(tester.widget<MathField>(find.byType(MathField)).softWrap).isTrue;
  check(box.hitMap.lines.length).isGreaterThan(1);
  check(controller.document.root.children.whereType<RawLatexNode>()).isNotEmpty;
  check(controller.selection.isCollapsed).isFalse;
  check(box.hitMap.lineForCaret(controller.selection.base)).isGreaterThan(0);
  check(box.hitMap.lineForCaret(controller.selection.extent)).isGreaterThan(0);
  check(box.selection).isNotNull;
  check(box.caretPosition).equals(controller.selection.extent);
  return box;
}

void main() {
  testWidgets('light theme narrow wrapped field', (tester) async {
    await _pumpWrappedField(tester, theme: ThemeData.light());
    await expectLater(
      find.byKey(_fieldKey),
      matchesGoldenFile('goldens/soft_wrap_light.png'),
    );
  });

  testWidgets('dark theme narrow wrapped field', (tester) async {
    await _pumpWrappedField(tester, theme: ThemeData.dark());
    await expectLater(
      find.byKey(_fieldKey),
      matchesGoldenFile('goldens/soft_wrap_dark.png'),
    );
  });

  testWidgets('200% text scale narrow wrapped field', (tester) async {
    await _pumpWrappedField(tester, theme: ThemeData.light(), textScale: 2);
    await expectLater(
      find.byKey(_fieldKey),
      matchesGoldenFile('goldens/soft_wrap_text_scale_200.png'),
    );
  });
}
