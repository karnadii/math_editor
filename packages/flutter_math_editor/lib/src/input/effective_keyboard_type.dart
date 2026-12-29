/// Keyboard-mode resolution for text mode.
///
/// A caret inside a `TextNode` body no longer changes the keyboard mode: the
/// hosted `MathKeyboard` stays visible and is the only keyboard in `custom`
/// mode, while an explicitly requested [MathKeyboardType.system] keeps the OS
/// soft keyboard. Kept in its own library so `MathField` needs only one import
/// and a `MathKeyboardViewInsets` host can make the same decision.
library;

import 'package:math_editor_core/math_editor_core.dart'
    show MathDocument, MathPosition, TextNode;

import '../controller/math_editing_controller.dart' show MathEditingController;
import '../foundation/math_keyboard_type.dart' show MathKeyboardType;

/// Whether [caret] sits inside the body slot of a [TextNode].
///
/// Each segment of a caret path names the node whose slot is entered, so
/// walking the segments covers both the direct `\text{…}` case and a caret in
/// a structure nested inside a text body. A stale segment that no longer
/// resolves returns false rather than throwing, which keeps keyboard
/// resolution safe during an edit rebuild.
bool caretIsInTextMode(MathDocument document, MathPosition caret) {
  var children = document.root.children;
  for (final segment in caret.slotPath) {
    final index = children.indexWhere((node) => node.id == segment.nodeId);
    if (index < 0) return false;
    final owner = children[index];
    if (owner is TextNode && segment.slotIndex == 0) return true;
    final slots = owner.slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) {
      return false;
    }
    children = slots[segment.slotIndex].children;
  }
  return false;
}

/// The keyboard type a math field should actually use.
///
/// Returns [requested] resolved for the current platform. A caret inside a
/// `TextNode` does **not** force [MathKeyboardType.system] any more: in
/// `custom` mode the hosted math keyboard stays and its keys edit the text
/// body, and only an explicit [MathKeyboardType.system] request raises the
/// device keyboard.
///
/// [controller] is kept in the signature for source compatibility; callers
/// that need the caret-aware decision use [caretIsInTextMode] directly.
MathKeyboardType effectiveKeyboardType(
  MathEditingController controller,
  MathKeyboardType requested,
) => requested.resolve();
