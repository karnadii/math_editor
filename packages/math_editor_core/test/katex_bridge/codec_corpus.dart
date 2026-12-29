import 'dart:math';

const corpusAtoms = <String>[
  "'",
  "''",
  "'''",
  '^2',
  '_i',
  '^{x_y}',
  '_{x^y}',
  '_{x_a^b}^c',
  r'^{\frac{}{}}',
  'x',
  'f',
  '+',
  '=',
  '(',
  ')',
  '{}',
  '{ab}',
  r'\dots',
  r'\dotsb',
  r'\dotsi',
  r'\cdots',
  r'\ddots',
  r'\ldots',
  r'\mathellipsis',
  '…',
  '⋯',
  '⋱',
  r'\vdots',
  r'\left(',
  r'\right)',
  r'\left\langle',
  r'\right\rangle',
  r'\middle|',
  r'\frac{}{}',
  r'\sqrt{}',
  r'\operatorname{sgn}',
  r'\xrightarrow{x}',
  r'\ln',
  r'\sin x',
  r'\sum',
  r'\begin{pmatrix}\end{pmatrix}',
  r'\begin{cases}a\end{cases}',
  r'\ ',
  ',',
  r'\phantom{ZZMEB:Rzzzz}',
  r'\phantom{ZZMEB:B-001}',
  r'\@cdots',
  '%',
  '&',
  '#',
  '{',
  '}',
];

/// Dots and prime inputs that are always part of the corpus.
const reviewInputs = <String>[
  r'\dots',
  '{}x',
  r'\sin x{}',
  r'y{ab}',
  r'x{ab}',
  r'\dots\frac{a}{b}',
  r'\dots\sqrt{x}f',
  r'\dots\begin{pmatrix}a&b\\c&d\end{pmatrix}',
  r'x\dots',
  r'=\dots',
  r'\ln\dots',
  r'\lim_{x\to0}+{ab}^2\sin x^2',
  r'\sin x\sqrt{x}_i^{\frac{}{}}',
  r'\dotsb',
  r'\dotsi',
  r'\dots,\cdots,\vdots',
  r'a\cdots b\vdots c',
  r'a_1,a_2,\cdots,a_n',
  r'x_{x_a^b}^c',
  r'x_{\sin x}^{\frac{}{}}',
  r'\operatorname{sgn}\xrightarrow{x}\ln 2',
  r'\begin{pmatrix}\end{pmatrix}',
  r'\begin{cases}\end{cases}',
  r'\begin{bmatrix}\end{bmatrix}',
  r'\begin{matrix}\end{matrix}',
  "y''+y=0",
  "y''+y'+y=0",
  "f''(x)",
  "f'''(x)",
  "u'v+uv'",
  "a'b'c'",
  "f'(x)+f''(x)",
  "f(x)=x^2,\\ f'(x)=2x,\\ f''(x)=2",
  r'{ab}^2',
  "q\\vdots'''",
  r'\left\{x\,\middle\|\,x>0\right\}',
  // `\\dots` before `!` and before an integral.
  r'\dots!',
  r'\dots!x',
  r'\dots!\ln',
  r'\dots!\frac{a}{b}',
  r'\dots!!\ln',
  r'x\dots!y',
  r'x\dots!\ln',
  r'\dots\int',
  r'\dots\oint x',
  r'\dotsx',
];

/// `%` comment tails. KaTeX ignores a `%` comment, so a comment tail must not
/// change whether a lowered document has KaTeX-equal dimensions.
const commentTailRepros = <String>[
  'a+%',
  r'\ldots+%',
  r'\dots+%',
  'a%',
  r'\ldots%',
  r'\dots%',
  'x+%',
  r'\frac{a}{b}+%',
  'a+%b',
  r'\ldots+%b',
  r'\dots+%b',
  'a+%+',
  r'a+\ldots+%',
];

/// Comments with whitespace, and unsupported wrappers.
///
/// A KaTeX-ignored `%` comment tail with surrounding whitespace must not
/// collapse the document. An unsupported wrapper with siblings must stay
/// one construct instead of splitting into unbalanced raw fragments.
const b1B2Repros = <String>[
  ' g % a ',
  ' 2 % comment ',
  ' a % x+y ',
  r' \text{x y} % a ',
  r' \ldots % \dots ',
  r' f_{i}^{n} % \dots ',
  r'x+\mathrm{b^{2}}',
  r'x+\hat{\overline{\partial}}',
  r'x+\vec{\frac{a}{b}}',
  r'2\pm\overline{n}-\mathrm{b^{2}}',
  r"a=2=\mathrm{\infty'''}\le\beta",
  r' {b}\times\mathrm{\sqrt{\cdots}} ',
  r'\text{\text{hello world}}',
  r'\cdots % comment',
  r'\text{\dots}',
];

/// Unsupported wrappers with and without siblings, plus whitespace-wrapped
/// comment tails.
List<String> wrapperFamily() => <String>[
  for (final left in <String>['', 'x+', r'2\pm', r'a=2=', r' {b}\times'])
    for (final wrapper in <String>[
      r'\mathrm{b^{2}}',
      r'\hat{\overline{\partial}}',
      r'\vec{\frac{a}{b}}',
      r'\mathrm{\sqrt{\cdots}}',
      r"\mathrm{\infty'''}",
      r'\text{\text{hello world}}',
      r'\text{\dots}',
    ])
      '$left$wrapper',
  for (final base in <String>[
    ' g ',
    ' 2 ',
    ' a ',
    r' \text{x y} ',
    r' \ldots ',
    r' f_{i}^{n} ',
  ])
    for (final tail in <String>[r'% a ', r'% comment ', r'% x+y ', r'% \dots '])
      '$base$tail',
];

/// Escaped/doubled-backslash `%` comments,
/// the context-sensitive `\dots` family, and prime runs including nested
/// fractions and matrix cells.
const commentAndDotsInputs = <String>[
  r'\%',
  r'a\\% comment',
  'a\\\\% comment\nb',
  r'x%',
  '% leading comment',
  'a\\\\% comment\nb+c',
  r'\dots_{}',
  r'\begin{pmatrix}\dots_{}\end{pmatrix}',
  r'\dots',
  r'\ldots',
  r'\cdots',
  r'\vdots',
  r'\ddots',
  r'a\dots b',
  r'a\ldots b',
  r'a\cdots b',
  r'\dots,x',
  r'\dots^2',
  r"x'''",
  r"\frac{x'''}{\beta}",
  r"\frac{\frac{x'''}{\beta}}{\pi^{}}",
  r"\begin{pmatrix}x'''&y\end{pmatrix}",
  r'\prime',
  r'\pi^{}',
  r'\sum_{}^{}',
];

/// Generated prime/dots shapes for the comparison.
List<String> primeAndDotsInputs() => <String>[
  for (final base in <String>['x', 'f', r'\alpha', r'\frac{a}{b}'])
    for (final prime in <String>["'", "''", "'''"]) '$base$prime',
  for (final dots in <String>[r'\dots', r'\ldots', r'\cdots', r'\ddots'])
    for (final suffix in <String>['', '_{}', '^{}', ',x', '^2']) '$dots$suffix',
];

/// A generated family of `%` comment tails over varied bases.
List<String> commentTailFamily() => <String>[
  for (final base in <String>[
    'a',
    'x',
    '+',
    r'\ldots',
    r'\dots',
    r'\cdots',
    r'\frac{a}{b}',
    r'\sum',
    r'\int',
    r'\sin x',
    "y'",
  ])
    for (final tail in <String>['%', '+%', '%b', '+%b', '%%', r'+%\ldots'])
      '$base$tail',
];

const textbook = <String>[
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

/// Ellipsis commands swept by [comparisonCorpus].
const ellipsisCommands = <String>[
  r'\dots',
  r'\ldots',
  r'\cdots',
  r'\dotsb',
  r'\dotsi',
  r'\ddots',
  r'\vdots',
  '…',
  '⋯',
];

/// Tokens placed after each of [ellipsisCommands]: all printable ASCII
/// characters plus spacing, bin/rel, integral and ord commands.
List<String> ellipsisFollowers() => <String>[
  for (var c = 0x20; c <= 0x7E; c++) String.fromCharCode(c),
  r'\!',
  r'\,',
  r'\;',
  r'\:',
  r'\quad',
  r'\le',
  r'\ne',
  r'\times',
  r'\cdot',
  r'\pm',
  r'\in',
  r'\to',
  r'\not=',
  r'\int',
  r'\iint',
  r'\oint',
  r'\ln',
  r'\alpha',
  r'\frac{a}{b}',
  r'\sum',
  r'\rightarrow',
  '!!',
  r'!\ln',
  r'!\frac{a}{b}',
  '!x',
];

/// The deterministic comparison corpus. The generated prefix uses a fixed
/// seed, so the recorded fixture stays valid.
List<String> comparisonCorpus() {
  final random = Random(1301);
  final corpus = <String>[];
  for (var i = 0; i < 2000; i++) {
    final length = 1 + random.nextInt(6);
    final buffer = StringBuffer();
    for (var j = 0; j < length; j++) {
      if (random.nextInt(6) == 0) {
        buffer.write(String.fromCharCode(0x20 + random.nextInt(95)));
      } else {
        buffer.write(corpusAtoms[random.nextInt(corpusAtoms.length)]);
      }
    }
    corpus.add(buffer.toString());
  }
  corpus.addAll(reviewInputs);
  corpus.addAll(commentTailRepros);
  corpus.addAll(commentTailFamily());
  corpus.addAll(b1B2Repros);
  corpus.addAll(wrapperFamily());
  corpus.addAll(commentAndDotsInputs);
  corpus.addAll(primeAndDotsInputs());
  corpus.addAll(textbook);
  // Prime × ellipsis × nested-script cross products.
  for (final base in <String>[
    'x',
    'f',
    r'\alpha',
    r'\sum',
    r'\sin x',
    '{ab}',
  ]) {
    for (final prime in <String>["'", "''", "'''"]) {
      for (final tail in <String>['', ' x', '+y', r'\cdots z', '_i', '^2']) {
        corpus.add('$base$prime$tail');
      }
    }
  }
  // Every ellipsis command × every printable ASCII follower (and common
  // spacing, bin/rel, integral and ord commands) in three templates. The
  // `\dots` macro resolves its glyph from the following token, so this
  // covers each context it distinguishes.
  for (final dots in ellipsisCommands) {
    for (final follower in ellipsisFollowers()) {
      corpus
        ..add('$dots$follower')
        ..add('$dots$follower\\ln')
        ..add('x$dots${follower}y');
    }
  }
  for (final dots in <String>[r'\dots', r'\cdots', r'\ldots', r'\dotsb']) {
    for (final frame in <String>[r'a$b', r'$b a', r'x_1+$+x_n']) {
      corpus.add(frame.replaceAll(r'$', dots));
    }
  }
  return corpus;
}
