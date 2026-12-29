/// The regular keyboard built into the math keyboard.
///
/// It is a stock phone keyboard over the engine's own text pipeline: one-shot
/// Shift with Caps Lock, automatic capitals, a double space for a period, the
/// spacebar as a cursor trackpad, symbol pages and the engine's languages
/// with their composition. [MathTextKeyboardSession] holds its state; it edits
/// the field through [MathKeyboardTextInput], so the words land in the
/// `\text{}` body or the LaTeX source the caret is in.
library;

import 'dart:async' show StreamController;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';
import 'package:flutter_layered_keyboard_languages/flutter_layered_keyboard_languages.dart'
    show KeyboardLanguages;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathKeyboardInputMode, MathKeyboardTextInput;
import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, MathKeyboardInput;
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:math_editor_core/math_editor_core.dart' show SlotSegment;

import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_keyboard_strings.dart' show MathKeyboardStrings;

const MathKeyboardStrings _text = MathKeyboardStrings.standard;

const String _mathActionId = 'math-text-to-math';

/// The languages the regular keyboard offers for [locales], in their order.
///
/// Without any of the user's languages in the catalogue it types US English,
/// and it always offers a Latin alphabet, because LaTeX source needs one.
List<KeyboardLanguage> textLanguagesFor(List<Locale> locales) {
  final registry = KeyboardLanguages.registry;
  final result = <KeyboardLanguage>[];
  for (final locale in locales) {
    final match = registry.match(<Locale>[locale]);
    if (match != null && !result.contains(match)) result.add(match);
  }
  if (!result.any(_isLatin)) result.add(KeyboardLanguages.english);
  return List<KeyboardLanguage>.unmodifiable(result);
}

bool _isLatin(KeyboardLanguage language) {
  final first = language.letters?.rows.first.first.character;
  return first != null && first.codeUnitAt(0) < 0x80;
}

/// The text the regular keyboard edits: the field, plus the composing range
/// the field knows nothing about.
class _MathTextTarget with TextTargetEditing {
  _MathTextTarget(this.input, {required this.isSource});

  final MathKeyboardTextInput input;
  final bool Function() isSource;

  TextRange _composing = TextRange.empty;
  String _composedText = '';
  TextEditingValue? _valueBeingWritten;
  bool _isDisposed = false;

  // The composer compares the value it left with the one it finds, so nothing
  // is sent here. The stream must stay open: its end also ends the word.
  final StreamController<TextEditingValue> _changes =
      StreamController<TextEditingValue>.broadcast();

  void dispose() {
    _isDisposed = true;
    _changes.close();
  }

  @override
  bool get isDisposed => _isDisposed;

  @override
  TextEditingValue readValue() {
    // The field may replace a letter in two steps and report the one between.
    if (_valueBeingWritten case final written?) return written;
    final value = input.textEditingValue;
    // An edit from elsewhere, such as undo or a hardware key, ends the word.
    if (value.text != _composedText) _composing = TextRange.empty;
    return value.copyWith(composing: _composing);
  }

  @override
  void writeValue(TextEditingValue value) {
    _composing = value.composing;
    _composedText = value.text;
    _valueBeingWritten = value;
    try {
      input.updateTextEditingValue(value);
    } finally {
      _valueBeingWritten = null;
    }
  }

  @override
  TextTargetHints get hints =>
      TextTargetHints(isAutocorrectEnabled: !isSource());

  @override
  Stream<TextEditingValue> get externalChanges => _changes.stream;

  @override
  void performAction(TextInputAction action) {}
}

/// The engine's own key icons in the icon set of the math keys.
IconData textKeyIcon(IconData icon) => switch (icon) {
  KeyboardIcons.backspace => Icons.backspace_outlined,
  KeyboardIcons.enter => Icons.keyboard_return,
  _ => icon,
};

/// The state of the regular keyboard over one field.
class MathTextKeyboardSession {
  /// Creates a keyboard that types into [textInput], and sends Enter and a
  /// Backspace at the start of the text to [input].
  MathTextKeyboardSession({
    required this.document,
    required this.textInput,
    required this.input,
    required this.onShowMath,
    required this.onChooseLanguage,
    required this.onLanguageChanged,
    required List<KeyboardLanguage> languages,
    required this.clock,
    String? languageId,
  }) : _languages = languages {
    _language = _languageById(languageId) ?? languages.first;
    _isSource = textInput.inputMode.value == MathKeyboardInputMode.latexSource;
    _target = _MathTextTarget(textInput, isSource: () => _isSource);
    controller = LayeredKeyboardController(
      keymap: _buildKeymap(),
      onActivation: _handleActivation,
      onKeyEvent: _handleKeyEvent,
      shouldReturnToDefaultLayerOnSpace: true,
      clock: clock,
    )..panels.addListener(_handlePanel);
    _composer = _createComposer();
    syncShift();
  }

  /// The controller of the document, which says where the text starts.
  final MathEditingController document;

  /// The text side of the field.
  final MathKeyboardTextInput textInput;

  /// The key side of the field, or null for a standalone keyboard.
  final MathKeyboardInput input;

  /// Called by the key back to math.
  final VoidCallback onShowMath;

  /// Called when a held spacebar asks for the languages.
  final VoidCallback onChooseLanguage;

  /// Called when the person picks a language, with its id.
  final ValueChanged<String> onLanguageChanged;

  /// Tells how long two taps are apart, on Shift and on the spacebar.
  final KeyboardClock clock;

  /// The engine controller to show in a `LayeredKeyboard`.
  late final LayeredKeyboardController controller;

  late final _MathTextTarget _target;
  late InputComposer _composer;
  List<KeyboardLanguage> _languages;
  late KeyboardLanguage _language;
  late bool _isSource;
  TextEditingValue? _lastValue;

  /// The number of key rows of the page with the most of them.
  late int rowCount;

  /// The name on the spacebar: the language, or what else is typed here.
  String get spacebarLabel =>
      _isSource ? 'LaTeX' : _language.nativeName ?? _language.name;

  /// The languages to choose from.
  List<KeyboardLanguage> get languages => _languages;

  /// The id of the language typed now.
  String get languageId => _language.id;

  /// Whether holding the spacebar offers the languages.
  ///
  /// There is nothing to choose with a single one, or in LaTeX source, which
  /// is typed on a Latin alphabet.
  bool get canChooseLanguage => _languages.length > 1 && !_isSource;

  /// Tags for finders and semantics of the keys that are not characters.
  static String? idOf(KeyBinding binding) => switch (binding.action) {
    NamedCustomAction(id: _mathActionId) => 'math',
    LayerToAction() => 'page',
    ShiftAction() => 'shift',
    BackspaceAction() => 'backspace',
    EnterAction() => 'enter',
    SpaceAction() => 'space',
    CharacterAction(:final character) => character,
    _ => null,
  };

  /// The layer a page key shows, for the press-and-slide shortcut.
  static String? pageOf(KeyBinding binding) => switch (binding.action) {
    LayerToAction(:final layerName) => layerName,
    _ => null,
  };

  /// Follows a new list of languages or a chosen one.
  void updateLanguages(List<KeyboardLanguage> languages, String? languageId) {
    final next = languages.where((language) => language.id == languageId);
    final language = next.isNotEmpty
        ? next.first
        : languages.contains(_language)
        ? _language
        : languages.first;
    final isSame = language == _language && _sameLanguages(languages);
    _languages = languages;
    if (!isSame) _setLanguage(language);
  }

  bool _sameLanguages(List<KeyboardLanguage> other) {
    if (other.length != _languages.length) return false;
    for (var i = 0; i < other.length; i++) {
      if (other[i] != _languages[i]) return false;
    }
    return true;
  }

  /// Follows the field into another kind of text.
  void syncMode() {
    final mode = textInput.inputMode.value;
    final isSource = mode == MathKeyboardInputMode.latexSource;
    if (mode != MathKeyboardInputMode.text && !isSource) return;
    if (isSource != _isSource) {
      _isSource = isSource;
      controller.keymap = _buildKeymap();
      _replaceComposer();
    } else {
      controller.resetLayers();
    }
    _lastValue = null;
    syncShift();
  }

  /// Turns automatic Shift on or off for the place of the caret.
  ///
  /// Call it after a change this keyboard did not make.
  void syncShift() {
    final value = _target.value;
    if (value == _lastValue) return;
    _lastValue = value;
    if (controller.isCapsLocked) return;
    controller.setShift(
      InputComposer.shouldCapitalize(
        value,
        textCapitalization: _capitalizationAt(value),
      ),
      isAutomatic: true,
    );
  }

  /// Sentences start with a capital, but the words inside a formula, such as
  /// "if" and "otherwise", do not start one.
  TextCapitalization _capitalizationAt(TextEditingValue value) {
    if (_isSource) return TextCapitalization.none;
    final caret = value.selection.isValid
        ? value.selection.start
        : value.text.length;
    final hasTextBefore = value.text
        .substring(0, caret.clamp(0, value.text.length))
        .trim()
        .isNotEmpty;
    return hasTextBefore || _isAtDocumentStart
        ? TextCapitalization.sentences
        : TextCapitalization.none;
  }

  bool get _isAtDocumentStart {
    final path = document.selection.extent.slotPath;
    final children = document.document.root.children;
    if (path.length != 1 || children.isEmpty) return false;
    final SlotSegment segment = path.first;
    return children.first.id == segment.nodeId;
  }

  InputComposer _createComposer() => InputComposer(
    enableDoubleSpacePeriod: true,
    clock: clock,
    stages: _isSource ? const [] : _language.createInputStages(),
  );

  void _replaceComposer() {
    _target.finishComposing();
    _composer.dispose();
    _composer = _createComposer();
  }

  KeyboardLanguage? _languageById(String? id) {
    for (final language in _languages) {
      if (language.id == id) return language;
    }
    return null;
  }

  /// Types the language with [id] from now on, and says so.
  void chooseLanguage(String id) {
    final language = _languageById(id);
    if (language == null || language == _language) return;
    _finishWord();
    _setLanguage(language);
    onLanguageChanged(id);
  }

  void _setLanguage(KeyboardLanguage language) {
    _language = language;
    controller.keymap = _buildKeymap();
    _replaceComposer();
    _lastValue = null;
    syncShift();
  }

  /// A held spacebar opens the engine's language panel.
  ///
  /// A panel of the engine takes the focus, and the field would close its
  /// input and commit what is being typed. So it is closed before the engine
  /// shows it, and the keyboard shows its own.
  void _handlePanel() {
    if (controller.panels.topPanelId != KeyboardPanelIds.language) return;
    controller.panels.closeAll();
    onChooseLanguage();
  }

  /// The long press of a screen reader arrives as an event.
  void _handleKeyEvent(LayeredKeyboardEvent event) {
    if (event.type == LayeredKeyboardEventType.keyLongPress &&
        event.binding.action is SpaceAction &&
        canChooseLanguage) {
      onChooseLanguage();
    }
  }

  void _handleActivation(LayeredKeyboardEvent event) {
    switch (event.effectiveAction) {
      case EnterAction():
        if (event.type == LayeredKeyboardEventType.keyRepeat) return;
        _finishWord();
        input.submit();
        return;
      case NamedCustomAction(id: _mathActionId):
        _finishWord();
        onShowMath();
        return;
      case BackspaceAction() || DeleteWordAction()
          when _target.value.selection.isCollapsed &&
              _target.value.selection.start <= 0:
        // Nothing left to delete in the text: like in any editor, Backspace
        // goes on with what is before it.
        if (!_isSource) input.backspace();
        return;
      default:
        break;
    }
    final value = _target.value;
    final shift = _composer.applyEventToTarget(
      _target,
      event,
      textCapitalization: _capitalizationAt(value),
    );
    _lastValue = _target.value;
    if (shift == null || controller.isCapsLocked) return;
    controller.setShift(
      InputComposer.shouldCapitalize(
        _lastValue!,
        textCapitalization: _capitalizationAt(_lastValue!),
      ),
      isAutomatic: true,
    );
  }

  void _finishWord() {
    _target.finishComposing();
    _composer.reset();
  }

  // --- Keymap ----------------------------------------------------------------

  Keymap _buildKeymap() {
    final letters =
        (_isSource
                ? _languages.firstWhere(
                    _isLatin,
                    orElse: () => KeyboardLanguages.english,
                  )
                : _language)
            .letters ??
        KeyboardLanguages.english.letters!;
    final rows = letters.buildRows()..removeLast();
    rowCount = rows.length + 1;
    final symbols = UsEnKeymap.standard;
    return Keymap(
      name: 'math-text',
      defaultLayerName: 'default',
      layers: <KeyboardLayer>[
        KeyboardLayer.rows('default', <List<RowItem>>[
          ...rows,
          _bottomRow('?123', 'symbols', letters),
        ], pinnedRowCount: 1),
        for (final name in const <String>['symbols', 'symbolsAlt'])
          KeyboardLayer.rows(
            name,
            <List<RowItem>>[
              ..._symbolRows(letters, symbols.layer(name)!),
              _bottomRow('ABC', 'default', letters),
            ],
            pinnedRowCount: 1,
            showKeyHints: false,
          ),
      ],
    );
  }

  /// The key rows of a symbol page, without its own bottom row.
  ///
  /// The engine names the slots of a page by row and column. The keys at both
  /// ends of the third row are half again as wide, as on the letters page.
  static List<List<RowItem>> _symbolRows(
    LetterKeymap letters,
    KeyboardLayer layer,
  ) => <List<RowItem>>[
    for (var row = 0; row < 3; row++)
      <RowItem>[
        for (
          var column = 0;
          layer.bindings['auto:$row:$column'] != null;
          column++
        )
          _symbolItem(layer.bindings['auto:$row:$column']!),
      ],
  ];

  static RowItem _symbolItem(KeyBinding key) => switch (key.action) {
    LayerToAction() || BackspaceAction() => RowSpan(key, 1.5),
    _ => key,
  };

  /// The label of a key that shows another page, as on the math pages.
  static KeyLabelBuilder _switchLabel(String label) =>
      (context, info) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: info.color,
            fontSize: MathKeyboardMetrics.functionNameSize * info.scaleFactor,
          ),
        ),
      );

  /// The spacebar with the name of the language.
  ///
  /// The globe beside it says that there are others and that they are here. It
  /// is part of the label, because a key of its own would take room from the
  /// spacebar.
  KeyBinding _spaceKey() => canChooseLanguage
      ? KeyBinding(
          action: const KeyboardAction.space(),
          semanticLabel: _text.label('key.spaceLanguage'),
          showLongPressSemantics: true,
          labelBuilder: (context, info) {
            final color =
                LayeredKeyboardScope.of(context).theme.spacebarLabelColor ??
                info.color;
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.language,
                    size: 15 * info.scaleFactor,
                    color: color,
                  ),
                  SizedBox(width: 5 * info.scaleFactor),
                  Text(
                    spacebarLabel,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      color: color,
                      fontSize: 12.5 * info.scaleFactor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            );
          },
        )
      : const KeyBinding.space();

  /// The bottom row, with the same switch at the same place as the math pages.
  List<RowItem> _bottomRow(
    String pageLabel,
    String pageLayer,
    LetterKeymap letters,
  ) {
    final page = RowSpan(
      KeyBinding(
        action: KeyboardAction.layerTo(pageLayer),
        label: pageLabel,
        labelBuilder: _switchLabel(pageLabel),
        role: KeyRole.action,
      ),
      1.1,
    );
    final math = RowSpan(
      KeyBinding(
        action: const KeyboardAction.custom(_mathActionId),
        label: '√x',
        labelBuilder: _switchLabel('√x'),
        semanticLabel: _text.label('key.mathKeyboard'),
        role: KeyRole.action,
        showPressPopup: false,
      ),
      1.1,
    );
    // `√x` stands where the math pages have the `Aa` key, so the same spot
    // switches both ways.
    if (_isSource) {
      return <RowItem>[
        page,
        const KeyBinding(action: KeyboardAction.character(r'\'), label: r'\'),
        math,
        const KeyBinding(action: KeyboardAction.character('{'), label: '{'),
        const KeyBinding(action: KeyboardAction.character('}'), label: '}'),
        const RowSpan(KeyBinding.space(), 1.6),
        const KeyBinding(action: KeyboardAction.character('^'), label: '^'),
        const KeyBinding(action: KeyboardAction.character('_'), label: '_'),
        const RowSpan(KeyBinding.enter(), 1.2),
      ];
    }
    return <RowItem>[
      page,
      letters.comma ?? UsEnKeymap.commaKey,
      math,
      RowSpan(_spaceKey(), 4.2),
      letters.period ?? UsEnKeymap.periodKey,
      const RowSpan(KeyBinding.enter(), 1.6),
    ];
  }

  /// Releases the engine controller and the composition.
  void dispose() {
    _composer.dispose();
    _target.dispose();
    controller.dispose();
  }
}
