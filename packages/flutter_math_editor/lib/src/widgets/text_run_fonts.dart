/// The fonts for text the KaTeX fonts have no letters for.
library;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:katex_layout/katex_layout.dart' show TextRunMeasurer;

import '../render/text_run_measurer.dart';

/// Measures the text of a widget's formula in the fonts that will draw it.
///
/// The app's own fonts come from the surrounding [DefaultTextStyle], which has
/// the `fontFamilyFallback` of the theme. The box tree has to be built again
/// whenever [measureTextRun] is another object.
mixin TextRunFonts<T extends StatefulWidget> on State<T> {
  /// The app's own fonts, tried before those of the platform.
  List<String> get fontFamilyFallback => _fontFamilyFallback;
  List<String> _fontFamilyFallback = const <String>[];

  /// The measurer to lay a formula out with.
  TextRunMeasurer get measureTextRun =>
      _measureTextRun ??= textRunMeasurerFor(_fontFamilyFallback);
  TextRunMeasurer? _measureTextRun;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_handleFontsChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fallback =
        DefaultTextStyle.of(context).style.fontFamilyFallback ??
        const <String>[];
    if (listEquals(fallback, _fontFamilyFallback)) return;
    _fontFamilyFallback = fallback;
    _measureTextRun = null;
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_handleFontsChanged);
    super.dispose();
  }

  /// A font can arrive after the first frame: Flutter on the web downloads one
  /// for each script it meets, and its letters have other widths.
  void _handleFontsChanged() => setState(() => _measureTextRun = null);
}
