import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

const _matrix = r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}';

/// [0] source spelling, [1] canonical encoded spelling, [2] expected top-level
/// node types, [3] index of the raw matrix node.
const _norms = <List<dynamic>>[
  <dynamic>[
    "f'",
    "f'",
    <String>['SymbolNode', 'ScriptNode', 'RawLatexNode'],
    2,
  ],
  <dynamic>[
    r'\ne',
    r'\neq',
    <String>['SymbolNode', 'RawLatexNode'],
    1,
  ],
  <dynamic>[
    r'\text{a b}',
    r'\text{a\ b}',
    <String>['TextNode', 'RawLatexNode'],
    1,
  ],
];

/// Mirrors the codec's canonical token sequence (with a word boundary on
/// `\ne` so an already-canonical `\neq` is not rewritten again).
List<String> _canonical(String text) {
  final normalized = text
      .replaceAll(r'\ ', '\u0001')
      .replaceAllMapped(
        RegExp(r'\\text\{([^{}]*)\}'),
        (m) => '\\text{${m[1]!.replaceAll(' ', '\u0001')}}',
      )
      .replaceAll(r'\@', r'\')
      .replaceAllMapped(RegExp(r"'(?![A-Za-z])"), (_) => r'^{\prime}')
      .replaceAll('~', r'\nobreakspace')
      .replaceAllMapped(RegExp(r'\\ne(?![A-Za-z])'), (_) => r'\neq')
      .replaceAll(RegExp(r'\s'), '')
      .replaceAll('{', '')
      .replaceAll('}', '');
  final tokens = <String>[];
  final buffer = StringBuffer();
  void flush() {
    if (buffer.isNotEmpty) {
      tokens.add(buffer.toString());
      buffer.clear();
    }
  }

  for (var i = 0; i < normalized.length; i++) {
    final char = normalized[i];
    if (char == '\u0001') {
      flush();
      tokens.add(' ');
    } else if (char == r'\') {
      flush();
      buffer.write(char);
      i++;
      if (i < normalized.length &&
          ((normalized.codeUnitAt(i) >= 0x41 &&
                  normalized.codeUnitAt(i) <= 0x5A) ||
              (normalized.codeUnitAt(i) >= 0x61 &&
                  normalized.codeUnitAt(i) <= 0x7A))) {
        buffer.write(normalized[i]);
        while (i + 1 < normalized.length &&
            ((normalized.codeUnitAt(i + 1) >= 0x41 &&
                    normalized.codeUnitAt(i + 1) <= 0x5A) ||
                (normalized.codeUnitAt(i + 1) >= 0x61 &&
                    normalized.codeUnitAt(i + 1) <= 0x7A))) {
          i++;
          buffer.write(normalized[i]);
        }
      }
      tokens.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(char);
    }
  }
  flush();
  return tokens;
}

void _check(
  String source,
  String encoded,
  List<String> types,
  int rawIndex, {
  String? rawLatex,
}) {
  final document = LatexCodec.decode(source);
  final children = document.root.children;
  check(
    children.map((n) => n.runtimeType.toString()).toList(),
    because: 'node types: $source',
  ).deepEquals(types);
  check(children[rawIndex]).isA<RawLatexNode>();
  if (rawLatex != null) {
    check((children[rawIndex] as RawLatexNode).latex).equals(rawLatex);
  }
  check(
    LatexCodec.encode(document),
    because: 'canonical encode: $source',
  ).equals(encoded);
  check(
    _canonical(encoded),
    because: 'canonical tokens: $source',
  ).deepEquals(_canonical(source));
  check(
    children.length == 1 && children.single is RawLatexNode,
    because: 'no whole-document collapse: $source',
  ).isFalse;
}

void main() {
  const constructs = <String>[
    r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}',
    r'\begin{bmatrix}a\\[2pt]b\end{bmatrix}',
    r'\begin{cases}a\\[2pt]b\end{cases}',
    r'\left(\begin{matrix}a\\[2pt]b\end{matrix}\right)',
    r'\begin{aligned}a\\[2pt]b\end{aligned}',
    r'\begin{pmatrix}a\\[4pt]b\\[2pt]c\end{pmatrix}',
    r'\frac{c}{d}',
    r'\sqrt{x}',
    r'\left(y\right)',
    r'\sum_i^n',
    r'\alpha',
    r'\mathbb{R}^n',
  ];

  group('three displayed pairs', () {
    for (final norm in _norms) {
      test('${norm[0]}$_matrix', () {
        _check(
          '${norm[0]}$_matrix',
          '${norm[1]}$_matrix',
          norm[2] as List<String>,
          norm[3] as int,
          rawLatex: _matrix,
        );
      });
    }
  });

  group('36-pair normalisation x construct matrix', () {
    for (final norm in _norms) {
      for (final construct in constructs) {
        final source = '${norm[0]}$construct';
        final isMatrix = construct.contains(r'\\');
        test(source, () {
          final document = LatexCodec.decode(source);
          final encoded = LatexCodec.encode(document);
          check(
            encoded,
            because: 'canonical encode: $source',
          ).equals('${norm[1]}$construct');
          check(
            _canonical(encoded),
            because: 'canonical tokens: $source',
          ).deepEquals(_canonical(source));
          check(
            document.root.children.length > 1,
            because: 'structured siblings survive: $source',
          ).isTrue;
          if (isMatrix) {
            final rawIndex = norm[3] as int;
            check(document.root.children[rawIndex]).isA<RawLatexNode>();
            check(
              (document.root.children[rawIndex] as RawLatexNode).latex,
            ).equals(construct);
          }
        });
      }
    }
  });

  group('canonical spellings stay structured', () {
    for (final canonical in <String>["f'", r'\neq', r'\text{a\ b}']) {
      test(canonical + _matrix, () {
        final document = LatexCodec.decode('$canonical$_matrix');
        check(document.root.children.last).isA<RawLatexNode>();
        check(LatexCodec.encode(document)).equals('$canonical$_matrix');
      });
    }
  });
}
