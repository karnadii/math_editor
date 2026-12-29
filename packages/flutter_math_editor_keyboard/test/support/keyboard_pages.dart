/// Moves between the pages of the keyboard the way a person does.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

/// The key or tab that shows the page [id] now, if there is one.
Finder pageKey(String id) {
  final tab = find.byKey(ValueKey<String>('math-tab-$id'));
  if (tab.evaluate().isNotEmpty) return tab;
  return find.byWidgetPredicate((widget) {
    final key = widget.key;
    return key is ValueKey<String> &&
        key.value.startsWith('math-key-') &&
        key.value.endsWith('.page-$id');
  });
}

/// Shows the page [id] of the shipped layout, or of one with tabs.
///
/// The regular keyboard goes back to math first, and the Greek letters open
/// from the Latin ones. Where [id] shows already there is no key for it, and
/// nothing happens.
Future<void> showPage(
  WidgetTester tester,
  String id, {
  bool settles = true,
}) async {
  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    if (settles) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  final toMath = find.byKey(const ValueKey<String>('math-text-key-math'));
  if (toMath.evaluate().isNotEmpty) await tap(toMath.first);
  if (pageKey(id).evaluate().isEmpty && id == 'greek') {
    await tap(pageKey('abc'));
  }
  if (pageKey(id).evaluate().isNotEmpty) await tap(pageKey(id));
}

/// The shipped pages without the keys that lead from one to another, as a
/// host's own layout may have them. The keyboard shows tabs for these.
final MathKeyboardLayout layoutWithTabs = MathKeyboardLayout(<MathKeyboardTab>[
  for (final tab in MathKeyboardLayout.standard.tabs)
    MathKeyboardTab(
      label: tab.label,
      id: tab.id,
      semanticLabel: tab.semanticLabel,
      shiftable: tab.shiftable,
      returnsAfterInput: tab.returnsAfterInput,
      rows: <List<MathKeyConfig>>[
        for (final row in tab.rows)
          <MathKeyConfig>[
            for (final key in row)
              if (key.action is! MathKeyShowTabAction) key,
          ],
      ],
    ),
]);
