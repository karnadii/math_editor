/// The search inside the keyboard: typing a name, picking a result, groups,
/// past formulas, a hardware keyboard and a screen reader.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show MathConstructPolicy, MatrixNode;

import 'support/keyboard_pages.dart' show showPage;
import 'support/test_fonts.dart' show loadKeyboardFonts;

Finder _byId(String id) => find.byKey(ValueKey<String>(id));
Finder _tile(String id) => _byId('math-template-tile-$id');

/// The caret of the field blinks for ever, so the frames are counted.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

class _Field {
  _Field(MathConstructPolicy policy)
    : controller = MathEditingController(constructPolicy: policy);

  final FocusNode focus = FocusNode();
  final MathEditingController controller;
}

Future<_Field> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  List<String> formulas = const <String>[],
  MathTemplateCatalog? catalog,
  MathConstructPolicy policy = MathConstructPolicy.all,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final field = _Field(policy);
  addTearDown(field.focus.dispose);
  addTearDown(field.controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: MathKeyboardViewInsets(
        recentFormulas: formulas,
        templateCatalog: catalog,
        child: Scaffold(
          body: MathField(
            controller: field.controller,
            focusNode: field.focus,
            keyboardType: MathKeyboardType.custom,
          ),
        ),
      ),
    ),
  );
  field.focus.requestFocus();
  await _settle(tester);
  await tester.tap(_byId('math-keyboard-search'));
  await _settle(tester);
  return field;
}

Future<void> _type(WidgetTester tester, String name) async {
  for (final letter in name.split('')) {
    await tester.tap(
      _byId('math-search-key-${letter == ' ' ? 'space' : letter}').first,
    );
    await _settle(tester);
  }
}

Future<void> _press(WidgetTester tester, String key) async {
  await tester.tap(_byId('math-search-key-$key').first);
  await _settle(tester);
}

String _query(WidgetTester tester) => tester
    .widget<Semantics>(_byId('math-keyboard-search-box'))
    .properties
    .value!;

String _count(WidgetTester tester) =>
    tester.widget<Text>(_byId('math-keyboard-search-count')).data!;

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('a name finds a function, Enter inserts it and the keys return', (
    tester,
  ) async {
    final field = await _open(tester);
    await _type(tester, 'tang');
    expect(_tile('tan'), findsOneWidget);
    check(field.controller.latex).isEmpty;

    await tester.tap(_byId('math-search-key-enter').first);
    await _settle(tester);
    check(field.controller.latex).equals(r'\tan');
    expect(_byId('math-key-123.digit-7'), findsOneWidget);
    check(field.focus.hasFocus).isTrue;
  });

  testWidgets('one search covers structures, Greek, symbols and commands', (
    tester,
  ) async {
    await _open(tester);
    for (final (name, tile) in const <(String, String)>[
      ('root', 'sqrt'),
      ('alpha', 'alpha'),
      ('union', 'cup'),
      ('implies', 'Rightarrow'),
      ('aleph', 'command-aleph'),
    ]) {
      await _type(tester, name);
      expect(_tile(tile), findsOneWidget, reason: name);
      await tester.tap(_byId('math-keyboard-search-clear'));
      await _settle(tester);
    }
  });

  testWidgets('a structure gets the caret in its first empty box', (
    tester,
  ) async {
    final field = await _open(tester);
    await _type(tester, 'derivative');
    await tester.tap(_tile('derivative'));
    await _settle(tester);
    await tester.tap(_byId('math-key-123.x'));
    await _settle(tester);
    check(field.controller.latex).equals(r'\frac{d}{dx}\left(x\right)');
  });

  testWidgets('Backspace edits the name and never the formula', (tester) async {
    final field = await _open(tester);
    field.controller.latex = 'x';
    await tester.pump();
    await _type(tester, 'sinx');
    check(_count(tester)).equals('Nothing found');
    await tester.tap(_byId('math-search-key-backspace').first);
    await _settle(tester);
    expect(_tile('sin'), findsOneWidget);
    check(field.controller.latex).equals('x');
  });

  testWidgets('Enter without a name inserts nothing', (tester) async {
    final field = await _open(tester);
    await tester.tap(_byId('math-search-key-enter').first);
    await _settle(tester);
    check(field.controller.latex).isEmpty;
    expect(_byId('math-keyboard-search-panel'), findsOneWidget);
  });

  group('the keys', () {
    Rect rectOf(WidgetTester tester, String key) =>
        tester.getRect(_byId('math-search-key-$key').first);

    for (final size in const <Size>[
      Size(320, 568),
      Size(390, 844),
      Size(844, 390),
      Size(1024, 768),
    ]) {
      testWidgets('fill every corner at $size, where the letters page has '
          'them', (tester) async {
        await _open(tester, size: size);
        await tester.tap(_byId('math-keyboard-search-back'));
        await _settle(tester);
        await showPage(tester, 'abc', settles: false);
        await _settle(tester);
        final letters = <String, double>{
          for (final letter in 'qpalzm'.split(''))
            letter: tester.getCenter(_byId('math-key-abc.$letter')).dx,
        };
        await tester.tap(_byId('math-keyboard-search'));
        await _settle(tester);
        for (final MapEntry(key: letter, value: x) in letters.entries) {
          final moved = rectOf(tester, letter).center.dx - x;
          // The row of A is set in by half a key, as on a regular keyboard.
          check(
            because: letter,
            moved.abs(),
          ).isLessThan(rectOf(tester, letter).width * 0.65);
        }

        void checkEdges(String left, String right) {
          final top = rectOf(tester, left);
          for (final (first, last) in const <(String, String)>[
            ('shift', 'backspace'),
            ('123', 'enter'),
          ]) {
            check(
              because: first,
              rectOf(tester, first).left,
            ).isCloseTo(top.left, 1);
            check(
              because: last,
              rectOf(tester, last).right,
            ).isCloseTo(rectOf(tester, right).right, 1);
          }
        }

        checkEdges('q', 'p');
        await _press(tester, '123');
        final one = rectOf(tester, '1');
        for (final key in const <String>[r'\', '+', 'abc']) {
          check(because: key, rectOf(tester, key).left).isCloseTo(one.left, 1);
        }
        for (final key in const <String>[')', 'backspace', 'enter']) {
          check(
            because: key,
            rectOf(tester, key).right,
          ).isCloseTo(rectOf(tester, '0').right, 1);
        }
      });
    }

    testWidgets('123 has digits and signs, and abc leads back', (tester) async {
      final field = await _open(tester);
      await _type(tester, 'log');
      await _press(tester, '123');
      expect(_byId('math-search-key-q'), findsNothing);
      await _type(tester, '2');
      expect(_tile('log-2'), findsOneWidget);
      await _press(tester, 'abc');
      expect(_byId('math-search-key-q'), findsWidgets);
      check(_query(tester)).equals('log2');

      await _press(tester, 'enter');
      check(field.controller.latex).equals(r'\log_2\left(\right)');
      await tester.tap(_byId('math-key-123.x'));
      await _settle(tester);
      check(field.controller.latex).equals(r'\log_2\left(x\right)');
    });

    testWidgets('a size gives a matrix of that size', (tester) async {
      final field = await _open(tester);
      await _press(tester, '123');
      await _type(tester, '3×4');
      expect(_tile('bmatrix-3x4'), findsOneWidget);
      await _press(tester, 'enter');
      final matrix = field.controller.document.root.children.single;
      final rows = (matrix as MatrixNode).rows;
      check(rows.map((row) => row.length)).deepEquals(<int>[4, 4, 4]);
    });

    testWidgets('a size the policy forbids is not offered', (tester) async {
      await _open(tester, policy: MathConstructPolicy.calculator);
      await _press(tester, '123');
      await _type(tester, '3×4');
      check(_count(tester)).equals('Nothing found');
    });

    testWidgets('no size is offered that no matrix has', (tester) async {
      await _open(tester);
      await _press(tester, '123');
      await _type(tester, '0×4');
      check(_count(tester)).equals('Nothing found');
    });

    testWidgets('Shift finds the capital letter first, and is used once', (
      tester,
    ) async {
      final field = await _open(tester);
      await _press(tester, 'shift');
      await _type(tester, 'ga');
      check(_query(tester)).equals('Ga');
      await _press(tester, 'enter');
      check(field.controller.latex).equals(r'\Gamma');
    });

    testWidgets('a screen reader hears what the side keys do', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);
      expect(find.bySemanticsLabel('Shift'), findsWidgets);
      expect(find.bySemanticsLabel('Digits and signs'), findsWidgets);
      await _press(tester, '123');
      expect(find.bySemanticsLabel('Letters'), findsWidgets);
      handle.dispose();
    });
  });

  testWidgets('a group in the bar scrolls to its section', (tester) async {
    await _open(tester);
    expect(_tile('alpha').hitTestable(), findsNothing);
    final greek = _byId('math-keyboard-search-group-Greek');
    await tester.ensureVisible(greek);
    await tester.tap(greek);
    await _settle(tester);
    expect(_tile('alpha').hitTestable(), findsOneWidget);
  });

  testWidgets('past formulas come from the app and insert whole', (
    tester,
  ) async {
    final field = await _open(tester, formulas: const <String>[r'E=mc^2', 'y']);
    await tester.tap(_byId('math-keyboard-formula-0'));
    await _settle(tester);
    check(field.controller.latex).equals('E=mc^2');
  });

  testWidgets('without any there is no section for them', (tester) async {
    await _open(tester);
    expect(find.text('Past formulas'), findsNothing);
  });

  testWidgets('an app can search its own catalog', (tester) async {
    final field = await _open(
      tester,
      catalog: MathTemplateCatalog(<MathTemplate>[
        MathTemplate(
          id: 'ohm',
          group: 'Physics',
          label: 'Resistance',
          previewLatex: 'R',
          build: (nodes) => nodes.symbol('R'),
        ),
      ]),
    );
    expect(find.text('Functions'), findsNothing);
    await tester.tap(_tile('ohm'));
    await _settle(tester);
    check(field.controller.latex).equals('R');
  });

  group('hardware keyboard', () {
    testWidgets('types into the search, and Enter picks', (tester) async {
      final field = await _open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL, character: 'l');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO, character: 'o');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG, character: 'g');
      await tester.pump();
      check(field.controller.latex).isEmpty;
      expect(_tile('log'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      check(field.controller.latex).equals(r'\log');

      // The field has the keyboard back.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX, character: 'x');
      await tester.pump();
      check(field.controller.latex).equals(r'\log x');
    });

    testWidgets('the arrows choose a result', (tester) async {
      final field = await _open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT, character: 't');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR, character: 'r');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI, character: 'i');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG, character: 'g');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      check(field.controller.latex).equals(r'\cos');
    });

    testWidgets('Escape closes it', (tester) async {
      final field = await _open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(_byId('math-keyboard-search-panel'), findsNothing);
      check(field.focus.hasFocus).isTrue;
    });
  });

  testWidgets('a screen reader hears the name and how much was found', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    await _type(tester, 'matrix');
    check(
      tester
          .getSemantics(_byId('math-keyboard-search-box'))
          .getSemanticsData()
          .value,
    ).equals('matrix');
    final count = tester.getSemantics(find.text(_count(tester)));
    check(count.getSemanticsData().flagsCollection.isLiveRegion).isTrue;
    expect(find.bySemanticsLabel(RegExp('^Insert .*matrix')), findsWidgets);
    handle.dispose();
  });

  for (final (size, scale) in const <(Size, double)>[
    (Size(320, 568), 1),
    (Size(360, 640), 2),
    (Size(640, 360), 1),
    (Size(844, 390), 1.5),
    (Size(1024, 768), 1),
  ]) {
    testWidgets('fits $size at ${scale}x with a result in view', (
      tester,
    ) async {
      await _open(tester, size: size, textScale: scale);
      await _type(tester, 'root');
      expect(_tile('sqrt').hitTestable(), findsOneWidget);
      expect(_byId('math-search-key-q').first.hitTestable(), findsOneWidget);
    });
  }
}
