import 'package:checks/checks.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show MathKeyboardOccupancy, resolveKeyboardTypeForField;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/key_fixtures.dart';

import 'package:material_ui/material_ui.dart';

/// Records what [MathKeyboardOccupancy.maybeOf] returns on every build.
class _OccupancyProbe extends StatefulWidget {
  const _OccupancyProbe({super.key});

  @override
  State<_OccupancyProbe> createState() => _OccupancyProbeState();
}

class _OccupancyProbeState extends State<_OccupancyProbe> {
  int builds = 0;
  MathKeyboardOccupancy? seen;

  @override
  Widget build(BuildContext context) {
    builds += 1;
    seen = MathKeyboardOccupancy.maybeOf(context);
    return const SizedBox.shrink();
  }
}

/// The finder key now sits on a `KeyedSubtree`; the label lives on the
/// engine's single semantics node beneath it.
Finder _key(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is KeyedSubtree &&
        widget.key is ValueKey<String> &&
        (widget.key as ValueKey<String>).value.startsWith('math-key-'),
  ),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

MathKeyboardLayout _singleKeyLayout(String label, String symbol) =>
    MathKeyboardLayout(<MathKeyboardTab>[
      MathKeyboardTab(
        label: 'Mine',
        rows: <List<MathKeyConfig>>[
          <MathKeyConfig>[
            latexKey(
              symbol,
              semanticLabel: label,
              action: MathKeyControllerAction(
                (controller) => controller.insertSymbol(symbol),
              ),
            ),
          ],
        ],
      ),
    ]);

Widget _hosted(
  MathEditingController controller,
  FocusNode focusNode, {
  MathKeyboardLayout? layout,
  ValueChanged<BuildContext>? onChildBuilt,
}) {
  return MaterialApp(
    home: MathKeyboardViewInsets(
      layout: layout,
      child: Builder(
        builder: (context) {
          onChildBuilt?.call(context);
          return Scaffold(
            body: MathField(
              controller: controller,
              focusNode: focusNode,
              keyboardType: MathKeyboardType.custom,
            ),
          );
        },
      ),
    ),
  );
}

/// The focused field runs a caret-blink ticker, so `pumpAndSettle` never
/// settles here. Two explicit pumps deliver focus and finish the slide.
Future<void> _pumpKeyboard(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  group('MathKeyboardViewInsets', () {
    testWidgets('focusing a custom field shows the keyboard and raises '
        'viewInsets.bottom', (tester) async {
      final controller = MathEditingController();
      final focusNode = FocusNode();
      late BuildContext childContext;
      await tester.pumpWidget(
        _hosted(
          controller,
          focusNode,
          onChildBuilt: (context) => childContext = context,
        ),
      );

      check(MediaQuery.of(childContext).viewInsets.bottom).equals(0.0);
      expect(find.byType(MathKeyboard), findsNothing);

      focusNode.requestFocus();
      await _pumpKeyboard(tester);

      expect(find.byType(MathKeyboard), findsOneWidget);
      check(MediaQuery.of(childContext).viewInsets.bottom > 0).isTrue;
    });

    testWidgets('the Scaffold body shrinks when the keyboard is shown', (
      tester,
    ) async {
      final controller = MathEditingController();
      final focusNode = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: MathKeyboardViewInsets(
            child: Scaffold(
              body: Column(
                children: <Widget>[
                  const Expanded(child: SizedBox(key: Key('body-probe'))),
                  MathField(
                    controller: controller,
                    focusNode: focusNode,
                    keyboardType: MathKeyboardType.custom,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final probe = find.byKey(const Key('body-probe'));
      final before = tester.getSize(probe).height;
      check(before > 0).isTrue;

      focusNode.requestFocus();
      await _pumpKeyboard(tester);

      final after = tester.getSize(probe).height;
      check(after < before).isTrue;
    });

    testWidgets('tapping a keyboard key edits the focused controller', (
      tester,
    ) async {
      final controller = MathEditingController();
      final focusNode = FocusNode();
      await tester.pumpWidget(
        _hosted(
          controller,
          focusNode,
          layout: _singleKeyLayout('Insert z', 'z'),
        ),
      );
      focusNode.requestFocus();
      await _pumpKeyboard(tester);

      await tester.tap(_key('Insert z'));
      await tester.pump();
      check(controller.latex).equals('z');
    });

    testWidgets('the hosted keyboard Enter calls the focused field '
        'onSubmitted', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focusNode = FocusNode();
      final submitted = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: MathKeyboardViewInsets(
            child: Scaffold(
              body: MathField(
                controller: controller,
                focusNode: focusNode,
                keyboardType: MathKeyboardType.custom,
                onSubmitted: submitted.add,
              ),
            ),
          ),
        ),
      );
      focusNode.requestFocus();
      await _pumpKeyboard(tester);

      await tester.tap(_key('Enter'));
      await tester.pump();
      check(submitted).deepEquals(<String>['x']);
    });

    testWidgets('the keyboard follows primary focus to another field', (
      tester,
    ) async {
      final first = MathEditingController();
      final second = MathEditingController();
      final firstFocus = FocusNode();
      final secondFocus = FocusNode();
      await tester.pumpWidget(
        MaterialApp(
          home: MathKeyboardViewInsets(
            layout: _singleKeyLayout('Insert z', 'z'),
            child: Scaffold(
              body: Column(
                children: <Widget>[
                  MathField(
                    controller: first,
                    focusNode: firstFocus,
                    keyboardType: MathKeyboardType.custom,
                  ),
                  MathField(
                    controller: second,
                    focusNode: secondFocus,
                    keyboardType: MathKeyboardType.custom,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      firstFocus.requestFocus();
      await _pumpKeyboard(tester);
      await tester.tap(_key('Insert z'));
      await tester.pump();
      check(first.latex).equals('z');
      check(second.latex).equals('');

      secondFocus.requestFocus();
      await _pumpKeyboard(tester);
      await tester.tap(_key('Insert z'));
      await tester.pump();
      check(second.latex).equals('z');
      check(first.latex).equals('z');
    });

    testWidgets('custom type without a host asserts in debug builds', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (builderContext) {
              context = builderContext;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      Object? caught;
      try {
        resolveKeyboardTypeForField(context, MathKeyboardType.custom);
      } catch (error) {
        caught = error;
      }
      check(caught is AssertionError).isTrue;
      check(caught.toString().contains('MathKeyboardViewInsets')).isTrue;
      check(resolveKeyboardTypeForField(context, MathKeyboardType.system))
          .equals(MathKeyboardType.system);
    });
  });

  group('MathKeyboardOccupancy', () {
    testWidgets('maybeOf registers a dependency without a rebuild loop', (
      tester,
    ) async {
      final probeKey = GlobalKey<_OccupancyProbeState>();
      // One probe instance across pumps: only the dependency can rebuild it.
      final probe = _OccupancyProbe(key: probeKey);
      final first = ChangeNotifier();
      final second = ChangeNotifier();
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      Widget tree(ChangeNotifier geometry) => MaterialApp(
        home: MathKeyboardOccupancy(
          geometry: geometry,
          keyboardTop: () => 0,
          child: probe,
        ),
      );

      await tester.pumpWidget(tree(first));
      check(probeKey.currentState!.builds).equals(1);
      check(identical(probeKey.currentState!.seen!.geometry, first)).isTrue;

      // A new geometry notifies the dependent exactly once.
      await tester.pumpWidget(tree(second));
      check(probeKey.currentState!.builds).equals(2);
      check(identical(probeKey.currentState!.seen!.geometry, second)).isTrue;

      // The same geometry must not rebuild it again: no loop.
      await tester.pumpWidget(tree(second));
      check(probeKey.currentState!.builds).equals(2);
    });

    testWidgets('a field notices a host inserted above it later', (
      tester,
    ) async {
      final probeKey = GlobalKey<_OccupancyProbeState>();
      final probe = _OccupancyProbe(key: probeKey);
      final geometry = ChangeNotifier();
      addTearDown(geometry.dispose);

      Widget tree({required bool hosted}) => MaterialApp(
        home: hosted
            ? MathKeyboardOccupancy(
                geometry: geometry,
                keyboardTop: () => 0,
                child: probe,
              )
            : probe,
      );

      await tester.pumpWidget(tree(hosted: false));
      check(probeKey.currentState!.seen).isNull;

      // The global key keeps the field alive across the wrapper insertion.
      await tester.pumpWidget(tree(hosted: true));
      check(probeKey.currentState!.seen).isNotNull;
      check(identical(probeKey.currentState!.seen!.geometry, geometry)).isTrue;
    });
  });

  group('MathKeyboardType.platformDefault', () {
    // Mobile web reports Android or iOS through defaultTargetPlatform, so the
    // same two enum values cover native mobile and mobile web.
    test('resolves to custom on Android and iOS', () {
      for (final platform in <TargetPlatform>[
        TargetPlatform.android,
        TargetPlatform.iOS,
      ]) {
        check(MathKeyboardType.platformDefault.resolve(platform: platform))
            .equals(MathKeyboardType.custom);
      }
    });

    test('resolves to none on desktop platforms', () {
      for (final platform in <TargetPlatform>[
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.fuchsia,
      ]) {
        check(MathKeyboardType.platformDefault.resolve(platform: platform))
            .equals(MathKeyboardType.none);
      }
    });

    test('concrete types are unchanged by resolve', () {
      for (final platform in <TargetPlatform>[
        TargetPlatform.android,
        TargetPlatform.linux,
      ]) {
        for (final type in <MathKeyboardType>[
          MathKeyboardType.custom,
          MathKeyboardType.system,
          MathKeyboardType.none,
        ]) {
          check(type.resolve(platform: platform)).equals(type);
        }
      }
    });
  });
}
