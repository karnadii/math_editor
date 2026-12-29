/// `MathFieldThemeData` configures a default `MathFieldStyle` once.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _close(double actual, double expected) =>
    check(actual).isCloseTo(expected, 1e-9);

MathFieldThemeData _read(BuildContext context) =>
    MathFieldThemeData.of(context);

/// Pumps [theme] and resolves [style] in its context.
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

void main() {
  group('defaults', () {
    test('an unregistered extension is all-default', () {
      const data = MathFieldThemeData();
      check(data.fontSize).isNull;
      check(data.color).isNull;
      check(data.cursorColor).isNull;
      check(data.cursorWidth).isNull;
      check(data.selectionColor).isNull;
      check(data.placeholderColor).isNull;
      check(data.placeholderBorderColor).isNull;
      check(data.errorColor).isNull;
      check(data.contentPadding).isNull;
    });
  });

  group('copyWith', () {
    test('overrides only the named fields', () {
      const base = MathFieldThemeData();
      const color = Color(0xFF112233);
      final copy = base.copyWith(color: color, fontSize: 30);
      check(copy.color).equals(color);
      check(copy.fontSize).equals(30);
      check(copy.cursorColor).isNull;
      // The original is untouched.
      check(base.color).isNull;
      check(base.fontSize).isNull;
    });

    test('it can replace every field', () {
      const a = MathFieldThemeData();
      final b = a.copyWith(
        fontSize: 18,
        color: const Color(0xFF010101),
        cursorColor: const Color(0xFF020202),
        cursorWidth: 3,
        selectionColor: const Color(0xFF030303),
        placeholderColor: const Color(0xFF040404),
        placeholderBorderColor: const Color(0xFF050505),
        errorColor: const Color(0xFF060606),
        contentPadding: const EdgeInsets.all(7),
      );
      check(b.fontSize).equals(18);
      check(b.color).equals(const Color(0xFF010101));
      check(b.cursorColor).equals(const Color(0xFF020202));
      check(b.cursorWidth).equals(3);
      check(b.selectionColor).equals(const Color(0xFF030303));
      check(b.placeholderColor).equals(const Color(0xFF040404));
      check(b.placeholderBorderColor).equals(const Color(0xFF050505));
      check(b.errorColor).equals(const Color(0xFF060606));
      check(b.contentPadding).equals(const EdgeInsets.all(7));
    });
  });

  group('lerp', () {
    final a = const MathFieldThemeData(
      fontSize: 10,
      color: Color(0xFF000000),
      cursorWidth: 2,
      contentPadding: EdgeInsets.all(4),
    );
    final b = const MathFieldThemeData(
      fontSize: 20,
      color: Color(0xFFFFFFFF),
      cursorWidth: 6,
      contentPadding: EdgeInsets.all(8),
    );

    test('endpoints are exact', () {
      check(a.lerp(b, 0)).equals(a);
      check(a.lerp(b, 1)).equals(b);
      check(a.lerp(null, 0.5)).equals(a);
    });

    test('the midpoint interpolates numbers, colours and padding', () {
      final mid = a.lerp(b, 0.5);
      _close(mid.fontSize!, 15);
      check(mid.color).equals(Color.lerp(a.color, b.color, 0.5));
      _close(mid.cursorWidth!, 4);
      check(mid.contentPadding).equals(
        EdgeInsetsGeometry.lerp(a.contentPadding, b.contentPadding, 0.5),
      );
    });

    test(
      'a null endpoint interpolates from zero and stays null if both null',
      () {
        final fromNull = const MathFieldThemeData().lerp(a, 0.5);
        _close(fromNull.fontSize!, 5);
        check(fromNull.selectionColor).isNull;
      },
    );
  });

  group('equality', () {
    test('equal values are equal and hash equally', () {
      const a = MathFieldThemeData();
      const b = MathFieldThemeData();
      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
    });

    test('a differing field breaks equality', () {
      const a = MathFieldThemeData();
      check(a == a.copyWith(color: const Color(0xFF123456))).isFalse;
      check(a == a.copyWith(contentPadding: EdgeInsets.zero)).isFalse;
      check(a == a.copyWith(fontSize: 1)).isFalse;
    });
  });

  group('of(context)', () {
    testWidgets('falls back to defaults when no extension is registered', (
      tester,
    ) async {
      MathFieldThemeData? read;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(),
          home: Builder(
            builder: (context) {
              read = _read(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      check(read).equals(const MathFieldThemeData());
    });

    testWidgets('returns the registered extension', (tester) async {
      const registered = MathFieldThemeData(
        color: Color(0xFFAABBCC),
        fontSize: 26,
      );
      MathFieldThemeData? read;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: const <ThemeExtension<dynamic>>[registered],
          ),
          home: Builder(
            builder: (context) {
              read = _read(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      check(read).equals(registered);
    });
  });

  group('resolve precedence', () {
    testWidgets(
      'light theme: extension beats ambient, widget beats extension',
      (tester) async {
        const extensionColor = Color(0xFF102030);
        final theme = ThemeData(
          extensions: const <ThemeExtension<dynamic>>[
            MathFieldThemeData(
              fontSize: 30,
              color: extensionColor,
              contentPadding: EdgeInsets.all(6),
            ),
          ],
        );
        final resolved = await _resolveIn(
          tester,
          theme: theme,
          style: const MathFieldStyle(cursorColor: Color(0xFFABCDEF)),
        );

        check(resolved.fontSize).equals(30);
        check(resolved.color).equals(extensionColor);
        check(resolved.contentPadding).equals(const EdgeInsets.all(6));
        // The widget style wins over the extension for the one field it sets.
        check(resolved.cursorColor).equals(const Color(0xFFABCDEF));
        // Unset fields still come from the ambient theme.
        check(resolved.cursorWidth).equals(2);
        check(resolved.placeholderBorderColor)
            .equals(theme.colorScheme.outline);
        check(resolved.errorColor).equals(theme.colorScheme.error);
      },
    );

    testWidgets('dark theme: ambient colours survive a partial extension', (
      tester,
    ) async {
      const extensionColor = Color(0xFF00FF00);
      final theme = ThemeData(
        brightness: Brightness.dark,
        extensions: const <ThemeExtension<dynamic>>[
          MathFieldThemeData(cursorWidth: 5),
        ],
      );
      final resolved = await _resolveIn(tester, theme: theme);

      // Only the extension field changes; every colour stays scheme-derived.
      check(resolved.cursorWidth).equals(5);
      check(resolved.color).equals(theme.colorScheme.onSurface);
      check(resolved.cursorColor).equals(theme.colorScheme.primary);
      check(resolved.selectionColor)
          .equals(theme.colorScheme.primary.withValues(alpha: 0.25));
      check(resolved.errorColor).equals(theme.colorScheme.error);
      check(resolved.color == extensionColor).isFalse;
    });

    testWidgets('extension metrics and padding scale with the text scaler', (
      tester,
    ) async {
      final theme = ThemeData(
        extensions: const <ThemeExtension<dynamic>>[
          MathFieldThemeData(
            fontSize: 20,
            cursorWidth: 3,
            contentPadding: EdgeInsets.all(4),
          ),
        ],
      );
      final resolved = await _resolveIn(
        tester,
        theme: theme,
        textScaler: TextScaler.linear(2),
      );

      check(resolved.fontSize).equals(40);
      check(resolved.cursorWidth).equals(6);
      check(resolved.contentPadding).equals(const EdgeInsets.all(8));
    });
  });

  testWidgets('100 rows inherit the extension without per-field styles', (
    tester,
  ) async {
    const extensionColor = Color(0xFF13579B);
    const extensionCursor = Color(0xFF2468AC);
    final theme = ThemeData(
      extensions: const <ThemeExtension<dynamic>>[
        MathFieldThemeData(
          fontSize: 25,
          color: extensionColor,
          cursorColor: extensionCursor,
          contentPadding: EdgeInsets.all(5),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: SingleChildScrollView(
          child: Column(
            children: <Widget>[
              for (var i = 0; i < 100; i++) MathField(key: ValueKey<int>(i)),
            ],
          ),
        ),
      ),
    );

    final renderBoxes = find.byType(RenderMathEditable);
    check(renderBoxes.evaluate().length).equals(100);
    for (final element in renderBoxes.evaluate()) {
      final style = (element.widget as RenderMathEditable).style;
      check(style.fontSize).equals(25);
      check(style.color).equals(extensionColor);
      check(style.cursorColor).equals(extensionCursor);
    }
  });
}
