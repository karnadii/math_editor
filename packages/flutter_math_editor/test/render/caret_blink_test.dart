import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/caret_blink_controller.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

BoxNode _render(MathDocument document) =>
    renderNodesToBox(KatexLowering.lower(document));

/// Provides one stable [TickerProvider] for the blink ticker.
class _TickerHost extends StatefulWidget {
  const _TickerHost({required this.builder});

  final Widget Function(TickerProvider provider) builder;

  @override
  State<_TickerHost> createState() => _TickerHostState();
}

class _TickerHostState extends State<_TickerHost>
    with SingleTickerProviderStateMixin {
  @override
  Widget build(BuildContext context) => widget.builder(this);
}

/// Counts layout passes so the repaint-only invariant can be verified.
class _CountingBox extends RenderMathEditableBox {
  _CountingBox({
    required super.root,
    super.document,
    required super.style,
    super.tickerProvider,
    super.caretBlinkEnabled,
  });

  int layoutPasses = 0;

  @override
  void performLayout() {
    layoutPasses++;
    super.performLayout();
  }
}

/// Test widget that installs [_CountingBox] via `createRenderObject`.
class _CountingEditable extends RenderMathEditable {
  const _CountingEditable({
    required super.root,
    super.document,
    required super.style,
    super.tickerProvider,
    super.caretBlinkEnabled,
    required this.onBoxCreated,
  });

  final ValueChanged<_CountingBox> onBoxCreated;

  @override
  _CountingBox createRenderObject(BuildContext context) {
    final box = _CountingBox(
      root: root,
      document: document,
      style: style,
      tickerProvider: tickerProvider,
      caretBlinkEnabled: caretBlinkEnabled,
    );
    onBoxCreated(box);
    return box;
  }
}

Future<_CountingBox> _pump(
  WidgetTester tester, {
  required BoxNode root,
  required MathDocument document,
  bool blinkEnabled = true,
}) async {
  _CountingBox? box;
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: _TickerHost(
          builder: (provider) => _CountingEditable(
            root: root,
            document: document,
            style: MathRenderStyle(fontSize: 30),
            tickerProvider: provider,
            caretBlinkEnabled: blinkEnabled,
            onBoxCreated: (created) => box = created,
          ),
        ),
      ),
    ),
  );
  check(box).isNotNull;
  return box!;
}

void main() {
  testWidgets('caret blinks on a 500 ms repeating ticker', (tester) async {
    final document = LatexCodec.decode(r'x+1');
    final box = await _pump(
      tester,
      root: _render(document),
      document: document,
    );

    check(box.caretBlinkEnabled).isTrue;
    check(box.caretVisible).isTrue;
    check(kCaretBlinkPeriod).equals(const Duration(milliseconds: 500));

    await tester.pump(const Duration(milliseconds: 499));
    check(box.caretVisible).isTrue;

    await tester.pump(const Duration(milliseconds: 1));
    check(box.caretVisible).isFalse;

    await tester.pump(const Duration(milliseconds: 500));
    check(box.caretVisible).isTrue;

    await tester.pump(const Duration(milliseconds: 500));
    check(box.caretVisible).isFalse;
  });

  testWidgets('blinking and caret moves cause zero layout passes', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\frac{x+1}{y-2}');
    final box = await _pump(
      tester,
      root: _render(document),
      document: document,
    );
    final initial = box.layoutPasses;
    check(initial).equals(1);
    check(box.debugNeedsLayout).isFalse;

    // Six 250 ms pumps span 1500 ms: three 500 ms blink half-cycles.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    check(box.caretVisible).isFalse;
    check(box.layoutPasses).equals(initial);

    final fraction = document.root.children.single;
    final positions = <MathPosition>[
      MathPosition(offset: 0),
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 0,
      ),
      MathPosition(offset: 2),
    ];
    for (final position in positions) {
      box.applyViewState(
        caretPosition: position,
        selection: box.selection,
        errorNodeIds: box.errorNodeIds,
      );
      check(box.debugNeedsLayout).isFalse;
      check(box.layoutPasses).equals(initial);
      await tester.pump();
      check(box.layoutPasses).equals(initial);
    }
    check(box.caretPosition).equals(positions.last);
    check(box.debugNeedsLayout).isFalse;
    check(box.layoutPasses).equals(initial);
  });

  testWidgets('no caret by default and setters stay paint-only', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'x+1');
    final box = await _pump(
      tester,
      root: _render(document),
      document: document,
      blinkEnabled: false,
    );
    check(box.caretPosition).isNull;
    check(box.caretBlinkEnabled).isFalse;
    check(box.layoutPasses).equals(1);

    box.applyViewState(
      caretPosition: MathPosition(offset: 1),
      selection: box.selection,
      errorNodeIds: box.errorNodeIds,
    );
    check(box.debugNeedsLayout).isFalse;
    check(box.layoutPasses).equals(1);
    await tester.pump();
    check(box.layoutPasses).equals(1);

    box.startCaretBlink();
    check(box.caretBlinkEnabled).isTrue;
    check(box.debugNeedsLayout).isFalse;
    check(box.layoutPasses).equals(1);

    box.stopCaretBlink();
    check(box.caretBlinkEnabled).isFalse;
    check(box.debugNeedsLayout).isFalse;
    check(box.layoutPasses).equals(1);
  });

  testWidgets('the widget can start the blink ticker via updateRenderObject', (
    tester,
  ) async {
    final document = LatexCodec.decode('x');
    final root = _render(document);
    _CountingBox? box;

    Widget build(bool blink) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: _TickerHost(
          builder: (provider) => _CountingEditable(
            root: root,
            document: document,
            style: MathRenderStyle(fontSize: 30),
            tickerProvider: provider,
            caretBlinkEnabled: blink,
            onBoxCreated: (created) => box = created,
          ),
        ),
      ),
    );

    await tester.pumpWidget(build(false));
    check(box!.caretBlinkEnabled).isFalse;
    check(box!.layoutPasses).equals(1);

    await tester.pumpWidget(build(true));
    check(box!.caretBlinkEnabled).isTrue;
    check(box!.debugNeedsLayout).isFalse;
    check(box!.layoutPasses).equals(1);

    await tester.pump(const Duration(milliseconds: 500));
    check(box!.caretVisible).isFalse;
    check(box!.layoutPasses).equals(1);
  });
}
