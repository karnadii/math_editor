/// Shared escaping for LaTeX text mode.
///
/// Text-mode symbol values are stored unescaped in the AST. This helper is the
/// single source of the escaping used by the codec, the lowering and the
/// input bridge, so typed and pasted text has the same representation as
/// decoded text.
library;

/// Escapes [text] so it can be embedded verbatim in a `\text{…}` group.
String escapeLatexText(String text) {
  final buffer = StringBuffer();
  final runes = text.runes.toList(growable: false);
  for (var index = 0; index < runes.length; index++) {
    final rune = runes[index];
    switch (String.fromCharCode(rune)) {
      case r'\':
        buffer.write(r'\textbackslash{}');
      case '{':
        buffer.write(r'\{');
      case '}':
        buffer.write(r'\}');
      case r'$':
        buffer.write(r'\$');
      case '&':
        buffer.write(r'\&');
      case '#':
        buffer.write(r'\#');
      case '%':
        buffer.write(r'\%');
      case '_':
        buffer.write(r'\_');
      case '^':
        buffer.write(r'\textasciicircum{}');
      case '~':
        buffer.write(r'\textasciitilde{}');
      case '\n':
        // A following letter would turn the control word into an undefined
        // command such as `\newlineH`; the separator space is consumed by TeX.
        // At the end of the text (or before punctuation) no separator is
        // needed, which keeps the legacy `\text{\newline}` spelling canonical
        // and byte-stable.
        buffer.write(r'\newline');
        if (index + 1 < runes.length && _isAsciiLetter(runes[index + 1])) {
          buffer.write(' ');
        }
      case ' ':
        buffer.write(r'\ ');
      default:
        buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

bool _isAsciiLetter(int code) =>
    (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);

/// Reverses [escapeLatexText] for the common KaTeX spellings.
String unescapeLatexText(String source) {
  var result = source;
  // Longest keys first so `\textbackslash{}` is not reduced to `\` early.
  const replacements = <String, String>{
    r'\textbackslash{}': r'\',
    r'\textasciicircum{}': '^',
    r'\textasciitilde{}': '~',
    r'\textasciicircum': '^',
    r'\textasciitilde': '~',
    r'\textbackslash': r'\',
    r'\nobreakspace': '~',
    r'\newline{}': '\n',
    r'\newline ': '\n',
    r'\newline': '\n',
    r'\ ': ' ',
    r'\%': '%',
    r'\&': '&',
    r'\#': '#',
    r'\$': r'$',
    r'\_': '_',
    r'\{': '{',
    r'\}': '}',
  };
  for (final entry in replacements.entries) {
    result = result.replaceAll(entry.key, entry.value);
  }
  return result;
}
