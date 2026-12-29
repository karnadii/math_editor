import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void _checkStructured(String source) {
  final document = LatexCodec.decode(source);
  // The safety net may degrade a genuinely unsupported sub-construct, but it
  // must never collapse the whole document into one verbatim raw atom.
  final wholeRaw =
      document.root.children.length == 1 &&
      document.root.children.single is RawLatexNode &&
      (document.root.children.single as RawLatexNode).latex == source;
  check(
    wholeRaw,
    because: 'everyday input must stay editable: $source',
  ).isFalse;
}

/// Order-preserving canonical token sequence: the encoder's documented
/// rewrites applied to both sides before comparison.
List<String> canonicalTokens(String text) {
  final normalized = text
      .replaceAllMapped(RegExp(r'\\ '), (_) => ' ')
      .replaceAllMapped(RegExp(r"'(?![A-Za-z])"), (_) => r'^{\prime}')
      .replaceAll(r'\ne', r'\neq')
      .replaceAll('~', r'\nobreakspace')
      .replaceAll(r'\@cdots', r'\cdots');
  final tokens = <String>[];
  final buffer = StringBuffer();
  for (var i = 0; i < normalized.length; i++) {
    final c = normalized[i];
    if (c == r'\') {
      if (buffer.isNotEmpty) {
        tokens.add(buffer.toString());
        buffer.clear();
      }
      buffer.write(c);
      i++;
      if (i < normalized.length) buffer.write(normalized[i]);
      while (i + 1 < normalized.length &&
          _isLetter(normalized.codeUnitAt(i + 1))) {
        i++;
        buffer.write(normalized[i]);
      }
      tokens.add(buffer.toString());
      buffer.clear();
    } else if (c == '{' || c == '}') {
      if (buffer.isNotEmpty) {
        tokens.add(buffer.toString());
        buffer.clear();
      }
    } else if (_isSpace(c)) {
      if (buffer.isNotEmpty) {
        tokens.add(buffer.toString());
        buffer.clear();
      }
      tokens.add(' ');
    } else {
      buffer.write(c);
    }
  }
  if (buffer.isNotEmpty) tokens.add(buffer.toString());
  return tokens;
}

bool _isLetter(int c) => (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
bool _isSpace(String c) => c == ' ' || c == '\t' || c == '\n';

String boxSignature(BoxNode box) {
  final out = StringBuffer();
  void visit(BoxNode node, int depth) {
    if (depth > 24) return;
    out.write('(');
    switch (node) {
      case GlyphNode(:final text, :final font, :final size):
        out.write(
          'G:${text.codeUnits.join(',')}|${font.fontName}|${size.toStringAsFixed(3)}',
        );
      case HBoxNode(:final children):
      case SpanNode(:final children):
        out.write('H');
        for (final c in children) {
          visit(c, depth + 1);
        }
      case VListNode(:final positions):
        out.write('V');
        for (final p in positions) {
          out.write('@${p.shift.toStringAsFixed(3)}');
          visit(p.box, depth + 1);
        }
      case EncloseNode(:final child):
        out.write('E');
        visit(child, depth + 1);
      case KernNode(:final width):
        out.write('K:${width.toStringAsFixed(3)}');
      case RuleNode():
        out.write('R');
      case SvgPathNode():
        out.write('P');
      case ImageNode():
        out.write('I');
      case TextRunNode(:final text):
        out.write('T($text)');
      case _:
        break;
    }
    out.write(')');
  }

  visit(box, 0);
  return out.toString();
}

void main() {
  group('realistic inputs stay structured', () {
    const realistic = <String>[
      r'\text{hello world}',
      r'\text{a b}',
      r'\text{if } x>0,\ \text{then } y',
      r"f'(x)",
      r"f'(x)=\lim_{h\to0}\frac{f(x+h)-f(x)}{h}",
      r'a\text{ b}c',
      r'x+\text{ and }',
      r'\left(1 \text{ and }\right)^2 +y',
      r'\not={\alpha}^{a+b}',
      r'\frac{-b\pm\sqrt{b^2-4ac}}{2a}',
      r'\int_0^1 x^2\,dx',
      r'\sum_{i=1}^{n} i^2',
      r'\begin{cases}x&x\ge 0\\-x&x<0\end{cases}',
      r'\begin{aligned}a&=b\\c&=d\end{aligned}',
      r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
    ];
    for (final source in realistic) {
      test('structured: $source', () {
        _checkStructured(source);
      });
    }
  });

  group('permutations are detected by canonical tokens', () {
    const pairs = <List<String>>[
      <String>[r'\frac{1}{2}', r'\frac{2}{1}'],
      <String>['1+2', '2+1'],
      <String>[r'x^{1}_{2}', r'x^{2}_{1}'],
      <String>[r'\sum_{1}^{2}', r'\sum_{2}^{1}'],
      <String>[
        r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
        r'\begin{pmatrix}3&4\\1&2\end{pmatrix}',
      ],
    ];
    for (final pair in pairs) {
      test('distinct: ${pair[0]} vs ${pair[1]}', () {
        check(canonicalTokens(pair[0]) == canonicalTokens(pair[1])).isFalse;
        check(
          boxSignature(renderToBox(pair[0])) ==
              boxSignature(renderToBox(pair[1])),
        ).isFalse;
      });
    }
  });
}
