/// Moving between the pages from the keys: tap, press-and-slide, and the page
/// that returns by itself.
library;

import 'package:checks/checks.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'redesign_support.dart' show pumpRedesign;
import 'support/keyboard_pages.dart';

Finder _key(String id) => find.byKey(ValueKey<String>('math-key-$id'));

Future<void> _tap(WidgetTester tester, String id) async {
  await tester.tap(_key(id));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a page key opens its page and stays there', (tester) async {
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);

    await _tap(tester, '123.page-abc');
    check(_key('abc.q').evaluate()).isNotEmpty;
    await _tap(tester, 'abc.q');
    await _tap(tester, 'abc.w');
    check(controller.latex).equals('qw');

    await _tap(tester, 'abc.page-123');
    await _tap(tester, '123.digit-7');
    check(controller.latex).equals('qw7');
  });

  testWidgets('the page opens as the finger goes down', (tester) async {
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);

    final gesture = await tester.startGesture(
      tester.getCenter(_key('123.page-abc')),
    );
    await tester.pump();
    check(_key('abc.q').evaluate()).isNotEmpty;
    await gesture.up();
    await tester.pumpAndSettle();
    check(_key('abc.q').evaluate()).isNotEmpty;
  });

  testWidgets('sliding to a key types it and goes back', (tester) async {
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);

    final gesture = await tester.startGesture(
      tester.getCenter(_key('123.page-abc')),
    );
    await tester.pump();
    final target = tester.getCenter(_key('abc.g'));
    await gesture.moveTo(Offset.lerp(target, Offset.zero, 0.1)!);
    await tester.pump();
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    check(controller.latex).equals('g');
    check(_key('123.digit-7').evaluate()).isNotEmpty;
  });

  testWidgets('sliding off every key keeps the new page', (tester) async {
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);

    final gesture = await tester.startGesture(
      tester.getCenter(_key('123.page-abc')),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    check(controller.latex).isEmpty;
    check(_key('abc.q').evaluate()).isNotEmpty;
  });

  testWidgets('typing with another finger while a page key is held returns', (
    tester,
  ) async {
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);

    final held = await tester.startGesture(
      tester.getCenter(_key('123.page-abc')),
    );
    await tester.pump();
    final other = await tester.startGesture(
      tester.getCenter(_key('abc.h')),
      pointer: 99,
    );
    await other.up();
    await tester.pump();
    await held.up();
    await tester.pumpAndSettle();

    check(controller.latex).equals('h');
    check(_key('123.digit-7').evaluate()).isNotEmpty;
  });

  testWidgets('a function goes back to the digits for its argument', (
    tester,
  ) async {
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);

    await showPage(tester, 'fx', settles: false);
    await tester.pumpAndSettle();
    await _tap(tester, 'fx.sin');
    check(_key('123.digit-7').evaluate()).isNotEmpty;
    await _tap(tester, '123.digit-7');
    check(controller.latex).contains(r'\sin');
    check(controller.latex).contains('7');
  });

  testWidgets('a function goes back to the letters it was opened from', (
    tester,
  ) async {
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);

    await _tap(tester, '123.page-abc');
    await showPage(tester, 'fx', settles: false);
    await tester.pumpAndSettle();
    await _tap(tester, 'fx.cos');
    check(_key('abc.q').evaluate()).isNotEmpty;
  });

  testWidgets('Backspace and the arrows leave the function page open', (
    tester,
  ) async {
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);

    await _tap(tester, '123.digit-7');
    await showPage(tester, 'fx', settles: false);
    await tester.pumpAndSettle();
    await _tap(tester, 'fx.left');
    await _tap(tester, 'fx.right');
    await _tap(tester, 'fx.backspace');
    check(_key('fx.sin').evaluate()).isNotEmpty;
    check(controller.latex).isEmpty;
  });

  testWidgets('a right-to-left app shows brackets and signs unmirrored', (
    tester,
  ) async {
    final controller = await pumpRedesign(
      tester,
      textDirection: TextDirection.rtl,
    );
    addTearDown(controller.dispose);

    for (final (id, label) in const <(String, String)>[
      ('123.lparen', '('),
      ('123.minus', '−'),
    ]) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: _key(id), matching: find.text(label)).first,
      );
      check(paragraph.textDirection).equals(TextDirection.ltr);
    }
  });
}
