/// The lowering cache keys on the decimal separator.
///
/// A cached subtree lowered with the dot must never be reused when the host
/// switches to the comma (or back), while an unchanged separator keeps
/// reusing the same parse nodes.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show CachedKatexLowering;
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/math_editor_core.dart';

/// Every symbol text in [nodes], in tree order.
List<String> _texts(List<ParseNode> nodes) {
  final texts = <String>[];
  void visit(ParseNode node) {
    if (node is SymbolParseNode) texts.add(node.text);
    for (final child in _children(node)) {
      visit(child);
    }
  }

  for (final node in nodes) {
    visit(node);
  }
  return texts;
}

/// The direct children of container parse nodes.
Iterable<ParseNode> _children(ParseNode node) => switch (node) {
  HtmlParseNode(:final body) => body,
  OrdGroupParseNode(:final body) => body,
  HtmlMathmlParseNode(:final html) => html,
  MclassParseNode(:final body) => body,
  _ => const <ParseNode>[],
};

/// The parse node of the only decimal point in [nodes].
ParseNode _decimalNode(List<ParseNode> nodes) {
  ParseNode? found;
  void visit(ParseNode node) {
    if (node is SymbolParseNode && (node.text == '.' || node.text == ',')) {
      found = node;
    }
    for (final child in _children(node)) {
      visit(child);
    }
  }

  for (final node in nodes) {
    visit(node);
  }
  return found!;
}

void main() {
  final document = LatexCodec.decode('3.14');

  test('a cached dot is not reused for a comma', () {
    final cache = CachedKatexLowering();
    check(_texts(cache.lower(document)))
        .deepEquals(<String>['3', '.', '1', '4']);
    check(
      _texts(
        cache.lower(document, decimalSeparator: MathDecimalSeparator.comma),
      ),
    ).deepEquals(<String>['3', ',', '1', '4']);
  });

  test('switching back re-lowers instead of keeping the comma', () {
    final cache = CachedKatexLowering();
    cache.lower(document, decimalSeparator: MathDecimalSeparator.comma);
    check(_texts(cache.lower(document)))
        .deepEquals(<String>['3', '.', '1', '4']);
  });

  test('an unchanged separator reuses the same parse nodes', () {
    final cache = CachedKatexLowering();
    final first = _decimalNode(
      cache.lower(document, decimalSeparator: MathDecimalSeparator.comma),
    );
    final second = _decimalNode(
      cache.lower(document, decimalSeparator: MathDecimalSeparator.comma),
    );
    check(identical(first, second)).isTrue;
    check(cache.cachedNodeCount).equals(4);
  });

  test('a separator change replaces only the affected entry', () {
    final cache = CachedKatexLowering();
    final dot = _decimalNode(cache.lower(document));
    final comma = _decimalNode(
      cache.lower(document, decimalSeparator: MathDecimalSeparator.comma),
    );
    check(identical(dot, comma)).isFalse;
    check(cache.cachedNodeCount).equals(4);
  });
}
