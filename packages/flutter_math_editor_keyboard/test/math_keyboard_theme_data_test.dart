/// The public `MathKeyboardThemeData` ThemeExtension.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart'
    show BuildContext, Builder, Color, Key, SizedBox;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialApp, ThemeData, ThemeExtension;

void _close(double actual, double expected) =>
    check(actual).isCloseTo(expected, 1e-9);

MathKeyboardThemeData _read(BuildContext context) =>
    MathKeyboardThemeData.of(context);

void main() {
  group('defaults', () {
    test('an unregistered extension is all-default', () {
      const data = MathKeyboardThemeData();
      check(data.neutralFill).isNull;
      check(data.neutralGlyph).isNull;
      check(data.functionFill).isNull;
      check(data.functionGlyph).isNull;
      check(data.primaryFill).isNull;
      check(data.primaryGlyph).isNull;
      _close(data.maxWidth, 720);
      check(data.captions).equals(MathKeyboardCaptionsMode.auto);
    });
  });

  group('copyWith', () {
    test('overrides only the named fields', () {
      const base = MathKeyboardThemeData();
      const fill = Color(0xFF112233);
      final copy = base.copyWith(
        neutralFill: fill,
        captions: MathKeyboardCaptionsMode.always,
      );
      check(copy.neutralFill).equals(fill);
      check(copy.captions).equals(MathKeyboardCaptionsMode.always);
      check(copy.functionFill).isNull;
      _close(copy.maxWidth, 720);
      // The original is untouched.
      check(base.neutralFill).isNull;
      check(base.captions).equals(MathKeyboardCaptionsMode.auto);
    });

    test('it can replace every field', () {
      const a = MathKeyboardThemeData();
      final b = a.copyWith(
        neutralFill: const Color(0xFF010101),
        neutralGlyph: const Color(0xFF020202),
        functionFill: const Color(0xFF030303),
        functionGlyph: const Color(0xFF040404),
        primaryFill: const Color(0xFF050505),
        primaryGlyph: const Color(0xFF060606),
        maxWidth: 400,
        captions: MathKeyboardCaptionsMode.never,
      );
      check(b.neutralFill).equals(const Color(0xFF010101));
      check(b.neutralGlyph).equals(const Color(0xFF020202));
      check(b.functionFill).equals(const Color(0xFF030303));
      check(b.functionGlyph).equals(const Color(0xFF040404));
      check(b.primaryFill).equals(const Color(0xFF050505));
      check(b.primaryGlyph).equals(const Color(0xFF060606));
      _close(b.maxWidth, 400);
      check(b.captions).equals(MathKeyboardCaptionsMode.never);
    });
  });

  group('lerp', () {
    final a = MathKeyboardThemeData(
      neutralFill: const Color(0xFF000000),
      maxWidth: 200,
      captions: MathKeyboardCaptionsMode.auto,
    );
    final b = MathKeyboardThemeData(
      neutralFill: const Color(0xFFFFFFFF),
      maxWidth: 600,
      captions: MathKeyboardCaptionsMode.never,
    );

    test('endpoints are exact', () {
      check(a.lerp(b, 0)).equals(a);
      check(a.lerp(b, 1)).equals(b);
      check(a.lerp(null, 0.5)).equals(a);
    });

    test('the midpoint interpolates colours and width', () {
      final mid = a.lerp(b, 0.5);
      check(mid.neutralFill)
          .equals(Color.lerp(a.neutralFill, b.neutralFill, 0.5));
      _close(mid.maxWidth, 400);
      // The captions mode switches at 0.5; at exactly 0.5 'b' wins.
      check(mid.captions).equals(MathKeyboardCaptionsMode.never);
      check(a.lerp(b, 0.49).captions).equals(MathKeyboardCaptionsMode.auto);
    });

    test('nullable colours interpolate with alpha scaling', () {
      final fromNull = const MathKeyboardThemeData().lerp(a, 0.5);
      check(fromNull.neutralFill).isNotNull;
      check(fromNull.functionFill).isNull;
    });
  });

  group('equality', () {
    test('equal values are equal and hash equally', () {
      const a = MathKeyboardThemeData();
      const b = MathKeyboardThemeData();
      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
    });

    test('a differing field breaks equality', () {
      const a = MathKeyboardThemeData();
      final b = a.copyWith(maxWidth: 100);
      check(a == b).isFalse;
      final c = a.copyWith(captions: MathKeyboardCaptionsMode.never);
      check(a == c).isFalse;
      final d = a.copyWith(primaryFill: const Color(0xFF123456));
      check(a == d).isFalse;
    });
  });

  group('of(context)', () {
    testWidgets('falls back to defaults when no extension is registered', (
      tester,
    ) async {
      MathKeyboardThemeData? read;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(),
          home: Builder(
            builder: (context) {
              read = _read(context);
              return const SizedBox(key: Key('read'));
            },
          ),
        ),
      );
      check(read).isNotNull;
      _close(read!.maxWidth, 720);
      check(read!.captions).equals(MathKeyboardCaptionsMode.auto);
      check(read!.neutralFill).isNull;
    });

    testWidgets('returns the registered extension', (tester) async {
      const registered = MathKeyboardThemeData(
        neutralFill: Color(0xFFAABBCC),
        maxWidth: 500,
        captions: MathKeyboardCaptionsMode.always,
      );
      MathKeyboardThemeData? read;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: <ThemeExtension<dynamic>>[registered]),
          home: Builder(
            builder: (context) {
              read = _read(context);
              return const SizedBox(key: Key('read'));
            },
          ),
        ),
      );
      check(read).equals(registered);
      _close(read!.maxWidth, 500);
      check(read!.captions).equals(MathKeyboardCaptionsMode.always);
      check(read!.neutralFill).equals(const Color(0xFFAABBCC));
    });
  });
}
