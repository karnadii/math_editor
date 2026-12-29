/// Textbook corpus: whole-document raw collapse rate must be zero.
///
/// `\middle` is the one construct the fork renders verbatim; those formulas
/// are listed separately and may stay as a single raw atom.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

const _textbook = <String>[
  r'x^2+y^2=z^2',
  r'a^2+b^2=c^2',
  r'E=mc^2',
  r'F=ma',
  r'PV=nRT',
  r'\frac{-b\pm\sqrt{b^2-4ac}}{2a}',
  r'\sum_{i=1}^n i=\frac{n(n+1)}{2}',
  r'\sum_{k=0}^n\binom{n}{k}=2^n',
  r'\prod_{i=1}^n i=n!',
  r'\lim_{x\to0}\frac{\sin x}{x}=1',
  r'\lim_{n\to\infty}\left(1+\frac{1}{n}\right)^n=e',
  r'\int_0^1 x^2\,dx=\frac{1}{3}',
  r'\int_{-\infty}^{\infty}e^{-x^2}dx=\sqrt{\pi}',
  r'\frac{d}{dx}x^n=nx^{n-1}',
  r'\frac{\partial f}{\partial x}+\frac{\partial f}{\partial y}=0',
  r'\nabla\cdot\mathbf{E}=\frac{\rho}{\varepsilon_0}',
  r'\nabla\times\mathbf{B}=\mu_0\mathbf{J}',
  r'\oint_C \mathbf{F}\cdot d\mathbf{r}=0',
  r'\iint_D f(x,y)\,dA',
  r'\iiint_V \rho\,dV',
  r'\log_a b=\frac{\ln b}{\ln a}',
  r'\ln(ab)=\ln a+\ln b',
  r'e^{i\pi}+1=0',
  r'\sin^2 x+\cos^2 x=1',
  r'\tan x=\frac{\sin x}{\cos x}',
  r'\arcsin x+\arccos x=\frac{\pi}{2}',
  r'\binom{n}{k}=\frac{n!}{k!(n-k)!}',
  r'\sqrt[n]{x}=x^{1/n}',
  r'\left|x\right|=\max(x,-x)',
  r'\left(\frac{a}{b}\right)^n=\frac{a^n}{b^n}',
  r'\left[x\right] \le x < \left[x\right]+1',
  r'\lfloor x\rfloor\le x\le\lceil x\rceil',
  r'a_1,a_2,\ldots,a_n',
  r'1+2+\cdots+n',
  r'\ldots,\cdots,\vdots',
  r'a\cdots b\vdots c',
  "y''+y=0",
  "y''+y'+y=0",
  r"f'(x)=\lim_{h\to0}\frac{f(x+h)-f(x)}{h}",
  "f''(x)>0",
  "f'''(x)=0",
  "u'v+uv'",
  "a'b'c'",
  "f'(x)+f''(x)",
  "f(x)=x^2,\\ f'(x)=2x,\\ f''(x)=2",
  r'x_{a^b}^c',
  r'x_{x_a^b}^c',
  r'x_{\sin x}^{\frac{}{}}',
  r'\int_{a_1}^{b_2}f',
  r'\sum_{i,j=1}^n a_{ij}x_i x_j',
  r'\frac{\alpha+\beta}{2}',
  r'\operatorname{sgn}\xrightarrow{x}\ln 2',
  r'\mathbb{R}\subset\mathbb{C}',
  r'\forall x\in\mathbb{R},\ x^2\ge0',
  r'\exists n\in\mathbb{N}: n>100',
  r'A\cap B\subseteq A\cup B',
  r'\overline{A\cup B}=\overline{A}\cup\overline{B}',
  r'f:A\to B',
  r'g\circ f=g(f(x))',
  r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
  r'\begin{bmatrix}1&0\\0&1\end{bmatrix}',
  r'\begin{pmatrix}a\\b\end{pmatrix}^T',
  r'\begin{cases}x&x>0\\-x&x\le0\end{cases}',
  r'\begin{matrix}1&2&3\\4&5&6\end{matrix}',
  r'\left(\begin{matrix}a\\b\end{matrix}\right)^{-1}',
  r'\sum_{k=1}^{\infty}\frac{1}{k^2}=\frac{\pi^2}{6}',
  r'\sqrt{\frac{a}{b}}+\sqrt[3]{x}',
  r'\frac{1}{\sqrt{2\pi}}e^{-\frac{x^2}{2}}',
  r'\left\{x\mid x>0\right\}',
  r'\operatorname{tr}(AB)=\operatorname{tr}(BA)',
  r'\det(A B)=\det(A)\det(B)',
  r'x^n+y^n=z^n\quad(n>2)',
];

/// Constructs KaTeX can parse but the fork deliberately keeps verbatim.
const _verbatimOnly = <String>[
  r'\left\{x\,\middle\|\,x>0\right\}',
  r'\left\langle x\,\middle|\,y\right\rangle',
];

bool _isWholeDocumentRaw(MathDocument document) {
  final children = document.root.children;
  return children.length == 1 && children.single is RawLatexNode;
}

void main() {
  test('textbook corpus has at least 60 formulas', () {
    check(_textbook.length, because: 'textbook corpus size').isGreaterThan(59);
  });

  group('textbook corpus has zero whole-document raw collapse', () {
    for (final source in _textbook) {
      test('structured: $source', () {
        final document = LatexCodec.decode(source);
        check(
          _isWholeDocumentRaw(document),
          because: 'whole-document raw collapse for $source',
        ).isFalse;
        final encoded = LatexCodec.encode(document);
        check(
          LatexCodec.encode(LatexCodec.decode(encoded)),
          because: 'round-trip idempotence for $source',
        ).equals(encoded);
      });
    }
  });

  group('verbatim-only constructs are listed explicitly', () {
    for (final source in _verbatimOnly) {
      test('decodes without throwing: $source', () {
        final document = LatexCodec.decode(source);
        final encoded = LatexCodec.encode(document);
        check(
          LatexCodec.encode(LatexCodec.decode(encoded)),
          because: 'round-trip idempotence for $source',
        ).equals(encoded);
      });
    }
  });
}
