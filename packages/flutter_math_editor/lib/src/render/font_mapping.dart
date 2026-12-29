// Ported from the upstream `katex` package:
//   packages/katex/lib/src/font_mapping.dart
// Copyright (c) 2026 Dominik — MIT License. See the third-party notice in the repository root NOTICE file.

/// Maps a box-tree [KatexFont] (family + variant) and a pixel size to a Flutter
/// [TextStyle] that selects the matching bundled KaTeX font.
///
/// This is pure mapping logic — no canvas, no widget — so it can be unit-tested
/// without a real rendering surface. The painter uses [textStyleFor] to build
/// the [TextStyle] handed to a `TextPainter` for each `GlyphNode`.
library;

import 'package:flutter/painting.dart';
import 'package:katex_layout/katex_layout.dart'
    show KatexFont, KatexFontFamily, KatexFontVariant;

/// The package name used so Flutter resolves the bundled fonts declared under
/// `flutter: fonts:` in this package's `pubspec.yaml`.
const String katexFlutterPackage = 'flutter_math_editor';

/// Builds a [TextStyle] for [font] at [fontSizePx] logical pixels.
///
/// * `fontFamily` is `KaTeX_<fontName>` (e.g. `KaTeX_Math-Italic`) — one unique
///   family per font FILE, matching the per-file families declared in
///   `pubspec.yaml`.
/// * `fontWeight`/`fontStyle` are ALWAYS normal. KaTeX's italic/bold fonts bake
///   the slant/weight into the glyph outlines but leave the file internally
///   "Regular" (italicAngle 0, no italic/bold bits). Requesting
///   `FontStyle.italic` / `FontWeight.w700` would make Skia synthesize oblique
///   / bold ON TOP of the already-styled outlines — a visible double slant
///   versus the SVG/KaTeX. Selecting the exact file by family avoids synthesis.
/// * `package` is set so the bundled (package) font is resolved.
/// * `height` is `1.0` so the line height does not add extra leading; the box
///   tree already carries explicit height/depth.
TextStyle textStyleFor(KatexFont font, double fontSizePx, {Color? color}) {
  return TextStyle(
    fontFamily: 'KaTeX_${font.fontName}',
    package: katexFlutterPackage,
    fontWeight: FontWeight.w400,
    fontStyle: FontStyle.normal,
    fontSize: fontSizePx,
    height: 1,
    color: color,
  );
}

/// The serif fonts KaTeX's stylesheet lists after `KaTeX_Main`, so letters such
/// as `ł`, Cyrillic and Greek match the text around them.
const List<String> _serifFamilies = <String>['Times New Roman', 'serif'];

/// Builds a [TextStyle] for a run of text the KaTeX fonts lack letters for.
///
/// The letters KaTeX has come from [font]. The others come from the first of
/// [fontFamilyFallback] that has them, then from a serif font next to
/// `KaTeX_Main`, then from whatever the platform picks. Measuring and painting
/// must both use this style, or the text does not fit its place.
TextStyle textRunStyleFor(
  KatexFont font,
  double fontSizePx, {
  Color? color,
  List<String> fontFamilyFallback = const <String>[],
}) {
  final isBold =
      font.variant == KatexFontVariant.bold ||
      font.variant == KatexFontVariant.boldItalic;
  final isItalic =
      font.variant == KatexFontVariant.italic ||
      font.variant == KatexFontVariant.boldItalic;
  return TextStyle(
    // The upright file: Flutter does not know that the bold and italic files
    // are, and would slant or thicken their letters once more. `package:` would
    // look for the fallback fonts in this package too.
    fontFamily: 'packages/$katexFlutterPackage/${font.cssFamily}-Regular',
    fontFamilyFallback: <String>[
      ...fontFamilyFallback,
      if (font.family == KatexFontFamily.main) ..._serifFamilies,
    ],
    fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
    fontStyle: isItalic ? FontStyle.italic : FontStyle.normal,
    fontSize: fontSizePx,
    color: color,
  );
}
