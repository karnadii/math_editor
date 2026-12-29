/// The pure repair rules behind [MathPasteRepair.apply].
///
/// A part of `math_paste_normalizer.dart` so the engine can reuse the paste
/// helpers ([_matchingBrace], [_isEscaped]) without widening the public API.
part of 'math_paste_normalizer.dart';

// ---------------------------------------------------------------------------

/// Repairs one expression, appending every change to [repairs].
String _repairExpression(
  String source,
  int expressionIndex,
  List<MathPasteRepair> repairs,
) {
  var value = _repairDoubledBackslashes(source, expressionIndex, repairs);
  value = _repairTextRuns(value, expressionIndex, repairs);
  value = _repairDigits(value, expressionIndex, repairs);
  value = _repairUnicodeMath(value, expressionIndex, repairs);
  return _balanceBraces(value, expressionIndex, repairs);
}

void _recordRepair(
  List<MathPasteRepair> repairs,
  MathPasteRepairKind kind,
  int expressionIndex,
  String before,
  String after,
) {
  repairs.add(
    MathPasteRepair(
      kind: kind,
      before: before,
      after: after,
      expressionIndex: expressionIndex,
    ),
  );
}

/// Whether strict decode accepts [source].
///
/// This is the documented one-way codec port: brace balancing must not run
/// before the decode that failed.
bool _decodesStrictly(String source) {
  try {
    LatexCodec.decode(source);
    return true;
  } catch (_) {
    // A decode failure (documented or a codec bug) is exactly the signal
    // brace balancing needs; the paste fallback handles the rest.
    return false;
  }
}

// --- Doubled backslashes ----------------------------------------------------

/// Marks every index that a `\\` at that position would read as a row
/// separator, i.e. that lies inside a `\begin{…}`/`\end{…}` environment.
///
/// The `\begin`/`\end` token itself is marked outside so a doubled
/// `\\begin`/`\\end` (the LLM/chat shape) is still repaired; the depth it
/// opens or closes applies after the token, exactly like the real parse.
List<bool> _environmentInterior(String source) {
  final interior = List<bool>.filled(source.length, false);
  final environment = RegExp(r'\\{1,2}(begin|end)\s*\{[^}]*\}');
  var depth = 0;
  var cursor = 0;
  void mark(int start, int end, bool inside) {
    for (var i = start; i < end; i++) {
      interior[i] = inside;
    }
  }

  for (final match in environment.allMatches(source)) {
    mark(cursor, match.start, depth > 0);
    mark(match.start, match.end, false);
    if (match.group(1) == 'begin') {
      depth++;
    } else if (depth > 0) {
      depth--;
    }
    cursor = match.end;
  }
  mark(cursor, source.length, depth > 0);
  return interior;
}

/// Collapses `\\command` to `\command` outside environments.
///
/// A `\\` inside `\begin{…}…\end{…}` is a row separator and is never touched;
/// neither is a top-level line break followed by something that is not a known
/// command (`a\\b` keeps its break because `b` is not a command).
String _repairDoubledBackslashes(
  String source,
  int expressionIndex,
  List<MathPasteRepair> repairs,
) {
  final interior = _environmentInterior(source);
  final buffer = StringBuffer();
  var index = 0;
  while (index < source.length) {
    if (source[index] != r'\') {
      buffer.write(source[index]);
      index++;
      continue;
    }
    var run = 0;
    while (index + run < source.length && source[index + run] == r'\') {
      run++;
    }
    if (run == 2 && !interior[index]) {
      final name = RegExp('[A-Za-z]+').matchAsPrefix(source, index + 2);
      if (name != null && _isKnownCommand(name.group(0)!)) {
        buffer.write(r'\');
        _recordRepair(
          repairs,
          MathPasteRepairKind.doubledBackslash,
          expressionIndex,
          r'\\',
          r'\',
        );
        index += 2;
        continue;
      }
    }
    buffer.write(source.substring(index, index + run));
    index += run;
  }
  return buffer.toString();
}

/// Names that are commands even though the symbol table does not list them.
const Set<String> _kStructuralCommands = <String>{
  'begin',
  'end',
  'left',
  'right',
  'middle',
  'big',
  'Big',
  'bigg',
  'Bigg',
  'bigl',
  'bigr',
  'Bigl',
  'Bigr',
  'biggl',
  'biggr',
  'Biggl',
  'Biggr',
  'mathrm',
  'mathbf',
  'mathit',
  'mathsf',
  'mathtt',
  'mathbb',
  'mathcal',
  'mathfrak',
  'mathscr',
  'operatorname',
  'overline',
  'underline',
  'overrightarrow',
  'overleftarrow',
  'overbrace',
  'underbrace',
  'hat',
  'bar',
  'vec',
  'dot',
  'ddot',
  'tilde',
  'widehat',
  'widetilde',
  'boxed',
  'color',
  'textcolor',
  'colorbox',
  'fcolorbox',
  'tag',
  'displaystyle',
  'textstyle',
  'scriptstyle',
  'scriptscriptstyle',
  'dfrac',
  'tfrac',
  'cfrac',
  'overset',
  'underset',
  'stackrel',
  'substack',
  'boldsymbol',
  'bm',
  'mathnormal',
  'mathop',
  'mathrel',
  'mathbin',
  'limits',
  'nolimits',
  'quad',
  'qquad',
  'hspace',
  'kern',
  'phantom',
  'hphantom',
  'vphantom',
  'not',
  'binom',
  'dbinom',
  'tbinom',
  'pmod',
  'bmod',
  'mod',
  'lvert',
  'rvert',
  'lVert',
  'rVert',
  'lfloor',
  'rfloor',
  'lceil',
  'rceil',
  'colon',
  'ldots',
  'cdots',
  'ddots',
  'dots',
  'partial',
  'nabla',
  'infty',
  'prime',
  'degree',
  'circ',
};

bool _isKnownCommand(String name) {
  if (_kStructuralCommands.contains(name)) return true;
  if (defaultCommandCatalogue.names.contains(name)) return true;
  final registry = MathSymbolRegistry.standard;
  final typed = registry.typedName(name);
  if (typed != null && typed.startsWith(r'\')) return true;
  return registry.lookup('\\$name') != null;
}

// --- Text runs -------------------------------------------------------------

/// One `\text{…}` group; the content is validated as exactly one rune in code
/// because a surrogate pair (math-italic `𝑥`) is two UTF-16 code units.
final RegExp _kTextGroup = RegExp(r'\\text\s*\{([^{}]*)\}');

/// Unwraps runs of single-character `\text{…}` groups that hold math.
///
/// Word and some OMML converters wrap every token: `\text{𝑥}\text{+}\text{1}`
/// is the equation `x+1`, not three text fragments. A run is unwrapped only
/// when every character is math content, so `\text{a}\text{中}` stays text. A
/// multi-character group such as `\text{km}` is never touched.
String _repairTextRuns(
  String source,
  int expressionIndex,
  List<MathPasteRepair> repairs,
) {
  final buffer = StringBuffer();
  var index = 0;
  while (index < source.length) {
    final match = _oneCharacterTextAt(source, index);
    if (match == null) {
      buffer.write(source[index]);
      index++;
      continue;
    }
    final run = StringBuffer();
    final content = StringBuffer();
    var allMath = true;
    var end = index;
    while (true) {
      final next = _oneCharacterTextAt(source, end);
      if (next == null) break;
      final character = next.character;
      run.write(source.substring(next.start, next.end));
      content.write(character);
      if (!_isMathCharacter(character)) allMath = false;
      end = next.end;
    }
    if (allMath) {
      buffer.write(content);
      _recordRepair(
        repairs,
        MathPasteRepairKind.textRun,
        expressionIndex,
        run.toString(),
        content.toString(),
      );
    } else {
      buffer.write(run);
    }
    index = end;
  }
  return buffer.toString();
}

({int start, int end, String character})? _oneCharacterTextAt(
  String source,
  int index,
) {
  final match = _kTextGroup.matchAsPrefix(source, index);
  if (match == null) return null;
  final content = match.group(1)!;
  if (content.runes.length != 1) return null;
  return (
    start: match.start,
    end: match.end,
    character: String.fromCharCode(content.runes.single),
  );
}

bool _isMathCharacter(String character) {
  final rune = character.runes.single;
  if (rune < 0x80) {
    return character.trim().isNotEmpty && character != r'\';
  }
  return _digitReplacement(character) != null ||
      (_unicodeMathReplacement(character)?.trim().isNotEmpty ?? false);
}

// --- Digits ----------------------------------------------------------------

/// The ASCII digit for an Arabic-Indic or extended Arabic-Indic digit.
String? _digitReplacement(String character) {
  final unit = character.codeUnitAt(0);
  if (unit >= 0x0660 && unit <= 0x0669) return '${unit - 0x0660}';
  if (unit >= 0x06F0 && unit <= 0x06F9) return '${unit - 0x06F0}';
  return null;
}

String _repairDigits(
  String source,
  int expressionIndex,
  List<MathPasteRepair> repairs,
) {
  final protected = _textProtectedChars(source);
  final buffer = StringBuffer();
  var index = 0;
  while (index < source.length) {
    if (protected[index] || _digitReplacement(source[index]) == null) {
      buffer.write(source[index]);
      index++;
      continue;
    }
    final run = StringBuffer();
    final converted = StringBuffer();
    while (index < source.length && !protected[index]) {
      final replacement = _digitReplacement(source[index]);
      if (replacement == null) break;
      run.write(source[index]);
      converted.write(replacement);
      index++;
    }
    buffer.write(converted);
    _recordRepair(
      repairs,
      MathPasteRepairKind.digits,
      expressionIndex,
      run.toString(),
      converted.toString(),
    );
  }
  return buffer.toString();
}

// --- Unicode math ----------------------------------------------------------

String _repairUnicodeMath(
  String source,
  int expressionIndex,
  List<MathPasteRepair> repairs,
) {
  final protected = _textProtectedChars(source);
  final buffer = StringBuffer();
  var index = 0;
  while (index < source.length) {
    final rune = _runeAt(source, index);
    final length = rune > 0xffff ? 2 : 1;
    final character = String.fromCharCode(rune);
    final replacement = protected[index]
        ? null
        : _replacementAt(source, index, character);
    if (replacement == null) {
      buffer.write(character);
      index += length;
      continue;
    }
    final run = StringBuffer(character);
    final converted = StringBuffer(replacement);
    index += length;
    while (index < source.length && !protected[index]) {
      final nextRune = _runeAt(source, index);
      final nextLength = nextRune > 0xffff ? 2 : 1;
      final nextCharacter = String.fromCharCode(nextRune);
      final next = _replacementAt(source, index, nextCharacter);
      if (next == null) break;
      run.write(nextCharacter);
      converted.write(next);
      index += nextLength;
    }
    buffer.write(converted);
    _recordRepair(
      repairs,
      MathPasteRepairKind.unicodeMath,
      expressionIndex,
      run.toString(),
      converted.toString(),
    );
  }
  return buffer.toString();
}

/// The replacement for the [character] at [index] of [source], or null.
///
/// An invisible times sign between two digits has to become a visible one:
/// `2 3` would be 23.
String? _replacementAt(String source, int index, String character) {
  if (character == '\u2062' &&
      index > 0 &&
      index + 1 < source.length &&
      _isDigitAt(source, index - 1) &&
      _isDigitAt(source, index + 1)) {
    return r'\cdot ';
  }
  return _unicodeMathReplacement(character);
}

/// Whether the character that covers [index] is an ASCII digit or a math
/// alphanumeric one.
bool _isDigitAt(String source, int index) {
  final unit = source.codeUnitAt(index);
  if (unit >= 0x30 && unit <= 0x39) return true;
  final start = unit >= 0xdc00 && unit <= 0xdfff && index > 0
      ? index - 1
      : index;
  return _mathAlphanumericDigit(_runeAt(source, start)) != null;
}

/// Whether [rune] takes no part in a formula: a space other than the plain one
/// (web pages and Word use many), a zero-width character, a direction mark, or
/// one of the invisible operators of MathML.
///
/// Each becomes a plain space, never nothing: `sin\u2061x` is `sin x`, and
/// `sinx` would be four letters.
bool _isInvisible(int rune) =>
    rune == 0xa0 || // no-break space
    rune >= 0x2000 && rune <= 0x200b || // typographic and zero-width spaces
    rune == 0x200e || // direction marks
    rune == 0x200f ||
    rune >= 0x202a && rune <= 0x202f || // more of them, narrow no-break space
    rune >= 0x205f && rune <= 0x2062 || // math space, word joiner, f(), times
    rune >= 0x2066 && rune <= 0x2069 || // direction isolates
    rune == 0x3000 || // ideographic space
    rune == 0xfeff; // byte order mark

/// The LaTeX or ASCII spelling of one Unicode math character, or null.
String? _unicodeMathReplacement(String character) {
  final rune = character.runes.single;
  // ASCII is already LaTeX (and the registry's text-special escapes must not
  // turn `{` into `\{` on a clean payload).
  if (rune < 0x80) return null;
  if (_isInvisible(rune)) return ' ';
  final latin = _mathAlphanumericLatin(rune);
  if (latin != null) return latin;
  final digit = _mathAlphanumericDigit(rune);
  if (digit != null) return digit;
  final letterlike = _kLetterlikeMath[character];
  if (letterlike != null) return _terminatedCommand(letterlike);
  final extra = _kExtraUnicodeMath[character];
  if (extra != null) return _terminatedCommand(extra);
  final canonical = MathSymbolRegistry.standard.canonicalize(character);
  if (canonical != character) return _terminatedCommand(canonical);
  return null;
}

/// Ends a control word with a space so the next character cannot extend it:
/// `\le` followed by `x` would otherwise read as the undefined command `\lex`.
/// A plain ASCII replacement stays bare.
String _terminatedCommand(String latex) =>
    latex.startsWith(r'\') && RegExp(r'[A-Za-z]$').hasMatch(latex)
    ? '$latex '
    : latex;

/// Math alphanumeric Latin letters (U+1D400–U+1D6A3) map to ASCII.
///
/// The styled Latin blocks repeat every 52 code points (A–Z, a–z), so the
/// offset inside a block is the base letter regardless of the style.
String? _mathAlphanumericLatin(int rune) {
  if (rune < 0x1d400 || rune > 0x1d6a3) return null;
  final offset = (rune - 0x1d400) % 52;
  return offset < 26
      ? String.fromCharCode(0x41 + offset)
      : String.fromCharCode(0x61 + offset - 26);
}

/// Math alphanumeric digits (U+1D7CE–U+1D7FF) map to ASCII.
String? _mathAlphanumericDigit(int rune) {
  if (rune < 0x1d7ce || rune > 0x1d7ff) return null;
  return String.fromCharCode(0x30 + (rune - 0x1d7ce) % 10);
}

int _runeAt(String source, int index) {
  final unit = source.codeUnitAt(index);
  if (unit >= 0xd800 && unit <= 0xdbff && index + 1 < source.length) {
    final next = source.codeUnitAt(index + 1);
    if (next >= 0xdc00 && next <= 0xdfff) {
      return 0x10000 + ((unit - 0xd800) << 10) + (next - 0xdc00);
    }
  }
  return unit;
}

/// Letterlike symbols whose styled form is a plain ASCII letter.
const Map<String, String> _kLetterlikeMath = <String, String>{
  'ℎ': 'h',
  'ℊ': 'g',
  'ℓ': 'l',
  'ℯ': 'e',
  'ℴ': 'o',
  'ℬ': 'B',
  'ℰ': 'E',
  'ℱ': 'F',
  'ℋ': 'H',
  'ℐ': 'I',
  'ℒ': 'L',
  'ℳ': 'M',
  'ℛ': 'R',
  'ℂ': 'C',
  'ℕ': 'N',
  'ℙ': 'P',
  'ℚ': 'Q',
  'ℝ': 'R',
  'ℤ': 'Z',
  'ℵ': r'\aleph',
  'ℏ': r'\hbar',
};

/// Unicode math the symbol registry does not already canonicalize.
const Map<String, String> _kExtraUnicodeMath = <String, String>{
  'α': r'\alpha',
  'β': r'\beta',
  'γ': r'\gamma',
  'δ': r'\delta',
  'ε': r'\epsilon',
  'ζ': r'\zeta',
  'η': r'\eta',
  'θ': r'\theta',
  'ι': r'\iota',
  'κ': r'\kappa',
  'λ': r'\lambda',
  'μ': r'\mu',
  'ν': r'\nu',
  'ξ': r'\xi',
  'ο': 'o',
  'ρ': r'\rho',
  'σ': r'\sigma',
  'τ': r'\tau',
  'υ': r'\upsilon',
  'φ': r'\phi',
  'χ': r'\chi',
  'ψ': r'\psi',
  'ω': r'\omega',
  '∑': r'\sum',
  '∏': r'\prod',
  '∫': r'\int',
  '∈': r'\in',
  '∪': r'\cup',
  '∩': r'\cap',
  '←': r'\leftarrow',
  '⇒': r'\Rightarrow',
  '⇔': r'\Leftrightarrow',
  '∘': r'\circ',
  '≡': r'\equiv',
  '⟨': r'\langle',
  '⟩': r'\rangle',
  '…': r'\ldots',
  '⋯': r'\cdots',
};

// --- Brace balancing -------------------------------------------------------

/// Balances braces, but only once strict decode has already failed.
///
/// Unbalanced braces alone are not a reason to rewrite a payload: a source the
/// codec accepts is kept exactly as pasted. When decode throws, unmatched
/// closers are dropped and missing closers are appended, which turns a
/// truncated `\frac{1}{2` into a real fraction instead of a text fallback.
String _balanceBraces(
  String source,
  int expressionIndex,
  List<MathPasteRepair> repairs,
) {
  if (!_needsBraceBalance(source)) return source;
  if (_decodesStrictly(source)) return source;
  final balanced = _balancedBraceSource(source);
  if (balanced == source) return source;
  _recordRepair(
    repairs,
    MathPasteRepairKind.braceBalance,
    expressionIndex,
    source,
    balanced,
  );
  return balanced;
}

bool _needsBraceBalance(String source) {
  var depth = 0;
  for (var i = 0; i < source.length; i++) {
    if ((source[i] == '{' || source[i] == '}') && _isEscaped(source, i)) {
      continue;
    }
    if (source[i] == '{') depth++;
    if (source[i] == '}') {
      depth--;
      if (depth < 0) return true;
    }
  }
  return depth != 0;
}

String _balancedBraceSource(String source) {
  final buffer = StringBuffer();
  final open = <int>[];
  for (var i = 0; i < source.length; i++) {
    final character = source[i];
    if ((character == '{' || character == '}') && _isEscaped(source, i)) {
      buffer.write(character);
      continue;
    }
    if (character == '{') {
      open.add(0);
      buffer.write(character);
    } else if (character == '}') {
      if (open.isEmpty) continue;
      open.removeLast();
      buffer.write(character);
    } else {
      buffer.write(character);
    }
  }
  buffer.write('}' * open.length);
  return buffer.toString();
}

/// Marks every index inside a text-mode group such as `\text{…}`.
///
/// Digits and Unicode math are repaired in math mode only: text content is
/// literal by definition. `\mathrm{…}` and friends are math mode and are
/// deliberately not protected.
List<bool> _textProtectedChars(String source) {
  final protected = List<bool>.filled(source.length, false);
  for (final command in _kTextCommands) {
    final pattern = RegExp('\\\\$command\\s*\\{');
    for (final match in pattern.allMatches(source)) {
      final open = match.end - 1;
      final close = _matchingBrace(source, open);
      if (close == null) continue;
      for (var i = open; i <= close; i++) {
        protected[i] = true;
      }
    }
  }
  return protected;
}

const List<String> _kTextCommands = <String>[
  'text',
  'textnormal',
  'textbf',
  'textit',
  'texttt',
  'textsf',
  'textrm',
  'mbox',
];
