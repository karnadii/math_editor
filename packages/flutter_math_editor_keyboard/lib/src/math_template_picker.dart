/// The searchable template picker.
///
/// A keyboard-owned panel: it lists [MathTemplateCatalog] entries by group,
/// keeps a recents row, filters with a live search, hides templates the field's
/// `MathConstructPolicy` rejects, and inserts through
/// `MathEditingController.insertTemplate` (which is `insertStructure`).
///
/// The hosted keyboard has its own search over the same catalog. This
/// picker is for the device keyboard and for apps with a place of their own for
/// it, such as a toolbar.
library;

import 'package:material_ui/material_ui.dart';

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show
        MathEditingController,
        MathTemplate,
        MathTemplateCatalog,
        MathTemplateInsertionX;

import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;

import 'math_key_role_styles.dart' show MathKeyRoleStyles;
import 'math_keyboard_metrics.dart' show MathKeyboardMetrics;
import 'math_keyboard_theme_data.dart' show MathKeyboardThemeData;
import 'math_template_tile.dart' show MathTemplateTile;

const _pickerKey = ValueKey<String>('math-template-picker');
const _searchKey = ValueKey<String>('math-template-search');
const _recentsKey = ValueKey<String>('math-template-recents');
const _emptyKey = ValueKey<String>('math-template-empty');
const _groupFilterKey = ValueKey<String>('math-template-group-filter');
const _closeKey = ValueKey<String>('math-template-close');

/// Finder id of one template tile.
String templateTileKey(String id) => 'math-template-tile-$id';

/// Finder id of one recent-template tile.
String templateRecentKey(String id) => 'math-template-recent-$id';

/// Finder id of one group header.
String templateGroupKey(String group) => 'math-template-group-$group';

/// Searchable, grouped template picker with recents.
///
/// Selecting a tile inserts the template into [controller] as one undoable
/// structural edit and then calls [onTemplateSelected]; the host decides
/// whether that closes the picker. [recentTemplateIds] is the host's recents
/// list (most recent first) and [initialGroup] optionally starts the picker
/// filtered to one group, as a long press on a structure key does.
class MathTemplatePicker extends StatefulWidget {
  /// Creates a picker for [controller].
  const MathTemplatePicker({
    super.key,
    required this.controller,
    this.catalog,
    this.recentTemplateIds = const <String>[],
    this.onTemplateSelected,
    this.onClose,
    this.initialGroup,
    this.autofocusSearch = true,
  });

  /// The field controller templates are inserted into.
  final MathEditingController controller;

  /// Templates to show; null selects [MathTemplateCatalog.standard].
  final MathTemplateCatalog? catalog;

  /// Recent template ids, most recent first.
  final List<String> recentTemplateIds;

  /// Called after a template was inserted.
  final ValueChanged<MathTemplate>? onTemplateSelected;

  /// Called by the close button; the button is hidden when null.
  final VoidCallback? onClose;

  /// Optional group filter applied on open.
  final String? initialGroup;

  /// Whether the search field takes focus when the picker is built.
  final bool autofocusSearch;

  @override
  State<MathTemplatePicker> createState() => _MathTemplatePickerState();
}

class _MathTemplatePickerState extends State<MathTemplatePicker> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'template-search');
  String _query = '';
  String? _group;

  @override
  void initState() {
    super.initState();
    _group = widget.initialGroup;
  }

  @override
  void didUpdateWidget(covariant MathTemplatePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialGroup != widget.initialGroup) {
      _group = widget.initialGroup;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  MathTemplateCatalog get _catalog =>
      widget.catalog ?? MathTemplateCatalog.standard;

  void _select(MathTemplate template) {
    // Only notify (recents/close in the host) when insertion happened;
    // a policy-rejected or read-only no-op keeps the picker open.
    if (widget.controller.insertTemplate(template)) {
      widget.onTemplateSelected?.call(template);
    }
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
    _searchFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final palette = MathEditorPalette.of(context);
    final themeData = MathKeyboardThemeData.of(context);
    final styles = MathKeyRoleStyles.resolve(
      palette: palette,
      brightness: Theme.of(context).brightness,
      overrides: themeData,
    );
    final available = _catalog.availableUnder(
      widget.controller.constructPolicy,
    );
    final searching = _query.trim().isNotEmpty;
    final group = _group;
    // Groups follow their best match, so the first tile is the best one.
    final visible = (searching ? _catalog.search(_query) : available)
        .where(
          (template) =>
              (group == null || template.group == group) &&
              available.contains(template),
        )
        .toList();

    final recent = <MathTemplate>[];
    if (!searching && group == null) {
      for (final id in widget.recentTemplateIds) {
        final template = _catalog.byId(id);
        if (template != null && available.contains(template)) {
          recent.add(template);
        }
      }
    }

    final groups = <String>[];
    for (final template in visible) {
      if (!groups.contains(template.group)) groups.add(template.group);
    }

    final textTheme = Theme.of(context).textTheme;
    final panelRadius = BorderRadius.circular(
      MathKeyboardMetrics.radius().clamp(6, 12).toDouble(),
    );
    return Material(
      key: _pickerKey,
      color: palette.surfaceContainerLowest,
      elevation: 8,
      shadowColor: Theme.of(context).shadowColor,
      borderRadius: panelRadius,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Template picker',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Templates',
                      style: (textTheme.titleMedium ?? const TextStyle())
                          .copyWith(
                            color: palette.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  if (widget.onClose != null)
                    Semantics(
                      button: true,
                      label: 'Close template picker',
                      excludeSemantics: true,
                      child: InkWell(
                        key: _closeKey,
                        onTap: widget.onClose,
                        customBorder: const CircleBorder(),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(
                            Icons.close,
                            size: 20,
                            color: styles.headerUtilityColor,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: _searchKey,
                controller: _search,
                focusNode: _searchFocus,
                autofocus: widget.autofocusSearch,
                textInputAction: TextInputAction.search,
                style: TextStyle(fontSize: 14, color: palette.onSurface),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search templates',
                  hintStyle: TextStyle(
                    fontSize: 14,
                    color: palette.onSurfaceVariant,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    size: 18,
                    color: palette.onSurfaceVariant,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: _clearSearch,
                        ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(borderRadius: panelRadius),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
              if (group != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Semantics(
                      button: true,
                      label: 'Clear $group filter',
                      excludeSemantics: true,
                      child: InkWell(
                        key: _groupFilterKey,
                        onTap: () => setState(() => _group = null),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: styles.neutral.hovered,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                group,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: styles.neutral.glyph,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.close,
                                size: 14,
                                color: styles.neutral.glyph,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (recent.isNotEmpty)
                        _section(
                          'Recents',
                          recent,
                          palette: palette,
                          styles: styles,
                          headerKey: _recentsKey,
                          tileKey: templateRecentKey,
                        ),
                      for (final name in groups)
                        _section(
                          name,
                          visible
                              .where((template) => template.group == name)
                              .toList(),
                          palette: palette,
                          styles: styles,
                          headerKey: ValueKey<String>(templateGroupKey(name)),
                          tileKey: templateTileKey,
                        ),
                      if (visible.isEmpty && recent.isEmpty)
                        Padding(
                          key: _emptyKey,
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            searching
                                ? 'No templates match "$_query".'
                                : 'No templates available.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: palette.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(
    String title,
    List<MathTemplate> templates, {
    required MathEditorPalette palette,
    required MathKeyRoleStyles styles,
    required Key headerKey,
    required String Function(String id) tileKey,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            header: true,
            child: Padding(
              key: headerKey,
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.onSurfaceVariant,
                ),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final template in templates)
                SizedBox(
                  width: MathTemplateTile.width,
                  height: MathTemplateTile.height,
                  child: MathTemplateTile(
                    key: ValueKey<String>(tileKey(template.id)),
                    previewLatex: template.previewLatex,
                    label: template.label,
                    semanticLabel: 'Insert ${template.label}',
                    styles: styles,
                    onTap: () => _select(template),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
