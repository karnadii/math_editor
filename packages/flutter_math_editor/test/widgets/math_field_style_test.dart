import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('resolve fills null fields from the ambient theme', (
    tester,
  ) async {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      textTheme: const TextTheme(titleLarge: TextStyle(fontSize: 30)),
    );
    late MathFieldStyle resolved;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Theme(
          data: theme,
          child: Builder(
            builder: (context) {
              resolved = const MathFieldStyle().resolve(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    check(resolved.fontSize).equals(30);
    check(resolved.color).equals(theme.colorScheme.onSurface);
    check(resolved.cursorColor).equals(theme.colorScheme.primary);
    check(resolved.cursorWidth).equals(2);
    check(resolved.selectionColor).isNotNull;
    check(resolved.placeholderColor).isNotNull;
    check(resolved.placeholderBorderColor).equals(theme.colorScheme.outline);
    check(resolved.contentPadding)
        .equals(const EdgeInsets.symmetric(horizontal: 12, vertical: 14));
  });

  test('copyWith and merge only replace supplied fields', () {
    const base = MathFieldStyle(fontSize: 18, cursorWidth: 3);
    final copied = base.copyWith(fontSize: 24);
    check(copied.fontSize).equals(24);
    check(copied.cursorWidth).equals(3);
    check(base.fontSize).equals(18);

    final merged = base.merge(
      const MathFieldStyle(
        color: Color(0xFF123456),
        errorColor: Color(0xFF654321),
      ),
    );
    check(merged.fontSize).equals(18);
    check(merged.color).equals(const Color(0xFF123456));
    check(merged.errorColor).equals(const Color(0xFF654321));
    check(base.merge(null)).equals(base);
  });
}
