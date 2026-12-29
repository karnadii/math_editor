import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:math_editor_core/src/selection/traversal.dart';

BoxNode _render(MathDocument document) =>
    renderNodesToBox(KatexLowering.lower(document));

void main() {
  testWidgets('a global tap is converted to a local caret position', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\frac{a}{b}+c');
    RenderMathEditableBox? renderBox;
    MathPosition? tapped;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) {
              final box = renderBox;
              if (box == null) return;
              tapped = box.hitMap.resolveTap(
                box.globalToLocal(details.globalPosition),
              );
            },
            child: RenderMathEditable(
              root: _render(document),
              document: document,
              style: MathRenderStyle(fontSize: 30),
              onRenderObjectCreated: (box) => renderBox = box,
            ),
          ),
        ),
      ),
    );

    final box = renderBox!;
    final atom = box.hitMap.hitBoxes.firstWhere(
      (hit) => !hit.ref.isRoot && hit.ref.slotIndex == null,
    );
    final local = Offset(atom.rect.left + 1, atom.rect.center.dy);
    await tester.tapAt(box.localToGlobal(local));

    check(tapped).isNotNull;
    check(tapped!).equals(atom.position);

    final right = Offset(atom.rect.right - 1, atom.rect.center.dy);
    await tester.tapAt(box.localToGlobal(right));
    check(tapped!).equals(moveRight(document, atom.position));
  });
}
