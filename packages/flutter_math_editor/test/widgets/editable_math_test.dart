/// `EditableMath` is the `widgets.dart`-only
/// sibling of `MathField`.
///
/// These tests mount it in a bare `Directionality` + `MediaQuery` + `Overlay`
/// harness — no `MaterialApp`, no `Scaffold`, no `MaterialLocalizations` —
/// and prove it focuses, types, edits, decorates through its builder, and
/// shows both a custom and the default widgets-only selection menu on
/// right-click. They also prove the `material.dart` entrypoint exports the
/// Material field surface.
library;

import 'dart:io' show File;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart'
    show
        Align,
        Alignment,
        BuildContext,
        Color,
        Column,
        Container,
        DefaultTextStyle,
        Directionality,
        EdgeInsets,
        FocusNode,
        Key,
        MediaQuery,
        MediaQueryData,
        Offset,
        Overlay,
        OverlayEntry,
        Size,
        SizedBox,
        Text,
        TextDirection,
        TextStyle,
        Widget;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/material.dart' as material;
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

import '../architecture/guard_support.dart' show findRoot;

/// A bare harness with no Material ancestor of any kind.
Widget _bareHarness(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600), devicePixelRatio: 1),
    child: DefaultTextStyle(
      style: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
      child: Overlay(
        initialEntries: <OverlayEntry>[
          OverlayEntry(
            builder: (_) => Align(alignment: Alignment.topLeft, child: child),
          ),
        ],
      ),
    ),
  ),
);

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

void _usePlatform(TargetPlatform platform) {
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final code in text.codeUnits) {
    await tester.sendKeyEvent(
      LogicalKeyboardKey.keyA,
      character: String.fromCharCode(code),
    );
    await tester.pump();
  }
}

Future<void> _rightClick(WidgetTester tester, Offset point) async {
  final gesture = await tester.startGesture(
    point,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryButton,
  );
  await gesture.up();
  await tester.pump();
  await tester.pump();
}

/// Global centre of the caret at [offset]: a point over the glyphs.
Offset _glyphPoint(RenderMathEditableBox box, int offset) => box.localToGlobal(
  box.hitMap.caretRect(MathPosition(offset: offset)).center,
);

void main() {
  testWidgets('mounts, focuses, types and edits with no MaterialApp', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.linux);
    final controller = MathEditingController();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final changes = <String>[];
    await tester.pumpWidget(
      _bareHarness(
        EditableMath(
          controller: controller,
          focusNode: focus,
          onChanged: changes.add,
        ),
      ),
    );
    expect(find.byType(EditableMath), findsOneWidget);
    expect(find.byType(MaterialApp), findsNothing);
    check(tester.takeException()).isNull;

    focus.requestFocus();
    await tester.pump();
    check(focus.hasFocus).isTrue;

    // The command popover and ghost text build through the fallback palette
    // while the buffer is open (no Theme ancestor exists).
    await _type(tester, r'\f');
    expect(find.byType(CommandPopover), findsOneWidget);
    check(tester.takeException()).isNull;

    await _type(tester, 'rac');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await _type(tester, '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await _type(tester, '2');
    await tester.pump();

    check(controller.latex).equals(r'\frac{1}{2}');
    check(changes).contains(r'\frac{1}{2}');
    check(tester.takeException()).isNull;
  });

  testWidgets('decorationBuilder receives live flags and wraps the formula', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.linux);
    final controller = MathEditingController();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final seen = <({bool focused, bool hovering, bool empty, bool enabled})>[];
    Widget builder(BuildContext context, MathFieldDecorationDetails details) {
      seen.add((
        focused: details.isFocused,
        hovering: details.isHovering,
        empty: details.isEmpty,
        enabled: details.enabled,
      ));
      return Container(
        key: const Key('decorated'),
        padding: const EdgeInsets.all(6),
        child: details.child,
      );
    }

    await tester.pumpWidget(
      _bareHarness(
        EditableMath(
          controller: controller,
          focusNode: focus,
          decorationBuilder: builder,
        ),
      ),
    );
    await tester.pump();

    // The builder wraps the formula and sees the initial flag values.
    expect(
      find.descendant(
        of: find.byKey(const Key('decorated')),
        matching: find.byType(RenderMathEditable),
      ),
      findsOneWidget,
    );
    check(seen).isNotEmpty;
    check(seen.first.focused).isFalse;
    check(seen.first.empty).isTrue;
    check(seen.first.enabled).isTrue;

    focus.requestFocus();
    await tester.pump();
    check(seen.last.focused).isTrue;

    // Hovering over the decorated field flips isHovering.
    final fieldTopLeft = tester.getTopLeft(find.byKey(const Key('decorated')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: fieldTopLeft + const Offset(6, 6));
    await tester.pump();
    check(seen.last.hovering).isTrue;
    await mouse.removePointer();
    await tester.pump();

    await _type(tester, '1');
    await tester.pump();
    check(controller.latex).equals('1');
    check(seen.last.empty).isFalse;
    check(tester.takeException()).isNull;
  });

  testWidgets('decorationBuilder sees enabled=false for a disabled field', (
    tester,
  ) async {
    final seenEnabled = <bool>[];
    await tester.pumpWidget(
      _bareHarness(
        EditableMath(
          enabled: false,
          decorationBuilder: (context, details) {
            seenEnabled.add(details.enabled);
            return details.child;
          },
        ),
      ),
    );
    await tester.pump();

    check(seenEnabled).isNotEmpty;
    check(seenEnabled.last).isFalse;
    check(tester.takeException()).isNull;
  });

  testWidgets('default right-click menu renders without MaterialApp', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'ab+cd');
    final clipboard = InMemoryMathClipboard();
    await tester.pumpWidget(
      _bareHarness(
        EditableMath(
          controller: controller,
          clipboard: clipboard,
          autofocus: true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 2),
    );
    await tester.pump();

    await _rightClick(tester, _glyphPoint(_box(tester), 1));

    // The widgets-only fallback menu shows the same items, exception-free:
    // building the Material adaptive toolbar here would assert on the
    // missing MaterialLocalizations.
    expect(find.text('Cut'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Paste'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    check(tester.takeException()).isNull;

    await tester.tap(find.text('Copy'));
    await tester.pump();
    check(clipboard.text).equals('ab');
  });

  testWidgets('widget-only context menu stays usable at the bottom-right', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.macOS);
    const viewport = Size(220, 180);
    await tester.binding.setSurfaceSize(viewport);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = MathEditingController(initialLatex: 'ab');
    final clipboard = InMemoryMathClipboard();
    await tester.pumpWidget(
      _bareHarness(
        Align(
          alignment: Alignment.bottomRight,
          child: SizedBox(
            width: 76,
            child: EditableMath(
              controller: controller,
              clipboard: clipboard,
              autofocus: true,
            ),
          ),
        ),
      ),
    );
    // The focused blinking caret continuously schedules frames.
    await tester.pump();
    await tester.pump();
    controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 2),
    );
    await tester.pump();

    final click = _glyphPoint(_box(tester), 1);
    expect(click.dx, greaterThan(130));
    expect(click.dy, greaterThan(130));
    await _rightClick(tester, click);

    for (final label in ['Cut', 'Copy', 'Paste', 'Select all']) {
      final action = find.text(label);
      expect(action, findsOneWidget);
      final bounds = tester.getRect(action);
      expect(bounds.left, greaterThanOrEqualTo(0), reason: label);
      expect(bounds.top, greaterThanOrEqualTo(0), reason: label);
      expect(bounds.right, lessThanOrEqualTo(viewport.width), reason: label);
      expect(bounds.bottom, lessThanOrEqualTo(viewport.height), reason: label);
    }

    await tester.tap(find.text('Copy'));
    await tester.pump();
    check(clipboard.text).equals('ab');
    check(tester.takeException()).isNull;
  });

  testWidgets('a custom contextMenuBuilder replaces the fallback menu', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.macOS);
    final controller = MathEditingController(initialLatex: 'ab+cd');
    await tester.pumpWidget(
      _bareHarness(
        EditableMath(
          controller: controller,
          autofocus: true,
          contextMenuBuilder: (context, details) =>
              const Text('Custom edit menu'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 2),
    );
    await tester.pump();

    await _rightClick(tester, _glyphPoint(_box(tester), 1));

    expect(find.text('Custom edit menu'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    check(tester.takeException()).isNull;
  });

  testWidgets('material.dart exports MathField, MathFormField and theme', (
    tester,
  ) async {
    _usePlatform(TargetPlatform.linux);
    final fieldController = MathEditingController(initialLatex: 'x');
    final formController = MathEditingController(initialLatex: 'y');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              material.MathField(controller: fieldController),
              material.MathFormField(controller: formController),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    // Two MathFields: the standalone one and the one MathFormField builds.
    expect(find.byType(material.MathField), findsNWidgets(2));
    expect(find.byType(material.MathFormField), findsOneWidget);
    const theme = material.MathFieldThemeData(fontSize: 24);
    check(theme.fontSize).equals(24);
    check(theme.lerp(material.MathFieldThemeData(fontSize: 28), 0))
        .equals(theme);
    check(tester.takeException()).isNull;
  });

  test('editable_math.dart does not import material_ui', () {
    final root = findRoot('flutter_math_editor');
    final file = File('${root.path}/lib/src/widgets/editable_math.dart')
        .readAsStringSync();
    check(file.contains('package:material_ui')).isFalse;
  });
}
