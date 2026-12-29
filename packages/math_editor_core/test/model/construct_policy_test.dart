import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathSlot _slot(MathNode node) => MathSlot(<MathNode>[node]);

void main() {
  group('presets', () {
    test('all allows every construct', () {
      const policy = MathConstructPolicy.all;

      check(policy.allowChemistry).isTrue;
      check(policy.allowRawLatexEditing).isTrue;
      check(policy.allowTextNodes).isTrue;
      check(policy.allowMatrices).isTrue;
      check(policy.allowPiecewise).isTrue;
      check(policy.allowCommandMode).isTrue;
      check(policy.allowIntervalBrackets).isTrue;
      check(policy.breakOutOfScript).isTrue;
      check(policy.digitExitsSuperscript).isFalse;
      check(policy.completeRelations).isTrue;
      check(policy.repairPaste).isTrue;
    });

    test('the default constructor is the all preset', () {
      check(const MathConstructPolicy()).equals(MathConstructPolicy.all);
      check(
        const MathConstructPolicy().hashCode,
      ).equals(MathConstructPolicy.all.hashCode);
    });

    test(
      'calculator rejects chemistry, raw editing, text and matrices only',
      () {
        const policy = MathConstructPolicy.calculator;

        check(policy.allowChemistry).isFalse;
        check(policy.allowRawLatexEditing).isFalse;
        check(policy.allowTextNodes).isFalse;
        check(policy.allowMatrices).isFalse;
        check(policy.allowPiecewise).isTrue;
        check(policy.allowCommandMode).isTrue;
        // Input semantics: the calculator typing defaults.
        check(policy.allowIntervalBrackets).isTrue;
        check(policy.breakOutOfScript).isTrue;
        check(policy.digitExitsSuperscript).isFalse;
        check(policy.completeRelations).isTrue;
        check(policy.repairPaste).isTrue;
      },
    );
  });

  group('copyWith', () {
    test('replaces only the named flag', () {
      final copy = MathConstructPolicy.calculator.copyWith(
        allowChemistry: true,
        digitExitsSuperscript: true,
        repairPaste: false,
      );

      check(copy.allowChemistry).isTrue;
      check(copy.allowRawLatexEditing).isFalse;
      check(copy.allowTextNodes).isFalse;
      check(copy.allowMatrices).isFalse;
      check(copy.allowPiecewise).isTrue;
      check(copy.allowCommandMode).isTrue;
      check(copy.allowIntervalBrackets).isTrue;
      check(copy.breakOutOfScript).isTrue;
      check(copy.digitExitsSuperscript).isTrue;
      check(copy.completeRelations).isTrue;
      check(copy.repairPaste).isFalse;
    });

    test('with no arguments returns an equal policy', () {
      const policy = MathConstructPolicy.calculator;
      check(policy.copyWith()).equals(policy);
    });

    test('can restore an all-allowed policy one flag at a time', () {
      var policy = MathConstructPolicy.calculator;
      policy = policy.copyWith(
        allowChemistry: true,
        allowRawLatexEditing: true,
        allowTextNodes: true,
        allowMatrices: true,
        leftRightIntoTopSlot: false,
        groupDigits: false,
        spaceEscapesBlock: false,
        prefillSumLowerLimit: false,
        visualCasesComma: false,
        autoGrowMatrix: false,
        maxConstructDepth: null,
        autoParenthesizeFunctions: false,
        supSubsRequireOperand: false,
      );
      check(policy).equals(MathConstructPolicy.all);
    });
  });

  group('equality', () {
    test('is structural across every flag', () {
      const first = MathConstructPolicy.calculator;
      const second = MathConstructPolicy(
        allowChemistry: false,
        allowRawLatexEditing: false,
        allowTextNodes: false,
        allowMatrices: false,
        allowPiecewise: true,
        allowCommandMode: true,
        leftRightIntoTopSlot: true,
        groupDigits: true,
        spaceEscapesBlock: true,
        prefillSumLowerLimit: true,
        visualCasesComma: true,
        autoGrowMatrix: true,
        maxConstructDepth: 64,
        autoParenthesizeFunctions: true,
        supSubsRequireOperand: true,
      );

      check(first).equals(second);
      check(first.hashCode).equals(second.hashCode);
      check(first == MathConstructPolicy.all).isFalse;
      check(first == second.copyWith(allowPiecewise: false)).isFalse;
      check(first == second.copyWith(digitExitsSuperscript: true)).isFalse;
      check(first == second.copyWith(repairPaste: false)).isFalse;
      check(first == second.copyWith(leftRightIntoTopSlot: false)).isFalse;
      check(first == second.copyWith(groupDigits: false)).isFalse;
      check(first == second.copyWith(spaceEscapesBlock: false)).isFalse;
      check(first == second.copyWith(prefillSumLowerLimit: false)).isFalse;
      check(first == second.copyWith(visualCasesComma: false)).isFalse;
      check(first == second.copyWith(autoGrowMatrix: false)).isFalse;
    });

    test('toString lists every flag', () {
      final text = MathConstructPolicy.calculator.toString();

      check(text).contains('allowChemistry: false');
      check(text).contains('allowMatrices: false');
      check(text).contains('allowPiecewise: true');
      check(text).contains('allowCommandMode: true');
      check(text).contains('allowIntervalBrackets: true');
      check(text).contains('breakOutOfScript: true');
      check(text).contains('digitExitsSuperscript: false');
      check(text).contains('completeRelations: true');
      check(text).contains('repairPaste: true');
      check(text).contains('leftRightIntoTopSlot: true');
      check(text).contains('groupDigits: true');
      check(text).contains('spaceEscapesBlock: true');
      check(text).contains('prefillSumLowerLimit: true');
      check(text).contains('visualCasesComma: true');
      check(text).contains('autoGrowMatrix: true');
      check(text).contains('maxConstructDepth: 64');
      check(text).contains('autoParenthesizeFunctions: true');
      check(text).contains('supSubsRequireOperand: true');
    });
  });

  group('allowsMatrixEnvironment', () {
    test('cases follows allowPiecewise', () {
      const calculator = MathConstructPolicy.calculator;

      check(calculator.allowsMatrixEnvironment('cases')).isTrue;
      check(calculator.allowsMatrixEnvironment('pmatrix')).isFalse;
      check(calculator.allowsMatrixEnvironment('bmatrix')).isFalse;
      check(calculator.allowsMatrixEnvironment('Vmatrix')).isFalse;
      check(calculator.allowsMatrixEnvironment('aligned')).isFalse;
      check(calculator.allowsMatrixEnvironment('matrix')).isFalse;
    });

    test('every other environment follows allowMatrices', () {
      const textOnly = MathConstructPolicy(
        allowMatrices: false,
        allowPiecewise: false,
      );

      check(textOnly.allowsMatrixEnvironment('cases')).isFalse;
      check(textOnly.allowsMatrixEnvironment('pmatrix')).isFalse;
      check(MathConstructPolicy.all.allowsMatrixEnvironment('cases')).isTrue;
      check(MathConstructPolicy.all.allowsMatrixEnvironment('pmatrix')).isTrue;
    });
  });

  group('allowsNode', () {
    test('rejects every gated node when its flag is off', () {
      const policy = MathConstructPolicy.calculator;

      check(
        policy.allowsNode(ChemistryNode(id: 'c', latex: r'\ce{H2O}')),
      ).isFalse;
      check(policy.allowsNode(TextNode(id: 't', body: MathSlot.empty))).isFalse;
      check(
        policy.allowsNode(
          MatrixNode(
            id: 'm',
            environment: 'pmatrix',
            rows: <List<MathSlot>>[
              <MathSlot>[MathSlot.empty],
            ],
          ),
        ),
      ).isFalse;
      check(policy.allowsNode(CommandBufferNode(id: 'b', buffer: 'al'))).isTrue;
    });

    test('rejects unsupported raw fallbacks for gated constructs', () {
      const policy = MathConstructPolicy.calculator;

      check(
        policy.allowsNode(RawLatexNode(id: 'r', latex: r'\ce{H2O(solid)}')),
      ).isFalse;
      check(
        policy.allowsNode(RawLatexNode(id: 'r', latex: r'\text{a $b$}')),
      ).isFalse;
      check(
        policy.allowsNode(
          RawLatexNode(id: 'r', latex: r'\begin{pmatrix}a\end{pmatrix}'),
        ),
      ).isFalse;
      for (final command in <String>['textup', 'textmd', 'emph']) {
        check(
          policy.allowsNode(
            RawLatexNode(id: 'r', latex: '\\$command{a \$b\$}'),
          ),
          because: 'raw \\$command fallback must respect allowTextNodes',
        ).isFalse;
      }
      check(
        policy.allowsNode(RawLatexNode(id: 'r', latex: r'\frac{a}{b}')),
      ).isTrue;
    });

    test('raw fallbacks cannot hide behind a star, a comment or hbox', () {
      const policy = MathConstructPolicy(
        allowMatrices: false,
        allowTextNodes: false,
      );
      for (final latex in <String>[
        r'\begin{pmatrix*}[r]1&2\end{pmatrix*}',
        '\\begin%\n{smallmatrix}1&2\\end{smallmatrix}',
        r'\hbox{abc}',
        '\\textbf%\n{abc}',
      ]) {
        check(
          policy.allowsNode(RawLatexNode(id: 'r', latex: latex)),
          because: latex,
        ).isFalse;
        check(
          MathConstructPolicy.all.allowsNode(
            RawLatexNode(id: 'r', latex: latex),
          ),
          because: latex,
        ).isTrue;
      }
    });

    test('raw environments follow matrix and piecewise flags', () {
      const calculator = MathConstructPolicy.calculator;
      final rawCases = RawLatexNode(
        id: 'r',
        latex: r'\begin{cases}a&b\end{cases}',
      );
      final rawArray = RawLatexNode(
        id: 'r',
        latex: r'\begin{array}{cc}a&b\end{array}',
      );

      check(calculator.allowsNode(rawCases)).isTrue;
      check(calculator.allowsNode(rawArray)).isFalse;
      check(
        const MathConstructPolicy(allowPiecewise: false).allowsNode(rawCases),
      ).isFalse;
      check(
        const MathConstructPolicy(
          allowMatrices: true,
          allowPiecewise: false,
        ).allowsNode(rawArray),
      ).isTrue;
    });

    test('raw fallbacks with allowed constructs stay allowed', () {
      const policy = MathConstructPolicy.calculator;

      check(
        policy.allowsNode(
          RawLatexNode(id: 'r', latex: r'\unknown{chemistry-ish}'),
        ),
      ).isTrue;
      check(
        policy.allowsNode(RawLatexNode(id: 'r', latex: r'\ce{H2O}')),
      ).isFalse;
      check(
        policy.allowsNode(
          RawLatexNode(id: 'r', latex: '\\ce %ignored\n {H2O(solid)}'),
        ),
        because: 'chemistry comments must not hide a raw fallback',
      ).isFalse;
      check(
        policy.allowsNode(
          RawLatexNode(id: 'r', latex: '\\ce%ignored\n{H2O(solid)}'),
        ),
      ).isFalse;
      check(
        MathConstructPolicy.all.allowsNode(
          RawLatexNode(id: 'r', latex: r'\ce{H2O(solid)}'),
        ),
      ).isTrue;
    });

    test('allows the cases environment under calculator', () {
      const policy = MathConstructPolicy.calculator;
      final cases = MatrixNode(
        id: 'm',
        environment: 'cases',
        rows: <List<MathSlot>>[
          <MathSlot>[MathSlot.empty, MathSlot.empty],
        ],
      );

      check(policy.allowsNode(cases)).isTrue;
      check(
        policy.allowsNode(
          SymbolNode(id: 's', value: 'x', kind: SymbolKind.variable),
        ),
      ).isTrue;
    });

    test('checks nested child slots recursively', () {
      const policy = MathConstructPolicy.calculator;
      final nested = FractionNode(
        id: 'f',
        numerator: _slot(TextNode(id: 't', body: MathSlot.empty)),
        denominator: MathSlot.empty,
      );
      final clean = FractionNode(
        id: 'f',
        numerator: _slot(
          SymbolNode(id: 's', value: 'x', kind: SymbolKind.variable),
        ),
        denominator: MathSlot.empty,
      );

      check(policy.allowsNode(nested)).isFalse;
      check(policy.allowsNode(clean)).isTrue;
      check(MathConstructPolicy.all.allowsNode(nested)).isTrue;
    });

    test('rejects a disallowed matrix nested inside a script', () {
      const policy = MathConstructPolicy.calculator;
      final script = ScriptNode(
        id: 'p',
        superscript: _slot(
          MatrixNode(
            id: 'm',
            environment: 'bmatrix',
            rows: <List<MathSlot>>[
              <MathSlot>[MathSlot.empty],
            ],
          ),
        ),
      );

      check(policy.allowsNode(script)).isFalse;
    });

    test('a command buffer node follows allowCommandMode', () {
      const noCommands = MathConstructPolicy(allowCommandMode: false);
      check(
        noCommands.allowsNode(CommandBufferNode(id: 'b', buffer: '')),
      ).isFalse;
      check(
        noCommands.allowsNode(
          SymbolNode(id: 's', value: 'x', kind: SymbolKind.variable),
        ),
      ).isTrue;
    });
  });

  group('allowsCommandName', () {
    test('filters construct-bearing names under calculator', () {
      const policy = MathConstructPolicy.calculator;

      check(policy.allowsCommandName('text')).isFalse;
      check(policy.allowsCommandName('ce')).isFalse;
      check(policy.allowsCommandName('matrix')).isFalse;
      check(policy.allowsCommandName('pmatrix')).isFalse;
      check(policy.allowsCommandName('bmatrix')).isFalse;
      check(policy.allowsCommandName('vmatrix')).isFalse;
      check(policy.allowsCommandName('Vmatrix')).isFalse;
      check(policy.allowsCommandName('aligned')).isFalse;
      check(policy.allowsCommandName('cases')).isTrue;
    });

    test('keeps ordinary symbols available', () {
      const policy = MathConstructPolicy.calculator;

      check(policy.allowsCommandName('alpha')).isTrue;
      check(policy.allowsCommandName('frac')).isTrue;
      check(policy.allowsCommandName('sqrt')).isTrue;
      check(policy.allowsCommandName('sum')).isTrue;
    });

    test('the all preset accepts every name', () {
      const policy = MathConstructPolicy.all;

      for (final name in <String>[
        'text',
        'ce',
        'cases',
        'matrix',
        'pmatrix',
        'aligned',
      ]) {
        check(policy.allowsCommandName(name)).isTrue;
      }
    });
  });
}
