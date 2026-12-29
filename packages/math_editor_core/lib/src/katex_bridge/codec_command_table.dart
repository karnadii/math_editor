// Part of the LaTeX codec library.
part of 'latex_codec.dart';

/// A LaTeX command that the codec maps to exactly one structured node.
///
/// [decodeAs] is the LaTeX handed to [LatexCodec.decode] by the catalogue
/// completeness test. It defaults to `'\$name'`; structural commands that need
/// arguments (`\frac`, `\sqrt`, `\text`) supply an empty-argument form so the
/// decoded node has empty editable slots, exactly like command-mode commit.
@immutable
final class StructuredLatexCommand {
  /// Creates a table entry for [name], optionally decoded from [decodeAs].
  const StructuredLatexCommand(this.name, {String? decodeAs})
    : decodeAs = decodeAs ?? '\\$name';

  /// The command name without its leading backslash.
  final String name;

  /// LaTeX that decodes to the node this command commits to.
  final String decodeAs;

  @override
  String toString() => 'StructuredLatexCommand($name)';
}

const List<String> _kLowerGreek = <String>[
  'alpha',
  'beta',
  'gamma',
  'delta',
  'epsilon',
  'varepsilon',
  'zeta',
  'eta',
  'theta',
  'vartheta',
  'iota',
  'kappa',
  'varkappa',
  'lambda',
  'mu',
  'nu',
  'xi',
  'omicron',
  'pi',
  'varpi',
  'rho',
  'varrho',
  'sigma',
  'varsigma',
  'tau',
  'upsilon',
  'phi',
  'varphi',
  'chi',
  'psi',
  'omega',
];

const List<String> _kUpperGreek = <String>[
  'Gamma',
  'Delta',
  'Theta',
  'Lambda',
  'Xi',
  'Pi',
  'Sigma',
  'Upsilon',
  'Phi',
  'Psi',
  'Omega',
];

const List<String> _kUpperVarGreek = <String>[
  'varGamma',
  'varDelta',
  'varTheta',
  'varLambda',
  'varXi',
  'varPi',
  'varSigma',
  'varUpsilon',
  'varPhi',
  'varPsi',
  'varOmega',
];

const List<String> _kOperators = <String>[
  'pm',
  'mp',
  'times',
  'div',
  'cdot',
  'ast',
  'star',
  'circ',
  'bullet',
  'cap',
  'cup',
  'uplus',
  'sqcap',
  'sqcup',
  'vee',
  'wedge',
  'land',
  'lor',
  'oplus',
  'otimes',
  'odot',
  'setminus',
  'smallsetminus',
  'boxplus',
  'boxminus',
  'boxtimes',
  'boxdot',
  'intercal',
  'circledast',
  'circledcirc',
  'circleddash',
  'dotplus',
  'divideontimes',
  'ltimes',
  'rtimes',
  'leftthreetimes',
  'rightthreetimes',
  'curlywedge',
  'curlyvee',
  'barwedge',
  'veebar',
  'doublebarwedge',
  'Cap',
  'Cup',
  'doublecap',
  'doublecup',
  'bigtriangleup',
  'bigtriangledown',
  'lhd',
  'rhd',
  'unlhd',
  'unrhd',
  'lessdot',
  'gtrdot',
];

const List<String> _kRelations = <String>[
  'le',
  'leq',
  'ge',
  'geq',
  'neq',
  'ne',
  'equiv',
  'approx',
  'cong',
  'sim',
  'simeq',
  'propto',
  'in',
  'notin',
  'ni',
  'subset',
  'supset',
  'subseteq',
  'supseteq',
  'nsubseteq',
  'nsupseteq',
  'nleq',
  'ngeq',
  'lnsim',
  'gnsim',
  'ncong',
  'nsim',
  'nprec',
  'nsucc',
  'npreceq',
  'nsucceq',
  'subseteqq',
  'supseteqq',
  'subsetneq',
  'supsetneq',
  'sqsubseteq',
  'sqsupseteq',
  'mid',
  'nmid',
  'parallel',
  'nparallel',
  'perp',
  'models',
  'vdash',
  'dashv',
  'nvdash',
  'nvDash',
  'nVdash',
  'nVDash',
  'Vdash',
  'vDash',
  'forall',
  'exists',
  'nexists',
  'therefore',
  'because',
  'll',
  'gg',
  'lll',
  'ggg',
  'prec',
  'succ',
  'preceq',
  'succeq',
  'precsim',
  'succsim',
  'precapprox',
  'succapprox',
  'backepsilon',
  'asymp',
  'doteq',
  'bowtie',
  'Join',
  'between',
  'pitchfork',
  'lessgtr',
  'gtrless',
  'lnapprox',
  'gnapprox',
  'lesseqgtr',
  'gtreqless',
  'lneqq',
  'gneqq',
  'vartriangle',
  'trianglelefteq',
  'trianglerighteq',
  'vartriangleleft',
  'vartriangleright',
  'blacktriangleleft',
  'blacktriangleright',
];

const List<String> _kArrows = <String>[
  'to',
  'rightarrow',
  'leftarrow',
  'leftrightarrow',
  'Rightarrow',
  'Leftarrow',
  'Leftrightarrow',
  'mapsto',
  'longmapsto',
  'longrightarrow',
  'longleftarrow',
  'longleftrightarrow',
  'uparrow',
  'downarrow',
  'updownarrow',
  'nearrow',
  'searrow',
  'swarrow',
  'nwarrow',
  'hookrightarrow',
  'hookleftarrow',
  'rightharpoonup',
  'leftrightharpoons',
  'nleftarrow',
  'nrightarrow',
  'nLeftarrow',
  'nRightarrow',
  'nleftrightarrow',
  'nLeftrightarrow',
  'looparrowleft',
  'looparrowright',
  'curvearrowleft',
  'curvearrowright',
  'circlearrowleft',
  'circlearrowright',
  'upuparrows',
  'downdownarrows',
  'multimap',
  'rightsquigarrow',
  'leftrightsquigarrow',
  'leadsto',
  'Lsh',
  'Rsh',
];

const List<String> _kMisc = <String>[
  'infty',
  'partial',
  'nabla',
  'ell',
  'hbar',
  'hslash',
  'wp',
  'Re',
  'Im',
  'aleph',
  'emptyset',
  'varnothing',
  'mho',
  'eth',
  'Finv',
  'Game',
  'complement',
  'angle',
  'measuredangle',
  'sphericalangle',
  'triangle',
  'blacktriangle',
  'blacktriangledown',
  'lozenge',
  'prime',
  'backprime',
  'ldots',
  'cdots',
  'ddots',
  'flat',
  'natural',
  'sharp',
  'clubsuit',
  'diamondsuit',
  'heartsuit',
  'spadesuit',
  'top',
  'bot',
  'surd',
  'degree',
  'checkmark',
  'bigstar',
];

const List<String> _kBigOperators = <String>[
  'sum',
  'prod',
  'coprod',
  'int',
  'iint',
  'iiint',
  'oint',
  'oiint',
  'oiiint',
  'lim',
  'sup',
  'inf',
  'max',
  'min',
  'det',
  'gcd',
  'Pr',
  'bigcup',
  'bigcap',
  'bigvee',
  'bigwedge',
  'bigoplus',
  'bigotimes',
  'bigodot',
  'bigsqcup',
  'biguplus',
];

/// Every command the codec maps to a structured node.
///
/// This is the single source of truth for the inline command catalogue. The
/// completeness test enumerates it and asserts that committing `\name` in
/// command mode yields the same node as decoding the command, so adding a
/// codec command without a catalogue entry is caught immediately.
final List<StructuredLatexCommand> kStructuredLatexCommands =
    List<StructuredLatexCommand>.unmodifiable(<StructuredLatexCommand>[
      for (final name in <List<String>>[
        _kLowerGreek,
        _kUpperGreek,
        _kUpperVarGreek,
        _kOperators,
        _kRelations,
        _kArrows,
        _kMisc,
        _kBigOperators,
        kBuiltInFunctionNames,
      ])
        for (final command in name) StructuredLatexCommand(command),
      const StructuredLatexCommand('frac', decodeAs: r'\frac{}{}'),
      const StructuredLatexCommand('sqrt', decodeAs: r'\sqrt{}'),
      const StructuredLatexCommand('text', decodeAs: r'\text{}'),
    ]);

final Map<String, StructuredLatexCommand> _kCommandsByName =
    Map<String, StructuredLatexCommand>.unmodifiable(
      <String, StructuredLatexCommand>{
        for (final command in kStructuredLatexCommands) command.name: command,
      },
    );

/// The [StructuredLatexCommand] for [name], or null when it is not in the
/// structured-command table.
StructuredLatexCommand? findStructuredLatexCommand(String name) =>
    _kCommandsByName[name];

/// A one-shot [IdGenerator] that hands out [first] once, then emits unused
/// fallback ids for any nested nodes the decoder creates.
final class _FirstIdGenerator extends IdGenerator {
  _FirstIdGenerator(this.first);

  final String first;
  int _count = 0;

  @override
  String next() {
    if (_count++ == 0) return first;
    return 'structured-${_count - 1}';
  }
}

/// Builds the node that command mode commits for [name], using [id] for the
/// outer node. Returns null when [name] is not a structured command.
///
/// The node is produced by decoding the command's canonical sample, so a
/// catalogue entry can never drift from what the codec decodes.
MathNode? buildStructuredLatexNode(String name, String id) {
  final command = _kCommandsByName[name];
  if (command == null) return null;
  final children = LatexCodec.decode(
    command.decodeAs,
    ids: _FirstIdGenerator(id),
  ).root.children;
  if (children.length != 1) {
    throw StateError('Command $name did not decode to one node');
  }
  return children.single;
}
