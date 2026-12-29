/// The inline suggestion list shown while a `\command` buffer is open.
///
/// This is a pure presentation widget: the ranked command names come from
/// `math_editor_core` and the first row is the one Space/Enter/Tab commits.
library;

import 'package:flutter/widgets.dart';

import '../theme/math_editor_palette.dart' show MathEditorPalette;

/// The dimmed ghost-completion suffix rendered after the caret.
///
/// Pure presentation: [suffix] is the remainder of the top-ranked command
/// name after the typed query (see `ghostCompletionSuffix` in core). The
/// ghost is visual only — it never commits, never takes pointer input and
/// is excluded from semantics, so screen readers hear the typed buffer,
/// not the suggestion.
class CommandGhost extends StatelessWidget {
  /// Creates a ghost showing [suffix] at [fontSize] within [height].
  ///
  /// The suffix is vertically centred in [height] (the caret rect
  /// height) so its baseline sits on the typed buffer's text line
  /// instead of hanging from the caret's top edge.
  const CommandGhost({
    super.key,
    required this.suffix,
    required this.fontSize,
    this.height,
  });

  /// The completion remainder after the typed query (no backslash).
  final String suffix;

  /// Field font size the ghost text matches.
  final double fontSize;

  /// Height of the caret line to centre the suffix in; defaults to
  /// [fontSize] when omitted.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final palette = MathEditorPalette.of(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          height: height ?? fontSize,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              suffix,
              key: const ValueKey<String>('command-ghost-suffix'),
              style: TextStyle(
                fontSize: fontSize,
                color: palette.onSurface.withValues(alpha: 0.45),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small list of ranked command suggestions.
///
/// Rows are rendered in the order given, so callers pass the output of the
/// core fuzzy ranking directly. [selectedIndex] marks the row that a commit
/// key will accept.
class CommandPopover extends StatefulWidget {
  /// Creates a popover listing [suggestions] for [query].
  const CommandPopover({
    super.key,
    required this.query,
    required this.suggestions,
    this.selectedIndex = 0,
    this.onSelected,
    this.tapRegionGroupId,
  });

  /// The text typed so far, without the leading backslash.
  final String query;

  /// Command names in ranking order, best first.
  final List<String> suggestions;

  /// Index of the suggestion a commit key accepts.
  final int selectedIndex;

  /// Called when a row is tapped, with that row's command name.
  final ValueChanged<String>? onSelected;

  /// The owning field's tap-group id, so selecting a suggestion does
  /// not unfocus the field that opened this popover.
  final Object? tapRegionGroupId;

  @override
  State<CommandPopover> createState() => _CommandPopoverState();
}

class _CommandPopoverState extends State<CommandPopover> {
  final ScrollController _scroll = ScrollController();

  @override
  void didUpdateWidget(CommandPopover old) {
    super.didUpdateWidget(old);
    if (old.selectedIndex != widget.selectedIndex) {
      // Keep the highlighted row visible after many ArrowDowns.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        const rowHeight = 24.0;
        final target = widget.selectedIndex * rowHeight;
        final view = _scroll.position.viewportDimension;
        final top = _scroll.offset;
        if (target < top) {
          _scroll.animateTo(
            target,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
          );
        } else if (target + rowHeight > top + view) {
          _scroll.animateTo(
            target + rowHeight - view,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MathEditorPalette.of(context);
    final baseStyle = DefaultTextStyle.of(context).style
        .copyWith(color: palette.onSurface);
    return TapRegion(
      groupId: widget.tapRegionGroupId,
      child: Semantics(
        label: 'Command suggestions for ${widget.query}',
        child: Container(
          constraints: const BoxConstraints(maxWidth: 240, maxHeight: 240),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: palette.surface,
            border: Border.all(color: palette.outline),
            borderRadius: BorderRadius.circular(4),
          ),
          child: SingleChildScrollView(
            controller: _scroll,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < widget.suggestions.length; i++)
                  Semantics(
                    button: true,
                    selected: i == widget.selectedIndex,
                    label: 'Insert \\${widget.suggestions[i]}',
                    child: GestureDetector(
                      onTap: () =>
                          widget.onSelected?.call(widget.suggestions[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          '\\${widget.suggestions[i]}',
                          style: i == widget.selectedIndex
                              ? baseStyle.copyWith(fontWeight: FontWeight.bold)
                              : baseStyle,
                        ),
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
}
