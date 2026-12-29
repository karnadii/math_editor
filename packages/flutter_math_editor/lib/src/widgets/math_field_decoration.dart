/// Full `InputDecoration` painting for a `MathField`.
///
/// The editable child is wrapped in an [InputDecorator] so every decoration
/// affordance — label, hint, helper/error text, prefix and suffix, fill and
/// the enabled, focused, error and focused-error borders — is resolved by
/// Material from the caller's [InputDecoration] and the ambient [Theme].
library;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show
        FloatingLabelBehavior,
        InputBorder,
        InputDecoration,
        InputDecorationTheme,
        InputDecorationThemeData,
        InputDecorator,
        Theme,
        UnderlineInputBorder;

/// Matches Material's floating-label transition so content and label move
/// together when an empty outlined field gains focus or its first character.
const Duration _kFloatingLabelInsetDuration = Duration(milliseconds: 167);

/// Wraps a math field's editable child with a fully themed decoration.
///
/// Null [InputDecoration] properties are filled from the ambient theme by
/// [InputDecorator]. The field supplies its content-padding fallback and
/// normalized enabled state; all colour and border decisions stay with
/// Material so light and dark themes work.
class MathFieldDecoration extends StatelessWidget {
  /// Creates a decoration around [child].
  const MathFieldDecoration({
    super.key,
    required this.decoration,
    required this.contentPadding,
    required this.isFocused,
    required this.isEmpty,
    this.isHovering = false,
    this.child,
  });

  /// The caller-supplied decoration; null fields resolve from the theme.
  final InputDecoration decoration;

  /// Padding used when [decoration] does not set `contentPadding`.
  final EdgeInsetsGeometry contentPadding;

  /// Whether the field currently has focus; drives the focused border.
  final bool isFocused;

  /// Whether the pointer is hovering over the field; drives hover styling.
  final bool isHovering;

  /// Whether the document is empty; drives the hint and floating label.
  final bool isEmpty;

  /// The editable content, typically the formula inside a scroll view.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final effective = decoration.contentPadding == null
        ? decoration.copyWith(contentPadding: contentPadding)
        : decoration;
    final decorationTheme = InputDecorationTheme.of(context);
    return InputDecorator(
      decoration: effective,
      isFocused: isFocused,
      isHovering: isHovering,
      isEmpty: isEmpty,
      child: _withFloatingLabelInset(
        context,
        effective.applyDefaults(decorationTheme),
        decorationTheme,
        child,
      ),
    );
  }

  /// Nudges the editable content down past the floating outline label.
  ///
  /// An outlined [InputDecorator] centres the content and draws the floating
  /// label across the top border, so half of the label sits in the content
  /// area. A one-line text field never notices, but a tall formula reaches the
  /// label and leaves a visibly larger gap below than above. Adding the
  /// label's lower half as a top inset shifts the formula just enough for the
  /// visible gaps to match.
  Widget? _withFloatingLabelInset(
    BuildContext context,
    InputDecoration decoration,
    InputDecorationThemeData decorationTheme,
    Widget? child,
  ) {
    if (child == null) return null;
    final hasLabel = decoration.labelText != null || decoration.label != null;
    if (!hasLabel) return child;

    final behavior = decoration.floatingLabelBehavior;
    final labelShouldWithdraw =
        !isEmpty ||
        (isFocused && decoration.enabled) ||
        behavior == FloatingLabelBehavior.always;
    final isFloating =
        behavior != FloatingLabelBehavior.never && labelShouldWithdraw;

    final hasError = decoration.errorText != null || decoration.error != null;
    final states = <WidgetState>{
      if (!decoration.enabled) WidgetState.disabled,
      if (isFocused) WidgetState.focused,
      if (isHovering) WidgetState.hovered,
      if (hasError) WidgetState.error,
    };
    final InputBorder? stateBorder;
    if (!decoration.enabled) {
      stateBorder = hasError
          ? decoration.errorBorder
          : decoration.disabledBorder;
    } else if (isFocused) {
      stateBorder = hasError
          ? decoration.focusedErrorBorder
          : decoration.focusedBorder;
    } else {
      stateBorder = hasError
          ? decoration.errorBorder
          : decoration.enabledBorder;
    }
    final border =
        WidgetStateProperty.resolveAs(stateBorder, states) ??
        WidgetStateProperty.resolveAs(decoration.border, states) ??
        const UnderlineInputBorder();
    if (!border.isOutline) return child;

    final defaultLabelStyle =
        WidgetStateProperty.resolveAs(
          decorationTheme.floatingLabelStyle,
          states,
        ) ??
        const TextStyle();
    final labelOverride =
        WidgetStateProperty.resolveAs(decoration.floatingLabelStyle, states) ??
        WidgetStateProperty.resolveAs(decoration.labelStyle, states);
    final labelStyle =
        (Theme.of(context).textTheme.titleMedium ?? const TextStyle())
            .merge(defaultLabelStyle)
            .merge(labelOverride)
            .copyWith(height: 1);
    final textScaler = MediaQuery.maybeTextScalerOf(context);
    final labelHeight =
        (textScaler?.scale(labelStyle.fontSize ?? 16.0) ?? 16.0) *
        (labelStyle.height ?? 1.0);
    // Material scales a floating label to 0.75; its lower half is what
    // intrudes into the content box.
    final inset = isFloating ? labelHeight * 0.75 / 2 : 0.0;
    return AnimatedPadding(
      duration: _kFloatingLabelInsetDuration,
      curve: Curves.fastOutSlowIn,
      padding: EdgeInsetsDirectional.only(top: inset),
      child: child,
    );
  }
}
