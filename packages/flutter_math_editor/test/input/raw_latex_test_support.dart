/// Shared user-level drivers for raw-LaTeX field regressions.
library;

import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextRange, TextSelection;
import 'package:flutter/widgets.dart' show FocusNode, ValueChanged;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show MathNode, MathSlot, RawLatexNode, SymbolNode, TextNode;

/// Pumps a focused system-keyboard field and returns its focus node.
Future<FocusNode> pumpRawField(
  WidgetTester tester,
  MathEditingController controller, {
  MathClipboard? clipboard,
  ValueChanged<String>? onChanged,
  ValueChanged<String>? onSubmit,
  bool readOnly = false,
  bool enabled = true,
}) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          clipboard: clipboard,
          onChanged: onChanged,
          onSubmitted: onSubmit,
          readOnly: readOnly,
          enabled: enabled,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return focus;
}

/// Double-taps the painted center of [raw].
Future<void> doubleTapRaw(WidgetTester tester, RawLatexNode raw) async {
  final box = tester.renderObject<RenderMathEditableBox>(
    find
        .descendant(
          of: find.byType(MathField),
          matching: find.byType(RenderMathEditable),
        )
        .first,
  );
  final hits = box.hitMap.hitBoxes.where(
    (candidate) => candidate.ref.nodeId == raw.id,
  );
  final point = hits.isEmpty
      ? box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2))
      : box.localToGlobal(hits.first.rect.center);
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

/// Finds the first raw node in document order.
RawLatexNode firstRaw(MathEditingController controller) {
  RawLatexNode? visit(MathSlot slot) {
    for (final node in slot.children) {
      if (node is RawLatexNode) return node;
      for (final child in node.slots) {
        final found = visit(child);
        if (found != null) return found;
      }
    }
    return null;
  }

  return visit(controller.document.root)!;
}

/// Finds the same-id transient source node anywhere in the document.
TextNode sourceNode(MathEditingController controller, String id) {
  TextNode? visit(MathSlot slot) {
    for (final node in slot.children) {
      if (node is TextNode && node.id == id) return node;
      for (final child in node.slots) {
        final found = visit(child);
        if (found != null) return found;
      }
    }
    return null;
  }

  return visit(controller.document.root)!;
}

/// Reads the plain source held by a transient text node.
String sourceOf(MathEditingController controller, String id) => sourceNode(
  controller,
  id,
).body.children.map((node) => (node as SymbolNode).value).join();

/// Returns the platform's current mirror text.
String platformText(WidgetTester tester) =>
    tester.testTextInput.editingState!['text']! as String;

/// Reports one complete platform editing value.
Future<void> updatePlatform(
  WidgetTester tester,
  String text, {
  TextRange composing = TextRange.empty,
  TextSelection? selection,
}) async {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: selection ?? TextSelection.collapsed(offset: text.length),
      composing: composing,
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// Sends one hardware key, optionally with a modifier or printable character.
Future<void> pressKey(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  bool shift = false,
  String? character,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key, character: character);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

/// Finds every node in document order.
List<MathNode> allNodes(MathEditingController controller) {
  final result = <MathNode>[];
  void visit(MathSlot slot) {
    for (final node in slot.children) {
      result.add(node);
      for (final child in node.slots) {
        visit(child);
      }
    }
  }

  visit(controller.document.root);
  return result;
}
