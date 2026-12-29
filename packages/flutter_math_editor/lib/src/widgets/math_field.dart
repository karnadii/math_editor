/// The editable math field widget.
library;

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show InputDecoration;
import 'package:math_editor_core/math_editor_core.dart'
    show CommandCatalogue, MathConstructPolicy, MathDecimalSeparator;

import '../controller/math_editing_controller.dart' show MathEditingController;
import '../foundation/math_clipboard.dart' show MathClipboard;
import '../overlays/selection_overlay.dart' show MathContextMenuBuilder;
import '../foundation/math_field_boundary.dart' show MathFieldBoundaryEvent;
import '../semantics/spoken_math.dart' show SpokenMathConfig;
import 'math_field_state.dart' show MathFieldState;
import 'math_field_style.dart' show MathFieldStyle;
import '../foundation/math_keyboard_type.dart';

// The state moved to its own file as part of the split; re-exporting it
// here keeps `flutter_math_editor.dart`'s curated `show` list unchanged.
export 'math_field_state.dart' show MathFieldState;

/// A focusable, tappable WYSIWYG math field.
///
/// The widget lowers the controller's document to a KaTeX box tree when the
/// document identity or [softWrap] mode changes. Caret moves, selection changes
/// and blinks repaint the existing render box instead.
/// Hardware keys, IME, inline commands and overlay handles are attached by
/// [MathFieldState].
///
/// This is the Material entry point: it needs a `MaterialApp` (or at least a
/// `Theme`) ancestor and paints a full `InputDecoration`. New Material-only
/// callers should import `package:flutter_math_editor/material.dart`;
/// `widgets.dart`-only hosts (no `MaterialApp`) should use `EditableMath`
/// from this barrel instead (read-only rendering is `MathView`).
class MathField extends StatefulWidget {
  /// Creates a math field.
  ///
  /// When [controller] or [focusNode] is omitted, the field creates and owns
  /// one and disposes it on unmount. [decoration] is painted in full through
  /// `InputDecorator`.
  const MathField({
    super.key,
    this.controller,
    this.focusNode,
    this.clipboard,
    this.decoration = const InputDecoration(),
    this.style,
    this.keyboardType = MathKeyboardType.platformDefault,
    this.autofocus = false,
    this.enabled = true,
    this.readOnly = false,
    this.isPrivate = false,
    this.softWrap = false,
    this.softWrapBreakPenalties = true,
    this.semanticLabel,
    this.enableCommandMode = true,
    this.commandCatalogue,
    this.constructPolicy,
    this.spokenMath,
    this.decimalSeparator,
    this.textInputAction,
    this.mouseCursor,
    this.onTapOutside,
    this.scrollController,
    this.onChanged,
    this.onSubmitted,
    this.onEditingComplete,
    this.onBoundary,
    this.contextMenuBuilder,
  });

  /// The controller to edit; one is created when null.
  final MathEditingController? controller;

  /// The focus node to use; one is created when null.
  final FocusNode? focusNode;

  /// Clipboard for hardware copy/cut/paste; in-memory by default.
  final MathClipboard? clipboard;

  /// Decoration painted through `InputDecorator`, including all border states.
  final InputDecoration? decoration;

  /// Field styling; null derives everything from the ambient theme.
  final MathFieldStyle? style;

  /// The requested on-screen keyboard mode.
  final MathKeyboardType keyboardType;

  /// Whether the field requests focus on mount.
  final bool autofocus;

  /// Whether the field can receive focus and user input.
  ///
  /// Defaults to true. A false value also disables the decoration, even when
  /// [InputDecoration.enabled] is true. Use [readOnly] for a focusable field
  /// whose document can be selected and copied but not edited.
  final bool enabled;

  /// Whether document edits are disabled while focus, selection, and copy
  /// remain available.
  final bool readOnly;

  /// Whether what is copied from this field stays out of the hosted keyboard's
  /// clipboard panel. The system clipboard gets it either way.
  final bool isPrivate;

  /// Whether to wrap the formula at safe root-level break opportunities.
  ///
  /// Defaults to false, preserving the existing single-line layout. Wrapping is
  /// root-only: nested editable slots and atomic raw/structured groups are not
  /// split. The field grows naturally when its height is unbounded and scrolls
  /// vertically when bounded; an unbreakable overwide group can still scroll
  /// horizontally.
  final bool softWrap;

  /// Whether soft-wrap break opportunities keep their operator-aware
  /// penalties.
  ///
  /// Defaults to true: breaking before a relation is preferred, then before a
  /// binary operator, then after punctuation. Set it to false for the uniform
  /// greedy wrapping that treats every root group boundary alike. It has no
  /// effect unless [softWrap] is enabled.
  final bool softWrapBreakPenalties;

  /// Screen-reader label for the field.
  ///
  /// Defaults to [InputDecoration.labelText], then `Math expression`. Set this
  /// when the visual label is a custom widget or needs different wording.
  final String? semanticLabel;

  /// Whether typing a backslash opens the inline command buffer.
  final bool enableCommandMode;

  /// Optional command catalogue for inline command mode.
  ///
  /// When null the field's controller uses `defaultCommandCatalogue`. Passing
  /// one here overrides it, including when the controller is supplied by the
  /// caller.
  final CommandCatalogue? commandCatalogue;

  /// Which constructs this field accepts as user input.
  ///
  /// When null the controller's own policy applies. When supplied, the field
  /// applies it to its controller and to its command-mode suggestions, raw
  /// source editing and virtual-keyboard actions. A controller shared by
  /// several fields should be created with the same policy.
  final MathConstructPolicy? constructPolicy;

  /// How the field verbalizes its document for assistive technology.
  ///
  /// Bundles the spoken-math strings, verbosity and pronunciation
  /// overrides into one [SpokenMathConfig]. `math_editor_core` has no
  /// localization, so all wording is supplied here. When null,
  /// the built-in English strings at normal verbosity with no
  /// pronunciation overrides apply, as before.
  final SpokenMathConfig? spokenMath;

  /// The decimal separator to display and speak.
  ///
  /// When null the separator follows `Localizations.localeOf`: a comma for
  /// the locales that use one ([MathDecimalSeparator.forLocaleCode]) and the
  /// canonical dot otherwise. An explicit value is the host override.
  ///
  /// Only the presentation changes: the AST, public LaTeX and export always
  /// keep the canonical `.`, and typed input is unchanged unless
  /// [MathConstructPolicy.acceptDecimalComma] is enabled.
  final MathDecimalSeparator? decimalSeparator;

  /// The action button of the platform keyboard, as on a standard text
  /// field.
  ///
  /// Forwarded to the text-input connection's configuration. When null
  /// it defaults to [TextInputAction.done], the value the field has
  /// always sent. A change while the field is focused updates the live
  /// connection without re-attaching it.
  final TextInputAction? textInputAction;

  /// The cursor shown over the field while the pointer hovers it.
  ///
  /// When null the field shows [SystemMouseCursors.basic] when
  /// [readOnly] and [SystemMouseCursors.text] otherwise, as before.
  final MouseCursor? mouseCursor;

  /// Called when the user taps outside the focused field, matching
  /// `TextField.onTapOutside`.
  ///
  /// When non-null it replaces the field's default behaviour (schedule
  /// an unfocus for the next frame), so the field keeps focus unless the
  /// callback unfocuses it. When null, the default unfocus applies. Like
  /// Flutter's text fields, it is only called while the field has focus.
  final TapRegionCallback? onTapOutside;

  /// Controller for the field's horizontal scroll view.
  ///
  /// When supplied, the scroll view uses it and the field does not
  /// dispose it; ownership stays with the caller, including across
  /// swaps. When null the field creates and owns a controller as
  /// before. The vertical viewport used by [softWrap] fields remains
  /// internally owned either way.
  final ScrollController? scrollController;

  /// Called with canonical LaTeX whenever the document changes.
  final ValueChanged<String>? onChanged;

  /// Called with canonical LaTeX when the input pipeline submits.
  final ValueChanged<String>? onSubmitted;

  /// Called when the input pipeline finishes editing.
  final VoidCallback? onEditingComplete;

  /// Reports Up on the first line, Down on the last line and Backspace in an
  /// empty field.
  ///
  /// The host owns expression lists, so the field never changes focus or
  /// deletes a row itself. A null callback leaves the key to ancestor
  /// shortcuts.
  final ValueChanged<MathFieldBoundaryEvent>? onBoundary;

  /// Builds the selection context menu (touch toolbar and desktop/web
  /// right-click menu alike).
  ///
  /// When null the field shows `AdaptiveTextSelectionToolbar.buttonItems`
  /// with the computed anchors and items.
  final MathContextMenuBuilder? contextMenuBuilder;

  @override
  State<MathField> createState() => MathFieldState();
}
