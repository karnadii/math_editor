/// The catalog behind the keyboard's search and its template picker.
///
/// A [MathTemplate] is a small, immutable recipe: the nodes it builds come from
/// the field's own [MathNodeFactory], so inserted ids join the document's id
/// space, and the caret target is the template's [MathTemplate.slotIndex].
///
/// [MathTemplateInsertionX.insertTemplate] deliberately lives here as an
/// extension instead of a method on the controller: the controller module must
/// not depend on templates, while templates build nodes through the
/// controller's factory.
library;

import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, leaveTextBody;
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        FunctionNode,
        MathConstructPolicy,
        MathNode,
        MathNodeBuilder,
        MathNodeFactory,
        MathPosition,
        MathSelection,
        MathSlot,
        SequentialIdGenerator,
        SlotSegment,
        SymbolKind,
        mathDocumentFromLatex;
import 'package:meta/meta.dart';

import '../controller/math_editing_controller.dart' show MathEditingController;

/// One thing the catalog can insert: a structure, a function or a symbol.
///
/// [id] is stable and unique inside a catalog, [group] is the picker section,
/// [label] is the human name and [keywords] feed the search (together with the
/// label, group and id). [previewLatex] is display-only LaTeX for the picker
/// tile: `\blacksquare` marks the slot the caret enters and `\square` the other
/// placeholder slots. [build] creates the real node, and [slotIndex] is the
/// slot of that node the caret enters after insertion (slot 0 by default).
@immutable
final class MathTemplate {
  /// Creates a template.
  const MathTemplate({
    required this.id,
    required this.group,
    required this.label,
    this.keywords = const <String>[],
    this.slotIndex = 0,
    required this.previewLatex,
    required this.build,
  }) : _buildNodes = null;

  /// Creates a template of several nodes side by side, such as a function and
  /// its parentheses.
  ///
  /// [buildNodes] makes them from left to right. The caret enters slot
  /// [slotIndex] of the last one, and a selection moves in there.
  MathTemplate.sequence({
    required this.id,
    required this.group,
    required this.label,
    this.keywords = const <String>[],
    this.slotIndex = 0,
    required this.previewLatex,
    required List<MathNode> Function(MathNodeFactory nodes) buildNodes,
  }) : _buildNodes = buildNodes,
       build = ((nodes) => buildNodes(nodes).last);

  /// Stable, unique identifier inside a catalog (used by recents).
  final String id;

  /// Picker section this template belongs to.
  final String group;

  /// Human-readable name, also announced by assistive technology.
  final String label;

  /// Extra search terms besides [label], [group] and [id].
  final List<String> keywords;

  /// The slot of the built node the caret enters after insertion.
  final int slotIndex;

  /// Display-only LaTeX drawn on the picker tile.
  final String previewLatex;

  /// Builds the node to insert, or the one the caret enters where there are
  /// several. [buildAll] returns every one.
  final MathNodeBuilder build;

  final List<MathNode> Function(MathNodeFactory nodes)? _buildNodes;

  /// Builds everything this template inserts, from left to right.
  List<MathNode> buildAll(MathNodeFactory nodes) =>
      _buildNodes?.call(nodes) ?? <MathNode>[build(nodes)];
}

/// An ordered, immutable set of [MathTemplate]s.
///
/// Groups keep their first-appearance order, which is the order the picker
/// shows them in. [availableUnder] applies a host's construct policy by
/// building each template with a scratch factory and asking the policy, so the
/// picker never offers a template the document would silently reject.
@immutable
final class MathTemplateCatalog {
  /// Creates a catalog from [templates].
  MathTemplateCatalog(List<MathTemplate> templates)
    : templates = List<MathTemplate>.unmodifiable(templates),
      groups = List<String>.unmodifiable(_orderedGroups(templates));

  /// The shipped catalog used by the standard keyboard picker.
  static final MathTemplateCatalog standard = MathTemplateCatalog(
    standardMathTemplates,
  );

  /// Templates in catalog order.
  final List<MathTemplate> templates;

  /// Distinct group names in first-appearance order.
  final List<String> groups;

  static List<String> _orderedGroups(List<MathTemplate> templates) {
    final seen = <String>{};
    return <String>[
      for (final template in templates)
        if (seen.add(template.group)) template.group,
    ];
  }

  /// The template with [id], or null.
  MathTemplate? byId(String id) {
    for (final template in templates) {
      if (template.id == id) return template;
    }
    // Keep saved recents from before the unit-fraction rename usable.
    if (id == 'mixed-number' && identical(this, standard)) {
      return byId('unit-fraction');
    }
    return null;
  }

  /// Templates of [group] in catalog order.
  List<MathTemplate> inGroup(String group) => List<MathTemplate>.unmodifiable(
    templates.where((template) => template.group == group),
  );

  /// Templates matching [query], the best match first.
  ///
  /// The query is split on whitespace and matched case-insensitively against
  /// the id, label, keywords and group; every term must match. A name beats a
  /// word in one, which beats the start of a word, so `sin` finds the sine
  /// before the arcsine. Capitals only decide between equal matches, so `Gamma`
  /// finds the capital letter first. The `×` of a size may be typed as `x`, and
  /// a LaTeX name with or without its backslash. A blank query returns the
  /// whole catalog in its order.
  List<MathTemplate> search(String query) {
    final typed = <String>[
      for (final term in query.split(RegExp(r'\s+')))
        if (term.startsWith(r'\')) term.substring(1) else term,
    ]..removeWhere((term) => term.isEmpty);
    final terms = <String>[for (final term in typed) _folded(term)];
    final capitals = typed.where((term) => term != term.toLowerCase());
    if (terms.isEmpty) return templates;
    final ranked = <(int, MathTemplate)>[
      for (final template in templates)
        if (_rank(template, terms) case final rank?) (rank, template),
    ];
    // `List.sort` is not stable, so equal ranks compare by catalog order.
    final order = <MathTemplate, int>{
      for (final (index, (_, template)) in ranked.indexed) template: index,
    };
    ranked.sort((a, b) {
      final byRank = a.$1.compareTo(b.$1);
      if (byRank != 0) return byRank;
      final isCapital = capitals.any(a.$2.id.startsWith);
      if (isCapital != capitals.any(b.$2.id.startsWith)) {
        return isCapital ? -1 : 1;
      }
      return order[a.$2]!.compareTo(order[b.$2]!);
    });
    return List<MathTemplate>.unmodifiable(ranked.map((entry) => entry.$2));
  }

  /// [text] as it is compared: the case is not, and `×` is typed as `x`.
  static String _folded(String text) => text.toLowerCase().replaceAll('×', 'x');

  /// How well [terms] name [template], 0 being best, or null for no match.
  static int? _rank(MathTemplate template, List<String> terms) {
    final id = _folded(template.id);
    final names = <String>[
      id,
      _folded(template.label),
      for (final keyword in template.keywords) _folded(keyword),
    ];
    final group = _folded(template.group);
    var total = 0;
    for (final term in terms) {
      final int rank;
      if (id == term || names[1] == term) {
        rank = 0;
      } else {
        final words = names.expand(
          (name) => <String>[name, ...name.split(_wordGap)],
        );
        if (words.contains(term)) {
          rank = 1;
        } else if (words.any((word) => word.startsWith(term))) {
          rank = 2;
        } else if (id.contains(term)) {
          rank = 3;
        } else if (group == term || term.length > 3 && group.contains(term)) {
          rank = 4;
        } else {
          return null;
        }
      }
      total += rank;
    }
    return total;
  }

  static final RegExp _wordGap = RegExp(r'[\s\-]+');

  /// Templates whose built node [policy] allows, in catalog order.
  ///
  /// Each template is built with a throwaway id generator: the check is about
  /// which constructs the template contains, never about its ids.
  List<MathTemplate> availableUnder(MathConstructPolicy policy) {
    if (policy == MathConstructPolicy.all) return templates;
    final scratch = MathNodeFactory(SequentialIdGenerator());
    return List<MathTemplate>.unmodifiable(
      templates.where(
        (template) => template.buildAll(scratch).every(policy.allowsNode),
      ),
    );
  }
}

/// Inserts a [MathTemplate] into a [MathEditingController]'s document.
extension MathTemplateInsertionX on MathEditingController {
  /// Inserts [template] as one structural edit.
  ///
  /// The template's node goes through [MathEditingController.insertStructure],
  /// so it inherits every structure rule for free: the construct policy can
  /// reject it, a non-empty selection wraps into slot 0, the caret enters
  /// [MathTemplate.slotIndex], and one undo restores the previous document.
  ///
  /// Returns whether the document changed: false when the policy rejects
  /// the template or the controller is read-only, so hosts can skip
  /// recents/close bookkeeping for insertions that never happened.
  bool insertTemplate(MathTemplate template) {
    final before = document;
    final built = template.buildAll(nodes);
    if (built.length == 1) {
      insertStructure(built.single, slotIndex: template.slotIndex);
    } else if (built.every(constructPolicy.allowsNode)) {
      _insertSequence(built, template.slotIndex);
    }
    return !identical(before, document);
  }

  void _insertSequence(List<MathNode> built, int slotIndex) {
    final state = leaveTextBody(value);
    final selected = EditorActions.selectedNodes(state);
    final target = built.last;
    final entered = target.withSlot(
      slotIndex,
      MathSlot(<MathNode>[...selected, ...target.slots[slotIndex].children]),
    );
    final inserted = EditorActions.insertNodes(state, <MathNode>[
      ...built.take(built.length - 1),
      entered,
    ]);
    applyEdit(
      EditorState(
        document: inserted.document,
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[
              ...inserted.selection.extent.slotPath,
              SlotSegment(entered.id, slotIndex),
            ],
            offset: selected.length,
          ),
        ),
      ),
    );
  }
}

/// A symbol or a function without slots, built from its LaTeX.
MathTemplate _symbol(
  String latex,
  String group,
  String label, {
  String? id,
  List<String> keywords = const <String>[],
}) => MathTemplate(
  id: id ?? (latex.startsWith(r'\') ? latex.substring(1) : latex),
  group: group,
  label: label,
  keywords: keywords,
  previewLatex: latex,
  build: (nodes) =>
      mathDocumentFromLatex(latex, ids: nodes.ids).root.children.single,
);

/// A calculator function with its parentheses, such as `mean(…)`.
MathTemplate _call(
  String name,
  String label, {
  String? id,
  List<String> keywords = const <String>[],
  bool isBinary = false,
}) => MathTemplate.sequence(
  id: id ?? name,
  group: 'Numbers',
  label: label,
  keywords: <String>[name, ...keywords],
  previewLatex: '\\operatorname{$name}',
  buildNodes: (nodes) => <MathNode>[
    FunctionNode(id: nodes.ids.next(), name: name),
    nodes.delimiter(
      body: isBinary
          ? MathSlot(<MathNode>[
              nodes.symbol(',', kind: SymbolKind.punctuation),
            ])
          : null,
    ),
  ],
);

/// The Greek letters by command name, with other names they are searched by.
const Map<String, List<String>> _greekLetters = <String, List<String>>{
  'alpha': <String>['a'],
  'beta': <String>['b'],
  'gamma': <String>['g'],
  'delta': <String>['d'],
  'epsilon': <String>['e'],
  'varepsilon': <String>['epsilon'],
  'zeta': <String>['z'],
  'eta': <String>['h'],
  'theta': <String>['angle'],
  'vartheta': <String>['theta'],
  'iota': <String>['i'],
  'kappa': <String>['k'],
  'lambda': <String>['l', 'wavelength'],
  'mu': <String>['m', 'mean', 'micro'],
  'nu': <String>['n', 'frequency'],
  'xi': <String>['x'],
  'omicron': <String>['o'],
  'pi': <String>['p', 'circle'],
  'rho': <String>['r', 'density'],
  'sigma': <String>['s', 'deviation'],
  'varsigma': <String>['final sigma'],
  'tau': <String>['t'],
  'upsilon': <String>['u'],
  'phi': <String>['f'],
  'varphi': <String>['phi'],
  'chi': <String>['x'],
  'psi': <String>['y'],
  'omega': <String>['w', 'frequency'],
  'Gamma': <String>[],
  'Delta': <String>['change', 'difference'],
  'Theta': <String>[],
  'Lambda': <String>[],
  'Xi': <String>[],
  'Pi': <String>[],
  'Sigma': <String>[],
  'Upsilon': <String>[],
  'Phi': <String>[],
  'Psi': <String>[],
  'Omega': <String>['ohm'],
};

/// The shipped templates, grouped for the standard picker.
///
/// Matrix templates exist for every environment the keyboard can insert;
/// under `MathConstructPolicy.calculator` the catalog keeps `cases` (piecewise)
/// and hides the general grids, exactly like the policy does elsewhere.
final List<MathTemplate>
standardMathTemplates = List<MathTemplate>.unmodifiable(<MathTemplate>[
  // --- Functions ---------------------------------------------------------
  for (final (name, label, keywords) in const <(String, String, List<String>)>[
    ('sin', 'Sine', <String>['trigonometry']),
    ('cos', 'Cosine', <String>['trigonometry']),
    ('tan', 'Tangent', <String>['trigonometry']),
    ('csc', 'Cosecant', <String>['cosec', 'trigonometry']),
    ('sec', 'Secant', <String>['trigonometry']),
    ('cot', 'Cotangent', <String>['trigonometry']),
    ('arcsin', 'Inverse sine', <String>['asin', 'arcsine', 'trigonometry']),
    ('arccos', 'Inverse cosine', <String>['acos', 'arccosine', 'trigonometry']),
    (
      'arctan',
      'Inverse tangent',
      <String>['atan', 'arctangent', 'trigonometry'],
    ),
    ('sinh', 'Hyperbolic sine', <String>[]),
    ('cosh', 'Hyperbolic cosine', <String>[]),
    ('tanh', 'Hyperbolic tangent', <String>[]),
    ('coth', 'Hyperbolic cotangent', <String>[]),
    ('ln', 'Natural logarithm', <String>['log']),
    ('log', 'Logarithm', <String>[]),
    ('exp', 'Exponential', <String>[]),
  ])
    _symbol('\\$name', 'Functions', label, keywords: keywords),
  // --- Fractions ---------------------------------------------------------
  MathTemplate(
    id: 'fraction',
    group: 'Fractions',
    label: 'Fraction',
    keywords: const <String>['/', 'frac', 'over', 'division', 'ratio'],
    previewLatex: r'\frac{\blacksquare}{\square}',
    build: (nodes) => nodes.fraction(),
  ),
  MathTemplate(
    id: 'unit-fraction',
    group: 'Fractions',
    label: 'Unit fraction',
    keywords: const <String>['one over', 'unit', 'reciprocal', 'fraction'],
    // The preview is the document: a leading 1 numerator and the caret in
    // the empty denominator, so typing `2` builds exactly `\frac{1}{2}`.
    previewLatex: r'\frac{1}{\blacksquare}',
    slotIndex: 1,
    build: (nodes) => nodes.fraction(
      numerator: MathSlot(<MathNode>[
        nodes.symbol('1', kind: SymbolKind.number),
      ]),
    ),
  ),
  // --- Roots -------------------------------------------------------------
  MathTemplate(
    id: 'sqrt',
    group: 'Roots',
    label: 'Square root',
    keywords: const <String>['root', 'radical'],
    previewLatex: r'\sqrt{\blacksquare}',
    build: (nodes) => nodes.radical(MathSlot.empty),
  ),
  MathTemplate(
    id: 'nth-root',
    group: 'Roots',
    label: 'Nth root',
    keywords: const <String>['root', 'radical', 'index'],
    previewLatex: r'\sqrt[\blacksquare]{\square}',
    build: (nodes) => nodes.radical(MathSlot.empty, index: MathSlot.empty),
  ),
  // --- Scripts -----------------------------------------------------------
  MathTemplate(
    id: 'superscript',
    group: 'Scripts',
    label: 'Power',
    keywords: const <String>['^', 'exponent', 'superscript', 'script'],
    previewLatex: r'x^{\blacksquare}',
    build: (nodes) => nodes.script(superscript: MathSlot.empty),
  ),
  MathTemplate(
    id: 'subscript',
    group: 'Scripts',
    label: 'Subscript',
    keywords: const <String>['_', 'index', 'script'],
    previewLatex: r'x_{\blacksquare}',
    build: (nodes) => nodes.script(subscript: MathSlot.empty),
  ),
  MathTemplate(
    id: 'sub-superscript',
    group: 'Scripts',
    label: 'Subscript and power',
    keywords: const <String>['exponent', 'index', 'script', 'both'],
    previewLatex: r'x_{\square}^{\blacksquare}',
    build: (nodes) =>
        nodes.script(superscript: MathSlot.empty, subscript: MathSlot.empty),
  ),
  // --- Delimiters --------------------------------------------------------
  MathTemplate(
    id: 'parentheses',
    group: 'Delimiters',
    label: 'Parentheses',
    keywords: const <String>['(', ')', 'brackets', 'group', 'round'],
    previewLatex: r'\left(\blacksquare\right)',
    build: (nodes) => nodes.delimiter(),
  ),
  MathTemplate(
    id: 'absolute',
    group: 'Delimiters',
    label: 'Absolute value',
    keywords: const <String>['abs', 'bars', 'magnitude'],
    previewLatex: r'\left|\blacksquare\right|',
    build: (nodes) => nodes.delimiter(left: '|', right: '|'),
  ),
  MathTemplate(
    id: 'floor',
    group: 'Delimiters',
    label: 'Floor',
    keywords: const <String>['round down', 'brackets'],
    previewLatex: r'\left\lfloor\blacksquare\right\rfloor',
    build: (nodes) => nodes.delimiter(left: r'\lfloor', right: r'\rfloor'),
  ),
  MathTemplate(
    id: 'ceiling',
    group: 'Delimiters',
    label: 'Ceiling',
    keywords: const <String>['round up', 'brackets'],
    previewLatex: r'\left\lceil\blacksquare\right\rceil',
    build: (nodes) => nodes.delimiter(left: r'\lceil', right: r'\rceil'),
  ),
  // --- Calculus ----------------------------------------------------------
  MathTemplate(
    id: 'sum',
    group: 'Calculus',
    label: 'Sum',
    keywords: const <String>['sigma', 'series', 'big operator'],
    previewLatex: r'\sum_{\blacksquare}^{\square}',
    build: (nodes) =>
        nodes.bigOp(r'\sum', lower: MathSlot.empty, upper: MathSlot.empty),
  ),
  MathTemplate(
    id: 'integral',
    group: 'Calculus',
    label: 'Integral',
    keywords: const <String>['antiderivative', 'area', 'big operator'],
    previewLatex: r'\int_{\blacksquare}^{\square}',
    build: (nodes) =>
        nodes.bigOp(r'\int', lower: MathSlot.empty, upper: MathSlot.empty),
  ),
  MathTemplate(
    id: 'product',
    group: 'Calculus',
    label: 'Product',
    keywords: const <String>['pi', 'series', 'big operator'],
    previewLatex: r'\prod_{\blacksquare}^{\square}',
    build: (nodes) =>
        nodes.bigOp(r'\prod', lower: MathSlot.empty, upper: MathSlot.empty),
  ),
  MathTemplate(
    id: 'limit',
    group: 'Calculus',
    label: 'Limit',
    keywords: const <String>['lim', 'approaches', 'calculus'],
    previewLatex: r'\lim_{\blacksquare}',
    build: (nodes) => nodes.bigOp(r'\lim', lower: MathSlot.empty),
  ),
  for (final (latex, label, keywords) in const <(String, String, List<String>)>[
    (r'\iint', 'Double integral', <String>['area']),
    (r'\oint', 'Contour integral', <String>['loop', 'closed']),
  ])
    MathTemplate(
      id: latex.substring(1),
      group: 'Calculus',
      label: label,
      keywords: keywords,
      previewLatex: '${latex}_{\\blacksquare}',
      build: (nodes) => nodes.bigOp(latex, lower: MathSlot.empty),
    ),
  MathTemplate.sequence(
    id: 'derivative',
    group: 'Calculus',
    label: 'Derivative',
    keywords: const <String>['d/dx', 'differentiate', 'diff'],
    previewLatex: r'\frac{d}{dx}',
    buildNodes: (nodes) => <MathNode>[
      _derivative(nodes, 'd'),
      nodes.delimiter(),
    ],
  ),
  MathTemplate.sequence(
    id: 'partial-derivative',
    group: 'Calculus',
    label: 'Partial derivative',
    keywords: const <String>['differentiate', 'diff'],
    previewLatex: r'\frac{\partial}{\partial x}',
    buildNodes: (nodes) => <MathNode>[
      _derivative(nodes, r'\partial'),
      nodes.delimiter(),
    ],
  ),
  _symbol(r'\partial', 'Calculus', 'Partial', keywords: <String>['del']),
  _symbol(
    r'\nabla',
    'Calculus',
    'Nabla',
    keywords: <String>['gradient', 'del'],
  ),
  // --- Numbers -----------------------------------------------------------
  _symbol(
    '!',
    'Numbers',
    'Factorial',
    id: 'factorial',
    keywords: <String>['!'],
  ),
  _call('round', 'Round'),
  _call('floor', 'Floor function', id: 'floor-function'),
  _call('ceil', 'Ceiling function', id: 'ceiling-function'),
  _call('mod', 'Remainder', keywords: <String>['modulo'], isBinary: true),
  _call(
    'nCr',
    'Combinations',
    keywords: <String>['choose', 'binomial'],
    isBinary: true,
  ),
  _call('nPr', 'Permutations', isBinary: true),
  _call('mean', 'Mean', keywords: <String>['average']),
  _call('median', 'Median'),
  _call(
    'stdev',
    'Standard deviation',
    keywords: <String>['statistics', 'sigma'],
  ),
  // --- Matrices ----------------------------------------------------------
  MathTemplate(
    id: 'pmatrix',
    group: 'Matrices',
    label: '2×2 matrix',
    keywords: const <String>['matrix', 'grid', 'parentheses'],
    previewLatex:
        r'\begin{pmatrix}\square&\square\\\square&\square\end{pmatrix}',
    build: (nodes) => nodes.matrix('pmatrix'),
  ),
  MathTemplate(
    id: 'bmatrix',
    group: 'Matrices',
    label: 'Bracketed matrix',
    keywords: const <String>['matrix', 'grid', 'brackets'],
    previewLatex:
        r'\begin{bmatrix}\square&\square\\\square&\square\end{bmatrix}',
    build: (nodes) => nodes.matrix('bmatrix'),
  ),
  MathTemplate(
    id: 'cases',
    group: 'Matrices',
    label: 'Cases',
    keywords: const <String>['piecewise', 'cases', 'brace'],
    previewLatex: r'\begin{cases}\square&\square\\\square&\square\end{cases}',
    build: (nodes) => nodes.matrix('cases'),
  ),
  MathTemplate(
    id: 'aligned',
    group: 'Matrices',
    label: 'Aligned equations',
    keywords: const <String>['align', 'equations', 'system'],
    previewLatex:
        r'\begin{aligned}\square&=\square\\\square&=\square\end{aligned}',
    build: (nodes) => nodes.matrix('aligned'),
  ),
  // --- Text --------------------------------------------------------------
  MathTemplate(
    id: 'text',
    group: 'Text',
    label: 'Text',
    keywords: const <String>['words', 'text mode', 'label'],
    previewLatex: r'\text{■}',
    build: (nodes) => nodes.text(''),
  ),
  // --- Symbols -----------------------------------------------------------
  for (final MapEntry(key: name, value: keywords) in _greekLetters.entries)
    _symbol(
      '\\$name',
      'Greek',
      name.startsWith('var')
          ? 'Variant ${name.substring(3)}'
          : name[0].toUpperCase() == name[0]
          ? 'Capital ${name.toLowerCase()}'
          : name,
      keywords: keywords,
    ),
  for (final (latex, label, keywords) in const <(String, String, List<String>)>[
    (r'\le', 'Less than or equal', <String>['<=', 'at most']),
    (r'\ge', 'Greater than or equal', <String>['>=', 'at least']),
    (r'\ne', 'Not equal', <String>['!=', 'different']),
    (r'\approx', 'Approximately equal', <String>['about', 'almost']),
    (r'\equiv', 'Equivalent', <String>['identical', 'congruent']),
    (r'\sim', 'Similar', <String>['tilde']),
    (r'\cong', 'Congruent', <String>['geometry']),
    (r'\propto', 'Proportional to', <String>[]),
    (r'\ll', 'Much less than', <String>['<<']),
    (r'\gg', 'Much greater than', <String>['>>']),
    (r'\pm', 'Plus or minus', <String>['+-']),
    (r'\mp', 'Minus or plus', <String>['-+']),
    (r'\times', 'Multiply', <String>['×', 'cross product']),
    (r'\div', 'Divide', <String>['division']),
    (r'\cdot', 'Dot', <String>['multiply', 'dot product']),
    (r'\circ', 'Composition', <String>['ring', 'after']),
    (r'\oplus', 'Circled plus', <String>['direct sum', 'xor']),
    (r'\otimes', 'Circled times', <String>['tensor product']),
  ])
    _symbol(latex, 'Operators', label, keywords: keywords),
  for (final (latex, label, keywords) in const <(String, String, List<String>)>[
    (r'\in', 'Element of', <String>['member', 'belongs']),
    (r'\notin', 'Not an element of', <String>['member']),
    (r'\subset', 'Subset', <String>[]),
    (r'\subseteq', 'Subset or equal', <String>[]),
    (r'\supset', 'Superset', <String>[]),
    (r'\supseteq', 'Superset or equal', <String>[]),
    (r'\cup', 'Union', <String>['or']),
    (r'\cap', 'Intersection', <String>['and']),
    (r'\setminus', 'Set difference', <String>['minus', 'without']),
    (r'\emptyset', 'Empty set', <String>['nothing']),
    ('ℝ', 'Real numbers', <String>['R', 'reals']),
    ('ℕ', 'Natural numbers', <String>['N']),
    ('ℤ', 'Integers', <String>['Z', 'whole numbers']),
    ('ℚ', 'Rational numbers', <String>['Q', 'rationals']),
    ('ℂ', 'Complex numbers', <String>['C']),
    (r'\forall', 'For all', <String>['every']),
    (r'\exists', 'There exists', <String>['some']),
    (r'\neg', 'Not', <String>['negation']),
    (r'\land', 'And', <String>['conjunction', 'wedge']),
    (r'\lor', 'Or', <String>['disjunction', 'vee']),
    (r'\therefore', 'Therefore', <String>['so']),
    (r'\because', 'Because', <String>[]),
  ])
    _symbol(latex, 'Sets and logic', label, keywords: keywords),
  for (final (latex, label, keywords) in const <(String, String, List<String>)>[
    (r'\to', 'Right arrow', <String>['approaches', '->']),
    (r'\leftarrow', 'Left arrow', <String>['<-']),
    (r'\leftrightarrow', 'Two-way arrow', <String>['<->']),
    (r'\Rightarrow', 'Implies', <String>['arrow', '=>']),
    (r'\Leftrightarrow', 'If and only if', <String>['iff', 'arrow', '<=>']),
    (r'\mapsto', 'Maps to', <String>['arrow']),
    (r'\uparrow', 'Up arrow', <String>[]),
    (r'\downarrow', 'Down arrow', <String>[]),
  ])
    _symbol(latex, 'Arrows', label, keywords: keywords),
  for (final (latex, label, keywords) in const <(String, String, List<String>)>[
    (r'\infty', 'Infinity', <String>['endless']),
    (r'\degree', 'Degree', <String>['angle', 'temperature']),
    (r'\ldots', 'Dots', <String>['ellipsis', 'and so on']),
    (r'\cdots', 'Centred dots', <String>['ellipsis']),
    (r'\angle', 'Angle', <String>['geometry']),
    (r'\triangle', 'Triangle', <String>['geometry']),
    (r'\perp', 'Perpendicular', <String>['geometry', 'right angle']),
    (r'\parallel', 'Parallel', <String>['geometry']),
    (r'\mid', 'Divides', <String>['bar', 'such that']),
    (r'\hbar', 'Reduced Planck constant', <String>['h bar', 'physics']),
    (r'\ell', 'Script l', <String>['length']),
  ])
    _symbol(latex, 'Symbols', label, keywords: keywords),
]);

/// `d/dx`, or `∂/∂x` with [operator] `\partial`.
MathNode _derivative(MathNodeFactory nodes, String operator) => nodes.fraction(
  numerator: MathSlot(<MathNode>[nodes.symbol(operator)]),
  denominator: MathSlot(<MathNode>[nodes.symbol(operator), nodes.symbol('x')]),
);
