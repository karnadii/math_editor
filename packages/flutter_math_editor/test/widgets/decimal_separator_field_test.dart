/// The field's decimal separator, from locale or an explicit override.
///
/// Display and speech follow the separator; the AST, `controller.latex` and
/// the export tree stay canonical. Selection still maps every caret to its
/// source atom with either glyph.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';

/// Every glyph text painted by [box], in tree order.
List<String> _glyphs(BoxNode box) {
  final glyphs = <String>[];
  void visit(BoxNode node) {
    switch (node) {
      case GlyphNode(:final text):
        glyphs.add(text);
      case HBoxNode(:final children):
      case SpanNode(:final children):
        for (final child in children) {
          visit(child);
        }
      case VListNode(:final positions):
        for (final position in positions) {
          visit(position.box);
        }
      case EncloseNode(:final child):
        visit(child);
      case KernNode():
      case RuleNode():
      case SvgPathNode():
      case ImageNode():
      case TextRunNode():
        break;
      case _:
        break;
    }
  }

  visit(box);
  return glyphs;
}

/// Pumps a field and returns its state after the first layout.
Future<MathFieldState> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  MathDecimalSeparator? separator,
  Locale? locale,
}) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Localizations.override(
          context: context,
          locale: locale,
          child: Scaffold(
            body: MathField(
              controller: controller,
              focusNode: focus,
              decimalSeparator: separator,
              keyboardType: MathKeyboardType.system,
            ),
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return tester.state<MathFieldState>(find.byType(MathField));
}

String _semanticsValue(WidgetTester tester) => tester
    .getSemantics(find.byKey(const ValueKey<String>('math-field-semantics')))
    .getSemanticsData()
    .value;

void main() {
  testWidgets('an explicit comma displays a comma and keeps the LaTeX', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: '3.14');
    addTearDown(controller.dispose);
    final state = await _pumpField(
      tester,
      controller,
      separator: MathDecimalSeparator.comma,
    );

    final glyphs = _glyphs(state.renderBox!.root);
    check(glyphs).deepEquals(<String>['3', ',', '1', '4']);
    check(controller.latex).equals('3.14');
    check(_semanticsValue(tester)).equals('3 comma 1 4');
    handle.dispose();
  });

  testWidgets('the export tree stays canonical with a comma display', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '3.14');
    addTearDown(controller.dispose);
    await _pumpField(tester, controller, separator: MathDecimalSeparator.comma);

    final result = MathExportConverter(
      options: const MathExportOptions(
        entryPoint: MathExportEntryPoint.expression,
      ),
    ).convertDocument(controller.document);
    check(result.errors).isEmpty;
    final number = result.node! as NumberExpression;
    check(number.value).equals(3.14);
    check(number.source).equals('3.14');
  });

  testWidgets('the locale default is the comma in a comma locale', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: '3.14');
    addTearDown(controller.dispose);
    final state = await _pumpField(
      tester,
      controller,
      locale: const Locale('de'),
    );

    check(_glyphs(state.renderBox!.root))
        .deepEquals(<String>['3', ',', '1', '4']);
    check(_semanticsValue(tester)).equals('3 comma 1 4');
    handle.dispose();
  });

  testWidgets('an explicit dot wins over a comma locale', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: '3.14');
    addTearDown(controller.dispose);
    final state = await _pumpField(
      tester,
      controller,
      separator: MathDecimalSeparator.dot,
      locale: const Locale('de'),
    );

    check(_glyphs(state.renderBox!.root))
        .deepEquals(<String>['3', '.', '1', '4']);
    check(_semanticsValue(tester)).equals('3 point 1 4');
    handle.dispose();
  });

  testWidgets('a dot locale keeps the dot by default', (tester) async {
    final controller = MathEditingController(initialLatex: '3.14');
    addTearDown(controller.dispose);
    final state = await _pumpField(
      tester,
      controller,
      locale: const Locale('en', 'US'),
    );

    check(_glyphs(state.renderBox!.root))
        .deepEquals(<String>['3', '.', '1', '4']);
  });

  testWidgets('selection caret rects stay ordered across the comma', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '3.14');
    addTearDown(controller.dispose);
    final state = await _pumpField(
      tester,
      controller,
      separator: MathDecimalSeparator.comma,
    );

    final before = state.renderBox!.hitMap.caretRect(MathPosition(offset: 1));
    final after = state.renderBox!.hitMap.caretRect(MathPosition(offset: 2));
    check(before.left.isFinite && after.left.isFinite).isTrue;
    check(after.left > before.left).isTrue;

    controller.selection = MathSelection.collapsed(MathPosition(offset: 2));
    await tester.pump();
    check(controller.selection.extent.offset).equals(2);
    check(controller.latex).equals('3.14');
  });

  testWidgets('changing the separator at runtime re-lowers and re-speaks', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: '3.14');
    addTearDown(controller.dispose);
    var state = await _pumpField(
      tester,
      controller,
      separator: MathDecimalSeparator.dot,
    );
    check(_glyphs(state.renderBox!.root))
        .deepEquals(<String>['3', '.', '1', '4']);
    check(_semanticsValue(tester)).equals('3 point 1 4');

    state = await _pumpField(
      tester,
      controller,
      separator: MathDecimalSeparator.comma,
    );
    check(_glyphs(state.renderBox!.root))
        .deepEquals(<String>['3', ',', '1', '4']);
    check(_semanticsValue(tester)).equals('3 comma 1 4');
    check(controller.latex).equals('3.14');
    handle.dispose();
  });
}
