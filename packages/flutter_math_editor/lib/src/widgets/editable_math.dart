/// The `widgets.dart`-only editable math field.
///
/// [EditableMath] shares the whole editing implementation with the Material
/// `MathField` — the same state class drives both — but it never paints a
/// Material decoration, never shows a Material scrollbar, and never builds
/// the Material selection toolbar. It therefore runs under a bare
/// `WidgetsApp`, or under nothing more than `Directionality`, `MediaQuery`
/// and an `Overlay`, with no `MaterialApp`, no `Scaffold` and no
/// `MaterialLocalizations` ancestor. Hosts that want a Material look keep
/// using `MathField` (also exported from
/// `package:flutter_math_editor/material.dart`).
///
/// Sharing mechanism: [EditableMath] builds the shared field state in
/// widgets-only mode, switched by the internal [EditableMathScope]. The
/// state reads the scope to skip the `InputDecoration` painting, use the
/// `RawScrollbar` scroll path, and fall back to
/// [editableMathDefaultContextMenuBuilder]. Colours for the selection
/// handles, command popover and ghost text come from the fallback
/// `ThemeData` that `Theme.of` supplies when no `Theme` ancestor is present.
library;

import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show CommandCatalogue, MathConstructPolicy, MathDecimalSeparator;

import '../controller/math_editing_controller.dart' show MathEditingController;
import '../foundation/math_clipboard.dart' show MathClipboard;
import '../foundation/math_field_boundary.dart' show MathFieldBoundaryEvent;
import '../foundation/math_keyboard_type.dart' show MathKeyboardType;
import '../overlays/selection_overlay.dart'
    show MathContextMenuBuilder, MathContextMenuDetails;
import '../semantics/spoken_math.dart' show SpokenMathConfig;
import 'math_field.dart' show MathField;
import 'math_field_style.dart' show MathFieldStyle;

/// Builds the chrome around an [EditableMath]'s formula.
///
/// Return [MathFieldDecorationDetails.child] wrapped in a `Container`,
/// `DecoratedBox` or any other widget. It runs again whenever one of the
/// details changes. When no builder is supplied the field applies the
/// resolved `MathFieldStyle.contentPadding` and nothing else.
typedef MathFieldDecorationBuilder = Widget Function(
  BuildContext context,
  MathFieldDecorationDetails details,
);

/// What an [EditableMath] tells its [MathFieldDecorationBuilder].
///
/// One object instead of one argument per flag, so a later release can add a
/// detail without breaking the builders that already exist.
@immutable
final class MathFieldDecorationDetails {
  /// Creates the details; a detail added later is always optional here.
  const MathFieldDecorationDetails({
    required this.child,
    this.isFocused = false,
    this.isHovering = false,
    this.isEmpty = false,
    this.enabled = true,
  });

  /// The formula, already inside its scroll views.
  final Widget child;

  /// Whether the field has keyboard focus.
  final bool isFocused;

  /// Whether a pointer hovers over the field.
  final bool isHovering;

  /// Whether the document is empty.
  final bool isEmpty;

  /// Whether the field accepts input.
  final bool enabled;
}

/// Switches the shared field state into widgets-only mode.
///
/// Internal plumbing (not exported by the barrel): [EditableMath] wraps the
/// shared state in this scope; the state checks for it to skip every
/// Material-only piece while keeping the single editing implementation.
class EditableMathScope extends InheritedWidget {
  /// Creates a widgets-only mode scope around [child].
  const EditableMathScope({
    super.key,
    required this.decorationBuilder,
    required super.child,
  });

  /// The host decoration builder, if any; carried here so the shared state
  /// can invoke it without the Material widget knowing the type.
  final MathFieldDecorationBuilder? decorationBuilder;

  @override
  bool updateShouldNotify(EditableMathScope oldWidget) =>
      decorationBuilder != oldWidget.decorationBuilder;
}

/// A focusable, tappable WYSIWYG math field that needs no Material ancestor.
///
/// This is the `widgets.dart`-only sibling of `MathField`: the same editing
/// pipeline (hardware keys, IME, command mode, selection handles, ghost
/// completion and semantics), but with no `InputDecoration`, no Material
/// scrollbar and no Material selection toolbar. It mounts and edits inside
/// a bare `WidgetsApp` — or a manual `Directionality` + `MediaQuery` +
/// `Overlay` harness — without a `MaterialApp`, `Scaffold` or
/// `MaterialLocalizations`.
///
/// Decoration is the host's job: pass a [decorationBuilder] to wrap the
/// formula with live focus/hover/empty/enabled flags, or omit it for the
/// bare padded formula. The selection context menu falls back to a minimal
/// widgets-only menu ([editableMathDefaultContextMenuBuilder]) when
/// [contextMenuBuilder] is null, so right-click and long-press menus render
/// without Material localizations.
class EditableMath extends StatelessWidget {
  /// Creates a widgets-only math field.
  ///
  /// Parameters mirror `MathField`'s editing surface; the Material
  /// `decoration` is replaced by the optional [decorationBuilder].
  const EditableMath({
    super.key,
    this.controller,
    this.focusNode,
    this.clipboard,
    this.decorationBuilder,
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

  /// Optional chrome around the formula; see [MathFieldDecorationBuilder].
  final MathFieldDecorationBuilder? decorationBuilder;

  /// The controller to edit; one is created when null.
  final MathEditingController? controller;

  /// The focus node to use; one is created when null.
  final FocusNode? focusNode;

  /// Clipboard for hardware copy/cut/paste; in-memory by default.
  final MathClipboard? clipboard;

  /// Field styling; null derives everything from the ambient theme.
  final MathFieldStyle? style;

  /// The requested on-screen keyboard mode.
  final MathKeyboardType keyboardType;

  /// Whether the field requests focus on mount.
  final bool autofocus;

  /// Whether the field can receive focus and user input.
  final bool enabled;

  /// Whether document edits are disabled while focus, selection, and copy
  /// remain available.
  final bool readOnly;

  /// Whether what is copied from this field stays out of the hosted keyboard's
  /// clipboard panel. The system clipboard gets it either way.
  final bool isPrivate;

  /// Whether to wrap the formula at safe root-level break opportunities.
  final bool softWrap;

  /// Whether soft-wrap break opportunities keep their operator-aware
  /// penalties. No effect unless [softWrap] is enabled.
  final bool softWrapBreakPenalties;

  /// Screen-reader label for the field.
  final String? semanticLabel;

  /// Whether typing a backslash opens the inline command buffer.
  final bool enableCommandMode;

  /// Optional command catalogue for inline command mode.
  final CommandCatalogue? commandCatalogue;

  /// Which constructs this field accepts as user input.
  final MathConstructPolicy? constructPolicy;

  /// How the field verbalizes its document for assistive technology.
  final SpokenMathConfig? spokenMath;

  /// The decimal separator to display and speak.
  final MathDecimalSeparator? decimalSeparator;

  /// The action button of the platform keyboard.
  final TextInputAction? textInputAction;

  /// The cursor shown over the field while the pointer hovers it.
  final MouseCursor? mouseCursor;

  /// Called when the user taps outside the focused field.
  final TapRegionCallback? onTapOutside;

  /// Controller for the field's horizontal scroll view.
  final ScrollController? scrollController;

  /// Called with canonical LaTeX whenever the document changes.
  final ValueChanged<String>? onChanged;

  /// Called with canonical LaTeX when the input pipeline submits.
  final ValueChanged<String>? onSubmitted;

  /// Called when the input pipeline finishes editing.
  final VoidCallback? onEditingComplete;

  /// Reports Up, Down and Backspace at the field boundaries.
  final ValueChanged<MathFieldBoundaryEvent>? onBoundary;

  /// Builds the selection context menu; null uses the widgets-only default.
  final MathContextMenuBuilder? contextMenuBuilder;

  @override
  Widget build(BuildContext context) {
    // The shared state runs in widgets-only mode under the scope: no
    // InputDecoration is painted (the decoration argument is never built),
    // the RawScrollbar path replaces the Material scrollbar, and the
    // selection menu falls back to the widgets-only builder.
    return EditableMathScope(
      decorationBuilder: decorationBuilder,
      child: MathField(
        controller: controller,
        focusNode: focusNode,
        clipboard: clipboard,
        style: style,
        keyboardType: keyboardType,
        autofocus: autofocus,
        enabled: enabled,
        readOnly: readOnly,
        isPrivate: isPrivate,
        softWrap: softWrap,
        softWrapBreakPenalties: softWrapBreakPenalties,
        semanticLabel: semanticLabel,
        enableCommandMode: enableCommandMode,
        commandCatalogue: commandCatalogue,
        constructPolicy: constructPolicy,
        spokenMath: spokenMath,
        decimalSeparator: decimalSeparator,
        textInputAction: textInputAction,
        mouseCursor: mouseCursor,
        onTapOutside: onTapOutside,
        scrollController: scrollController,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        onEditingComplete: onEditingComplete,
        onBoundary: onBoundary,
        contextMenuBuilder: contextMenuBuilder,
      ),
    );
  }
}

/// The minimal `widgets.dart`-only selection menu used by [EditableMath].
///
/// Builds a plain positioned column of the same button items the Material
/// toolbar would show (their labels are already plain strings), so the menu
/// renders without `MaterialLocalizations`. Internal default: hosts pass
/// their own `contextMenuBuilder` for branded menus.
Widget editableMathDefaultContextMenuBuilder(
  BuildContext context,
  MathContextMenuDetails details,
) {
  final MathContextMenuDetails(:anchors, :buttonItems) = details;
  final textColor =
      context.getInheritedWidgetOfExactType<DefaultTextStyle>()?.style.color ??
      const Color(0xFF000000);
  final globalAnchor = anchors.primaryAnchor;
  final overlayBox = Overlay.maybeOf(context)?.context.findRenderObject();
  final localAnchor =
      overlayBox is RenderBox && overlayBox.attached && overlayBox.hasSize
      ? overlayBox.globalToLocal(globalAnchor)
      : globalAnchor;
  return Positioned.fill(
    child: CustomSingleChildLayout(
      delegate: DesktopTextSelectionToolbarLayoutDelegate(
        anchor: Offset(
          localAnchor.dx < 0 ? 0.0 : localAnchor.dx,
          localAnchor.dy < 0 ? 0.0 : localAnchor.dy,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFFFFFFF),
          border: Border.all(color: const Color(0xFF9E9E9E)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final item in buttonItems)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: item.onPressed,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Text(
                      item.label ?? '',
                      style: TextStyle(color: textColor),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
