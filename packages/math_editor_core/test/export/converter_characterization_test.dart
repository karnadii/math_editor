import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import '../architecture/guard_support.dart' show findRoot;

// A characterization snapshot for the export converter. The converter
// source is split into part files without changing behaviour, so this test
// records the exact export tree (or the positioned error) for a broad input
// set and compares it verbatim afterwards.
//
// Regenerate the golden only for an intentional behaviour change:
//   P26_4_UPDATE=1 dart test test/export/converter_characterization_test.dart

void main() {
  final root = findRoot('math_editor_core');
  final golden = File(
    '${root.path}${Platform.pathSeparator}test'
    '${Platform.pathSeparator}export'
    '${Platform.pathSeparator}converter_characterization.golden.txt',
  );

  test('converter output matches the characterization snapshot', () {
    final actual = <String, Object?>{};
    for (final testCase in _cases()) {
      if (actual.containsKey(testCase.name)) {
        fail('Duplicate characterization case "${testCase.name}"');
      }
      actual[testCase.name] = _record(testCase);
    }
    if (Platform.environment['P26_4_UPDATE'] == '1') {
      final names = actual.keys.toList()..sort();
      golden.writeAsStringSync(
        '${names.map((name) => '$name\t${jsonEncode(actual[name])}').join('\n')}\n',
      );
      return;
    }
    final expected = <String, Object?>{};
    for (final line in golden.readAsLinesSync()) {
      if (line.isEmpty) continue;
      final tab = line.indexOf('\t');
      expected[line.substring(0, tab)] = jsonDecode(line.substring(tab + 1));
    }
    for (final entry in actual.entries) {
      check(
        jsonEncode(entry.value),
        because: entry.key,
      ).equals(jsonEncode(expected[entry.key]));
    }
    check(
      actual.keys.toList()..sort(),
      because: 'golden case names',
    ).deepEquals(expected.keys.toList()..sort());
  });
}

/// One conversion input: a document builder plus the host options.
final class _Case {
  _Case(
    this.name, {
    required this.document,
    this.options = const MathExportOptions(),
    this.registry,
  });

  final String name;
  final MathDocument Function() document;
  final MathExportOptions options;
  final MathSymbolRegistry? registry;
}

/// The exported tree or the positioned errors, with ids kept verbatim:
/// codec ids are deterministic (`auto_n1`, …), and hand-built cases use
/// fixed ids, so an id change is a behaviour change too.
Map<String, Object?> _record(_Case testCase) {
  // Hand-built cases get short ids from one counter; restart it per record so
  // an inserted case cannot renumber a later one.
  _nextId = 0;
  final MathDocument document;
  try {
    document = testCase.document();
  } on LatexDecodeException catch (error) {
    return <String, Object?>{'decodeError': error.message};
  }
  final result = MathExportConverter(
    options: testCase.options,
    registry: testCase.registry,
  ).convertDocument(document);
  return <String, Object?>{
    'node': result.node == null ? null : MathExportJson.toJson(result.node!),
    'errors': <Object?>[
      for (final error in result.errors)
        <String, Object?>{
          'code': error.code.name,
          'message': error.message,
          'node': error.nodeId,
          'owner': error.slotOwnerId,
          'slot': error.slotIndex,
        },
    ],
    if (result.ambiguities.isNotEmpty)
      'ambiguities': <Object?>[
        for (final ambiguity in result.ambiguities)
          <String, Object?>{
            'kind': ambiguity.kind.name,
            'node': ambiguity.nodeId,
            'alternatives': <Object?>[
              for (final alternative in ambiguity.alternatives)
                MathExportJson.toJson(alternative),
            ],
          },
      ],
  };
}

Iterable<_Case> _cases() sync* {
  for (final latex in _snippets) {
    for (final entryPoint in MathExportEntryPoint.values) {
      yield _Case(
        'latex ${jsonEncode(latex)} ${entryPoint.name}',
        document: () => LatexCodec.decode(latex),
        options: MathExportOptions(entryPoint: entryPoint),
      );
    }
  }
  for (final latex in _implicitSensitive) {
    yield _Case(
      'no-implicit ${jsonEncode(latex)}',
      document: () => LatexCodec.decode(latex),
      options: const MathExportOptions(implicitMultiplication: false),
    );
  }
  yield _Case(
    'host function bare argument',
    document: () => LatexCodec.decode('fx'),
    options: const MathExportOptions(
      knownFunctions: <String>{'f'},
      entryPoint: MathExportEntryPoint.expression,
    ),
  );
  yield _Case(
    'host function definition',
    document: () => LatexCodec.decode('f(x) = x + 1'),
    options: const MathExportOptions(userFunctionNames: <String>{'f'}),
  );
  yield _Case(
    'host function bad parameters',
    document: () => LatexCodec.decode('f(1) = x'),
    options: const MathExportOptions(userFunctionNames: <String>{'f'}),
  );
  yield* _astCases();
}

/// LaTeX documents that exercise every converter family.
const _snippets = <String>[
  // Values, adjacency and precedence.
  '1',
  '12',
  '1.5',
  '.5',
  '5.',
  '1.2.3',
  'x',
  '2x',
  '2x+1',
  '1+2',
  '1-2-3',
  '1/2/3',
  '1 2 3',
  '2 x 3',
  'x y',
  r'\pi r^2',
  'a.b',
  // Scripts and postfix.
  'x^2',
  'x_1',
  'x_1^2',
  'x^2_1',
  '-x^2',
  '+x',
  'x!',
  'x!^2',
  'x^2!',
  'x^',
  'x_',
  'x^{}',
  'x^{}_2',
  'x^{-1}',
  r'\sin^{-1}x',
  r'\sin(x)^{-1}',
  r'\sin^{-2}x',
  '!x',
  '*2',
  '^2',
  '_2',
  // Groups and delimiters.
  '(1)',
  '(1+2)',
  '(1,2)',
  '[1,2]',
  r'\left(1+2\right)',
  r'\left[1,2\right]',
  r'\left\{1\right\}',
  r'\left\{1,2\right\}',
  r'\left\lceil 1.2 \right\rceil',
  r'\left\lfloor 1.2 \right\rfloor',
  r'\left| -1 \right|',
  '|x|',
  r'\left\langle 1 \right\rangle',
  r'\left(1',
  '1)',
  '()',
  '(',
  ')',
  '|',
  ',',
  // Fractions, roots and derivatives.
  r'\frac{1}{2}',
  r'\frac{1}{x}',
  r'\frac{d}{dx}x^2',
  r'\frac{d}{dy}y',
  r'\frac{d}{d\sin}x',
  r'\frac{d}{dx}',
  r'\sqrt{2}',
  r'\sqrt[3]{2}',
  r'\sqrt x',
  // Functions and calls.
  'f(1)',
  'f(1,2)',
  'f()',
  'f',
  r'\sin x',
  r'\sin(x)',
  r'\sin + 1',
  r'\sin(1+)',
  r'\sin^2 x',
  r'\sin',
  r'\log x',
  r'\log_2 x',
  r'\log_2^3 x',
  r'\log^2 x',
  r'\log^{}x',
  r'\exp x',
  r'\ln x',
  r'\mod(5,2)',
  r'\mod(5)',
  r'\root(3,8)',
  r'\root(3)',
  r'\factorial(x)',
  r'\unknown(x)',
  r'\unknown',
  // Big operators and calculus.
  r'\sum_{n=1}^{10} n',
  r'\sum_{n=1}^{10} n^2',
  r'\sum_{n=1}^{10} \frac{n}{2}',
  r'\sum_{n=1}^{10} n/2',
  r'\sum_{n=1} n',
  r'\sum n',
  r'\sum_{x+y}^{2} n',
  r'\sum_{=1}^{2} n',
  r'\sum_{n=}^{2} n',
  r'\prod_{k=0}^{3} k',
  r'\int x dx',
  r'\int_0^1 x dx',
  r'\int_0^1 x^2 dx',
  r'\int x/y dx',
  r'\int_0^1 \frac{x}{2} dx',
  r'\int x',
  r'\lim_{x \to 0} x',
  r'\lim_{x \to 0^+} x',
  r'\lim_{x \to 0^-} x',
  r'\lim_{x \to} x',
  r'\lim_{\to 0} x',
  r'\lim_{x = 0} x',
  r'\lim_{x \to 0}',
  r'\lim x',
  r'\sum',
  // Relations, definitions and lists.
  'x = 1',
  'x = y = 1',
  '= 1',
  'x =',
  'x < 1',
  r'x \le 1',
  r'x \neq 1',
  r'x \to 1',
  r'x \in 1',
  'x = = 1',
  'f(x) = x^2',
  '1,2,3',
  ',1',
  '1,',
  '1,,2',
  // Piecewise, matrices and source-only nodes.
  r'\begin{cases} x & 1 \\ 2 \end{cases}',
  r'\begin{cases} x & \text{otherwise} \end{cases}',
  r'\begin{cases} x & \text{foo} \end{cases}',
  r'\begin{cases} x & y \\ \end{cases}',
  r'\begin{cases} x \end{cases}',
  r'\begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix}',
  r'\text{hello}',
  r'\text{}',
  r'\ce{H2O}',
  r'\alpha + \beta',
  r'\infty',
];

/// Documents whose meaning depends on implicit multiplication.
const _implicitSensitive = <String>[
  '2x',
  'x(x+1)',
  'x y',
  '(x+1)(x-1)',
  'f(x)',
  r'\sin x',
  '2 3',
  'x^{-1}',
  r'\frac{1}{2}x',
];

Iterable<_Case> _astCases() sync* {
  // A bare script operator at the top level becomes an operator item.
  yield _Case(
    'ast bare power operator',
    document: () =>
        _document(<MathNode>[_symbol('op-power', '^', SymbolKind.operator)]),
    options: const MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
    ),
  );
  // A leading comma reaches the expression parser as an item.
  yield _Case(
    'ast leading comma',
    document: () => _document(<MathNode>[
      _symbol('comma', ',', SymbolKind.punctuation),
      _variable('x'),
    ]),
    options: const MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
    ),
  );
  // A leading operator reaches the primary parser's fallback.
  yield _Case(
    'ast leading star',
    document: () => _document(<MathNode>[
      _symbol('star', '*', SymbolKind.operator),
      _number('2'),
    ]),
    options: const MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
    ),
  );
  // A leading postfix reaches the primary parser's fallback.
  yield _Case(
    'ast leading bang',
    document: () => _document(<MathNode>[
      _symbol('bang', '!', SymbolKind.punctuation),
      _variable('x'),
    ]),
    options: const MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
    ),
  );
  // A number run with a non-numeric member but no decimal point.
  yield _Case(
    'ast malformed number without dot',
    document: () => _document(<MathNode>[
      _number('1'),
      _symbol('x', 'x', SymbolKind.number),
    ]),
    options: const MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
    ),
  );
  // A number run with two decimal points reports the second one.
  yield _Case(
    'ast malformed number with two dots',
    document: () => _document(<MathNode>[
      _number('1'),
      _symbol('dot1', '.', SymbolKind.punctuation),
      _symbol('dot2', '.', SymbolKind.punctuation),
      _number('2'),
    ]),
    options: const MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
    ),
  );
  // A sum bound whose variable is an expression, not a plain variable.
  yield _Case(
    'ast sum bound is not a variable',
    document: () => _document(<MathNode>[
      BigOpNode(
        id: 'sum',
        operator: r'\sum',
        lower: MathSlot(<MathNode>[
          _variable('x'),
          _symbol('plus', '+', SymbolKind.operator),
          _variable('y'),
        ]),
      ),
      _variable('n'),
    ]),
  );
  // A sum bound with `=` whose left side is not a plain variable.
  yield _Case(
    'ast sum bound left side is not a variable',
    document: () => _document(<MathNode>[
      BigOpNode(
        id: 'sum',
        operator: r'\sum',
        lower: MathSlot(<MathNode>[
          _variable('x'),
          _symbol('plus', '+', SymbolKind.operator),
          _variable('y'),
          _relation('eq', '='),
          _number('0'),
        ]),
      ),
      _variable('n'),
    ]),
  );
  // A limit relation at the start of the lower bound has no left side.
  yield _Case(
    'ast limit relation at the edge',
    document: () => _document(<MathNode>[
      BigOpNode(
        id: 'lim',
        operator: r'\lim',
        lower: MathSlot(<MathNode>[_relation('eq', '='), _number('0')]),
      ),
      _variable('x'),
    ]),
  );
  // A term range with each explicit product/quotient operator after a value.
  for (final operator in <String>['/', r'\times', r'\cdot', r'\div']) {
    yield _Case(
      'ast sum body with ${jsonEncode(operator)}',
      document: () => _document(<MathNode>[
        BigOpNode(
          id: 'sum',
          operator: r'\sum',
          lower: MathSlot(<MathNode>[
            _variable('n'),
            _relation('eq', '='),
            _number('0'),
          ]),
        ),
        _variable('x'),
        _symbol('operator', operator, SymbolKind.operator),
        _variable('y'),
      ]),
    );
  }
  // Adjacency falls back to `\cdot` when `*` has no registry entry.
  yield _Case(
    'ast adjacency without star precedence',
    document: () => _document(<MathNode>[_variable('x'), _variable('y')]),
    registry: MathSymbolRegistry(<MathSymbolDefinition>[
      for (final definition in MathSymbolRegistry.standard.definitions)
        if (definition.canonicalLatex != '*') definition,
    ]),
  );
}

MathDocument _document(List<MathNode> nodes) =>
    MathDocument(root: MathSlot(nodes));

int _nextId = 0;

String _id(String name) => '$name-${_nextId++}';

SymbolNode _symbol(String name, String value, SymbolKind kind) =>
    SymbolNode(id: _id(name), value: value, kind: kind);

SymbolNode _number(String value) => _symbol(value, value, SymbolKind.number);

SymbolNode _variable(String value) =>
    _symbol(value, value, SymbolKind.variable);

SymbolNode _relation(String name, String latex) => SymbolNode(
  id: _id(name),
  value: MathRelation.fromLatex(latex).latex,
  kind: SymbolKind.relation,
);
