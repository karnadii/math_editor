/// The search of the hosted keyboard, and the template
/// picker that stands in for it while the device keyboard types.
///
/// Three open paths (host call, header, long press on a structure key),
/// insertion through the field's controller, and recents that survive a
/// close/reopen and are shared by both.
library;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_view_insets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

const _pickerKey = ValueKey<String>('math-template-picker');
const _searchKey = ValueKey<String>('math-keyboard-search-panel');
const _headerSearchKey = ValueKey<String>('math-keyboard-search');
const _fractionKey = ValueKey<String>('math-key-123.fraction');

Finder _tile(String id) =>
    find.byKey(ValueKey<String>('math-template-tile-$id'));

Finder _recent(String id) =>
    find.byKey(ValueKey<String>('math-template-recent-$id'));

/// The caret of the field blinks for ever, so the frames are counted.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

class _Harness {
  _Harness(this.tester);

  final WidgetTester tester;
  final MathEditingController controller = MathEditingController();
  final FocusNode focus = FocusNode();

  MathConstructPolicy policy = MathConstructPolicy.all;
  MathKeyboardPreferences preferences = const MathKeyboardPreferences();
  bool showSearch = true;

  Future<void> pump({Size size = const Size(1280, 720)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MathKeyboardViewInsets(
          preferences: preferences,
          showSearch: showSearch,
          child: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 120),
                MathField(
                  controller: controller,
                  focusNode: focus,
                  keyboardType: MathKeyboardType.custom,
                  constructPolicy: policy,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> show() async {
    focus.requestFocus();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  MathKeyboardViewInsetsState get host => tester
      .state<MathKeyboardViewInsetsState>(find.byType(MathKeyboardViewInsets));

  Future<void> openFromHost({String? group}) async {
    host.openTemplatePicker(group: group);
    await tester.pump();
  }
}

_Harness _harness(WidgetTester tester) {
  final harness = _Harness(tester);
  addTearDown(harness.controller.dispose);
  addTearDown(harness.focus.dispose);
  return harness;
}

void main() {
  group('open paths', () {
    testWidgets('a host call opens the search', (tester) async {
      final harness = _harness(tester);
      await harness.pump();
      await harness.show();

      expect(find.byKey(_searchKey), findsNothing);
      await harness.openFromHost();
      expect(find.byKey(_searchKey), findsOneWidget);
      expect(find.byKey(_pickerKey), findsNothing);
      check(harness.host.isTemplatePickerOpen).isTrue;

      harness.host.closeTemplatePicker();
      await tester.pump();
      expect(find.byKey(_searchKey), findsNothing);
      check(harness.host.isTemplatePickerOpen).isFalse;
    });

    testWidgets('the search box of the header opens it on a small phone', (
      tester,
    ) async {
      final harness = _harness(tester);
      await harness.pump(size: const Size(360, 640));
      await harness.show();

      await tester.tap(find.byKey(_headerSearchKey));
      await tester.pump();
      expect(find.byKey(_searchKey), findsOneWidget);
    });

    testWidgets('a long press on a structure key opens it at its group', (
      tester,
    ) async {
      final harness = _harness(tester);
      await harness.pump(size: const Size(390, 844));
      await harness.show();

      await tester.longPress(find.byKey(_fractionKey));
      await _settle(tester);
      expect(_tile('fraction').hitTestable(), findsOneWidget);
      check(harness.controller.latex).isEmpty;
    });

    testWidgets('a long press on a plain key still types', (tester) async {
      final harness = _harness(tester);
      await harness.pump();
      await harness.show();

      await tester.longPress(
        find.byKey(const ValueKey<String>('math-key-123.digit-7')),
      );
      await tester.pump();
      expect(find.byKey(_searchKey), findsNothing);
      check(harness.controller.latex).equals('7');
    });

    testWidgets('structure keys advertise the long press to semantics only '
        'while there is a search', (tester) async {
      final handle = tester.ensureSemantics();
      bool hasLongPress(String label) => tester
          .getSemantics(find.bySemanticsLabel(label).first)
          .getSemanticsData()
          .hasAction(SemanticsAction.longPress);

      final harness = _harness(tester);
      await harness.pump();
      await harness.show();
      check(hasLongPress('Fraction')).isTrue;
      check(hasLongPress('7')).isFalse;

      harness.showSearch = false;
      await harness.pump();
      await tester.pump();
      expect(find.byKey(_headerSearchKey), findsNothing);
      check(hasLongPress('Fraction')).isFalse;
      handle.dispose();
    });
  });

  group('insertion', () {
    testWidgets('selecting a template inserts it and shows the keys', (
      tester,
    ) async {
      final harness = _harness(tester);
      await harness.pump(size: const Size(390, 844));
      await harness.show();
      await harness.openFromHost(group: 'Fractions');
      await _settle(tester);

      await tester.tap(_tile('fraction'));
      await _settle(tester);
      check(harness.controller.latex).equals(r'\frac{}{}');
      expect(find.byKey(_searchKey), findsNothing);
      check(harness.focus.hasFocus).isTrue;

      harness.controller.insertSymbol('1');
      check(harness.controller.latex).equals(r'\frac{1}{}');
    });

    testWidgets('the insertion is one undo step', (tester) async {
      final harness = _harness(tester);
      await harness.pump();
      await harness.show();
      harness.controller.insertSymbol('x');
      await harness.openFromHost(group: 'Fractions');
      await _settle(tester);

      await tester.tap(_tile('fraction'));
      await tester.pump();
      check(harness.controller.latex).equals(r'x\frac{}{}');

      harness.controller.undo();
      check(harness.controller.latex).equals('x');
    });

    testWidgets('recents survive a close and reopen', (tester) async {
      final harness = _harness(tester);
      await harness.pump();
      await harness.show();
      await harness.openFromHost();
      await tester.tap(_tile('sin'));
      await _settle(tester);
      check(harness.host.recentTemplateIds).deepEquals(<String>['sin']);

      await harness.openFromHost();
      expect(_recent('sin'), findsOneWidget);
    });

    testWidgets('the calculator policy filters the search', (tester) async {
      final harness = _harness(tester)..policy = MathConstructPolicy.calculator;
      await harness.pump();
      await harness.show();
      await harness.openFromHost(group: 'Matrices');
      await _settle(tester);

      expect(_tile('cases'), findsOneWidget);
      expect(_tile('pmatrix'), findsNothing);
    });
  });

  group('with the device keyboard', () {
    Future<_Harness> pumpWithDevice(WidgetTester tester, Size size) async {
      final harness = _harness(tester)
        ..preferences = const MathKeyboardPreferences(useDeviceKeyboard: true);
      await harness.pump(size: size);
      await harness.show();
      expect(find.byType(MathKeyboard), findsNothing);
      return harness;
    }

    testWidgets('a host call opens the picker over the field', (tester) async {
      final harness = await pumpWithDevice(tester, const Size(1280, 720));
      await harness.openFromHost();
      expect(find.byKey(_pickerKey), findsOneWidget);
      check(harness.host.isTemplatePickerOpen).isTrue;

      await tester.tap(_tile('sin'));
      await _settle(tester);
      check(harness.controller.latex).equals(r'\sin');
      expect(find.byKey(_pickerKey), findsNothing);
      check(harness.focus.hasFocus).isTrue;
      check(harness.host.recentTemplateIds).deepEquals(<String>['sin']);
    });

    testWidgets('a small phone still fits the picker', (tester) async {
      final harness = await pumpWithDevice(tester, const Size(390, 600));
      await harness.openFromHost(group: 'Fractions');
      final picker = tester.getRect(find.byKey(_pickerKey));
      check(picker.top >= 0, because: 'picker=$picker').isTrue;
      check(picker.height).isGreaterThan(0);
      expect(
        find.byKey(const ValueKey<String>('math-template-group-filter')),
        findsOneWidget,
      );
    });
  });
}
