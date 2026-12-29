@Tags(['golden'])
library;

import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Dark-theme golden for the command popover.
void main() {
  const popoverKey = ValueKey<String>('themed_popover');

  testWidgets('dark theme popover', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: popoverKey,
              child: ColoredBox(
                color: ThemeData.dark().colorScheme.surface,
                child: SizedBox(
                  width: 280,
                  height: 200,
                  child: CommandPopover(
                    query: 'si',
                    suggestions: const <String>['sin', 'sinh', 'arcsin'],
                    selectedIndex: 1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await expectLater(
      find.byKey(popoverKey),
      matchesGoldenFile('goldens/popover_dark.png'),
    );
  });
}
