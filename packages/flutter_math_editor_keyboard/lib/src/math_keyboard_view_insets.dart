/// A host that shows the virtual keyboard for focused math fields.
///
/// Place [MathKeyboardViewInsets] above the app's `Scaffold`. When a
/// descendant `MathField` whose effective keyboard type is `custom` gains
/// focus, the host slides a [MathKeyboard] in from the bottom, measures its
/// height, and adds that height to [MediaQueryData.viewInsets.bottom] for its
/// child. The `Scaffold` body then resizes so it is never covered.
///
/// The host owns the show/hide motion: a 250 ms
/// `easeOutCubic` slide in and a 200 ms `easeInCubic` slide out. The keyboard
/// stays mounted until the exit finishes, and the published inset follows the
/// eased animation value rather than jumping to the full height on the first
/// frame. The background is painted into `MediaQuery.padding.bottom` while the
/// keys stay above the system gesture area.
library;

import 'dart:async' show scheduleMicrotask;
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons, Material, Theme;
import 'package:math_editor_core/math_editor_core.dart'
    show MathDecimalSeparator;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show
        MathEditingController,
        MathKeyboardInput,
        MathKeyboardType,
        MathTemplate,
        MathTemplateCatalog;
import 'package:flutter_math_editor/editor_internals.dart'
    show
        MathKeyboardFieldPort,
        MathKeyboardFieldScope,
        MathKeyboardHostPort,
        MathKeyboardHostScope,
        MathKeyboardOccupancy,
        kNoMathKeyboardHostMessage,
        MathEditorPalette;

import 'math_key_config.dart' show MathKeyboardLayout;
import 'math_key_role_styles.dart' show MathKeyRoleStyles;
import 'math_keyboard.dart' show MathKeyboard;
import 'math_keyboard_panels.dart'
    show KeyboardPanels, KeyboardPanelsScope, MathKeyboardPanel;
import 'math_keyboard_preferences.dart'
    show MathKeyboardOption, MathKeyboardPreferences;
import 'math_template_picker.dart' show MathTemplatePicker;

// The occupancy scope and type resolver live in `flutter_math_editor`'s
// foundation seam and are imported from its `editor_internals.dart` entrypoint.

/// Hosts the virtual math keyboard for descendant math fields.
///
/// Insert this widget above a `Scaffold`, typically as the `home` of a
/// `MaterialApp`. The host listens to primary-focus changes, so no cooperation
/// from individual fields is needed beyond their existing `FocusNode`s.
class MathKeyboardViewInsets extends StatefulWidget {
  /// Creates a host around [child].
  const MathKeyboardViewInsets({
    super.key,
    required this.child,
    this.layout,
    this.showUndoRedo = true,
    this.showDismissButton = true,
    this.allowDeviceKeyboard = true,
    this.showSearch = true,
    this.templateCatalog,
    this.recentFormulas = const <String>[],
    this.hiddenOptions = const <MathKeyboardOption>{},
    this.decimalSeparator,
    this.allowTextKeyboard = true,
    this.textLocales,
    this.preferences = const MathKeyboardPreferences(),
    this.onPreferencesChanged,
  });

  /// The widget tree that receives the enlarged `viewInsets.bottom`.
  ///
  /// In practice this is a `Scaffold` or a widget containing one.
  final Widget child;

  /// Keyboard tabs to display; `null` selects the standard preset.
  ///
  /// Nullable (rather than a const default) because presets hold closures and
  /// therefore cannot be compile-time constants.
  final MathKeyboardLayout? layout;

  /// Whether the hosted keyboard shows undo and redo in its header.
  ///
  /// Defaults to true and is forwarded to [MathKeyboard.showUndoRedo].
  final bool showUndoRedo;

  /// Whether the hosted keyboard shows its dismiss button.
  ///
  /// Defaults to true. Dismissing unfocuses the primary focus; the host then
  /// runs its exit animation and removes the keyboard when it completes.
  final bool showDismissButton;

  /// Whether the hosted keyboard offers a switch to the device keyboard.
  ///
  /// Defaults to true: the header shows a button that hands math fields to the
  /// OS keyboard, with a strip above it to come back. Like a phone's own
  /// keyboard switch, the choice stays for the next field; it is kept in
  /// [MathKeyboardPreferences.useDeviceKeyboard]. Set false to hide that button
  /// and keep the math keyboard as the only one.
  final bool allowDeviceKeyboard;

  /// Whether the hosted keyboard has a search over functions, structures and
  /// symbols. Forwarded to [MathKeyboard.showSearch].
  final bool showSearch;

  /// What the search and the template picker find; null selects
  /// [MathTemplateCatalog.standard].
  final MathTemplateCatalog? templateCatalog;

  /// Past formulas to offer in the search, as LaTeX, the newest first.
  ///
  /// Forwarded to [MathKeyboard.recentFormulas]: the app decides whether it
  /// keeps any.
  final List<String> recentFormulas;

  /// What the options panel leaves out. Forwarded to
  /// [MathKeyboard.hiddenOptions].
  final Set<MathKeyboardOption> hiddenOptions;

  /// The decimal separator drawn on the hosted keyboard's decimal key.
  ///
  /// Forwarded to [MathKeyboard.decimalSeparator]; null follows the ambient
  /// locale. The key still types the canonical dot.
  final MathDecimalSeparator? decimalSeparator;

  /// Whether the hosted keyboard has a regular keyboard for words built in.
  ///
  /// Forwarded to [MathKeyboard.allowTextKeyboard]. It doesn't affect the
  /// device keyboard, which [allowDeviceKeyboard] controls.
  final bool allowTextKeyboard;

  /// The languages of the regular keyboard, best first.
  ///
  /// Forwarded to [MathKeyboard.textLocales]; null offers the languages of the
  /// device.
  final List<Locale>? textLocales;

  /// What the person chose on the keyboard, to start from.
  ///
  /// The host keeps the current choices itself. A different value here
  /// replaces them, so an app may pass the value it saved last or keep it in
  /// its own state.
  final MathKeyboardPreferences preferences;

  /// Called when the person changes one of the preferences, to save them.
  final ValueChanged<MathKeyboardPreferences>? onPreferencesChanged;

  /// The host above [context], or null when there is none.
  ///
  /// Callers that treat a missing host as a configuration error should use
  /// [of] instead, which asserts with a fix-it message in debug builds.
  static MathKeyboardHost? maybeOf(BuildContext context) {
    final host = MathKeyboardHostScope.maybeOf(context);
    return host is MathKeyboardViewInsetsState ? host.handle : null;
  }

  /// The host above [context], asserting in debug builds when there is none.
  ///
  /// The assertion carries a fix-it message for the missing wrapper.
  static MathKeyboardHost of(BuildContext context) {
    final host = maybeOf(context);
    assert(host != null, kNoMathKeyboardHostMessage);
    return host!;
  }

  @override
  MathKeyboardViewInsetsState createState() => MathKeyboardViewInsetsState();
}

/// What an app can ask of the keyboard host above a field.
///
/// Get it with [MathKeyboardViewInsets.of]. It stays valid while the host is
/// mounted, and does nothing after that.
final class MathKeyboardHost {
  MathKeyboardHost._(this._state);

  final MathKeyboardViewInsetsState _state;

  /// Whether the search or the template picker is open.
  bool get isTemplatePickerOpen => _state.isTemplatePickerOpen;

  /// Recent template ids, most recent first (at most eight).
  List<String> get recentTemplateIds => _state.recentTemplateIds;

  /// Opens the search of the keyboard at [group], or at its top.
  ///
  /// It is the search of the keyboard's header and of a long press on a
  /// structure key. While the device keyboard types, or the hosted keyboard has
  /// no search, a [MathTemplatePicker] opens over the field instead. Does
  /// nothing when no math field has focus.
  void openTemplatePicker({String? group}) =>
      _state.openTemplatePicker(group: group);

  /// Closes the search, or the template picker and returns focus to the field.
  void closeTemplatePicker() => _state.closeTemplatePicker();

  /// What the person chose on the keyboard, as it is now.
  MathKeyboardPreferences get preferences => _state.preferences;

  /// Changes a choice as if the person made it on the keyboard.
  ///
  /// With [MathKeyboardPreferences.useDeviceKeyboard] an app can offer the
  /// switch to the phone's own keyboard, such as Gboard, in its own settings.
  /// [MathKeyboardViewInsets.onPreferencesChanged] reports the change.
  set preferences(MathKeyboardPreferences value) =>
      _state.changePreferences(value);
}

/// State for [MathKeyboardViewInsets]; apps use [MathKeyboardHost].
class MathKeyboardViewInsetsState extends State<MathKeyboardViewInsets>
    with TickerProviderStateMixin
    implements MathKeyboardHostPort {
  static const Duration _showDuration = Duration(milliseconds: 250);
  static const Duration _hideDuration = Duration(milliseconds: 200);

  MathEditingController? _controller;
  VoidCallback? _onSubmit;
  MathKeyboardInput? _keyboardInput;
  Object? _tapRegionGroupId;
  // The focused field of this host.
  MathKeyboardFieldPort? _activePort;
  late MathKeyboardPreferences _preferences = widget.preferences;
  bool _visible = false;
  double _keyboardHeight = 0.0;
  late final AnimationController _slideController;

  /// Eased 0..1 progress; 0 is fully hidden, 1 fully shown.
  ///
  /// Both the slide and the reported inset read from this value, so the
  /// Scaffold body follows the keyboard instead of jumping to full height.
  late final CurvedAnimation _progress;
  late final Animation<Offset> _slide;
  late final VoidCallback _onSlideTick;
  late final AnimationStatusListener _onSlideStatus;

  /// Non-animation geometry changes (a newly measured height, padding changes)
  /// merged with the slide so popover consumers can follow every frame.
  late final _GeometryChanges _geometryChanges;
  late final Listenable _geometry;

  // --- Template picker ---------------------------------------------
  bool _templatePickerOpen = false;
  String? _templatePickerGroup;
  MathEditingController? _templatePickerController;
  FocusNode? _focusBeforeTemplatePicker;
  double _templatePickerAnchor = 0;
  final KeyboardPanels _panels = KeyboardPanels();

  /// The side of this host that apps see.
  late final MathKeyboardHost handle = MathKeyboardHost._(this);

  /// What the person chose on the keyboard, as it is now.
  MathKeyboardPreferences get preferences => _preferences;

  bool get _usesDeviceKeyboard =>
      widget.allowDeviceKeyboard && _preferences.useDeviceKeyboard;

  /// The focused field, while the device keyboard types into it.
  MathKeyboardFieldPort? get _deviceKeyboardField {
    final port = _activePort;
    return port != null &&
            port.isEditingEnabled &&
            isDeviceKeyboardForcedFor(port)
        ? port
        : null;
  }

  /// Applies and reports a changed choice, wherever it was made.
  void changePreferences(MathKeyboardPreferences next) {
    if (!mounted || next == _preferences) return;
    final usedDeviceKeyboard = _usesDeviceKeyboard;
    setState(() => _preferences = next);
    widget.onPreferencesChanged?.call(next);
    if (usedDeviceKeyboard != _usesDeviceKeyboard) {
      // The field attaches again: `system` is the only kind that raises the
      // device keyboard, and `custom` closes it.
      _activePort?.syncKeyboardMode();
      _syncFromPrimaryFocus(FocusManager.instance.primaryFocus);
    }
  }

  /// Whether the search or the template picker shows.
  bool get isTemplatePickerOpen =>
      _templatePickerOpen || _panels.open == MathKeyboardPanel.search;

  /// Recent template ids, most recent first (at most eight).
  List<String> get recentTemplateIds => _panels.recentIds;

  /// Opens the keyboard's search, or a picker where it has none.
  ///
  /// It is a no-op when no math field controller is available.
  void openTemplatePicker({String? group}) {
    if (!mounted) return;
    if (widget.showSearch && _visible) {
      _panels.show(MathKeyboardPanel.search, group: group);
      return;
    }
    if (_templatePickerOpen) {
      setState(() => _templatePickerGroup = group);
      return;
    }
    final controller = _controller ?? _activePort?.effectiveController;
    if (controller == null) return;
    final media = MediaQuery.maybeOf(context);
    final anchor = media == null
        ? 0.0
        : media.padding.bottom + _keyboardHeight * _progress.value;
    setState(() {
      _templatePickerOpen = true;
      _templatePickerGroup = group;
      _templatePickerController = controller;
      _templatePickerAnchor = anchor;
    });
    _focusBeforeTemplatePicker ??= FocusManager.instance.primaryFocus;
  }

  /// Closes the template picker and returns focus to the field that opened it.
  void closeTemplatePicker() {
    if (_panels.open == MathKeyboardPanel.search) _panels.close();
    if (!_templatePickerOpen) return;
    setState(() {
      _templatePickerOpen = false;
      _templatePickerGroup = null;
      _templatePickerController = null;
    });
    final before = _focusBeforeTemplatePicker;
    _focusBeforeTemplatePicker = null;
    if (before != null && before.context != null) {
      // The picker's subtree (and its search field) is removed in this frame,
      // and that removal queues a focus update that would leave the route
      // scope focused. Request the field now for the common case and once more
      // after the queued update, in a microtask, so the field wins.
      before.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        scheduleMicrotask(() {
          if (before.context != null && !before.hasFocus) before.requestFocus();
        });
      });
    }
  }

  /// Moves [template] to the front of the recents and closes the picker.
  void _handleTemplateSelected(MathTemplate template) {
    _panels.remember(template.id);
    closeTemplatePicker();
  }

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(
      vsync: this,
      duration: _showDuration,
      reverseDuration: _hideDuration,
    );
    _progress = CurvedAnimation(
      parent: _slideController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _geometryChanges = _GeometryChanges();
    _geometry = Listenable.merge(<Listenable>[
      _slideController,
      _geometryChanges,
    ]);

    _slide = Tween<Offset>(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(_progress);
    _onSlideTick = () {
      if (!mounted) return;
      // The exit has reached zero: remove the keyboard on this same frame.
      if (!_visible && _progress.value <= 0) {
        _finishExit();
        return;
      }
      // Rebuild so the published inset follows the eased progress each frame.
      setState(() {});
    };
    _onSlideStatus = (status) {
      if (status == AnimationStatus.dismissed) _finishExit();
      // One extra rebuild after the final frame so the popover uses the
      // settled field rect, not the previous frame's.
      if (status == AnimationStatus.completed) _notifyGeometryAfterFrame();
    };
    _slideController.addListener(_onSlideTick);
    _slideController.addStatusListener(_onSlideStatus);
    FocusManager.instance.addListener(_handleFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncFromPrimaryFocus(FocusManager.instance.primaryFocus);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _applyMotionDurations(MediaQuery.disableAnimationsOf(context));
    // The keyboard's top edge depends on the ambient safe-area padding. The
    // popover lives outside this subtree, so notify it after this frame.
    _notifyGeometryAfterFrame();
  }

  @override
  void didUpdateWidget(covariant MathKeyboardViewInsets oldWidget) {
    super.didUpdateWidget(oldWidget);
    _applyMotionDurations(MediaQuery.disableAnimationsOf(context));
    final usedDeviceKeyboard =
        oldWidget.allowDeviceKeyboard && _preferences.useDeviceKeyboard;
    if (widget.preferences != oldWidget.preferences) {
      _preferences = widget.preferences;
    }
    if (usedDeviceKeyboard != _usesDeviceKeyboard) {
      // The focused field re-attaches its connection, which must not happen
      // while the tree is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _activePort?.syncKeyboardMode();
        _syncFromPrimaryFocus(FocusManager.instance.primaryFocus);
      });
    }
  }

  /// Collapses both durations to zero when the ambient `MediaQuery` requests
  /// reduced motion.
  void _applyMotionDurations(bool disabled) {
    final show = disabled ? Duration.zero : _showDuration;
    final hide = disabled ? Duration.zero : _hideDuration;
    if (_slideController.duration != show) {
      _slideController.duration = show;
    }
    if (_slideController.reverseDuration != hide) {
      _slideController.reverseDuration = hide;
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_handleFocusChanged);
    _slideController.removeListener(_onSlideTick);
    _slideController.removeStatusListener(_onSlideStatus);
    _geometryChanges.dispose();
    _slideController.dispose();
    _panels.dispose();
    super.dispose();
  }

  /// Notifies popover consumers after the current frame, when it is safe to
  /// mark elements outside this subtree dirty.
  void _notifyGeometryAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _cacheHostBottom();
      _geometryChanges.notify();
    });
  }

  /// The host's bottom edge in global coordinates, cached outside layout.
  ///
  /// The command popover lays out in a sibling overlay subtree, so reading this
  /// render box's size during its layout is forbidden by the framework.
  double _hostBottom = double.infinity;

  void _cacheHostBottom() {
    final object = context.findRenderObject();
    if (object is RenderBox && object.hasSize) {
      _hostBottom = object.localToGlobal(Offset(0, object.size.height)).dy;
    }
  }

  /// The hosted keyboard's current top edge in global coordinates.
  ///
  /// The keyboard sits above `MediaQuery.padding.bottom` and its slide-in
  /// translation is the eased progress, so the visible top is
  /// `hostBottom - padding - height * progress`.
  double _keyboardTop() {
    final media = MediaQuery.maybeOf(context);
    if (media == null || !_hostBottom.isFinite) return double.infinity;
    return _hostBottom -
        media.padding.bottom -
        _keyboardHeight * _progress.value;
  }

  void _handleFocusChanged() {
    _syncFromPrimaryFocus(FocusManager.instance.primaryFocus);
  }

  /// Re-evaluates keyboard visibility after a focused field changes its
  /// `keyboardType`. Called by `MathFieldKeyboardSync` only when the
  /// effective mode actually changes, so it cannot loop back into a rebuild.
  @override
  void resync() {
    if (!mounted) return;
    // `sync()` runs from the field's `didUpdateWidget`, i.e. during build.
    // Defer so our own `setState` is not issued while the tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncFromPrimaryFocus(FocusManager.instance.primaryFocus);
    });
  }

  /// Resolves [requested] against this host: a host is mounted, so a
  /// `custom` request stays `custom` (see `resolveKeyboardTypeForField`).
  @override
  MathKeyboardType resolveType(MathKeyboardType requested) =>
      requested.resolve();

  /// Whether the person chose the device keyboard for a [field] that would
  /// otherwise use the hosted one.
  @override
  bool isDeviceKeyboardForcedFor(MathKeyboardFieldPort? field) =>
      field != null &&
      _usesDeviceKeyboard &&
      field.keyboardType.resolve() == MathKeyboardType.custom;

  void _useDeviceKeyboard(bool value) =>
      changePreferences(_preferences.copyWith(useDeviceKeyboard: value));

  /// Finds the field behind [node] and shows or hides the keyboard for it.
  void _syncFromPrimaryFocus(FocusNode? node) {
    if (!mounted) return;
    final fieldContext = node?.context;
    // Discover the focused field through a port scope instead of
    // importing `MathFieldState` from `widgets/`.
    final field = fieldContext == null
        ? null
        : MathKeyboardFieldScope.maybeOf(fieldContext);
    final inThisHost =
        field != null &&
        fieldContext != null &&
        fieldContext.findAncestorStateOfType<MathKeyboardViewInsetsState>() ==
            this;
    final port = inThisHost ? field : null;
    final portBefore = _activePort;
    _activePort = port;
    // The way-back strip follows the focused field.
    if (_usesDeviceKeyboard && !identical(portBefore, port)) setState(() {});
    final forced = isDeviceKeyboardForcedFor(port);
    // A caret inside a `TextNode` (a `\text{}` body or a raw-source session)
    // no longer suppresses the hosted keyboard: in custom mode it is the only
    // keyboard, and its keys edit that body.
    final wantsCustom =
        port != null &&
        port.isEditingEnabled &&
        !forced &&
        port.keyboardType.resolve() == MathKeyboardType.custom;

    if (wantsCustom) {
      final activePort = port;
      final controller = activePort.effectiveController;
      // The hosted keyboard routes its keys through the field's hardware
      // input sink. Fall back to `submit` for fields whose
      // `keyboardInput` has not been wired yet.
      final sink = activePort.keyboardInput;
      final submit = activePort.submit;
      if (_visible && identical(controller, _controller)) {
        // Moving focus between fields must not replay the slide.
        // Only refresh the submit callback; keep the controller at its current
        // animation value so the keyboard top does not jump.
        if (_onSubmit != submit ||
            !identical(_tapRegionGroupId, activePort.tapRegionGroupId)) {
          setState(() {
            _onSubmit = submit;
            _keyboardInput = sink;
            // Follow the focused field's private tap group.
            _tapRegionGroupId = activePort.tapRegionGroupId;
          });
        }
        return;
      }
      final wasVisible = _visible;
      setState(() {
        _controller = controller;
        _onSubmit = submit;
        _keyboardInput = sink;
        _tapRegionGroupId = activePort.tapRegionGroupId;
        _visible = true;
      });
      // A focus move while visible leaves the animation untouched.
      // A re-show during an exit continues from the current value, so use
      // `forward()` without `from:` instead of replaying from zero.
      if (!wasVisible) _slideController.forward();
    } else if (_visible) {
      setState(() {
        _visible = false;
      });
      // The keyboard and its callbacks stay mounted for the whole exit so the
      // widget does not pop out of the tree before the animation finishes.
      _slideController.reverse();
      // `reverse()` is a no-op when the controller is already at zero, so no
      // status change fires and the cleanup must be requested explicitly.
      if (_slideController.isDismissed) _finishExit();
    }
  }

  /// Removes the hosted keyboard once the exit animation reaches zero.
  void _finishExit() {
    if (!mounted || _visible) return;
    // The next field starts with the keys.
    _panels.close();
    setState(() {
      _controller = null;
      _onSubmit = null;
      _keyboardInput = null;
      _tapRegionGroupId = null;
      // Keep the last measured height: the inset is `H * progress`, so a
      // hidden keyboard still reports zero, and reduced motion can show H
      // again in a single frame without re-measuring first.
    });
    _notifyGeometryAfterFrame();
  }

  /// Records a newly measured keyboard height, rebuilding only on change.
  ///
  /// [_MeasuredKeyboard] measures the laid-out size, not the translated one,
  /// so this is the un-animated height H used by the inset maths.
  void _handleMeasured(double height) {
    if (!mounted || _controller == null) return;
    if ((height - _keyboardHeight).abs() < 0.5) return;
    setState(() => _keyboardHeight = height);
    _cacheHostBottom();
    _geometryChanges.notify();
  }

  /// The keyboard's background colour, resolved exactly as [MathKeyboard]
  /// does it, for the strip painted into the home-indicator area.
  Color _keyboardBackground(BuildContext context) {
    final palette = MathEditorPalette.of(context);
    return MathKeyRoleStyles.resolve(
      palette: palette,
      brightness: Theme.of(context).brightness,
    ).keyboardBackground;
  }

  @override
  Widget build(BuildContext context) {
    _cacheHostBottom();
    final media = MediaQuery.of(context);
    // The inset follows the eased progress; it is zero on the first frame
    // (before measurement) and reaches H exactly when the slide completes.
    final inset = _keyboardHeight * _progress.value;
    final keyboardMounted = _controller != null;
    final templatePickerController = _templatePickerController;
    final templatePickerBottom =
        math.max(media.viewInsets.bottom, _templatePickerAnchor) + 8;
    final templatePickerMaxHeight = math.max(
      0.0,
      media.size.height - templatePickerBottom - media.padding.top - 8,
    );
    return MathKeyboardHostScope(
      host: this,
      child: MediaQuery(
        data: media.copyWith(
          viewInsets: media.viewInsets.copyWith(
            bottom: media.viewInsets.bottom + inset,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            MathKeyboardOccupancy(
              geometry: _geometry,
              keyboardTop: _keyboardTop,
              child: widget.child,
            ),
            if (keyboardMounted)
              Positioned(
                left: 0,
                right: 0,
                // Keep the keyboard (and its Enter key) above the
                // system gesture area instead of hiding behind it.
                bottom: media.padding.bottom,
                child: SlideTransition(
                  position: _slide,
                  // The measured keyboard is the Stack's only non-positioned
                  // child, so the slide still translates by exactly H. The
                  // safe-area strip overflows below it and shares that same
                  // transform instead of sliding independently by its height.
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      _MeasuredKeyboard(
                        onMeasured: _handleMeasured,
                        child: TapRegion(
                          // Join the focused field's private group so a
                          // key tap is an inside tap for that field.
                          groupId: _tapRegionGroupId,
                          child: KeyboardPanelsScope(
                            panels: _panels,
                            isPrivateField: () =>
                                _activePort?.isPrivate ?? false,
                            child: MathKeyboard(
                              controller: _controller!,
                              layout: widget.layout,
                              onSubmit: _onSubmit,
                              input: _keyboardInput,
                              tapRegionGroupId: _tapRegionGroupId,
                              decimalSeparator: widget.decimalSeparator,
                              showUndoRedo: widget.showUndoRedo,
                              showDismissButton: widget.showDismissButton,
                              onSwitchToDeviceKeyboard:
                                  widget.allowDeviceKeyboard &&
                                      !_preferences.useDeviceKeyboard &&
                                      _activePort != null
                                  ? () => _useDeviceKeyboard(true)
                                  : null,
                              showSearch: widget.showSearch,
                              templateCatalog: widget.templateCatalog,
                              recentFormulas: widget.recentFormulas,
                              hiddenOptions: widget.hiddenOptions,
                              allowTextKeyboard: widget.allowTextKeyboard,
                              textLocales: widget.textLocales,
                              preferences: _preferences,
                              onPreferencesChanged: changePreferences,
                            ),
                          ),
                        ),
                      ),
                      // Extend the background down into
                      // `padding.bottom` while the keys stay above it. Being
                      // positioned excludes the strip from measurement/inset.
                      if (media.padding.bottom > 0)
                        Positioned(
                          key: const ValueKey<String>(
                            'math-keyboard-bottom-inset-background',
                          ),
                          left: 0,
                          right: 0,
                          bottom: -media.padding.bottom,
                          height: media.padding.bottom,
                          child: ColoredBox(
                            color: _keyboardBackground(context),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (_templatePickerOpen && templatePickerController != null)
              Positioned(
                left: 0,
                right: 0,
                // Anchored to the keyboard top captured when the picker
                // opened, and to the system keyboard when one appears (the
                // search field may focus). Never covers either keyboard.
                bottom: templatePickerBottom,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 720,
                      maxHeight: templatePickerMaxHeight,
                    ),
                    child: TapRegion(
                      onTapOutside: (_) => closeTemplatePicker(),
                      child: MathTemplatePicker(
                        controller: templatePickerController,
                        catalog: widget.templateCatalog,
                        recentTemplateIds: _panels.recentIds,
                        initialGroup: _templatePickerGroup,
                        // The search field must not steal focus from the math
                        // field: the hosted keyboard's input connection belongs
                        // to it, and a dismissed search would leave nothing
                        // focused. Users tap the field when they want to search.
                        autofocusSearch: false,
                        onTemplateSelected: _handleTemplateSelected,
                        onClose: closeTemplatePicker,
                      ),
                    ),
                  ),
                ),
              ),
            if (_deviceKeyboardField case final forcedField?)
              Positioned(
                left: 0,
                right: 0,
                // Sit directly above the OS keyboard; the host covers the
                // whole screen, so its own bottom is the screen bottom.
                bottom: media.viewInsets.bottom,
                child: TapRegion(
                  groupId: forcedField.tapRegionGroupId,
                  child: _DeviceKeyboardStrip(
                    onTap: () => _useDeviceKeyboard(false),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Thin strip above the device keyboard that returns to the math keyboard.
///
/// Shown while the header's device-keyboard button handed the focused field to
/// the OS keyboard. It joins the field's tap region so tapping it does not blur
/// the field first.
class _DeviceKeyboardStrip extends StatelessWidget {
  const _DeviceKeyboardStrip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final styles = MathKeyRoleStyles.resolve(
      palette: MathEditorPalette.of(context),
      brightness: Theme.of(context).brightness,
    );
    return Semantics(
      key: const ValueKey<String>('math-keyboard-device-back'),
      button: true,
      label: 'Back to math keyboard',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: styles.keyboardBackground,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: styles.dividerColor,
                  width: styles.dividerWidth,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 18,
                  color: styles.headerUtilityColor,
                ),
                const SizedBox(width: 4),
                Text(
                  'Math keyboard',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: styles.headerUtilityColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reports its own laid-out height after every frame.
///
/// The host needs the real keyboard height (which depends on the active tab)
/// rather than a hard-coded estimate, so it can publish the correct inset.
/// The reported size is the untransformed layout size: the enclosing
/// [SlideTransition] moves the keyboard with a transform, which does not
/// change [BuildContext.size].
class _MeasuredKeyboard extends StatefulWidget {
  const _MeasuredKeyboard({required this.onMeasured, required this.child});

  final ValueChanged<double> onMeasured;
  final Widget child;

  @override
  State<_MeasuredKeyboard> createState() => _MeasuredKeyboardState();
}

class _MeasuredKeyboardState extends State<_MeasuredKeyboard> {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(_reportSize);
    return widget.child;
  }

  void _reportSize(Duration _) {
    if (!mounted) return;
    final size = context.size;
    if (size != null) widget.onMeasured(size.height);
  }
}

/// A [ChangeNotifier] whose notification is exposed to the host state.
class _GeometryChanges extends ChangeNotifier {
  void notify() => notifyListeners();
}
