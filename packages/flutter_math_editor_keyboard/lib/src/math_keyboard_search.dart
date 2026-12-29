/// The search over everything the keyboard can insert.
///
/// It stands above a small alphabet inside the keyboard, so the field keeps its
/// focus and its caret while the person types a name. Without a name it lists
/// the whole catalog by group, with what was used last on top.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        KeyUpEvent,
        LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show
        BackspaceAction,
        CharacterAction,
        EnterAction,
        KeyBinding,
        KeyRole,
        KeyboardAction,
        KeyboardBehavior,
        KeyboardClock,
        KeyboardFeedback,
        KeyboardIcons,
        KeyboardLayer,
        KeyboardSizing,
        KeyboardTheme,
        Keymap,
        LayeredKeyboard,
        LayeredKeyboardController,
        LayeredKeyboardEvent,
        LayeredKeyboardEventType,
        LayerToAction,
        RowGap,
        RowItem,
        RowSpan,
        ShiftAction,
        SpaceAction;
import 'package:material_ui/material_ui.dart'
    show Icons, InkWell, Material, MaterialType, Theme;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, MathTemplate, MathTemplateCatalog;
import 'package:math_editor_core/math_editor_core.dart'
    show
        CommandCatalogue,
        FunctionNode,
        MathNode,
        MathNodeFactory,
        MathSlot,
        SequentialIdGenerator,
        SymbolKind,
        SymbolNode;

import 'math_key_role_styles.dart' show MathKeyRoleStyles;
import 'math_template_tile.dart' show MathTemplateTile;
import 'math_text_keyboard.dart' show textKeyIcon;

/// One result: a template, or a whole formula.
@immutable
sealed class _Result {
  const _Result();
}

final class _TemplateResult extends _Result {
  const _TemplateResult(this.template);

  final MathTemplate template;
}

final class _FormulaResult extends _Result {
  const _FormulaResult(this.latex);

  final String latex;
}

/// A titled run of results.
typedef _Section = ({String title, List<_Result> results, bool isFormula});

/// The search panel, in place of the keyboard's header and keys.
class MathKeyboardSearch extends StatefulWidget {
  /// Creates a search over [catalog] for the field of [controller].
  const MathKeyboardSearch({
    super.key,
    required this.controller,
    required this.catalog,
    required this.recentIds,
    required this.recentFormulas,
    required this.group,
    required this.onTemplate,
    required this.onFormula,
    required this.onClose,
    required this.styles,
    required this.keysTheme,
    required this.feedback,
    required this.clock,
    required this.sf,
    required this.barHeight,
    required this.keysHeight,
    required this.edge,
  });

  /// The field's controller; its policy decides what is offered.
  final MathEditingController controller;

  /// What can be found.
  final MathTemplateCatalog catalog;

  /// Ids of the templates picked last.
  final List<String> recentIds;

  /// LaTeX of the formulas the app offers.
  final List<String> recentFormulas;

  /// The group to start at, or null for the top.
  final String? group;

  /// Inserts a picked template.
  final ValueChanged<MathTemplate> onTemplate;

  /// Inserts a picked formula.
  final ValueChanged<String> onFormula;

  /// Goes back to the keys without a pick.
  final VoidCallback onClose;

  /// Resolved role colours.
  final MathKeyRoleStyles styles;

  /// The theme of the small alphabet.
  final KeyboardTheme keysTheme;

  /// What a key press feels and sounds like.
  final KeyboardFeedback feedback;

  /// Tells how long two taps on Shift are apart.
  final KeyboardClock clock;

  /// Width scale of the keyboard.
  final double sf;

  /// The height of the bar on top and of the search box.
  final double barHeight;

  /// The height of the small alphabet.
  final double keysHeight;

  /// The room above and below the alphabet.
  final double edge;

  @override
  State<MathKeyboardSearch> createState() => _MathKeyboardSearchState();
}

class _MathKeyboardSearchState extends State<MathKeyboardSearch> {
  static const double _gap = 8;

  /// How many entries of the command catalogue follow the curated ones.
  static const int _maxMoreSymbols = 24;

  final FocusNode _panelFocus = FocusNode(
    debugLabel: 'math-keyboard-search',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final ScrollController _scroll = ScrollController();
  final Map<String, GlobalKey> _groupKeys = <String, GlobalKey>{};
  late final LayeredKeyboardController _keys = LayeredKeyboardController(
    keymap: _keymap,
    onKeyEvent: _handleKey,
    clock: widget.clock,
  );

  String _query = '';
  int _highlighted = 0;
  int _activeSection = 0;
  List<_Section> _sections = const <_Section>[];
  List<double> _offsets = const <double>[];
  int _columns = 1;
  List<MathTemplate>? _symbols;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_handleHardwareKey);
    _scroll.addListener(_followScroll);
    if (widget.group != null) _revealGroupAfterLayout();
  }

  @override
  void didUpdateWidget(MathKeyboardSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.group != oldWidget.group && widget.group != null) {
      _query = '';
      _revealGroupAfterLayout();
    }
    if (!identical(widget.controller, oldWidget.controller)) _symbols = null;
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_handleHardwareKey);
    _keys.dispose();
    _scroll.dispose();
    _panelFocus.dispose();
    super.dispose();
  }

  // --- Typing ----------------------------------------------------------------

  void _setQuery(String query) {
    if (query == _query) return;
    setState(() {
      _query = query;
      _highlighted = 0;
      _activeSection = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _deleteBackward() {
    if (_query.isEmpty) return;
    _setQuery(_query.characters.skipLast(1).string);
  }

  void _handleKey(LayeredKeyboardEvent event) {
    final isRepeat = event.type == LayeredKeyboardEventType.keyRepeat;
    if (event.type != LayeredKeyboardEventType.keyTap && !isRepeat) return;
    switch (event.effectiveAction) {
      case BackspaceAction():
        _deleteBackward();
      case CharacterAction(:final character) when !isRepeat:
        _setQuery('$_query${event.character ?? character}');
      case SpaceAction() when !isRepeat:
        _setQuery('$_query ');
      case EnterAction() when !isRepeat:
        _pickHighlighted();
      default:
        break;
    }
  }

  /// Sends a hardware keyboard to the search while the field has the focus.
  KeyEventResult _handleHardwareKey(KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final hardware = HardwareKeyboard.instance;
    if (hardware.isControlPressed ||
        hardware.isMetaPressed ||
        hardware.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) widget.onClose();
      return KeyEventResult.handled;
    }
    // A focused button of the panel keeps its own keys.
    if (!_panelFocus.hasFocus) {
      final step = switch (key) {
        LogicalKeyboardKey.arrowLeft => -1,
        LogicalKeyboardKey.arrowRight => 1,
        LogicalKeyboardKey.arrowUp => -_columns,
        LogicalKeyboardKey.arrowDown => _columns,
        _ => 0,
      };
      if (step != 0) {
        _moveHighlight(step);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        if (event is! KeyRepeatEvent) _pickHighlighted();
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.backspace) {
      _deleteBackward();
      return KeyEventResult.handled;
    }
    final character = event.character;
    if (character == null ||
        character.isEmpty ||
        character.codeUnitAt(0) < 0x20 ||
        _panelFocus.hasFocus && character == ' ') {
      return KeyEventResult.ignored;
    }
    _setQuery('$_query$character');
    return KeyEventResult.handled;
  }

  // --- Results ---------------------------------------------------------------

  /// The symbols of the command catalogue that the curated catalog lacks.
  List<MathTemplate> _moreSymbols(CommandCatalogue commands) =>
      _symbols ??= () {
        final nodes = MathNodeFactory(SequentialIdGenerator());
        final known = <String>{
          for (final template in widget.catalog.templates) ...<String>{
            template.id,
            if (template.previewLatex.startsWith(r'\'))
              template.previewLatex.substring(1),
          },
        };
        return <MathTemplate>[
          for (final entry in commands.entries)
            if (!known.contains(entry.name) && entry.build(nodes) is SymbolNode)
              MathTemplate(
                id: 'command-${entry.name}',
                group: 'More symbols',
                label: entry.name,
                previewLatex: '\\${entry.name}',
                build: entry.build,
              ),
        ];
      }();

  /// What [query] asks for with a number: `3x4` is a matrix of that size and
  /// `log2` a logarithm to that base.
  static List<MathTemplate> _sized(String query) {
    if (_matrixSize.firstMatch(query) case final match?) {
      final rows = int.parse(match[1]!);
      final cols = int.parse(match[2]!);
      // The catalog has these two.
      if (rows == 2 && cols == 2) return const <MathTemplate>[];
      final row = List<String>.filled(cols, r'\square').join('&');
      final cells = List<String>.filled(rows, row).join(r'\\');
      return <MathTemplate>[
        for (final (environment, name) in const <(String, String)>[
          ('pmatrix', 'matrix'),
          ('bmatrix', 'bracketed matrix'),
        ])
          MathTemplate(
            id: '$environment-${rows}x$cols',
            group: 'Matrices',
            label: '$rows×$cols $name',
            previewLatex: '\\begin{$environment}$cells\\end{$environment}',
            build: (nodes) => nodes.matrix(environment, rows: rows, cols: cols),
          ),
      ];
    }
    if (_logBase.firstMatch(query) case final match?) {
      final base = match[1]!;
      return <MathTemplate>[
        MathTemplate.sequence(
          id: 'log-$base',
          group: 'Functions',
          label: 'Logarithm to base $base',
          previewLatex: '\\log_{$base}',
          buildNodes: (nodes) => <MathNode>[
            FunctionNode(id: nodes.ids.next(), name: 'log'),
            nodes.script(
              subscript: MathSlot(<MathNode>[
                for (final digit in base.split(''))
                  nodes.symbol(digit, kind: SymbolKind.number),
              ]),
            ),
            nodes.delimiter(),
          ],
        ),
      ];
    }
    return const <MathTemplate>[];
  }

  static final RegExp _matrixSize = RegExp(
    r'^([1-9])\s*[x×*]\s*([1-9])(?:\s+matrix)?$',
    caseSensitive: false,
  );
  static final RegExp _logBase = RegExp(
    r'^log\s*_?\s*(\d{1,3})$',
    caseSensitive: false,
  );

  List<_Section> _findSections() {
    final policy = widget.controller.constructPolicy;
    final available = widget.catalog.availableUnder(policy);
    final query = _query.trim();
    _Section templates(String title, Iterable<MathTemplate> templates) => (
      title: title,
      results: <_Result>[
        for (final template in templates) _TemplateResult(template),
      ],
      isFormula: false,
    );
    _Section formulas(Iterable<String> formulas) => (
      title: 'Past formulas',
      results: <_Result>[for (final latex in formulas) _FormulaResult(latex)],
      isFormula: true,
    );
    final List<_Section> sections;
    if (query.isEmpty) {
      final allowed = available.toSet();
      sections = <_Section>[
        templates('Recent', <MathTemplate>[
          for (final id in widget.recentIds)
            if (widget.catalog.byId(id) case final template?)
              if (allowed.contains(template)) template,
        ]),
        formulas(widget.recentFormulas),
        for (final group in widget.catalog.groups)
          templates(
            group,
            available.where((template) => template.group == group),
          ),
      ];
    } else {
      final allowed = available.toSet();
      final lower = query.toLowerCase();
      final more = _moreSymbols(widget.controller.commandCatalogue);
      sections = <_Section>[
        templates('Results', <MathTemplate>[
          ...widget.catalog.search(query).where(allowed.contains),
          ..._sized(query).where(
            (template) => template
                .buildAll(MathNodeFactory(SequentialIdGenerator()))
                .every(policy.allowsNode),
          ),
        ]),
        formulas(
          widget.recentFormulas.where(
            (latex) => latex.toLowerCase().contains(lower),
          ),
        ),
        // One letter is in the name of nearly every symbol.
        if (query.length > 1)
          templates(
            'More symbols',
            MathTemplateCatalog(more).search(query).take(_maxMoreSymbols),
          ),
      ];
    }
    return <_Section>[
      for (final section in sections)
        if (section.results.isNotEmpty) section,
    ];
  }

  List<_Result> get _flat => <_Result>[
    for (final section in _sections) ...section.results,
  ];

  void _pick(_Result result) => switch (result) {
    _TemplateResult(:final template) => widget.onTemplate(template),
    _FormulaResult(:final latex) => widget.onFormula(latex),
  };

  void _pickHighlighted() {
    final results = _flat;
    if (_query.trim().isEmpty && _highlighted == 0) {
      // Nothing was asked for yet, so Enter has nothing to insert.
      return;
    }
    if (_highlighted < results.length) _pick(results[_highlighted]);
  }

  void _moveHighlight(int step) {
    final count = _flat.length;
    if (count == 0) return;
    setState(() => _highlighted = (_highlighted + step).clamp(0, count - 1));
    var before = 0;
    for (final (index, section) in _sections.indexed) {
      final inSection = _highlighted - before;
      if (inSection < section.results.length) {
        final columns = _columnsOf(section);
        _revealOffset(
          _offsets[index] +
              _headerExtent +
              (inSection ~/ columns) * (_tileHeight + _gap),
          _tileHeight,
        );
        return;
      }
      before += section.results.length;
    }
  }

  void _revealOffset(double start, double extent) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final target = start < position.pixels
        ? start
        : start + extent > position.pixels + position.viewportDimension
        ? start + extent - position.viewportDimension
        : position.pixels;
    if (target != position.pixels) {
      position.jumpTo(target.clamp(0, position.maxScrollExtent));
    }
  }

  // --- Groups ----------------------------------------------------------------

  void _revealGroupAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final index = _sections.indexWhere(
        (section) => section.title == widget.group,
      );
      if (index >= 0) _showSection(index, isAnimated: false);
    });
  }

  void _showSection(int index, {bool isAnimated = true}) {
    if (!_scroll.hasClients || index >= _offsets.length) return;
    final target = _offsets[index].clamp(0.0, _scroll.position.maxScrollExtent);
    if (isAnimated && !MediaQuery.disableAnimationsOf(context)) {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scroll.jumpTo(target);
    }
  }

  void _followScroll() {
    if (_offsets.isEmpty) return;
    final position = _scroll.position;
    var active = _offsets.lastIndexWhere(
      (offset) => offset <= position.pixels + 1,
    );
    // The last groups may be too short to reach the top.
    if (position.pixels >= position.maxScrollExtent - 1 &&
        position.maxScrollExtent > 0) {
      active = _offsets.length - 1;
    }
    if (active < 0) active = 0;
    if (active == _activeSection) return;
    setState(() => _activeSection = active);
    // The chip of the group in view follows along in the bar.
    final chip = _groupKeys[_sections[active].title]?.currentContext;
    if (chip != null) Scrollable.ensureVisible(chip, alignment: 0.5);
  }

  // --- Layout ----------------------------------------------------------------

  double get _textGrowth => MediaQuery.textScalerOf(context).scale(10) / 10;

  double get _tileHeight => MathTemplateTile.height + 14 * (_textGrowth - 1);

  double get _headerExtent => 8 + 16 * _textGrowth;

  int _columnsOf(_Section section) =>
      section.isFormula ? math.max(2, _columns ~/ 2) : _columns;

  void _measure(double width) {
    _columns = math.max(
      2,
      ((width + _gap) / (MathTemplateTile.width + _gap)).floor(),
    );
    var offset = 0.0;
    _offsets = <double>[
      for (final section in _sections)
        () {
          final start = offset;
          final rows = (section.results.length / _columnsOf(section)).ceil();
          offset += _headerExtent + rows * (_tileHeight + _gap);
          return start;
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    _sections = _findSections();
    final hasQuery = _query.trim().isNotEmpty;
    return Focus(
      focusNode: _panelFocus,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Search',
        child: Column(
          key: const ValueKey<String>('math-keyboard-search-panel'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(height: widget.barHeight, child: _buildBar(hasQuery)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _measure(constraints.maxWidth);
                    return _buildResults(hasQuery);
                  },
                ),
              ),
            ),
            SizedBox(height: widget.barHeight, child: _buildBox()),
            SizedBox(height: widget.edge),
            SizedBox(height: widget.keysHeight, child: _buildKeys()),
          ],
        ),
      ),
    );
  }

  Widget _buildBar(bool hasQuery) {
    final count = _flat.length;
    final style = (Theme.of(context).textTheme.labelLarge ?? const TextStyle())
        .copyWith(color: widget.styles.headerUtilityColor);
    return Row(
      children: <Widget>[
        _IconButton(
          key: const ValueKey<String>('math-keyboard-search-back'),
          icon: Icons.arrow_back,
          label: 'Back to keys',
          size: math.max(40, widget.barHeight),
          color: widget.styles.headerUtilityColor,
          onTap: widget.onClose,
        ),
        Expanded(
          child: hasQuery
              ? Semantics(
                  liveRegion: true,
                  child: Text(
                    switch (count) {
                      0 => 'Nothing found',
                      1 => '1 result',
                      _ => '$count results',
                    },
                    key: const ValueKey<String>('math-keyboard-search-count'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      for (final (index, section) in _sections.indexed)
                        KeyedSubtree(
                          key: _groupKeys.putIfAbsent(
                            section.title,
                            GlobalKey.new,
                          ),
                          child: _GroupChip(
                            key: ValueKey<String>(
                              'math-keyboard-search-group-${section.title}',
                            ),
                            label: section.title,
                            isActive: index == _activeSection,
                            styles: widget.styles,
                            onTap: () => _showSection(index),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildResults(bool hasQuery) {
    if (_sections.isEmpty) {
      return Center(
        child: Text(
          'Try another name, such as root, sum or alpha.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: widget.styles.captionColor),
        ),
      );
    }
    var before = 0;
    return CustomScrollView(
      key: const ValueKey<String>('math-keyboard-search-results'),
      controller: _scroll,
      slivers: <Widget>[
        for (final section in _sections) ...<Widget>[
          SliverToBoxAdapter(
            child: SizedBox(
              height: _headerExtent,
              child: Align(
                alignment: AlignmentDirectional.bottomStart,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Semantics(
                    header: true,
                    child: Text(
                      section.title,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: widget.styles.captionColor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _buildGrid(section, () {
            final start = before;
            before += section.results.length;
            return start;
          }(), hasQuery),
        ],
      ],
    );
  }

  Widget _buildGrid(_Section section, int firstIndex, bool hasQuery) =>
      SliverPadding(
        padding: const EdgeInsets.only(bottom: _gap),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: _columnsOf(section),
            mainAxisExtent: _tileHeight,
            mainAxisSpacing: _gap,
            crossAxisSpacing: _gap,
          ),
          itemCount: section.results.length,
          itemBuilder: (context, index) {
            final result = section.results[index];
            final isHighlighted =
                firstIndex + index == _highlighted &&
                (hasQuery || _highlighted > 0);
            return switch (result) {
              _TemplateResult(:final template) => MathTemplateTile(
                key: ValueKey<String>(
                  section.title == 'Recent'
                      ? 'math-template-recent-${template.id}'
                      : 'math-template-tile-${template.id}',
                ),
                previewLatex: template.previewLatex,
                label: template.label,
                semanticLabel: 'Insert ${template.label}',
                styles: widget.styles,
                isHighlighted: isHighlighted,
                canRequestFocus: true,
                onTap: () => _pick(result),
              ),
              _FormulaResult(:final latex) => MathTemplateTile(
                key: ValueKey<String>('math-keyboard-formula-$index'),
                previewLatex: latex,
                semanticLabel: 'Insert formula $latex',
                styles: widget.styles,
                isHighlighted: isHighlighted,
                canRequestFocus: true,
                onTap: () => _pick(result),
              ),
            };
          },
        ),
      );

  Widget _buildBox() {
    final styles = widget.styles;
    final hasText = _query.isNotEmpty;
    final style = (Theme.of(context).textTheme.bodyLarge ?? const TextStyle())
        .copyWith(color: hasText ? styles.neutral.glyph : styles.captionColor);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: styles.neutral.fill,
          shape: const StadiumBorder(),
        ),
        child: Row(
          children: <Widget>[
            const SizedBox(width: 12),
            Icon(Icons.search, size: 20, color: styles.captionColor),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                key: const ValueKey<String>('math-keyboard-search-box'),
                textField: true,
                label: 'Name to search for',
                value: _query,
                excludeSemantics: true,
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    // The end of a long name stays in view while it is typed.
                    reverse: hasText,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                      ),
                      child: Row(
                        children: <Widget>[
                          Text(
                            hasText ? _query : 'sine, root, alpha, arrow…',
                            maxLines: 1,
                            style: style,
                          ),
                          if (hasText)
                            Container(
                              width: 2,
                              height: 18 * _textGrowth,
                              margin: const EdgeInsets.only(left: 1),
                              color: styles.primary.fill,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (hasText)
              _IconButton(
                key: const ValueKey<String>('math-keyboard-search-clear'),
                icon: Icons.close,
                label: 'Clear search',
                size: 40,
                color: styles.captionColor,
                onTap: () => _setQuery(''),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeys() => Directionality(
    textDirection: TextDirection.ltr,
    child: LayeredKeyboard(
      controller: _keys,
      feedback: widget.feedback,
      behavior: const KeyboardBehavior(
        isDimmedOnAlternatePopup: false,
        enableFocusNavigation: true,
      ),
      sizing: KeyboardSizing.stretched(
        height: widget.keysHeight,
        minScale: widget.sf,
        maxScale: widget.sf,
      ),
      iconResolver: textKeyIcon,
      theme: widget.keysTheme,
      keyBuilder: (context, binding, child) => KeyedSubtree(
        key: ValueKey<String>(switch (binding.action) {
          CharacterAction(:final character) => 'math-search-key-$character',
          BackspaceAction() => 'math-search-key-backspace',
          SpaceAction() => 'math-search-key-space',
          ShiftAction() => 'math-search-key-shift',
          LayerToAction() => 'math-search-key-${binding.label}',
          _ => 'math-search-key-enter',
        }),
        child: child,
      ),
    ),
  );

  /// The keys are where they are on the letters page, and as wide.
  static final Keymap _keymap = Keymap(
    name: 'math-search',
    layers: <KeyboardLayer>[
      KeyboardLayer.rows('letters', <List<RowItem>>[
        _characters('qwertyuiop'),
        <RowItem>[
          const RowGap(flex: 0.5),
          ..._characters('asdfghjkl'),
          const RowGap(flex: 0.5),
        ],
        <RowItem>[
          const RowSpan(KeyBinding.shift(semanticLabel: 'Shift'), _sideKey),
          ..._characters('zxcvbnm'),
          const RowSpan(KeyBinding.backspace(), _sideKey),
        ],
        const <RowItem>[
          RowSpan(
            KeyBinding(
              action: KeyboardAction.layerTo('digits'),
              label: '123',
              semanticLabel: 'Digits and signs',
              role: KeyRole.action,
            ),
            _sideKey,
          ),
          ..._spaceAndEnter,
        ],
      ]),
      KeyboardLayer.rows('digits', <List<RowItem>>[
        _characters('1234567890'),
        _characters('+-×/=<>!()'),
        <RowItem>[
          for (final sign in _characters(r'\^_{},.')) RowSpan(sign, 8.5 / 7),
          const RowSpan(KeyBinding.backspace(), _sideKey),
        ],
        const <RowItem>[
          RowSpan(
            KeyBinding(
              action: KeyboardAction.layerTo('letters'),
              label: 'abc',
              semanticLabel: 'Letters',
              role: KeyRole.action,
            ),
            _sideKey,
          ),
          ..._spaceAndEnter,
        ],
      ]),
    ],
  );

  /// The width of the keys at both ends of the lower rows, in letters.
  static const double _sideKey = 1.5;

  static const List<RowItem> _spaceAndEnter = <RowItem>[
    RowSpan(KeyBinding.space(), 7),
    RowSpan(
      KeyBinding(
        action: KeyboardAction.enter(),
        icon: KeyboardIcons.enter,
        semanticLabel: 'Insert the first result',
        role: KeyRole.primary,
      ),
      _sideKey,
    ),
  ];

  static List<KeyBinding> _characters(String characters) => <KeyBinding>[
    for (final character in characters.split(''))
      KeyBinding(action: KeyboardAction.character(character), label: character),
  ];
}

/// A group in the bar: it scrolls the results to that group.
class _GroupChip extends StatelessWidget {
  const _GroupChip({
    super.key,
    required this.label,
    required this.isActive,
    required this.styles,
    required this.onTap,
  });

  final String label;
  final bool isActive;
  final MathKeyRoleStyles styles;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: isActive,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      child: Material(
        type: isActive ? MaterialType.canvas : MaterialType.transparency,
        color: isActive ? styles.function.fill : null,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                style:
                    (Theme.of(context).textTheme.labelLarge ??
                            const TextStyle())
                        .copyWith(
                          color: isActive
                              ? styles.function.glyph
                              : styles.headerUtilityColor,
                        ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.size,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final double size;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: Icon(icon, size: 22, color: color),
      ),
    ),
  );
}
