/// Canonical symbol identity shared by typed input, the codec and the
/// calculator layers.
///
/// The table is seeded by the escape/canonicalization table; typed input,
/// classification and the codec all resolve through this one registry instead
/// of keeping parallel identity tables.
library;

import 'package:meta/meta.dart';

import 'symbol_kind.dart';

/// The role a registry entry plays in an expression.
///
/// A class with constants rather than an enum: a later release can add a
/// value without breaking a host's `switch`, which therefore needs a `_` case.
@immutable
final class MathSymbolCategory {
  const MathSymbolCategory._(this.name);

  /// An arithmetic or structural operator such as `+`, `\times` or `^`.
  static const MathSymbolCategory operator = MathSymbolCategory._('operator');

  /// A relation such as `=`, `\le` or `\sim`.
  static const MathSymbolCategory relation = MathSymbolCategory._('relation');

  /// A numeral or decimal separator.
  static const MathSymbolCategory number = MathSymbolCategory._('number');

  /// A named constant such as `\pi` or `\infty`.
  static const MathSymbolCategory constant = MathSymbolCategory._('constant');

  /// A built-in function name such as `\sin`.
  static const MathSymbolCategory function = MathSymbolCategory._('function');

  /// An opening or closing delimiter.
  static const MathSymbolCategory delimiter = MathSymbolCategory._('delimiter');

  /// Punctuation such as `,` or `;`.
  static const MathSymbolCategory punctuation = MathSymbolCategory._(
    'punctuation',
  );

  /// A plain variable or host-defined identity.
  static const MathSymbolCategory variable = MathSymbolCategory._('variable');

  /// The stable identifier of this value, safe to store or log.
  final String name;

  @override
  String toString() => 'MathSymbolCategory.$name';
}

/// Operator associativity for the expression framing.
enum MathAssociativity {
  /// `a + b + c` groups from the left.
  left,

  /// `a ^ b ^ c` groups from the right.
  right,
}

/// One canonical symbol identity and its aliases.
@immutable
final class MathSymbolDefinition {
  /// Creates a registry entry.
  ///
  /// [aliases] and [typedNames] are copied into unmodifiable lists so a host
  /// cannot mutate the table after construction.
  MathSymbolDefinition({
    required this.canonicalLatex,
    required this.kind,
    required this.category,
    required this.spokenKey,
    List<String> aliases = const <String>[],
    List<String> typedNames = const <String>[],
    this.precedence,
    this.associativity,
  }) : aliases = List<String>.unmodifiable(aliases),
       typedNames = List<String>.unmodifiable(typedNames);

  /// The canonical LaTeX spelling emitted by the codec.
  final String canonicalLatex;

  /// The [SymbolKind] used by the AST.
  final SymbolKind kind;

  /// The calculator role of this identity.
  final MathSymbolCategory category;

  /// A stable semantic key for spoken forms and host mappings.
  final String spokenKey;

  /// Alternative spellings that resolve to [canonicalLatex].
  final List<String> aliases;

  /// Typed names that convert to [canonicalLatex] at a name boundary.
  final List<String> typedNames;

  /// Binding strength for operators; relations use 0 and other entries null.
  final int? precedence;

  /// Grouping direction for operators.
  final MathAssociativity? associativity;
}

/// Printable characters that need a canonical LaTeX spelling before they can
/// become a `SymbolNode`.
///
/// The keys are single characters as typed or pasted; the values are the
/// public LaTeX commands that the codec decodes back to a symbol. Structural
/// characters (`(`, `[`, `{`, `)`, `]`, `}`, `|`) are normally handled by
/// `SmartInput` before reaching this table; the brace entries are the safety
/// net for a direct `insertSymbol` call or a host-provided key.
const Map<String, String> kCanonicalSymbolLatex = <String, String>{
  '{': r'\{',
  '}': r'\}',
  '#': r'\#',
  r'$': r'\$',
  '%': r'\%',
  '&': r'\&',
  '~': r'\sim',
  '±': r'\pm',
  '≤': r'\le',
  '≥': r'\ge',
  '≠': r'\ne',
  '≈': r'\approx',
  '·': r'\cdot',
  '°': r'\degree',
  '→': r'\to',
  'π': r'\pi',
  '∞': r'\infty',
  '×': r'\times',
  '÷': r'\div',
  '−': '-',
};

/// LaTeX spellings that share one canonical identity.
const Map<String, String> _kLatexAliases = <String, String>{
  r'\leq': r'\le',
  r'\geq': r'\ge',
  r'\neq': r'\ne',
};

/// Typed Greek names. `pi` is also a constant and is added there.
const Map<String, String> _kGreekTypedNames = <String, String>{
  'alpha': r'\alpha',
  'beta': r'\beta',
  'gamma': r'\gamma',
  'delta': r'\delta',
  'epsilon': r'\epsilon',
  'varepsilon': r'\varepsilon',
  'zeta': r'\zeta',
  'eta': r'\eta',
  'theta': r'\theta',
  'vartheta': r'\vartheta',
  'iota': r'\iota',
  'kappa': r'\kappa',
  'varkappa': r'\varkappa',
  'lambda': r'\lambda',
  'mu': r'\mu',
  'nu': r'\nu',
  'xi': r'\xi',
  'omicron': r'\omicron',
  'rho': r'\rho',
  'varrho': r'\varrho',
  'sigma': r'\sigma',
  'varsigma': r'\varsigma',
  'tau': r'\tau',
  'upsilon': r'\upsilon',
  'phi': r'\phi',
  'varphi': r'\varphi',
  'chi': r'\chi',
  'psi': r'\psi',
  'omega': r'\omega',
  'varpi': r'\varpi',
  // Uppercase Greek letters that KaTeX spells with a command. Uppercase
  // letters that look like Latin capitals (`A`, `B`, …) have no distinct
  // math identity and stay as typed letters.
  'Gamma': r'\Gamma',
  'Delta': r'\Delta',
  'Theta': r'\Theta',
  'Lambda': r'\Lambda',
  'Xi': r'\Xi',
  'Pi': r'\Pi',
  'Sigma': r'\Sigma',
  'Upsilon': r'\Upsilon',
  'Phi': r'\Phi',
  'Psi': r'\Psi',
  'Omega': r'\Omega',
};

/// Function names that KaTeX parses as built-in operators and that the codec
/// may publish with the short `\name` spelling.
///
/// Any other `FunctionNode` name is host-defined and must be encoded as
/// `\operatorname{name}`. Keep this list in sync with
/// `codec_command_table.dart`, which builds the structured command catalogue
/// from it.
const List<String> kBuiltInFunctionNames = <String>[
  'sin',
  'cos',
  'tan',
  'cot',
  'sec',
  'csc',
  'arcsin',
  'arccos',
  'arctan',
  'sinh',
  'cosh',
  'tanh',
  'coth',
  'log',
  'ln',
  'exp',
  'dim',
  'ker',
  'arg',
  'deg',
  'hom',
];

/// The canonical identity table for the built-in calculator symbols.
///
/// The constructor is public so hosts can replace the table; use [extend] to
/// add host-defined names to the shipped defaults.
final class MathSymbolRegistry {
  /// Creates a registry from [definitions].
  ///
  /// Throws [ArgumentError] when two definitions share a canonical identity,
  /// when two entries declare the same typed name for different identities,
  /// or when two entries declare the same alias for different identities.
  /// An alias always resolves to its own definition's canonical identity, so
  /// it cannot point at a missing entry.
  MathSymbolRegistry(Iterable<MathSymbolDefinition> definitions)
    : definitions = List<MathSymbolDefinition>.unmodifiable(definitions) {
    for (final definition in this.definitions) {
      if (_byCanonical.containsKey(definition.canonicalLatex)) {
        throw ArgumentError.value(
          definition.canonicalLatex,
          'definitions',
          'duplicate canonical identity',
        );
      }
      _byCanonical[definition.canonicalLatex] = definition;
      for (final typedName in definition.typedNames) {
        final previous = _typedNames[typedName];
        if (previous != null && previous != definition.canonicalLatex) {
          throw ArgumentError.value(
            typedName,
            'definitions',
            'duplicate typed name',
          );
        }
        _typedNames[typedName] = definition.canonicalLatex;
      }
    }
    for (final definition in this.definitions) {
      final target = definition.canonicalLatex;
      for (final alias in definition.aliases) {
        final previous = _aliases[alias];
        if (previous != null && previous != target) {
          throw ArgumentError.value(alias, 'definitions', 'duplicate alias');
        }
        _aliases[alias] = target;
      }
    }
  }

  /// The shipped calculator identities.
  static final MathSymbolRegistry standard = MathSymbolRegistry(
    _standardDefinitions(),
  );

  /// Every canonical entry, in definition order.
  final List<MathSymbolDefinition> definitions;

  final Map<String, MathSymbolDefinition> _byCanonical =
      <String, MathSymbolDefinition>{};
  final Map<String, String> _aliases = <String, String>{};
  final Map<String, String> _typedNames = <String, String>{};

  /// Resolves [value] to its canonical LaTeX identity.
  ///
  /// Unknown values pass through unchanged, so a host-defined command is not
  /// destroyed by a lookup.
  String canonicalize(String value) {
    final target = _aliases[value];
    if (target == null) return value;
    final next = _aliases[target];
    return next ?? target;
  }

  /// Returns the entry for [value] after alias resolution, or null.
  MathSymbolDefinition? lookup(String value) =>
      _byCanonical[canonicalize(value)];

  /// Classifies [value] through the registry.
  ///
  /// Digit runs are numeric literals and do not need a table entry. Unknown
  /// values are variables, which is what KaTeX reports for letters and Greek
  /// commands.
  SymbolKind classify(String value) {
    if (isNumericSymbolText(value)) return SymbolKind.number;
    return lookup(value)?.kind ?? SymbolKind.variable;
  }

  /// The canonical LaTeX for a typed [name], or null when it is unknown.
  ///
  /// A plain canonical identity is also its typed name, so host-defined
  /// variables such as `x` resolve without an extra declaration.
  String? typedName(String name) {
    final typed = _typedNames[name];
    if (typed != null) return typed;
    if (_byCanonical.containsKey(name) && !name.startsWith(r'\')) {
      return name;
    }
    return null;
  }

  /// Names of the built-in function identities.
  Set<String> get builtInFunctionNames => Set<String>.unmodifiable(<String>{
    for (final definition in definitions)
      if (definition.category == MathSymbolCategory.function)
        definition.canonicalLatex.startsWith(r'\')
            ? definition.canonicalLatex.substring(1)
            : definition.canonicalLatex,
  });

  /// Returns a registry with [additional] identities appended.
  MathSymbolRegistry extend(Iterable<MathSymbolDefinition> additional) =>
      MathSymbolRegistry(<MathSymbolDefinition>[...definitions, ...additional]);
}

/// Whether [text] is a plain non-negative integer literal.
///
/// `double.tryParse` accepts `NaN`, `Infinity`, exponents and negative signs,
/// which must not be classified as numbers when typed. Decode and typing share
/// this classifier.
bool isNumericSymbolText(String text) => RegExp(r'^[0-9]+$').hasMatch(text);

/// Returns the canonical LaTeX source for [value], or [value] unchanged.
///
/// Canonical identities and their aliases are rewritten. An unknown
/// multi-character host string passes through untouched.
String canonicalSymbolSource(String value) =>
    MathSymbolRegistry.standard.canonicalize(value);

final RegExp _unsafeFunctionNameRune = RegExp(
  r'[\p{C}\p{M}\p{Z}]',
  unicode: true,
);

/// Returns whether [name] can be spelled inside `\operatorname{...}` and
/// decoded back without changing.
bool isValidFunctionName(String name) {
  if (name.isEmpty || name.startsWith(' ') || name.endsWith(' ')) {
    return false;
  }
  var previousWasSpace = false;
  for (final rune in name.runes) {
    if (rune < 0x20 || rune == 0x7f || (rune >= 0x80 && rune <= 0x9f)) {
      return false;
    }
    if (rune == 0x20) {
      if (previousWasSpace) return false;
      previousWasSpace = true;
      continue;
    }
    previousWasSpace = false;
    if (_unsafeFunctionNameRune.hasMatch(String.fromCharCode(rune))) {
      return false;
    }
    switch (rune) {
      case 0x5C:
      case 0x7B:
      case 0x7D:
      case 0x23:
      case 0x24:
      case 0x25:
      case 0x26:
      case 0x5E:
      case 0x5F:
      case 0x7E:
        return false;
    }
  }
  return true;
}

int? _precedenceFor(String canonical) {
  switch (canonical) {
    case '+':
    case '-':
    case r'\pm':
    case r'\mp':
      return 1;
    case '*':
    case '/':
    case r'\times':
    case r'\cdot':
    case r'\div':
      return 2;
    case '^':
      return 3;
  }
  final isRelation =
      _kRelationSymbols.contains(canonical) ||
      _kRelationSymbols.any((symbol) => _kLatexAliases[symbol] == canonical);
  return isRelation ? 0 : null;
}

MathAssociativity? _associativityFor(String canonical) {
  if (canonical == '^') return MathAssociativity.right;
  if (canonical == '/' || _kOperatorSymbols.contains(canonical)) {
    return MathAssociativity.left;
  }
  return null;
}

String _spokenKeyFor(String canonical) {
  const named = <String, String>{
    '+': 'plus',
    '-': 'minus',
    r'\pm': 'plus_or_minus',
    r'\mp': 'minus_or_plus',
    '*': 'times',
    r'\times': 'times',
    r'\cdot': 'times',
    r'\div': 'divided_by',
    '^': 'power',
    '=': 'equals',
    r'\le': 'less_than_or_equal',
    r'\ge': 'greater_than_or_equal',
    r'\ne': 'not_equal',
    r'\neq': 'not_equal',
    r'\approx': 'approximately_equal',
    r'\sim': 'similar_to',
    r'\to': 'approaches',
    r'\infty': 'infinity',
    r'\pi': 'pi',
    r'\degree': 'degree',
    r'\sin': 'sine',
    r'\cos': 'cosine',
    r'\tan': 'tangent',
    r'\log': 'logarithm',
    r'\ln': 'natural_logarithm',
    r'\exp': 'exponential',
  };
  final name = named[canonical];
  if (name != null) return name;
  final stripped = canonical.startsWith(r'\')
      ? canonical.substring(1)
      : canonical;
  return stripped.isEmpty ? 'symbol' : stripped;
}

List<MathSymbolDefinition> _standardDefinitions() {
  final aliases = <String, List<String>>{};
  final definitions = <MathSymbolDefinition>[];
  final seen = <String>{};

  void add(MathSymbolDefinition definition) {
    if (!seen.add(definition.canonicalLatex)) return;
    definitions.add(
      MathSymbolDefinition(
        canonicalLatex: definition.canonicalLatex,
        kind: definition.kind,
        category: definition.category,
        spokenKey: definition.spokenKey,
        aliases: <String>[
          ...definition.aliases,
          ...?aliases[definition.canonicalLatex],
        ],
        typedNames: definition.typedNames,
        precedence: definition.precedence,
        associativity: definition.associativity,
      ),
    );
  }

  void addSymbol(
    String canonical,
    SymbolKind kind,
    MathSymbolCategory category, {
    List<String> typedNames = const <String>[],
  }) {
    add(
      MathSymbolDefinition(
        canonicalLatex: canonical,
        kind: kind,
        category: category,
        spokenKey: _spokenKeyFor(canonical),
        typedNames: typedNames,
        precedence: _precedenceFor(canonical),
        associativity: _associativityFor(canonical),
      ),
    );
  }

  for (final value in _kOperatorSymbols) {
    final canonical = _kLatexAliases[value] ?? value;
    if (canonical != value) {
      aliases.putIfAbsent(canonical, () => <String>[]).add(value);
    }
    addSymbol(canonical, SymbolKind.operator, MathSymbolCategory.operator);
  }
  for (final value in _kRelationSymbols) {
    final canonical = _kLatexAliases[value] ?? value;
    if (canonical != value) {
      aliases.putIfAbsent(canonical, () => <String>[]).add(value);
    }
    addSymbol(canonical, SymbolKind.relation, MathSymbolCategory.relation);
  }
  for (final value in _kOpenSymbols) {
    addSymbol(value, SymbolKind.open, MathSymbolCategory.delimiter);
  }
  for (final value in _kCloseSymbols) {
    addSymbol(value, SymbolKind.close, MathSymbolCategory.delimiter);
  }
  for (final value in _kPunctuationSymbols) {
    addSymbol(value, SymbolKind.punctuation, MathSymbolCategory.punctuation);
  }
  addSymbol('^', SymbolKind.operator, MathSymbolCategory.operator);
  addSymbol('/', SymbolKind.operator, MathSymbolCategory.operator);
  add(
    MathSymbolDefinition(
      canonicalLatex: '.',
      kind: SymbolKind.number,
      category: MathSymbolCategory.number,
      spokenKey: 'decimal_point',
    ),
  );

  add(
    MathSymbolDefinition(
      canonicalLatex: r'\pi',
      kind: SymbolKind.variable,
      category: MathSymbolCategory.constant,
      spokenKey: 'pi',
      aliases: <String>['π'],
      typedNames: <String>['pi'],
    ),
  );
  add(
    MathSymbolDefinition(
      canonicalLatex: r'\infty',
      kind: SymbolKind.variable,
      category: MathSymbolCategory.constant,
      spokenKey: 'infinity',
      aliases: <String>['∞'],
      typedNames: <String>['infinity'],
    ),
  );
  add(
    MathSymbolDefinition(
      canonicalLatex: r'\degree',
      kind: SymbolKind.variable,
      category: MathSymbolCategory.constant,
      spokenKey: 'degree',
      aliases: <String>['°'],
      typedNames: <String>['degree'],
    ),
  );

  for (final entry in _kGreekTypedNames.entries) {
    addSymbol(
      entry.value,
      SymbolKind.variable,
      MathSymbolCategory.variable,
      typedNames: <String>[entry.key],
    );
  }
  for (final name in kBuiltInFunctionNames) {
    add(
      MathSymbolDefinition(
        canonicalLatex: '\\$name',
        kind: SymbolKind.variable,
        category: MathSymbolCategory.function,
        spokenKey: _spokenKeyFor('\\$name'),
        typedNames: <String>[name],
      ),
    );
  }
  // Calculator names typed into the field convert at a name boundary just
  // like `sin`/`log`/`exp`. Their canonical identity is the bare `\name`
  // spelling so the typed-name match yields the function name; the codec still
  // encodes them as `\operatorname{name}` because they are not KaTeX built-ins.
  // `mean`, `median`, `stdev`, `nCr` and `nPr` intentionally stay host-declared
  // calls, so they are not listed here.
  for (final name in const <String>['floor', 'ceil', 'round', 'mod']) {
    add(
      MathSymbolDefinition(
        canonicalLatex: '\\$name',
        kind: SymbolKind.variable,
        category: MathSymbolCategory.function,
        spokenKey: _spokenKeyFor('\\$name'),
        typedNames: <String>[name],
      ),
    );
  }

  for (final entry in kCanonicalSymbolLatex.entries) {
    final canonical = _kLatexAliases[entry.value] ?? entry.value;
    if (!seen.contains(canonical)) {
      // Only `#`, `$`, `%` and `&` are left here. They are drawn like letters
      // but name nothing.
      addSymbol(canonical, SymbolKind.variable, MathSymbolCategory.punctuation);
    }
    aliases.putIfAbsent(canonical, () => <String>[]).add(entry.key);
  }
  for (final entry in _kLatexAliases.entries) {
    aliases.putIfAbsent(entry.value, () => <String>[]).add(entry.key);
  }

  // Rebuild once more so the alias lists collected above are attached.
  return <MathSymbolDefinition>[
    for (final definition in definitions)
      MathSymbolDefinition(
        canonicalLatex: definition.canonicalLatex,
        kind: definition.kind,
        category: definition.category,
        spokenKey: definition.spokenKey,
        aliases: <String>[
          ...definition.aliases,
          ...?aliases[definition.canonicalLatex],
        ],
        typedNames: definition.typedNames,
        precedence: definition.precedence,
        associativity: definition.associativity,
      ),
  ];
}

/// Operator symbols, with the kinds KaTeX assigns them.
const _kOperatorSymbols = <String>{
  '*',
  '+',
  '-',
  '\\Cap',
  '\\Cup',
  '\\ast',
  '\\barwedge',
  '\\bigtriangledown',
  '\\bigtriangleup',
  '\\boxdot',
  '\\boxminus',
  '\\boxplus',
  '\\boxtimes',
  '\\bullet',
  '\\cap',
  '\\cdot',
  '\\circ',
  '\\circledast',
  '\\circledcirc',
  '\\circleddash',
  '\\cup',
  '\\curlyvee',
  '\\curlywedge',
  '\\div',
  '\\divideontimes',
  '\\dotplus',
  '\\doublebarwedge',
  '\\doublecap',
  '\\doublecup',
  '\\gtrdot',
  '\\intercal',
  '\\land',
  '\\leftthreetimes',
  '\\lessdot',
  '\\lhd',
  '\\lor',
  '\\ltimes',
  '\\mp',
  '\\odot',
  '\\oplus',
  '\\otimes',
  '\\pm',
  '\\rhd',
  '\\rightthreetimes',
  '\\rtimes',
  '\\setminus',
  '\\smallsetminus',
  '\\sqcap',
  '\\sqcup',
  '\\star',
  '\\times',
  '\\unlhd',
  '\\unrhd',
  '\\uplus',
  '\\vee',
  '\\veebar',
  '\\wedge',
  '\\wr',
};

/// Relation symbols, with the kinds KaTeX assigns them.
const _kRelationSymbols = <String>{
  ':',
  '<',
  '=',
  '>',
  '\\Join',
  '\\Leftarrow',
  '\\Leftrightarrow',
  '\\Lsh',
  '\\Rightarrow',
  '\\Rsh',
  '\\Vdash',
  '\\approx',
  '\\asymp',
  '\\backepsilon',
  '\\because',
  '\\between',
  '\\blacktriangleleft',
  '\\blacktriangleright',
  '\\bowtie',
  '\\circlearrowleft',
  '\\circlearrowright',
  '\\cong',
  '\\curvearrowleft',
  '\\curvearrowright',
  '\\dashv',
  '\\doteq',
  '\\downarrow',
  '\\downdownarrows',
  '\\equiv',
  '\\ge',
  '\\geq',
  '\\gg',
  '\\ggg',
  '\\gnapprox',
  '\\gneqq',
  '\\gnsim',
  '\\gtreqless',
  '\\gtrless',
  '\\hookleftarrow',
  '\\hookrightarrow',
  '\\in',
  '\\le',
  '\\leadsto',
  '\\leftarrow',
  '\\leftrightarrow',
  '\\leftrightharpoons',
  '\\leftrightsquigarrow',
  '\\leq',
  '\\lesseqgtr',
  '\\lessgtr',
  '\\ll',
  '\\lll',
  '\\lnapprox',
  '\\lneqq',
  '\\lnsim',
  '\\longleftarrow',
  '\\longleftrightarrow',
  '\\longmapsto',
  '\\longrightarrow',
  '\\looparrowleft',
  '\\looparrowright',
  '\\mapsto',
  '\\mid',
  '\\models',
  '\\multimap',
  '\\nLeftarrow',
  '\\nLeftrightarrow',
  '\\nRightarrow',
  '\\nVDash',
  '\\nVdash',
  '\\ncong',
  '\\nearrow',
  '\\ngeq',
  // KaTeX parses these two as HtmlMathmlNodes, so the family generator skips
  // them; the decoder maps them to relations explicitly.
  '\\neq',
  '\\notin',
  '\\ni',
  '\\nleftarrow',
  '\\nleftrightarrow',
  '\\nleq',
  '\\nmid',
  '\\nparallel',
  '\\nprec',
  '\\npreceq',
  '\\nrightarrow',
  '\\nsim',
  '\\nsubseteq',
  '\\nsucc',
  '\\nsucceq',
  '\\nsupseteq',
  '\\nvDash',
  '\\nvdash',
  '\\nwarrow',
  '\\parallel',
  '\\perp',
  '\\pitchfork',
  '\\prec',
  '\\precapprox',
  '\\preceq',
  '\\precsim',
  '\\propto',
  '\\rightarrow',
  '\\rightharpoonup',
  '\\rightsquigarrow',
  '\\searrow',
  '\\sim',
  '\\simeq',
  '\\sqsubseteq',
  '\\sqsupseteq',
  '\\subset',
  '\\subseteq',
  '\\subseteqq',
  '\\subsetneq',
  '\\succ',
  '\\succapprox',
  '\\succeq',
  '\\succsim',
  '\\supset',
  '\\supseteq',
  '\\supseteqq',
  '\\supsetneq',
  '\\swarrow',
  '\\therefore',
  '\\to',
  '\\trianglelefteq',
  '\\trianglerighteq',
  '\\uparrow',
  '\\updownarrow',
  '\\upuparrows',
  '\\vDash',
  '\\vartriangle',
  '\\vartriangleleft',
  '\\vartriangleright',
  '\\vdash',
};

/// Opening delimiters.
const _kOpenSymbols = <String>{
  '(',
  '[',
  '\\langle',
  '\\lceil',
  '\\lfloor',
  '\\{',
};

/// Closing delimiters and postfix symbols.
const _kCloseSymbols = <String>{
  '!',
  ')',
  '\\rangle',
  '\\rceil',
  '\\rfloor',
  '\\}',
  ']',
};

/// Punctuation symbols.
const _kPunctuationSymbols = <String>{
  ',',
  ';',
  '\\@cdots',
  '\\ddots',
  '\\ldots',
};
