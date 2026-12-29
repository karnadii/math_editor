import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Pumps [theme] (optionally under [textScaler]) and resolves a style in that
/// context, returning the fully populated result.
Future<MathFieldStyle> _resolveIn(
  WidgetTester tester, {
  required ThemeData theme,
  TextScaler? textScaler,
  MathFieldStyle style = const MathFieldStyle(),
}) async {
  late MathFieldStyle resolved;
  Widget child = Builder(
    builder: (context) {
      resolved = style.resolve(context);
      return const SizedBox.shrink();
    },
  );
  child = Theme(
    data: theme,
    child: Directionality(textDirection: TextDirection.ltr, child: child),
  );
  if (textScaler != null) {
    child = MediaQuery(
      data: MediaQueryData(textScaler: textScaler),
      child: child,
    );
  }
  await tester.pumpWidget(child);
  return resolved;
}

/// Asserts every default that [resolve] derives from [theme].
void _checkThemeDefaults(
  MathFieldStyle resolved,
  ThemeData theme, {
  double fontSize = 22,
}) {
  final colors = theme.colorScheme;
  check(resolved.fontSize).equals(fontSize);
  check(resolved.color).equals(colors.onSurface);
  check(resolved.cursorColor).equals(colors.primary);
  check(resolved.cursorWidth).equals(2);
  check(resolved.selectionColor).equals(colors.primary.withValues(alpha: 0.25));
  check(resolved.placeholderColor)
      .equals(colors.onSurface.withValues(alpha: 0.08));
  check(resolved.placeholderBorderColor).equals(colors.outline);
  check(resolved.errorColor).equals(colors.error);
  check(resolved.contentPadding)
      .equals(const EdgeInsets.symmetric(horizontal: 12, vertical: 14));
}

void main() {
  testWidgets('light theme defaults come from the theme', (tester) async {
    final theme = ThemeData.light();
    // material_ui ships text styles without geometry, so the documented
    // titleLarge fallback of 22 logical pixels is what resolves here.
    check(theme.textTheme.titleLarge).isNotNull;

    _checkThemeDefaults(await _resolveIn(tester, theme: theme), theme);
  });

  testWidgets('dark theme defaults come from the theme', (tester) async {
    final theme = ThemeData.dark();
    check(theme.textTheme.titleLarge).isNotNull;

    _checkThemeDefaults(await _resolveIn(tester, theme: theme), theme);
  });

  testWidgets('titleLarge geometry drives the font size', (tester) async {
    final theme = ThemeData(
      textTheme: const TextTheme(titleLarge: TextStyle(fontSize: 28)),
    );

    _checkThemeDefaults(
      await _resolveIn(tester, theme: theme),
      theme,
      fontSize: 28,
    );
  });

  testWidgets('200% text scale doubles the resolved font size', (tester) async {
    final theme = ThemeData.light();
    final resolved = await _resolveIn(
      tester,
      theme: theme,
      textScaler: TextScaler.linear(2),
    );

    check(resolved.fontSize).equals(44);
    // Chrome metrics scale with the same text scaler.
    check(resolved.cursorWidth).equals(4);
    check(resolved.contentPadding)
        .equals(const EdgeInsets.symmetric(horizontal: 24, vertical: 28));
    // Colours stay theme-derived and are not scaled.
    check(resolved.color).equals(theme.colorScheme.onSurface);
  });

  testWidgets('an explicit font size is scaled too', (tester) async {
    final resolved = await _resolveIn(
      tester,
      theme: ThemeData.light(),
      textScaler: TextScaler.linear(2),
      style: const MathFieldStyle(fontSize: 16),
    );

    check(resolved.fontSize).equals(32);
  });

  testWidgets('theme content padding is used when style padding is omitted', (
    tester,
  ) async {
    const padding = EdgeInsets.fromLTRB(4, 6, 8, 10);
    final theme = ThemeData(
      inputDecorationTheme: const InputDecorationThemeData(
        contentPadding: padding,
      ),
    );

    final resolved = await _resolveIn(tester, theme: theme);

    check(resolved.contentPadding).equals(padding);
  });

  testWidgets('theme content padding scales with the ambient text scaler', (
    tester,
  ) async {
    const padding = EdgeInsets.fromLTRB(4, 6, 8, 10);
    final theme = ThemeData(
      inputDecorationTheme: const InputDecorationThemeData(
        contentPadding: padding,
      ),
    );

    final resolved = await _resolveIn(
      tester,
      theme: theme,
      textScaler: TextScaler.linear(2),
    );

    check(resolved.contentPadding)
        .equals(const EdgeInsets.fromLTRB(8, 12, 16, 20));
  });

  testWidgets('explicit style padding overrides theme content padding', (
    tester,
  ) async {
    const themePadding = EdgeInsets.symmetric(horizontal: 20, vertical: 30);
    const stylePadding = EdgeInsets.symmetric(horizontal: 6, vertical: 8);
    final theme = ThemeData(
      inputDecorationTheme: const InputDecorationThemeData(
        contentPadding: themePadding,
      ),
    );

    final resolved = await _resolveIn(
      tester,
      theme: theme,
      style: const MathFieldStyle(contentPadding: stylePadding),
    );

    check(resolved.contentPadding).equals(stylePadding);
  });

  testWidgets('200% text scale scales the default padding and caret', (
    tester,
  ) async {
    final resolved = await _resolveIn(
      tester,
      theme: ThemeData.light(),
      textScaler: TextScaler.linear(2),
    );

    check(resolved.cursorWidth).equals(4);
    check(resolved.contentPadding)
        .equals(const EdgeInsets.symmetric(horizontal: 24, vertical: 28));
  });

  testWidgets('200% text scale scales explicit rectangle padding', (
    tester,
  ) async {
    final resolved = await _resolveIn(
      tester,
      theme: ThemeData.light(),
      textScaler: TextScaler.linear(2),
      style: const MathFieldStyle(
        contentPadding: EdgeInsets.fromLTRB(4, 6, 8, 10),
        cursorWidth: 3,
      ),
    );

    check(resolved.cursorWidth).equals(6);
    check(resolved.contentPadding)
        .equals(const EdgeInsets.fromLTRB(8, 12, 16, 20));
  });

  testWidgets('200% text scale scales directional padding', (tester) async {
    final resolved = await _resolveIn(
      tester,
      theme: ThemeData.light(),
      textScaler: TextScaler.linear(2),
      style: const MathFieldStyle(
        contentPadding: EdgeInsetsDirectional.fromSTEB(4, 6, 8, 10),
      ),
    );

    check(resolved.contentPadding)
        .equals(const EdgeInsetsDirectional.fromSTEB(8, 12, 16, 20));
  });
}
