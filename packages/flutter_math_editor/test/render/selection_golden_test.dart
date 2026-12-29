@Tags(['golden'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

/// Linux-only golden proving that an active selection paints a highlight. The expression is a fraction so the highlight covers a nested
/// slot's sibling atoms.
void main() {
  testWidgets('paints a selection highlight over a fraction', (tester) async {
    final document = LatexCodec.decode(r'\frac{a+b}{c}');
    final fraction = document.root.children.single as FractionNode;
    RenderMathEditableBox? box;
    final key = ValueKey<String>('selection_frac');

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: RenderMathEditable(
              root: renderNodesToBox(KatexLowering.lower(document)),
              document: document,
              // Transparent glyphs let the highlight rects show through in
              // goldens, where KaTeX fonts may rasterize as opaque tofu.
              style: const MathRenderStyle(
                fontSize: 48,
                color: Color(0x00000000),
                selectionColor: Color(0xFF3355CC),
              ),
              onRenderObjectCreated: (value) => box = value,
            ),
          ),
        ),
      ),
    );

    final numeratorPath = <SlotSegment>[SlotSegment(fraction.id, 0)];
    box!.applyViewState(
      caretPosition: box!.caretPosition,
      selection: MathSelection(
        base: MathPosition(slotPath: numeratorPath, offset: 0),
        extent: MathPosition(slotPath: numeratorPath, offset: 3),
      ),
      errorNodeIds: box!.errorNodeIds,
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byKey(key),
      matchesGoldenFile('goldens/selection_frac.png'),
    );
  });
}
