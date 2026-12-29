/// A lightweight read-only view of a math expression.
///
/// [MathView] paints a [MathDocument], or a LaTeX string decoded with
/// `LatexCodec.decode`, through the same `RenderMathEditable` pipeline as
/// `MathField` — without focus, text input, shortcuts, scroll views or an
/// input decoration. It needs only a `Directionality` ancestor (and reads a
/// `MediaQuery` when one is present); no `MaterialApp` or theme is required.
library;

import 'package:flutter/widgets.dart';
import 'package:katex_layout/katex_layout.dart'
    show BoxNode, KatexOptions, TextRunMeasurer, renderNodesToBox;
import 'package:math_editor_core/math_editor_core.dart'
    show
        IdGenerator,
        LatexCodec,
        LatexDecodeException,
        MathDecimalSeparator,
        MathDocument,
        MathNode,
        MathSlot,
        NamespacedIdGenerator,
        RawLatexNode;

import '../caching/cached_katex_lowering.dart' show CachedKatexLowering;
import '../render/math_render_style.dart' show MathRenderStyle;
import '../render/render_math_editable.dart' show RenderMathEditable;
import '../semantics/spoken_math.dart' show SpokenMath;
import 'text_run_fonts.dart' show TextRunFonts;

/// Paints a math expression without any editing machinery.
///
/// Rendering matches `MathField`: the document is lowered to a KaTeX box
/// tree and painted by `RenderMathEditable`, so an expression looks the same
/// in the view and in the field. There is no caret, selection, focus or
/// input connection.
///
/// Malformed LaTeX never throws. When `LatexCodec.decode` rejects the source
/// (the same failure `MathEditingController(initialLatex: …)` surfaces as a
/// `LatexDecodeException`), the view falls back to one verbatim raw atom, so
/// the original source still renders as literal text. An empty expression
/// renders as nothing.
class MathView extends StatefulWidget {
  /// Creates a read-only view of the expression encoded by [latex].
  ///
  /// See [MathView.document] to paint an existing [MathDocument] without a
  /// decode step.
  const MathView(
    this.latex, {
    super.key,
    this.style,
    this.displayMode = false,
    this.semanticLabel,
    this.decimalSeparator,
    this.softWrap = false,
    this.maxWidth,
  }) : document = null;

  /// Creates a read-only view of an existing [document].
  const MathView.document(
    this.document, {
    super.key,
    this.style,
    this.displayMode = false,
    this.semanticLabel,
    this.decimalSeparator,
    this.softWrap = false,
    this.maxWidth,
  }) : latex = null;

  /// The LaTeX source to decode and paint, or null in document mode.
  final String? latex;

  /// The document to paint, or null in LaTeX mode.
  final MathDocument? document;

  /// Paint style for the expression.
  ///
  /// When null, the style is derived from the ambient `DefaultTextStyle`:
  /// its color, or black when it sets none, and its font size — or 22
  /// logical pixels per em when it sets none — scaled by the ambient
  /// `MediaQuery` text scaler. An explicit style is used as-is.
  final MathRenderStyle? style;

  /// Whether to typeset as display math (`true`) or inline math (`false`).
  ///
  /// Defaults to `false`, matching `MathField` and KaTeX's inline default.
  /// Display mode gives fractions and limits their standalone sizing.
  final bool displayMode;

  /// Screen-reader label for the expression.
  ///
  /// When null, the label is the spoken form of the expression (see
  /// `SpokenMath`), e.g. `1 over 2 plus x` for `\frac{1}{2}+x`.
  final String? semanticLabel;

  /// The decimal separator to display and speak.
  ///
  /// When null the separator follows the ambient locale
  /// (`MathDecimalSeparator.forLocaleCode`), and the canonical dot otherwise.
  /// Only the presentation changes: the document and its LaTeX are unchanged.
  final MathDecimalSeparator? decimalSeparator;

  /// Whether to wrap the expression at safe root-level break opportunities.
  ///
  /// Defaults to `false`, the single-line layout `MathField` uses. Wrapping
  /// happens inside the view itself; no scroll view is involved. It has no
  /// effect unless the expression has a break opportunity to use.
  final bool softWrap;

  /// Available width, in logical pixels, for soft wrapping.
  ///
  /// Must be finite and at least 0. When null the incoming width constraints
  /// apply. It has no effect unless [softWrap] is enabled.
  final double? maxWidth;

  @override
  State<MathView> createState() => _MathViewState();
}

/// State for [MathView], caching the decode and the lowered box tree.
///
/// Rebuilds that only change style or semantics reuse both: the LaTeX string
/// is decoded once per value, and lowering re-runs only when the document
/// identity, [MathView.displayMode], [MathView.softWrap], the fonts or the
/// resolved decimal separator changes.
class _MathViewState extends State<MathView> with TextRunFonts {
  final IdGenerator _ids = NamespacedIdGenerator('math-view');
  final CachedKatexLowering _lowering = CachedKatexLowering();

  String? _decodedLatex;
  MathDocument? _decodedDocument;

  MathDocument? _loweredDocument;
  BoxNode? _loweredRoot;
  bool? _loweredDisplayMode;
  MathDecimalSeparator? _loweredSeparator;
  bool? _loweredSoftWrap;
  TextRunMeasurer? _loweredMeasurer;

  SpokenMath? _spokenMath;
  MathDecimalSeparator? _spokenSeparator;

  @override
  Widget build(BuildContext context) {
    final separator =
        widget.decimalSeparator ??
        MathDecimalSeparator.forLocaleCode(
          Localizations.maybeLocaleOf(context)?.toLanguageTag(),
        );
    final document = _resolveDocument();
    if (document.root.isEmpty) {
      // Lowering an empty root would paint the editing placeholder; a
      // read-only empty expression paints nothing.
      return const SizedBox.shrink();
    }
    return RenderMathEditable(
      root: _resolveRoot(document, separator),
      document: document,
      style: _resolveStyle(context),
      spokenMath: _spokenMathFor(separator),
      spokenValue: widget.semanticLabel,
      devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0,
      softWrap: widget.softWrap,
      viewportWidth: widget.maxWidth,
      fontFamilyFallback: fontFamilyFallback,
    );
  }

  /// The document to paint: the host's, or the cached decode of [MathView.latex].
  MathDocument _resolveDocument() {
    final hostDocument = widget.document;
    if (hostDocument != null) return hostDocument;
    final latex = widget.latex ?? '';
    final cached = _decodedDocument;
    if (cached != null && latex == _decodedLatex) return cached;
    final decoded = _decode(latex);
    _decodedLatex = latex;
    _decodedDocument = decoded;
    return decoded;
  }

  /// Decodes [latex], falling back to one verbatim raw atom on failure so
  /// malformed source renders as literal text instead of throwing.
  MathDocument _decode(String latex) {
    try {
      return LatexCodec.decode(latex, ids: _ids);
    } on LatexDecodeException {
      return MathDocument(
        root: MathSlot(<MathNode>[RawLatexNode(id: _ids.next(), latex: latex)]),
      );
    }
  }

  /// The lowered box tree for [document], reused until an input changes.
  BoxNode _resolveRoot(MathDocument document, MathDecimalSeparator separator) {
    final cachedRoot = _loweredRoot;
    if (cachedRoot != null &&
        identical(document, _loweredDocument) &&
        widget.displayMode == _loweredDisplayMode &&
        separator == _loweredSeparator &&
        widget.softWrap == _loweredSoftWrap &&
        identical(measureTextRun, _loweredMeasurer)) {
      return cachedRoot;
    }
    final root = renderNodesToBox(
      _lowering.lower(
        document,
        softWrap: widget.softWrap,
        decimalSeparator: separator,
      ),
      options: KatexOptions(
        displayMode: widget.displayMode,
        measureTextRun: measureTextRun,
      ),
    );
    _loweredDocument = document;
    _loweredRoot = root;
    _loweredDisplayMode = widget.displayMode;
    _loweredSeparator = separator;
    _loweredSoftWrap = widget.softWrap;
    _loweredMeasurer = measureTextRun;
    return root;
  }

  /// The verbalizer for [separator], rebuilt only when the separator changes
  /// so the render object keeps its cached spoken label across rebuilds.
  SpokenMath _spokenMathFor(MathDecimalSeparator separator) {
    final cached = _spokenMath;
    if (cached != null && _spokenSeparator == separator) return cached;
    final created = SpokenMath(decimalSeparator: separator);
    _spokenMath = created;
    _spokenSeparator = separator;
    return created;
  }

  /// The explicit [MathView.style], or one derived from the ambient text style.
  MathRenderStyle _resolveStyle(BuildContext context) {
    final explicit = widget.style;
    if (explicit != null) return explicit;
    final textStyle = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.maybeTextScalerOf(context);
    double scaled(double value) => scaler?.scale(value) ?? value;
    return MathRenderStyle(
      fontSize: scaled(textStyle.fontSize ?? 22),
      color: textStyle.color ?? const Color(0xFF000000),
      placeholderBorderWidth: scaled(1),
    );
  }
}
