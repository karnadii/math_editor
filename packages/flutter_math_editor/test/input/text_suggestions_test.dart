/// Inside `\text{}` Gboard's suggestion strip and glide
/// typing were unavailable because the connection always sent
/// `enableSuggestions: false`. A system-keyboard connection now enables
/// suggestions while the caret is inside a text body and disables them again
/// outside it, without re-attaching (the keyboard stays up).
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, SlotSegment, TextNode;

final class _Recorder {
  final List<String> methods = <String>[];
  Object? lastAttach;
  Object? lastUpdate;

  void install(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.textInput,
      (call) async {
        methods.add(call.method);
        if (call.method == 'TextInput.setClient') lastAttach = call.arguments;
        if (call.method == 'TextInput.updateConfig') {
          lastUpdate = call.arguments;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.textInput,
        null,
      ),
    );
  }
}

bool _suggestions(Object? args) =>
    ((args as Map<Object?, Object?>)['enableSuggestions'] ?? false) as bool;

void main() {
  testWidgets('suggestions follow the caret in and out of \\text{}', (
    tester,
  ) async {
    final recorder = _Recorder()..install(tester);
    final controller = MathEditingController(initialLatex: r'x+\text{caf}');
    final focus = FocusNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MathField(
            controller: controller,
            focusNode: focus,
            keyboardType: MathKeyboardType.system,
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();

    // Attached with the caret outside text: suggestions stay off.
    final attach = (recorder.lastAttach as List<Object?>)[1];
    check(_suggestions(attach)).equals(false);

    final text = controller.document.root.children.whereType<TextNode>().single;
    controller.selection = MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
        offset: text.body.length,
      ),
    );
    await tester.pump();
    check(recorder.methods).contains('TextInput.updateConfig');
    check(_suggestions(recorder.lastUpdate)).equals(true);

    controller.selection = MathSelection.collapsed(MathPosition(offset: 1));
    await tester.pump();
    check(_suggestions(recorder.lastUpdate)).equals(false);
    // The keyboard was never re-attached or hidden by the toggle.
    check(recorder.methods.where((m) => m == 'TextInput.setClient').length)
        .equals(1);
  });
}
