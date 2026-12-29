/// Characterization snapshot of the LaTeX decoder.
///
/// Pins the decoded document structure (node types and their scalar fields,
/// recursively) and the re-encoded LaTeX for a broad corpus. It exists so a
/// pure-refactor change to `codec_decoder.dart` can be proven behaviour
/// preserving: the snapshot was generated from the pre-split code and must not
/// change. Regenerate only for an intentional behaviour change:
///
/// ```sh
/// UPDATE_CHARACTERIZATION=1 dart test test/katex_bridge/codec_decoder_characterization_test.dart
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show FutureMathNode;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import 'codec_corpus.dart';

const _goldenPath = 'test/fixtures/codec_decoder_characterization.golden.txt';

/// Hand-picked sources covering every `_decodeNode` family and fallback.
const _curated = <String>[
  // Symbols and operators.
  r'x+y',
  r'a=b',
  r'\alpha+\beta',
  r'\mathbb{R}',
  r'\sin x',
  r'\operatorname{sgn}(x)',
  r'\operatorname*{argmax}_x',
  r'\lim_{x\to0}',
  r'\sum_{i=1}^n i',
  r'\prod_i^n',
  r'\int_0^1 x\,dx',
  r'\mathop{foo}_x',
  // Scripts and primes.
  r'x^2',
  r'x_i',
  r'x_a^b',
  r'x_{a_b^c}^d',
  r"f'",
  r"f''",
  r"f'''",
  r"f'^2",
  r"x'^{\alpha}",
  r'x^{\prime\alpha}',
  r'{}^2',
  r'^2',
  r'_i',
  r'x_{x_a^b}^c',
  r'x_{\sin x}^{\frac{}{}}',
  // Fractions and radicals.
  r'\frac{a}{b}',
  r'\frac{}{}',
  r'\frac{1}{2}^3',
  r'\sqrt{x}',
  r'\sqrt[3]{x}',
  r'\sqrt[n]{x}',
  r'\frac{\sqrt{x^2+1}}{2}',
  // Delimiters.
  r'\left(x\right)',
  r'\left\{x\middle|y\right\}',
  r'\left(\frac{a}{b}\right)',
  r'\left|x\right|',
  // Matrices and environments.
  r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
  r'\begin{bmatrix}1&0\\0&1\end{bmatrix}',
  r'\begin{cases}x&x>0\\-x&x\le0\end{cases}',
  r'\begin{matrix}1&2\\3&4\end{matrix}',
  r'\begin{aligned}a&=b\end{aligned}',
  r'\left(\begin{matrix}a\\b\end{matrix}\right)',
  r'\begin{pmatrix}\end{pmatrix}',
  r'\begin{pmatrix}a\\b\end{pmatrix}^T',
  // Text and styling.
  r'\text{hello}',
  r'\text{a $x$ b}',
  r'\text{\text{inner}}',
  r'\textbf{bold}',
  r'\mathrm{d}x',
  r'\mathbf{x}',
  r'\mathit{\Gamma}',
  r'\color{red}{x}',
  r'\textcolor{red}{x}',
  r'\displaystyle x',
  r'\overline{AB}',
  r'\hat{x}',
  r'\vec{v}',
  r'\underbrace{x}_{y}',
  r'\boxed{x}',
  r'\text{中文}',
  r'\hbox{raw}',
  // Raw fallbacks and verbatim constructs.
  r'\verb|x|',
  r'\href{https://example.com}{x}',
  r'\phantom{x}',
  r'\hspace{1em}',
  r'\rule{1em}{1pt}',
  r'\xrightarrow{x}',
  r'\not=',
  r'\gdef\t{1}',
  r'\tag{1}',
  r'\includegraphics{x}',
  r'\raisebox{1pt}{x}',
  r'\vcenter{x}',
  r'\@cdots',
  r'\dots',
  r'\cdots',
  r'\vdots',
  r'\ddots',
  r'a\dots b',
  r'\dots!',
  r'\dots\int',
  // Chemistry.
  r'\ce{H2O}',
  r'\ce{2H2 + O2 -> 2H2O}',
  r'\ce{CO2}',
  // Comments.
  'a % comment\nb',
  r'\%',
  r'a\\% comment',
  // Malformed input (documented failure mode).
  '{',
  '}',
  r'\frac',
  r'\unknowncommand',
  '&',
  '#',
  '%',
];

List<String> _corpus() => <String>[
  ..._curated,
  ...textbook,
  ...reviewInputs,
  ...commentAndDotsInputs,
  ...b1B2Repros,
  ...wrapperFamily(),
  ...commentTailFamily(),
];

String _quote(String value) => jsonEncode(value);

/// A compact, id-free structural description of [node] and its slots.
String _describeNode(MathNode node) {
  final head = switch (node) {
    FutureMathNode() => throw StateError('Unknown node'),
    SymbolNode(:final value, :final kind) =>
      'Symbol(${_quote(value)},${kind.name})',
    FractionNode() => 'Fraction',
    RadicalNode(:final index) => 'Radical(index:${index != null})',
    ScriptNode(:final explicitBase, :final explicitPrimeGroup) =>
      'Script(base:$explicitBase,prime:$explicitPrimeGroup)',
    DelimiterNode(:final left, :final right) =>
      'Delimiter(${_quote(left)},${_quote(right)})',
    BigOpNode(:final operator, :final limits) =>
      'BigOp(${_quote(operator)},${limits ?? '-'})',
    FunctionNode(:final name) => 'Function(${_quote(name)})',
    TextNode() => 'Text',
    MatrixNode(:final environment) => 'Matrix(${_quote(environment)})',
    CommandBufferNode(:final buffer) => 'CommandBuffer(${_quote(buffer)})',
    RawLatexNode(:final latex) => 'Raw(${_quote(latex)})',
    ChemistryNode(:final latex) => 'Chemistry(${_quote(latex)})',
  };
  final slots = <String>[
    for (final slot in node.slots)
      '[${slot.children.map(_describeNode).join(',')}]',
  ];
  return slots.isEmpty ? head : '$head${slots.join()}';
}

String _snapshot() {
  final buffer = StringBuffer();
  for (final source in _corpus()) {
    buffer.write(_quote(source));
    buffer.write('\t');
    try {
      final document = LatexCodec.decode(source);
      buffer
        ..write(_quote(LatexCodec.encode(document)))
        ..write('\t')
        ..writeAll(document.root.children.map(_describeNode), ',');
    } on LatexDecodeException {
      buffer.write('THROWS');
    }
    buffer.write('\n');
  }
  return buffer.toString();
}

void main() {
  test('decoder output matches the characterization snapshot', () {
    final actual = _snapshot();
    final golden = File(_goldenPath);
    if (Platform.environment['UPDATE_CHARACTERIZATION'] == '1') {
      golden.writeAsStringSync(actual);
      return;
    }
    check(golden.existsSync(), because: 'golden file at $_goldenPath').isTrue;
    final expectedLines = golden.readAsStringSync().split('\n');
    final actualLines = actual.split('\n');
    for (var i = 0; i < expectedLines.length && i < actualLines.length; i++) {
      if (expectedLines[i] != actualLines[i]) {
        fail(
          'first mismatch at line ${i + 1}:\n'
          'expected: ${expectedLines[i]}\n'
          'actual:   ${actualLines[i]}',
        );
      }
    }
    check(actualLines.length).equals(expectedLines.length);
  });
}
