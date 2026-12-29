/// Test-only key fixtures for the 3.0 keyboard model.
///
/// Widget and layout tests care about rendering and dispatch, not about
/// repeating the face/action boilerplate at every key. These builders are test
/// code: the public model itself is exercised directly by
/// `math_key_config_model_test.dart` and `math_key_face_test.dart`.
library;

import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';

/// A controller action that does nothing, for layout-only fixtures.
MathKeyAction noopKeyAction() => MathKeyControllerAction((_) {});

/// A key whose face is plain text.
MathKeyConfig textKey(
  String text, {
  String? semanticLabel,
  MathKeyAction? action,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  MathKeyConfig? shifted,
  String? id,
  String? caption,
  String? hint,
  MathKeyRole role = MathKeyRole.neutral,
  double flex = 1,
  String? tooltip,
  bool? showPressPopup,
}) => MathKeyConfig(
  face: TextFace(text),
  action: action ?? noopKeyAction(),
  semanticLabel: semanticLabel ?? text,
  alternates: alternates,
  shifted: shifted,
  id: id,
  caption: caption,
  hint: hint,
  role: role,
  flex: flex,
  tooltip: tooltip,
  showPressPopup: showPressPopup,
);

/// A key whose face is LaTeX.
MathKeyConfig latexKey(
  String latex, {
  String? semanticLabel,
  MathKeyAction? action,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  MathKeyConfig? shifted,
  String? id,
  String? caption,
  String? hint,
  MathKeyRole role = MathKeyRole.neutral,
  double flex = 1,
  String? tooltip,
  bool? showPressPopup,
}) => MathKeyConfig(
  face: LatexFace(latex),
  action: action ?? noopKeyAction(),
  semanticLabel: semanticLabel,
  alternates: alternates,
  shifted: shifted,
  id: id,
  caption: caption,
  hint: hint,
  role: role,
  flex: flex,
  tooltip: tooltip,
  showPressPopup: showPressPopup,
);

/// A key whose face is a Material icon.
MathKeyConfig iconKey(
  IconData icon, {
  IconData? activeIcon,
  String? semanticLabel,
  MathKeyAction? action,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  MathKeyConfig? shifted,
  String? id,
  String? caption,
  String? hint,
  MathKeyRole role = MathKeyRole.neutral,
  double flex = 1,
  String? tooltip,
  bool? showPressPopup,
}) => MathKeyConfig(
  face: IconFace(icon, activeIcon: activeIcon),
  action: action ?? noopKeyAction(),
  semanticLabel: semanticLabel,
  alternates: alternates,
  shifted: shifted,
  id: id,
  caption: caption,
  hint: hint,
  role: role,
  flex: flex,
  tooltip: tooltip,
  showPressPopup: showPressPopup,
);

/// A character key: hosted dispatch types [character], standalone runs
/// [onController] (defaulting to inserting the symbol).
MathKeyConfig characterKey(
  String character, {
  String? semanticLabel,
  void Function(MathEditingController controller)? onController,
  String? id,
  MathKeyFace? face,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
}) => MathKeyConfig(
  face: face ?? TextFace(character),
  action: MathKeyCharacterAction(character, onController: onController),
  semanticLabel: semanticLabel ?? character,
  id: id,
  alternates: alternates,
);

/// A field-aware key with a standalone and a hosted callback.
MathKeyConfig fieldKey({
  required void Function(MathEditingController controller) onController,
  required void Function(MathKeyboardInput input) onInput,
  String? semanticLabel,
  String? id,
  MathKeyFace face = const LatexFace(''),
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
}) => MathKeyConfig(
  face: face,
  action: MathKeyFieldAction(onController: onController, onInput: onInput),
  semanticLabel: semanticLabel,
  id: id,
  alternates: alternates,
);

/// A key that runs one controller callback.
MathKeyConfig controllerKey(
  void Function(MathEditingController controller) onTap, {
  String? semanticLabel,
  String? id,
  MathKeyFace face = const LatexFace(''),
}) => MathKeyConfig(
  face: face,
  action: MathKeyControllerAction(onTap),
  semanticLabel: semanticLabel,
  id: id,
);
