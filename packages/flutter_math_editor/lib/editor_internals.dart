/// The plumbing between `flutter_math_editor` and its keyboard package.
///
/// **No stability promise.** Everything here can change or disappear in any
/// release, including a patch release. The packages in this repository are
/// always released together, so they may depend on it. An app should not: if
/// it needs something from here, please ask for a supported API instead.
///
/// The supported API is `flutter_math_editor.dart` and `material.dart`.
library;

export 'src/caching/cached_katex_lowering.dart' show CachedKatexLowering;
export 'src/controller/math_editing_controller.dart' show ControllerHostBinding;
export 'src/foundation/keyboard_field_port.dart'
    show MathKeyboardFieldPort, MathKeyboardFieldScope;
export 'src/foundation/keyboard_host_port.dart'
    show
        MathKeyboardHostPort,
        MathKeyboardHostScope,
        MathKeyboardOccupancy,
        kNoMathKeyboardHostMessage,
        resolveKeyboardTypeForField;
export 'src/foundation/keyboard_text_port.dart'
    show MathKeyboardInputMode, MathKeyboardTextInput;
export 'src/input/command_mode_controller.dart' show CommandModeController;
export 'src/input/effective_keyboard_type.dart' show effectiveKeyboardType;
export 'src/input/keyboard_text_input.dart' show ControllerTextInput;
export 'src/input/raw_latex_editing.dart' show RawLatexEditSession;
export 'src/input/text_mode_input.dart' show stepOutOfText;
export 'src/overlays/command_popover.dart' show CommandPopover;
export 'src/overlays/selection_overlay.dart' show MathSelectionOverlay;
export 'src/render/render_math_editable.dart'
    show RenderMathEditable, RenderMathEditableBox;
export 'src/theme/math_editor_palette.dart' show MathEditorPalette;
export 'src/widgets/math_field_gestures.dart' show MathFieldClock;
export 'src/widgets/math_field_state.dart' show MathFieldState;
export 'src/widgets/math_form_field.dart' show MathFormFieldState;
