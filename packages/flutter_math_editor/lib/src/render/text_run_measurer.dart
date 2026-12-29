/// Measures the text that is drawn in runs, for the KaTeX layout.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:katex_layout/katex_layout.dart'
    show
        TextRunMeasurer,
        TextRunMetrics,
        TextRunRequest,
        defaultTextRunMeasurer;

import 'font_mapping.dart';

/// The size the text is measured at, in pixels per em.
///
/// A large size keeps the result clear of font hinting and of rounding.
const double _emPx = 1000;

/// The most runs one measurer remembers. A formula is laid out again with
/// every edit, and most of its text stays the same.
const int _maxCachedRuns = 256;

/// A measurer for text drawn with `textRunStyleFor` and [fontFamilyFallback].
///
/// It remembers what it measured. Create a new one when the fonts change.
///
/// Only the width is measured. A `TextPainter` knows the line height of a font
/// but not how tall the letters are, and fonts for scripts with stacked marks
/// have lines of up to twice their letters. The height and depth therefore come
/// from [defaultTextRunMeasurer].
TextRunMeasurer textRunMeasurerFor(List<String> fontFamilyFallback) {
  final cache = <TextRunRequest, TextRunMetrics>{};
  return (run) {
    final cached = cache.remove(run);
    if (cached != null) return cache[run] = cached; // LRU touch.
    if (cache.length >= _maxCachedRuns) cache.remove(cache.keys.first);
    return cache[run] = _measure(run, fontFamilyFallback);
  };
}

TextRunMetrics _measure(TextRunRequest run, List<String> fontFamilyFallback) {
  final painter = TextPainter(
    text: TextSpan(
      text: run.text,
      style: textRunStyleFor(
        run.font,
        _emPx,
        fontFamilyFallback: fontFamilyFallback,
      ),
    ),
    textDirection: run.rtl ? TextDirection.rtl : TextDirection.ltr,
  )..layout();
  final width = painter.width / _emPx;
  final ascent =
      painter.computeDistanceToActualBaseline(TextBaseline.alphabetic) / _emPx;
  painter.dispose();
  final estimate = defaultTextRunMeasurer(run);
  return TextRunMetrics(
    width: width,
    // Nastaliq fonts set the words of a line on a slope, up to 1.4 em high. No
    // other common font has a line this tall.
    height: ascent > 1.6
        ? math.max(estimate.height, 0.75 * ascent)
        : estimate.height,
    depth: estimate.depth,
  );
}
