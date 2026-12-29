import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathDocument _roundTrip(String source) {
  final document = LatexCodec.decode(source);
  check(LatexCodec.encode(document), because: source).equals(source);
  final redecoded = LatexCodec.decode(LatexCodec.encode(document));
  check(redecoded.equalsIgnoringIds(document), because: source).isTrue;
  check(LatexCodec.encode(redecoded), because: source).equals(source);
  return document;
}

List<MathNode> _flatten(MathSlot slot) => <MathNode>[
  for (final child in slot.children) ...<MathNode>[
    child,
    ..._flattenSlots(child.slots),
  ],
];

List<MathNode> _flattenSlots(List<MathSlot> slots) => <MathNode>[
  for (final slot in slots) ..._flatten(slot),
];

void _checkChemistry(MathNode node, String source) {
  check(node, because: source).isA<ChemistryNode>();
  final chemistry = node as ChemistryNode;
  check(chemistry.latex, because: source).equals(source);
  check(chemistry.editableSource, because: source).equals(source);
  check(chemistry.slots, because: source).isEmpty;
}

void _checkRaw(MathNode node, String source) {
  check(node, because: source).isA<RawLatexNode>();
  final raw = node as RawLatexNode;
  check(raw.latex, because: source).equals(source);
  check(raw.editableSource, because: source).equals(source);
  check(raw.slots, because: source).isEmpty;
}

const _mixedCommands = <(String, bool)>[
  (r'\ce{H2O}', true),
  (r'\ce{O2}', true),
  (r'\ce{NaCl}', true),
  (r'\ce{Fe^{3+}}', true),
  (r'\ce{2H2 + O2 -> 2H2O}', true),
  (r'\ce{H2O(solid)}', false),
  (r'\ce{H2O#}', false),
  (r'\ce{H2O&}', false),
  (r'\ce{H2O_2}', false),
  (r'\ce{H2O%comment}', false),
  ('\\ce{H2O\n%comment}', false),
  (r'\ce{H2O\%literal}', false),
  (r'\ce{H2O + \ce{O2}}', false),
  (r'\ce{}', false),
];

String _mixedType(bool supported) =>
    supported ? 'ChemistryNode' : 'RawLatexNode';

List<String> _nodeTypes(List<MathNode> nodes) =>
    nodes.map((node) => node.runtimeType.toString()).toList();

void _checkMixedCorpusCase(int index) {
  final a = _mixedCommands[index % _mixedCommands.length];
  final b = _mixedCommands[(index * 7 + 3) % _mixedCommands.length];
  final c = _mixedCommands[(index * 13 + 5) % _mixedCommands.length];
  final ta = _mixedType(a.$2);
  final tb = _mixedType(b.$2);
  final tc = _mixedType(c.$2);
  final pattern = index % 10;
  final config = switch (pattern) {
    0 => (
      source: '${a.$1}+${b.$1}+${c.$1}',
      encoded: '${a.$1}+${b.$1}+${c.$1}',
      types: <String>[ta, 'SymbolNode', tb, 'SymbolNode', tc],
      atomicSources: <String>[a.$1, b.$1, c.$1],
    ),
    1 => (
      source: '${a.$1}${b.$1}${c.$1}+x',
      encoded: '${a.$1}${b.$1}${c.$1}+x',
      types: <String>[ta, tb, tc, 'SymbolNode', 'SymbolNode'],
      atomicSources: <String>[a.$1, b.$1, c.$1],
    ),
    2 => (
      source: '${a.$1}^2+${b.$1}_n+${c.$1}',
      encoded: '${a.$1}^2+${b.$1}_n+${c.$1}',
      types: <String>[
        ta,
        'ScriptNode',
        'SymbolNode',
        tb,
        'ScriptNode',
        'SymbolNode',
        tc,
      ],
      atomicSources: <String>[a.$1, b.$1, c.$1],
    ),
    3 => (
      source: 'x^2_i+${a.$1}+${b.$1}_n+${c.$1}',
      encoded: 'x^2_i+${a.$1}+${b.$1}_n+${c.$1}',
      types: <String>[
        'SymbolNode',
        'ScriptNode',
        'SymbolNode',
        ta,
        'SymbolNode',
        tb,
        'ScriptNode',
        'SymbolNode',
        tc,
      ],
      atomicSources: <String>[a.$1, b.$1, c.$1],
    ),
    4 => (
      source: '\\frac{${a.$1}+x}{${b.$1}}+${c.$1}',
      encoded: '\\frac{${a.$1}+x}{${b.$1}}+${c.$1}',
      types: <String>['FractionNode', 'SymbolNode', tc],
      atomicSources: <String>[a.$1, b.$1, c.$1],
    ),
    5 => (
      source: '\\mathbf{${a.$1}}+x+${b.$1}+${c.$1}',
      encoded: '\\mathbf{${a.$1}}+x+${b.$1}+${c.$1}',
      types: <String>[
        'RawLatexNode',
        'SymbolNode',
        'SymbolNode',
        'SymbolNode',
        tb,
        'SymbolNode',
        tc,
      ],
      atomicSources: <String>['\\mathbf{${a.$1}}', b.$1, c.$1],
    ),
    6 => (
      source: '\\begin{pmatrix}${a.$1}&${b.$1}\\\\${c.$1}&x\\end{pmatrix}',
      encoded: '\\begin{pmatrix}${a.$1}&${b.$1}\\\\${c.$1}&x\\end{pmatrix}',
      types: <String>['MatrixNode'],
      atomicSources: <String>[a.$1, b.$1, c.$1],
    ),
    7 => (
      source: 'x^{\\ce{H2O}}+${a.$1}+${b.$1}',
      encoded: 'x^{\\ce{H2O}}+${a.$1}+${b.$1}',
      types: <String>[
        'SymbolNode',
        'ScriptNode',
        'SymbolNode',
        ta,
        'SymbolNode',
        tb,
      ],
      atomicSources: <String>[r'\ce{H2O}', a.$1, b.$1],
    ),
    8 => (
      source: 'x%ordinary\n+${a.$1}+${b.$1}+${c.$1}',
      encoded: 'x+${a.$1}+${b.$1}+${c.$1}',
      types: <String>[
        'SymbolNode',
        'SymbolNode',
        ta,
        'SymbolNode',
        tb,
        'SymbolNode',
        tc,
      ],
      atomicSources: <String>[a.$1, b.$1, c.$1],
    ),
    _ => (
      source: '\\frac{\\mathbf{${a.$1}}+x}{${b.$1}}+${c.$1}',
      encoded: '\\frac{\\mathbf{${a.$1}}+x}{${b.$1}}+${c.$1}',
      types: <String>['FractionNode', 'SymbolNode', tc],
      atomicSources: <String>['\\mathbf{${a.$1}}', b.$1, c.$1],
    ),
  };
  final because = 'mixed corpus case $index: ${config.source}';
  final document = LatexCodec.decode(config.source);

  check(LatexCodec.encode(document), because: because).equals(config.encoded);
  check(
    _nodeTypes(document.root.children),
    because: because,
  ).deepEquals(config.types);
  final atoms = _flatten(
    document.root,
  ).whereType<EditableSourceNode>().toList();
  check(
    atoms.map((node) => node.editableSource).toList(),
    because: because,
  ).deepEquals(config.atomicSources);
  for (final atom in atoms) {
    check((atom as MathNode).slots, because: because).isEmpty;
  }
  for (final script in _flatten(document.root).whereType<ScriptNode>()) {
    check(script.slots, because: because).isNotEmpty;
  }

  if (pattern == 4 || pattern == 9) {
    final fraction = document.root.children.first as FractionNode;
    if (pattern == 4) {
      check(
        _nodeTypes(fraction.numerator.children),
        because: because,
      ).deepEquals(<String>[ta, 'SymbolNode', 'SymbolNode']);
      check(
        _nodeTypes(fraction.denominator.children),
        because: because,
      ).deepEquals(<String>[tb]);
    } else {
      check(
        _nodeTypes(fraction.numerator.children),
        because: because,
      ).deepEquals(<String>['RawLatexNode', 'SymbolNode', 'SymbolNode']);
      check(
        _nodeTypes(fraction.denominator.children),
        because: because,
      ).deepEquals(<String>[tb]);
    }
  }
  if (pattern == 6) {
    final matrix = document.root.children.single as MatrixNode;
    check(
      _nodeTypes(matrix.rows[0][0].children),
      because: because,
    ).deepEquals(<String>[ta]);
    check(
      _nodeTypes(matrix.rows[0][1].children),
      because: because,
    ).deepEquals(<String>[tb]);
    check(
      _nodeTypes(matrix.rows[1][0].children),
      because: because,
    ).deepEquals(<String>[tc]);
    check(
      _nodeTypes(matrix.rows[1][1].children),
      because: because,
    ).deepEquals(<String>['SymbolNode']);
  }
  if (pattern == 7) {
    final script = document.root.children[1] as ScriptNode;
    check(
      _nodeTypes(script.superscript!.children),
      because: because,
    ).deepEquals(<String>['ChemistryNode']);
  }

  final redecoded = LatexCodec.decode(config.encoded);
  check(redecoded.equalsIgnoringIds(document), because: because).isTrue;
  check(LatexCodec.encode(redecoded), because: because).equals(config.encoded);
}

void main() {
  group('chemistry codec', () {
    test(r'the \ce{H2O} repro decodes as one source-atomic node', () {
      final document = _roundTrip(r'\ce{H2O}');

      check(document.root.children.length).equals(1);
      _checkChemistry(document.root.children.single, r'\ce{H2O}');
    });

    test('exact command whitespace survives encode/decode idempotence', () {
      const source = '\\ce \t\n { H2O }';
      final document = _roundTrip(source);

      _checkChemistry(document.root.children.single, source);
    });

    test('multiple commands retain independent exact source slices', () {
      const first = r'\ce{H2O}';
      const second = r'\ce{O2}';
      final document = _roundTrip('$first+$second');
      final children = document.root.children;

      check(children.length).equals(3);
      _checkChemistry(children[0], first);
      check(children[1]).isA<SymbolNode>();
      _checkChemistry(children[2], second);
    });

    test('adjacent commands remain separate chemistry atoms', () {
      const first = r'\ce{H2O}';
      const second = r'\ce{O2}';
      final document = _roundTrip('$first$second');

      check(document.root.children.length).equals(2);
      _checkChemistry(document.root.children[0], first);
      _checkChemistry(document.root.children[1], second);
    });

    test('chemistry beside ordinary math does not absorb its neighbor', () {
      final document = _roundTrip(r'\ce{H2O}x');

      check(document.root.children.length).equals(2);
      _checkChemistry(document.root.children[0], r'\ce{H2O}');
      check(document.root.children[1]).isA<SymbolNode>();
      check((document.root.children[1] as SymbolNode).value).equals('x');
    });

    test('fraction numerator and denominator retain nested chemistry', () {
      const source = r'\frac{\ce{H2O}+x}{\ce{Fe^{3+}}}';
      final document = _roundTrip(source);
      final fraction = document.root.children.single;

      check(fraction).isA<FractionNode>();
      final nested = fraction as FractionNode;
      check(nested.numerator.children.length).equals(3);
      _checkChemistry(nested.numerator.children[0], r'\ce{H2O}');
      check(nested.numerator.children[1]).isA<SymbolNode>();
      check(nested.numerator.children[2]).isA<SymbolNode>();
      _checkChemistry(nested.denominator.children.single, r'\ce{Fe^{3+}}');
    });

    test('chemistry inside script slots retains exact source', () {
      const source = r'x^{\ce{H2O}}_{\ce{NaCl}}';
      final document = _roundTrip(source);
      final script = document.root.children.last;

      check(script).isA<ScriptNode>();
      final nested = script as ScriptNode;
      _checkChemistry(nested.superscript!.children.single, r'\ce{H2O}');
      _checkChemistry(nested.subscript!.children.single, r'\ce{NaCl}');
    });

    test('chemistry can be a scripted base without losing either script', () {
      const source = r'\ce{H2O}^{\ce{O2}}_{\ce{NaCl}}';
      final document = _roundTrip(source);

      check(document.root.children.length).equals(2);
      _checkChemistry(document.root.children[0], r'\ce{H2O}');
      final script = document.root.children[1];
      check(script).isA<ScriptNode>();
      final nested = script as ScriptNode;
      _checkChemistry(nested.superscript!.children.single, r'\ce{O2}');
      _checkChemistry(nested.subscript!.children.single, r'\ce{NaCl}');
    });

    test('matrix cells retain independent chemistry atoms', () {
      const source =
          r'\begin{pmatrix}\ce{H2O}&\ce{Fe^{3+}}\\\ce{O2}&x\end{pmatrix}';
      final document = _roundTrip(source);
      final matrix = document.root.children.single;

      check(matrix).isA<MatrixNode>();
      final nested = matrix as MatrixNode;
      _checkChemistry(nested.rows[0][0].children.single, r'\ce{H2O}');
      _checkChemistry(nested.rows[0][1].children.single, r'\ce{Fe^{3+}}');
      _checkChemistry(nested.rows[1][0].children.single, r'\ce{O2}');
      check(nested.rows[1][1].children.single).isA<SymbolNode>();
    });

    test('delimiter bodies retain nested chemistry', () {
      const source = r'\left(\ce{H2O}\right)';
      final document = _roundTrip(source);
      final delimiter = document.root.children.single;

      check(delimiter).isA<DelimiterNode>();
      _checkChemistry(
        (delimiter as DelimiterNode).body.children.single,
        r'\ce{H2O}',
      );
    });

    test('structured raw siblings and chemistry keep their own slices', () {
      const source = r'\mathbf{x}+\ce{H2O}';
      final document = _roundTrip(source);
      final children = document.root.children;

      check(children.length).equals(3);
      _checkRaw(children[0], r'\mathbf{x}');
      check(children[1]).isA<SymbolNode>();
      _checkChemistry(children[2], r'\ce{H2O}');
    });

    test('canonical rewrites retain idempotence beside chemistry', () {
      const source = r'x_i^2+\ce{H2O}';
      const encoded = r'x^2_i+\ce{H2O}';
      final document = LatexCodec.decode(source);

      check(LatexCodec.encode(document)).equals(encoded);
      final redecoded = LatexCodec.decode(encoded);
      check(redecoded.equalsIgnoringIds(document)).isTrue;
      check(LatexCodec.encode(redecoded)).equals(encoded);
      _checkChemistry(document.root.children.last, r'\ce{H2O}');
    });

    test('UTF-16 offsets and whitespace do not corrupt later commands', () {
      const first = '\\ce \t\n { H2O }';
      const second = r'\ce{O2}';
      final document = _roundTrip('😀+$first+$second');
      final children = document.root.children;

      check(children.length).equals(5);
      _checkChemistry(children[2], first);
      _checkChemistry(children[4], second);
      check(
        _flatten(
          document.root,
        ).whereType<ChemistryNode>().map((node) => node.latex),
      ).deepEquals(<String>[first, second]);
    });
  });

  group('chemistry regressions', () {
    test('three adjacent commands remain three source-atomic nodes', () {
      final document = _roundTrip(r'\ce{H2O}\ce{O2}\ce{NaCl}');

      check(document.root.children.length).equals(3);
      _checkChemistry(document.root.children[0], r'\ce{H2O}');
      _checkChemistry(document.root.children[1], r'\ce{O2}');
      _checkChemistry(document.root.children[2], r'\ce{NaCl}');
    });

    for (final source in <String>[
      r'\ce{H2O}\ce{O2}_n\ce{NaCl}',
      r'\ce{H2O}\ce{O2}\ce{NaCl}_n',
      r'\ce{H2O}_n\ce{O2}^2\ce{NaCl}+x',
    ]) {
      test('scripts on adjacent commands stay separate: $source', () {
        final document = _roundTrip(source);
        final children = document.root.children;
        final scriptIndices = <int>[
          for (var i = 0; i < children.length; i++)
            if (children[i] is ScriptNode) i,
        ];
        final chemistryIndices = <int>[
          for (var i = 0; i < children.length; i++)
            if (children[i] is ChemistryNode) i,
        ];

        check(scriptIndices.length).equals(source.contains('+x') ? 2 : 1);
        check(chemistryIndices.length).equals(3);
        for (final index in chemistryIndices) {
          check(children[index].slots).isEmpty;
        }
        for (final index in scriptIndices) {
          check(children[index].slots).isNotEmpty;
        }
      });
    }

    test(r'x_i^2+\ce{H2O2}_n keeps canonical math and scripted chemistry', () {
      const source = r'x_i^2+\ce{H2O2}_n';
      const encoded = r'x^2_i+\ce{H2O2}_n';
      final document = LatexCodec.decode(source);

      check(LatexCodec.encode(document)).equals(encoded);
      check(document.root.children.length).equals(5);
      check(document.root.children[0]).isA<SymbolNode>();
      check(document.root.children[1]).isA<ScriptNode>();
      check(document.root.children[2]).isA<SymbolNode>();
      _checkChemistry(document.root.children[3], r'\ce{H2O2}');
      check(document.root.children[4]).isA<ScriptNode>();
      check(LatexCodec.decode(encoded).equalsIgnoringIds(document)).isTrue;
    });

    test('nested chemistry in a script remains recursively structured', () {
      const source = r'\ce{H2O}^{\ce{O2}}+\ce{NaCl}_n';
      final document = _roundTrip(source);
      final children = document.root.children;

      check(children.length).equals(5);
      _checkChemistry(children[0], r'\ce{H2O}');
      final script = children[1];
      check(script).isA<ScriptNode>();
      _checkChemistry(
        (script as ScriptNode).superscript!.children.single,
        r'\ce{O2}',
      );
      check(children[2]).isA<SymbolNode>();
      _checkChemistry(children[3], r'\ce{NaCl}');
      check(children[4]).isA<ScriptNode>();
    });

    test(
      'opaque font wrappers restore original chemistry and keep siblings',
      () {
        const source = r'\mathbf{\ce{O2}}+x';
        final document = _roundTrip(source);

        check(document.root.children.length).equals(3);
        _checkRaw(document.root.children[0], r'\mathbf{\ce{O2}}');
        check(document.root.children[1]).isA<SymbolNode>();
        check(document.root.children[2]).isA<SymbolNode>();
      },
    );

    test(
      'opaque wrapper inside a fraction keeps nested siblings structured',
      () {
        const source = r'\frac{\mathbf{\ce{O2}}+x}{\ce{H2O}}+y';
        final document = _roundTrip(source);
        final fraction = document.root.children[0];

        check(document.root.children.length).equals(3);
        check(fraction).isA<FractionNode>();
        final nested = fraction as FractionNode;
        check(nested.numerator.children.length).equals(3);
        _checkRaw(nested.numerator.children[0], r'\mathbf{\ce{O2}}');
        check(nested.numerator.children[1]).isA<SymbolNode>();
        check(nested.numerator.children[2]).isA<SymbolNode>();
        _checkChemistry(nested.denominator.children.single, r'\ce{H2O}');
        check(document.root.children[2]).isA<SymbolNode>();
      },
    );

    for (final command in <String>[
      r'\ce{H2O%comment}',
      '\\ce{H2O\n%comment}',
      r'\ce{H2O\%literal}',
      r'\ce{H2O#}',
      r'\ce{H2O&}',
      r'\ce{H2O_2}',
    ]) {
      test(
        'opaque unsupported body survives with its following sibling: $command',
        () {
          final document = _roundTrip('$command+x');
          final children = document.root.children;

          check(children.length).equals(3);
          _checkRaw(children[0], command);
          check(children[1]).isA<SymbolNode>();
          check(children[2]).isA<SymbolNode>();
        },
      );
    }

    test('ordinary comments still strip without consuming later chemistry', () {
      const source = 'x%ignored\n+\\ce{H2O}';
      final document = LatexCodec.decode(source);

      check(LatexCodec.encode(document)).equals(r'x+\ce{H2O}');
      check(document.root.children.length).equals(3);
      _checkChemistry(document.root.children.last, r'\ce{H2O}');
    });

    test('escaped percent outside chemistry remains ordinary math', () {
      const source = r'x\%+\ce{H2O}';
      final document = _roundTrip(source);

      _checkChemistry(document.root.children.last, r'\ce{H2O}');
    });
  });

  group('inter-argument chemistry comments', () {
    test('supported command retains the exact inter-argument comment', () {
      const source = '\\ce %ignored\n {H2O}';
      final document = _roundTrip(source);

      check(document.root.children.length).equals(1);
      _checkChemistry(document.root.children.single, source);
    });

    test('unsupported command retains comments and falls back exactly', () {
      const source = '\\ce %ignored\n{H2O%literal}';
      final document = _roundTrip(source);

      check(document.root.children.length).equals(1);
      _checkRaw(document.root.children.single, source);
    });

    test('multiple commented commands keep independent exact sources', () {
      const first = '\\ce %one\n{H2O}';
      const second = '\\ce %two\n{O2}';
      final document = _roundTrip('$first+$second');
      final children = document.root.children;

      check(children.length).equals(3);
      _checkChemistry(children[0], first);
      _checkChemistry(children[2], second);
    });
  });

  group('verbatim chemistry lexical context', () {
    for (final source in <String>[
      '\\verb|\\ce{H2O|%ignored\n+x',
      '\\verb*|\\ce{H2O}|%ignored\n+x',
    ]) {
      test(
        'verbatim text survives while the ordinary comment strips: $source',
        () {
          final document = LatexCodec.decode(source);
          final verbatim = source.substring(0, source.indexOf('%'));
          final children = document.root.children;

          check(LatexCodec.encode(document)).equals('$verbatim+x');
          check(children.length).isGreaterThan(2);
          final rawPrefix = children
              .takeWhile((node) => node is RawLatexNode)
              .map((node) => (node as RawLatexNode).latex)
              .join();
          check(rawPrefix).equals(verbatim);
          final tail = children.sublist(children.length - 2);
          check(tail[0]).isA<SymbolNode>();
          check(tail[1]).isA<SymbolNode>();
        },
      );
    }

    test('percent inside verbatim text is not treated as a comment', () {
      const source = r'\verb|%ignored|+x';
      final document = _roundTrip(source);

      final children = document.root.children;
      check(children.length).isGreaterThan(2);
      final rawPrefix = children
          .takeWhile((node) => node is RawLatexNode)
          .map((node) => (node as RawLatexNode).latex)
          .join();
      check(rawPrefix).equals(r'\verb|%ignored|');
      check(children[children.length - 2]).isA<SymbolNode>();
      check(children.last).isA<SymbolNode>();
    });

    for (final command in <String>[
      r'\ce{\verb|}|{H2O}}+x',
      r'\ce{\verb*|}|{O2}}+x',
    ]) {
      test(
        'verbatim braces keep the whole chemistry command raw: $command',
        () {
          final document = _roundTrip(command);
          final children = document.root.children;

          check(children.length).equals(3);
          _checkRaw(children[0], command.substring(0, command.length - 2));
          check(children[1]).isA<SymbolNode>();
          check(children[2]).isA<SymbolNode>();
        },
      );
    }
  });

  group('mixed prime and superscript chemistry scripts', () {
    for (final entry in <(String, int)>[
      (r"\ce{H2O}'^2", 1),
      (r"\ce{H2O}''^2", 2),
      (r"\ce{H2O}'''^2", 3),
      (r"\ce{2H2 + O2 -> 2H2O}''^2", 2),
    ]) {
      test('keeps chemistry and mixed script structured: ${entry.$1}', () {
        final document = _roundTrip(entry.$1);
        final children = document.root.children;

        check(children.length).equals(2);
        _checkChemistry(
          children[0],
          entry.$1.substring(0, entry.$1.indexOf("'")),
        );
        final script = children[1];
        check(script).isA<ScriptNode>();
        final superscript = (script as ScriptNode).superscript!;
        check(superscript.children.length).equals(entry.$2 + 1);
        for (var i = 0; i < entry.$2; i++) {
          check(
            (superscript.children[i] as SymbolNode).value,
          ).equals(r'\prime');
        }
        check((superscript.children.last as SymbolNode).value).equals('2');
      });
    }

    test('first, middle and later commands keep independent mixed scripts', () {
      const source = r"\ce{H2O}'^2\ce{O2}''^2\ce{NaCl}'''^2";
      final document = _roundTrip(source);
      final children = document.root.children;

      check(children.length).equals(6);
      for (var i = 0; i < children.length; i += 2) {
        check(children[i]).isA<ChemistryNode>();
        check(children[i + 1]).isA<ScriptNode>();
      }
    });

    test('mixed primes stay canonical beside an ordinary script rewrite', () {
      const source = r"\ce{H2O}''^2+x_i^2";
      const encoded = r"\ce{H2O}''^2+x^2_i";
      final document = LatexCodec.decode(source);

      check(LatexCodec.encode(document)).equals(encoded);
      check(document.root.children[0]).isA<ChemistryNode>();
      check(document.root.children[1]).isA<ScriptNode>();
      check(LatexCodec.decode(encoded).equalsIgnoringIds(document)).isTrue;
    });

    test('braced leading primes preserve the explicit mixed group', () {
      const source = r'\ce{H2O}^{\prime\prime 2}+x_i^2';
      const encoded = r'\ce{H2O}^{\prime\prime2}+x^2_i';
      final document = LatexCodec.decode(source);

      check(LatexCodec.encode(document)).equals(encoded);
      check(document.root.children[0]).isA<ChemistryNode>();
      final script = document.root.children[1] as ScriptNode;
      check(script.explicitPrimeGroup).isTrue;
      check(LatexCodec.decode(encoded).equalsIgnoringIds(document)).isTrue;
    });
  });

  group('external chemistry scripts', () {
    for (final entry in <(String, String, List<String>)>[
      (r'\ce{H2O} ^2', r'\ce{H2O}^2', ['ChemistryNode', 'ScriptNode']),
      ('\\ce{H2O}\t ^2', r'\ce{H2O}^2', ['ChemistryNode', 'ScriptNode']),
      ('\\ce{H2O}\n ^2', r'\ce{H2O}^2', ['ChemistryNode', 'ScriptNode']),
      (
        r'\ce{H2O}\ce{O2} ^2',
        r'\ce{H2O}\ce{O2}^2',
        ['ChemistryNode', 'ChemistryNode', 'ScriptNode'],
      ),
      (r"\ce{H2O}'", r"\ce{H2O}'", ['ChemistryNode', 'ScriptNode']),
    ]) {
      test('decodes mapped base and separate script tail: ${entry.$1}', () {
        final document = LatexCodec.decode(entry.$1);

        check(LatexCodec.encode(document)).equals(entry.$2);
        check(_nodeTypes(document.root.children)).deepEquals(entry.$3);
        final redecoded = LatexCodec.decode(entry.$2);
        check(redecoded.equalsIgnoringIds(document)).isTrue;
        check(LatexCodec.encode(redecoded)).equals(entry.$2);
        final script = document.root.children.last as ScriptNode;
        if (entry.$1.endsWith("'")) {
          check(script.superscript!.children.length).equals(1);
          final prime = script.superscript!.children.single as SymbolNode;
          check(prime.value).equals(r'\prime');
        } else {
          check(script.superscript!.children.single).isA<SymbolNode>();
        }
      });
    }
  });

  group('nested raw scripted chemistry groups', () {
    const grouped = r'{\ce{H2O}\ce{O2}}^2';
    test('fraction keeps outer structure and restores grouped raw source', () {
      final document = _roundTrip(r'\frac{{\ce{H2O}\ce{O2}}^2}{x}');
      final fraction = document.root.children.single;

      check(fraction).isA<FractionNode>();
      final nested = fraction as FractionNode;
      check(nested.numerator.children.length).equals(1);
      _checkRaw(nested.numerator.children.single, grouped);
      check(nested.denominator.children.single).isA<SymbolNode>();
    });

    test('radical keeps outer structure and restores grouped raw source', () {
      final document = _roundTrip(r'\sqrt{{\ce{H2O}\ce{O2}}^2}');
      final radical = document.root.children.single;

      check(radical).isA<RadicalNode>();
      final nested = radical as RadicalNode;
      check(nested.radicand.children.length).equals(1);
      _checkRaw(nested.radicand.children.single, grouped);
    });

    test('matrix keeps outer structure and restores grouped raw source', () {
      final document = _roundTrip(
        r'\begin{pmatrix}{\ce{H2O}\ce{O2}}^2&x\end{pmatrix}',
      );
      final matrix = document.root.children.single;

      check(matrix).isA<MatrixNode>();
      final nested = matrix as MatrixNode;
      check(nested.rows[0][0].children.length).equals(1);
      _checkRaw(nested.rows[0][0].children.single, grouped);
      check(nested.rows[0][1].children.single).isA<SymbolNode>();
    });
  });

  group('unsupported chemistry codec fallback', () {
    for (final body in <String>[
      '',
      'h2O',
      'H2O(solid)',
      'H2O ->',
      'H2O#',
      r'\frac{a}{b}',
    ]) {
      test('preserves unsupported body verbatim: $body', () {
        final source = '\\ce{$body}';
        final document = _roundTrip(source);

        check(document.root.children.length).equals(1);
        _checkRaw(document.root.children.single, source);
      });
    }

    test('unsupported and supported siblings remain distinct', () {
      const unsupported = r'\ce{H2O(solid)}';
      const supported = r'\ce{H2O}';
      final document = _roundTrip('$unsupported+$supported');
      final children = document.root.children;

      check(children.length).equals(3);
      _checkRaw(children[0], unsupported);
      _checkChemistry(children[2], supported);
    });

    test(
      'an unsupported outer command keeps nested chemistry raw and exact',
      () {
        const source = r'\ce{H2O + \ce{O2}}';
        final document = _roundTrip(source);

        check(document.root.children.length).equals(1);
        _checkRaw(document.root.children.single, source);
        check(_flatten(document.root).whereType<ChemistryNode>()).isEmpty;
      },
    );

    test('unsupported chemistry can still carry a structured script', () {
      const source = r'\ce{H2O(solid)}^2';
      final document = _roundTrip(source);

      check(document.root.children.length).equals(2);
      _checkRaw(document.root.children[0], r'\ce{H2O(solid)}');
      check(document.root.children[1]).isA<ScriptNode>();
    });

    for (final body in <String>['H2O(solid)', r'H2O + \ce{O2}']) {
      test('unsupported chemistry is stable beside canonical math: $body', () {
        final chemistry = '\\ce{$body}';
        const sourcePrefix = r'x_i^2+';
        const encodedPrefix = r'x^2_i+';
        final document = LatexCodec.decode('$sourcePrefix$chemistry');
        final encoded = '$encodedPrefix$chemistry';

        check(LatexCodec.encode(document)).equals(encoded);
        final children = document.root.children;
        check(children.length).equals(4);
        check(children[0]).isA<SymbolNode>();
        check(children[1]).isA<ScriptNode>();
        check(children[2]).isA<SymbolNode>();
        _checkRaw(children[3], chemistry);

        final redecoded = LatexCodec.decode(encoded);
        check(redecoded.equalsIgnoringIds(document)).isTrue;
        check(LatexCodec.encode(redecoded)).equals(encoded);
      });
    }
  });

  test('1,500 mixed chemistry cases preserve node types and exact source', () {
    for (var index = 0; index < 1500; index++) {
      _checkMixedCorpusCase(index);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  group('malformed chemistry comment protection', () {
    for (final source in <String>[
      '\\ce{H2O%{\n}+x',
      r'\ce{H2O%{x}+y',
      r'\ce{H2O%{',
      '\\ce{H2O%{\n}',
      '\\ce{H2O%{\n}+x\\ce{O2}',
      '\\ce %ignored\n {H2O%{\n}+x',
      '\\ce %ignored\n{H2O%{x}+y',
      '\\ce %{ignored}\n{H2O%{',
    ]) {
      test('never rewrites malformed braced chemistry: $source', () {
        try {
          final document = LatexCodec.decode(source);
          check(LatexCodec.encode(document), because: source).equals(source);
        } on LatexDecodeException {
          // KaTeX must reject the preserved malformed command.
        }
      });
    }
  });

  group('malformed chemistry input', () {
    for (final source in <String>[
      r'\ce H2O',
      r'\ce',
      r'\ce{H2O',
      r'\cex{H2O}',
    ]) {
      test('still throws LatexDecodeException: $source', () {
        try {
          LatexCodec.decode(source);
          fail('Expected LatexDecodeException for $source');
        } on LatexDecodeException catch (error) {
          check(error.offset, because: source).isNotNull;
          check(error.message, because: source).isNotEmpty;
        }
      });
    }
  });
}
