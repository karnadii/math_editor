/// What the controller publishes can always be loaded again.
///
/// Hosts save `controller.latex`. These cases are edits that used to leave a
/// formula the codec rejects, or a caret that no longer pointed into the
/// document, followed by a seeded walk over every edit the controller offers.
library;

import 'dart:math';

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart' hide expect;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/slot_path.dart' show slotAtPath;

MathEditingController _controller({
  MathConstructPolicy policy = MathConstructPolicy.all,
}) {
  final controller = MathEditingController(
    ids: SequentialIdGenerator(start: 1),
    constructPolicy: policy,
    clipboard: InMemoryMathClipboard(),
  );
  addTearDown(controller.dispose);
  return controller;
}

MathEditingController _inText() {
  final controller = _controller()..insertTextNode();
  'hi'.split('').forEach(controller.typeTextAware);
  return controller;
}

void _checkReopens(MathEditingController controller) {
  final latex = controller.latex;
  check(mathDocumentFromLatex(latex).toLatex(), because: latex).equals(latex);
}

void main() {
  test("typing ' after an exponent keeps the formula loadable", () {
    final controller = _controller();
    'x^2'.split('').forEach(controller.typeCharacter);
    controller
      ..moveCursor(TraversalDirection.right)
      ..typeCharacter("'");
    check(controller.latex).equals("x^2{}'");
    _checkReopens(controller);
  });

  group('with the caret inside text', () {
    for (final (name, edit, latex)
        in <(String, void Function(MathEditingController), String)>[
          ('insertFraction', (c) => c.insertFraction(), r'\text{hi}\frac{}{}'),
          ('insertRadical', (c) => c.insertRadical(), r'\text{hi}\sqrt{}'),
          (
            'insertScript',
            (c) => c.insertScript(superscript: true),
            r'\text{hi}^{}',
          ),
          (
            'insertMatrix',
            (c) => c.insertMatrix('pmatrix'),
            r'\text{hi}\begin{pmatrix}&\\&\end{pmatrix}',
          ),
          (
            'insertCalculatorFunction',
            (c) => c.insertCalculatorFunction('mod'),
            r'\text{hi}\operatorname{mod}\left(\right)',
          ),
          ('insertLatex', (c) => c.insertLatex(r'\alpha'), r'\text{hi}\alpha'),
          (
            'insertSymbol',
            (c) => c.insertSymbol(r'\alpha'),
            r'\text{hi}\alpha',
          ),
          ('insertFunction', (c) => c.insertFunction('sin'), r'\text{hi}\sin'),
          (
            'paste of math',
            (c) => c.paste(r'\frac{1}{2}'),
            r'\text{hi}\frac{1}{2}',
          ),
          (
            'paste of words',
            (c) => c.paste(', 50% [ok]'),
            r'\text{hi,\ 50\%\ [ok]}',
          ),
          ('typeCharacter', (c) => c.typeCharacter('['), r'\text{hi[}'),
          ('typeCharacter /', (c) => c.typeCharacter('/'), r'\text{hi/}'),
          (
            'typeCharacter of several code points',
            (c) => c.typeCharacter('क्षे'),
            r'\text{hiक्षे}',
          ),
        ]) {
      test('$name publishes loadable LaTeX', () {
        final controller = _inText();
        final before = controller.value;
        edit(controller);
        check(controller.latex).equals(latex);
        _checkReopens(controller);
        // Typed characters join the undo step of the text before them.
        if (name.startsWith('type') || name == 'insertSymbol') return;
        controller.undo();
        check(controller.document).equals(before.document);
      });
    }

    test('wrapping selected text leaves the text whole', () {
      final controller = _inText();
      final path = controller.selection.extent.slotPath;
      controller
        ..selection = MathSelection(
          base: MathPosition(slotPath: path, offset: 0),
          extent: MathPosition(slotPath: path, offset: 2),
        )
        ..wrapSelectionInFraction();
      check(controller.latex).equals(r'\text{hi}\frac{}{}');
    });
  });

  group('a grid that grows while typing', () {
    MathEditingController lastCell() =>
        _controller(policy: const MathConstructPolicy(autoGrowMatrix: true))
          ..paste(r'\begin{pmatrix}1&2\\3&4\end{pmatrix}')
          ..moveCursor(TraversalDirection.left);

    test('keeps the caret in the cell being typed in', () {
      final controller = lastCell()
        ..typeCharacter('5')
        ..typeCharacter('6');
      check(controller.latex)
          .equals(r'\begin{pmatrix}1&2&\\3&456&\\&&\end{pmatrix}');
    });

    test('does not strand the caret inside a new structure', () {
      final controller = lastCell()
        ..insertFraction()
        ..typeCharacter('5');
      check(controller.latex)
          .equals(r'\begin{pmatrix}1&2&\\3&4\frac{5}{}&\\&&\end{pmatrix}');
    });
  });

  group('constructPolicy', () {
    const deep = MathConstructPolicy(maxConstructDepth: 4);
    final latex = '${r'\sqrt{' * 8}x${'}' * 8}';

    test('rejects an over-deep initial document like latex= does', () {
      check(
        () => MathEditingController(initialLatex: latex, constructPolicy: deep),
      ).throws<LatexDecodeException>();
      check(() => _controller(policy: deep).latex = latex)
          .throws<LatexDecodeException>();
    });

    test('gates insertNode and starred grids', () {
      final controller = _controller(policy: MathConstructPolicy.calculator);
      controller
        ..insertNode(controller.nodes.matrix('pmatrix'))
        ..insertLatex(r'\begin{pmatrix*}[r]1&2\end{pmatrix*}');
      check(controller.latex).isEmpty;
      controller.insertNode(controller.nodes.matrix('cases'));
      check(controller.latex).isNotEmpty;
    });
  });

  test('unwrapping text keeps a percent sign from hiding the rest', () {
    final controller = _controller()
      ..insertFraction()
      ..insertTextNode()
      ..typeTextAware('%')
      ..moveCursor(TraversalDirection.left)
      ..smartBackspace();
    _checkReopens(controller);
  });

  group('any sequence of edits', () {
    const policies = <MathConstructPolicy>[
      MathConstructPolicy.all,
      MathConstructPolicy.calculator,
      MathConstructPolicy(autoGrowMatrix: true, leftRightIntoTopSlot: true),
    ];
    for (final (index, policy) in policies.indexed) {
      test('policy $index stays loadable, undoable and selectable', () {
        for (var seed = 0; seed < 250; seed++) {
          _walk(Random(seed), policy, 'policy $index seed $seed');
        }
      });
    }
  });
}

const _characters = "0123456789abcxyzefdinos+-*/=<>()[]|,.^_! :;~%&'";
const _pastes = <String>[
  r'\frac{1}{2}',
  r'x^2',
  r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
  r'\begin{cases}x&y\\1&2\end{cases}',
  r'\ce{H2O}',
  r'\text{hi there}',
  r'\sum_{n=1}^{\infty}n',
  r'\left[1,2\right)',
  r'{\color{red}x}',
  r'\begin{aligned}a&=b\\c&=d\end{aligned}',
  r'f(x)=x^2',
  r'\frac',
];

void _walk(Random random, MathConstructPolicy policy, String name) {
  final c = MathEditingController(
    ids: SequentialIdGenerator(start: 1),
    constructPolicy: policy,
    clipboard: InMemoryMathClipboard(),
  );
  T pick<T>(List<T> values) => values[random.nextInt(values.length)];
  final edits = <void Function()>[
    c.smartBackspace,
    c.deleteForward,
    c.deleteToSlotStart,
    c.deleteToSlotEnd,
    c.smartTab,
    c.undo,
    c.redo,
    c.insertFraction,
    c.insertRadical,
    c.insertSquare,
    c.wrapSelectionInFraction,
    c.addMatrixRow,
    c.addMatrixColumn,
    c.removeMatrixRow,
    c.removeMatrixColumn,
    c.duplicateMatrixRow,
    c.duplicateMatrixColumn,
    () => c.insertScript(superscript: random.nextBool()),
    () => c.insertMatrix(pick(<String>['pmatrix', 'cases', 'aligned'])),
    () => c.insertCalculatorFunction('mod', binary: random.nextBool()),
    () => c.moveCursor(
      pick(<TraversalDirection>[
        TraversalDirection.left,
        TraversalDirection.right,
      ]),
      extend: random.nextBool(),
    ),
    () => c.paste(pick(_pastes)),
  ];
  for (var step = 0; step < 25; step++) {
    if (random.nextInt(3) == 0) {
      c.typeCharacter(_characters[random.nextInt(_characters.length)]);
    } else {
      pick(edits)();
    }
    final because = '$name step $step';
    check(
      () => mathDocumentFromLatex(c.latex),
      because: '$because: ${c.latex}',
    ).returnsNormally();
    for (final end in <MathPosition>[c.selection.base, c.selection.extent]) {
      check(
        slotAtPath(c.document, end.slotPath).length,
        because: because,
      ).isGreaterOrEqual(end.offset);
    }
    final ids = <String>{};
    void visit(MathSlot slot) {
      for (final node in slot.children) {
        check(ids.add(node.id), because: '$because: duplicate id').isTrue;
        node.slots.forEach(visit);
      }
    }

    visit(c.document.root);
  }
  while (c.canUndo) {
    c.undo();
  }
  check(c.latex, because: '$name after undoing everything').isEmpty;
  c.dispose();
}
