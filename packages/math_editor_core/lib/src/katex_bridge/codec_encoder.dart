// Part of the LaTeX codec library.
part of 'latex_codec.dart';

// ---------------------------------------------------------------------------
// Encoding: AST → canonical LaTeX
// ---------------------------------------------------------------------------

/// Encodes the children of [slot] in order.
///
/// [inText] is true for the body of a [TextNode], whose characters are stored
/// unescaped in the AST and escaped here.
String _encodeSlot(MathSlot slot, {bool inText = false}) {
  final buffer = StringBuffer();
  String? previous;
  MathNode? previousNode;
  // What the TeX atom being written already carries, so the next script or
  // prime knows whether it may attach to it or needs its own empty base.
  var nucleusHasScript = false;
  var nucleusHasSuperscript = false;
  var previousIsPrime = false;
  for (final child in slot.children) {
    // A ScriptNode first in a slot — or directly after another
    // ScriptNode — needs an empty base or KaTeX rejects `^…` at the start of
    // a group / reports a double superscript.
    // A script after a BigOp would otherwise re-bind to the
    // operator's limits on the next decode. Keep an explicit empty base so
    // the script stays a separate sibling. A FunctionNode already binds its
    // script without an empty base (`\log_a`), so adding `{}` would change
    // the rendering. A script that *needs* a base carries explicitBase.
    // The same holds for a typed prime: `x^2'` is a double superscript and
    // `\sum'` binds the prime to the operator, so neither would decode back
    // to this slot. A prime first in a slot decodes to a script with an empty
    // base, so it is published with that base from the start.
    final needsBase = switch (child) {
      ScriptNode() =>
        child.explicitBase ||
            previousNode == null ||
            previousNode is ScriptNode ||
            previousNode is BigOpNode ||
            nucleusHasScript,
      SymbolNode(value: "'", :final kind) when kind != SymbolKind.text =>
        previousNode == null ||
            !previousIsPrime &&
                (previousNode is BigOpNode || nucleusHasSuperscript),
      _ => false,
    };
    final encoded =
        inText && child is SymbolNode && child.kind == SymbolKind.text
        ? escapeLatexText(child.value)
        : _encodeNode(child);
    final piece = needsBase ? '{}$encoded' : encoded;
    if (previous != null && _needsSpace(previous, piece)) buffer.write(' ');
    buffer.write(piece);
    previous = piece;
    previousNode = child;
    previousIsPrime = child is SymbolNode && child.value == "'";
    final scripts = switch (child) {
      // A script or prime with its own empty base starts a new atom.
      ScriptNode(:final superscript) => (
        false,
        superscript != null || (!needsBase && nucleusHasSuperscript),
      ),
      SymbolNode() when previousIsPrime => (false, true),
      BigOpNode(:final upper) => (false, upper != null),
      // A verbatim atom can end in its own scripts (`{ab}^2`).
      RawLatexNode(:final latex) => _outerScripts(latex),
      _ => (false, false),
    };
    nucleusHasScript = scripts.$1;
    nucleusHasSuperscript = scripts.$2;
  }
  return buffer.toString();
}

/// Whether raw [source] has a script, and a superscript or prime, outside
/// every brace group and environment.
///
/// A script or prime written straight after such an atom would be a second
/// one on the same base, which KaTeX rejects.
(bool, bool) _outerScripts(String source) {
  var depth = 0;
  var script = false;
  var superscript = false;
  for (var i = 0; i < source.length; i++) {
    switch (source[i]) {
      case r'\':
        var end = i + 1;
        while (end < source.length && _isAsciiLetter(source.codeUnitAt(end))) {
          end++;
        }
        switch (source.substring(i + 1, end)) {
          case 'begin' || 'left':
            depth++;
          case 'end' || 'right':
            depth--;
        }
        i = math.max(i + 1, end - 1);
      case '{':
        depth++;
      case '}':
        depth--;
      case '_' when depth == 0:
        script = true;
      case '^' || "'" when depth == 0:
        script = true;
        superscript = true;
    }
  }
  return (script, superscript);
}

/// KaTeX parses `\logx` as one command; insert a separating space when a
/// control word is immediately followed by a letter from the next atom.
bool _needsSpace(String previous, String next) {
  if (previous.isEmpty || next.isEmpty || !previous.contains('\\')) {
    return false;
  }
  final last = previous.codeUnitAt(previous.length - 1);
  final first = next.codeUnitAt(0);
  bool isLetter(int code) =>
      (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);
  return isLetter(last) && isLetter(first);
}

bool _isAsciiLetter(int code) =>
    (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);

/// Publishes KaTeX's internal `\@name` symbols as their public commands.
String _publicCommand(String text) =>
    text.startsWith(r'\@') ? '\\${text.substring(2)}' : text;

/// Whether [token] is a LaTeX control word (a backslash followed by letters),
/// which glues to a following letter unless separated by a space.
bool _isControlWord(String token) =>
    token.startsWith('\\') &&
    token.length > 1 &&
    token.codeUnits.skip(1).every(_isAsciiLetter);

String _encodeNode(MathNode node) {
  switch (node) {
    case FutureMathNode():
      throw StateError('Unknown node ${node.id}');
    case SymbolNode(:final value, kind: SymbolKind.text)
        when escapeLatexText(value) != value:
      // A character that left its text body, for example when Backspace
      // unwraps it. A bare `%` here would comment out the rest of the formula.
      return '\\text{${escapeLatexText(value)}}';
    case SymbolNode(:final value):
      // A bare backslash is not a valid LaTeX command.
      if (value == r'\') {
        // A bare backslash is not a LaTeX command.
        return r'\text{\textbackslash}';
      }
      // KaTeX expands some commands to internal `\@name` tokens. `\@cdots`
      // is the one exception: the public `\cdots` is a macro that may insert
      // thin space, so republishing the internal spelling would change the
      // rendering on the next decode. Keeping `\@cdots` verbatim is
      // stable and KaTeX renders it identically.
      if (value == r'\@cdots') return value;
      // KaTeX reads `\ne` as `\neq`, so a typed `!=` published as `\ne` came
      // back with a different spelling after one save and load.
      if (value == r'\ne') return r'\neq';
      return _publicCommand(value);
    case FractionNode(:final numerator, :final denominator):
      final buffer = StringBuffer(r'\frac{')
        ..write(_encodeSlot(numerator))
        ..write('}{')
        ..write(_encodeSlot(denominator))
        ..write('}');
      return buffer.toString();
    case RadicalNode(:final index, :final radicand):
      if (index == null) {
        return '\\sqrt{${_encodeSlot(radicand)}}';
      }
      var indexSource = _encodeSlot(index);
      // KaTeX strips an optional argument's first and last brace without
      // checking that they match, so `[{}^{ab}]` reaches the parser as
      // `}^{ab`. One extra group keeps the index readable.
      if (indexSource.startsWith('{') &&
          indexSource.endsWith('}') &&
          !_isBracedGroupSource(indexSource)) {
        indexSource = '{$indexSource}';
      }
      return '\\sqrt[$indexSource]{${_encodeSlot(radicand)}}';
    case ScriptNode(
      :final superscript,
      :final subscript,
      :final explicitPrimeGroup,
    ):
      final buffer = StringBuffer();
      if (superscript != null) {
        final primeCount = _leadingPrimeCount(superscript);
        if (primeCount > 0) {
          final remainder = MathSlot(
            superscript.children.skip(primeCount).toList(),
          );
          if (explicitPrimeGroup && !remainder.isEmpty) {
            // Explicit mixed groups and apostrophe shorthand have different
            // geometry for compound remainders. Keep the source style rather
            // than always splitting the group.
            buffer.write('^{');
            for (var i = 0; i < primeCount; i++) {
              buffer.write(r'\prime');
            }
            final remainderSource = _encodeSlot(remainder);
            if (_needsSpace(r'\prime', remainderSource)) buffer.write(' ');
            buffer
              ..write(remainderSource)
              ..write('}');
          } else {
            // Pure prime runs and shorthand mixed scripts keep KaTeX's
            // apostrophe spelling (`f''`, `f''^2`).
            buffer.write("'" * primeCount);
            if (!remainder.isEmpty) {
              buffer.write('^${_encodeScriptSlot(remainder)}');
            }
          }
        } else {
          buffer.write('^${_encodeScriptSlot(superscript)}');
        }
      }
      if (subscript != null) {
        // The apostrophe shorthand only exists for superscripts. A prime run
        // in the subscript slot keeps the long spelling, otherwise the
        // encoding is invalid and the whole script degrades to raw source.
        final primeCount = _leadingPrimeCount(subscript);
        if (primeCount > 0) {
          buffer.write('_{');
          for (var i = 0; i < primeCount; i++) {
            buffer.write(r'\prime');
          }
          final remainder = _encodeSlot(
            MathSlot(subscript.children.skip(primeCount).toList()),
          );
          if (_needsSpace(r'\prime', remainder)) buffer.write(' ');
          buffer
            ..write(remainder)
            ..write('}');
        } else {
          buffer.write('_${_encodeScriptSlot(subscript)}');
        }
      }
      return buffer.toString();
    case DelimiterNode(:final left, :final right, :final body):
      final bodySource = _encodeSlot(body);
      // \langle followed by a letter would lex as one command.
      final leftSpace =
          _isControlWord(left) &&
              bodySource.isNotEmpty &&
              _isAsciiLetter(bodySource.codeUnitAt(0))
          ? ' '
          : '';
      // A trailing control word would glue to the next sibling.
      final rightSpace = _isControlWord(right) ? ' ' : '';
      final buffer = StringBuffer(r'\left')
        ..write(left)
        ..write(leftSpace)
        ..write(bodySource)
        ..write(r'\right')
        ..write(right)
        ..write(rightSpace);
      return buffer.toString();
    case BigOpNode(:final operator, :final lower, :final upper, :final limits):
      final buffer = StringBuffer(operator);
      // Explicit limit modifiers are part of the operator's meaning.
      if (limits == true) buffer.write(r'\limits');
      if (limits == false) buffer.write(r'\nolimits');
      if (lower != null) buffer.write('_${_encodeScriptSlot(lower)}');
      if (upper != null) buffer.write('^${_encodeScriptSlot(upper)}');
      return buffer.toString();
    case FunctionNode(:final name):
      // Built-in KaTeX operators keep the short spelling. Any other name is
      // host-defined and must be an \operatorname group; `\sgn` is not a
      // KaTeX command and would not decode.
      return kBuiltInFunctionNames.contains(name)
          ? '\\$name'
          : '\\operatorname{$name}';
    case TextNode(:final body):
      return '\\text{${_encodeSlot(body, inText: true)}}';
    case MatrixNode(:final environment, :final rows):
      return _encodeMatrix(environment, rows);
    case CommandBufferNode(:final buffer):
      // Publish the open buffer as valid text, never as a marker.
      return '\\text{${escapeLatexText('\\$buffer')}}';
    case ChemistryNode(:final latex):
    case RawLatexNode(:final latex):
      // Keep source-atomic nodes verbatim.
      return latex;
  }
}

int _leadingPrimeCount(MathSlot slot) {
  var count = 0;
  for (final child in slot.children) {
    if (child is! SymbolNode || child.value != r'\prime') break;
    count++;
  }
  return count;
}

String _encodeScriptSlot(MathSlot slot) {
  if (slot.isEmpty) return '{}';
  if (slot.children.length > 1) return '{${_encodeSlot(slot)}}';
  final child = slot.children.first;
  if (child is SymbolNode && child.value == "'") return "{{}'}";
  final encoded = _encodeNode(child);
  // A ScriptNode first in a slot needs an empty base. Anything that
  // is not a single atom or a lone control word must be braced or KaTeX
  // treats the following command as an argument-less superscript.
  if (child is ScriptNode) return '{{}$encoded}';
  // A verbatim braced group is already one bound script argument. Wrapping it
  // again would add a nesting level that changes the canonical token sequence
  // and breaks idempotence for shorthand prime remainders.
  if (child is RawLatexNode && _isBracedGroupSource(encoded)) return encoded;
  return _isBareScript(encoded) ? encoded : '{$encoded}';
}

bool _isBracedGroupSource(String source) {
  if (source.length < 2 || !source.startsWith('{') || !source.endsWith('}')) {
    return false;
  }
  var depth = 0;
  for (var i = 0; i < source.length; i++) {
    final char = source[i];
    if (char == r'\' && i + 1 < source.length) {
      i++;
      continue;
    }
    if (char == '{') {
      depth++;
    } else if (char == '}') {
      depth--;
      if (depth == 0 && i != source.length - 1) return false;
    }
  }
  return depth == 0;
}

/// Only a single ASCII letter or digit is safe as an unbraced script. Characters such as `%` would comment out the rest of the
/// document, and commands need braces to bind to the script slot.
bool _isBareScript(String encoded) {
  if (encoded.length != 1) return false;
  final code = encoded.codeUnitAt(0);
  return (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A);
}

/// Emits a matrix as a canonical `\begin{env}…\end{env}` environment.
///
/// Rows are joined with `\\` and cells with `&`. Ragged rows are preserved by
/// emitting exactly the cells present, so decoding reproduces the same shape.
String _encodeMatrix(String environment, List<List<MathSlot>> rows) {
  // An empty environment decodes to one empty, editable cell. Publish
  // it without `{}` so the rendering matches KaTeX's own empty environment.
  if (rows.length == 1 && rows.first.length == 1 && rows.first.first.isEmpty) {
    return '\\begin{$environment}\\end{$environment}';
  }
  final buffer = StringBuffer('\\begin{$environment}');
  for (var r = 0; r < rows.length; r++) {
    if (r > 0) buffer.write(r'\\');
    final cells = rows[r];
    for (var c = 0; c < cells.length; c++) {
      if (c > 0) buffer.write('&');
      final encoded = _encodeSlot(cells[c]);
      // A lone empty cell in a multi-row matrix would make KaTeX drop the
      // `\\` row separator, breaking property 1 after a remove-column edit. `&`-separated empty cells need no brace.
      final needsBrace = encoded.isEmpty && cells.length == 1;
      buffer.write(needsBrace ? '{}' : encoded);
    }
  }
  buffer.write('\\end{$environment}');
  return buffer.toString();
}
