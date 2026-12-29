/// The letters of a `\text{…}` body.
///
/// A body holds one [SymbolNode] per letter as a reader sees it, not per
/// Unicode code point: `é` may be an `e` and an accent, and a Thai consonant
/// carries its vowel and tone mark. So the caret never stops inside a letter
/// and Backspace never leaves half of one, as in every other text field.
library;

import 'package:characters/characters.dart';
import 'package:collection/collection.dart';

import 'ast.dart';

/// Whether [text] is one letter with everything that belongs to it.
bool isOneLetter(String text) => text.characters.length == 1;

/// Joins neighbouring text symbols of [nodes] that make up one letter.
///
/// The joined letter keeps the id of its first part.
List<MathNode> joinLetters(List<MathNode> nodes) {
  final result = <MathNode>[];
  for (final node in nodes) {
    final previous = result.lastOrNull;
    if (previous is SymbolNode &&
        node is SymbolNode &&
        previous.kind == SymbolKind.text &&
        node.kind == SymbolKind.text &&
        isOneLetter(previous.value + node.value)) {
      result.last = SymbolNode(
        id: previous.id,
        value: previous.value + node.value,
        kind: SymbolKind.text,
      );
    } else {
      result.add(node);
    }
  }
  return result;
}
