/// Spoken text on the controller and the caret context string hooks.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

final class _ContextStrings extends SpokenMathStrings {
  const _ContextStrings();

  @override
  String get startOfContainer => 'debut';

  @override
  String get endOfContainer => 'fin';

  @override
  String beforeToken(String token) => 'avant $token';
}

void main() {
  group('SpokenMathStrings caret context defaults', () {
    test('English defaults are present', () {
      const strings = SpokenMathStrings();
      check(strings.beforeToken('x')).equals('before x');
      check(strings.startOfContainer).equals('start of container');
      check(strings.endOfContainer).equals('end of container');
    });

    test('every caret context phrase is overridable', () {
      const custom = SpokenMath(strings: _ContextStrings());
      check(custom.strings.beforeToken('x')).equals('avant x');
      check(custom.strings.startOfContainer).equals('debut');
      check(custom.strings.endOfContainer).equals('fin');
    });

    test('overrides flow into the caret announcement', () {
      final document = LatexCodec.decode(r'\frac{ab}{c}');
      final fraction = document.root.children.whereType<FractionNode>().first;
      String announce(int offset) =>
          const SpokenMath(strings: _ContextStrings()).caretAnnouncement(
            document,
            MathPosition(
              slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
              offset: offset,
            ),
          )!;
      check(announce(0)).equals('in numerator, debut');
      check(announce(1)).equals('in numerator, avant b');
      check(announce(2)).equals('in numerator, fin');
    });
  });

  group('MathEditingController.spokenText', () {
    test('verbalizes the current document', () {
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      addTearDown(controller.dispose);
      check(controller.spokenText).equals('a over b');
      check(controller.spokenText)
          .equals(const SpokenMath().verbalize(controller.document));
    });

    test('follows document edits but not caret moves', () {
      final controller = MathEditingController(initialLatex: 'x');
      addTearDown(controller.dispose);
      final before = controller.spokenText;
      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      check(controller.spokenText).equals(before);

      controller.selection = MathSelection.collapsed(
        MathPosition(offset: controller.document.root.length),
      );
      controller.insertSymbol('+');
      check(controller.spokenText)
          .equals(const SpokenMath().verbalize(controller.document));
      check(controller.spokenText).equals('x plus');
    });
  });
}
