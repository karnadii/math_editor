/// One formula, four ways in: hardware keys, the virtual keyboard's input
/// port, pasted plain text and explicit LaTeX.
///
/// Every way must export the same meaning, or fail with the same error. The
/// places where they differ on purpose are listed with the reason, so a new
/// difference fails here.
library;

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart'
    show MathFieldState;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/export.dart';

enum _Route { hardware, virtual, paste, latex }

const _options = MathExportOptions(userFunctionNames: <String>{'f'});

/// The meaning of the formula, or the codes of its errors.
String _meaning(MathEditingController controller) {
  final result = MathExportConverter(options: _options)
      .convertDocument(controller.document);
  final node = result.node;
  return node == null
      ? result.errors.map((error) => error.code.name).join(',')
      : jsonEncode(MathExportJson.toJson(node));
}

/// Enters one formula by [route]. `→` in [typed] is the right arrow key.
Future<String> _enter(
  WidgetTester tester,
  _Route route, {
  required String typed,
  required String text,
  required String latex,
}) async {
  final controller = MathEditingController();
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          key: UniqueKey(),
          controller: controller,
          focusNode: focus,
          clipboard: InMemoryMathClipboard(),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  switch (route) {
    case _Route.hardware:
      for (final character in typed.split('')) {
        if (character == '→') {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        } else {
          await tester.sendKeyEvent(
            LogicalKeyboardKey.keyA,
            character: character,
          );
        }
        await tester.pump();
      }
    case _Route.virtual:
      final input = tester
          .state<MathFieldState>(find.byType(MathField))
          .keyboardInput;
      for (final character in typed.split('')) {
        switch (character) {
          case '→':
            input.move(TraversalDirection.right);
          case '^' || '_':
            input.insertScript(superscript: character == '^');
          case '/':
            input.insertFraction();
          default:
            input.typeCharacter(character);
        }
      }
    case _Route.paste:
      controller.paste(text);
    case _Route.latex:
      controller.latex = latex;
  }
  await tester.pump();
  final meaning = _meaning(controller);
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
  focus.dispose();
  return meaning;
}

/// What is typed, the same as plain text, the same as LaTeX, and the meaning.
typedef _Case = (String typed, String text, String latex, String meaning);

const _same = <String, List<_Case>>{
  'powers': <_Case>[
    ('2^10', '2^10', '2^{10}', '["Expression",["Power",2,10]]'),
    ('2^10+1', '2^10+1', '2^{10}+1', '["Expression",["Add",["Power",2,10],1]]'),
    ('x^-1', 'x^-1', 'x^{-1}', '["Expression",["Power","x",["Negate",1]]]'),
    ('e^-x', 'e^-x', 'e^{-x}', '["Expression",["Power","e",["Negate","x"]]]'),
    ('2^0.5', '2^0.5', '2^{0.5}', '["Expression",["Power",2,0.5]]'),
    ('2^3^2', '2^3^2', '2^{3^2}', '["Expression",["Power",2,["Power",3,2]]]'),
    ('-x^2', '-x^2', '-x^2', '["Expression",["Negate",["Power","x",2]]]'),
    ('(-2)^2', '(-2)^2', '(-2)^2', '["Expression",["Power",["Negate",2],2]]'),
    (
      'x^(n+1)',
      'x^(n+1)',
      'x^{n+1}',
      '["Expression",["Power","x",["Add","n",1]]]',
    ),
  ],
  'functions': <_Case>[
    ('sin x', 'sin x', r'\sin x', '["Expression",["Sin","x"]]'),
    ('sin(x)', 'sin(x)', r'\sin(x)', '["Expression",["Sin","x"]]'),
    ('sin(-1)', 'sin(-1)', r'\sin(-1)', '["Expression",["Sin",["Negate",1]]]'),
    (
      'sin x^2',
      'sin x^2',
      r'\sin x^2',
      '["Expression",["Sin",["Power","x",2]]]',
    ),
    (
      'sin x-1',
      'sin x-1',
      r'\sin x-1',
      '["Expression",["Subtract",["Sin","x"],1]]',
    ),
    (
      'sin^2→x',
      'sin^2 x',
      r'\sin^2 x',
      '["Expression",["Power",["Sin","x"],2]]',
    ),
    ('sin^-1→x', 'sin^-1 x', r'\sin^{-1}x', '["Expression",["Asin","x"]]'),
    ('sqrt(4)', 'sqrt(4)', r'\sqrt{4}', '["Expression",["Sqrt",4]]'),
    ('log_2→(8)', 'log2(8)', r'\log_2(8)', '["Expression",["Log",2,8]]'),
    ('|x|', '|x|', '|x|', '["Expression",["Abs","x"]]'),
  ],
  'factorials': <_Case>[
    ('3!', '3!', '3!', '["Expression",["Factorial",3]]'),
    ('3!!', '3!!', '3!!', '["Expression",["DoubleFactorial",3]]'),
    ('(3!)!', '(3!)!', '(3!)!', '["Expression",["Factorial",["Factorial",3]]]'),
    ('x!^2', 'x!^2', 'x!^2', '["Expression",["Power",["Factorial","x"],2]]'),
  ],
  'degrees': <_Case>[
    ('30°', '30°', r'30^\circ', '["Expression",["Multiply",30,"degree"]]'),
    (
      'sin 30°',
      'sin 30°',
      r'\sin 30\degree',
      '["Expression",["Sin",["Multiply",30,"degree"]]]',
    ),
  ],
  'graphing calls': <_Case>[
    (
      'f(x)=x^2',
      'f(x)=x^2',
      'f(x)=x^2',
      '["Function","f",["x"],["Power","x",2]]',
    ),
    ('f(2)', 'f(2)', 'f(2)', '["Expression",["Call","f",2]]'),
    (
      '2f(x)+1',
      '2f(x)+1',
      '2f(x)+1',
      '["Expression",["Add",["Multiply",2,["Call","f","x"]],1]]',
    ),
    (
      'x(x+1)',
      'x(x+1)',
      'x(x+1)',
      '["Expression",["Multiply","x",["Add","x",1]]]',
    ),
  ],
  'fractions and relations': <_Case>[
    ('1/2', '1/2', r'\frac{1}{2}', '["Expression",["Divide",1,2]]'),
    (
      '(x+1)/2',
      '(x+1)/2',
      r'\frac{x+1}{2}',
      '["Expression",["Divide",["Add","x",1],2]]',
    ),
    (
      '1/x→+1',
      '1/x+1',
      r'\frac{1}{x}+1',
      '["Expression",["Add",["Divide",1,"x"],1]]',
    ),
    ('x>=1', 'x>=1', r'x\ge 1', '["GreaterEqual","x",1]'),
    ('2*3', '2*3', r'2\cdot 3', '["Expression",["Multiply",2,3]]'),
  ],
  'errors': <_Case>[
    ('sin +1', 'sin +1', r'\sin +1', 'missingFunctionArgument'),
    ('2+', '2+', '2+', 'missingOperand'),
    ('*3', '*3', r'\cdot 3', 'unexpectedToken'),
    ('3!!!', '3!!!', '3!!!', 'unsupportedConstruct'),
    ('1.5.2', '1.5.2', '1.5.2', 'malformedNumber'),
  ],
};

/// Where the ways in differ on purpose: the reason, then the meaning by route.
const _different =
    <
      (
        String reason,
        String typed,
        String text,
        String latex,
        Map<_Route, String>,
      )
    >[
      (
        'TeX takes one character as an exponent, a calculator the whole number',
        '2^10',
        '2^10',
        '2^10',
        <_Route, String>{
          _Route.hardware: '["Expression",["Power",2,10]]',
          _Route.paste: '["Expression",["Power",2,10]]',
          _Route.latex: '["Expression",["Multiply",["Power",2,1],0]]',
        },
      ),
      (
        'typing stays in the denominator until the caret leaves it, and shows it',
        '1/2x',
        '1/2x',
        r'\frac{1}{2x}',
        <_Route, String>{
          _Route.hardware: '["Expression",["Divide",1,["Multiply",2,"x"]]]',
          _Route.paste: '["Expression",["Multiply",["Divide",1,2],"x"]]',
          _Route.latex: '["Expression",["Divide",1,["Multiply",2,"x"]]]',
        },
      ),
      (
        'typing shows its reading at once and can be undone, pasted text is a '
            'factorial as often as a relation',
        '3!=6',
        '3!=6',
        r'3\ne 6',
        <_Route, String>{
          _Route.hardware: '["NotEqual",3,6]',
          _Route.paste: '["Equal",["Factorial",3],6]',
          _Route.latex: '["NotEqual",3,6]',
        },
      ),
      (
        'typing closes a parenthesis as it opens',
        '(1+2',
        '(1+2',
        '(1+2',
        <_Route, String>{
          _Route.hardware: '["Expression",["Add",1,2]]',
          _Route.paste: 'unmatchedDelimiter',
          _Route.latex: 'unmatchedDelimiter',
        },
      ),
      (
        'typing shows 31 before the fraction is there, pasted text has a space '
            'that says where the whole number ends',
        '3 1/2',
        '3 1/2',
        r'3\frac{1}{2}',
        <_Route, String>{
          _Route.hardware: '["Expression",["Divide",31,2]]',
          _Route.paste: '["Expression",["Add",3,["Divide",1,2]]]',
          _Route.latex: '["Expression",["Add",3,["Divide",1,2]]]',
        },
      ),
      (
        'a typed name waits for the character after it',
        '2pi',
        '2pi',
        r'2\pi',
        <_Route, String>{
          _Route.hardware: '["Expression",["Multiply",["Multiply",2,"p"],"i"]]',
          _Route.paste: '["Expression",["Multiply",2,"pi"]]',
          _Route.latex: '["Expression",["Multiply",2,"pi"]]',
        },
      ),
    ];

void main() {
  for (final MapEntry(key: group, value: cases) in _same.entries) {
    testWidgets('$group mean the same by every way in', (tester) async {
      for (final (typed, text, latex, meaning) in cases) {
        for (final route in _Route.values) {
          check(
            await _enter(tester, route, typed: typed, text: text, latex: latex),
            because: '$typed by ${route.name}',
          ).equals(meaning);
        }
      }
    });
  }

  testWidgets('a signed argument is read alike by every way in', (
    tester,
  ) async {
    for (final (typed, latex) in <(String, String)>[
      ('sin -1', r'\sin -1'),
      ('sin-1', r'\sin-1'),
      ('ln -x+1', r'\ln -x+1'),
      ('sin -', r'\sin -'),
    ]) {
      final meanings = <String>{
        for (final route in _Route.values)
          await _enter(tester, route, typed: typed, text: typed, latex: latex),
      };
      check(meanings, because: '$typed: $meanings').length.equals(1);
    }
  });

  testWidgets('the known differences stay as they are', (tester) async {
    for (final (reason, typed, text, latex, meanings) in _different) {
      for (final route in _Route.values) {
        check(
          await _enter(tester, route, typed: typed, text: text, latex: latex),
          because: '$typed by ${route.name}: $reason',
        ).equals(
          // The virtual keyboard uses the hardware keys' own path.
          meanings[route == _Route.virtual ? _Route.hardware : route]!,
        );
      }
    }
  });
}
