import 'package:checks/checks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

/// Verifies that inline math shares its alphabetic baseline with adjacent
/// [Text] in a baseline-aligned [Row].
void main() {
  // A fixed size keeps the pixel comparisons deterministic on the golden host.
  const fontSize = 24.0;

  testWidgets(
    'aligns the math baseline with adjacent Text baselines in a Row',
    (tester) async {
      final beforeKey = UniqueKey();
      final mathKey = UniqueKey();
      final afterKey = UniqueKey();
      final textStyle = TextStyle(fontSize: fontSize);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text('before', key: beforeKey, style: textStyle),
                RenderMathEditable(
                  key: mathKey,
                  root: renderToBox(r'x+y'),
                  style: const MathRenderStyle(fontSize: fontSize),
                ),
                Text('after', key: afterKey, style: textStyle),
              ],
            ),
          ),
        ),
      );

      final before = tester.renderObject<RenderParagraph>(
        find.byKey(beforeKey),
      );
      final math = tester.renderObject<RenderMathEditableBox>(
        find.byKey(mathKey),
      );
      final after = tester.renderObject<RenderParagraph>(find.byKey(afterKey));

      final mathBaseline = math.computeDistanceToActualBaseline(
        TextBaseline.alphabetic,
      );
      check(mathBaseline).isNotNull;
      final beforeY = _globalY(
        before,
        before.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      );
      final mathY = _globalY(math, mathBaseline!);
      final afterY = _globalY(
        after,
        after.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      );

      check(mathY).isCloseTo(beforeY, 1);
      check(mathY).isCloseTo(afterY, 1);

      // Math defines no ideographic baseline, so it reports the documented
      // `null` fallback rather than inventing one.
      check(math.computeDistanceToActualBaseline(TextBaseline.ideographic))
          .isNull;
    },
  );
}

/// Returns the global y coordinate of the point [distance] below [box]'s top.
double _globalY(RenderBox box, double distance) =>
    box.localToGlobal(Offset(0, distance)).dy;
