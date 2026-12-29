/// The port between a field and the regular text keyboard of its math keyboard.
///
/// Internal to the packages of this repository: it is exported from
/// `editor_internals.dart` only.
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show TextEditingValue;

/// What the caret is in, for a keyboard that follows it.
///
/// A keyboard shows math keys for [math] and [command], and a regular text
/// keyboard for [text] and [latexSource].
enum MathKeyboardInputMode {
  /// Ordinary math: characters become symbols and structures.
  math,

  /// An open inline command buffer, started by typing a backslash.
  command,

  /// The words inside a `\text{}` body.
  text,

  /// The LaTeX source of a formula or a part of it, edited as plain text.
  latexSource,
}

/// Regular text typing, beside the key presses of `MathKeyboardInput`.
///
/// The field's own sink implements both. A sink that an app wrote has only the
/// key presses, and a keyboard over it offers math keys alone.
abstract interface class MathKeyboardTextInput {
  /// What the caret is in now.
  ///
  /// Listen to it to follow the caret into and out of text.
  ValueListenable<MathKeyboardInputMode> get inputMode;

  /// Whether [enterText] can start a text body here.
  ///
  /// False for a read-only field and under a construct policy without text.
  bool get canEnterText;

  /// The text around the caret, with the selection.
  ///
  /// It is the plain body of the `\text{}` node in
  /// [MathKeyboardInputMode.text], the source in
  /// [MathKeyboardInputMode.latexSource], and empty otherwise.
  TextEditingValue get textEditingValue;

  /// Replaces the text around the caret, and its selection, with [value].
  ///
  /// Every character is literal: a brace or a backslash stays a character.
  /// Does nothing while [inputMode] is a math mode.
  void updateTextEditingValue(TextEditingValue value);

  /// Starts a `\text{}` body at the caret and moves into it.
  ///
  /// Does nothing where the caret is already in text.
  void enterText();

  /// Moves the caret just past the text it is in.
  ///
  /// A text body that was left empty is removed again. LaTeX source is
  /// committed, as with Enter.
  void leaveText();
}
