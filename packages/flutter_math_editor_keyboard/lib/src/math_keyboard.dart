/// The virtual math keyboard widget.
///
/// [MathKeyboard] is stateless.
/// The private stateful body owns the `flutter_layered_keyboard`
/// controller and translates a [MathKeyboardLayout] into a generic keymap once per layout.
/// It renders the header, scrolling engine rows and pinned
/// tail with a 720 dp width cap and per-role colours.
///
/// The header and tail never scroll; the grid does. The engine
/// keeps `animationDuration: Duration.zero` and its own hold-and-slide popup,
/// while this widget caps its total height and mirrors the dim overlay.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, listEquals, setEquals;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show
        Material,
        MaterialScrollBehavior,
        MaterialType,
        Scrollbar,
        Theme,
        Tooltip;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        KeyBinding,
        KeyLegendLayout,
        KeyLegendPosition,
        KeyboardAction,
        KeyboardBehavior,
        KeyboardFeedback,
        KeyboardHapticFeedback,
        KeyboardPanel,
        KeyboardPanelIds,
        KeyboardSizing,
        KeyboardTheme,
        LayeredKeyboard,
        LayeredKeyboardController,
        LayeredKeyboardEvent,
        LayeredKeyboardEventType,
        LayeredKeyboardKey,
        RowItem,
        RowSpan,
        SystemSoundFeedback;
import 'package:math_editor_core/math_editor_core.dart'
    show MathDecimalSeparator;

import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show
        ControllerHostBinding,
        ControllerTextInput,
        MathEditorPalette,
        MathKeyboardInputMode,
        MathKeyboardTextInput;

import 'controller_keyboard_input.dart' show ControllerKeyboardInput;
import 'keyboard_held_keys.dart' show HeldKeyGestures, HeldKeyTarget;
import 'keyboard_touch_clock.dart' show KeyTouchClock, KeyTouchTimes;
import 'math_key_config.dart'
    show
        MathKeyBehavior,
        MathKeyConfig,
        MathKeyShowTabAction,
        MathKeyShowTextKeyboardAction,
        MathKeyboardLayout,
        MathKeyboardTab;

import 'math_key_role_styles.dart' show MathKeyRole, MathKeyRoleStyles;
import 'math_key_label.dart' show KeyLabelShift;
import 'math_keyboard_control_touch.dart' show ControlTouchAreas;
import 'math_keyboard_controls.dart'
    show ControlCut, KeySpace, KeyboardControls;
import 'math_keyboard_controls_bar.dart' show MathKeyboardControlsBar;
import 'math_keyboard_editing.dart'
    show MathKeyboardClipboardPanel, MathKeyboardEditingPanel;
import 'math_keyboard_header.dart' show MathKeyboardHeader;
import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_keyboard_options.dart'
    show MathKeyboardLanguagePanel, MathKeyboardOptions, OneHandedKeys;
import 'math_keyboard_panels.dart'
    show KeyboardPanels, KeyboardPanelsScope, MathKeyboardPanel;
import 'math_keyboard_preferences.dart'
    show MathKeyboardOption, MathKeyboardPreferences;
import 'math_keyboard_presets.dart' show hasArrowSubstitutes;
import 'math_keyboard_role_theme.dart'
    show buildRoleKeyboardTheme, buildTextKeyboardTheme;
import 'math_keyboard_search.dart' show MathKeyboardSearch;
import 'math_keyboard_theme_data.dart' show MathKeyboardThemeData;
import 'math_keymap_translator.dart'
    show MathKeymapTranslation, translateMathLayout, withoutTextKeyboardKeys;
import 'math_text_keyboard.dart'
    show MathTextKeyboardSession, textKeyIcon, textLanguagesFor;

/// Font family for labels, including popup labels painted in a root Overlay.
String _labelFontFamily(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium?.fontFamily ?? 'Roboto';

/// Structural layout comparison for inline parent rebuilds.
///
/// Callbacks are compared by identity: a fresh closure may capture new state
/// and is therefore a genuine behavior change even when every visual field is
/// equal. Reusing all immutable data and callback identities preserves the
/// engine controller, pressed-key notifier and in-flight repeat timers.
bool _layoutsEquivalent(MathKeyboardLayout a, MathKeyboardLayout b) {
  if (identical(a, b)) return true;
  if (a.tabs.length != b.tabs.length) return false;
  for (var i = 0; i < a.tabs.length; i++) {
    if (!_tabsEquivalent(a.tabs[i], b.tabs[i])) return false;
  }
  return true;
}

bool _tabsEquivalent(MathKeyboardTab a, MathKeyboardTab b) {
  if (identical(a, b)) return true;
  if (a.label != b.label ||
      a.id != b.id ||
      a.returnsAfterInput != b.returnsAfterInput ||
      a.semanticLabel != b.semanticLabel ||
      a.shiftable != b.shiftable ||
      a.rows.length != b.rows.length) {
    return false;
  }
  for (var i = 0; i < a.rows.length; i++) {
    if (!_configRowsEquivalent(a.rows[i], b.rows[i])) return false;
  }
  return true;
}

bool _configRowsEquivalent(List<MathKeyConfig> a, List<MathKeyConfig> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_configsEquivalent(a[i], b[i])) return false;
  }
  return true;
}

bool _configsEquivalent(MathKeyConfig a, MathKeyConfig b) {
  if (identical(a, b)) return true;
  if (a.face != b.face ||
      a.action != b.action ||
      a.behavior != b.behavior ||
      a.semanticLabel != b.semanticLabel ||
      a.id != b.id ||
      a.caption != b.caption ||
      a.hint != b.hint ||
      a.templateGroup != b.templateGroup ||
      a.role != b.role ||
      a.flex != b.flex ||
      a.tooltip != b.tooltip ||
      a.showPressPopup != b.showPressPopup ||
      a.alternates.length != b.alternates.length) {
    return false;
  }
  for (var i = 0; i < a.alternates.length; i++) {
    if (!_configsEquivalent(a.alternates[i], b.alternates[i])) return false;
  }
  final shiftedA = a.shifted;
  final shiftedB = b.shifted;
  if (shiftedA == null || shiftedB == null) return shiftedA == shiftedB;
  return _configsEquivalent(shiftedA, shiftedB);
}

/// A tabbed, customizable on-screen keyboard for math input.
///
/// Pass [controller] from the active `MathField`. When [layout] is omitted the
/// [MathKeyboardLayout.standard] four-tab preset is used. [onSubmit] is called
/// by the common Enter key when no hosted [input] is present.
///
/// [showUndoRedo], [showDismissButton] and [onDismiss] are the header
/// knobs. A null [showDismissButton] follows the hosting rule (true when
/// [input] is supplied, false standalone). Vibration and sounds are in
/// [preferences].
class MathKeyboard extends StatelessWidget {
  /// Creates a keyboard bound to [controller].
  const MathKeyboard({
    super.key,
    required this.controller,
    this.layout,
    this.onSubmit,
    this.input,
    this.tapRegionGroupId,
    this.showUndoRedo = true,
    this.showDismissButton,
    this.onDismiss,
    this.onSwitchToDeviceKeyboard,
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

  /// The controller every key callback receives.
  final MathEditingController controller;

  /// Tabs to display; `null` selects [MathKeyboardLayout.standard].
  ///
  /// Nullable (rather than a const default) because presets hold closures and
  /// therefore cannot be compile-time constants.
  final MathKeyboardLayout? layout;

  /// Invoked when the Enter key is tapped, when no hosted [input] is present.
  final VoidCallback? onSubmit;

  /// Hardware-path sink supplied by a hosting `MathKeyboardViewInsets`.
  ///
  /// When present, character keys and the action row call it so their effects
  /// match the equivalent hardware keys.
  final MathKeyboardInput? input;

  /// Tap-region group of the focused field.
  ///
  /// A hosted keyboard joins this group so tapping a key is an "inside" tap
  /// for the focused field and never blurs it. A standalone keyboard leaves it
  /// null and has no tap-region side effects.
  final Object? tapRegionGroupId;

  /// Whether undo and redo are shown in the header. Defaults to true.
  final bool showUndoRedo;

  /// Whether the dismiss button is shown in the header.
  ///
  /// Null follows the hosting rule: true when [input] is present, false
  /// standalone.
  final bool? showDismissButton;

  /// Invoked by the dismiss button.
  ///
  /// When null a hosted keyboard unfocuses the primary focus and lets its host
  /// hide it; a standalone keyboard with no callback has no dismiss button by
  /// default (see [showDismissButton]).
  final VoidCallback? onDismiss;

  /// Invoked by the header's device-keyboard button.
  ///
  /// A hosting `MathKeyboardViewInsets` supplies it while the focused field
  /// uses `custom` mode and its `allowDeviceKeyboard` is true; standalone
  /// keyboards pass null and show no button.
  final VoidCallback? onSwitchToDeviceKeyboard;

  /// Whether the keyboard has a search over functions, structures and symbols.
  ///
  /// It opens from the header, and at its group with a long press on a
  /// structure key (a key with a [MathKeyConfig.templateGroup]). What
  /// [MathEditingController.constructPolicy] rejects is not offered.
  final bool showSearch;

  /// What the search finds; null selects [MathTemplateCatalog.standard].
  ///
  /// Add an app's own entries with
  /// `MathTemplateCatalog([...mine, ...MathTemplateCatalog.standard.templates])`.
  final MathTemplateCatalog? templateCatalog;

  /// Past formulas to offer in the search, as LaTeX, the newest first.
  ///
  /// The keyboard keeps no formulas by itself, so an app that wants them here
  /// passes the ones it saved.
  final List<String> recentFormulas;

  /// What the options panel leaves out. Empty by default.
  final Set<MathKeyboardOption> hiddenOptions;

  /// The decimal separator drawn on the decimal key.
  ///
  /// When null the ambient `Localizations.localeOf` decides: a comma for the
  /// locales that use one, the canonical dot otherwise. Only the face changes;
  /// the key still types the canonical `.`.
  final MathDecimalSeparator? decimalSeparator;

  /// Whether the keyboard has a regular keyboard for words built in.
  ///
  /// It opens with a [MathKeyShowTextKeyboardAction] key, and by itself when
  /// the caret enters a `\text{}` body or LaTeX source. With false the math
  /// keys stay, and type into the text what they can.
  final bool allowTextKeyboard;

  /// The languages of the regular keyboard, best first.
  ///
  /// Null offers the languages of the device. A locale without a layout is
  /// skipped, and a Latin alphabet is always there. With more than one,
  /// holding the spacebar offers them, and so do the options.
  final List<Locale>? textLocales;

  /// What the person chose on the keyboard: the side of the keys, the text
  /// language, vibration, sounds, the pointing stick and the radial menu.
  ///
  /// [MathKeyboardPreferences.useDeviceKeyboard] is up to the host.
  final MathKeyboardPreferences preferences;

  /// Called when the person changes one of the [preferences].
  ///
  /// Without it the keyboard shows no options. A hosting
  /// `MathKeyboardViewInsets` supplies it.
  final ValueChanged<MathKeyboardPreferences>? onPreferencesChanged;

  bool get _hosted => input != null;

  bool _effectiveShowDismissButton() => showDismissButton ?? _hosted;

  bool _effectiveHaptics() =>
      preferences.enableHapticFeedback ??
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  VoidCallback? _effectiveOnDismiss() {
    final explicit = onDismiss;
    if (explicit != null) return explicit;
    if (_hosted) return () => FocusManager.instance.primaryFocus?.unfocus();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // Key taps must count as inside the focused field.
    // A hosted keyboard receives the group explicitly from
    // `MathKeyboardViewInsets`; a standalone one reads the focused group from
    // its controller (scoped, never a process-wide global). Focus changes
    // rebuild this builder so the group follows the focused field.
    // The host places the keyboard outside the Scaffold
    // (MathKeyboardViewInsets wraps it around the Scaffold), so there is no
    // Material/DefaultTextStyle ancestor. Supply both here so no Text in the
    // keys, captions, hints, tabs or alternate popups falls back to Flutter's
    // yellow underline and monospace font. Every label still overrides the
    // inherited colour and size; only the font family and "no decoration"
    // come from the theme.
    final bodyText =
        Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    final separator =
        decimalSeparator ??
        MathDecimalSeparator.forLocaleCode(
          Localizations.maybeLocaleOf(context)?.toLanguageTag(),
        );
    final effectiveLayout = (layout ?? MathKeyboardLayout.standard)
        .withDecimalSeparator(separator);
    // The host paints the keyboard outside its Scaffold. Its own boundary
    // keeps captures (and repaints) scoped to the keyboard rather than the
    // whole host screen.
    return RepaintBoundary(
      child: Material(
        type: MaterialType.transparency,
        child: DefaultTextStyle(
          style: bodyText.copyWith(
            decoration: TextDecoration.none,
            fontFamily: _labelFontFamily(context),
          ),
          child: ValueListenableBuilder<Object?>(
            valueListenable: ControllerHostBinding.of(controller)
                .focusedTapRegionGroup,
            builder: (context, focusedGroup, _) => TapRegion(
              groupId: tapRegionGroupId ?? focusedGroup,
              child: _KeyboardBody(
                controller: controller,
                layout: effectiveLayout,
                onSubmit: onSubmit,
                input: input,
                showUndoRedo: showUndoRedo,
                showDismissButton: _effectiveShowDismissButton(),
                onDismiss: _effectiveOnDismiss(),
                enableHapticFeedback: _effectiveHaptics(),
                onSwitchToDeviceKeyboard: onSwitchToDeviceKeyboard,
                showSearch: showSearch,
                templateCatalog:
                    templateCatalog ?? MathTemplateCatalog.standard,
                recentFormulas: recentFormulas,
                hiddenOptions: hiddenOptions,
                allowTextKeyboard: allowTextKeyboard,
                textLocales:
                    textLocales ??
                    WidgetsBinding.instance.platformDispatcher.locales,
                preferences: preferences,
                onPreferencesChanged: onPreferencesChanged,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Owns the engine controller and translated keymap for one layout.
class _KeyboardBody extends StatefulWidget {
  const _KeyboardBody({
    required this.controller,
    required this.layout,
    required this.showUndoRedo,
    required this.showDismissButton,
    required this.enableHapticFeedback,
    required this.allowTextKeyboard,
    required this.textLocales,
    required this.preferences,
    required this.showSearch,
    required this.templateCatalog,
    required this.recentFormulas,
    required this.hiddenOptions,
    this.onPreferencesChanged,
    this.onSubmit,
    this.input,
    this.onDismiss,
    this.onSwitchToDeviceKeyboard,
  });

  final MathEditingController controller;
  final MathKeyboardLayout layout;
  final VoidCallback? onSubmit;
  final MathKeyboardInput? input;
  final bool showUndoRedo;
  final bool showDismissButton;
  final VoidCallback? onDismiss;
  final bool enableHapticFeedback;
  final VoidCallback? onSwitchToDeviceKeyboard;
  final bool showSearch;
  final MathTemplateCatalog templateCatalog;
  final List<String> recentFormulas;
  final Set<MathKeyboardOption> hiddenOptions;
  final bool allowTextKeyboard;
  final List<Locale> textLocales;
  final MathKeyboardPreferences preferences;
  final ValueChanged<MathKeyboardPreferences>? onPreferencesChanged;

  @override
  State<_KeyboardBody> createState() => _KeyboardBodyState();
}

class _KeyboardBodyState extends State<_KeyboardBody>
    with TickerProviderStateMixin {
  MathKeymapTranslation? _translation;
  LayeredKeyboardController? _keyboardController;

  /// Tells every keyboard in here how long two taps are apart.
  final KeyTouchClock _touchClock = KeyTouchClock();

  /// The engine grid's own controller, reported by
  /// [_MathKeyboardScrollBehavior] for the tab-change reset. The engine's
  /// scroll view owns and disposes it.
  ScrollController? _gridScrollController;
  late final AnimationController _layerMotionController;
  late final CurvedAnimation _layerMotion;
  late final Animation<double> _layerOpacity;
  late final Animation<Offset> _layerSlide;
  String? _lastLayerName;
  bool _gridResetPending = false;

  /// The page to go back to from a page that returns after one input.
  String? _homeLayerName;

  /// The page to go back to when an open command buffer closes.
  String? _layerBeforeCommand;

  // --- Regular keyboard ------------------------------------------------------
  MathKeyboardTextInput? _textInput;

  /// Owned only by a standalone keyboard, which has no field to supply one.
  ControllerTextInput? _ownTextInput;
  MathTextKeyboardSession? _textSession;
  late MathKeyboardInputMode _inputMode;

  /// Whether the person asked for math keys while editing LaTeX source.
  bool _showsMathInSource = false;

  /// The open panel and what the panels remember; a host shares its own.
  KeyboardPanels? _ownPanels;
  late KeyboardPanels _panels;
  bool _hasPanels = false;
  KeyboardPanelsScope? _panelsScope;

  bool get _isPrivateField => _panelsScope?.isPrivateField() ?? false;

  /// The sink of panels that edit: the field's, or the plain controller.
  MathKeyboardInput get _input =>
      widget.input ??
      ControllerKeyboardInput(widget.controller, onSubmit: widget.onSubmit);

  /// Whether the regular keyboard is showing instead of the math pages.
  bool get _showsText =>
      widget.allowTextKeyboard &&
      switch (_inputMode) {
        MathKeyboardInputMode.text => true,
        MathKeyboardInputMode.latexSource => !_showsMathInSource,
        MathKeyboardInputMode.math || MathKeyboardInputMode.command => false,
      };

  /// The layout without its key to the regular keyboard, where there is none.
  MathKeyboardLayout get _effectiveLayout =>
      widget.allowTextKeyboard && (_textInput?.canEnterText ?? false)
      ? widget.layout
      : withoutTextKeyboardKeys(widget.layout);
  late MathKeyboardLayout _translatedLayout;
  late KeyboardControls _translatedControls;

  /// How big the keys are; null before the first layout.
  KeySpace? _keySpace;

  /// The room the keyboard had at its last layout, and the window then.
  ({Size window, Size size})? _box;

  /// Whether keys alone lead to every tab, so the header needs no tabs.
  bool _keysReachEveryPage = true;

  @override
  void initState() {
    super.initState();
    _layerMotionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      value: 1,
    );
    _layerMotion = CurvedAnimation(
      parent: _layerMotionController,
      curve: Curves.easeOutCubic,
    );
    _layerOpacity = _layerMotion.drive(Tween<double>(begin: 0.65, end: 1));
    _layerSlide = Tween<Offset>(
      begin: const Offset(0, 0.025),
      end: Offset.zero,
    ).animate(_layerMotion);
    _attachTextInput();
    _rebuildEngine();
    _attachController(widget.controller);
  }

  void _attachController(MathEditingController controller) {
    controller.addListener(_handleDocumentChanged);
    controller.repaintNotifier.addListener(_handleDocumentChanged);
    ControllerHostBinding.of(controller).onCopied = _handleCopied;
  }

  void _detachController(MathEditingController controller) {
    controller.removeListener(_handleDocumentChanged);
    controller.repaintNotifier.removeListener(_handleDocumentChanged);
    final binding = ControllerHostBinding.of(controller);
    if (binding.onCopied == _handleCopied) binding.onCopied = null;
  }

  void _handleCopied(String latex) {
    if (!mounted || _isPrivateField) return;
    _panels.clipboard.add(latex);
    if (_panels.open == MathKeyboardPanel.clipboard) setState(() {});
  }

  void _handlePanels() => _applySafely(() => setState(() {}));

  void _attachTextInput() {
    final input = widget.input;
    _textInput = input is MathKeyboardTextInput
        ? input as MathKeyboardTextInput
        : input == null
        ? _ownTextInput = ControllerTextInput(widget.controller)
        : null;
    _inputMode = _textInput?.inputMode.value ?? MathKeyboardInputMode.math;
    _textInput?.inputMode.addListener(_handleInputMode);
  }

  void _detachTextInput() {
    _textInput?.inputMode.removeListener(_handleInputMode);
    _textInput = null;
    _textSession?.dispose();
    _textSession = null;
    _ownTextInput?.dispose();
    _ownTextInput = null;
  }

  /// Runs [change] now, or after this frame when the tree is being built.
  void _applySafely(VoidCallback change) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) change();
      });
    } else {
      change();
    }
  }

  /// Follows the caret: words get the regular keyboard, math the math pages.
  void _handleInputMode() => _applySafely(() {
    final mode = _textInput?.inputMode.value;
    if (mode == null || mode == _inputMode) return;
    final before = _inputMode;
    setState(() {
      _inputMode = mode;
      if (mode != MathKeyboardInputMode.latexSource) _showsMathInSource = false;
    });
    // The editing panel moves the caret through words and math alike.
    if (_panels.open != MathKeyboardPanel.editing) _panels.close();
    _textSession?.syncMode();
    // A command is spelled with letters, so they come up by themselves.
    final engine = _keyboardController;
    final letters = _translation?.layerOfTab('abc');
    if (engine == null) return;
    if (mode == MathKeyboardInputMode.command &&
        letters != null &&
        engine.currentLayerName != letters) {
      _layerBeforeCommand = _isReturning(engine.currentLayerName)
          ? _homeLayerName
          : engine.currentLayerName;
      engine.switchLayer(letters);
    } else if (before == MathKeyboardInputMode.command) {
      if (_layerBeforeCommand case final layer?
          when mode == MathKeyboardInputMode.math &&
              engine.currentLayerName == letters) {
        engine.switchLayer(layer);
      }
      _layerBeforeCommand = null;
    }
  });

  /// Keeps automatic Shift right after edits and caret moves from outside.
  void _handleDocumentChanged() {
    if (_showsText) _textSession?.syncShift();
  }

  MathTextKeyboardSession _ensureTextSession() =>
      _textSession ??= MathTextKeyboardSession(
        document: widget.controller,
        textInput: _textInput!,
        input:
            widget.input ??
            ControllerKeyboardInput(
              widget.controller,
              onSubmit: widget.onSubmit,
            ),
        languages: textLanguagesFor(widget.textLocales),
        languageId: widget.preferences.textLanguage,
        clock: _touchClock.now,
        onShowMath: _showMath,
        onChooseLanguage: _showLanguages,
        onLanguageChanged: (id) {
          // Another script can have another number of rows.
          setState(() {});
          widget.onPreferencesChanged?.call(
            widget.preferences.copyWith(textLanguage: id),
          );
        },
      );

  /// Goes back to math from the regular keyboard, past the text.
  void _showMath() {
    if (_inputMode == MathKeyboardInputMode.latexSource) {
      setState(() => _showsMathInSource = true);
    } else {
      _textInput?.leaveText();
    }
  }

  void _showTextKeyboard() {
    if (_inputMode == MathKeyboardInputMode.latexSource) {
      setState(() => _showsMathInSource = false);
    } else {
      _textInput?.enterText();
    }
  }

  /// Shows math page [index] from the header, also from the regular keyboard.
  void _showMathTab(int index) {
    _panels.close();
    if (_showsText) _showMath();
    final names = _translation?.layerNames;
    if (names != null) _keyboardController?.switchLayer(names[index]);
  }

  void _showLanguages() => _panels.show(MathKeyboardPanel.languages);

  void _showSearch([String? group]) =>
      _panels.show(MathKeyboardPanel.search, group: group);

  /// Shows the settings of the stick and the menu over the keys they are on.
  void _showControls() {
    if (_showsText) _showMath();
    _panels.show(MathKeyboardPanel.controls);
    _showMenuLayer(widget.preferences);
  }

  /// Applies a choice of those settings, on a page where it can be seen.
  void _changeControls(MathKeyboardPreferences next) {
    final before = widget.preferences;
    widget.onPreferencesChanged?.call(next);
    if (next.showRadialMenu != before.showRadialMenu ||
        next.radialMenuPlace != before.radialMenuPlace) {
      _showMenuLayer(next);
    }
  }

  /// The radial menu is on the letters only.
  void _showMenuLayer(MathKeyboardPreferences preferences) {
    final letters = _translation?.layerOfTab('abc');
    if (preferences.showRadialMenu && letters != null) {
      _keyboardController?.switchLayer(letters);
    }
  }

  void _insertTemplate(MathTemplate template) {
    // A name the policy or a read-only field rejects leaves the search open.
    if (!widget.controller.insertTemplate(template)) return;
    // The symbols beyond the catalog have no entry to show again.
    if (widget.templateCatalog.byId(template.id) != null) {
      _panels.remember(template.id);
    }
    _panels.close();
  }

  void _insertFormula(String latex) {
    _input.insertLatex(latex);
    _panels.close();
  }

  /// Whether page keys lead from every tab to every other one.
  static bool _reachesEveryPage(MathKeymapTranslation translation) {
    final names = translation.layerNames;
    final next = <String, Set<String>>{
      for (final name in names) name: <String>{},
    };
    for (final MapEntry(key: name, value: rows)
        in translation.rowsByLayer.entries) {
      for (final item in rows.expand((row) => row)) {
        final binding = switch (item) {
          KeyBinding() => item,
          RowSpan(:final binding) => binding,
          _ => null,
        };
        if (translation.pageKeys[binding] case final page?) {
          next[name]!.add(page);
        }
      }
    }
    bool reachesAll(String start) {
      final seen = <String>{start};
      final open = <String>[start];
      while (open.isNotEmpty) {
        for (final page in next[open.removeLast()]!) {
          if (seen.add(page)) open.add(page);
        }
      }
      return seen.length == names.length;
    }

    return names.every(reachesAll);
  }

  bool _isReturning(String layerName) =>
      _translation?.returningLayers.contains(layerName) ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = KeyboardPanelsScope.maybeOf(context);
    _panelsScope = scope;
    final panels = scope?.panels ?? (_ownPanels ??= KeyboardPanels());
    if (!_hasPanels || !identical(panels, _panels)) {
      if (_hasPanels) _panels.removeListener(_handlePanels);
      _hasPanels = true;
      _panels = panels..addListener(_handlePanels);
    }
    _keySpace = _measureKeys();
    if (_translatedControls != _wantedControls) {
      final previous = _keyboardController;
      _rebuildEngine(carryOver: true);
      previous?.dispose();
    }
    _layerMotionController.duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    if (MediaQuery.disableAnimationsOf(context)) {
      _layerMotionController.value = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final grid = _gridScrollController;
        if (mounted && _gridResetPending && grid != null && grid.hasClients) {
          grid.jumpTo(0);
          _gridResetPending = false;
        }
      });
    }
  }

  KeyboardControls get _wantedControls =>
      KeyboardControls.of(widget.preferences, space: _keySpace);

  /// Measures the keys for the controls between them.
  KeySpace _measureKeys() {
    final media = MediaQuery.of(context);
    final box = _box?.window == media.size ? _box!.size : media.size;
    final keyAreaWidth = math.min(
      MathKeyboardThemeData.of(context).maxWidth,
      math.max(0.0, box.width - media.padding.horizontal),
    );
    final textScale = media.textScaler.scale(1.0);
    final sf = MathKeyboardMetrics.sf(
      keyAreaWidth: keyAreaWidth,
      viewportHeight: box.height,
      textScale: textScale,
    );
    return KeySpace(
      width: OneHandedKeys.widthOf(widget.preferences.hand, keyAreaWidth),
      rowPitch: MathKeyboardMetrics.rowPitch(
        sf: sf,
        textScale: textScale,
        viewportHeight: box.height,
      ),
      sf: sf,
      textScale: textScale,
    );
  }

  /// Measures again when the keyboard turns out to have [size] of the window.
  ///
  /// The controls are part of the keymap, which exists before the layout. So
  /// in a box smaller than the window they get their size a frame later.
  void _followBox(Size size, Size window) {
    if (size == (_box?.window == window ? _box!.size : window)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _box = (window: window, size: size);
      _keySpace = _measureKeys();
      if (_translatedControls == _wantedControls) return;
      final previous = _keyboardController;
      setState(() => _rebuildEngine(carryOver: true));
      previous?.dispose();
    });
  }

  /// (Re)creates the keymap and controller, optionally carrying over the active
  /// layer and Shift state of the outgoing controller (layout swaps at runtime
  /// must not reset the keyboard).
  void _rebuildEngine({bool carryOver = false}) {
    final previous = _keyboardController;
    previous?.removeListener(_handleEngineChanged);
    final previousNames = _translation?.layerNames;
    final previousIndex = previous == null || previousNames == null
        ? 0
        : previousNames.indexOf(previous.currentLayerName);
    final wasShifted = previous?.isShifted ?? false;
    final wasCapsLocked = previous?.isCapsLocked ?? false;

    _translatedLayout = _effectiveLayout;
    _translatedControls = _wantedControls;
    final translation = translateMathLayout(
      _translatedLayout,
      controls: _translatedControls,
      templateLongPress: widget.showSearch,
    );
    _translation = translation;
    _keysReachEveryPage = translation == null || _reachesEveryPage(translation);
    _keyboardController = translation == null
        ? null
        : LayeredKeyboardController(
            keymap: translation.keymap,
            onKeyEvent: _handleKeyEvent,
            clock: _touchClock.now,
          );

    if (carryOver && translation != null) {
      final next = _keyboardController!;
      final index = previousIndex.clamp(0, translation.layerNames.length - 1);
      if (index >= 0) next.switchLayer(translation.layerNames[index]);
      if (wasCapsLocked) {
        next.tapAction(const KeyboardAction.capsLock());
      } else if (wasShifted) {
        next.setShift(true);
      }
    }
    final next = _keyboardController;
    _lastLayerName = next?.currentLayerName;
    if (next != null && !_isReturning(next.currentLayerName)) {
      _homeLayerName = next.currentLayerName;
    } else {
      _homeLayerName = translation?.layerNames.first;
    }
    next?.addListener(_handleEngineChanged);
  }

  void _handleEngineChanged() {
    final name = _keyboardController?.currentLayerName;
    if (name == null || name == _lastLayerName) return;
    _lastLayerName = name;
    if (!_isReturning(name)) _homeLayerName = name;
    if (MediaQuery.disableAnimationsOf(context)) {
      _layerMotionController.value = 1;
    } else {
      _layerMotionController.forward(from: 0);
    }
    _gridResetPending = true;
    // A new layer always starts at its first row. Schedule outside build so
    // the fresh Scrollable has attached its position first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final grid = _gridScrollController;
      if (!mounted || !_gridResetPending) return;
      if (grid == null || !grid.hasClients) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        grid.jumpTo(0);
        _gridResetPending = false;
      } else {
        grid
            .animateTo(
              0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() => _gridResetPending = false);
      }
    });
  }

  void _handleKeyEvent(LayeredKeyboardEvent event) {
    final translation = _translation;
    if (translation == null) return;
    final config = translation.dispatcher.configFor(event);
    final action = config?.action;
    if (action is MathKeyShowTabAction ||
        action is MathKeyShowTextKeyboardAction) {
      if (event.type != LayeredKeyboardEventType.keyTap) return;
      if (action is MathKeyShowTextKeyboardAction) {
        _showTextKeyboard();
      } else if (translation.pageKeys[event.binding] case final layer?) {
        _keyboardController?.switchLayer(layer);
      }
      return;
    }
    translation.dispatcher.handle(
      event,
      controller: widget.controller,
      input: widget.input,
      onSubmit: widget.onSubmit,
      onTemplateLongPress: widget.showSearch ? _showSearch : null,
    );
    final engine = _keyboardController;
    if (engine == null ||
        event.type != LayeredKeyboardEventType.keyTap ||
        config?.behavior != MathKeyBehavior.input) {
      return;
    }
    // Shift is for one key. The engine does this for its own characters only.
    if (engine.isShifted && !engine.isCapsLocked) engine.setShift(false);
    // One function or structure, then back to where its argument is typed.
    if (config!.role != MathKeyRole.function &&
        _isReturning(engine.currentLayerName)) {
      if (_homeLayerName case final home?) engine.switchLayer(home);
    }
  }

  @override
  void didUpdateWidget(covariant _KeyboardBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detachController(oldWidget.controller);
      _attachController(widget.controller);
    }
    if (!identical(oldWidget.controller, widget.controller) ||
        !identical(oldWidget.input, widget.input) ||
        oldWidget.onSubmit != widget.onSubmit) {
      _detachTextInput();
      _attachTextInput();
      _showsMathInSource = false;
    }
    if (!listEquals(oldWidget.textLocales, widget.textLocales) ||
        oldWidget.preferences.textLanguage != widget.preferences.textLanguage) {
      _textSession?.updateLanguages(
        textLanguagesFor(widget.textLocales),
        widget.preferences.textLanguage,
      );
    }
    _keySpace = _measureKeys();
    final templateLongPressChanged = oldWidget.showSearch != widget.showSearch;
    if (!_layoutsEquivalent(_translatedLayout, _effectiveLayout) ||
        _translatedControls != _wantedControls ||
        templateLongPressChanged) {
      final previous = _keyboardController;
      _rebuildEngine(carryOver: true);
      previous?.dispose();
    }
  }

  @override
  void dispose() {
    _detachController(widget.controller);
    if (_hasPanels) _panels.removeListener(_handlePanels);
    _ownPanels?.dispose();
    _detachTextInput();
    _keyboardController?.removeListener(_handleEngineChanged);
    _keyboardController?.dispose();
    _layerMotion.dispose();
    _layerMotionController.dispose();
    super.dispose();
  }

  /// Traversal keys while a header target or key holds focus.
  ///
  /// Tab/Shift+Tab move explicitly along the keyboard's own reading
  /// order (header targets, then keys) instead of delegating to
  /// `nextFocus()`, which resolves in the *nearest* traversal group —
  /// the engine's inner group for keys, which cycles keys and can never
  /// cross back to the header. At the keyboard edges Tab exits to the
  /// next focusable outside the keyboard (or unfocuses when there is
  /// none). Arrow keys keep directional focus; at an edge they return
  /// `ignored` so a hosting field's caret can still move. Enter/Space
  /// never reach here: the engine key handler consumes them first.
  KeyEventResult _handleTraversalKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.tab) {
      final forward = !HardwareKeyboard.instance.isShiftPressed;
      final leaves = _orderedLeafFocusables(node);
      final index = leaves.indexOf(primary);
      if (index < 0) return KeyEventResult.ignored;
      final neighbour = forward
          ? (index + 1 < leaves.length ? leaves[index + 1] : null)
          : (index > 0 ? leaves[index - 1] : null);
      if (neighbour != null) {
        neighbour.requestFocus();
        return KeyEventResult.handled;
      }
      // Keyboard edge: exit to the next focusable outside the keyboard
      // in reading order, else drop focus to the enclosing scope.
      final outside = _outsideNeighbour(node, primary, forward: forward);
      if (outside == null) {
        primary.unfocus();
      } else {
        outside.requestFocus();
      }
      return KeyEventResult.handled;
    }
    final bool moved;
    if (key == LogicalKeyboardKey.arrowRight) {
      moved = primary.focusInDirection(TraversalDirection.right);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      moved = primary.focusInDirection(TraversalDirection.left);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      moved = primary.focusInDirection(TraversalDirection.down);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      moved = primary.focusInDirection(TraversalDirection.up);
    } else {
      return KeyEventResult.ignored;
    }
    return moved ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// Leaf focusables under [root] in reading order.
  ///
  /// Scope and traversal-group container nodes also report
  /// `canRequestFocus`, so leaves are the candidates with no focusable
  /// descendant of their own.
  static List<FocusNode> _orderedLeafFocusables(FocusNode root) {
    final candidates = <FocusNode>[
      for (final descendant in root.descendants)
        if (descendant.canRequestFocus && !descendant.skipTraversal) descendant,
    ];
    final candidateSet = candidates.toSet();
    bool hasCandidateDescendant(FocusNode current) {
      for (final child in current.children) {
        if (candidateSet.contains(child) || hasCandidateDescendant(child)) {
          return true;
        }
      }
      return false;
    }

    final leaves = <FocusNode>[
      for (final candidate in candidates)
        if (!hasCandidateDescendant(candidate)) candidate,
    ];
    return ReadingOrderTraversalPolicy.sort(leaves).toList();
  }

  /// The focusable leaf just outside the keyboard wrapper [node] in
  /// reading order — after its last leaf forward, before its first leaf
  /// backward — or null when no outside leaf exists.
  ///
  /// Searches from the *wrapper's* enclosing scope, not the primary
  /// node's: engine keys sit in the engine's own focus scope, which
  /// contains only keys. The wrapper's scope is the
  /// app-level scope that also sees host widgets around the keyboard.
  static FocusNode? _outsideNeighbour(
    FocusNode node,
    FocusNode primary, {
    required bool forward,
  }) {
    final scope = node.enclosingScope ?? primary.enclosingScope;
    if (scope == null) return null;
    final inside = _orderedLeafFocusables(node).toSet();
    if (inside.isEmpty) return null;
    final ordered = _orderedLeafFocusables(scope);
    if (forward) {
      final lastInside = ordered.lastIndexWhere(inside.contains);
      if (lastInside < 0) return null;
      for (var i = lastInside + 1; i < ordered.length; i++) {
        if (!inside.contains(ordered[i])) return ordered[i];
      }
      return null;
    }
    final firstInside = ordered.indexWhere(inside.contains);
    if (firstInside < 0) return null;
    for (var i = firstInside - 1; i >= 0; i--) {
      if (!inside.contains(ordered[i])) return ordered[i];
    }
    return null;
  }

  String _semanticLabel(
    KeyBinding definition, {
    required bool isShifted,
    required bool isCapsLocked,
  }) {
    if (isShifted || isCapsLocked) {
      final uppercase = _translation?.shiftedLabels[definition];
      if (uppercase != null) return uppercase;
    }
    final base =
        definition.semanticLabel ?? definition.action.defaultSemanticLabel;
    // Announce the choices behind the dots without rewriting unrelated
    // labels supplied by custom keyboard hosts.
    if (_translation?.moreKeys.contains(definition) != true) return base;
    final names = <String>[
      for (final alternate in definition.alternates)
        if ((alternate.semanticLabel ?? '').isNotEmpty)
          alternate.semanticLabel!,
    ];
    if (names.isEmpty) return base;
    return '$base, long-press for ${names.join(', ')}';
  }

  /// Builds one engine key with the stable finder key and the role theme.
  ///
  /// No border container and no `copyWith`: the finder id sits on a
  /// [KeyedSubtree] so the engine key's own node is the only semantics node,
  /// and definition identity stays stable for the pressed-key notifier.
  Widget _buildKey(
    BuildContext context,
    KeyBinding definition, {
    required MathKeyRoleStyles styles,
    required double textScale,
    required double viewportHeight,
  }) {
    final role = _translation?.roles[definition] ?? MathKeyRole.neutral;
    // The engine scales a per-key theme by the keyboard's scale factor, so the
    // role theme must stay at scale 1 here.
    var theme = buildRoleKeyboardTheme(
      styles: styles,
      role: role,
      textScale: textScale,
      fontFamily: _labelFontFamily(context),
      viewportHeight: viewportHeight,
    );
    final cuts = _translation?.controlCuts[definition] ?? const <ControlCut>[];
    if (cuts.any((cut) => cut.coversHint)) {
      theme = theme.copyWith(
        legendLayout: const KeyLegendLayout(
          hintPosition: KeyLegendPosition.bottomRight,
        ),
      );
    }
    final finderId =
        _translation?.finderIds[definition] ??
        _translation?.keyPaths[definition] ??
        'unknown';
    final keyWidget = KeyLabelShift(
      offset: cuts.fold(0, (most, cut) => math.max(most, cut.labelShift)),
      child: LayeredKeyboardKey(binding: definition, theme: theme),
    );
    final tooltip = _translation?.tooltips[definition];
    final hasOverlay = Overlay.maybeOf(context) != null;
    final child = (tooltip != null && hasOverlay)
        ? Tooltip(
            message: tooltip,
            excludeFromSemantics: true,
            child: keyWidget,
          )
        : keyWidget;
    return KeyedSubtree(
      key: ValueKey<String>('math-key-$finderId'),
      child: HeldKeyTarget(binding: definition, child: child),
    );
  }

  KeyboardFeedback get _feedback => KeyboardFeedback.all(<KeyboardFeedback>[
    if (widget.enableHapticFeedback) const KeyboardHapticFeedback(),
    if (widget.preferences.enableSounds) const SystemSoundFeedback(),
  ]);

  static const KeyboardBehavior _behavior = KeyboardBehavior(
    isDimmedOnAlternatePopup: false,
    enableFocusNavigation: true,
  );

  /// The regular keyboard, exactly as tall as the math pages.
  ///
  /// A script with more letter rows gets lower rows instead of a taller
  /// keyboard, so switching never moves what is above it.
  Widget _buildTextKeys(
    BuildContext context, {
    required double height,
    required double pitch,
    required KeyboardTheme baseTheme,
    required MathKeyRoleStyles styles,
    required double sf,
    required double textScale,
  }) {
    final session = _ensureTextSession();
    final rowHeight = math.min(pitch, height / session.rowCount);
    return HeldKeyGestures(
      controller: session.controller,
      pageOf: MathTextKeyboardSession.pageOf,
      child: LayeredKeyboard(
        key: const ValueKey<String>('math-text-keyboard'),
        controller: session.controller,
        feedback: _feedback,
        behavior: _behavior,
        spacebarLabel: session.spacebarLabel,
        // The engine lets a held spacebar open the language panel where one is
        // registered. The session turns that into [onChooseLanguage], so what
        // this one would build never shows.
        panels: <String, KeyboardPanel>{
          if (session.canChooseLanguage)
            KeyboardPanelIds.language: KeyboardPanel(
              builder: (_, _) => const SizedBox.shrink(),
            ),
        },
        iconResolver: textKeyIcon,
        shouldRevealCursor: false,
        sizing: KeyboardSizing.stretched(
          height: height,
          minScale: sf,
          maxScale: sf,
        ),
        theme: buildTextKeyboardTheme(
          baseTheme,
          styles,
          rowHeight: rowHeight / sf,
        ),
        keyBuilder: (context, binding, child) => KeyedSubtree(
          key: ValueKey<String>(
            'math-text-key-${MathTextKeyboardSession.idOf(binding)}',
          ),
          child: HeldKeyTarget(binding: binding, child: child),
        ),
      ),
    );
  }

  Widget _animatedLayer(Widget child, {Key? key}) => FadeTransition(
    key: key,
    opacity: _layerOpacity,
    child: SlideTransition(position: _layerSlide, child: child),
  );

  @override
  Widget build(BuildContext context) {
    final controller = _keyboardController;
    final translation = _translation;
    if (controller == null || translation == null) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final media = MediaQuery.of(context);
          final viewportWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : media.size.width;
          final viewportHeight = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : media.size.height;
          _followBox(Size(viewportWidth, viewportHeight), media.size);
          final horizontalInsets = media.padding.left + media.padding.right;
          final themeData = MathKeyboardThemeData.of(context);
          final keyAreaWidth = math.min(
            themeData.maxWidth,
            math.max(0.0, viewportWidth - horizontalInsets),
          );
          final textScale = media.textScaler.scale(1.0);
          final palette = MathEditorPalette.of(context);
          final sf = MathKeyboardMetrics.sf(
            keyAreaWidth: keyAreaWidth,
            viewportHeight: viewportHeight,
            textScale: textScale,
          );
          final styles = MathKeyRoleStyles.resolve(
            palette: palette,
            brightness: Theme.of(context).brightness,
            overrides: themeData,
            scaleFactor: sf,
            highContrast: media.highContrast,
          );

          final names = translation.layerNames;
          var layerIndex = names.indexOf(controller.currentLayerName);
          if (layerIndex < 0) layerIndex = 0;
          // Where keys lead to every page, the bar above them is for search.
          final tabs = _keysReachEveryPage
              ? const <MathKeyboardTab>[]
              : widget.layout.tabs;
          final showHeader =
              tabs.length > 1 ||
              widget.showSearch ||
              widget.showUndoRedo ||
              widget.showDismissButton;
          final headerHeight = showHeader
              ? MathKeyboardMetrics.headerHeight(
                  sf: sf,
                  textScale: textScale,
                  viewportHeight: viewportHeight,
                )
              : 0.0;
          final pitch = MathKeyboardMetrics.rowPitch(
            sf: sf,
            textScale: textScale,
            viewportHeight: viewportHeight,
          );
          final engineRows =
              translation.rowsByLayer[controller.currentLayerName] ??
              const <List<RowItem>>[];
          final tail =
              translation.pinnedTails[layerIndex.clamp(
                0,
                translation.pinnedTails.length - 1,
              )];
          final tailIndex = layerIndex.clamp(
            0,
            translation.tailStarts.length - 1,
          );
          final tailStart = translation.tailStarts[tailIndex];
          // A legacy tab keeps every row in the grid; a declared tail is a
          // suffix of the tab's rows.
          final scrollUnits = tailStart < 0 ? engineRows.length : tailStart;
          final edge = MathKeyboardMetrics.edgePaddingVertical(
            sf: sf,
            viewportHeight: viewportHeight,
          );
          final natural =
              headerHeight +
              MathKeyboardMetrics.headerDividerWidth +
              (scrollUnits + tail.length) * pitch +
              2 * edge;
          final cap = MathKeyboardMetrics.heightCap(viewportHeight, textScale);
          final keyboardHeight = natural < cap ? natural : cap;
          final panel = _panels.open;

          final baseTheme = buildRoleKeyboardTheme(
            styles: styles,
            role: MathKeyRole.neutral,
            textScale: textScale,
            fontFamily: _labelFontFamily(context),
            viewportHeight: viewportHeight,
          );
          final showsText = _showsText;
          final canType = _textInput?.canEnterText ?? false;
          final hasTextKey = _translatedLayout.tabs.any(
            (tab) => tab.rows.any(
              (row) =>
                  row.any((key) => key.action is MathKeyShowTextKeyboardAction),
            ),
          );
          final header = ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) => MathKeyboardHeader(
              controller: widget.controller,
              tabs: tabs,
              names: names,
              // No math page is current while the regular keyboard shows.
              currentLayerName: showsText ? '' : controller.currentLayerName,
              onTabTap: _showMathTab,
              // The shipped layouts have an Aa key. A host's own layout gets
              // the same switch here.
              onTextKeyboard: widget.allowTextKeyboard && canType && !hasTextKey
                  ? _showTextKeyboard
                  : null,
              isTextKeyboardShown: showsText,
              onOptions: widget.onPreferencesChanged == null
                  ? null
                  : () => panel == null
                        ? _panels.show(MathKeyboardPanel.options)
                        : _panels.close(),
              styles: styles,
              sf: sf,
              height: headerHeight,
              showUndoRedo: widget.showUndoRedo,
              showDismissButton: widget.showDismissButton,
              onDismiss: widget.onDismiss,
              onSwitchToDeviceKeyboard: widget.onSwitchToDeviceKeyboard,
              onSearch: widget.showSearch ? _showSearch : null,
            ),
          );

          final Widget keys;
          final panelKeys = _buildPanel(panel, styles: styles, sf: sf);
          if (panelKeys != null) {
            keys = panelKeys;
          } else if (showsText) {
            keys = LayoutBuilder(
              builder: (context, constraints) => _buildTextKeys(
                context,
                height: constraints.maxHeight,
                pitch: pitch,
                baseTheme: baseTheme,
                styles: styles,
                sf: sf,
                textScale: textScale,
              ),
            );
          } else {
            keys = LayoutBuilder(
              builder: (context, constraints) => ScrollConfiguration(
                behavior: _MathKeyboardScrollBehavior(
                  onGridController: (grid) => _gridScrollController = grid,
                  thickness: 4 * sf,
                  dragDevices: ScrollConfiguration.of(context).dragDevices,
                ),
                child: HeldKeyGestures(
                  controller: controller,
                  pageOf: (binding) => translation.pageKeys[binding],
                  // One engine keyboard holds the scrolling grid and the
                  // pinned tail: the layout's pinned root keeps the tail's
                  // rows below the grid.
                  // Math reads left to right in every language. Without this
                  // a right-to-left app draws `(` as `)`.
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: ControlTouchAreas(
                      cuts: translation.controlCuts,
                      child: LayeredKeyboard(
                        controller: controller,
                        feedback: _feedback,
                        // Keys participate in focus traversal so
                        // Tab/arrows reach them and Enter/Space activate
                        // the focused key (engine key handler). Keys do
                        // not steal focus on tap (traversal-only).
                        behavior: _behavior,
                        sizing: KeyboardSizing.stretched(
                          height: constraints.maxHeight,
                          minScale: sf,
                          maxScale: sf,
                        ),
                        theme: baseTheme,
                        semanticLabelBuilder: _semanticLabel,
                        keyBuilder: (context, definition, _) => _buildKey(
                          context,
                          definition,
                          styles: styles,
                          textScale: textScale,
                          viewportHeight: viewportHeight,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          final keyArea = _animatedLayer(
            Center(
              child: ConstrainedBox(
                key: const ValueKey<String>('math-redesign-grid-capped'),
                constraints: BoxConstraints(maxWidth: themeData.maxWidth),
                child: MediaQuery.removePadding(
                  context: context,
                  removeLeft: true,
                  removeRight: true,
                  removeBottom: true,
                  child: panelKeys != null
                      ? keys
                      : OneHandedKeys(
                          hand: widget.preferences.hand,
                          onHandChanged: (hand) => widget.onPreferencesChanged
                              ?.call(widget.preferences.copyWith(hand: hand)),
                          styles: styles,
                          sf: sf,
                          child: keys,
                        ),
                ),
              ),
            ),
            key: const ValueKey<String>('math-keyboard-layer-motion'),
          );

          final Widget headerRegion = Semantics(
            container: true,
            explicitChildNodes: true,
            role: SemanticsRole.region,
            label: tabs.length > 1 ? 'Keyboard tabs' : 'Keyboard tools',
            child: SizedBox(
              height: headerHeight,
              child: Center(
                child: ConstrainedBox(
                  key: const ValueKey<String>('math-redesign-header-capped'),
                  constraints: BoxConstraints(maxWidth: themeData.maxWidth),
                  child: header,
                ),
              ),
            ),
          );
          final keysRegion = Semantics(
            container: true,
            explicitChildNodes: true,
            role: SemanticsRole.region,
            label: showsText
                ? 'Text keyboard keys'
                : _keysRegionLabel(widget.layout.tabs, layerIndex),
            child: keyArea,
          );
          final plain = <Widget>[
            SizedBox(height: edge),
            Expanded(child: keysRegion),
            SizedBox(height: edge),
          ];

          // The search and the settings of the stick and the menu stand above
          // the keys: the keyboard grows for them and no key moves.
          if (panel == MathKeyboardPanel.search) {
            final barHeight = headerHeight == 0 ? 40.0 : headerHeight;
            final searchHeight = MathKeyboardMetrics.searchHeight(
              keyboardHeight: keyboardHeight,
              barHeight: barHeight,
              viewportHeight: viewportHeight,
            );
            return _buildFrame(
              height: searchHeight,
              styles: styles,
              children: <Widget>[
                Expanded(
                  child: _buildSearch(
                    styles: styles,
                    baseTheme: baseTheme,
                    sf: sf,
                    barHeight: barHeight,
                    keysHeight: MathKeyboardMetrics.searchKeysHeight(
                      searchHeight: searchHeight,
                      barHeight: barHeight,
                      edge: edge,
                      rowPitch: pitch,
                    ),
                    edge: edge,
                    maxWidth: themeData.maxWidth,
                  ),
                ),
                SizedBox(height: edge),
              ],
            );
          }
          if (panel == MathKeyboardPanel.controls) {
            final hasStick = !widget.hiddenOptions.contains(
              MathKeyboardOption.pointingStick,
            );
            final hasMenu =
                !widget.hiddenOptions.contains(MathKeyboardOption.radialMenu) &&
                widget.layout.tabs.any((tab) => tab.shiftable ?? false);
            final canReplaceArrows = hasArrowSubstitutes(widget.layout);
            final rowHeight = math.max(40.0, headerHeight);
            final rowCount = MathKeyboardControlsBar.rowCountOf(
              hasPointingStick: hasStick,
              hasRadialMenu: hasMenu,
              canReplaceArrows: canReplaceArrows,
            );
            final barHeight = rowCount * rowHeight;
            final withKeys = keyboardHeight - headerHeight + barHeight;
            // A short window has no room for both.
            final hasLiveKeys = withKeys <= 0.75 * viewportHeight;
            final bar = MathKeyboardControlsBar(
              preferences: widget.preferences,
              onChanged: _changeControls,
              onClose: _panels.close,
              styles: styles,
              rowHeight: rowHeight,
              hasPointingStick: hasStick,
              hasRadialMenu: hasMenu,
              canReplaceArrows: canReplaceArrows,
              hasLiveKeys: hasLiveKeys,
            );
            final cappedBar = Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: themeData.maxWidth),
                child: bar,
              ),
            );
            return _buildFrame(
              height: hasLiveKeys ? withKeys : keyboardHeight,
              styles: styles,
              children: hasLiveKeys
                  ? <Widget>[
                      SizedBox(height: barHeight, child: cappedBar),
                      ...plain,
                    ]
                  : <Widget>[
                      Expanded(child: SingleChildScrollView(child: cappedBar)),
                    ],
            );
          }
          return _buildFrame(
            height: keyboardHeight,
            styles: styles,
            children: <Widget>[if (showHeader) headerRegion, ...plain],
          );
        },
      ),
    );
  }

  /// The background, the safe area and one traversal group for [children].
  Widget _buildFrame({
    required double height,
    required MathKeyRoleStyles styles,
    required List<Widget> children,
  }) => SizedBox(
    height: height,
    child: DecoratedBox(
      key: const ValueKey<String>('math-redesign-root'),
      decoration: BoxDecoration(color: styles.keyboardBackground),
      child: SafeArea(
        top: false,
        bottom: false,
        // One reading-order traversal group covers the header targets
        // and the keys; the Focus intercept below keeps Tab/arrows traversing
        // keys (instead of bubbling to the hosting field's caret shortcuts)
        // while a key/header target holds focus. Unfocused, the field path is
        // untouched.
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleTraversalKey,
            child: KeyTouchTimes(
              clock: _touchClock,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(
                    height: MathKeyboardMetrics.headerDividerWidth,
                    color: styles.dividerColor,
                  ),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildSearch({
    required MathKeyRoleStyles styles,
    required KeyboardTheme baseTheme,
    required double sf,
    required double barHeight,
    required double keysHeight,
    required double edge,
    required double maxWidth,
  }) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: MathKeyboardSearch(
        controller: widget.controller,
        catalog: widget.templateCatalog,
        recentIds: _panels.recentIds,
        recentFormulas: widget.recentFormulas,
        group: _panels.searchGroup,
        onTemplate: _insertTemplate,
        onFormula: _insertFormula,
        onClose: _panels.close,
        styles: styles,
        keysTheme: buildTextKeyboardTheme(
          baseTheme,
          styles,
          rowHeight: keysHeight / MathKeyboardMetrics.defaultRows / sf,
        ),
        feedback: _feedback,
        clock: _touchClock.now,
        sf: sf,
        barHeight: barHeight,
        keysHeight: keysHeight,
        edge: edge,
      ),
    ),
  );

  /// The panel that takes the place of the keys, or null while they show.
  Widget? _buildPanel(
    MathKeyboardPanel? panel, {
    required MathKeyRoleStyles styles,
    required double sf,
  }) {
    switch (panel) {
      case MathKeyboardPanel.options:
        final canType = _textInput?.canEnterText ?? false;
        return MathKeyboardOptions(
          preferences: widget.preferences,
          isHapticFeedbackOn: widget.enableHapticFeedback,
          hiddenOptions: widget.hiddenOptions,
          onChanged: widget.onPreferencesChanged!,
          onClose: _panels.close,
          onSwitchToDeviceKeyboard: widget.onSwitchToDeviceKeyboard,
          onEditing: () => _panels.show(MathKeyboardPanel.editing),
          onClipboard: () => _panels.show(MathKeyboardPanel.clipboard),
          onControls: _showControls,
          onLanguages:
              widget.allowTextKeyboard &&
                  canType &&
                  textLanguagesFor(widget.textLocales).length > 1
              ? _showLanguages
              : null,
          styles: styles,
          sf: sf,
        );
      case MathKeyboardPanel.languages:
        final session = _ensureTextSession();
        return MathKeyboardLanguagePanel(
          languages: session.languages,
          selectedId: session.languageId,
          onSelected: (id) {
            session.chooseLanguage(id);
            _panels.close();
          },
          onClose: _panels.close,
          styles: styles,
          sf: sf,
        );
      case MathKeyboardPanel.editing:
        return MathKeyboardEditingPanel(
          controller: widget.controller,
          input: _input,
          onClose: _panels.close,
          styles: styles,
          sf: sf,
        );
      case MathKeyboardPanel.clipboard:
        return MathKeyboardClipboardPanel(
          copied: _panels.clipboard,
          isPrivate: _isPrivateField,
          onFormula: _insertFormula,
          onPaste: () {
            _input.paste();
            _panels.close();
          },
          onClose: _panels.close,
          styles: styles,
          sf: sf,
        );
      case MathKeyboardPanel.search || MathKeyboardPanel.controls || null:
        return null;
    }
  }
}

/// The spoken label of the key-area region for the current tab.
String _keysRegionLabel(List<MathKeyboardTab> tabs, int layerIndex) {
  if (tabs.isEmpty) return 'Keyboard keys';
  final tab = tabs[layerIndex.clamp(0, tabs.length - 1)];
  return '${tab.semanticLabel ?? tab.label} keys';
}

/// Draws the grid's always-visible, interactive scrollbar.
///
/// The engine's internal scroll view builds no scrollbar and takes no
/// controller, but it consults the ambient [ScrollConfiguration], whose
/// [ScrollableDetails] carry the scroll view's own controller.
class _MathKeyboardScrollBehavior extends MaterialScrollBehavior {
  const _MathKeyboardScrollBehavior({
    required this.onGridController,
    required this.thickness,
    required this.dragDevices,
  });

  final ValueChanged<ScrollController> onGridController;
  final double thickness;

  /// The host's drag devices, which the grid keeps honouring.
  @override
  final Set<PointerDeviceKind> dragDevices;

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final controller = details.controller;
    if (controller == null || details.direction != AxisDirection.down) {
      return child;
    }
    onGridController(controller);
    return Scrollbar(
      controller: controller,
      thumbVisibility: true,
      interactive: true,
      thickness: thickness,
      radius: const Radius.circular(2),
      child: child,
    );
  }

  @override
  bool shouldNotify(_MathKeyboardScrollBehavior oldDelegate) =>
      thickness != oldDelegate.thickness ||
      !setEquals(dragDevices, oldDelegate.dragDevices);
}
