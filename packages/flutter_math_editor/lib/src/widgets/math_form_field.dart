/// A [FormField] wrapper around [MathField].
library;

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show InputDecoration;
import 'package:math_editor_core/math_editor_core.dart'
    show CommandCatalogue, MathConstructPolicy, MathDecimalSeparator;

import '../controller/math_editing_controller.dart';
import '../foundation/math_clipboard.dart' show MathClipboard;
import '../semantics/spoken_math.dart' show SpokenMathConfig;
import 'math_field.dart';
import 'math_field_style.dart';
import '../foundation/math_field_boundary.dart' show MathFieldBoundaryEvent;
import '../foundation/math_keyboard_type.dart';

/// A math field that participates in `Form.validate()` and `Form.save()`.
///
/// The field owns a [MathEditingController] when none is supplied and keeps
/// the [FormField] value synchronized with the controller's canonical LaTeX.
/// Validators therefore observe the live document, and `onSaved` callbacks
/// receive the current LaTeX instead of only the initial value. A validation
/// error is merged into the supplied [InputDecoration]; the inner [MathField]
/// paints it through `InputDecorator`. Math-editing parameters such as
/// [readOnly], [autofocus] and [enableCommandMode] are forwarded unchanged to
/// the inner [MathField].
class MathFormField extends FormField<String> {
  /// Creates a math form field.
  ///
  /// [controller] is shared with the inner [MathField]; when it is null the
  /// field creates one from `initialValue` and disposes it on unmount.
  /// [decoration] may carry its own `errorText`, which is replaced by the
  /// validation error while one is present.
  MathFormField({
    super.key,
    this.controller,
    super.initialValue,
    this.focusNode,
    this.clipboard,
    this.decoration = const InputDecoration(),
    this.style,
    this.softWrap = false,
    this.softWrapBreakPenalties = true,
    this.keyboardType = MathKeyboardType.platformDefault,
    this.autofocus = false,
    this.readOnly = false,
    this.isPrivate = false,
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
    super.validator,
    super.onSaved,
    super.enabled,
    AutovalidateMode autovalidateMode = AutovalidateMode.disabled,
  }) : super(
         autovalidateMode: autovalidateMode,
         builder: (field) => (field as MathFormFieldState).buildField(),
       );

  /// The controller shared with the inner [MathField], or null when the field
  /// creates and owns one.
  final MathEditingController? controller;

  /// The focus node passed to the inner [MathField].
  final FocusNode? focusNode;

  /// Clipboard for hardware copy/cut/paste, forwarded to the inner
  /// [MathField]; in-memory by default.
  final MathClipboard? clipboard;

  /// Decoration whose `errorText` is replaced by the validation error.
  final InputDecoration? decoration;

  /// Styling forwarded to the inner [MathField].
  final MathFieldStyle? style;

  /// Whether the inner [MathField] wraps at safe root-level opportunities.
  ///
  /// Defaults to false. See [MathField.softWrap] for the root-only policy and
  /// natural-growth/scroll behavior.
  final bool softWrap;

  /// Whether the inner [MathField] keeps operator-aware break penalties.
  ///
  /// Defaults to true. See [MathField.softWrapBreakPenalties]; it has no
  /// effect unless [softWrap] is enabled.
  final bool softWrapBreakPenalties;

  /// The requested on-screen keyboard mode for the inner [MathField].
  final MathKeyboardType keyboardType;

  /// Whether the inner [MathField] requests focus on mount.
  final bool autofocus;

  /// Whether document edits are disabled while focus, selection, and copy
  /// remain available.
  ///
  /// Defaults to false. See [MathField.readOnly].
  final bool readOnly;

  /// Whether what is copied from this field stays out of the hosted keyboard's
  /// clipboard panel. The system clipboard gets it either way.
  final bool isPrivate;

  /// Screen-reader label forwarded to the inner [MathField].
  final String? semanticLabel;

  /// Whether typing a backslash opens the inline command buffer.
  final bool enableCommandMode;

  /// Optional command catalogue for inline command mode.
  final CommandCatalogue? commandCatalogue;

  /// Which constructs the inner [MathField] accepts as user input.
  final MathConstructPolicy? constructPolicy;

  /// How the inner [MathField] verbalizes its document.
  final SpokenMathConfig? spokenMath;

  /// The decimal separator forwarded to the inner [MathField].
  final MathDecimalSeparator? decimalSeparator;

  /// The platform keyboard action forwarded to the inner [MathField].
  ///
  /// When null the field defaults to [TextInputAction.done]. See
  /// [MathField.textInputAction].
  final TextInputAction? textInputAction;

  /// Hover cursor forwarded to the inner [MathField].
  ///
  /// When null the default readOnly-dependent cursor applies. See
  /// [MathField.mouseCursor].
  final MouseCursor? mouseCursor;

  /// Tap-outside callback forwarded to the inner [MathField].
  ///
  /// When non-null it replaces the default unfocus. See
  /// [MathField.onTapOutside].
  final TapRegionCallback? onTapOutside;

  /// Horizontal scroll controller forwarded to the inner [MathField].
  ///
  /// The field does not dispose a supplied controller. See
  /// [MathField.scrollController].
  final ScrollController? scrollController;

  /// Called with canonical LaTeX whenever the document changes.
  final ValueChanged<String>? onChanged;

  /// Called with canonical LaTeX when the input pipeline submits.
  final ValueChanged<String>? onSubmitted;

  /// Called when the input pipeline finishes editing.
  final VoidCallback? onEditingComplete;

  /// Reports Up/Down/Backspace at the field edge.
  final ValueChanged<MathFieldBoundaryEvent>? onBoundary;

  @override
  FormFieldState<String> createState() => MathFormFieldState();
}

/// State for [MathFormField], bridging the controller and the form value.
class MathFormFieldState extends FormFieldState<String> {
  late MathEditingController _effectiveController;
  bool _ownsController = false;
  bool _syncingBaseline = false;

  MathFormField get _field => widget as MathFormField;

  @override
  void initState() {
    super.initState();
    _createController();
    if (_effectiveController.latex != value) {
      setValue(_effectiveController.latex);
    }
  }

  @override
  void didUpdateWidget(covariant MathFormField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_field.controller != oldWidget.controller) {
      if (_ownsController) _effectiveController.dispose();
      _createController();
      setValue(_effectiveController.latex);
      return;
    }
    if (_field.initialValue == oldWidget.initialValue) return;
    if (_ownsController) {
      // A new initial value is a new baseline for an internally owned
      // controller; keep the form value in lockstep.
      _replaceBaseline(_field.initialValue ?? '');
    } else {
      // With an external controller its content is authoritative.
      setValue(_effectiveController.latex);
    }
  }

  /// Resets both the form value and the editor document to [initialValue].
  ///
  /// `FormFieldState.reset()` only updates the form value, which used to leave
  /// the inner `MathField` showing stale content.
  @override
  void reset() {
    final previous = _effectiveController.latex;
    super.reset();
    _replaceBaseline(_field.initialValue ?? '');
    final current = _effectiveController.latex;
    if (current != previous) _field.onChanged?.call(current);
  }

  void _replaceBaseline(String initial) {
    // Initial-value updates can run while the Form is building; resetting
    // also must not mark the field as freshly edited by the user.
    _syncingBaseline = true;
    try {
      _effectiveController.latex = initial;
      setValue(_effectiveController.latex);
    } finally {
      _syncingBaseline = false;
    }
  }

  void _createController() {
    final supplied = _field.controller;
    _ownsController = supplied == null;
    _effectiveController =
        supplied ?? MathEditingController(initialLatex: _field.initialValue);
  }

  @override
  void dispose() {
    if (_ownsController) _effectiveController.dispose();
    super.dispose();
  }

  /// Builds the inner field, forwarding the validation error through the
  /// decoration so `InputDecorator` paints both its label and error border.
  Widget buildField() {
    final decoration = (_field.decoration ?? const InputDecoration()).copyWith(
      errorText: errorText,
    );
    return MathField(
      controller: _effectiveController,
      focusNode: _field.focusNode,
      clipboard: _field.clipboard,
      enabled: widget.enabled,
      readOnly: _field.readOnly,
      isPrivate: _field.isPrivate,
      autofocus: _field.autofocus,
      commandCatalogue: _field.commandCatalogue,
      constructPolicy: _field.constructPolicy,
      spokenMath: _field.spokenMath,
      decimalSeparator: _field.decimalSeparator,
      textInputAction: _field.textInputAction,
      mouseCursor: _field.mouseCursor,
      onTapOutside: _field.onTapOutside,
      scrollController: _field.scrollController,
      decoration: decoration,
      style: _field.style,
      softWrap: _field.softWrap,
      softWrapBreakPenalties: _field.softWrapBreakPenalties,
      semanticLabel: _field.semanticLabel,
      keyboardType: _field.keyboardType,
      enableCommandMode: _field.enableCommandMode,
      onChanged: _handleChanged,
      onSubmitted: _field.onSubmitted,
      onEditingComplete: _field.onEditingComplete,
      onBoundary: _field.onBoundary,
    );
  }

  void _handleChanged(String latex) {
    if (_syncingBaseline) return;
    didChange(latex);
    _field.onChanged?.call(latex);
  }
}
