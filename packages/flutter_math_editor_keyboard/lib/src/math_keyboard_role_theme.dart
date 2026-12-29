/// Builds the engine `KeyboardTheme` for one key role of the keyboard.
///
/// The engine treats every `CustomAction` key as an action key, so the fill
/// cannot come from its `actionKeyColor`: the widget passes a per-role theme to
/// `LayeredKeyboardKey` instead and leaves the action colours unset. The
/// returned theme is the *base* theme: `LayeredKeyboard` scales `keySpacing`
/// and elevation by `sf`, so the metrics here are deliberately the unscaled values.
library;

import 'package:flutter/widgets.dart'
    show
        BorderRadius,
        BorderSide,
        EdgeInsets,
        FontWeight,
        Radius,
        TextDecoration,
        TextStyle;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        FlatKeycap,
        KeyboardBoardTheme,
        KeyboardFocusTheme,
        KeyboardPopupTheme,
        KeyboardTheme;

import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_key_role_styles.dart' show MathKeyRole, MathKeyRoleStyles;

/// The regular keyboard's theme: [base] with the function and Enter colours.
///
/// The engine's own keys carry their role, so one theme colours them all.
/// [rowHeight] is the unscaled height of one row.
KeyboardTheme buildTextKeyboardTheme(
  KeyboardTheme base,
  MathKeyRoleStyles styles, {
  required double rowHeight,
}) => base.copyWith(
  keyHeight: rowHeight,
  actionKeyColor: styles.function.fill,
  actionKeyPressedColor: styles.function.pressed,
  actionKeyTextColor: styles.function.glyph,
  actionIconColor: styles.function.glyph,
  actionKeyActiveTextColor: styles.active.glyph,
  primaryKeyColor: styles.primary.fill,
  primaryKeyPressedColor: styles.primary.pressed,
  primaryKeyTextColor: styles.primary.glyph,
  spacebarLabelColor: styles.hintColor,
);

/// Builds the base engine theme for [role] from resolved [styles].
///
/// [textScale] is the ambient text scale; it grows the row pitch through `g`
/// only (keys grow by half the text scale). The engine multiplies
/// the pitch by the width scale `sf`, which the caller supplies as
/// `minScale`/`maxScale`.
KeyboardTheme buildRoleKeyboardTheme({
  required MathKeyRoleStyles styles,
  required MathKeyRole role,
  required double textScale,
  String? fontFamily,
  double? viewportHeight,
}) {
  final style = styles.styleFor(role);
  final dark = styles.keyboardBackground.computeLuminance() < 0.5;
  // The selected alternate cell is a strong
  // surface-family chip (inverseSurface/onInverseSurface). The latched Shift
  // is a non-action engine key, so the engine's popup-highlight fallback is
  // decoupled with `modifierActiveColor` below.
  final popup = KeyboardPopupTheme(
    backgroundColor: styles.popupBackground,
    textColor: styles.popupText,
    highlightTextColor: styles.popupHighlightText,
    highlightColor: styles.popupHighlight,
    gapAboveKey: 4.0,
    shouldHighlightSourceKey: true,
    borderRadius: BorderRadius.all(
      Radius.circular(MathKeyboardMetrics.popupRadius),
    ),
    // The popup is a root Overlay entry, outside MathKeyboard's own
    // DefaultTextStyle. Give its labels a real family so they never fall back
    // to Ahem's solid squares.
    textStyle: fontFamily == null
        ? null
        : TextStyle(fontFamily: fontFamily, decoration: TextDecoration.none),
  );
  return KeyboardTheme(
    board: KeyboardBoardTheme(
      backgroundColor: styles.keyboardBackground,
      outerBackgroundColor: styles.keyboardBackground,
    ),
    keyColor: style.fill,
    keyPressedColor: style.pressed,
    hoverColor: style.hovered,
    textColor: style.glyph,
    iconColor: style.glyph,
    actionIconColor: style.glyph,
    hintColor: styles.hintColor,
    hintFontSize: 12.0,
    // The engine's default badge weight is 600; the keyboard spec asks for 700.
    hintTextStyle: const TextStyle(fontWeight: FontWeight.w700),
    shouldScaleHintWithKey: true,
    keyBorderRadius: BorderRadius.all(
      Radius.circular(MathKeyboardMetrics.baseRadius),
    ),
    keySpacing: MathKeyboardMetrics.baseKeyGap,
    // A 2 dp inset leaves enough width for a 22 sp glyph at 2x text
    // (FittedBox scale >= 0.9) on a 30 dp key. A 4 dp inset would make
    // that floor unreachable because key width does not grow with text scale.
    keyPadding: const EdgeInsets.all(2),
    keyHeight: MathKeyboardMetrics.rowPitch(
      textScale: textScale,
      viewportHeight: viewportHeight,
    ),
    keycap: FlatKeycap(
      elevation: dark
          ? MathKeyboardMetrics.darkElevation
          : MathKeyboardMetrics.lightElevation,
    ),
    actionKeyActiveColor: styles.active.fill,
    // Keep the latched Shift's own active fill while the popup chip is now
    // inverseSurface (the engine's non-action fallback used the popup colour).
    modifierActiveColor: styles.active.fill,
    popup: popup,
    keyBorder: styles.highContrastBorder
        ? BorderSide(color: styles.borderFor(role), width: styles.borderWidth)
        : null,
    focus: KeyboardFocusTheme(
      border: BorderSide(
        color: styles.focusRingColor,
        width: styles.focusRingWidth,
      ),
    ),
  );
}
