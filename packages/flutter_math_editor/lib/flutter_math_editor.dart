/// Native Flutter widgets and render objects for a WYSIWYG math editor.
///
/// Rendering is backed by the vendored `katex_layout` box tree; this
/// library never uses a WebView or a JavaScript engine.
///
/// Every re-export is an explicit `show` list so the public surface is curated
/// rather than incidental: implementation helpers stay inside `lib/src` and
/// only symbols intended for callers are published. `test/api_surface/
/// api_surface_test.dart` snapshots this exact set and fails the build on
/// drift. Internal helpers (shortcuts, the text-input bridge, render objects,
/// hit maps, the caret-blink constant and selection-handle keys) are imported
/// directly from `lib/src` by the package's own tests.
///
/// `advanced.dart` is the opt-in second entrypoint for widget-assembly helpers
/// that are public but too specialised for this barrel.
///
/// `material.dart` is the Material entrypoint for new Material-only callers:
/// it curates [MathField], [MathFormField] and their theme/style types for
/// hosts already using `MaterialApp`. Those names stay available here too.
/// Widgets-only hosts that mount no `MaterialApp` use [EditableMath] (or
/// [MathView] for read-only rendering) instead.
library;

export 'src/controller/math_editing_controller.dart' show MathEditingController;
export 'src/controller/math_expression_list_export.dart'
    show MathExpressionListExportController, MathExpressionListExportX;
export 'src/foundation/math_clipboard.dart'
    show InMemoryMathClipboard, MathClipboard, SystemMathClipboard;
export 'src/input/text_mode_input.dart' show TextModeEditingX;
export 'src/foundation/math_key_input.dart' show MathKeyboardInput;
export 'src/license_registration.dart' show registerKatexFontLicense;
export 'src/overlays/selection_overlay.dart'
    show MathContextMenuBuilder, MathContextMenuDetails;
export 'src/render/math_render_style.dart' show MathRenderStyle;
export 'src/semantics/spoken_math.dart'
    show SpokenMath, SpokenMathConfig, SpokenMathStrings, SpokenMathVerbosity;
export 'src/semantics/spoken_math_bundle.dart' show LocalizedSpokenMathStrings;
export 'src/templates/math_template.dart'
    show MathTemplate, MathTemplateCatalog, MathTemplateInsertionX;
export 'src/foundation/math_field_boundary.dart' show MathFieldBoundaryEvent;
export 'src/widgets/editable_math.dart'
    show EditableMath, MathFieldDecorationBuilder, MathFieldDecorationDetails;
export 'src/widgets/math_field.dart' show MathField;
export 'src/widgets/math_field_style.dart' show MathFieldStyle;
export 'src/widgets/math_field_theme_data.dart' show MathFieldThemeData;
export 'src/widgets/math_form_field.dart' show MathFormField;
export 'src/widgets/math_view.dart' show MathView;
export 'src/foundation/math_keyboard_type.dart' show MathKeyboardType;
