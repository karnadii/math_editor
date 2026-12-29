import 'package:checks/checks.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show CachedKatexLowering;
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart' show BoxNode, renderNodesToBox;
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart'
    show LatexCodec, MathDocument, MathNode, MathSlot;

List<double> _signature(BoxNode node) => <double>[
  node.width,
  node.height,
  node.depth,
];

void main() {
  test('cache hits survive a script and an edit elsewhere', () {
    final document = LatexCodec.decode(r'x^2+\frac{a}{b}+y_1');
    final cache = CachedKatexLowering();
    final first = cache.lower(document);
    check(cache.cachedNodeCount).isGreaterThan(0);

    // Replace only the middle group; the x^2 and y_1 groups keep their node
    // identity and must be reused from the cache.
    final replacement = LatexCodec.decode(r'\frac{c}{d}').root.children.single;
    final edited = MathDocument(
      root: MathSlot(<MathNode>[
        document.root.children[0], // x
        document.root.children[1], // ^2
        replacement, // \frac{c}{d} instead of \frac{a}{b}
        document.root.children[4], // +
        document.root.children[5], // y
        document.root.children[6], // _1
      ]),
    );
    final second = cache.lower(edited);

    check(identical(first.first, second.first)).isTrue;
    check(identical(first.last, second.last)).isTrue;

    // Correctness: cached lowering still matches the uncached box tree.
    final cachedBox = renderNodesToBox(second);
    final plainBox = renderNodesToBox(KatexLowering.lower(edited));
    check(_signature(cachedBox)).deepEquals(_signature(plainBox));
  });

  test('deleted nodes are evicted from the cache', () {
    final three = LatexCodec.decode(r'x+y+z');
    final cache = CachedKatexLowering();
    cache.lower(three);
    check(cache.cachedNodeCount).equals(three.root.children.length);

    final one = MathDocument(
      root: MathSlot(<MathNode>[three.root.children[0]]),
    );
    cache.lower(one);
    check(cache.cachedNodeCount).equals(1);
  });
}
