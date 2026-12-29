import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;
import 'package:flutter_test/flutter_test.dart';

import 'redesign_support.dart' show pumpRedesign, resetSurface;
import 'support/test_fonts.dart' show loadKeyboardFonts;

/// One formula and the gestures that type it.
///
/// A gesture is a key id (`digit-7`, on the page that shows), or one of:
/// `^plus:0` hold a key and slide to its first alternate, `~fx:sin` press the
/// key of a page, slide to a key there and let go.
typedef _Formula = ({String name, String gestures, String latex, int count});

const List<_Formula> _formulas = <_Formula>[
  (
    name: 'line',
    gestures: 'y equals digit-2 x plus digit-1',
    latex: 'y=2x+1',
    count: 6,
  ),
  (
    name: 'quadratic',
    gestures: 'x square plus digit-5 x plus digit-6 equals digit-0',
    latex: 'x^2+5x+6=0',
    count: 9,
  ),
  (
    name: 'quadratic formula',
    gestures:
        'x equals fraction minus ^y:1 ^plus:0 sqrt ^y:1 square minus digit-4 '
        '^y:0 ^y:2 right right digit-2 ^y:0',
    latex: r'x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}',
    count: 17,
  ),
  (
    name: 'Pythagoras',
    gestures: 'page-abc a ^power:0 plus b ^power:0 equals c ^power:0',
    latex: 'a^2+b^2=c^2',
    count: 9,
  ),
  (
    name: 'sine',
    gestures: '~fx:sin lparen digit-2 x rparen',
    latex: r'\sin\left(2x\right)',
    count: 5,
  ),
  (
    name: 'exponential',
    gestures: '~abc:e power minus x',
    latex: 'e^{-x}',
    count: 4,
  ),
  (
    name: 'area of a circle',
    gestures: 'page-abc ^a:1 equals ^p:0 r ^power:0',
    latex: r'A=\pi r^2',
    count: 6,
  ),
  (
    name: 'integral',
    gestures: '~fx:integral digit-0 right digit-1 right x square ~abc:d x',
    latex: r'\int_0^1x^2dx',
    count: 9,
  ),
  (
    name: 'limit',
    gestures: '~fx:limit x ~fx:to digit-0 right fraction ~fx:sin x right x',
    latex: r'\lim_{x\to0}\frac{\sin x}{x}',
    count: 10,
  ),
  (
    name: 'sum',
    gestures:
        '~fx:sum ^x:2 equals digit-1 right digit-1 digit-0 right '
        '^x:2 square',
    latex: r'\sum_{n=1}^{10}n^2',
    count: 10,
  ),
  (
    name: 'angle',
    gestures: 'page-abc ^q:0 equals page-123 fraction pi right digit-4',
    latex: r'\theta=\frac{\pi}{4}',
    count: 8,
  ),
  (
    name: 'matrix',
    gestures: '~fx:pmatrix digit-1 right digit-2 right digit-3 right digit-4',
    latex: r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
    count: 8,
  ),
  (
    name: 'inequality',
    gestures: 'digit-2 x ^equals:0 digit-6',
    latex: '2x<6',
    count: 4,
  ),
  (
    name: 'difference',
    gestures: 'page-abc a ^plus:0 b',
    latex: 'a-b',
    count: 4,
  ),
];

void main() {
  setUpAll(loadKeyboardFonts);

  for (final formula in _formulas) {
    testWidgets('${formula.name}: ${formula.count} gestures', (tester) async {
      resetSurface(tester);
      final controller = await pumpRedesign(tester, size: const Size(390, 700));
      addTearDown(controller.dispose);

      final gestures = formula.gestures.split(' ');
      for (final gesture in gestures) {
        await _perform(tester, gesture);
      }

      check(controller.latex).equals(formula.latex);
      check(gestures.length).equals(formula.count);
    });
  }
}

/// The key [id] of the page that shows.
Finder _key(String id) => find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> &&
      key.value.startsWith('math-key-') &&
      key.value.endsWith('.$id');
});

Future<void> _perform(WidgetTester tester, String gesture) async {
  final name = gesture.substring(1);
  switch (gesture[0]) {
    case '^':
      final [id, index] = name.split(':');
      final touch = await tester.startGesture(tester.getCenter(_key(id)));
      await tester.pump(const Duration(milliseconds: 400));
      await touch.moveTo(
        tester.getCenter(
          find.byKey(LayeredKeyboardWidgetKeys.alternateCell(int.parse(index))),
        ),
      );
      await tester.pump();
      await touch.up();
    case '~':
      final [page, id] = name.split(':');
      final touch = await tester.startGesture(
        tester.getCenter(_key('page-$page')),
      );
      await tester.pump();
      await touch.moveTo(tester.getCenter(_key(id)));
      await tester.pump();
      await touch.up();
    default:
      await tester.tap(_key(gesture));
  }
  await tester.pumpAndSettle();
}
