/// The searchable template picker.
///
/// It is a pure widget over a `MathEditingController`: groups in catalog order,
/// a live search over label/group/keywords, a recents section, construct-policy
/// filtering, and one semantics node per tile.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

const _searchKey = ValueKey<String>('math-template-search');
const _recentsKey = ValueKey<String>('math-template-recents');
const _emptyKey = ValueKey<String>('math-template-empty');
const _groupFilterKey = ValueKey<String>('math-template-group-filter');
const _closeKey = ValueKey<String>('math-template-close');

Finder _tile(String id) =>
    find.byKey(ValueKey<String>('math-template-tile-$id'));

Finder _recent(String id) =>
    find.byKey(ValueKey<String>('math-template-recent-$id'));

Finder _group(String name) =>
    find.byKey(ValueKey<String>('math-template-group-$name'));

/// Whether [a] comes before [b] in reading order (row, then column).
bool _isBefore(Offset a, Offset b) =>
    a.dy < b.dy || (a.dy == b.dy && a.dx < b.dx);

void main() {
  Future<MathEditingController> pumpPicker(
    WidgetTester tester, {
    MathConstructPolicy policy = MathConstructPolicy.all,
    List<String> recents = const <String>[],
    String? initialGroup,
    ValueChanged<MathTemplate>? onSelected,
    VoidCallback? onClose,
    bool autofocusSearch = false,
  }) async {
    final controller = MathEditingController()..constructPolicy = policy;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 560,
              child: MathTemplatePicker(
                controller: controller,
                recentTemplateIds: recents,
                initialGroup: initialGroup,
                onTemplateSelected: onSelected,
                onClose: onClose,
                autofocusSearch: autofocusSearch,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  testWidgets('renders every group in catalog order with its tiles', (
    tester,
  ) async {
    await pumpPicker(tester);
    for (final group in MathTemplateCatalog.standard.groups) {
      expect(_group(group), findsOneWidget, reason: 'group header $group');
    }
    expect(_tile('fraction'), findsOneWidget);
    expect(_tile('sqrt'), findsOneWidget);
    expect(_tile('pmatrix'), findsOneWidget);
    expect(find.byKey(_recentsKey), findsNothing);
  });

  testWidgets('search filters by label, group and keyword', (tester) async {
    await pumpPicker(tester);
    await tester.enterText(find.byKey(_searchKey), 'root');
    await tester.pump();

    expect(_tile('sqrt'), findsOneWidget);
    expect(_tile('fraction'), findsNothing);
    expect(_group('Fractions'), findsNothing);
    expect(_group('Roots'), findsOneWidget);

    await tester.enterText(find.byKey(_searchKey), 'zzzz-nothing');
    await tester.pump();
    expect(find.byKey(_emptyKey), findsOneWidget);
    expect(_tile('sqrt'), findsNothing);
  });

  testWidgets('recents show in order when idle and hide while searching', (
    tester,
  ) async {
    await pumpPicker(tester, recents: const <String>['sqrt', 'fraction']);
    expect(find.byKey(_recentsKey), findsOneWidget);
    check(
      _isBefore(
        tester.getTopLeft(_recent('sqrt')),
        tester.getTopLeft(_recent('fraction')),
      ),
      because: 'most recent first',
    ).isTrue;

    await tester.enterText(find.byKey(_searchKey), 'frac');
    await tester.pump();
    expect(find.byKey(_recentsKey), findsNothing);
  });

  testWidgets('tapping a tile inserts it and reports the selection', (
    tester,
  ) async {
    final selected = <String>[];
    final controller = await pumpPicker(
      tester,
      onSelected: (template) => selected.add(template.id),
    );

    await tester.ensureVisible(_tile('fraction'));
    await tester.tap(_tile('fraction'));
    await tester.pump();

    check(selected).deepEquals(<String>['fraction']);
    check(controller.latex).equals(r'\frac{}{}');
  });

  testWidgets('construct policy filters the visible templates', (tester) async {
    await pumpPicker(tester, policy: MathConstructPolicy.calculator);
    expect(_tile('fraction'), findsOneWidget);
    expect(_tile('cases'), findsOneWidget);
    expect(_tile('pmatrix'), findsNothing);
    expect(_tile('text'), findsNothing);
  });

  testWidgets('initialGroup filters to one group until cleared', (
    tester,
  ) async {
    await pumpPicker(tester, initialGroup: 'Roots');
    expect(find.byKey(_groupFilterKey), findsOneWidget);
    expect(_group('Roots'), findsOneWidget);
    expect(_group('Fractions'), findsNothing);
    expect(_tile('sqrt'), findsOneWidget);

    await tester.tap(find.byKey(_groupFilterKey));
    await tester.pump();
    expect(_group('Fractions'), findsOneWidget);
  });

  testWidgets('close button calls onClose and is omitted without one', (
    tester,
  ) async {
    var closed = 0;
    await pumpPicker(tester, onClose: () => closed++);
    await tester.tap(find.byKey(_closeKey));
    check(closed).equals(1);

    await pumpPicker(tester);
    expect(find.byKey(_closeKey), findsNothing);
  });

  testWidgets('semantics: one labelled button per tile, headers, text field', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await pumpPicker(tester);
      expect(find.bySemanticsLabel('Template picker'), findsOneWidget);
      expect(find.bySemanticsLabel('Insert Fraction'), findsOneWidget);
      expect(find.bySemanticsLabel('Insert Square root'), findsOneWidget);

      final header = tester.getSemantics(_group('Roots'));
      check(
        header.flagsCollection.isHeader,
        because: 'group headers announce as headers',
      ).isTrue;

      final search = tester.getSemantics(find.byType(EditableText));
      check(
        search.flagsCollection.isTextField,
        because: 'search is a real text field',
      ).isTrue;
    } finally {
      handle.dispose();
    }
  });

  testWidgets('autofocus search takes focus when asked', (tester) async {
    await pumpPicker(tester, autofocusSearch: true);
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    check(editable.focusNode.hasFocus).isTrue;
  });
}
