/// `MathView` paints through `RenderMathEditable` with no editing machinery
/// and no `MaterialApp`.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart'
    show RenderMathEditable, RenderMathEditableBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show InputDecorator;
import 'package:math_editor_core/math_editor_core.dart'
    show LatexCodec, MathDecimalSeparator;

/// Hosts [child] under only the ancestors a bare `WidgetsApp`-free tree
/// guarantees: no theme, no `DefaultTextStyle`, no overlay. The [Align]
/// loosens the test surface's tight constraints so the view takes its
/// natural size.
Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(alignment: Alignment.topLeft, child: child),
  ),
);

/// Finds [matching] widgets mounted by `MathView` itself, ignoring harness
/// ancestors such as the binding's focus-traversal group.
Finder _inside(Finder matching) =>
    find.descendant(of: find.byType(MathView), matching: matching);

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

String _label(WidgetTester tester) => tester
    .getSemantics(find.byType(RenderMathEditable))
    .getSemanticsData()
    .label;

void main() {
  testWidgets('renders valid LaTeX with no editing machinery', (tester) async {
    await tester.pumpWidget(_host(const MathView(r'\frac{1}{2}+x')));

    expect(find.byType(RenderMathEditable), findsOneWidget);
    check(_box(tester).size.width > 0).isTrue;
    check(_box(tester).size.height > 0).isTrue;
    check(tester.widgetList(_inside(find.byType(Focus)))).isEmpty;
    check(tester.widgetList(_inside(find.byType(OverlayPortal)))).isEmpty;
    check(tester.widgetList(_inside(find.byType(EditableText)))).isEmpty;
    check(tester.widgetList(_inside(find.byType(InputDecorator)))).isEmpty;
    check(tester.takeException()).isNull;
  });

  testWidgets('works in bare Directionality and MediaQuery', (tester) async {
    await tester.pumpWidget(_host(const MathView(r'x^2')));

    expect(find.byType(RenderMathEditable), findsOneWidget);
    check(tester.takeException()).isNull;
  });

  testWidgets('document constructor paints the given document', (tester) async {
    final document = LatexCodec.decode(r'x^2+1');
    await tester.pumpWidget(_host(MathView.document(document)));

    expect(find.byType(RenderMathEditable), findsOneWidget);
    check(identical(_box(tester).document, document)).isTrue;
  });

  testWidgets('updates when latex changes', (tester) async {
    await tester.pumpWidget(_host(const MathView('x')));
    final firstRoot = _box(tester).root;
    final firstWidth = _box(tester).size.width;

    await tester.pumpWidget(_host(const MathView(r'\frac{1}{2}+x^2')));

    check(identical(_box(tester).root, firstRoot)).isFalse;
    check(_box(tester).size.width == firstWidth).isFalse;
  });

  testWidgets('updates when document changes', (tester) async {
    final first = LatexCodec.decode('x');
    final second = LatexCodec.decode(r'\frac{1}{2}+x^2');
    await tester.pumpWidget(_host(MathView.document(first)));
    final firstRoot = _box(tester).root;

    await tester.pumpWidget(_host(MathView.document(second)));

    check(identical(_box(tester).document, second)).isTrue;
    check(identical(_box(tester).root, firstRoot)).isFalse;
  });

  testWidgets('invalid LaTeX does not throw', (tester) async {
    await tester.pumpWidget(_host(const MathView(r'\frac{1}')));

    check(tester.takeException()).isNull;
    expect(find.byType(RenderMathEditable), findsOneWidget);
    check(_box(tester).size.width > 0).isTrue;
  });

  testWidgets('empty LaTeX renders nothing', (tester) async {
    await tester.pumpWidget(_host(const MathView('')));

    check(tester.takeException()).isNull;
    expect(find.byType(RenderMathEditable), findsNothing);
  });

  testWidgets('default semantics label is the spoken expression', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(const MathView(r'\frac{1}{2}+x')));

    check(_label(tester)).equals('1 over 2 plus x');
    handle.dispose();
  });

  testWidgets('semanticLabel overrides the spoken label', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(const MathView(r'\frac{1}{2}+x', semanticLabel: 'half plus x')),
    );

    check(_label(tester)).equals('half plus x');
    handle.dispose();
  });

  testWidgets('decimalSeparator comma is spoken as a comma', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const MathView('3.14', decimalSeparator: MathDecimalSeparator.comma),
      ),
    );

    check(_label(tester)).equals('3 comma 1 4');
    handle.dispose();
  });

  testWidgets('displayMode true typesets taller than inline', (tester) async {
    await tester.pumpWidget(_host(const MathView(r'\frac{1}{2}')));
    final inlineHeight = _box(tester).size.height;

    await tester.pumpWidget(
      _host(const MathView(r'\frac{1}{2}', displayMode: true)),
    );

    check(_box(tester).size.height).isGreaterThan(inlineHeight);
  });

  testWidgets('explicit style is used as-is', (tester) async {
    const style = MathRenderStyle(fontSize: 30);
    await tester.pumpWidget(_host(const MathView('x', style: style)));

    check(_box(tester).style).equals(style);
  });

  testWidgets('softWrap with maxWidth paints without a scroll view', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SizedBox(
          width: 200,
          child: MathView('a+a+a+a+a+a+a+a+a+a', softWrap: true, maxWidth: 60),
        ),
      ),
    );

    check(tester.takeException()).isNull;
    expect(find.byType(RenderMathEditable), findsOneWidget);
    check(_box(tester).size.height > 0).isTrue;
  });
}
