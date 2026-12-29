import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart'
    show
        Align,
        Alignment,
        Column,
        Directionality,
        MainAxisSize,
        MediaQuery,
        MediaQueryData,
        TextDirection,
        Widget;
import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathView, registerKatexFontLicense;
import 'package:flutter_math_editor/src/license_registration.dart'
    show katexFontLicenseAssetKey, resetKatexFontLicenseRegistrationForTesting;
import 'package:flutter_test/flutter_test.dart';

/// Collects the `flutter_math_editor` license entries from the registry.
Future<List<LicenseEntryWithLineBreaks>> _collectFontLicenseEntries() async {
  final entries = <LicenseEntryWithLineBreaks>[];
  await for (final entry in LicenseRegistry.licenses) {
    if (entry is LicenseEntryWithLineBreaks &&
        entry.packages.contains('flutter_math_editor')) {
      entries.add(entry);
    }
  }
  return entries;
}

/// Enumerates the registry inside [WidgetTester.runAsync]: collecting the
/// license loads `fonts/OFL.txt` through the real async asset channel, and
/// awaiting that cached future from a later test's fake-async zone never
/// completes (only the first test's enumeration would finish).
Future<List<LicenseEntryWithLineBreaks>> _fontLicenseEntries(
  WidgetTester tester,
) async {
  final entries = await tester.runAsync(_collectFontLicenseEntries);
  check(entries).isNotNull;
  return entries!;
}

/// Hosts [child] like `math_view_test.dart`: only the ancestors a bare tree
/// guarantees, with loosened constraints so views take their natural size.
Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(alignment: Alignment.topLeft, child: child),
  ),
);

void main() {
  setUp(() {
    LicenseRegistry.reset();
    resetKatexFontLicenseRegistrationForTesting();
  });

  testWidgets('registers the bundled KaTeX font license', (tester) async {
    registerKatexFontLicense();

    final entries = await _fontLicenseEntries(tester);

    check(entries.length).equals(1);
    final String text = entries.single.text;
    check(text).contains('SIL OPEN FONT LICENSE');
    check(text).contains('Copyright (c) 2009-2020, KaTeX');
    // The registered text is the shipped fonts/OFL.txt, verbatim. Loaded
    // via runAsync for the same fake-async reason as _fontLicenseEntries.
    final String? expected = await tester.runAsync(
      () => rootBundle.loadString(katexFontLicenseAssetKey),
    );
    check(expected).isNotNull;
    check(text).equals(expected!);
  });

  testWidgets('registering twice yields exactly one entry', (tester) async {
    registerKatexFontLicense();
    registerKatexFontLicense();

    final entries = await _fontLicenseEntries(tester);

    check(entries.length).equals(1);
    check(entries.single.text).contains('SIL OPEN FONT LICENSE');
  });

  testWidgets('mounting a MathView registers the license once', (tester) async {
    await tester.pumpWidget(
      _host(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[MathView(r'x^2'), MathView(r'\frac{1}{2}+y')],
        ),
      ),
    );

    // Two mounted views (two createRenderObject calls), no explicit
    // registerKatexFontLicense() call: exactly one entry.
    final entries = await _fontLicenseEntries(tester);
    check(entries.length).equals(1);
    check(entries.single.text).contains('SIL OPEN FONT LICENSE');

    // A late explicit call stays idempotent against the automatic one.
    registerKatexFontLicense();
    check((await _fontLicenseEntries(tester)).length).equals(1);
    check(tester.takeException()).isNull;
  });
}
