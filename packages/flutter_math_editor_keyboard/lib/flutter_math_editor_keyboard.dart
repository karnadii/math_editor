/// Hosted virtual keyboard for `flutter_math_editor` math fields.
///
/// This package hosts the `MathKeyboard` widget, its key model and presets,
/// the `MathKeyboardViewInsets` host that slides the keyboard in for focused
/// custom fields, and the `MathTemplatePicker`. It depends on
/// `flutter_math_editor` for the field, controller and render seam: host apps
/// import `flutter_math_editor` for `MathField` and this library for the
/// hosted keyboard.
///
/// Every re-export is an explicit `show` list so the public surface is curated
/// rather than incidental.
library;

export 'package:flutter_math_editor/editor_internals.dart'
    show resolveKeyboardTypeForField;

export 'src/math_key_config.dart'
    show
        IconFace,
        LatexFace,
        MathKeyAction,
        MathKeyBehavior,
        MathKeyCharacterAction,
        MathKeyConfig,
        MathKeyControllerAction,
        MathKeyFace,
        MathKeyFieldAction,
        MathKeyShowTabAction,
        MathKeyShowTextKeyboardAction,
        MathKeyboardLayout,
        MathKeyboardTab,
        TextFace;
export 'src/math_key_role_styles.dart' show MathKeyRole;
export 'src/math_keyboard.dart' show MathKeyboard;
export 'src/math_keyboard_preferences.dart'
    show
        MathKeyboardControlPlace,
        MathKeyboardControlSize,
        MathKeyboardHand,
        MathKeyboardOption,
        MathKeyboardPreferences;
export 'src/math_keyboard_theme_data.dart'
    show MathKeyboardCaptionsMode, MathKeyboardThemeData;
export 'src/math_keyboard_view_insets.dart'
    show MathKeyboardHost, MathKeyboardViewInsets;
export 'src/math_template_picker.dart' show MathTemplatePicker;
