/// The native render object that paints a KaTeX box tree and records hit data.
///
/// `RenderMathEditable.performLayout()` walks the box tree exactly once and
/// produces both a deferred paint plan and a [LayoutHitMap]. Painting, caret
/// blinks, and selection changes never rebuild or re-lower the tree.
library;

import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/rendering.dart' show RelayoutWhenSystemFontsChangeMixin;
import 'package:flutter/semantics.dart' show SemanticsConfiguration;
import 'package:flutter/widgets.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show SourceRef;
import 'package:math_editor_core/math_editor_core.dart';

import '../license_registration.dart' show registerKatexFontLicense;

// DOCUMENTED ONE-WAY EDGE: the render objects use SpokenMath only to
// build semantics labels. `semantics/` never imports `render/`, so this is a
// strict layering edge. The Flutter architecture guard enforces that direction.
import '../semantics/spoken_math.dart' show SpokenMath;
import 'box_painter.dart';
import 'caret_blink_controller.dart';
import 'layout_hit_map.dart';
import 'math_render_style.dart';
import 'painted_shape.dart';
import 'selection_highlight.dart';
import 'soft_wrap.dart';

/// Paints a lowered KaTeX [BoxNode] tree as a leaf in the widget tree.
///
/// The optional [document] lets the renderer map each tagged span back to a
/// caret [MathPosition]; it is not required simply to paint the tree. Pass
/// [onRenderObjectCreated] to obtain the attached [RenderMathEditableBox] for
/// later controller use.
class RenderMathEditable extends LeafRenderObjectWidget {
  /// Creates a render widget for [root].
  const RenderMathEditable({
    super.key,
    required this.root,
    this.document,
    required this.style,
    this.tickerProvider,
    this.caretBlinkEnabled = false,
    this.spokenMath = const SpokenMath(),
    this.spokenValue,
    this.devicePixelRatio = 1.0,
    this.softWrap = false,
    this.softWrapBreakPenalties = true,
    this.viewportWidth,
    this.fontFamilyFallback = const <String>[],
    this.onRenderObjectCreated,
  });

  /// The root of the already-lowered and rendered box tree.
  final BoxNode root;

  /// The AST the box tree was lowered from, when available.
  ///
  /// Used only to build the source-tag → caret-position lookup in the
  /// [LayoutHitMap]. Rendering itself does not depend on it.
  final MathDocument? document;

  /// Font size, color, placeholder and caret styling.
  final MathRenderStyle style;

  /// Supplies the repeating ticker that blinks the caret.
  ///
  /// When null, no ticker is created and any caret is steady.
  final TickerProvider? tickerProvider;

  /// Whether the caret should blink.
  ///
  /// Defaults to false so existing golden tests paint no caret. Blinking also
  /// needs a non-null [tickerProvider] to animate.
  final bool caretBlinkEnabled;

  /// Verbalizer used to build the render object's semantics label and value.
  final SpokenMath spokenMath;

  /// Pre-computed verbalization of [document], when the owner already has it.
  ///
  /// Lets the field verbalize once per document edit instead of once in the
  /// widget build and again in the render object's semantics pass.
  final String? spokenValue;

  /// The device pixel ratio used for pixel-snapping the caret.
  final double devicePixelRatio;

  /// Whether to apply root-only soft wrapping to a marker-bearing tree.
  ///
  /// Defaults to false, preserving the existing single-line behavior.
  final bool softWrap;

  /// Whether marker penalties order soft-wrap break opportunities.
  ///
  /// Defaults to true: a break before a relation is preferred, then before a
  /// binary operator, then after punctuation. False restores the uniform
  /// greedy wrapping of earlier versions. It has no effect unless [softWrap]
  /// is enabled.
  final bool softWrapBreakPenalties;

  /// Available formula width in logical pixels, or null to use natural width.
  ///
  /// When omitted, [SoftWrapViewportScope.maybeOf] supplies the inherited width.
  final double? viewportWidth;

  /// The app's own fonts for letters the KaTeX fonts lack, tried first.
  ///
  /// [root] must have been measured with the same fonts.
  final List<String> fontFamilyFallback;

  /// Called when the render object is attached (and with `null` on unmount).
  final ValueChanged<RenderMathEditableBox?>? onRenderObjectCreated;

  @override
  RenderMathEditableBox createRenderObject(BuildContext context) {
    // Automatic lazy one-time SIL OFL registration: any mounted
    // MathView/MathField lists the font license without the host having to
    // call registerKatexFontLicense() before runApp. Idempotent and lazy:
    // the asset is read only when licenses are actually enumerated.
    registerKatexFontLicense();
    final renderBox = RenderMathEditableBox(
      root: root,
      document: document,
      style: style,
      tickerProvider: tickerProvider,
      caretBlinkEnabled: caretBlinkEnabled,
      spokenMath: spokenMath,
      spokenValue: spokenValue,
      devicePixelRatio: devicePixelRatio,
      softWrap: softWrap,
      softWrapBreakPenalties: softWrapBreakPenalties,
      viewportWidth: viewportWidth ?? SoftWrapViewportScope.maybeOf(context),
      fontFamilyFallback: fontFamilyFallback,
    );
    onRenderObjectCreated?.call(renderBox);
    return renderBox;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMathEditableBox renderObject,
  ) {
    renderObject
      ..root = root
      ..document = document
      ..style = style
      ..tickerProvider = tickerProvider
      ..caretBlinkEnabled = caretBlinkEnabled
      ..spokenMath = spokenMath
      ..spokenValue = spokenValue
      ..devicePixelRatio = devicePixelRatio
      ..softWrap = softWrap
      ..softWrapBreakPenalties = softWrapBreakPenalties
      ..viewportWidth = viewportWidth ?? SoftWrapViewportScope.maybeOf(context)
      ..fontFamilyFallback = fontFamilyFallback;
  }

  @override
  void didUnmountRenderObject(covariant RenderMathEditableBox renderObject) {
    onRenderObjectCreated?.call(null);
  }
}

/// The [RenderBox] owned by [RenderMathEditable].
///
/// Owns the box tree, the cached glyph painters, the deferred paint plan and
/// the [LayoutHitMap]. Controller code obtains this through the widget's
/// `onRenderObjectCreated` callback.
class RenderMathEditableBox extends RenderBox
    with RelayoutWhenSystemFontsChangeMixin {
  /// Creates a render box for [root].
  ///
  /// The named parameters use public names so tests can subclass this render
  /// object with `super.root`/`super.style` and count layout passes.
  RenderMathEditableBox({
    required BoxNode root,
    MathDocument? document,
    required MathRenderStyle style,
    TickerProvider? tickerProvider,
    bool caretBlinkEnabled = false,
    SpokenMath spokenMath = const SpokenMath(),
    String? spokenValue,
    double devicePixelRatio = 1.0,
    bool softWrap = false,
    bool softWrapBreakPenalties = true,
    double? viewportWidth,
    List<String> fontFamilyFallback = const <String>[],
  }) : // Public parameter names let test subclasses install a counting box.
       // ignore: prefer_initializing_formals
       _root = root,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _document = document,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _style = style,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _tickerProvider = tickerProvider,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _caretBlinkEnabled = caretBlinkEnabled,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _spokenMath = spokenMath,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _spokenValue = spokenValue,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _devicePixelRatio = devicePixelRatio,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _softWrap = softWrap,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _softWrapBreakPenalties = softWrapBreakPenalties,
       // Public param feeds a private field; an initializing formal can't.
       // ignore: prefer_initializing_formals
       _viewportWidth = viewportWidth {
    _painter.fontFamilyFallback = fontFamilyFallback;
    if (caretBlinkEnabled) _ensureBlinkController()?.start();
  }

  double _devicePixelRatio;

  /// The device pixel ratio used for pixel-snapping the caret.
  double get devicePixelRatio => _devicePixelRatio;

  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  BoxNode _root;

  /// The root of the box tree to paint.
  BoxNode get root => _root;

  set root(BoxNode value) {
    if (identical(value, _root)) return;
    _root = value;
    markNeedsLayout();
  }

  bool _softWrap;

  /// Whether root-only soft wrapping is enabled.
  bool get softWrap => _softWrap;

  set softWrap(bool value) {
    if (value == _softWrap) return;
    _softWrap = value;
    markNeedsLayout();
  }

  bool _softWrapBreakPenalties;

  /// Whether marker penalties order soft-wrap break opportunities.
  bool get softWrapBreakPenalties => _softWrapBreakPenalties;

  set softWrapBreakPenalties(bool value) {
    if (value == _softWrapBreakPenalties) return;
    _softWrapBreakPenalties = value;
    markNeedsLayout();
  }

  double? _viewportWidth;

  /// Available wrap width in logical pixels, or null for natural width.
  double? get viewportWidth => _viewportWidth;

  set viewportWidth(double? value) {
    if (value == _viewportWidth) return;
    assert(value == null || (value.isFinite && value >= 0));
    _viewportWidth = value;
    markNeedsLayout();
  }

  /// The app's own fonts for letters the KaTeX fonts lack, tried first.
  List<String> get fontFamilyFallback => _painter.fontFamilyFallback;

  set fontFamilyFallback(List<String> value) {
    if (listEquals(value, _painter.fontFamilyFallback)) return;
    _painter.fontFamilyFallback = value;
    markNeedsLayout();
  }

  @override
  void systemFontsDidChange() {
    super.systemFontsDidChange();
    _painter.clearGlyphCache();
  }

  Set<String> _errorNodeIds = const <String>{};

  /// Node ids the host marked as errors.
  Set<String> get errorNodeIds => _errorNodeIds;

  MathDocument? _document;

  /// The source AST, used to map source tags to caret positions.
  MathDocument? get document => _document;

  set document(MathDocument? value) {
    if (identical(value, _document)) return;
    _document = value;
    markNeedsLayout();
  }

  SpokenMath _spokenMath;

  /// The verbalizer used for this box's semantics label and caret value.
  SpokenMath get spokenMath => _spokenMath;

  set spokenMath(SpokenMath value) {
    if (identical(value, _spokenMath)) return;
    _spokenMath = value;
    _verbalizedDocument = null;
    markNeedsSemanticsUpdate();
  }

  String? _spokenValue;

  /// Overrides the pre-computed spoken label supplied by the owning field.
  @visibleForTesting
  set spokenValue(String? value) {
    if (value == _spokenValue) return;
    _spokenValue = value;
    markNeedsSemanticsUpdate();
  }

  MathDocument? _verbalizedDocument;
  String _verbalizedLabel = '';

  String _spokenLabel(MathDocument document) {
    final supplied = _spokenValue;
    if (supplied != null) return supplied;
    if (!identical(document, _verbalizedDocument)) {
      _verbalizedLabel = _spokenMath.verbalize(document);
      _verbalizedDocument = document;
    }
    return _verbalizedLabel;
  }

  MathRenderStyle _style;

  /// Styling inputs for this render box.
  MathRenderStyle get style => _style;

  set style(MathRenderStyle value) {
    if (value == _style) return;
    // Same-package internal caller of the test-facing geometry hook.
    // ignore: invalid_use_of_visible_for_testing_member
    final geometryChanged = !_style.sameGeometry(value);
    _style = value;
    // Paint ops resolve colours from the live style, so a theme colour change
    // only needs a repaint.
    if (geometryChanged) {
      markNeedsLayout();
    } else {
      markNeedsPaint();
    }
  }

  MathPosition? _caretPosition;

  /// The current caret position, or null when no caret is shown.
  ///
  /// Null by default so golden tests paint exactly as before. Written
  /// only through [applyViewState].
  MathPosition? get caretPosition => _caretPosition;

  bool _caretVisible = true;

  /// Whether the caret is painted on the current blink phase.
  ///
  /// Toggled by the repeating ticker; a hidden caret still keeps its position.
  bool get caretVisible => _caretVisible;

  TickerProvider? _tickerProvider;
  TickerProvider? _controllerProvider;
  CaretBlinkController? _blinkController;

  /// Supplies the ticker used to blink the caret.
  TickerProvider? get tickerProvider => _tickerProvider;

  set tickerProvider(TickerProvider? value) {
    if (identical(value, _tickerProvider)) return;
    final wasRunning = _blinkController?.isRunning ?? false;
    _blinkController?.stop();
    _tickerProvider = value;
    if (value != null && !identical(value, _controllerProvider)) {
      _blinkController?.dispose();
      _blinkController = CaretBlinkController(
        provider: value,
        onBlink: _onCaretBlink,
      );
      _controllerProvider = value;
    }
    if (wasRunning && value != null) _blinkController?.start();
  }

  bool _caretBlinkEnabled = false;

  /// Whether the caret blink ticker is requested to run.
  bool get caretBlinkEnabled => _caretBlinkEnabled;

  set caretBlinkEnabled(bool value) {
    if (value == _caretBlinkEnabled) return;
    _caretBlinkEnabled = value;
    if (value) {
      _ensureBlinkController()?.start();
    } else {
      _blinkController?.stop();
    }
    _caretVisible = true;
    // Starting/stopping the blink is paint-only.
    markNeedsPaint();
  }

  /// Starts blinking the caret. Has no effect without a [tickerProvider].
  void startCaretBlink() => caretBlinkEnabled = true;

  /// Stops blinking and leaves a placed caret steadily visible.
  void stopCaretBlink() => caretBlinkEnabled = false;

  CaretBlinkController? _ensureBlinkController() {
    final provider = _tickerProvider;
    if (provider == null) return null;
    final controller = _blinkController;
    if (controller != null && identical(provider, _controllerProvider)) {
      return controller;
    }
    controller?.dispose();
    final created = CaretBlinkController(
      provider: provider,
      onBlink: _onCaretBlink,
    );
    _blinkController = created;
    _controllerProvider = provider;
    return created;
  }

  void _onCaretBlink() {
    // A blink must never lower or re-lay out the
    // box tree. Flip the phase flag and request a repaint only.
    _caretVisible = !_caretVisible;
    markNeedsPaint();
  }

  final MathBoxPainter _painter = MathBoxPainter(22);

  /// Counts layout passes so regressions can assert paint-only style changes. Incremented at each [performLayout].
  @visibleForTesting
  int debugLayoutCount = 0;

  List<void Function(Canvas)> _paintPlan = const <void Function(Canvas)>[];

  LayoutHitMap _hitMap = LayoutHitMap(
    hitBoxes: const <HitBox>[],
    placeholderRects: const <SourceRef, Rect>{},
    rootCaretRect: Rect.zero,
    document: const MathDocument(),
  );

  /// The hit data collected during the most recent layout pass.
  LayoutHitMap get hitMap => _hitMap;

  MathSelection? _selection;

  /// The active selection, or `null` when nothing is selected.
  ///
  /// Changing the selection only repaints: it never lowers, rebuilds, or
  /// re-lays out the box tree. Written only through
  /// [applyViewState].
  MathSelection? get selection => _selection;

  /// Writes the field-owned caret, selection and error marks.
  ///
  /// This is the only mutator for the three view properties after
  /// construction. `MathFieldState` is its only production caller, which gives
  /// [RenderMathEditableBox] a single writer. Every call is counted
  /// by [debugViewStateWrites] so a regression test can prove that a caret move
  /// or an error update takes exactly one path.
  void applyViewState({
    required MathPosition? caretPosition,
    required MathSelection? selection,
    required Set<String> errorNodeIds,
  }) {
    debugViewStateWrites++;
    var needsPaint = false;
    var needsSemantics = false;
    if (caretPosition != _caretPosition) {
      _caretPosition = caretPosition;
      // Moving the caret never lowers or re-lays
      // out the box tree. Only the painted caret and its semantic announcement
      // change.
      // A moved caret becomes visible immediately and its blink
      // period restarts instead of staying dark for up to half a period.
      _caretVisible = true;
      final blink = _blinkController;
      if (blink != null && _caretBlinkEnabled && caretPosition != null) {
        blink.restart();
      }
      needsPaint = true;
      needsSemantics = true;
    }
    if (selection != _selection) {
      _selection = selection;
      needsPaint = true;
    }
    if (!setEquals(errorNodeIds, _errorNodeIds)) {
      _errorNodeIds = Set<String>.unmodifiable(errorNodeIds);
      needsPaint = true;
      needsSemantics = true;
    }
    if (needsPaint) markNeedsPaint();
    if (needsSemantics) markNeedsSemanticsUpdate();
  }

  /// Number of [applyViewState] calls, for the single-writer guard.
  @visibleForTesting
  int debugViewStateWrites = 0;

  /// Enables the additive per-frame phase clocks used by benchmarks. Off in production: no `Stopwatch` is started on the hot path.
  @visibleForTesting
  bool debugFrameTimingEnabled = false;

  /// Cumulative microseconds spent in [performLayout] while timing is enabled.
  @visibleForTesting
  int debugLayoutMicros = 0;

  /// Cumulative microseconds spent in [paint] while timing is enabled.
  @visibleForTesting
  int debugPaintMicros = 0;

  /// Cumulative microseconds spent building this box's semantics while timing
  /// is enabled.
  @visibleForTesting
  int debugSemanticsMicros = 0;

  /// Number of semantics descriptions produced while timing is enabled.
  @visibleForTesting
  int debugSemanticsUpdates = 0;

  @override
  void performLayout() {
    if (debugFrameTimingEnabled) {
      final watch = Stopwatch()..start();
      _performLayout();
      watch.stop();
      debugLayoutMicros += watch.elapsedMicroseconds;
    } else {
      _performLayout();
    }
  }

  SoftWrapLayout? _lastLayout;

  SoftWrapLayout _layoutFor(BoxConstraints constraints) {
    if (!_softWrap) {
      return layoutSoftWrap(root: _root, fontSize: _style.fontSize);
    }
    var width = _viewportWidth;
    if (constraints.maxWidth.isFinite) {
      width = width == null
          ? constraints.maxWidth
          : constraints.maxWidth < width
          ? constraints.maxWidth
          : width;
    }
    return layoutSoftWrap(
      root: _root,
      fontSize: _style.fontSize,
      viewportWidth: width,
      breakPenalties: _softWrapBreakPenalties,
    );
  }

  Size _sizeFor(SoftWrapLayout layout) {
    final fontSize = _style.fontSize;
    final width = (layout.root.width * fontSize).clamp(0.0, double.infinity);
    final height = ((layout.root.height + layout.root.depth) * fontSize).clamp(
      0.0,
      double.infinity,
    );
    return Size(width, height);
  }

  void _performLayout() {
    debugLayoutCount++;
    final fontSize = _style.fontSize;
    _painter.fontSize = fontSize;
    final layout = _layoutFor(constraints);
    _lastLayout = layout;

    final builder = _RenderPlanBuilder(
      painter: _painter,
      fontSize: fontSize,
      getStyle: () => _style,
      document: _document ?? const MathDocument(),
      refPositions: _document == null
          ? const <SourceRef, MathPosition>{}
          : _refPositionsFor(_document!),
      getActiveSlot: () => _activeSlotRef,
    );
    builder.build(layout.root, layout: layout);
    _paintPlan = builder.paintOps;
    _hitMap = builder.hitMap;

    size = constraints.constrain(_sizeFor(layout));
  }

  /// Dry layout mirrors [performLayout] without building paint ops.
  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_sizeFor(_layoutFor(constraints)));

  double get _naturalWidth =>
      (_root.width * _style.fontSize).clamp(0.0, double.infinity);

  @override
  double computeMinIntrinsicWidth(double height) => _softWrap
      ? _sizeFor(
          layoutSoftWrap(
            root: _root,
            fontSize: _style.fontSize,
            viewportWidth: 0,
            breakPenalties: _softWrapBreakPenalties,
          ),
        ).width
      : _naturalWidth;

  @override
  double computeMaxIntrinsicWidth(double height) => _naturalWidth;

  double _intrinsicHeight(double width) => _sizeFor(
    _softWrap
        ? layoutSoftWrap(
            root: _root,
            fontSize: _style.fontSize,
            viewportWidth: width.isFinite ? width : null,
            breakPenalties: _softWrapBreakPenalties,
          )
        : layoutSoftWrap(root: _root, fontSize: _style.fontSize),
  ).height;

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicHeight(width);

  /// Distance from this box's top to the math content's alphabetic baseline.
  ///
  /// A [BoxNode] stores the height above the baseline in em, so the baseline
  /// sits at `root.height * fontSize` logical pixels from the top of the box.
  /// Math has no ideographic baseline, so other baselines report `null` and
  /// Flutter treats this box as having no such baseline. Returning `null`
  /// directly (instead of deferring to `super`) also keeps direct calls safe
  /// outside a layout pass.
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      _mathBaseline(baseline);

  /// Dry-layout counterpart of [computeDistanceToActualBaseline].
  ///
  /// The baseline depends only on the immutable box tree and the style, so it
  /// can be reported without laying the box out.
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    if (baseline != TextBaseline.alphabetic) return null;
    return _layoutFor(constraints).lines.first.baselineY;
  }

  double? _mathBaseline(TextBaseline baseline) {
    if (baseline == TextBaseline.alphabetic) {
      return _lastLayout?.lines.first.baselineY ??
          _root.height * _style.fontSize;
    }
    return null;
  }

  @override
  bool hitTestSelf(Offset position) => size.contains(position);

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    if (debugFrameTimingEnabled) {
      final watch = Stopwatch()..start();
      _describeSemanticsConfiguration(config);
      watch.stop();
      debugSemanticsMicros += watch.elapsedMicroseconds;
      debugSemanticsUpdates++;
    } else {
      _describeSemanticsConfiguration(config);
    }
  }

  void _describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final document = _document;
    if (document == null) return;
    config
      ..isSemanticBoundary = true
      // Math is laid out left-to-right, so its spoken label is too.
      ..textDirection = TextDirection.ltr
      ..label = _spokenLabel(document);
    final caret = _caretPosition;
    if (caret == null) return;
    final announcement = _spokenMath.caretAnnouncement(document, caret);
    if (announcement != null) config.value = announcement;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (debugFrameTimingEnabled) {
      final watch = Stopwatch()..start();
      _paint(context, offset);
      watch.stop();
      debugPaintMicros += watch.elapsedMicroseconds;
    } else {
      _paint(context, offset);
    }
  }

  void _paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);

    // 1. Selection rects.
    _paintSelection(canvas);
    // 2. Boxes and empty-slot placeholder visuals.
    for (final op in _paintPlan) {
      op(canvas);
    }
    // 3. Host-marked errors.
    _paintErrors(canvas);
    // 4. Caret. Uses the hit map from the last layout pass; the paint
    //    plan is never rebuilt for a blink or a caret move.
    _paintCaret(canvas);

    canvas.restore();
  }

  @override
  void dispose() {
    _blinkController?.dispose();
    _blinkController = null;
    _painter.dispose();
    super.dispose();
  }

  void _paintErrors(Canvas canvas) {
    if (_errorNodeIds.isEmpty) return;
    final fill = Paint()..color = _style.errorColor.withValues(alpha: 0.12);
    final stroke = Paint()
      ..color = _style.errorColor
      ..strokeWidth = (_style.fontSize * 0.08).clamp(1.5, 3.0)
      ..style = PaintingStyle.stroke;
    for (final nodeId in _errorNodeIds) {
      final rect = _hitMap.errorRect(nodeId);
      if (rect == null) continue;
      canvas.drawRect(rect, fill);
      final y = rect.bottom - stroke.strokeWidth / 2;
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), stroke);
    }
  }

  /// The error color forwarded from the host style, for widget tests.
  @visibleForTesting
  Color get debugErrorColor => _style.errorColor;

  /// The error-highlighted rects, for widget tests.
  @visibleForTesting
  List<Rect> get debugErrorRects => <Rect>[
    for (final nodeId in _errorNodeIds) ?_hitMap.errorRect(nodeId),
  ];

  void _paintSelection(Canvas canvas) {
    final selection = _selection;
    if (selection == null || selection.isCollapsed) return;
    paintSelectionHighlight(
      canvas,
      _hitMap.selectionRects(selection),
      color: _style.selectionColor,
    );
  }

  SourceRef? get _activeSlotRef {
    final position = _caretPosition;
    if (position == null || position.slotPath.isEmpty) return null;
    if (_selection != null && !_selection!.isCollapsed) return null;
    final seg = position.slotPath.last;
    final ref = SourceRef.slot(seg.nodeId, seg.slotIndex);
    return _hitMap.placeholderRect(ref) != null ? ref : null;
  }

  void _paintCaret(Canvas canvas) {
    final position = _caretPosition;
    if (position == null || !_caretVisible) return;

    final rect = _hitMap.caretRect(position);
    final dpr = _devicePixelRatio > 0 ? _devicePixelRatio : 1.0;
    final width = (_style.cursorWidth * dpr).round() / dpr;

    final activeRef = _activeSlotRef;
    if (activeRef != null) {
      final box = _hitMap.placeholderRect(activeRef);
      if (box != null) {
        final borderWidth = _style.placeholderBorderWidth;
        final left = ((box.left + borderWidth) * dpr).round() / dpr;
        final top = ((box.top + borderWidth) * dpr).round() / dpr;
        final height =
            (((box.height - 2 * borderWidth).clamp(0.0, double.infinity)) * dpr)
                .round() /
            dpr;
        canvas.drawRect(
          Rect.fromLTWH(left, top, width, height),
          Paint()..color = _style.cursorColor,
        );
        return;
      }
    }

    // An empty root slot yields a zero-height rect; give the caret a sensible
    // em-sized span rooted on that baseline instead of painting nothing.
    final height = rect.height > 0 ? rect.height : _style.fontSize;
    final top = rect.height > 0 ? rect.top : rect.top - height * 0.8;
    final snappedLeft = ((rect.left - width / 2) * dpr).round() / dpr;
    final snappedTop = (top * dpr).round() / dpr;
    final snappedHeight = (height * dpr).round() / dpr;
    canvas.drawRect(
      Rect.fromLTWH(snappedLeft, snappedTop, width, snappedHeight),
      Paint()..color = _style.cursorColor,
    );
  }
}

/// Walks a box tree once, producing the deferred paint plan and hit map.
class _RenderPlanBuilder {
  _RenderPlanBuilder({
    required this.painter,
    required this.fontSize,
    required this.getStyle,
    required this.document,
    required this.refPositions,
    this.getActiveSlot,
  });

  final MathBoxPainter painter;
  final double fontSize;
  final MathRenderStyle Function() getStyle;
  final MathDocument document;
  final Map<SourceRef, MathPosition> refPositions;
  final SourceRef? Function()? getActiveSlot;

  /// Deferred draw operations, in paint order.
  final List<void Function(Canvas)> paintOps = <void Function(Canvas)>[];

  final List<HitBox> _hitBoxes = <HitBox>[];
  final Map<SourceRef, Rect> _placeholderRects = <SourceRef, Rect>{};

  // The smallest box tree frame that carries a source tag, for every
  // tagged span. A structure's real painted extent (including its shell) is
  // recovered from these frames by LayoutHitMap, so no extra tag is added to
  // the lowered tree and all existing source-id sets stay untouched.
  final Map<SourceRef, BoxFrame> _frames = <SourceRef, BoxFrame>{};
  final List<PaintedShape> _paintedShapes = <PaintedShape>[];
  bool _recordPaintedShapes = false;
  BoxFrame? _parentFrame;
  Map<BoxNode, int> _nodeLines = const <BoxNode, int>{};
  Set<BoxNode> _lineContainers = const <BoxNode>{};
  int _currentLine = 0;

  late final LayoutHitMap hitMap;

  /// Traverses [root] once, filling [paintOps] and [hitMap].
  ///
  /// Colours are read through [getStyle] when each op runs, so a colour-only
  /// style change repaints without a layout.
  void build(BoxNode root, {required SoftWrapLayout layout}) {
    _nodeLines = layout.nodeLines;
    // Keys are the actual painted line containers, for both wrapped and
    // explicit raw-line roots. Structure-extent recovery must not climb above
    // one of these containers into another visual line.
    _lineContainers = layout.lines.length > 1
        ? Set<BoxNode>.unmodifiable(_nodeLines.keys)
        : const <BoxNode>{};
    _recordPaintedShapes = false;
    if (layout.lines.length > 1) {
      var lowestBottom = layout.lines.first.rect.bottom;
      for (final line in layout.lines.skip(1)) {
        if (line.rect.top < lowestBottom) {
          _recordPaintedShapes = true;
          break;
        }
        if (line.rect.bottom > lowestBottom) {
          lowestBottom = line.rect.bottom;
        }
      }
    }
    final baselineY = root.height * fontSize;
    _visit(root, 0, baselineY, () => getStyle().color);
    hitMap = LayoutHitMap(
      hitBoxes: List<HitBox>.unmodifiable(_hitBoxes),
      placeholderRects: _placeholderRects,
      rootCaretRect: Rect.fromLTWH(0, baselineY, 0, 0),
      document: document,
      rootBoxRect: Rect.fromLTWH(
        0,
        baselineY - root.height * fontSize,
        root.width * fontSize,
        (root.height + root.depth) * fontSize,
      ),
      frames: _frames,
      paintedShapes: _paintedShapes,
      lines: layout.lines,
      rootLineStarts: layout.rootLineStarts,
    );
  }

  void _visit(
    BoxNode node,
    double x,
    double baselineY,
    Color Function() color, {
    double scale = 1.0,
  }) {
    final previousLine = _currentLine;
    _currentLine = _nodeLines[node] ?? previousLine;
    // Every visited box gets a frame in the side-channel tree. Nested boxes
    // share the parent frame stack, so a tagged span's ancestors are exactly
    // the wrappers that contribute to a structure's painted shell.
    final currentScale = node is SpanNode && node.sizeMultiplier != 1.0
        ? node.sizeMultiplier
        : scale;
    final frame = BoxFrame(
      rect: Rect.fromLTWH(
        x,
        baselineY - node.height * fontSize,
        node.width * fontSize,
        (node.height + node.depth) * fontSize,
      ),
      parent: _parentFrame,
      scale: currentScale,
      line: _currentLine,
      stopStructureClimb: _lineContainers.contains(node),
    );
    _parentFrame = frame;
    switch (node) {
      case GlyphNode():
        if (_recordPaintedShapes) {
          _paintedShapes.add(
            PaintedShape.fillRect(line: _currentLine, rect: frame.rect),
          );
        }
        paintOps.add(
          (canvas) => painter.paintGlyph(canvas, node, x, baselineY, color()),
        );
      case RuleNode():
        if (_recordPaintedShapes) {
          _paintedShapes.addAll(
            painter.ruleHitShapes(node, x, baselineY, line: _currentLine),
          );
        }
        paintOps.add(
          (canvas) => painter.paintRule(canvas, node, x, baselineY, color()),
        );
      case KernNode():
        // A bare kern has no visual; horizontal layout advances x for it.
        break;
      case HBoxNode():
        _visitHorizontal(
          node.children,
          x,
          baselineY,
          color,
          scale: currentScale,
        );
      case SpanNode():
        final own = MathBoxPainter.parseColor(node.color);
        final spanColor = own == null ? color : () => own;
        _recordSpan(node, x, baselineY, frame);
        _visitHorizontal(
          node.children,
          x,
          baselineY,
          spanColor,
          scale: currentScale,
        );
      case VListNode():
        for (final pos in node.positions) {
          _visit(
            pos.box,
            x,
            baselineY + pos.shift * fontSize,
            color,
            scale: currentScale,
          );
        }
      case SvgPathNode():
        if (_recordPaintedShapes) {
          final path = painter.svgHitPath(node, x, baselineY);
          if (path != null) {
            _paintedShapes.add(
              PaintedShape.fillPath(line: _currentLine, path: path),
            );
          }
        }
        paintOps.add(
          (canvas) => painter.paintSvgPath(canvas, node, x, baselineY, color()),
        );
      case EncloseNode():
        if (_recordPaintedShapes) {
          _paintedShapes.addAll(
            painter.encloseHitShapes(node, x, baselineY, line: _currentLine),
          );
        }
        // Decorations, then the child in the same place (upstream z-order).
        paintOps.add(
          (canvas) => painter.paintEncloseDecorations(
            canvas,
            node,
            x,
            baselineY,
            color(),
          ),
        );
        _visit(node.child, x, baselineY, color, scale: currentScale);
      case ImageNode():
        if (_recordPaintedShapes) {
          final rect = painter.imagePaintRect(node, x, baselineY);
          if (rect != null) {
            _paintedShapes.add(
              PaintedShape.strokeRect(
                line: _currentLine,
                rect: rect,
                strokeWidth: 1,
              ),
            );
          }
        }
        paintOps.add(
          (canvas) => painter.paintImage(canvas, node, x, baselineY, color()),
        );
      case TextRunNode():
        if (_recordPaintedShapes) {
          _paintedShapes.add(
            PaintedShape.fillRect(line: _currentLine, rect: frame.rect),
          );
        }
        _recordLetters(node, x, baselineY, frame, color());
        paintOps.add(
          (canvas) => painter.paintTextRun(canvas, node, x, baselineY, color()),
        );
      case _:
        break;
    }
    _parentFrame = frame.parent;
    _currentLine = previousLine;
  }

  void _visitHorizontal(
    List<BoxNode> children,
    double x,
    double baselineY,
    Color Function() color, {
    double scale = 1.0,
  }) {
    var cursor = x;
    for (final child in children) {
      if (child is KernNode) {
        cursor += child.width * fontSize;
        continue;
      }
      _visit(child, cursor, baselineY, color, scale: scale);
      cursor += child.width * fontSize;
    }
  }

  /// Records the rect of every tagged letter in a run of text.
  ///
  /// A run has no span per letter, since the platform shapes it as one string.
  void _recordLetters(
    TextRunNode node,
    double x,
    double baselineY,
    BoxFrame frame,
    Color color,
  ) {
    if (node.sources.isEmpty) return;
    for (final letter in painter.textRunLetters(node, x, color)) {
      final ref = _refOf(letter.sourceId);
      if (ref == null) continue;
      final rect = Rect.fromLTRB(
        letter.left,
        frame.rect.top,
        letter.right,
        frame.rect.bottom,
      );
      _frames[ref] = BoxFrame(
        rect: rect,
        parent: frame,
        scale: frame.scale,
        line: frame.line,
      );
      _hitBoxes.add(
        HitBox(
          rect: rect,
          ref: ref,
          position: refPositions[ref] ?? MathPosition(offset: 0),
          baselineY: baselineY,
          line: frame.line,
          rtl: letter.rtl,
        ),
      );
    }
  }

  /// The source ref in [sourceId], or null for a user-authored `\htmlId` that
  /// is not one of our tags.
  static SourceRef? _refOf(Object sourceId) {
    try {
      return SourceRef.parse(sourceId.toString());
    } on FormatException {
      return null;
    }
  }

  /// Records a tagged span's rect and, for empty slots, its placeholder visual.
  void _recordSpan(SpanNode node, double x, double baselineY, BoxFrame frame) {
    // Reserved markers are layout-only, including malformed reserved ids. They
    // must be discarded before SourceRef.parse and never produce hit geometry.
    if (isSoftWrapMarkerSpan(node)) return;
    final raw = node.sourceId;
    if (raw == null) return;
    final ref = _refOf(raw);
    if (ref == null) return;
    _frames[ref] = frame;

    // A decoded explicit `{}` script lowers to a zero-width tagged group so
    // the render matches KaTeX's dimensions. Give its hit/placeholder rect a
    // minimum visible width without changing the laid-out box.
    final isPlaceholder = ref.isRoot || ref.slotIndex != null;
    final boxWidth = node.width * fontSize;
    final boxHeight = (node.height + node.depth) * fontSize;
    final effectiveScale = node.sizeMultiplier != 1.0
        ? node.sizeMultiplier
        : frame.scale;
    final scriptFontSize = fontSize * effectiveScale;
    final rectWidth = isPlaceholder && boxWidth <= 0
        ? scriptFontSize * 0.5
        : boxWidth;
    final rectHeight = isPlaceholder && boxHeight <= 0
        ? scriptFontSize * 0.7
        : boxHeight;
    final rectTop = isPlaceholder && boxHeight <= 0
        ? baselineY - rectHeight
        : baselineY - node.height * fontSize;
    final rect = Rect.fromLTWH(x, rectTop, rectWidth, rectHeight);
    final position = refPositions[ref] ?? MathPosition(offset: 0);
    _hitBoxes.add(
      HitBox(
        rect: rect,
        ref: ref,
        position: position,
        baselineY: baselineY,
        line: frame.line,
      ),
    );
    if (isPlaceholder) {
      _placeholderRects[ref] = rect;
      if (!ref.isRoot) {
        paintOps.add((canvas) => _paintPlaceholder(canvas, rect, ref));
      }
    }
  }

  void _paintPlaceholder(Canvas canvas, Rect rect, SourceRef ref) {
    final style = getStyle();
    final isActive = getActiveSlot?.call() == ref;
    final radius = const Radius.circular(2);
    final rr = RRect.fromRectAndRadius(rect, radius);
    final fillColor = isActive
        ? style.cursorColor.withValues(alpha: 0.12)
        : style.placeholderColor;
    final borderColor = isActive
        ? style.cursorColor
        : style.placeholderBorderColor;
    canvas
      ..drawRRect(
        rr,
        Paint()
          ..color = fillColor
          ..style = PaintingStyle.fill,
      )
      ..drawRRect(
        rr,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = style.placeholderBorderWidth,
      );
  }
}

/// Builds the source-tag → caret-position lookup by walking the immutable AST.
///
/// An atom's caret position is just before it in its slot; an empty slot's
/// position is the start of that slot; the empty root slot is position zero.
Map<SourceRef, MathPosition> _refPositionsFor(MathDocument document) {
  final result = <SourceRef, MathPosition>{};

  void walk(
    MathSlot slot,
    List<SlotSegment> path, {
    String? ownerId,
    int? ownerSlotIndex,
  }) {
    if (slot.isEmpty) {
      if (ownerId != null && ownerSlotIndex != null) {
        result[SourceRef.slot(ownerId, ownerSlotIndex)] = MathPosition(
          slotPath: path,
          offset: 0,
        );
      }
      return;
    }
    for (var i = 0; i < slot.children.length; i++) {
      final child = slot.children[i];
      result[SourceRef.atom(child.id)] = MathPosition(
        slotPath: path,
        offset: i,
      );
      final childSlots = child.slots;
      for (var s = 0; s < childSlots.length; s++) {
        walk(
          childSlots[s],
          <SlotSegment>[...path, SlotSegment(child.id, s)],
          ownerId: child.id,
          ownerSlotIndex: s,
        );
      }
    }
  }

  if (document.root.isEmpty) {
    result[SourceRef.root] = MathPosition(offset: 0);
  } else {
    walk(document.root, const <SlotSegment>[]);
  }
  return result;
}
