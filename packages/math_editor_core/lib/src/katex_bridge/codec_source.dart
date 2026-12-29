// Part of the LaTeX codec library.
part of 'latex_codec.dart';

// ---------------------------------------------------------------------------
// Source reconstruction for fallback nodes without a usable `loc`.
// ---------------------------------------------------------------------------

String _source(ParseNode? node) {
  if (node == null) return '';
  final loc = node.loc;
  if (loc != null &&
      loc.start >= 0 &&
      loc.start <= loc.end &&
      loc.end <= loc.input.length) {
    return loc.input.substring(loc.start, loc.end);
  }
  return _reconstruct(node);
}

String _groupInner(ParseNode node) {
  final source = _source(node);
  if (source.length >= 2 && source.startsWith('{') && source.endsWith('}')) {
    return source.substring(1, source.length - 1);
  }
  return source;
}

String _scriptSource(ParseNode node) {
  final source = _source(node);
  if (source.length > 1 && node is! SymbolParseNode) return '{$source}';
  return source;
}

String _reconstruct(ParseNode node) {
  if (node is OrdGroupParseNode) {
    final buffer = StringBuffer('{');
    for (final child in node.body) {
      buffer.write(_source(child));
    }
    buffer.write('}');
    return buffer.toString();
  }
  if (node is FontParseNode) {
    return '\\${node.font}{${_groupInner(node.body)}}';
  }
  if (node is StylingParseNode) {
    return '${_styleCommand(node.style)} ${node.body.map(_source).join()}';
  }
  if (node is SizingParseNode) {
    return '${_sizeCommand(node.size)} ${node.body.map(_source).join()}';
  }
  if (node is ColorParseNode) {
    return '\\color{${node.color}}{${node.body.map(_source).join()}}';
  }
  if (node is GenfracParseNode) {
    final command = node.hasBarLine ? r'\frac' : r'\binom';
    return '$command{${_groupInner(node.numer)}}{'
        '${_groupInner(node.denom)}}';
  }
  if (node is SqrtParseNode) {
    if (node.index == null) {
      return '\\sqrt{${_groupInner(node.body)}}';
    }
    return '\\sqrt[${_groupInner(node.index!)}]'
        '{${_groupInner(node.body)}}';
  }
  if (node is OpParseNode) return node.name ?? '';
  if (node is AccentParseNode) {
    return '${node.label}{${_groupInner(node.base)}}';
  }
  if (node is AccentUnderParseNode) {
    return '${node.label}{${_groupInner(node.base)}}';
  }
  if (node is OverlineParseNode) {
    return '\\overline{${_groupInner(node.body)}}';
  }
  if (node is UnderlineParseNode) {
    return '\\underline{${_groupInner(node.body)}}';
  }
  if (node is HorizBraceParseNode) {
    return '${node.label}{${_groupInner(node.base)}}';
  }
  if (node is OperatorNameParseNode) {
    return '\\operatorname{${node.body.map(_source).join()}}';
  }
  if (node.type == 'text') {
    final body = (node as dynamic).body as List<ParseNode>;
    return '\\text{${body.map(_source).join()}}';
  }
  if (node is ArrayParseNode) return _arraySource(null, node);
  if (node is LeftRightParseNode) {
    if (node.body.length == 1 && node.body.first is ArrayParseNode) {
      return _arraySource(node, node.body.first as ArrayParseNode);
    }
    return '\\left${node.left}${node.body.map(_source).join()}'
        '\\right${node.right}';
  }
  if (node is SupSubParseNode) {
    final buffer = StringBuffer(_source(node.base));
    if (node.sup != null) buffer.write('^${_scriptSource(node.sup!)}');
    if (node.sub != null) buffer.write('_${_scriptSource(node.sub!)}');
    return buffer.toString();
  }
  if (node.type == 'kern') {
    return _kernSource((node as dynamic).dimension as Measurement);
  }
  if (node is SpacingParseNode) return node.text;
  if (node is SymbolParseNode) return node.text;
  return '';
}

String _arraySource(LeftRightParseNode? wrapper, ArrayParseNode array) {
  final environment = _environmentName(wrapper, array);
  final rows = array.body
      .map((row) => row.map(_cellSource).join('&'))
      .join(r'\\');
  return '\\begin{$environment}$rows\\end{$environment}';
}

String _environmentName(LeftRightParseNode? wrapper, ArrayParseNode array) {
  if (wrapper != null) {
    if (wrapper.left == '(' && wrapper.right == ')') return 'pmatrix';
    if (wrapper.left == '[' && wrapper.right == ']') return 'bmatrix';
    if (wrapper.left == r'\{' && wrapper.right == '.') return 'cases';
    if (wrapper.left == '|' && wrapper.right == '|') return 'vmatrix';
    if (wrapper.left == r'\|' && wrapper.right == r'\|') return 'Vmatrix';
  }
  if (array.colSeparationType == ColumnSeparationType.align) return 'aligned';
  return 'matrix';
}

String _cellSource(ParseNode cell) {
  if (cell is StylingParseNode) return cell.body.map(_cellSource).join();
  if (cell is OrdGroupParseNode) return cell.body.map(_source).join();
  return _source(cell);
}

String _kernSource(Measurement dimension) {
  if (dimension.unit == 'mu') {
    switch (dimension.number.round()) {
      case 3:
        return r'\,';
      case 4:
        return r'\:';
      case 5:
        return r'\;';
      case -3:
        return r'\!';
    }
  } else if (dimension.unit == 'em' && dimension.number == 1) {
    return r'\quad';
  } else if (dimension.unit == 'em' && dimension.number == 2) {
    return r'\qquad';
  }
  return r'\,';
}

String _styleCommand(MathStyle style) {
  return switch (style) {
    MathStyle.display => r'\displaystyle',
    MathStyle.text => r'\textstyle',
    MathStyle.script => r'\scriptstyle',
    MathStyle.scriptscript => r'\scriptscriptstyle',
  };
}

String _sizeCommand(int size) {
  const commands = <String>[
    '',
    r'\tiny',
    r'\scriptsize',
    r'\footnotesize',
    r'\small',
    r'\small',
    r'\normalsize',
    r'\large',
    r'\Large',
    r'\LARGE',
    r'\huge',
    r'\Huge',
  ];
  if (size >= 0 && size < commands.length) return commands[size];
  return r'\normalsize';
}

String? _mathmlCharacter(HtmlMathmlParseNode node) {
  for (final child in node.mathml) {
    final found = _findTextOrd(child);
    if (found != null) return found;
  }
  return null;
}

String? _findTextOrd(ParseNode node) {
  if (node is TextOrdParseNode && node.text.length == 1) return node.text;
  if (node is HtmlMathmlParseNode) {
    for (final child in node.mathml) {
      final found = _findTextOrd(child);
      if (found != null) return found;
    }
  }
  if (node is MclassParseNode) {
    for (final child in node.body) {
      final found = _findTextOrd(child);
      if (found != null) return found;
    }
  }
  if (node is OrdGroupParseNode) {
    for (final child in node.body) {
      final found = _findTextOrd(child);
      if (found != null) return found;
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------------

SymbolKind _ordKind(String text) => MathSymbolRegistry.standard.classify(text);

SymbolKind _atomKind(SymbolGroup family) {
  return switch (family) {
    SymbolGroup.bin => SymbolKind.operator,
    SymbolGroup.rel => SymbolKind.relation,
    SymbolGroup.open => SymbolKind.open,
    SymbolGroup.close => SymbolKind.close,
    SymbolGroup.punct || SymbolGroup.inner => SymbolKind.punctuation,
    SymbolGroup.op => SymbolKind.operator,
    SymbolGroup.spacing => SymbolKind.punctuation,
    SymbolGroup.mathord ||
    SymbolGroup.textord ||
    SymbolGroup.accent => SymbolKind.variable,
  };
}

String _functionName(String name) =>
    name.startsWith('\\') ? name.substring(1) : name;

/// Reads the literal name from a plain `\operatorname{...}` body.
///
/// Prefers the exact source slice because the parse body may not carry
/// spaces (KaTeX turns the gap in `\operatorname{lim sup}` into layout, not
/// a symbol). The command and its argument may be separated by whitespace, as
/// in `\operatorname {lim sup}`; the space inside the braces is part of the
/// name. Returns null when the name cannot be spelled safely, so the caller
/// keeps raw LaTeX: `\operatorname{\alpha}` or `\operatorname{a^b}` are valid
/// LaTeX but not a plain [FunctionNode] name. The captured name is not trimmed
/// or collapsed here: [isValidFunctionName] rejects spellings that would change
/// on re-encode instead of silently normalising them.
String? _operatorName(OperatorNameParseNode node, {String? source}) {
  final trimmed = (source ?? '').trim();
  final match = RegExp(
    r'^\\operatorname\*?\s*\{([^{}]*)\}$',
  ).firstMatch(trimmed);
  if (match != null) {
    final name = match.group(1)!;
    return isValidFunctionName(name) ? name : null;
  }
  final buffer = StringBuffer();
  for (final child in node.body) {
    if (child is! SymbolParseNode) return null;
    buffer.write(child.text);
  }
  final name = buffer.toString();
  return isValidFunctionName(name) ? name : null;
}
