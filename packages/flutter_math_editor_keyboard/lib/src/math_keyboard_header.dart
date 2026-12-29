/// The bar above the keys: the search, undo and
/// redo, an optional device-keyboard switch, the options and an optional
/// dismiss button.
///
/// A layout whose tabs can't all be reached with keys also gets symbolic tabs
/// here, styled as pills with a sliding selected tint.
///
/// The whole strip is a transparent `Material` with its own `DefaultTextStyle`:
/// without a Material ancestor Flutter draws yellow debug underlines under the
/// tab labels. Each tab is one `Semantics(button, selected, label,
/// excludeSemantics)` node, as are the utility buttons, so the widget test can
/// count exactly one node per control.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, InkWell, Material, MaterialType, Theme, Tooltip;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;

import 'math_key_config.dart' show MathKeyboardTab;
import 'math_keyboard_metrics.dart' show FontWeightValue, MathKeyboardMetrics;
import 'math_key_role_styles.dart' show MathKeyRoleStyles;

/// The header strip above the scrolling key grid.
class MathKeyboardHeader extends StatefulWidget {
  /// Creates a header for [tabs], which are empty when keys show every tab.
  ///
  /// [names] are the resolved engine layer names (in tab order) and
  /// [currentLayerName] selects the active tab. [onTabTap] receives the tab
  /// index. Utility buttons appear when [showUndoRedo] or [showDismissButton]
  /// is true; when neither the tabs nor the utilities are visible the widget
  /// collapses to zero height.
  const MathKeyboardHeader({
    super.key,
    required this.controller,
    required this.tabs,
    required this.names,
    required this.currentLayerName,
    required this.onTabTap,
    required this.styles,
    required this.sf,
    required this.height,
    this.showUndoRedo = true,
    this.showDismissButton = false,
    this.onDismiss,
    this.onSwitchToDeviceKeyboard,
    this.onSearch,
    this.onTextKeyboard,
    this.isTextKeyboardShown = false,
    this.onOptions,
  });

  /// The field controller; supplies undo/redo state and actions.
  final MathEditingController controller;

  /// Tabs, in the same order as [names].
  final List<MathKeyboardTab> tabs;

  /// Engine layer names, used to find the selected tab.
  final List<String> names;

  /// Currently active engine layer name.
  final String currentLayerName;

  /// Called with the index of the tapped tab.
  final ValueChanged<int> onTabTap;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// Width scale `sf` (the only multiplier for declared text sizes).
  final double sf;

  /// Total header height, already `40·g·sf`.
  final double height;

  /// Whether undo and redo are shown.
  final bool showUndoRedo;

  /// Whether the dismiss button is shown (the host decides).
  final bool showDismissButton;

  /// Invoked by the dismiss button.
  final VoidCallback? onDismiss;

  /// Invoked by the device-keyboard switch button, which is hidden when null.
  final VoidCallback? onSwitchToDeviceKeyboard;

  /// Opens the search, which is hidden when null.
  final VoidCallback? onSearch;

  /// Shows the regular keyboard; the `Aa` tab after [tabs] is hidden when null.
  final VoidCallback? onTextKeyboard;

  /// Whether the regular keyboard is showing, so no tab of [tabs] is selected.
  final bool isTextKeyboardShown;

  /// Opens the keyboard's options, by its button or, where tabs leave no room
  /// for one, by holding the device-keyboard button. Hidden when null.
  final VoidCallback? onOptions;

  @override
  State<MathKeyboardHeader> createState() => _MathKeyboardHeaderState();
}

class _MathKeyboardHeaderState extends State<MathKeyboardHeader> {
  final Map<int, GlobalKey> _tabKeys = <int, GlobalKey>{};

  GlobalKey _tabKey(int index) => _tabKeys.putIfAbsent(
    index,
    () => GlobalKey(debugLabel: 'math-tab-$index'),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealActiveTab());
  }

  @override
  void didUpdateWidget(covariant MathKeyboardHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentLayerName != widget.currentLayerName ||
        oldWidget.height != widget.height ||
        oldWidget.sf != widget.sf ||
        oldWidget.showUndoRedo != widget.showUndoRedo ||
        oldWidget.showDismissButton != widget.showDismissButton ||
        !identical(oldWidget.tabs, widget.tabs)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealActiveTab());
    }
  }

  double? _lastStripWidth;
  double? _lastHorizontalInset;

  void _revealAfterLayoutChange(double width, double horizontalInset) {
    if (_lastStripWidth == width && _lastHorizontalInset == horizontalInset) {
      return;
    }
    _lastStripWidth = width;
    _lastHorizontalInset = horizontalInset;
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealActiveTab());
  }

  void _revealActiveTab() {
    if (!mounted || widget.tabs.length < 2) return;
    final index = widget.names.indexOf(widget.currentLayerName);
    if (index >= 0) _revealTab(index);
  }

  void _revealTab(int index) {
    final target = _tabKeys[index]?.currentContext;
    final scrollable = target == null ? null : Scrollable.maybeOf(target);
    if (target == null || scrollable == null) return;

    final targetBox = target.findRenderObject();
    final viewportBox = scrollable.context.findRenderObject();
    if (targetBox is! RenderBox || viewportBox is! RenderBox) return;
    final targetRect = targetBox.localToGlobal(Offset.zero) & targetBox.size;
    final viewportRect =
        viewportBox.localToGlobal(Offset.zero) & viewportBox.size;
    if (targetRect.left >= viewportRect.left - 0.5 &&
        targetRect.right <= viewportRect.right + 0.5) {
      return;
    }
    Scrollable.ensureVisible(
      target,
      alignment: 0.5,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = MathEditorPalette.of(context);
    final tabs = widget.tabs;
    final names = widget.names;
    final currentLayerName = widget.currentLayerName;
    final sf = widget.sf;
    final height = widget.height;
    final styles = widget.styles;
    final controller = widget.controller;
    final showUndoRedo = widget.showUndoRedo;
    final showDismissButton = widget.showDismissButton;
    final onDismiss = widget.onDismiss;
    final onSwitchToDeviceKeyboard = widget.onSwitchToDeviceKeyboard;
    final onSearch = widget.onSearch;
    final showTabs = tabs.length > 1;
    if (!showTabs &&
        !widget.showUndoRedo &&
        !widget.showDismissButton &&
        onSwitchToDeviceKeyboard == null &&
        onSearch == null) {
      return const SizedBox.shrink();
    }
    final fontSize = MathKeyboardMetrics.textFontSize(
      MathKeyboardMetrics.tabLabelSize,
      sf: sf,
    );
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    // Compute edge-to-edge tab widths (~12 dp horizontal padding around the label,
    // minimum 44 dp hit target width).
    final tabWidths = _computeTabWidths(context, fontSize);

    // No math tab is active while the regular keyboard shows; its own tab is,
    // when the layout has no key for it.
    var activeIndex = names.indexOf(currentLayerName);
    if (activeIndex < 0 && !widget.isTextKeyboardShown) activeIndex = 0;

    var activeStart = 0.0;
    for (var i = 0; i < activeIndex && i < tabWidths.length; i++) {
      activeStart += tabWidths[i];
    }
    final activeWidth = activeIndex >= 0 && activeIndex < tabWidths.length
        ? tabWidths[activeIndex]
        : 0.0;

    final horizontalInset =
        MediaQuery.paddingOf(context).left +
        MediaQuery.paddingOf(context).right;
    return LayoutBuilder(
      builder: (context, constraints) {
        _revealAfterLayoutChange(constraints.maxWidth, horizontalInset);
        // One 40 dp strip holds the search and the utilities. Tabs take the
        // place of the search box, which then is a button like the others.
        final utilitySize = math.max(40.0, height);
        final tabsWidth = tabWidths.fold<double>(0, (sum, w) => sum + w);
        final otherUtilities =
            (showUndoRedo ? 2 : 0) +
            (showDismissButton ? 1 : 0) +
            (onSwitchToDeviceKeyboard != null ? 1 : 0);
        final onTextKeyboard = showTabs ? widget.onTextKeyboard : null;
        final textTabWidth = onTextKeyboard == null ? 0.0 : 48.0;
        final onOptions = widget.onOptions;
        // Beside tabs the least needed actions drop out first: phones then
        // reach the options by holding the device-keyboard button.
        final room =
            constraints.maxWidth -
            tabsWidth -
            textTabWidth -
            otherUtilities * utilitySize;
        final showOptionsAction =
            onOptions != null && (!showTabs || room >= utilitySize);
        final showSearchAction =
            showTabs &&
            onSearch != null &&
            room >= (showOptionsAction ? 2 : 1) * utilitySize;
        return Material(
          type: MaterialType.transparency,
          child: DefaultTextStyle(
            style: (Theme.of(context).textTheme.labelLarge ?? const TextStyle())
                .copyWith(
                  color: palette.onSurface,
                  fontSize: fontSize,
                  fontWeight: _weight(MathKeyboardMetrics.tabLabelWeight),
                ),
            child: SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (showTabs)
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Stack(
                          children: <Widget>[
                            // The selected pill paints behind the labels. The
                            // outer box keeps the tab's full rect (the old
                            // underline contract); the visible pill is inset.
                            AnimatedPositionedDirectional(
                              duration: disableAnimations
                                  ? Duration.zero
                                  : const Duration(milliseconds: 250),
                              curve: Curves.easeInOutCubic,
                              start: activeStart,
                              width: activeWidth,
                              top: 0,
                              bottom: 0,
                              child: IgnorePointer(
                                child: SizedBox.expand(
                                  key: const ValueKey<String>(
                                    'math-tab-indicator',
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 4,
                                    ),
                                    child: DecoratedBox(
                                      key: const ValueKey<String>(
                                        'math-tab-indicator-bar',
                                      ),
                                      decoration: ShapeDecoration(
                                        color: _selectedTabFill(styles),
                                        shape: const StadiumBorder(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                for (var i = 0; i < tabs.length; i++)
                                  _buildTab(
                                    context,
                                    i,
                                    fontSize,
                                    palette,
                                    tabWidths[i],
                                    _tabKey(i),
                                  ),
                                if (onTextKeyboard != null)
                                  _buildTextTab(
                                    context,
                                    fontSize,
                                    palette,
                                    textTabWidth,
                                    onTextKeyboard,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (onSearch != null)
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: 320,
                            minHeight: height,
                          ),
                          child: _SearchBox(
                            key: const ValueKey<String>('math-keyboard-search'),
                            onTap: onSearch,
                            styles: styles,
                          ),
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  if (showUndoRedo ||
                      showDismissButton ||
                      onSwitchToDeviceKeyboard != null ||
                      showOptionsAction ||
                      showSearchAction)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (showSearchAction)
                          _wrapTooltip(
                            context,
                            message: 'Search',
                            child: _buildUtility(
                              key: const ValueKey<String>(
                                'math-keyboard-search',
                              ),
                              icon: Icons.search,
                              label: _searchLabel,
                              enabled: true,
                              onTap: onSearch,
                            ),
                          ),
                        if (onSwitchToDeviceKeyboard != null)
                          _wrapTooltip(
                            context,
                            message: 'Use device keyboard',
                            child: _buildUtility(
                              key: const ValueKey<String>(
                                'math-keyboard-device',
                              ),
                              icon: Icons.keyboard,
                              label: 'Use device keyboard',
                              enabled: true,
                              onTap: onSwitchToDeviceKeyboard,
                              // The options have their own button where
                              // there is room for one.
                              onLongPress: showOptionsAction ? null : onOptions,
                            ),
                          ),
                        if (showOptionsAction)
                          _wrapTooltip(
                            context,
                            message: 'Keyboard options',
                            child: _buildUtility(
                              key: const ValueKey<String>(
                                'math-keyboard-options',
                              ),
                              icon: Icons.tune,
                              label: 'Keyboard options',
                              enabled: true,
                              onTap: onOptions,
                            ),
                          ),
                        if (showUndoRedo) ...<Widget>[
                          _wrapTooltip(
                            context,
                            message: 'Undo',
                            child: _buildUtility(
                              key: const ValueKey<String>('math-keyboard-undo'),
                              icon: Icons.undo,
                              label: 'Undo',
                              enabled: controller.canUndo,
                              onTap: controller.undo,
                            ),
                          ),
                          _wrapTooltip(
                            context,
                            message: 'Redo',
                            child: _buildUtility(
                              key: const ValueKey<String>('math-keyboard-redo'),
                              icon: Icons.redo,
                              label: 'Redo',
                              enabled: controller.canRedo,
                              onTap: controller.redo,
                            ),
                          ),
                        ],
                        if (showDismissButton)
                          _wrapTooltip(
                            context,
                            message: 'Dismiss keyboard',
                            child: _buildUtility(
                              key: const ValueKey<String>(
                                'math-keyboard-dismiss',
                              ),
                              icon: Icons.keyboard_hide,
                              label: 'Dismiss keyboard',
                              enabled: true,
                              onTap: onDismiss ?? () {},
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Calculates the edge-to-edge width of each tab: ~10 dp horizontal padding
  /// around the label with a 48 dp minimum hit target width.
  List<double> _computeTabWidths(BuildContext context, double fontSize) {
    final direction = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final measureStyle =
        (Theme.of(context).textTheme.labelLarge ?? const TextStyle()).copyWith(
          fontSize: fontSize,
          fontWeight: _weight(MathKeyboardMetrics.selectedTabLabelWeight),
        );
    final widths = <double>[];
    for (final tab in widget.tabs) {
      final textPainter = TextPainter(
        text: TextSpan(text: tab.label, style: measureStyle),
        textDirection: direction,
        textScaler: textScaler,
      )..layout();
      final labelWidth = textPainter.width;
      textPainter.dispose();
      widths.add(math.max<double>(48, (labelWidth + 20.0).ceilToDouble()));
    }
    return widths;
  }

  /// Builds one tab: a single semantics node covering the full header height
  /// tap area, with smooth label colour/weight animation.
  Widget _buildTab(
    BuildContext context,
    int index,
    double fontSize,
    MathEditorPalette palette,
    double tabWidth,
    GlobalKey tabKey,
  ) {
    final tab = widget.tabs[index];
    final selected = widget.names[index] == widget.currentLayerName;
    final visualLabel = tab.label;
    final spokenLabel = tab.semanticLabel ?? tab.label;
    final style = (Theme.of(context).textTheme.labelLarge ?? const TextStyle())
        .copyWith(
          fontSize: fontSize,
          fontWeight: _weight(
            selected
                ? MathKeyboardMetrics.selectedTabLabelWeight
                : MathKeyboardMetrics.tabLabelWeight,
          ),
          color: selected
              ? widget.styles.selectedTabColor
              : palette.onSurfaceVariant,
        );
    final target = _HeaderTab(
      key: tabKey,
      label: visualLabel,
      style: style,
      width: tabWidth,
      height: widget.height,
      styles: widget.styles,
      selected: selected,
      onTap: () => widget.onTabTap(index),
      onFocused: () => _revealTab(index),
    );
    return Semantics(
      key: ValueKey<String>('math-tab-${tab.id ?? '$index'}'),
      button: true,
      selected: selected,
      label: spokenLabel,
      onTap: () => widget.onTabTap(index),
      excludeSemantics: true,
      child: spokenLabel == visualLabel
          ? target
          : _wrapTooltip(context, message: spokenLabel, child: target),
    );
  }

  /// The tab of the regular keyboard, for layouts without a key for it.
  Widget _buildTextTab(
    BuildContext context,
    double fontSize,
    MathEditorPalette palette,
    double width,
    VoidCallback onTap,
  ) {
    final selected = widget.isTextKeyboardShown;
    return Semantics(
      key: const ValueKey<String>('math-tab-text'),
      button: true,
      selected: selected,
      label: 'Text keyboard',
      onTap: onTap,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: selected ? _selectedTabFill(widget.styles) : null,
          shape: const StadiumBorder(),
        ),
        child: _HeaderTab(
          label: 'Aa',
          style: (Theme.of(context).textTheme.labelLarge ?? const TextStyle())
              .copyWith(
                fontSize: fontSize,
                fontWeight: _weight(MathKeyboardMetrics.tabLabelWeight),
                color: selected
                    ? widget.styles.selectedTabColor
                    : palette.onSurfaceVariant,
              ),
          width: width,
          height: widget.height,
          styles: widget.styles,
          selected: selected,
          onTap: onTap,
          onFocused: () {},
        ),
      ),
    );
  }

  /// An undo/redo/dismiss target with >= 40 dp dimensions and a 22 dp icon.
  Widget _buildUtility({
    required Key key,
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return _HeaderUtility(
      key: key,
      onLongPress: onLongPress,
      icon: icon,
      label: label,
      enabled: enabled,
      onTap: onTap,
      styles: widget.styles,
      sf: widget.sf,
      height: widget.height,
    );
  }
}

const String _searchLabel = 'Search functions and symbols';

/// Looks like a search box and opens the search.
class _SearchBox extends StatelessWidget {
  const _SearchBox({super.key, required this.onTap, required this.styles});

  final VoidCallback onTap;
  final MathKeyRoleStyles styles;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: _searchLabel,
    onTap: onTap,
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
      child: Material(
        color: styles.neutral.fill,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: <Widget>[
                Icon(Icons.search, size: 20, color: styles.captionColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Search',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        (Theme.of(context).textTheme.labelLarge ??
                                const TextStyle())
                            .copyWith(color: styles.captionColor),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// One tab target with pointer, touch and keyboard feedback.
class _HeaderTab extends StatefulWidget {
  const _HeaderTab({
    super.key,
    required this.label,
    required this.style,
    required this.width,
    required this.height,
    required this.styles,
    required this.selected,
    required this.onTap,
    required this.onFocused,
  });

  final String label;
  final TextStyle style;
  final double width;
  final double height;
  final MathKeyRoleStyles styles;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onFocused;

  @override
  State<_HeaderTab> createState() => _HeaderTabState();
}

class _HeaderTabState extends State<_HeaderTab> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'math-keyboard-tab');
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    // The selected pill is painted by the header behind this tab; a hover or
    // press tints that pill instead of covering it with an opaque box.
    final selectedFill = _selectedTabFill(widget.styles);
    final Color? background;
    if (_pressed) {
      background = widget.selected
          ? Color.alphaBlend(
              widget.styles.headerUtilityColor.withValues(alpha: 0.12),
              selectedFill,
            )
          : widget.styles.headerUtilityPressed;
    } else if (_hovered) {
      background = widget.selected
          ? Color.alphaBlend(
              widget.styles.headerUtilityColor.withValues(alpha: 0.08),
              selectedFill,
            )
          : widget.styles.headerUtilityHover;
    } else {
      background = null;
    }
    return Focus(
      focusNode: _focusNode,
      onFocusChange: (value) {
        setState(() => _focused = value);
        if (value) {
          widget.onFocused();
        } else {
          _setPressed(false);
        }
      },
      onKeyEvent: (node, event) {
        final isSelect =
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.space;
        if (!isSelect) return KeyEventResult.ignored;
        if (event is KeyUpEvent) {
          _setPressed(false);
          widget.onTap();
          return KeyEventResult.handled;
        }
        _setPressed(true);
        return KeyEventResult.handled;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: widget.onTap,
          // The hit target stays the whole tab cell; only the visible pill is
          // inset, matching the engine toolbar's stadium buttons.
          child: SizedBox(
            width: widget.width,
            height: widget.height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: AnimatedContainer(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: background,
                  shape: StadiumBorder(
                    side: _focused
                        ? BorderSide(
                            color: widget.styles.focusRingColor,
                            width: widget.styles.focusRingWidth,
                          )
                        : BorderSide.none,
                  ),
                ),
                child: AnimatedDefaultTextStyle(
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 250),
                  curve: Curves.easeInOutCubic,
                  style: widget.style,
                  child: Text(
                    widget.label,
                    textAlign: TextAlign.center,
                    style: widget.style,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One header action with pointer, touch and keyboard feedback.
class _HeaderUtility extends StatefulWidget {
  const _HeaderUtility({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    required this.styles,
    required this.sf,
    required this.height,
    this.onLongPress,
  });

  /// A second action on a long press. Dots under the icon announce it, as on
  /// the keys.
  final VoidCallback? onLongPress;
  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final MathKeyRoleStyles styles;
  final double sf;
  final double height;

  @override
  State<_HeaderUtility> createState() => _HeaderUtilityState();
}

class _HeaderUtilityState extends State<_HeaderUtility> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'math-keyboard-utility');
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final targetSize = math.max(40.0, widget.height);
    final background = _pressed
        ? widget.styles.headerUtilityPressed
        : _hovered
        ? widget.styles.headerUtilityHover
        : null;
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.label,
      onTap: widget.enabled ? widget.onTap : null,
      onLongPress: widget.onLongPress,
      excludeSemantics: true,
      child: Focus(
        focusNode: _focusNode,
        canRequestFocus: widget.enabled,
        skipTraversal: !widget.enabled,
        onFocusChange: (value) {
          setState(() => _focused = value);
          if (!value) _setPressed(false);
        },
        onKeyEvent: (node, event) {
          final isSelect =
              event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.space;
          if (!isSelect || !widget.enabled) return KeyEventResult.ignored;
          if (event is KeyUpEvent) {
            _setPressed(false);
            widget.onTap();
            return KeyEventResult.handled;
          }
          _setPressed(true);
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.forbidden,
          onEnter: (_) => _setHovered(widget.enabled),
          onExit: (_) => _setHovered(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _setPressed(widget.enabled),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            onTap: widget.enabled ? widget.onTap : null,
            onLongPress: widget.onLongPress,
            child: AnimatedContainer(
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              width: targetSize,
              height: targetSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                shape: BoxShape.circle,
                border: _focused
                    ? Border.fromBorderSide(
                        BorderSide(
                          color: widget.styles.focusRingColor,
                          width: widget.styles.focusRingWidth,
                        ),
                      )
                    : null,
              ),
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: <Widget>[
                  Icon(
                    widget.icon,
                    size: MathKeyboardMetrics.textFontSize(
                      MathKeyboardMetrics.iconSize,
                      sf: widget.sf,
                    ),
                    applyTextScaling: true,
                    color: widget.enabled
                        ? widget.styles.headerUtilityColor
                        : widget.styles.disabledForeground,
                  ),
                  if (widget.onLongPress != null)
                    Positioned(
                      bottom: -5 * widget.sf,
                      child: Row(
                        key: const ValueKey<String>('math-utility-more-hint'),
                        mainAxisSize: MainAxisSize.min,
                        spacing: 2 * widget.sf,
                        children: <Widget>[
                          for (var i = 0; i < 3; i++)
                            Container(
                              width: 3 * widget.sf,
                              height: 3 * widget.sf,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: widget.styles.hintColor,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _wrapTooltip(
  BuildContext context, {
  required String message,
  required Widget child,
}) {
  if (Overlay.maybeOf(context) == null) {
    return child;
  }
  return Tooltip(message: message, excludeFromSemantics: true, child: child);
}

/// The selected tab's pill fill: the accent tinted over the keyboard.
///
/// Mirrors the engine toolbar's `primaryKeyColor` at 18% alpha, resolved from
/// our own role styles so a custom `MathKeyboardThemeData` still applies.
Color _selectedTabFill(MathKeyRoleStyles styles) => Color.alphaBlend(
  styles.selectedTabColor.withValues(alpha: 0.18),
  styles.keyboardBackground,
);

FontWeight _weight(FontWeightValue value) => switch (value) {
  FontWeightValue.w400 => FontWeight.w400,
  FontWeightValue.w500 => FontWeight.w500,
  FontWeightValue.w600 => FontWeight.w600,
  FontWeightValue.w700 => FontWeight.w700,
};
