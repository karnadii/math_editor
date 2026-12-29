/// Keeps `\text{…}` bodies free of math.
///
/// LaTeX has no math inside `\text{…}`: a fraction, a script or a command
/// such as `\alpha` written there cannot be decoded again. Characters stay in
/// the text; anything else is placed just after it, which is what the math
/// keyboard already does before a structure key.
library;

import '../model/ast.dart';
import '../model/math_document.dart';
import '../model/text_letters.dart' show isOneLetter;
import '../selection/math_position.dart';
import '../selection/math_selection.dart';
import '../selection/slot_segment.dart';
import 'editor_state.dart';

/// The path of the slot holding the outermost [TextNode] that [path] enters,
/// with the offset just after that node, or null outside text.
MathPosition? _afterText(MathDocument document, List<SlotSegment> path) {
  var slot = document.root;
  for (var i = 0; i < path.length; i++) {
    final segment = path[i];
    final index = slot.children.indexWhere((node) => node.id == segment.nodeId);
    if (index < 0) return null;
    final owner = slot.children[index];
    if (owner is TextNode) {
      return MathPosition(slotPath: path.sublist(0, i), offset: index + 1);
    }
    final slots = owner.slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) return null;
    slot = slots[segment.slotIndex];
  }
  return null;
}

/// Whether the slot addressed by [path] is, or is inside, a `\text{…}` body.
bool isInTextBody(MathDocument document, List<SlotSegment> path) =>
    _afterText(document, path) != null;

/// Moves a caret or selection inside a `\text{…}` body to just after it.
///
/// Returns [state] unchanged when the selection is not inside one text body.
EditorState leaveTextBody(EditorState state) {
  final selection = state.selection.normalized(state.document);
  if (!isInTextBody(state.document, selection.base.slotPath)) return state;
  final after = _afterText(state.document, selection.extent.slotPath);
  if (after == null) return state;
  return EditorState(
    document: state.document,
    selection: MathSelection.collapsed(after),
  );
}

/// [nodes] as the literal characters a text body can hold, or null when any
/// of them is math.
List<MathNode>? asTextCharacters(List<MathNode> nodes) {
  final characters = <MathNode>[];
  for (final node in nodes) {
    if (node is! SymbolNode) return null;
    if (node.kind == SymbolKind.text) {
      characters.add(node);
      continue;
    }
    // `\%` and the other escapes stand for one character; `\alpha` is math.
    final value = _escapedCharacter.hasMatch(node.value)
        ? node.value.substring(1)
        : node.value;
    if (!isOneLetter(value)) return null;
    characters.add(
      SymbolNode(id: node.id, value: value, kind: SymbolKind.text),
    );
  }
  return characters;
}

final RegExp _escapedCharacter = RegExp(r'^\\[%&#$_{}]$');
