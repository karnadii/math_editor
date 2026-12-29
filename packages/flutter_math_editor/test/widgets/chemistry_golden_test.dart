@Tags(['golden'])
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/widgets.dart'
    show
        ColoredBox,
        EdgeInsets,
        MediaQuery,
        MediaQueryData,
        Padding,
        RepaintBoundary,
        SizedBox,
        TextScaler,
        ValueKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show InputDecoration, MaterialApp, OutlineInputBorder, Scaffold, ThemeData;
import 'package:math_editor_core/math_editor_core.dart' show ChemistryNode;

/// Linux-only chemistry rendering in both themes and at 200% text scale.
const _fieldKey = ValueKey<String>('chemistry-golden-field');
const _source = r'\ce{2H2 + O2 -> 2H2O}\quad\ce{Fe^{3+}(aq)}';

Future<RenderMathEditableBox> _pumpChemistry(
  WidgetTester tester, {
  required ThemeData theme,
  double textScale = 1,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final controller = MathEditingController(initialLatex: _source);
  addTearDown(controller.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: RepaintBoundary(
            key: _fieldKey,
            child: ColoredBox(
              color: theme.colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: 490,
                  child: MathField(
                    controller: controller,
                    softWrap: true,
                    style: const MathFieldStyle(fontSize: 20),
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.all(8),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();

  check(controller.document.root.children.whereType<ChemistryNode>().length)
      .equals(2);
  final box = tester.renderObject<RenderMathEditableBox>(
    find.byType(RenderMathEditable),
  );
  check(box.hitMap.hitBoxes).isNotEmpty;
  return box;
}

void main() {
  testWidgets('light theme chemistry reaction, charge and aqueous state', (
    tester,
  ) async {
    await _pumpChemistry(tester, theme: ThemeData.light());
    await expectLater(
      find.byKey(_fieldKey),
      matchesGoldenFile('goldens/chemistry_light.png'),
    );
  });

  testWidgets('dark theme chemistry reaction, charge and aqueous state', (
    tester,
  ) async {
    await _pumpChemistry(tester, theme: ThemeData.dark());
    await expectLater(
      find.byKey(_fieldKey),
      matchesGoldenFile('goldens/chemistry_dark.png'),
    );
  });

  testWidgets('200% text scale reflows chemistry without splitting atoms', (
    tester,
  ) async {
    final box = await _pumpChemistry(
      tester,
      theme: ThemeData.light(),
      textScale: 2,
    );
    check(box.hitMap.lines.length).isGreaterThan(1);
    await expectLater(
      find.byKey(_fieldKey),
      matchesGoldenFile('goldens/chemistry_text_scale_200.png'),
    );
  });
}
