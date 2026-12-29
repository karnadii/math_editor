/// Immutable configuration objects and presets for the virtual math keyboard.
///
/// A [MathKeyboardLayout] is an ordered set of [MathKeyboardTab]s, each holding
/// rows of [MathKeyConfig]s. Presets are deliberately `final` rather than
/// `const`: a key's [MathKeyAction] holds a closure created here, and Dart has
/// no constant closures.
library;

import 'package:collection/collection.dart' show DeepCollectionEquality;
import 'package:flutter/widgets.dart' show IconData, TraversalDirection;
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:math_editor_core/math_editor_core.dart'
    show MathDecimalSeparator;
import 'package:meta/meta.dart';

import 'package:flutter_math_editor/flutter_math_editor.dart';

import 'controller_keyboard_input.dart' show insertTemplateFromLatex;

import 'math_key_role_styles.dart' show MathKeyRole;
import 'math_keyboard_presets.dart'
    show redesignedBasicLayout, redesignedStandardLayout;

/// What a key does, as declared by a layout author.
///
/// The behavior drives the pinned tail, the engine action chosen by the
/// translator and dispatcher special-casing. It is deliberately separate from
/// the visual [MathKeyRole]: a Backspace key may be themed as a function key,
/// and Enter as primary, without changing what the key does.
///
/// Input and tab keys declare a [MathKeyConfig.action]; every other behavior is
/// fully described by the behavior itself and asserts that it carries no
/// action.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathKeyBehavior {
  const MathKeyBehavior._(this.name);

  /// Runs the key's [MathKeyAction].
  static const MathKeyBehavior input = MathKeyBehavior._('input');

  /// Toggles the sticky Shift modifier.
  static const MathKeyBehavior shift = MathKeyBehavior._('shift');

  /// Deletes backward and repeats while held.
  static const MathKeyBehavior backspace = MathKeyBehavior._('backspace');

  /// Submits the current input.
  static const MathKeyBehavior enter = MathKeyBehavior._('enter');

  /// An invisible flex spacer with no action.
  static const MathKeyBehavior gap = MathKeyBehavior._('gap');

  /// Moves the caret or suggestion highlight left and repeats while held.
  static const MathKeyBehavior moveLeft = MathKeyBehavior._('moveLeft');

  /// Moves the caret or suggestion highlight right and repeats while held.
  static const MathKeyBehavior moveRight = MathKeyBehavior._('moveRight');

  /// Moves the caret up and repeats while held.
  static const MathKeyBehavior moveUp = MathKeyBehavior._('moveUp');

  /// Moves the caret down and repeats while held.
  static const MathKeyBehavior moveDown = MathKeyBehavior._('moveDown');

  /// Commits a buffer, jumps to the next placeholder, or moves focus.
  static const MathKeyBehavior tab = MathKeyBehavior._('tab');

  /// Every value of this release, in display order. The list can grow.
  static const List<MathKeyBehavior> values = <MathKeyBehavior>[
    input,
    shift,
    backspace,
    enter,
    gap,
    moveLeft,
    moveRight,
    moveUp,
    moveDown,
    tab,
  ];

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathKeyBehavior.$name';
}

/// The visual face of a math key.
///
/// Sealed so a face is always exactly one of [TextFace], [LatexFace] or
/// [IconFace]; rendering never guesses between them from null sentinels.
sealed class MathKeyFace {
  const MathKeyFace();
}

/// Never created. Keeps a `switch` over [MathKeyFace] in a host app from being
/// exhaustive, so a later release can add a face.
abstract final class FutureMathKeyFace extends MathKeyFace {
  FutureMathKeyFace._();
}

/// Plain text drawn with the keyboard's themed typography.
final class TextFace extends MathKeyFace {
  /// Creates a text face.
  const TextFace(this.text, {this.isItalic = false});

  /// The text to draw.
  final String text;

  /// Whether to draw the text the way a formula draws a variable.
  ///
  /// The letters of the `abc` tab use it, so nobody mistakes them for the
  /// letters of the regular keyboard, which type words.
  final bool isItalic;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TextFace && other.text == text && other.isItalic == isItalic;

  @override
  int get hashCode => Object.hash(TextFace, text, isItalic);
}

/// LaTeX drawn through `MathKeycap`.
final class LatexFace extends MathKeyFace {
  /// Creates a LaTeX face.
  const LatexFace(this.latex);

  /// The LaTeX to draw.
  final String latex;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is LatexFace && other.latex == latex;

  @override
  int get hashCode => Object.hash(LatexFace, latex);
}

/// A Material icon, optionally replaced while a modifier is latched.
final class IconFace extends MathKeyFace {
  /// Creates an icon face.
  const IconFace(this.icon, {this.activeIcon});

  /// The resting icon.
  final IconData icon;

  /// The icon shown while Shift or Caps Lock is latched, if different.
  final IconData? activeIcon;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IconFace && other.icon == icon && other.activeIcon == activeIcon;

  @override
  int get hashCode => Object.hash(IconFace, icon, activeIcon);
}

/// What an input or tab key does.
///
/// The hierarchy is closed: a key declares exactly one of the three shapes, so
/// dispatch never has to reproduce a `character` > `onInputTap` > `onTap`
/// precedence from nullable fields.
sealed class MathKeyAction {
  const MathKeyAction();
}

/// Never created. Keeps a `switch` over [MathKeyAction] in a host app from
/// being exhaustive, so a later release can add an action.
abstract final class FutureMathKeyAction extends MathKeyAction {
  FutureMathKeyAction._();
}

/// Types one printable character.
///
/// A hosted keyboard types [character] through the field's hardware input path. A standalone keyboard runs [onController], which defaults to
/// inserting the symbol.
final class MathKeyCharacterAction extends MathKeyAction {
  /// Creates a character action.
  const MathKeyCharacterAction(this.character, {this.onController});

  /// The character to type.
  final String character;

  /// The standalone fallback; defaults to `insertSymbol(character)`.
  final void Function(MathEditingController controller)? onController;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathKeyCharacterAction &&
          other.character == character &&
          identical(other.onController, onController);

  @override
  int get hashCode =>
      Object.hash(MathKeyCharacterAction, character, onController);
}

/// Runs a field-aware pair: the standalone controller path and the hosted sink
/// path.
final class MathKeyFieldAction extends MathKeyAction {
  /// Creates a field action from its standalone and hosted callbacks.
  const MathKeyFieldAction({required this.onController, required this.onInput});

  /// Runs in a standalone keyboard, against the field's controller.
  final void Function(MathEditingController controller) onController;

  /// Runs in a hosted keyboard, through the hardware input sink.
  final void Function(MathKeyboardInput input) onInput;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathKeyFieldAction &&
          identical(other.onController, onController) &&
          identical(other.onInput, onInput);

  @override
  int get hashCode => Object.hash(MathKeyFieldAction, onController, onInput);
}

/// Runs one controller callback.
///
/// When hosted, dispatch keeps the guard against an active raw-source
/// transaction: the callback is skipped while the field owns a transient edit.
final class MathKeyControllerAction extends MathKeyAction {
  /// Creates a controller action.
  const MathKeyControllerAction(this.onTap);

  /// The callback, invoked with the active field's controller.
  final void Function(MathEditingController controller) onTap;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathKeyControllerAction && identical(other.onTap, onTap);

  @override
  int get hashCode => Object.hash(MathKeyControllerAction, onTap);
}

/// Shows another tab of the layout, like the `abc` and `123` keys of a phone
/// keyboard.
///
/// A tap stays on the tab. Pressing the key, sliding to a key of the tab that
/// opens and lifting there types that key and comes back.
final class MathKeyShowTabAction extends MathKeyAction {
  /// Creates an action that shows the tab whose [MathKeyboardTab.id] is
  /// [tabId].
  ///
  /// A key whose tab the layout does not have does nothing.
  const MathKeyShowTabAction(this.tabId);

  /// The [MathKeyboardTab.id] to show.
  final String tabId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathKeyShowTabAction && other.tabId == tabId;

  @override
  int get hashCode => Object.hash(MathKeyShowTabAction, tabId);
}

/// Switches to the built-in regular keyboard, to type words.
///
/// In math it starts a `\text{}` body at the caret. The regular keyboard has
/// the key back to math at the same place. Where the field cannot hold text
/// the key is left out and its neighbour takes its room.
final class MathKeyShowTextKeyboardAction extends MathKeyAction {
  /// Creates the action.
  const MathKeyShowTextKeyboardAction();

  @override
  bool operator ==(Object other) => other is MathKeyShowTextKeyboardAction;

  @override
  int get hashCode => (MathKeyShowTextKeyboardAction).hashCode;
}

/// Immutable description of one key on the virtual math keyboard.
///
/// [face] is the key's visual content and [action] is what an input or tab key
/// does. [behavior] is the semantic discriminator: it drives the pinned tail,
/// translation and dispatch. [alternates] are shown in a popup after a long
/// press.
@immutable
final class MathKeyConfig {
  /// Creates a key configuration.
  ///
  /// [face] is required. An [IconFace] also requires [semanticLabel], since it
  /// has nothing else to announce. [action] is required for [MathKeyBehavior.input] and
  /// [MathKeyBehavior.tab] keys and must be null for every other behavior;
  /// [flex] must be strictly positive.
  const MathKeyConfig({
    required this.face,
    this.action,
    this.behavior = MathKeyBehavior.input,
    this.id,
    this.semanticLabel,
    this.tooltip,
    this.alternates = const <MathKeyConfig>[],
    this.shifted,
    this.caption,
    this.hint,
    this.templateGroup,
    this.role = MathKeyRole.neutral,
    this.flex = 1.0,
    this.showPressPopup,
  }) : assert(flex > 0, 'MathKeyConfig.flex must be > 0'),
       assert(
         face is! IconFace || (semanticLabel != null && semanticLabel != ''),
         'MathKeyConfig.semanticLabel is required for an IconFace',
       ),
       assert(
         behavior == MathKeyBehavior.input || behavior == MathKeyBehavior.tab
             ? action != null
             : action == null,
         'MathKeyConfig.action is required for input and tab keys and must be '
         'null for $behavior',
       );

  /// Creates an invisible flex spacer, used to separate key clusters.
  ///
  /// Its default flex is the 0.3 cluster gap.
  const MathKeyConfig.gap({double flex = 0.3})
    : this(
        face: const LatexFace(''),
        behavior: MathKeyBehavior.gap,
        flex: flex,
      );

  /// Creates a sticky Shift key with a Material arrow-up icon.
  ///
  /// Pass [shifted] on a letter key, not here: a Shift key's own visual state is
  /// driven by the engine's `isUpperCase` flag and [IconFace.activeIcon].
  const MathKeyConfig.shift({
    String? id,
    MathKeyFace face = const IconFace(
      Icons.arrow_upward,
      activeIcon: Icons.keyboard_capslock,
    ),
    bool? showPressPopup,
    String? semanticLabel,
    String? tooltip,
    String? caption,
    String? hint,
    MathKeyRole? role,
    double flex = 1.0,
  }) : this(
         id: id,
         face: face,
         showPressPopup: showPressPopup,
         semanticLabel: semanticLabel ?? 'Shift',
         tooltip: tooltip ?? 'Shift',
         caption: caption,
         hint: hint,
         role: role ?? MathKeyRole.function,
         flex: flex,
         behavior: MathKeyBehavior.shift,
       );

  /// Creates a Backspace key with a Material backspace icon.
  ///
  /// The engine's BackspaceAction deletes through the active sink (or the
  /// controller when standalone), so the key carries no action of its own.
  const MathKeyConfig.backspace({
    String? id,
    MathKeyFace face = const IconFace(Icons.backspace_outlined),
    bool? showPressPopup,
    String? semanticLabel,
    String? caption,
    String? hint,
    MathKeyRole? role,
    double flex = 1.0,
  }) : this(
         id: id,
         face: face,
         showPressPopup: showPressPopup,
         semanticLabel: semanticLabel ?? 'Backspace',
         caption: caption,
         hint: hint,
         role: role ?? MathKeyRole.function,
         flex: flex,
         behavior: MathKeyBehavior.backspace,
       );

  /// Creates an Enter key with a Material return icon in the primary role.
  const MathKeyConfig.enter({
    String? id,
    MathKeyFace face = const IconFace(Icons.keyboard_return),
    bool? showPressPopup,
    String? semanticLabel,
    String? caption,
    String? hint,
    MathKeyRole? role,
    double flex = 1.0,
  }) : this(
         id: id,
         face: face,
         showPressPopup: showPressPopup,
         semanticLabel: semanticLabel ?? 'Enter',
         caption: caption,
         hint: hint,
         role: role ?? MathKeyRole.primary,
         flex: flex,
         behavior: MathKeyBehavior.enter,
       );

  /// The key's visual content.
  final MathKeyFace face;

  /// What an input or tab key does; null for every other behavior.
  final MathKeyAction? action;

  /// The semantic discriminator that drives translation and dispatch.
  final MathKeyBehavior behavior;

  /// Stable finder and dispatch id suffix used by the keyboard
  /// (`<tabId>.<keyId>`).
  ///
  /// Null falls back to `r<row>c<col>` in the translator's identity map. The
  /// generated value is deterministic for a given layout.
  final String? id;

  /// Spoken label for assistive technology.
  ///
  /// Optional for text and LaTeX faces, whose content is announced when this is
  /// null, and required for an [IconFace].
  final String? semanticLabel;

  /// Optional plain-language tooltip shown on hover or long-press.
  final String? tooltip;

  /// Keys revealed in a popup after a long press.
  final List<MathKeyConfig> alternates;

  /// Configuration whose face is shown while Shift is latched.
  ///
  /// Takes precedence over the first-alternate rule in both the translator and
  /// dispatcher.
  final MathKeyConfig? shifted;

  /// Small second line drawn under the glyph.
  ///
  /// Visual only: it is never used as a semantic label and hidden below a
  /// laid-out width of 48 dp.
  final String? caption;

  /// Text of the alternate-hint badge drawn in the key's top-right corner.
  ///
  /// Null derives it from the first alternate's [TextFace] text or
  /// [MathKeyCharacterAction] character, else no hint. An empty string
  /// suppresses the hint explicitly.
  final String? hint;

  /// Template-picker group a long press on this key opens.
  ///
  /// Null keeps the ordinary long-press meaning: a key without alternates runs
  /// its action. When set and the keyboard has a template picker, a long press
  /// opens the picker filtered to this group instead of running the action.
  /// The engine only long-presses keys without alternates, so a key with an
  /// alternates popup keeps that popup.
  final String? templateGroup;

  /// Colour role of this key. Defaults to neutral, so a layout
  /// that opts into no role keeps the plain appearance.
  final MathKeyRole role;

  /// Relative width of the key. Must be greater than zero; defaults to 1.
  final double flex;

  /// Per-key press-balloon policy.
  ///
  /// Null keeps the engine's rule: a plain-text face of an input key shows one.
  /// Explicit true or false wins; the keyboard-wide `showPressPopups` switch
  /// still applies.
  final bool? showPressPopup;

  /// Returns a copy with the supplied fields replaced.
  ///
  /// Null parameters retain the current value. Callback identity is preserved
  /// unless a replacement action is supplied.
  MathKeyConfig copyWith({
    MathKeyFace? face,
    MathKeyAction? action,
    MathKeyBehavior? behavior,
    String? id,
    String? semanticLabel,
    String? tooltip,
    List<MathKeyConfig>? alternates,
    MathKeyConfig? shifted,
    String? caption,
    String? hint,
    String? templateGroup,
    MathKeyRole? role,
    double? flex,
    bool? showPressPopup,
  }) {
    final nextBehavior = behavior ?? this.behavior;
    final takesAction =
        nextBehavior == MathKeyBehavior.input ||
        nextBehavior == MathKeyBehavior.tab;
    return MathKeyConfig(
      face: face ?? this.face,
      // A behavior change drops an action the new behavior cannot run; an
      // explicit action still has to be supplied when moving back to input.
      action: takesAction ? action ?? this.action : null,
      behavior: nextBehavior,
      id: id ?? this.id,
      semanticLabel: semanticLabel ?? this.semanticLabel,
      tooltip: tooltip ?? this.tooltip,
      alternates: alternates ?? this.alternates,
      shifted: shifted ?? this.shifted,
      caption: caption ?? this.caption,
      hint: hint ?? this.hint,
      templateGroup: templateGroup ?? this.templateGroup,
      role: role ?? this.role,
      flex: flex ?? this.flex,
      showPressPopup: showPressPopup ?? this.showPressPopup,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathKeyConfig &&
          other.face == face &&
          other.action == action &&
          other.behavior == behavior &&
          other.id == id &&
          other.semanticLabel == semanticLabel &&
          other.tooltip == tooltip &&
          const DeepCollectionEquality().equals(other.alternates, alternates) &&
          other.shifted == shifted &&
          other.caption == caption &&
          other.hint == hint &&
          other.templateGroup == templateGroup &&
          other.role == role &&
          other.flex == flex &&
          other.showPressPopup == showPressPopup;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    runtimeType,
    face,
    action,
    behavior,
    id,
    semanticLabel,
    tooltip,
    const DeepCollectionEquality().hash(alternates),
    shifted,
    caption,
    hint,
    templateGroup,
    role,
    flex,
    showPressPopup,
  ]);

  /// The label announced for this key.
  ///
  /// [semanticLabel] always wins; otherwise the face's own content is
  /// announced. [caption] is never announced. An icon face always has a
  /// [semanticLabel], so its empty fallback is unreachable.
  String get effectiveSemanticLabel {
    final label = semanticLabel;
    if (label != null && label.isNotEmpty) return label;
    return switch (face) {
      TextFace(:final text) => text,
      LatexFace(:final latex) => latex,
      IconFace() || FutureMathKeyFace() => '',
    };
  }
}

/// A single keyboard tab: a visible label and its rows of keys.
@immutable
final class MathKeyboardTab {
  /// Creates a tab.
  ///
  /// [id], [semanticLabel] and [shiftable] are optional. Leaving [id] null
  /// uses the tab index for stable finder/dispatch ids; [semanticLabel] falls
  /// back to `'$label tab'`. A null [shiftable] means false.
  const MathKeyboardTab({
    required this.label,
    required this.rows,
    this.id,
    this.semanticLabel,
    this.shiftable,
    this.returnsAfterInput = false,
  });

  /// Short text shown in the tab bar, e.g. `Basic`.
  final String label;

  /// Keys grouped into rows, laid out top to bottom.
  ///
  /// A host-constructed tab owns this list. The shipped presets pass
  /// unmodifiable rows, so mutating `MathKeyboardLayout.standard` or `.basic`
  /// throws.
  final List<List<MathKeyConfig>> rows;

  /// Stable finder id for this tab. Falls back to the tab index.
  final String? id;

  /// Spoken label for the tab. Falls back to [label].
  final String? semanticLabel;

  /// Whether keys on this tab swap to their shifted label when Shift is
  /// latched. Null is false; the visible [label] never changes behavior.
  final bool? shiftable;

  /// Whether typing one key of this tab goes back to the tab before it.
  ///
  /// It suits a tab people visit for one thing at a time, such as a function
  /// or a matrix: the argument is typed on the tab they came from. Arrows,
  /// Tab, Backspace and the other keys with [MathKeyRole.function] stay.
  final bool returnsAfterInput;
}

/// An ordered set of tabs displayed by `MathKeyboard`.
@immutable
final class MathKeyboardLayout {
  /// Creates a layout from [tabs].
  const MathKeyboardLayout(this.tabs);

  /// The four redesigned tabs: `123`, `f(x)`, `abc` and `αβγ`.
  ///
  /// The layout object itself is defined once in `math_keyboard_presets.dart`
  /// as [redesignedStandardLayout]; this field is the public name for it.
  static final MathKeyboardLayout standard = redesignedStandardLayout;

  /// Only the `123` tab, as a calculator number pad.
  static final MathKeyboardLayout basic = redesignedBasicLayout;

  /// Tabs in display order.
  ///
  /// A host-constructed layout owns this list. The shipped presets pass an
  /// unmodifiable list, so mutating `MathKeyboardLayout.standard` or `.basic`
  /// throws.
  final List<MathKeyboardTab> tabs;

  /// Returns this layout with every decimal key face showing [separator].
  ///
  /// A decimal key is any key whose action types the canonical `.` and whose
  /// face is plain text. Its action is unchanged, so the key still inserts the
  /// canonical dot into the AST and LaTeX. [MathDecimalSeparator.dot]
  /// returns this same layout; every other separator returns a new,
  /// structurally equal layout without mutating the preset.
  MathKeyboardLayout withDecimalSeparator(MathDecimalSeparator separator) {
    if (separator == MathDecimalSeparator.dot) return this;
    return MathKeyboardLayout(<MathKeyboardTab>[
      for (final tab in tabs)
        MathKeyboardTab(
          label: tab.label,
          rows: <List<MathKeyConfig>>[
            for (final row in tab.rows)
              List<MathKeyConfig>.unmodifiable(
                row.map((key) => _withDecimalSeparator(key, separator)),
              ),
          ],
          id: tab.id,
          semanticLabel: tab.semanticLabel,
          shiftable: tab.shiftable,
          returnsAfterInput: tab.returnsAfterInput,
        ),
    ]);
  }
}

/// Returns [key] with its decimal face showing [separator].
///
/// Alternates and shifted keys are visited too, since a host layout may put
/// the decimal key in a popup. Every other key is returned unchanged.
MathKeyConfig _withDecimalSeparator(
  MathKeyConfig key,
  MathDecimalSeparator separator,
) {
  final action = key.action;
  final isDecimalKey =
      action is MathKeyCharacterAction && action.character == '.';
  final face = isDecimalKey && key.face is TextFace
      ? TextFace(separator.glyph, isItalic: (key.face as TextFace).isItalic)
      : key.face;
  final alternates = <MathKeyConfig>[
    for (final alternate in key.alternates)
      _withDecimalSeparator(alternate, separator),
  ];
  final shifted = key.shifted == null
      ? null
      : _withDecimalSeparator(key.shifted!, separator);
  var alternatesChanged = alternates.length != key.alternates.length;
  if (!alternatesChanged) {
    for (var i = 0; i < alternates.length; i++) {
      if (!identical(alternates[i], key.alternates[i])) {
        alternatesChanged = true;
        break;
      }
    }
  }
  if (face == key.face && !alternatesChanged && shifted == key.shifted) {
    return key;
  }
  return key.copyWith(
    face: face,
    alternates: List<MathKeyConfig>.unmodifiable(alternates),
    shifted: shifted,
  );
}

// --- Preset construction helpers -------------------------------------------

/// Builds a key from the explicit model with unmodifiable alternates.
///
/// This is the only preset construction helper; the shipped presets and the
/// legacy completeness inventory both go through it so no second key shape
/// survives.
MathKeyConfig presetKey({
  required MathKeyFace face,
  required MathKeyAction? action,
  required String semanticLabel,
  MathKeyBehavior behavior = MathKeyBehavior.input,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  String? id,
  String? caption,
  String? hint,
  String? templateGroup,
  MathKeyRole? role,
  double flex = 1.0,
  MathKeyConfig? shifted,
  String? tooltip,
  bool? showPressPopup,
}) => MathKeyConfig(
  face: face,
  action: action,
  behavior: behavior,
  semanticLabel: semanticLabel,
  alternates: List<MathKeyConfig>.unmodifiable(alternates),
  id: id,
  caption: caption,
  hint: hint,
  templateGroup: templateGroup,
  role: role ?? MathKeyRole.neutral,
  flex: flex,
  shifted: shifted,
  tooltip: tooltip,
  showPressPopup: showPressPopup,
);

/// Inserts [latex] as a command-style key (cancel an open buffer first).
MathKeyFieldAction presetInsert(String latex, {bool paste = false}) =>
    MathKeyFieldAction(
      onController: (MathEditingController controller) =>
          controller.insertLatex(latex),
      onInput: (input) => input.insertLatex(latex, cancelBuffer: !paste),
    );

/// Inserts a single [symbol] through the same path as the hardware key.
MathKeyFieldAction presetSymbol(String symbol) => MathKeyFieldAction(
  onController: (MathEditingController controller) =>
      controller.insertSymbol(symbol),
  onInput: (input) => input.insertSymbol(symbol),
);

/// Inserts an empty template key's structure and leaves the caret in its first
/// slot. The LaTeX is decoded with the controller's own id namespace
/// so the inserted node cannot collide with the document's existing ids.
void presetInsertTemplate(MathEditingController controller, String latex) {
  insertTemplateFromLatex(controller, latex);
}

/// A template key action shared by the standalone and hosted keyboard paths.
MathKeyFieldAction presetTemplate(String latex) => MathKeyFieldAction(
  onController: (controller) => presetInsertTemplate(controller, latex),
  onInput: (input) => input.insertTemplate(latex),
);

/// A matrix key action: the grid helper creates empty cells and enters the
/// first one, so both keyboard paths share it.
MathKeyFieldAction presetMatrix(String environment) => MathKeyFieldAction(
  onController: (controller) => controller.insertMatrix(environment),
  onInput: (input) => input.insertMatrix(environment),
);

/// Inserts a calculator function call as one atomic edit.
///
/// Both paths call the controller's single state transform, so a tap is one
/// undo snapshot and a non-collapsed selection is wrapped inside the call. A
/// hosted field commits an active raw session first.
MathKeyFieldAction presetCalculatorFunction(
  String name, {
  bool binary = false,
}) => MathKeyFieldAction(
  onController: (controller) =>
      controller.insertCalculatorFunction(name, binary: binary),
  onInput: (input) => input.insertCalculatorFunction(name, binary: binary),
);

/// Builds a pre-redesign key for [buildLegacyStandardLayout].
///
/// The completeness inventory predates this model, so this adapter maps its
/// legacy declaration shape onto explicit faces and actions. It is internal:
/// the shipped presets declare the model directly.
MathKeyConfig legacyPresetKey(
  String labelLatex,
  Object onTap, {
  required String semanticLabel,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  bool isTab = false,
  void Function(MathKeyboardInput input)? onInputTap,
  String? id,
  String? labelText,
  MathKeyFace? face,
  IconData? icon,
  IconData? activeIcon,
  String? caption,
  String? hint,
  MathKeyRole? role,
  double flex = 1.0,
  MathKeyConfig? shifted,
  MathKeyBehavior behavior = MathKeyBehavior.input,
  String? character,
  String? tooltip,
  bool? showPressPopup,
}) {
  final void Function(MathEditingController) controllerAction;
  void Function(MathKeyboardInput)? sinkAction;
  if (onTap is MathKeyFieldAction) {
    controllerAction = onTap.onController;
    sinkAction = onTap.onInput;
  } else {
    controllerAction = onTap as void Function(MathEditingController);
    sinkAction = onInputTap;
  }
  // The old inventory attached a hardware character to every printable
  // single-character LaTeX keycap after building the layout.
  final resolvedCharacter =
      character ??
      (labelLatex.length == 1 &&
              labelLatex.codeUnitAt(0) >= 0x20 &&
              labelLatex.codeUnitAt(0) <= 0x7E
          ? labelLatex
          : null);
  final MathKeyFace resolvedFace;
  if (face != null) {
    resolvedFace = face;
  } else if (icon != null) {
    resolvedFace = IconFace(icon, activeIcon: activeIcon);
  } else if (labelText != null && labelText.isNotEmpty) {
    resolvedFace = TextFace(labelText);
  } else {
    resolvedFace = LatexFace(labelLatex);
  }
  final takesAction =
      behavior == MathKeyBehavior.input || behavior == MathKeyBehavior.tab;
  final MathKeyAction? action;
  if (!takesAction) {
    action = null;
  } else if (resolvedCharacter != null) {
    action = MathKeyCharacterAction(
      resolvedCharacter,
      onController: controllerAction,
    );
  } else if (sinkAction != null) {
    action = MathKeyFieldAction(
      onController: controllerAction,
      onInput: sinkAction,
    );
  } else {
    action = MathKeyControllerAction(controllerAction);
  }
  return MathKeyConfig(
    face: resolvedFace,
    action: action,
    behavior: behavior,
    semanticLabel: semanticLabel,
    alternates: List<MathKeyConfig>.unmodifiable(alternates),
    id: id,
    caption: caption,
    hint: hint,
    role: role ?? MathKeyRole.neutral,
    flex: flex,
    shifted: shifted,
    tooltip: tooltip,
    showPressPopup: showPressPopup,
  );
}

/// The earlier four-tab inventory (Basic / abc / Functions / Greek /
/// Calculus), kept as an internal reference for completeness tests only.
///
/// It is deliberately not exported from the package barrel: callers get the
/// redesigned [MathKeyboardLayout.standard]. Tests import this library file
/// directly to prove that no legacy key was dropped by the redesign.
MathKeyboardLayout buildLegacyStandardLayout() {
  final layout = MathKeyboardLayout(<MathKeyboardTab>[
    MathKeyboardTab(
      label: 'Basic',
      rows: <List<MathKeyConfig>>[
        <MathKeyConfig>[
          legacyPresetKey('7', presetSymbol('7'), semanticLabel: '7'),
          legacyPresetKey('8', presetSymbol('8'), semanticLabel: '8'),
          legacyPresetKey('9', presetSymbol('9'), semanticLabel: '9'),
          legacyPresetKey(
            r'\div',
            presetInsert(r'\div'),
            semanticLabel: 'Divide',
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey('4', presetSymbol('4'), semanticLabel: '4'),
          legacyPresetKey('5', presetSymbol('5'), semanticLabel: '5'),
          legacyPresetKey('6', presetSymbol('6'), semanticLabel: '6'),
          legacyPresetKey(
            r'\times',
            presetInsert(r'\times'),
            semanticLabel: 'Multiply',
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey('1', presetSymbol('1'), semanticLabel: '1'),
          legacyPresetKey('2', presetSymbol('2'), semanticLabel: '2'),
          legacyPresetKey('3', presetSymbol('3'), semanticLabel: '3'),
          legacyPresetKey('-', presetSymbol('-'), semanticLabel: 'Subtract'),
        ],
        <MathKeyConfig>[
          legacyPresetKey('0', presetSymbol('0'), semanticLabel: '0'),
          legacyPresetKey(
            '.',
            presetSymbol('.'),
            semanticLabel: 'Decimal point',
          ),
          // Go through the same SmartInput rule as the hardware key.
          legacyPresetKey(
            '(',
            (MathEditingController controller) => controller.typeCharacter('('),
            semanticLabel: 'Left parenthesis',
            onInputTap: (input) => input.typeCharacter('('),
          ),
          // The closer at a delimiter's body end steps out, which
          // only the shared SmartInput path knows. `insertSymbol` bypassed it.
          legacyPresetKey(
            ')',
            (MathEditingController controller) => controller.typeCharacter(')'),
            semanticLabel: 'Right parenthesis',
            onInputTap: (input) => input.typeCharacter(')'),
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey('+', presetSymbol('+'), semanticLabel: 'Add'),
          legacyPresetKey('=', presetSymbol('='), semanticLabel: 'Equals'),
          // Empty placeholders, entered by the caret, no literal x/2.
          legacyPresetKey(
            r'x^{y}',
            (MathEditingController controller) =>
                controller.insertScript(superscript: true),
            semanticLabel: 'Power',
            onInputTap: (input) => input.insertScript(superscript: true),
          ),
          legacyPresetKey(
            r'x_{y}',
            (MathEditingController controller) =>
                controller.insertScript(superscript: false),
            semanticLabel: 'Subscript',
            onInputTap: (input) => input.insertScript(superscript: false),
          ),
          // The fraction key is the virtual form of `/`, so it goes
          // through the same smart-character path (term grab / selection wrap)
          // instead of inserting a bare empty fraction.
          legacyPresetKey(
            r'\frac{a}{b}',
            (MathEditingController controller) => controller.typeCharacter('/'),
            semanticLabel: 'Fraction',
            onInputTap: (input) => input.insertFraction(),
          ),
          legacyPresetKey(
            r'\sqrt{x}',
            (MathEditingController controller) => controller.insertRadical(),
            semanticLabel: 'Square root',
            onInputTap: (input) => input.insertRadical(),
          ),
        ],
        // Caret navigation and placeholder jumping are first-class
        // virtual keys. They go through the field input sink so an open
        // command buffer is handled exactly as with the hardware key.
        <MathKeyConfig>[
          legacyPresetKey(
            r'\leftarrow',
            (MathEditingController controller) =>
                controller.moveCursor(TraversalDirection.left),
            semanticLabel: 'Left arrow',
            behavior: MathKeyBehavior.moveLeft,
            onInputTap: (input) => input.move(TraversalDirection.left),
          ),
          legacyPresetKey(
            r'\rightarrow',
            (MathEditingController controller) =>
                controller.moveCursor(TraversalDirection.right),
            semanticLabel: 'Right arrow',
            behavior: MathKeyBehavior.moveRight,
            onInputTap: (input) => input.move(TraversalDirection.right),
          ),
          legacyPresetKey(
            r'\uparrow',
            (MathEditingController controller) =>
                controller.moveCursor(TraversalDirection.up),
            semanticLabel: 'Up arrow',
            behavior: MathKeyBehavior.moveUp,
            onInputTap: (input) => input.move(TraversalDirection.up),
          ),
          legacyPresetKey(
            r'\downarrow',
            (MathEditingController controller) =>
                controller.moveCursor(TraversalDirection.down),
            semanticLabel: 'Down arrow',
            behavior: MathKeyBehavior.moveDown,
            onInputTap: (input) => input.move(TraversalDirection.down),
          ),
          legacyPresetKey(
            r'\text{Tab}',
            (MathEditingController controller) => controller.smartTab(),
            semanticLabel: 'Tab',
            behavior: MathKeyBehavior.tab,
            isTab: true,
          ),
        ],
        // Opens inline command mode through the same smart-character
        // path as hardware typing, never through a LaTeX sentinel.
        <MathKeyConfig>[
          legacyPresetKey(
            r'\',
            (MathEditingController controller) => controller.beginCommand(),
            semanticLabel: 'Command',
            onInputTap: (input) => input.typeCharacter(r'\'),
          ),
        ],
      ],
    ),
    // An abc tab with QWERTY letters and a text-mode key, so mobile
    // users can type variables, commands and `\text{}` without a system
    // keyboard. Uppercase letters are exposed as long-press alternates and
    // through the Shift key rendered by MathKeyboard.
    MathKeyboardTab(
      label: 'abc',
      shiftable: true,
      rows: <List<MathKeyConfig>>[
        <MathKeyConfig>[
          legacyPresetKey(
            'q',
            presetSymbol('q'),
            semanticLabel: 'q',
            alternates: <MathKeyConfig>[
              legacyPresetKey('Q', presetSymbol('Q'), semanticLabel: 'Q'),
            ],
          ),
          legacyPresetKey(
            'w',
            presetSymbol('w'),
            semanticLabel: 'w',
            alternates: <MathKeyConfig>[
              legacyPresetKey('W', presetSymbol('W'), semanticLabel: 'W'),
            ],
          ),
          legacyPresetKey(
            'e',
            presetSymbol('e'),
            semanticLabel: 'e',
            alternates: <MathKeyConfig>[
              legacyPresetKey('E', presetSymbol('E'), semanticLabel: 'E'),
            ],
          ),
          legacyPresetKey(
            'r',
            presetSymbol('r'),
            semanticLabel: 'r',
            alternates: <MathKeyConfig>[
              legacyPresetKey('R', presetSymbol('R'), semanticLabel: 'R'),
            ],
          ),
          legacyPresetKey(
            't',
            presetSymbol('t'),
            semanticLabel: 't',
            alternates: <MathKeyConfig>[
              legacyPresetKey('T', presetSymbol('T'), semanticLabel: 'T'),
            ],
          ),
          legacyPresetKey(
            'y',
            presetSymbol('y'),
            semanticLabel: 'y',
            alternates: <MathKeyConfig>[
              legacyPresetKey('Y', presetSymbol('Y'), semanticLabel: 'Y'),
            ],
          ),
          legacyPresetKey(
            'u',
            presetSymbol('u'),
            semanticLabel: 'u',
            alternates: <MathKeyConfig>[
              legacyPresetKey('U', presetSymbol('U'), semanticLabel: 'U'),
            ],
          ),
          legacyPresetKey(
            'i',
            presetSymbol('i'),
            semanticLabel: 'i',
            alternates: <MathKeyConfig>[
              legacyPresetKey('I', presetSymbol('I'), semanticLabel: 'I'),
            ],
          ),
          legacyPresetKey(
            'o',
            presetSymbol('o'),
            semanticLabel: 'o',
            alternates: <MathKeyConfig>[
              legacyPresetKey('O', presetSymbol('O'), semanticLabel: 'O'),
            ],
          ),
          legacyPresetKey(
            'p',
            presetSymbol('p'),
            semanticLabel: 'p',
            alternates: <MathKeyConfig>[
              legacyPresetKey('P', presetSymbol('P'), semanticLabel: 'P'),
            ],
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            'a',
            presetSymbol('a'),
            semanticLabel: 'a',
            alternates: <MathKeyConfig>[
              legacyPresetKey('A', presetSymbol('A'), semanticLabel: 'A'),
            ],
          ),
          legacyPresetKey(
            's',
            presetSymbol('s'),
            semanticLabel: 's',
            alternates: <MathKeyConfig>[
              legacyPresetKey('S', presetSymbol('S'), semanticLabel: 'S'),
            ],
          ),
          legacyPresetKey(
            'd',
            presetSymbol('d'),
            semanticLabel: 'd',
            alternates: <MathKeyConfig>[
              legacyPresetKey('D', presetSymbol('D'), semanticLabel: 'D'),
            ],
          ),
          legacyPresetKey(
            'f',
            presetSymbol('f'),
            semanticLabel: 'f',
            alternates: <MathKeyConfig>[
              legacyPresetKey('F', presetSymbol('F'), semanticLabel: 'F'),
            ],
          ),
          legacyPresetKey(
            'g',
            presetSymbol('g'),
            semanticLabel: 'g',
            alternates: <MathKeyConfig>[
              legacyPresetKey('G', presetSymbol('G'), semanticLabel: 'G'),
            ],
          ),
          legacyPresetKey(
            'h',
            presetSymbol('h'),
            semanticLabel: 'h',
            alternates: <MathKeyConfig>[
              legacyPresetKey('H', presetSymbol('H'), semanticLabel: 'H'),
            ],
          ),
          legacyPresetKey(
            'j',
            presetSymbol('j'),
            semanticLabel: 'j',
            alternates: <MathKeyConfig>[
              legacyPresetKey('J', presetSymbol('J'), semanticLabel: 'J'),
            ],
          ),
          legacyPresetKey(
            'k',
            presetSymbol('k'),
            semanticLabel: 'k',
            alternates: <MathKeyConfig>[
              legacyPresetKey('K', presetSymbol('K'), semanticLabel: 'K'),
            ],
          ),
          legacyPresetKey(
            'l',
            presetSymbol('l'),
            semanticLabel: 'l',
            alternates: <MathKeyConfig>[
              legacyPresetKey('L', presetSymbol('L'), semanticLabel: 'L'),
            ],
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            'Shift',
            (MathEditingController controller) {},
            semanticLabel: 'Shift',
            behavior: MathKeyBehavior.shift,
          ),
          legacyPresetKey(
            'z',
            presetSymbol('z'),
            semanticLabel: 'z',
            alternates: <MathKeyConfig>[
              legacyPresetKey('Z', presetSymbol('Z'), semanticLabel: 'Z'),
            ],
          ),
          legacyPresetKey(
            'x',
            presetSymbol('x'),
            semanticLabel: 'x',
            alternates: <MathKeyConfig>[
              legacyPresetKey('X', presetSymbol('X'), semanticLabel: 'X'),
            ],
          ),
          legacyPresetKey(
            'c',
            presetSymbol('c'),
            semanticLabel: 'c',
            alternates: <MathKeyConfig>[
              legacyPresetKey('C', presetSymbol('C'), semanticLabel: 'C'),
            ],
          ),
          legacyPresetKey(
            'v',
            presetSymbol('v'),
            semanticLabel: 'v',
            alternates: <MathKeyConfig>[
              legacyPresetKey('V', presetSymbol('V'), semanticLabel: 'V'),
            ],
          ),
          legacyPresetKey(
            'b',
            presetSymbol('b'),
            semanticLabel: 'b',
            alternates: <MathKeyConfig>[
              legacyPresetKey('B', presetSymbol('B'), semanticLabel: 'B'),
            ],
          ),
          legacyPresetKey(
            'n',
            presetSymbol('n'),
            semanticLabel: 'n',
            alternates: <MathKeyConfig>[
              legacyPresetKey('N', presetSymbol('N'), semanticLabel: 'N'),
            ],
          ),
          legacyPresetKey(
            'm',
            presetSymbol('m'),
            semanticLabel: 'm',
            alternates: <MathKeyConfig>[
              legacyPresetKey('M', presetSymbol('M'), semanticLabel: 'M'),
            ],
          ),
        ],
        <MathKeyConfig>[
          // Insert an empty text node *and* enter it, so the caret is
          // inside `\text{}` and the field raises the system keyboard.
          legacyPresetKey(
            r'\text{}',
            (MathEditingController controller) => controller.insertTextNode(),
            semanticLabel: 'Text mode',
            onInputTap: (input) => input.insertTextNode(),
          ),
          // Space commits an open command buffer. It has no
          // single-character keycap, so its hardware character is explicit.
          legacyPresetKey(
            r'\text{Space}',
            (_) {},
            semanticLabel: 'Space',
            character: ' ',
            onInputTap: (input) => input.typeCharacter(' '),
          ),
        ],
      ],
    ),
    MathKeyboardTab(
      label: 'Functions',
      rows: <List<MathKeyConfig>>[
        <MathKeyConfig>[
          legacyPresetKey(
            r'\sin',
            presetInsert(r'\sin'),
            semanticLabel: 'Sine',
          ),
          legacyPresetKey(
            r'\cos',
            presetInsert(r'\cos'),
            semanticLabel: 'Cosine',
          ),
          legacyPresetKey(
            r'\tan',
            presetInsert(r'\tan'),
            semanticLabel: 'Tangent',
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            r'\arcsin',
            presetInsert(r'\arcsin'),
            semanticLabel: 'Arcsine',
          ),
          legacyPresetKey(
            r'\arccos',
            presetInsert(r'\arccos'),
            semanticLabel: 'Arccosine',
          ),
          legacyPresetKey(
            r'\arctan',
            presetInsert(r'\arctan'),
            semanticLabel: 'Arctangent',
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            r'\log',
            presetInsert(r'\log'),
            semanticLabel: 'Logarithm',
          ),
          legacyPresetKey(
            r'\ln',
            presetInsert(r'\ln'),
            semanticLabel: 'Natural logarithm',
          ),
          legacyPresetKey(
            r'\exp',
            presetInsert(r'\exp'),
            semanticLabel: 'Exponential',
          ),
        ],
      ],
    ),
    MathKeyboardTab(
      label: 'Greek',
      rows: <List<MathKeyConfig>>[
        <MathKeyConfig>[
          legacyPresetKey(
            r'\alpha',
            presetInsert(r'\alpha'),
            semanticLabel: 'alpha',
          ),
          legacyPresetKey(
            r'\beta',
            presetInsert(r'\beta'),
            semanticLabel: 'beta',
          ),
          legacyPresetKey(
            r'\gamma',
            presetInsert(r'\gamma'),
            semanticLabel: 'gamma',
          ),
          legacyPresetKey(
            r'\delta',
            presetInsert(r'\delta'),
            semanticLabel: 'delta',
          ),
          legacyPresetKey(
            r'\theta',
            presetInsert(r'\theta'),
            semanticLabel: 'theta',
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            r'\lambda',
            presetInsert(r'\lambda'),
            semanticLabel: 'lambda',
          ),
          legacyPresetKey(r'\mu', presetInsert(r'\mu'), semanticLabel: 'mu'),
          legacyPresetKey(r'\pi', presetInsert(r'\pi'), semanticLabel: 'pi'),
          legacyPresetKey(
            r'\sigma',
            presetInsert(r'\sigma'),
            semanticLabel: 'sigma',
          ),
          legacyPresetKey(r'\phi', presetInsert(r'\phi'), semanticLabel: 'phi'),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            r'\omega',
            presetInsert(r'\omega'),
            semanticLabel: 'omega',
          ),
          legacyPresetKey(
            r'\epsilon',
            presetInsert(r'\epsilon'),
            semanticLabel: 'epsilon',
          ),
          legacyPresetKey(
            r'\iota',
            presetInsert(r'\iota'),
            semanticLabel: 'iota',
          ),
          legacyPresetKey(
            r'\kappa',
            presetInsert(r'\kappa'),
            semanticLabel: 'kappa',
          ),
          legacyPresetKey(r'\nu', presetInsert(r'\nu'), semanticLabel: 'nu'),
        ],
        // The remaining lowercase letters and two common variant forms
        // complete the Greek alphabet.
        <MathKeyConfig>[
          legacyPresetKey(
            r'\zeta',
            presetInsert(r'\zeta'),
            semanticLabel: 'zeta',
          ),
          legacyPresetKey(r'\eta', presetInsert(r'\eta'), semanticLabel: 'eta'),
          legacyPresetKey(r'\xi', presetInsert(r'\xi'), semanticLabel: 'xi'),
          legacyPresetKey(
            r'\omicron',
            presetInsert(r'\omicron'),
            semanticLabel: 'omicron',
          ),
          legacyPresetKey(r'\rho', presetInsert(r'\rho'), semanticLabel: 'rho'),
        ],
        <MathKeyConfig>[
          legacyPresetKey(r'\tau', presetInsert(r'\tau'), semanticLabel: 'tau'),
          legacyPresetKey(
            r'\upsilon',
            presetInsert(r'\upsilon'),
            semanticLabel: 'upsilon',
          ),
          legacyPresetKey(r'\chi', presetInsert(r'\chi'), semanticLabel: 'chi'),
          legacyPresetKey(r'\psi', presetInsert(r'\psi'), semanticLabel: 'psi'),
          legacyPresetKey(
            r'\varepsilon',
            presetInsert(r'\varepsilon'),
            semanticLabel: 'varepsilon',
          ),
          legacyPresetKey(
            r'\varphi',
            presetInsert(r'\varphi'),
            semanticLabel: 'varphi',
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            r'\Gamma',
            presetInsert(r'\Gamma'),
            semanticLabel: 'Gamma',
          ),
          legacyPresetKey(
            r'\Delta',
            presetInsert(r'\Delta'),
            semanticLabel: 'Delta',
          ),
          legacyPresetKey(
            r'\Theta',
            presetInsert(r'\Theta'),
            semanticLabel: 'Theta',
          ),
          legacyPresetKey(
            r'\Lambda',
            presetInsert(r'\Lambda'),
            semanticLabel: 'Lambda',
          ),
          legacyPresetKey(r'\Pi', presetInsert(r'\Pi'), semanticLabel: 'Pi'),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            r'\Sigma',
            presetInsert(r'\Sigma'),
            semanticLabel: 'Sigma',
          ),
          legacyPresetKey(r'\Phi', presetInsert(r'\Phi'), semanticLabel: 'Phi'),
          legacyPresetKey(r'\Psi', presetInsert(r'\Psi'), semanticLabel: 'Psi'),
          legacyPresetKey(
            r'\Omega',
            presetInsert(r'\Omega'),
            semanticLabel: 'Omega',
          ),
          legacyPresetKey(r'\Xi', presetInsert(r'\Xi'), semanticLabel: 'Xi'),
          legacyPresetKey(
            r'\Upsilon',
            presetInsert(r'\Upsilon'),
            semanticLabel: 'Upsilon',
          ),
        ],
      ],
    ),
    MathKeyboardTab(
      label: 'Calculus',
      rows: <List<MathKeyConfig>>[
        <MathKeyConfig>[
          // Templates insert EMPTY bounds and leave the caret in the
          // first slot, instead of pasting prefilled content with the caret
          // after it.
          legacyPresetKey(
            r'\sum',
            presetTemplate(r'\sum_{}^{}'),
            semanticLabel: 'Sum',
          ),
          legacyPresetKey(
            r'\int',
            presetTemplate(r'\int_{}^{}'),
            semanticLabel: 'Integral',
          ),
          legacyPresetKey(
            r'\prod',
            presetTemplate(r'\prod_{}^{}'),
            semanticLabel: 'Product',
          ),
          // A limit has only a lower slot; an upper limit would be empty.
          legacyPresetKey(
            r'\lim',
            presetTemplate(r'\lim_{}'),
            semanticLabel: 'Limit',
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            r'\frac{d}{dx}',
            presetInsert(r'\frac{d}{dx}', paste: true),
            semanticLabel: 'd over dx',
          ),
          legacyPresetKey(
            r'\infty',
            presetInsert(r'\infty'),
            semanticLabel: 'Infinity',
          ),
          legacyPresetKey(
            r'\partial',
            presetInsert(r'\partial'),
            semanticLabel: 'Partial derivative',
          ),
          legacyPresetKey(
            r'\nabla',
            presetInsert(r'\nabla'),
            semanticLabel: 'Nabla',
          ),
        ],
        <MathKeyConfig>[
          legacyPresetKey(
            r'\begin{pmatrix}\cdot&\cdot\\\cdot&\cdot\end{pmatrix}',
            presetMatrix('pmatrix'),
            semanticLabel: 'Parenthesized matrix',
          ),
          legacyPresetKey(
            r'\begin{bmatrix}\cdot&\cdot\\\cdot&\cdot\end{bmatrix}',
            presetMatrix('bmatrix'),
            semanticLabel: 'Bracketed matrix',
          ),
          legacyPresetKey(
            r'\begin{cases}a&b\\c&d\end{cases}',
            presetMatrix('cases'),
            semanticLabel: 'Cases',
          ),
          legacyPresetKey(
            r'\begin{aligned}a&=b\\c&=d\end{aligned}',
            presetMatrix('aligned'),
            semanticLabel: 'Aligned',
          ),
        ],
        // Grid editing keys. They call the same controller methods as
        // the hardware shortcuts, so both paths share MatrixEditing.
        <MathKeyConfig>[
          legacyPresetKey(
            r'\leftarrow',
            (MathEditingController controller) =>
                controller.previousMatrixCell(),
            semanticLabel: 'Previous cell',
            onInputTap: (input) => input.previousMatrixCell(),
          ),
          legacyPresetKey(
            r'\rightarrow',
            (MathEditingController controller) => controller.nextMatrixCell(),
            semanticLabel: 'Next cell',
            onInputTap: (input) => input.nextMatrixCell(),
          ),
          legacyPresetKey(
            r'\text{-row}',
            (MathEditingController controller) => controller.removeMatrixRow(),
            semanticLabel: 'Remove row',
            onInputTap: (input) => input.removeMatrixRow(),
          ),
          legacyPresetKey(
            r'\text{-col}',
            (MathEditingController controller) =>
                controller.removeMatrixColumn(),
            semanticLabel: 'Remove column',
            onInputTap: (input) => input.removeMatrixColumn(),
          ),
        ],
      ],
    ),
  ]);
  return layout;
}
