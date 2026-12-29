/// A typed name that becomes the real thing, and the way back.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathConstructPolicy;

MathEditingController _typed(
  String text, {
  MathConstructPolicy policy = MathConstructPolicy.all,
}) {
  final controller = MathEditingController(constructPolicy: policy);
  addTearDown(controller.dispose);
  _type(controller, text);
  return controller;
}

void _type(MathEditingController controller, String text) =>
    text.split('').forEach(controller.typeCharacter);

void main() {
  group('a name and its opener', () {
    for (final (typed, latex) in const <(String, String)>[
      ('sin(2x)+1', r'\sin\left(2x\right)+1'),
      ('sqrt(x+1)/2', r'\frac{\sqrt{x+1}}{2}'),
      ('cbrt(8)+1', r'\sqrt[3]{8}+1'),
      ('abs(x-1)=2', r'\left|x-1\right|=2'),
      ('sqrt((x+1)y)+1', r'\sqrt{\left(x+1\right)y}+1'),
      ('sum_n', r'\sum_n'),
      ('prod^3', r'\prod^3'),
      ('int_0', r'\int_0'),
      ('lim_x', r'\lim_x'),
      ('sum n', r'\sum n'),
      ('sin(sqrt(x))', r'\sin\left(\sqrt{x}\right)'),
    ]) {
      test('$typed types $latex', () {
        check(_typed(typed).latex).equals(latex);
      });
    }

    test('one undo step takes the whole structure back', () {
      final controller = _typed('sqrt(')..undo();
      check(controller.latex).equals('sqrt');
    });

    test('the calculator prefill reaches a typed sum', () {
      final controller = _typed(
        'sum_1',
        policy: MathConstructPolicy.calculator,
      );
      check(controller.latex).equals(r'\sum_{n=1}');
    });
  });

  group('names that are variables too', () {
    for (final typed in const <String>['int+1', 'sum=2', 'abs+1', 'lim-x']) {
      test('$typed stays letters', () {
        check(_typed(typed).latex).equals(typed);
      });
    }
  });

  group('taking a name back', () {
    test('Backspace right after brings the letters back', () {
      final controller = _typed('sin(')..smartBackspace();
      check(controller.latex).equals('sin');
      // The same key again means it: these are three variables.
      _type(controller, '(x)');
      check(controller.latex).equals(r'sin\left(x\right)');
    });

    test('Backspace takes back a structure too', () {
      final controller = _typed('sqrt(')..smartBackspace();
      check(controller.latex).equals('sqrt');
      _type(controller, '(');
      check(controller.latex).equals(r'sqrt\left(\right)');
    });

    test('another character after Backspace converts as usual', () {
      // The `+` was the mistake, not the π.
      final controller = _typed('pi+')..smartBackspace();
      check(controller.latex).equals('pi');
      _type(controller, '-1');
      check(controller.latex).equals(r'\pi-1');
    });

    test('Undo keeps the letters whatever comes next', () {
      final controller = _typed('sin(')..undo();
      _type(controller, '+x');
      check(controller.latex).equals('sin+x');
      controller.commitTypedName();
      check(controller.latex).equals('sin+x');
    });

    test('a longer name after it converts again', () {
      final controller = _typed('sin(')..undo();
      _type(controller, 'h(');
      check(controller.latex).equals(r'\sinh\left(\right)');
    });

    test('Backspace deletes as before once something was typed', () {
      final controller = _typed('sin(x')..smartBackspace();
      check(controller.latex).equals(r'\sin\left(\right)');
    });

    test('leaving kept letters does not convert them', () {
      final controller = _typed('sin(')..smartBackspace();
      controller.commitTypedName();
      check(controller.latex).equals('sin');
    });
  });

  group('a closing parenthesis', () {
    test('leaves a root made with its key', () {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      controller.insertRadical();
      _type(controller, 'x)+1');
      check(controller.latex).equals(r'\sqrt{x}+1');
    });

    test('stays a symbol where nothing is open', () {
      check(_typed('x)').latex).equals('x)');
    });
  });
}
