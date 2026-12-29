/// Material entrypoint for the math editor.
///
/// Import this library when the host uses `MaterialApp` and wants the
/// Material-flavoured field surface: [MathField] with its full
/// `InputDecoration` painting, [MathFormField] for form validation, and the
/// theme/style types that configure them.
///
/// The same names remain exported from `package:flutter_math_editor/
/// flutter_math_editor.dart` for compatibility; this entrypoint is the
/// curated Material surface for new callers. Hosts without a `MaterialApp`
/// should use `EditableMath` (widgets-only editing) or `MathView`
/// (read-only rendering) from the primary barrel instead.
library;

export 'src/widgets/math_field.dart' show MathField;
export 'src/widgets/math_field_style.dart' show MathFieldStyle;
export 'src/widgets/math_field_theme_data.dart' show MathFieldThemeData;
export 'src/widgets/math_form_field.dart' show MathFormField;
