import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, MathField, MathKeyboardInput, MathKeyboardType;
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Brightness,
        Color,
        ColorScheme,
        MaterialApp,
        Scaffold,
        ThemeData,
        ThemeExtension;

/// Pumps the redesigned keyboard at [size] and [textScale].
Future<MathEditingController> pumpRedesign(
  WidgetTester tester, {
  Size size = const Size(360, 640),
  double textScale = 1,
  MathKeyboardLayout? layout,
  bool showUndoRedo = true,
  bool showDismissButton = false,
  VoidCallback? onDismiss,
  MathKeyboardInput? input,
  Object? tapRegionGroupId,
  EdgeInsets padding = EdgeInsets.zero,
  bool highContrast = false,
  Brightness brightness = Brightness.light,
  MathKeyboardThemeData? keyboardTheme,
  Key? widgetKey,
  GlobalKey? boundaryKey,
  bool disableAnimations = false,
  TextDirection textDirection = TextDirection.ltr,
}) async {
  await tester.binding.setSurfaceSize(size);
  final controller = MathEditingController();
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
        padding: padding,
        highContrast: highContrast,
        platformBrightness: brightness,
        disableAnimations: disableAnimations,
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: brightness,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF6750A4),
            brightness: brightness,
          ),
          extensions: keyboardTheme == null
              ? const <ThemeExtension<dynamic>>[]
              : <ThemeExtension<dynamic>>[keyboardTheme],
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: boundaryKey,
              child: SizedBox(
                width: size.width,
                child: Directionality(
                  textDirection: textDirection,
                  child: MathKeyboard(
                    // Forces a fresh engine controller when a test pumps twice,
                    // unless the caller keeps the key to test layout carry-over.
                    key: widgetKey ?? UniqueKey(),
                    controller: controller,
                    layout: layout,
                    showUndoRedo: showUndoRedo,
                    showDismissButton: showDismissButton,
                    onDismiss: onDismiss,
                    input: input,
                    tapRegionGroupId: tapRegionGroupId,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return controller;
}

/// Clears the artificial surface size after a test.
void resetSurface(WidgetTester tester) =>
    addTearDown(() => tester.binding.setSurfaceSize(null));

/// The finder key on the [KeyedSubtree] wrapper of one key.
Finder key(String finderId) =>
    find.byKey(ValueKey<String>('math-key-$finderId'));

/// The finder key of one header tab.
Finder tab(String tabId) => find.byKey(ValueKey<String>('math-tab-$tabId'));

/// The visible, decorated key box (not the engine key's outer padding).
Finder keyBox(Finder keyWidget) => find.descendant(
  of: keyWidget,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is AnimatedContainer && widget.decoration is BoxDecoration,
  ),
);

/// Height of the visible key box in logical pixels.
double visibleKeyHeight(WidgetTester tester, String finderId) =>
    tester.getSize(keyBox(key(finderId)).first).height;

/// Number of button semantics nodes in the tree.
///
/// Every producer here uses `excludeSemantics: true`, so each `Semantics`
/// widget with `button: true` maps to exactly one node (engine keys included).
int buttonNodes(WidgetTester tester) => find
    .byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.button == true,
    )
    .evaluate()
    .length;

/// Labels of every button semantics node in the tree.
List<String> buttonLabels(WidgetTester tester) => find
    .byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.button == true,
    )
    .evaluate()
    .map((element) => (element.widget as Semantics).properties.label ?? '')
    .toList();

/// Effective scale of a `FittedBox` with `BoxFit.scaleDown`.
///
/// RenderFittedBox lays itself out at `constraints.constrain(child.size)` and
/// scales the child down to fit the available box; the result is 1.0 whenever
/// the child already fits.
double fittedScale(RenderFittedBox box) {
  final child = box.child;
  if (child is! RenderBox) return 1;
  final size = child.size;
  if (size.width <= 0 || size.height <= 0) return 1;
  final constraints = box.constraints;
  final width = constraints.maxWidth.isFinite
      ? constraints.maxWidth
      : size.width;
  final height = constraints.maxHeight.isFinite
      ? constraints.maxHeight
      : size.height;
  if (width >= size.width && height >= size.height) return 1;
  final scale = width / size.width < height / size.height
      ? width / size.width
      : height / size.height;
  return scale > 1 ? 1 : scale;
}

/// Captures the real host structure — `MathKeyboardViewInsets` sits
/// ABOVE the `Scaffold`, so the keyboard has no Material ancestor of its own.
/// A focused field makes the host mount it; the whole screen is wrapped in a
/// [RepaintBoundary] so a popup (a root Overlay entry) and the scrim can be
/// captured together.
const hostBoundary = ValueKey<String>('math-host-golden-boundary');

Future<FocusNode> pumpHostRedesign(
  WidgetTester tester, {
  required Size size,
  required Brightness brightness,
  double textScale = 1,
  ColorScheme? colorScheme,
  bool highContrast = false,
  TextDirection textDirection = TextDirection.ltr,
  List<Locale>? textLocales,
  MathKeyboardLayout? layout,
}) async {
  await tester.binding.setSurfaceSize(size);
  final controller = MathEditingController();
  final focus = FocusNode();
  await tester.pumpWidget(
    RepaintBoundary(
      key: hostBoundary,
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          highContrast: highContrast,
          platformBrightness: brightness,
          disableAnimations: true,
        ),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            fontFamily: 'Roboto',
            brightness: brightness,
            colorScheme:
                colorScheme ??
                ColorScheme.fromSeed(
                  seedColor: const Color(0xFF6750A4),
                  brightness: brightness,
                ),
          ),
          home: Directionality(
            textDirection: textDirection,
            child: MathKeyboardViewInsets(
              textLocales: textLocales,
              layout: layout,
              child: Scaffold(
                body: MathField(
                  controller: controller,
                  focusNode: focus,
                  keyboardType: MathKeyboardType.custom,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  await tester.pump();
  return focus;
}
