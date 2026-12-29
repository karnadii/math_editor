/// The panels for moving, selecting, copying and pasting, shown in place of
/// the keys.
///
/// They follow the text editing and clipboard panels of
/// `flutter_layered_keyboard_panels`, but work on the formula: the caret also
/// goes up into a numerator and down into a denominator, and what was copied
/// shows as math.
library;

import 'dart:async' show Timer;
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, InkWell, Material, Theme;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, MathKeyboardInput;

import 'math_key_role_styles.dart' show MathKeyRoleStyles, MathKeyStyle;
import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_keyboard_panels.dart' show CopiedFormulas;
import 'math_template_tile.dart' show MathTemplateTile;

/// Moves the caret, selects, copies and pastes.
class MathKeyboardEditingPanel extends StatefulWidget {
  /// Creates the panel for the field behind [input].
  const MathKeyboardEditingPanel({
    super.key,
    required this.controller,
    required this.input,
    required this.onClose,
    required this.styles,
    required this.sf,
  });

  /// The field's controller; the panel follows its selection.
  final MathEditingController controller;

  /// The sink that shares the hardware keys' paths.
  final MathKeyboardInput input;

  /// Goes back to the keys.
  final VoidCallback onClose;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// Width scale of the keyboard.
  final double sf;

  @override
  State<MathKeyboardEditingPanel> createState() =>
      _MathKeyboardEditingPanelState();
}

class _MathKeyboardEditingPanelState extends State<MathKeyboardEditingPanel> {
  bool _isSelecting = false;

  void _move(TraversalDirection direction) =>
      widget.input.move(direction, extend: _isSelecting);

  /// Runs [edit] and ends the selection it used up.
  void _finish(VoidCallback edit) {
    edit();
    if (_isSelecting) setState(() => _isSelecting = false);
  }

  Widget _button({
    required String id,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool repeats = false,
    bool? isOn,
    String? caption,
    MathKeyStyle? style,
    int flex = 1,
  }) => Expanded(
    flex: flex,
    child: _PanelButton(
      key: ValueKey<String>('math-keyboard-edit-$id'),
      icon: icon,
      label: label,
      caption: caption,
      isOn: isOn,
      repeats: repeats,
      style: isOn ?? false
          ? widget.styles.active
          : style ?? widget.styles.neutral,
      disabledColor: widget.styles.disabledForeground,
      sf: widget.sf,
      onTap: onTap,
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(<Listenable>[
      widget.controller,
      widget.controller.repaintNotifier,
    ]),
    builder: (context, _) {
      final input = widget.input;
      final hasSelection = !widget.controller.selection.isCollapsed;
      final function = widget.styles.function;
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Padding(
          key: const ValueKey<String>('math-keyboard-editing-panel'),
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                flex: 3,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _button(
                      id: 'left',
                      icon: Icons.arrow_back,
                      label: 'Left',
                      repeats: true,
                      onTap: () => _move(TraversalDirection.left),
                      flex: 2,
                    ),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          _button(
                            id: 'up',
                            icon: Icons.arrow_upward,
                            label: 'Up',
                            repeats: true,
                            onTap: () => _move(TraversalDirection.up),
                          ),
                          _button(
                            id: 'select',
                            icon: Icons.highlight_alt,
                            label: 'Select',
                            caption: 'Select',
                            isOn: _isSelecting,
                            onTap: () =>
                                setState(() => _isSelecting = !_isSelecting),
                          ),
                          _button(
                            id: 'down',
                            icon: Icons.arrow_downward,
                            label: 'Down',
                            repeats: true,
                            onTap: () => _move(TraversalDirection.down),
                          ),
                        ],
                      ),
                    ),
                    _button(
                      id: 'right',
                      icon: Icons.arrow_forward,
                      label: 'Right',
                      repeats: true,
                      onTap: () => _move(TraversalDirection.right),
                      flex: 2,
                    ),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          _button(
                            id: 'select-all',
                            icon: Icons.select_all,
                            label: 'Select all',
                            caption: 'Select all',
                            onTap: input.selectAll,
                          ),
                          _button(
                            id: 'copy',
                            icon: Icons.copy,
                            label: 'Copy',
                            caption: 'Copy',
                            onTap: hasSelection
                                ? () => _finish(input.copy)
                                : null,
                          ),
                          _button(
                            id: 'paste',
                            icon: Icons.content_paste,
                            label: 'Paste',
                            caption: 'Paste',
                            onTap: () => _finish(input.paste),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _button(
                      id: 'back',
                      icon: Icons.dialpad,
                      label: 'Back to keys',
                      onTap: widget.onClose,
                      style: function,
                      flex: 2,
                    ),
                    _button(
                      id: 'start',
                      icon: Icons.first_page,
                      label: 'Start of the formula',
                      onTap: () => input.moveToStart(extend: _isSelecting),
                      flex: 2,
                    ),
                    _button(
                      id: 'end',
                      icon: Icons.last_page,
                      label: 'End of the formula',
                      onTap: () => input.moveToEnd(extend: _isSelecting),
                      flex: 2,
                    ),
                    _button(
                      id: 'cut',
                      icon: Icons.cut,
                      label: 'Cut',
                      onTap: hasSelection ? () => _finish(input.cut) : null,
                    ),
                    _button(
                      id: 'delete',
                      icon: Icons.backspace_outlined,
                      label: 'Backspace',
                      repeats: true,
                      onTap: () => _finish(input.backspace),
                      style: function,
                      flex: 2,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The formulas that were copied last, to insert again.
class MathKeyboardClipboardPanel extends StatefulWidget {
  /// Creates a panel over [copied].
  const MathKeyboardClipboardPanel({
    super.key,
    required this.copied,
    required this.isPrivate,
    required this.onFormula,
    required this.onPaste,
    required this.onClose,
    required this.styles,
    required this.sf,
  });

  /// What the panel lists.
  final CopiedFormulas copied;

  /// Whether copies from the field are not kept.
  final bool isPrivate;

  /// Inserts a formula of the list.
  final ValueChanged<String> onFormula;

  /// Pastes the clipboard of the phone.
  final VoidCallback onPaste;

  /// Goes back to the keys.
  final VoidCallback onClose;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// Width scale of the keyboard.
  final double sf;

  @override
  State<MathKeyboardClipboardPanel> createState() =>
      _MathKeyboardClipboardPanelState();
}

class _MathKeyboardClipboardPanelState
    extends State<MathKeyboardClipboardPanel> {
  Widget _button(
    String id,
    IconData icon,
    String label,
    VoidCallback? onTap, {
    MathKeyStyle? style,
    String? caption,
  }) => Expanded(
    child: _PanelButton(
      key: ValueKey<String>('math-keyboard-clipboard-$id'),
      icon: icon,
      label: label,
      caption: caption ?? label,
      style: style ?? widget.styles.neutral,
      disabledColor: widget.styles.disabledForeground,
      sf: widget.sf,
      onTap: onTap,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final formulas = widget.copied.values;
    final textGrowth = MediaQuery.textScalerOf(context).scale(10) / 10;
    return Column(
      key: const ValueKey<String>('math-keyboard-clipboard-panel'),
      children: <Widget>[
        SizedBox(
          height: 44 * math.min(textGrowth, 1.4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _button(
                'back',
                Icons.dialpad,
                'Back to keys',
                widget.onClose,
                style: widget.styles.function,
                caption: 'Keys',
              ),
              _button('paste', Icons.content_paste, 'Paste', widget.onPaste),
              _button(
                'clear',
                Icons.delete_outline,
                'Clear the list',
                formulas.isEmpty ? null : () => setState(widget.copied.clear),
                caption: 'Clear',
              ),
            ],
          ),
        ),
        Expanded(
          child: formulas.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      widget.isPrivate
                          ? 'This field is private, so nothing copied from it '
                                'is kept here.'
                          : 'Formulas you copy stay here for an hour.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: widget.styles.captionColor,
                      ),
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisExtent: MathTemplateTile.height,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  itemCount: formulas.length,
                  itemBuilder: (context, index) => MathTemplateTile(
                    key: ValueKey<String>('math-keyboard-copied-$index'),
                    previewLatex: formulas[index],
                    semanticLabel: 'Insert formula ${formulas[index]}',
                    styles: widget.styles,
                    canRequestFocus: true,
                    onTap: () => widget.onFormula(formulas[index]),
                  ),
                ),
        ),
      ],
    );
  }
}

/// A key-like button of a panel, which repeats while it is held if it
/// [repeats].
class _PanelButton extends StatefulWidget {
  const _PanelButton({
    super.key,
    required this.icon,
    required this.label,
    required this.style,
    required this.disabledColor,
    required this.sf,
    required this.onTap,
    this.caption,
    this.isOn,
    this.repeats = false,
  });

  final IconData icon;

  /// What a screen reader says.
  final String label;

  /// The words beside the icon.
  final String? caption;
  final bool? isOn;
  final bool repeats;
  final MathKeyStyle style;
  final Color disabledColor;
  final double sf;

  /// Null while there is nothing to act on.
  final VoidCallback? onTap;

  @override
  State<_PanelButton> createState() => _PanelButtonState();
}

class _PanelButtonState extends State<_PanelButton> {
  static const Duration _delay = Duration(milliseconds: 400);
  static const Duration _interval = Duration(milliseconds: 60);

  Timer? _timer;
  bool _hasRepeated = false;

  void _startRepeating() {
    _hasRepeated = false;
    _timer?.cancel();
    _timer = Timer(_delay, () {
      _hasRepeated = true;
      widget.onTap?.call();
      _timer = Timer.periodic(_interval, (_) => widget.onTap?.call());
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _handleTap() {
    _stop();
    if (!_hasRepeated) widget.onTap?.call();
    _hasRepeated = false;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEnabled = widget.onTap != null;
    final color = isEnabled ? widget.style.glyph : widget.disabledColor;
    final radius = BorderRadius.circular(MathKeyboardMetrics.baseRadius);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: true,
        enabled: isEnabled,
        toggled: widget.isOn,
        label: widget.label,
        onTap: widget.onTap,
        excludeSemantics: true,
        child: Material(
          color: widget.style.fill,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: isEnabled ? _handleTap : null,
            onTapDown: widget.repeats && isEnabled
                ? (_) => _startRepeating()
                : null,
            onTapCancel: widget.repeats ? _stop : null,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(widget.icon, size: 22 * widget.sf, color: color),
                    if (widget.caption case final caption?) ...<Widget>[
                      const SizedBox(width: 6),
                      Text(
                        caption,
                        maxLines: 1,
                        style:
                            (Theme.of(context).textTheme.labelLarge ??
                                    const TextStyle())
                                .copyWith(color: color),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
