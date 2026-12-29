import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart'
    show OrdGroupParseNode, SupSubParseNode, parseToNodes, renderToBox;
import 'package:math_editor_core/src/katex_bridge/chemistry.dart';
import 'package:test/test.dart';

const _supported = <(String, String)>[
  ('H', r'\mathrm{H}'),
  ('He', r'\mathrm{He}'),
  ('Na', r'\mathrm{Na}'),
  ('H2O', r'\mathrm{H}_{2}\mathrm{O}'),
  ('C6H12O6', r'\mathrm{C}_{6}\mathrm{H}_{12}\mathrm{O}_{6}'),
  ('Ca(OH)2', r'\mathrm{Ca}\left(\mathrm{O}\mathrm{H}\right)_{2}'),
  (
    '(H2O)(O2)',
    r'\left(\mathrm{H}_{2}\mathrm{O}\right)\left(\mathrm{O}_{2}\right)',
  ),
  ('Al2(SO4)3', r'\mathrm{Al}_{2}\left(\mathrm{S}\mathrm{O}_{4}\right)_{3}'),
  (
    'K4(ON(SO3)2)2',
    r'\mathrm{K}_{4}\left(\mathrm{O}\mathrm{N}'
        r'\left(\mathrm{S}\mathrm{O}_{3}\right)_{2}\right)_{2}',
  ),
  (
    'CH3CH2OH',
    r'\mathrm{C}\mathrm{H}_{3}\mathrm{C}\mathrm{H}_{2}\mathrm{O}\mathrm{H}',
  ),
  (
    '((CH3)2CH)2O',
    r'\left(\left(\mathrm{C}\mathrm{H}_{3}\right)_{2}'
        r'\mathrm{C}\mathrm{H}\right)_{2}\mathrm{O}',
  ),
  ('2H2O', r'2\mathrm{H}_{2}\mathrm{O}'),
  ('12NaCl', r'12\mathrm{Na}\mathrm{Cl}'),
  (
    '2H2 + O2 -> 2H2O',
    r'2\mathrm{H}_{2}+\mathrm{O}_{2}\rightarrow'
        r'2\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    'H^+ + OH^- -> H2O',
    r'\mathrm{H}^{+}+\mathrm{O}\mathrm{H}^{-}\rightarrow'
        r'\mathrm{H}_{2}\mathrm{O}',
  ),
  ('Na^+', r'\mathrm{Na}^{+}'),
  ('Cl^-', r'\mathrm{Cl}^{-}'),
  ('Ca^{2+}', r'\mathrm{Ca}^{2+}'),
  ('Fe^{3+}', r'\mathrm{Fe}^{3+}'),
  ('SO4^{2-}', r'\mathrm{S}\mathrm{O}_{4}^{2-}'),
  ('NH4^+', r'\mathrm{N}\mathrm{H}_{4}^{+}'),
  ('H^{+}', r'\mathrm{H}^{+}'),
  ('H^{-}', r'\mathrm{H}^{-}'),
  ('H+', r'\mathrm{H}^{+}'),
  ('OH-', r'\mathrm{O}\mathrm{H}^{-}'),
  ('Na+(aq)', r'\mathrm{Na}^{+}\left(\mathrm{aq}\right)'),
  ('SO4^2-', r'\mathrm{S}\mathrm{O}_{4}^{2-}'),
  ('Fe^3+', r'\mathrm{Fe}^{3+}'),
  (
    'H+ + OH- -> H2O',
    r'\mathrm{H}^{+}+\mathrm{O}\mathrm{H}^{-}\rightarrow'
        r'\mathrm{H}_{2}\mathrm{O}',
  ),
  ('H^{+2}', r'\mathrm{H}^{2+}'),
  ('H^{-2}', r'\mathrm{H}^{2-}'),
  ('H^{12+}', r'\mathrm{H}^{12+}'),
  ('H2O(l)', r'\mathrm{H}_{2}\mathrm{O}\left(\mathrm{l}\right)'),
  ('CO2(g)', r'\mathrm{C}\mathrm{O}_{2}\left(\mathrm{g}\right)'),
  ('NaCl(s)', r'\mathrm{Na}\mathrm{Cl}\left(\mathrm{s}\right)'),
  ('OH^-(aq)', r'\mathrm{O}\mathrm{H}^{-}\left(\mathrm{aq}\right)'),
  ('Fe^{3+}(aq)', r'\mathrm{Fe}^{3+}\left(\mathrm{aq}\right)'),
  ('Fe(aq)^{3+}', r'\mathrm{Fe}\left(\mathrm{aq}\right)^{3+}'),
  ('H-O-H', r'\mathrm{H}-\mathrm{O}-\mathrm{H}'),
  ('O=C=O', r'\mathrm{O}=\mathrm{C}=\mathrm{O}'),
  ('C#N', r'\mathrm{C}\#\mathrm{N}'),
  ('H:O', r'\mathrm{H}:\mathrm{O}'),
  (
    'CuSO4.5H2O',
    r'\mathrm{Cu}\mathrm{S}\mathrm{O}_{4}\cdot5\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    'CuSO4·5H2O',
    r'\mathrm{Cu}\mathrm{S}\mathrm{O}_{4}\cdot5\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    'CuSO4*5H2O',
    r'\mathrm{Cu}\mathrm{S}\mathrm{O}_{4}\cdot5\mathrm{H}_{2}\mathrm{O}',
  ),
  ('H2O.H2O', r'\mathrm{H}_{2}\mathrm{O}\cdot\mathrm{H}_{2}\mathrm{O}'),
  ('H-(OH)2', r'\mathrm{H}-\left(\mathrm{O}\mathrm{H}\right)_{2}'),
  (
    'CH3-(CH2)2-CH3',
    r'\mathrm{C}\mathrm{H}_{3}-\left(\mathrm{C}\mathrm{H}_{2}\right)_{2}'
        r'-\mathrm{C}\mathrm{H}_{3}',
  ),
  ('C-(CH3)3', r'\mathrm{C}-\left(\mathrm{C}\mathrm{H}_{3}\right)_{3}'),
  (
    'Ca-(OH)2(aq)',
    r'\mathrm{Ca}-\left(\mathrm{O}\mathrm{H}\right)_{2}'
        r'\left(\mathrm{aq}\right)',
  ),
  (
    'H2O -> H2O',
    r'\mathrm{H}_{2}\mathrm{O}\rightarrow\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    'H2O <-> H2O',
    r'\mathrm{H}_{2}\mathrm{O}\leftrightarrow\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    'H2O <=> H2O',
    r'\mathrm{H}_{2}\mathrm{O}\rightleftharpoons\mathrm{H}_{2}\mathrm{O}',
  ),
  ('H2O → H2O', r'\mathrm{H}_{2}\mathrm{O}\rightarrow\mathrm{H}_{2}\mathrm{O}'),
  (
    'H2O ↔ H2O',
    r'\mathrm{H}_{2}\mathrm{O}\leftrightarrow\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    'H2O ⇌ H2O',
    r'\mathrm{H}_{2}\mathrm{O}\rightleftharpoons\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    r'H2O \rightarrow H2O',
    r'\mathrm{H}_{2}\mathrm{O}\rightarrow\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    r'H2O \leftrightarrow H2O',
    r'\mathrm{H}_{2}\mathrm{O}\leftrightarrow\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    r'H2O \rightleftharpoons H2O',
    r'\mathrm{H}_{2}\mathrm{O}\rightleftharpoons\mathrm{H}_{2}\mathrm{O}',
  ),
  (
    ' \t2 H 2 \n + O2 -> \n H2O ',
    r'2\mathrm{H}_{2}+\mathrm{O}_{2}\rightarrow'
        r'\mathrm{H}_{2}\mathrm{O}',
  ),
  ('Fe ^ { 2 + } ( aq )', r'\mathrm{Fe}^{2+}\left(\mathrm{aq}\right)'),
  (
    'CuSO4 . 5 H2O',
    r'\mathrm{Cu}\mathrm{S}\mathrm{O}_{4}\cdot5\mathrm{H}_{2}\mathrm{O}',
  ),
];

const _unsupported = <String>[
  '',
  ' \t\n ',
  'h2O',
  'Uuo',
  '2',
  '123',
  r'\frac{a}{b}',
  r'\ce{H2O}',
  r'\mathrm{H2O}',
  r'\text{H2O}',
  'H{2}O',
  '{H2O}',
  'H2O}',
  '(H2O',
  'H2O)',
  '()',
  'H()',
  '(solid)',
  'H(solid)',
  '(liquid)',
  'H2O(solid)',
  '(aq)',
  'H2O(s)(aq)',
  'H2O(s)2',
  '->H2O',
  'H2O->',
  'H2O + -> O2',
  'H2O -> + O2',
  '+H2O',
  'H2O++O2',
  '-H2O',
  '=H2O',
  'H2O=',
  '#H2O',
  'H2O#',
  ':H2O',
  'H2O:',
  'H2O--O2',
  'H2O==O2',
  'H2O##O2',
  'H2O::O2',
  '.H2O',
  'H2O.',
  'H2O..H2O',
  'H2O*',
  'H2O·',
  'H2O -> O2 -> H2O',
  'H2O <-> O2 <-> H2O',
  'H^',
  'H^2',
  'H^{++}',
  'H^{2}',
  'H^{2+3}',
  'H^{}',
  'H^{2+',
  'H^^+',
  'H^+^2',
  'H_2',
  'H2_3',
  '1.5H2O',
  'H2O,',
  '[Fe(CN)6]^{3-}',
  'N≡N',
  'H2O ← H2O',
  'H2O => H2O',
  'H2O <-- H2O',
  '(H-O)2',
  '((H2O)',
  r'H\{2\}O',
  'H2O%comment',
];

String _placeholder(int length) => '{${' ' * (length - 2)}}';

final _preparedCases =
    <
      ({String input, String output, List<(int, String, String, bool)> sources})
    >[
      (input: 'x+y', output: 'x+y', sources: []),
      (
        input: r'\ce{H2O}',
        output: _placeholder(r'\ce{H2O}'.length),
        sources: [(0, r'\ce{H2O}', 'H2O', true)],
      ),
      (
        input: r'x+\ce{H2O}+y',
        output: 'x+${_placeholder(r'\ce{H2O}'.length)}+y',
        sources: [(2, r'\ce{H2O}', 'H2O', true)],
      ),
      (
        input: '\\ce \t\n { H2O }',
        output: _placeholder('\\ce \t\n { H2O }'.length),
        sources: [(0, '\\ce \t\n { H2O }', ' H2O ', true)],
      ),
      (
        input: r'\ce{H2O}+\ce{O2}',
        output: '${_placeholder(8)}+${_placeholder(7)}',
        sources: [(0, r'\ce{H2O}', 'H2O', true), (9, r'\ce{O2}', 'O2', true)],
      ),
      (
        input: '😀+\\ce{H2O}',
        output: '😀+${_placeholder(8)}',
        sources: [(3, r'\ce{H2O}', 'H2O', true)],
      ),
      (
        input: r'\ce{H2O + \ce{O2}}',
        output: _placeholder(r'\ce{H2O + \ce{O2}}'.length),
        sources: [(0, r'\ce{H2O + \ce{O2}}', r'H2O + \ce{O2}', false)],
      ),
      (
        input: r'\ce{H\{2\}O}',
        output: _placeholder(r'\ce{H\{2\}O}'.length),
        sources: [(0, r'\ce{H\{2\}O}', r'H\{2\}O', false)],
      ),
      (
        input: r'\ce{{H2O}}',
        output: _placeholder(r'\ce{{H2O}}'.length),
        sources: [(0, r'\ce{{H2O}}', '{H2O}', false)],
      ),
      (
        input: r'\ce{}',
        output: _placeholder(r'\ce{}'.length),
        sources: [(0, r'\ce{}', '', false)],
      ),
      (
        input: r'\ce{\frac{a}{b}}',
        output: _placeholder(r'\ce{\frac{a}{b}}'.length),
        sources: [(0, r'\ce{\frac{a}{b}}', r'\frac{a}{b}', false)],
      ),
      (
        input: r'\ce{H2O}}',
        output: '${_placeholder(r'\ce{H2O}'.length)}}',
        sources: [(0, r'\ce{H2O}', 'H2O', true)],
      ),
      (input: r'\\ce{H2O}', output: r'\\ce{H2O}', sources: []),
      (
        input: r'\\\ce{H2O}',
        output: '${r'\\'}${_placeholder(8)}',
        sources: [(2, r'\ce{H2O}', 'H2O', true)],
      ),
      (input: r'\cex{H2O}', output: r'\cex{H2O}', sources: []),
      (input: r'\ce1{H2O}', output: r'\ce1{H2O}', sources: []),
      (input: r'\ceé{H2O}', output: r'\ceé{H2O}', sources: []),
      (input: r'\ce H2O', output: r'\ce H2O', sources: []),
      (input: r'\ce', output: r'\ce', sources: []),
      (input: r'\ce{H2O', output: r'\ce{H2O', sources: []),
      (input: r'\ce\{H2O}', output: r'\ce\{H2O}', sources: []),
      (input: r'\rm{H2O}', output: r'\rm{H2O}', sources: []),
      (
        input: r'\ce{H2O%comment}',
        output: _placeholder(r'\ce{H2O%comment}'.length),
        sources: [(0, r'\ce{H2O%comment}', 'H2O%comment', false)],
      ),
      (
        input: '\\ce{H2O\n%comment}',
        output: _placeholder('\\ce{H2O\n%comment}'.length),
        sources: [(0, '\\ce{H2O\n%comment}', 'H2O\n%comment', false)],
      ),
      (
        input: r'\ce{H2O\%literal}',
        output: _placeholder(r'\ce{H2O\%literal}'.length),
        sources: [(0, r'\ce{H2O\%literal}', r'H2O\%literal', false)],
      ),
      (
        input: r'\ce{H2O#}',
        output: _placeholder(r'\ce{H2O#}'.length),
        sources: [(0, r'\ce{H2O#}', 'H2O#', false)],
      ),
      (
        input: '\\ce %ignored\n {H2O}',
        output: _placeholder('\\ce %ignored\n {H2O}'.length),
        sources: [(0, '\\ce %ignored\n {H2O}', 'H2O', true)],
      ),
      (
        input: '\\ce %ignored\n{H2O%literal}',
        output: _placeholder('\\ce %ignored\n{H2O%literal}'.length),
        sources: [(0, '\\ce %ignored\n{H2O%literal}', 'H2O%literal', false)],
      ),
      (
        input: '\\ce %{ignored}\n{H2O}',
        output: _placeholder('\\ce %{ignored}\n{H2O}'.length),
        sources: [(0, '\\ce %{ignored}\n{H2O}', 'H2O', true)],
      ),
      (
        input: '\\ce %ignored\n {H2O%{\n}+x',
        output: '\\ce %ignored\n {H2O%{\n}+x',
        sources: [],
      ),
    ];

void main() {
  group('ChemistryTranslator supported corpus', () {
    for (final (body, expected) in _supported) {
      test('translates $body', () {
        final translated = ChemistryTranslator.translateBody(body);

        check(translated, because: body).equals(expected);
        check(ChemistryTranslator.translateBody(body)).equals(translated);
        check(renderToBox(translated).width).isGreaterThan(0);
      });
    }

    test('whitespace does not change canonical output', () {
      check(
        ChemistryTranslator.translateBody(' 2 H2 + O2 -> 2 H2O '),
      ).equals(ChemistryTranslator.translateBody('2H2+O2->2H2O'));
    });

    test('the codec repro has a prepared, translatable contract', () {
      const source = r'\ce{H2O}';
      final prepared = ChemistryPreprocessor.prepare(source);

      check(prepared.latex).equals(_placeholder(r'\ce{H2O}'.length));
      check(prepared.sources[0]!.supported).isTrue;
      check(
        ChemistryTranslator.translateBody(prepared.sources[0]!.body),
      ).equals(r'\mathrm{H}_{2}\mathrm{O}');
      // LatexCodec.decode(source) currently throws for undefined \ce; P20.2
      // consumes this bridge contract to replace that rejection.
    });
  });

  group('ChemistryTranslator rejects unsupported input', () {
    for (final body in _unsupported) {
      test('rejects ${body.isEmpty ? '<empty>' : body}', () {
        check(
          () => ChemistryTranslator.translateBody(body),
          because: body,
        ).throws<FormatException>();
      });
    }

    test('FormatException carries the original body and offset', () {
      const body = 'H2O ->';
      try {
        ChemistryTranslator.translateBody(body);
        fail('Expected FormatException');
      } on FormatException catch (error) {
        check(error.source).equals(body);
        check(error.offset).equals(6);
        check(error.message).isNotEmpty;
      }
    });

    test('bounds recursive formula-group nesting', () {
      final tooDeep = '${'(' * 65}H${')' * 65}';
      check(
        () => ChemistryTranslator.translateBody(tooDeep),
      ).throws<FormatException>();
    });
  });

  group('ChemistryCandidateScanner', () {
    test('skips inter-argument comments and reports exact brace offsets', () {
      const source = '\\ce %ignored\n {H2O}';
      final candidate = ChemistryCandidateScanner.scan(source, 0);

      check(candidate).isNotNull;
      check(candidate!.start).equals(0);
      check(candidate.open).equals(source.indexOf('{H2O}'));
      check(candidate.close).equals(source.length - 1);
    });

    test('reports an unclosed braced candidate instead of hiding it', () {
      const source = '\\ce %ignored\n {H2O%{\n}+x';
      final candidate = ChemistryCandidateScanner.scan(source, 0);

      check(candidate).isNotNull;
      check(candidate!.open).equals(source.indexOf('{H2O'));
      check(candidate.close).isNull;
    });

    test('ignores escaped and non-braced commands', () {
      check(ChemistryCandidateScanner.scan(r'\\ce{H2O}', 1)).isNull;
      check(ChemistryCandidateScanner.scan(r'\ce H2O', 0)).isNull;
      check(ChemistryCandidateScanner.scan(r'\ce %ignored', 0)).isNull;
    });

    test('skips verbatim regions without changing offsets', () {
      const source = r'\verb|\ce{H2O|+x';
      final verbEnd = ChemistryCandidateScanner.verbatimEnd(source, 0);
      check(verbEnd).equals(source.indexOf('+x'));
      check(
        ChemistryCandidateScanner.scan(source, source.indexOf(r'\ce')),
      ).isNull;

      const starred = r'\verb*|\ce{H2O}|+x';
      check(
        ChemistryCandidateScanner.verbatimEnd(starred, 0),
      ).equals(starred.indexOf('+x'));
      check(
        ChemistryCandidateScanner.scan(starred, starred.indexOf(r'\ce')),
      ).isNull;
    });

    test('verbatim braces do not close a chemistry argument', () {
      const source = r'\ce{\verb|}|{H2O}}+x';
      final candidate = ChemistryCandidateScanner.scan(source, 0);

      check(candidate).isNotNull;
      check(candidate!.open).equals(3);
      check(candidate.close).equals(source.indexOf('}+x'));
    });
  });

  group('ChemistryPreprocessor', () {
    for (final entry in _preparedCases) {
      test('prepares ${entry.input}', () {
        final prepared = ChemistryPreprocessor.prepare(entry.input);

        check(prepared.latex, because: entry.input).equals(entry.output);
        check(prepared.latex.length).equals(entry.input.length);
        check(prepared.hasSources).equals(entry.sources.isNotEmpty);
        check(
          prepared.sources.keys.toList(),
        ).deepEquals([for (final source in entry.sources) source.$1]);

        for (final (offset, latex, body, supported) in entry.sources) {
          final source = prepared.sources[offset];
          check(source, because: '$offset in ${entry.input}').isNotNull;
          check(source!.latex).equals(latex);
          check(source.body).equals(body);
          check(source.supported).equals(supported);
        }
      });
    }

    test('placeholders parse as separate explicit groups and script bases', () {
      final adjacent = ChemistryPreprocessor.prepare(r'\ce{H2O}\ce{O2}');
      final nodes = parseToNodes(adjacent.latex);
      check(nodes.length).equals(2);
      check(nodes[0]).isA<OrdGroupParseNode>();
      check(nodes[1]).isA<OrdGroupParseNode>();

      final scripted = ChemistryPreprocessor.prepare(r'\ce{H2O}_n');
      final scriptNodes = parseToNodes(scripted.latex);
      check(scriptNodes.length).equals(1);
      check(scriptNodes.single).isA<SupSubParseNode>();
      final supsub = scriptNodes.single as SupSubParseNode;
      check(supsub.base).isA<OrdGroupParseNode>();
      check(supsub.sub).isNotNull;
    });

    test('source map is defensively unmodifiable', () {
      final prepared = ChemistryPreprocessor.prepare(r'\ce{H2O}');
      const replacement = ChemistrySource(
        latex: r'\ce{O2}',
        body: 'O2',
        supported: true,
      );

      check(() => prepared.sources[0] = replacement).throws<UnsupportedError>();
      check(
        () => prepared.sources[99] = replacement,
      ).throws<UnsupportedError>();
    });

    test('unsupported braced bodies stay mapped as raw fallbacks', () {
      const bodies = <String>[
        '',
        'h2O',
        'H2O(solid)',
        'H2O ->',
        r'\frac{a}{b}',
      ];
      for (final body in bodies) {
        final input = '\\ce{$body}';
        final prepared = ChemistryPreprocessor.prepare(input);
        final source = prepared.sources[0];

        check(prepared.latex, because: body).equals(_placeholder(input.length));
        check(source, because: body).isNotNull;
        check(source!.latex, because: body).equals(input);
        check(source.body, because: body).equals(body);
        check(source.supported, because: body).isFalse;
      }
    });

    test('preparation is deterministic', () {
      const input = r'\ce{H2O}+\ce{\frac{a}{b}}';
      final first = ChemistryPreprocessor.prepare(input);
      final second = ChemistryPreprocessor.prepare(input);

      check(second.latex).equals(first.latex);
      check(
        second.sources.keys.toList(),
      ).deepEquals(first.sources.keys.toList());
      for (final entry in first.sources.entries) {
        final other = second.sources[entry.key]!;
        check(other.latex).equals(entry.value.latex);
        check(other.body).equals(entry.value.body);
        check(other.supported).equals(entry.value.supported);
      }
    });
  });
}
