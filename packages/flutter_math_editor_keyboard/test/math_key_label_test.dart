/// The internal `MathKeyLabel` rendering rule.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_label.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart'
    show MathKeyboardMetrics;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_math_editor_keyboard/src/math_keycap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons, MaterialApp, Scaffold;

MathKeyConfig _config({
  String latex = '',
  String? labelText,
  IconData? icon,
  String? caption,
}) => MathKeyConfig(
  face: icon != null
      ? IconFace(icon)
      : labelText != null
      ? TextFace(labelText)
      : LatexFace(latex),
  action: MathKeyControllerAction((_) {}),
  caption: caption,
  semanticLabel: icon != null ? 'Icon key' : null,
);

Future<void> _pump(
  WidgetTester tester,
  MathKeyConfig config, {
  double width = 80,
  double scaleFactor = 1.0,
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Center(
            child: SizedBox(
              width: width,
              height: 80,
              child: MathKeyLabel(
                config: config,
                color: const Color(0xFF112233),
                scaleFactor: scaleFactor,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('MathKeyLabel rendering precedence', () {
    testWidgets('each face renders its own content', (tester) async {
      await _pump(tester, _config(icon: Icons.arrow_upward));
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
      expect(find.text('sin'), findsNothing);
      expect(find.byType(MathKeycap), findsNothing);

      await _pump(tester, _config(labelText: 'sin'));
      expect(find.text('sin'), findsOneWidget);
      expect(find.byType(MathKeycap), findsNothing);

      await _pump(tester, _config(latex: r'\sin'));
      expect(find.byType(MathKeycap), findsOneWidget);
    });

    testWidgets('glyph-required Greek keys render via explicit LaTeX faces', (
      tester,
    ) async {
      final greek = redesignedStandardLayout.tabs.last;
      const katexGreek = <String>{
        'epsilon',
        'varepsilon',
        'phi',
        'varphi',
        'upsilon',
      };
      for (final key in greek.rows.expand((row) => row)) {
        if (katexGreek.contains(key.id)) {
          await _pump(tester, key);
          expect(
            find.byType(MathKeycap),
            findsOneWidget,
            reason: 'key ${key.id} must render via MathKeycap',
          );
        }
      }
    });

    testWidgets('plain glyph, function name and short word use their sizes', (
      tester,
    ) async {
      await _pump(tester, _config(labelText: '7'));
      check(tester.widget<Text>(find.text('7')).style!.fontSize)
          .equals(MathKeyboardMetrics.textGlyphSize);

      await _pump(tester, _config(labelText: 'arcsin'));
      check(tester.widget<Text>(find.text('arcsin')).style!.fontSize)
          .equals(MathKeyboardMetrics.functionNameSize);

      await _pump(tester, _config(labelText: '-row'));
      check(tester.widget<Text>(find.text('-row')).style!.fontSize)
          .equals(MathKeyboardMetrics.shortWordSize);
      check(tester.widget<Text>(find.text('-row')).style!.fontWeight)
          .equals(FontWeight.w500);
    });

    testWidgets('text and icon sizes use scaleFactor only, never text scale', (
      tester,
    ) async {
      await _pump(
        tester,
        _config(labelText: 'sin'),
        scaleFactor: 1.2,
        textScale: 2.0,
      );
      check(tester.widget<Text>(find.text('sin')).style!.fontSize)
          .equals(MathKeyboardMetrics.functionNameSize * 1.2);

      await _pump(
        tester,
        _config(icon: Icons.arrow_upward),
        scaleFactor: 1.2,
        textScale: 2.0,
      );
      check(tester.widget<Icon>(find.byIcon(Icons.arrow_upward)).size)
          .equals(MathKeyboardMetrics.iconSize * 1.2);
    });

    testWidgets('caption is hidden below 48 dp and shown at 48 dp', (
      tester,
    ) async {
      final config = _config(labelText: 'α', caption: 'alpha');
      await _pump(tester, config, width: 47.9);
      expect(find.text('alpha'), findsNothing);
      check(tester.widget<Text>(find.text('α')).style!.fontSize)
          .equals(MathKeyboardMetrics.textGlyphSize);

      await _pump(tester, config, width: 48);
      expect(find.text('alpha'), findsOneWidget);
      // With a caption the glyph drops from 22 to 20.
      check(tester.widget<Text>(find.text('α')).style!.fontSize)
          .equals(MathKeyboardMetrics.captionGlyphSize);
      check(tester.widget<Text>(find.text('alpha')).style!.fontSize)
          .equals(MathKeyboardMetrics.captionSize);
    });

    testWidgets('caption is excluded from semantics', (tester) async {
      await _pump(tester, _config(labelText: 'α', caption: 'alpha'));
      expect(
        find.ancestor(
          of: find.text('alpha'),
          matching: find.byWidgetPredicate(
            (widget) => widget is ExcludeSemantics && widget.excluding,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('shifted config label is shown while uppercase', (
      tester,
    ) async {
      final lower = _config(labelText: 'a');
      final upper = _config(labelText: 'A');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MathKeyLabel(
                config: lower,
                shifted: upper,
                isUpperCase: true,
                color: const Color(0xFF112233),
                scaleFactor: 1,
              ),
            ),
          ),
        ),
      );
      expect(find.text('A'), findsOneWidget);
      expect(find.text('a'), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MathKeyLabel(
                config: lower,
                shifted: upper,
                isUpperCase: false,
                color: const Color(0xFF112233),
                scaleFactor: 1,
              ),
            ),
          ),
        ),
      );
      expect(find.text('a'), findsOneWidget);
    });

    testWidgets('active icon replaces the icon while uppercase', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MathKeyLabel(
                config: MathKeyConfig.shift(),
                isUpperCase: true,
                color: const Color(0xFF112233),
                scaleFactor: 1,
              ),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.keyboard_capslock), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward), findsNothing);
    });
  });
}
