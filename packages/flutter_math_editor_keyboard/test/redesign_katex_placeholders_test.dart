import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keycap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart'
    show BoxNode, EncloseNode, HBoxNode, SpanNode, VListNode, renderToBox;

import 'redesign_support.dart';

void _visit(BoxNode node, List<BoxNode> out) {
  out.add(node);
  final children = switch (node) {
    SpanNode(:final children) => children,
    HBoxNode(:final children) => children,
    VListNode(:final children) => [
      for (final child in children)
        if (child.elem != null) child.elem!,
    ],
    EncloseNode(:final child) => [child],
    _ => const <BoxNode>[],
  };
  for (final child in children) {
    _visit(child, out);
  }
}

List<String> _spanColors(String latex) {
  final substituted = latex
      .replaceAll(mathKeycapCaretSlotColor, '#123456')
      .replaceAll(mathKeycapOtherSlotColor, '#654321');
  final nodes = <BoxNode>[];
  _visit(renderToBox(substituted), nodes);
  return nodes
      .whereType<SpanNode>()
      .map((node) => node.color ?? '')
      .where((color) => color.isNotEmpty)
      .toList();
}

void main() {
  final caret = r'\textcolor{' + mathKeycapCaretSlotColor + r'}{\blacksquare}';
  final other = r'\textcolor{' + mathKeycapOtherSlotColor + r'}{\square}';

  test(
    'katex_layout supports \\textcolor{#RRGGBB}{...} with both box glyphs',
    () {
      for (final entry in <(String, List<String>)>[
        ('\\frac{$caret}{$other}', <String>['#123456', '#654321']),
        ('$caret^{$other}', <String>['#123456', '#654321']),
        ('\\sqrt{$caret}', <String>['#123456']),
      ]) {
        final (latex, expected) = entry;
        final colors = _spanColors(latex);
        for (final color in expected) {
          check(colors, because: 'span colours in $latex').contains(color);
        }
      }
    },
  );

  testWidgets('MathKeycap renders the coloured template', (tester) async {
    resetSurface(tester);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MathKeycap('\\frac{$caret}{$other}'),
      ),
    );
    await tester.pump();
    expect(find.byType(MathKeycap), findsOneWidget);
  });

  testWidgets('malformed LaTeX fallback replaces raw sentinel colours', (
    tester,
  ) async {
    final malformed = '\\frac{$caret}{$other}\\nonexistentcommand';
    check(malformed.contains(mathKeycapCaretSlotColor)).equals(true);
    check(malformed.contains(mathKeycapOtherSlotColor)).equals(true);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MathKeycap(malformed),
      ),
    );
    await tester.pump();

    final fallback = tester.widget<Text>(
      find.descendant(of: find.byType(MathKeycap), matching: find.byType(Text)),
    );
    check(fallback.data).equals(
      malformed
          .replaceAll(mathKeycapCaretSlotColor, '■')
          .replaceAll(mathKeycapOtherSlotColor, '□'),
    );
    check(fallback.data!.contains(mathKeycapCaretSlotColor)).isFalse;
    check(fallback.data!.contains(mathKeycapOtherSlotColor)).isFalse;
  });
}
