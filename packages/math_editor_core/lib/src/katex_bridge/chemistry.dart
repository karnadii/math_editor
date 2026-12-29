import 'latex_text_escape.dart';

/// One original `\ce{...}` command found by [ChemistryPreprocessor].
final class ChemistrySource {
  /// Creates a source record for [latex] and its inner [body].
  const ChemistrySource({
    required this.latex,
    required this.body,
    required this.supported,
  });

  /// The exact full command, including inter-argument whitespace/comments.
  final String latex;

  /// The exact text between the command's outer braces.
  final String body;

  /// Whether [ChemistryTranslator] accepts the bounded grammar in [body].
  final bool supported;
}

/// A braced `\ce` candidate located by [ChemistryCandidateScanner].
final class ChemistryCandidate {
  /// Creates a candidate spanning from [start] through the opening brace.
  const ChemistryCandidate({
    required this.start,
    required this.open,
    this.close,
  });

  /// Offset of the unescaped `\ce` command.
  final int start;

  /// Offset of the argument's opening brace.
  final int open;

  /// Offset of the matching closing brace, or null when it is malformed.
  final int? close;
}

/// Shared locator for braced `\ce` candidates.
///
/// Whitespace and unescaped `%...\n` comments between the command and its
/// argument are skipped. The caller retains the original source, so these
/// separators remain part of a mapped command's exact [ChemistrySource.latex].
abstract final class ChemistryCandidateScanner {
  /// End offset of a `\verb`/`\verb*` region starting at [index], if any.
  static int? verbatimEnd(String latex, int index) =>
      _verbatimEndAt(latex, index);

  /// Returns the candidate starting at [index], or null when there is none.
  static ChemistryCandidate? scan(String latex, int index) {
    if (index < 0 ||
        index >= latex.length ||
        latex.codeUnitAt(index) != 0x5C ||
        _isEscaped(latex, index) ||
        !latex.startsWith(r'\ce', index) ||
        _insideVerbatim(latex, index)) {
      return null;
    }
    final afterCommand = index + 3;
    if (afterCommand < latex.length &&
        _isAsciiLetter(latex.codeUnitAt(afterCommand))) {
      return null;
    }

    var open = afterCommand;
    while (true) {
      while (open < latex.length && _isWhitespace(latex[open])) {
        open++;
      }
      if (open >= latex.length ||
          latex.codeUnitAt(open) != 0x25 /* % */ ||
          _isEscaped(latex, open)) {
        break;
      }
      final newline = latex.indexOf('\n', open);
      if (newline < 0) return null;
      open = newline + 1;
    }
    if (open >= latex.length || latex[open] != '{') return null;
    final close = _matchingBraceEnd(latex, open);
    return ChemistryCandidate(
      start: index,
      open: open,
      close: close < 0 ? null : close,
    );
  }
}

/// Length-preserving `\ce` preprocessing and its original-source map.
final class PreparedChemistry {
  /// Creates a prepared source with a defensive, unmodifiable [sources] map.
  PreparedChemistry({
    required this.latex,
    required Map<int, ChemistrySource> sources,
  }) : sources = Map<int, ChemistrySource>.unmodifiable(sources);

  /// Source with each recognized `\ce` command replaced by an opaque,
  /// same-length braced placeholder.
  final String latex;

  /// Original commands keyed by their UTF-16 offset in the input source.
  final Map<int, ChemistrySource> sources;

  /// Whether at least one braced `\ce` command was recognized.
  bool get hasSources => sources.isNotEmpty;
}

/// Finds braced `\ce` commands without changing any source offset.
///
/// The command body is opaque, including comments and KaTeX-special characters.
/// Malformed or non-braced commands are deliberately left untouched for KaTeX
/// to reject.
abstract final class ChemistryPreprocessor {
  /// Replaces recognized `\ce` commands with opaque braced placeholders and
  /// records their original bodies.
  static PreparedChemistry prepare(String latex) {
    final output = StringBuffer();
    final sources = <int, ChemistrySource>{};
    var copiedUntil = 0;

    for (var index = 0; index < latex.length; index++) {
      if (index < copiedUntil) continue;
      final verbEnd = ChemistryCandidateScanner.verbatimEnd(latex, index);
      if (verbEnd != null) {
        index = verbEnd - 1;
        continue;
      }
      final candidate = ChemistryCandidateScanner.scan(latex, index);
      if (candidate == null) continue;
      final open = candidate.open;
      final close = candidate.close;
      if (close == null) continue;

      final body = latex.substring(open + 1, close);
      var supported = false;
      try {
        ChemistryTranslator.translateBody(body);
        supported = true;
      } on FormatException {
        // Unsupported chemistry is still shimmed so it can remain a raw atom.
      }

      final command = latex.substring(index, close + 1);
      output.write(latex.substring(copiedUntil, index));
      output
        ..write('{')
        ..write(' ' * (command.length - 2))
        ..write('}');
      copiedUntil = close + 1;
      sources[index] = ChemistrySource(
        latex: command,
        body: body,
        supported: supported,
      );
    }

    output.write(latex.substring(copiedUntil));
    return PreparedChemistry(latex: output.toString(), sources: sources);
  }
}

/// Translates the bounded chemistry grammar to ordinary KaTeX LaTeX.
///
/// This is intentionally not a general mhchem parser. Unsupported syntax is a
/// [FormatException], allowing callers to preserve the original source instead
/// of silently approximating it.
abstract final class ChemistryTranslator {
  /// Translates a chemistry body, throwing [FormatException] when unsupported.
  static String translateBody(String body) {
    return _ChemistryBodyParser(body).parse();
  }
}

const _states = <String>{'s', 'l', 'g', 'aq'};

const _arrows = <(String, String)>[
  (r'\rightleftharpoons', r'\rightleftharpoons'),
  (r'\leftrightarrow', r'\leftrightarrow'),
  (r'\rightarrow', r'\rightarrow'),
  ('<=>', r'\rightleftharpoons'),
  ('<->', r'\leftrightarrow'),
  ('->', r'\rightarrow'),
  ('⇌', r'\rightleftharpoons'),
  ('↔', r'\leftrightarrow'),
  ('→', r'\rightarrow'),
];

const _bonds = <String, String>{'-': '-', '=': '=', '#': r'\#', ':': ':'};

const _hydrateSeparators = <String>{'.', '·', '*'};
const _maxGroupDepth = 64;

final _chargePattern = RegExp(r'^(?:([0-9]+)([+-])|([+-])([0-9]*))$');
final _whitespacePattern = RegExp(r'\s');

bool _isAsciiLetter(int codeUnit) =>
    (codeUnit >= 0x41 && codeUnit <= 0x5A) ||
    (codeUnit >= 0x61 && codeUnit <= 0x7A);

bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

bool _isUppercase(int codeUnit) => codeUnit >= 0x41 && codeUnit <= 0x5A;

bool _isLowercase(int codeUnit) => codeUnit >= 0x61 && codeUnit <= 0x7A;

bool _isWhitespace(String character) =>
    character.isNotEmpty && _whitespacePattern.hasMatch(character);

bool _isEscaped(String text, int index) {
  var backslashes = 0;
  for (var cursor = index - 1; cursor >= 0; cursor--) {
    if (text.codeUnitAt(cursor) != 0x5C) break;
    backslashes++;
  }
  return backslashes.isOdd;
}

int? _verbatimEndAt(String text, int index) {
  if (index < 0 ||
      index >= text.length ||
      text.codeUnitAt(index) != 0x5C ||
      _isEscaped(text, index) ||
      !text.startsWith(r'\verb', index)) {
    return null;
  }
  var delimiter = index + 5;
  if (delimiter < text.length && text[delimiter] == '*') delimiter++;
  if (delimiter >= text.length || _isAsciiLetter(text.codeUnitAt(delimiter))) {
    return null;
  }
  final close = text.indexOf(text[delimiter], delimiter + 1);
  return close < 0 ? null : close + 1;
}

bool _insideVerbatim(String text, int index) {
  if (index <= 0) return false;
  var cursor = text.lastIndexOf(r'\verb', index - 1);
  while (cursor >= 0) {
    final end = _verbatimEndAt(text, cursor);
    if (end != null && index < end) return true;
    if (cursor == 0) break;
    cursor = text.lastIndexOf(r'\verb', cursor - 1);
  }
  return false;
}

int _matchingBraceEnd(String text, int open) {
  var depth = 0;
  for (var index = open; index < text.length; index++) {
    if (_isEscaped(text, index)) continue;
    final verbEnd = _verbatimEndAt(text, index);
    if (verbEnd != null) {
      index = verbEnd - 1;
      continue;
    }
    if (text[index] == '{') {
      depth++;
    } else if (text[index] == '}') {
      depth--;
      if (depth == 0) return index;
    }
  }
  return -1;
}

class _ChemistryBodyParser {
  _ChemistryBodyParser(this.body);

  final String body;
  int _index = 0;
  int _groupDepth = 0;

  String parse() {
    _skipWhitespace();
    if (_atEnd) _error('the body is empty');

    final reactants = _parseSide();
    _skipWhitespace();
    if (_atEnd) return reactants;

    final arrow = _arrowAt();
    if (arrow == null) _error('expected a reaction arrow');
    _index += arrow.$1.length;
    _skipWhitespace();
    if (_atEnd) _error('an arrow needs a product side');

    final products = _parseSide();
    _skipWhitespace();
    if (!_atEnd) _error('only one reaction arrow is supported');
    return '$reactants${arrow.$2}$products';
  }

  String _parseSide() {
    final output = StringBuffer()..write(_parseTerm());
    while (true) {
      _skipWhitespace();
      if (_atEnd || body[_index] != '+') break;
      _index++;
      _skipWhitespace();
      if (_atEnd || body[_index] == '+' || _arrowAt() != null) {
        _error('a plus separator needs a formula on both sides');
      }
      output
        ..write('+')
        ..write(_parseTerm());
    }
    return output.toString();
  }

  String _parseTerm() {
    _skipWhitespace();
    if (_atEnd || _atTermBoundary()) {
      _error('expected a formula');
    }

    final output = StringBuffer();
    final coefficient = _readDigits();
    output.write(coefficient);
    _skipWhitespace();
    output.write(_parseFormulaItem());

    var sawState = false;
    var sawCharge = false;
    while (true) {
      _skipWhitespace();
      if (_atEnd) break;
      // mhchem also accepts a bare sign right after the formula (`H+`,
      // `OH-`, `Na+(aq)`). It is a charge, not a separator or a bond, only
      // when it is attached and nothing but a term boundary follows.
      if (!sawCharge && _trailingChargeSign()) {
        output.write('^{${body[_index]}}');
        _index++;
        sawCharge = true;
        continue;
      }
      if (_atTermBoundary()) break;

      final state = _stateAt();
      if (state != null) {
        if (sawState) _error('a formula can have only one physical state');
        output.write(state);
        sawState = true;
        continue;
      }

      if (body[_index] == '^') {
        if (sawCharge) _error('a formula can have only one charge');
        output.write(_parseCharge());
        sawCharge = true;
        continue;
      }

      if (sawState || sawCharge) {
        _error('states and charges must end a formula term');
      }

      final bond = _bonds[body[_index]];
      if (bond != null) {
        _index++;
        output.write(bond);
        _skipWhitespace();
        if (_atEnd || _atTermBoundary() || !_startsFormulaItem()) {
          _error('a bond needs a formula on both sides');
        }
        output.write(_parseFormulaItem());
        continue;
      }

      if (_hydrateSeparators.contains(body[_index])) {
        _index++;
        output.write(r'\cdot');
        _skipWhitespace();
        output.write(_readDigits());
        _skipWhitespace();
        if (!_startsFormulaItem()) {
          _error('a hydrate separator needs a following formula');
        }
        output.write(_parseFormulaItem());
        continue;
      }

      if (!_startsFormulaItem()) _error('unsupported chemistry token');
      output.write(_parseFormulaItem());
    }

    return output.toString();
  }

  String _parseFormulaItem() {
    _skipWhitespace();
    if (_atEnd) _error('expected a formula');
    final codeUnit = body.codeUnitAt(_index);
    if (_isUppercase(codeUnit)) return _parseAtom();
    if (body[_index] == '(') return _parseGroup();
    _error('expected an element or parenthesized formula group');
  }

  String _parseAtom() {
    final start = _index;
    _index++;
    if (!_atEnd && _isLowercase(body.codeUnitAt(_index))) {
      _index++;
    }
    final symbol = body.substring(start, _index);
    final output = StringBuffer('\\mathrm{$symbol}');
    _writeSubscript(output);
    return output.toString();
  }

  String _parseGroup() {
    if (_groupDepth >= _maxGroupDepth) {
      _error('formula groups are nested too deeply');
    }
    _groupDepth++;
    _index++;
    final output = StringBuffer(r'\left(');
    _skipWhitespace();
    if (_atEnd) _error('unclosed parenthesized formula group');
    if (body[_index] == ')') _error('empty parenthesized formula group');

    while (true) {
      _skipWhitespace();
      if (_atEnd) _error('unclosed parenthesized formula group');
      if (body[_index] == ')') break;
      output.write(_parseFormulaItem());
    }

    _index++;
    _groupDepth--;
    output.write(r'\right)');
    _writeSubscript(output);
    return output.toString();
  }

  void _writeSubscript(StringBuffer output) {
    _skipWhitespace();
    final digits = _readDigits();
    if (digits.isNotEmpty) output.write('_{$digits}');
  }

  String _parseCharge() {
    _index++;
    _skipWhitespace();
    String? sign;
    String magnitude = '';

    if (!_atEnd && (body[_index] == '+' || body[_index] == '-')) {
      sign = body[_index];
      _index++;
    } else if (!_atEnd && _isDigit(body.codeUnitAt(_index))) {
      // `SO4^2-` and `Fe^3+`: the magnitude may be written without braces.
      magnitude = _readDigits();
      _skipWhitespace();
      if (_atEnd || (body[_index] != '+' && body[_index] != '-')) {
        _error('a charge magnitude needs a sign');
      }
      sign = body[_index];
      _index++;
    } else if (!_atEnd && body[_index] == '{') {
      final open = _index;
      final close = body.indexOf('}', open + 1);
      if (close < 0) _error('unclosed charge braces');
      final compact = body
          .substring(open + 1, close)
          .replaceAll(_whitespacePattern, '');
      final match = _chargePattern.firstMatch(compact);
      if (match == null) _error('unsupported charge');
      magnitude = match.group(1) ?? match.group(4) ?? '';
      sign = match.group(2) ?? match.group(3);
      _index = close + 1;
    } else {
      _error('expected +, -, or a braced charge');
    }

    return '^{$magnitude$sign}';
  }

  String? _stateAt() {
    final end = _stateEndAt(_index);
    if (end == null) return null;
    final state = body.substring(_index + 1, end - 1).trim();
    _index = end;
    return '\\left(\\mathrm{$state}\\right)';
  }

  /// The offset just past the physical state starting at [offset], or null.
  int? _stateEndAt(int offset) {
    if (offset >= body.length || body[offset] != '(') return null;
    var close = offset + 1;
    while (close < body.length && body[close] != ')') {
      if (body[close] == '(') return null;
      close++;
    }
    if (close >= body.length) return null;
    if (!_states.contains(body.substring(offset + 1, close).trim())) {
      return null;
    }
    return close + 1;
  }

  (String, String)? _arrowAt() {
    for (final entry in _arrows) {
      if (body.startsWith(entry.$1, _index)) return entry;
    }
    return null;
  }

  /// Whether the sign at [_index] is the trailing charge of the current term.
  ///
  /// It must touch the formula it charges (a spaced `+` is a separator) and be
  /// followed only by whitespace, a term boundary, a closing group or a state.
  bool _trailingChargeSign() {
    final sign = body[_index];
    if (sign != '+' && sign != '-') return false;
    if (_index == 0 || _isWhitespace(body[_index - 1])) return false;
    var cursor = _index + 1;
    while (cursor < body.length && _isWhitespace(body[cursor])) {
      cursor++;
    }
    if (cursor >= body.length || body[cursor] == ')') return true;
    // A parenthesized group after the sign is a bond's right side
    // (`H-(OH)2`); only a physical state makes `H+(aq)` a charge.
    if (body[cursor] == '(') return _stateEndAt(cursor) != null;
    // A spaced `+` after the sign is the reaction separator. Without the
    // space (`H2O++O2`) the input is ambiguous, so it stays unsupported.
    if (body[cursor] == '+') return cursor > _index + 1;
    for (final entry in _arrows) {
      if (body.startsWith(entry.$1, cursor)) return true;
    }
    return false;
  }

  bool _startsFormulaItem() {
    if (_atEnd) return false;
    return _isUppercase(body.codeUnitAt(_index)) || body[_index] == '(';
  }

  bool _atTermBoundary() {
    if (_atEnd || body[_index] == '+') return true;
    return _arrowAt() != null;
  }

  String _readDigits() {
    final start = _index;
    while (!_atEnd && _isDigit(body.codeUnitAt(_index))) {
      _index++;
    }
    return body.substring(start, _index);
  }

  void _skipWhitespace() {
    while (!_atEnd && _isWhitespace(body[_index])) {
      _index++;
    }
  }

  bool get _atEnd => _index >= body.length;

  Never _error(String message) {
    throw FormatException(
      'Unsupported chemistry body at offset $_index: $message',
      body,
      _index,
    );
  }
}

/// Rewrites every mapped `\ce{...}` command in [latex] to ordinary KaTeX.
///
/// Verbatim raw lowering hands its source back to KaTeX, which does not define
/// `\ce`, so a raw fallback that contains supported chemistry rendered the
/// command name instead of the formula. Supported bodies become the
/// translator's output; unsupported ones become the same escaped literal text
/// the dedicated chemistry path uses, so both render what the source does.
String substituteChemistryCommands(String latex) {
  return _substituteChemistry(
    latex,
    (chemistry) => chemistry.supported
        ? '{${ChemistryTranslator.translateBody(chemistry.body)}}'
        : '\\text{${escapeLatexText(chemistry.latex)}}',
  );
}

/// Like [substituteChemistryCommands], but publishes each command's body as
/// plain escaped text.
///
/// A raw fallback inside `\text{…}` cannot host the translated math because
/// KaTeX forbids `\mathrm` and scripts in text mode. Showing the unmarked body
/// keeps the formula readable instead of printing the command spelling.
String substituteChemistryAsText(String latex) {
  return _substituteChemistry(
    latex,
    (chemistry) => escapeLatexText(chemistry.body),
  );
}

String _substituteChemistry(
  String latex,
  String Function(ChemistrySource chemistry) replacement,
) {
  final prepared = ChemistryPreprocessor.prepare(latex);
  if (!prepared.hasSources) return latex;
  final output = StringBuffer();
  var cursor = 0;
  for (final entry in prepared.sources.entries) {
    if (entry.key < cursor) continue;
    final chemistry = entry.value;
    output.write(latex.substring(cursor, entry.key));
    output.write(replacement(chemistry));
    cursor = entry.key + chemistry.latex.length;
  }
  output.write(latex.substring(cursor));
  return output.toString();
}
