/// Text in every language of the keyboard, inside a formula: how it is drawn,
/// and where its letters, carets, taps and highlights are.
///
/// The test runner has no fonts for most scripts and draws a box per letter.
/// That is enough here: the tests compare a formula with plain Flutter text in
/// the same style, which the platform shapes the same way.
library;

import 'dart:ui' as ui;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/box_painter.dart';
import 'package:flutter_math_editor/src/render/font_mapping.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_math_editor/src/render/text_run_measurer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

import '../support/languages.dart';

const double _fontSize = 40;
const Color _black = Color(0xFF000000);

String _text(String text) => '\\text{${text.replaceAll(' ', r'\ ')}}';

/// Pumps a field on [latex] and returns its controller and render box.
Future<(MathEditingController, RenderMathEditableBox)> _field(
  WidgetTester tester,
  String latex,
) async {
  final controller = MathEditingController(initialLatex: latex);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          keyboardType: MathKeyboardType.none,
          style: const MathFieldStyle(fontSize: _fontSize, color: _black),
        ),
      ),
    ),
  );
  return (controller, _box(tester));
}

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

/// The letters of the text that is the only content of the formula.
List<SymbolNode> _letters(MathEditingController controller) =>
    (controller.document.root.children.single as TextNode).body.children
        .cast<SymbolNode>();

/// The caret position before letter [index] of that text.
MathPosition _inText(MathEditingController controller, int index) =>
    MathPosition(
      slotPath: <SlotSegment>[
        SlotSegment(controller.document.root.children.single.id, 0),
      ],
      offset: index,
    );

double _caretX(
  RenderMathEditableBox box,
  MathEditingController controller,
  int index,
) => box.hitMap.caretRect(_inText(controller, index)).left;

/// The x of the middle of each caret step is inside its letter.
void _checkLetters(MathEditingController controller, LayoutHitMap hitMap) {
  final letters = _letters(controller);
  check(hitMap.hitBoxes).length.equals(letters.length);
  for (var i = 0; i < letters.length; i++) {
    final hit = hitMap.hitBoxes[i];
    final reason = letters[i].value;
    check(because: reason, hit.ref.nodeId).equals(letters[i].id);
    check(because: reason, hit.position).equals(_inText(controller, i));
    // The caret before the letter, and its neighbour after it.
    check(
      because: reason,
      hitMap.caretRect(_inText(controller, i)).left,
    ).isCloseTo(hit.before, 0.01);
    // Taps on the first and the last quarter of the letter.
    final quarter = (hit.after - hit.before) / 4;
    final y = hit.rect.center.dy;
    check(
      because: reason,
      hitMap.resolveTap(Offset(hit.before + quarter, y)),
    ).equals(_inText(controller, i));
    if (i + 1 < letters.length) {
      check(
        because: reason,
        hitMap.resolveTap(Offset(hit.after - quarter, y)),
      ).equals(_inText(controller, i + 1));
    }
  }
}

Future<Uint8List> _pixels(void Function(Canvas canvas) paint) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(1200, 120);
  final bytes = await image.toByteData();
  picture.dispose();
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// A painter whose letters are at fixed places, for scripts that write one
/// letter below another. The runner has no font that does this.
final class _StackedPainter extends TextPainter {
  _StackedPainter({super.text, super.textDirection, required this.boxes});

  /// The place of each range of the text, as `(start, end): (left, right)`.
  final Map<(int, int), (double, double)> boxes;

  @override
  List<TextBox> getBoxesForSelection(
    TextSelection selection, {
    ui.BoxHeightStyle boxHeightStyle = ui.BoxHeightStyle.tight,
    ui.BoxWidthStyle boxWidthStyle = ui.BoxWidthStyle.tight,
  }) => <TextBox>[
    if (boxes[(selection.start, selection.end)] case (final left, final right))
      TextBox.fromLTRBD(left, 0, right, 10, textDirection!),
  ];
}

List<(double, double)> _stackedLetters(
  Map<(int, int), (double, double)> boxes, {
  bool rtl = false,
}) {
  final painter = MathBoxPainter(
    10,
    createTextPainter: ({required text, required textDirection}) =>
        _StackedPainter(text: text, textDirection: textDirection, boxes: boxes),
  );
  addTearDown(painter.dispose);
  final node = TextRunNode(
    text: 'abcd',
    width: 4,
    height: 1,
    depth: 0,
    size: 1,
    rtl: rtl,
    sources: <TextRunSource>[
      for (var i = 0; i < 4; i++) TextRunSource('n$i', i, i + 1),
    ],
  );
  return <(double, double)>[
    for (final letter in painter.textRunLetters(node, 5, _black))
      (letter.left, letter.right),
  ];
}

void main() {
  group('every language of the keyboard', () {
    languagePhrases.forEach((language, phrase) {
      final rtl = rtlLanguages.contains(language);

      testWidgets('$language has a caret and a tap target for each letter', (
        tester,
      ) async {
        final (controller, box) = await _field(tester, _text(phrase));
        check(_letters(controller).map((letter) => letter.value).join())
            .equals(phrase);
        _checkLetters(controller, box.hitMap);

        // The carets go one way, from one end of the text to the other.
        final count = _letters(controller).length;
        final carets = <double>[
          for (var i = 0; i <= count; i++) _caretX(box, controller, i),
        ];
        for (var i = 1; i <= count; i++) {
          rtl
              ? check(carets[i]).isLessThan(carets[i - 1])
              : check(carets[i]).isGreaterThan(carets[i - 1]);
        }
        check(rtl ? carets.last : carets.first).isCloseTo(0, 0.1);
        check(rtl ? carets.first : carets.last)
            .isCloseTo(box.root.width * _fontSize, 1);
      });

      testWidgets('$language is typed and deleted letter by letter', (
        tester,
      ) async {
        final (controller, box) = await _field(tester, '');
        controller.insertTextNode();
        for (final letter in phrase.characters) {
          controller.typeTextAware(letter);
          await tester.pump();
          final count = _letters(controller).length;
          check(controller.selection.extent).equals(_inText(controller, count));
          _checkLetters(controller, box.hitMap);
        }
        check(controller.latex).equals(_text(phrase));

        final letters = phrase.characters.toList();
        while (letters.length > 1) {
          letters.removeLast();
          controller.deleteBackward();
          check(controller.latex).equals(_text(letters.join()));
        }
      });

      testWidgets('$language is as wide and tall as its box', (tester) async {
        final (_, box) = await _field(tester, _text(phrase));
        final runs = <TextRunNode>[];
        void visit(BoxNode node) {
          switch (node) {
            case TextRunNode():
              runs.add(node);
            case HBoxNode(:final children) || SpanNode(:final children):
              children.forEach(visit);
            case VListNode(:final positions):
              for (final position in positions) {
                visit(position.box);
              }
            default:
          }
        }

        visit(box.root);
        for (final run in runs) {
          final plain = TextPainter(
            text: TextSpan(
              text: run.text,
              style: textRunStyleFor(run.font, _fontSize, color: _black),
            ),
            textDirection: run.rtl ? TextDirection.rtl : TextDirection.ltr,
          )..layout();
          check(run.width * _fontSize).isCloseTo(plain.width, 1);
          final baseline = plain.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          );
          final painter = MathBoxPainter(_fontSize);
          final (expected, actual) = (await tester.runAsync(
            () async => (
              await _pixels(
                (canvas) => plain.paint(canvas, Offset(3, 60 - baseline)),
              ),
              await _pixels(
                (canvas) => painter.paintTextRun(canvas, run, 3, 60, _black),
              ),
            ),
          ))!;
          check(listEquals(actual, expected)).isTrue;
          check(actual.any((byte) => byte != 0)).isTrue;
          painter.dispose();
          plain.dispose();
        }
      });
    });

    test('there are 37', () => check(languagePhrases).length.equals(37));
  });

  group('text in both directions', () {
    testWidgets('has its carets where the letters are', (tester) async {
      // Drawn as "abc" followed by the Hebrew letters from right to left.
      final (controller, box) = await _field(tester, _text('abc שלום'));
      final hits = box.hitMap.hitBoxes;
      check(hits).length.equals(8);
      final width = box.root.width * _fontSize;
      // `a` starts at the left, `ש` at the right edge.
      check(_caretX(box, controller, 0)).isCloseTo(0, 0.1);
      check(_caretX(box, controller, 4)).isCloseTo(width, 1);
      // After the last letter the caret stands between the two words.
      check(_caretX(box, controller, 8)).isCloseTo(hits[3].rect.right, 0.1);
      _checkLetters(controller, box.hitMap);
    });

    testWidgets('has a highlight only on the selected letters', (tester) async {
      final (controller, box) = await _field(tester, _text('abc שלום'));
      final hits = box.hitMap.hitBoxes;
      List<Rect> highlight(int from, int to) => box.hitMap.selectionRects(
        MathSelection(
          base: _inText(controller, from),
          extent: _inText(controller, to),
        ),
      );

      // `c`, the space and `ש`: two letters of the Hebrew word lie between.
      final parts = highlight(2, 5);
      check(parts).length.equals(2);
      check(parts.first.left).isCloseTo(hits[2].rect.left, 0.1);
      check(parts.first.right).isCloseTo(hits[3].rect.right, 0.1);
      check(parts.last.left).isCloseTo(hits[4].rect.left, 0.1);
      check(parts.last.right).isCloseTo(hits[4].rect.right, 0.1);

      check(highlight(4, 8)).length.equals(1);
      final all = highlight(0, 8);
      check(all).length.equals(1);
      check(all.single.left).isCloseTo(0, 0.1);
      check(all.single.right).isCloseTo(box.root.width * _fontSize, 1);
    });

    testWidgets('keeps its place between math symbols', (tester) async {
      final (controller, box) = await _field(tester, 'x=${_text('שטח')}+y');
      final caret = box.hitMap.caretRect;
      final text = controller.document.root.children[2];
      final slotPath = <SlotSegment>[SlotSegment(text.id, 0)];
      final before = caret(MathPosition(offset: 2)).left;
      final after = caret(MathPosition(offset: 3)).left;
      check(before).isLessThan(after);
      check(caret(MathPosition(slotPath: slotPath, offset: 0)).left)
          .isCloseTo(after, 1);
      check(caret(MathPosition(slotPath: slotPath, offset: 3)).left)
          .isLessThan(after);
    });
  });

  group('letters that share one drawing', () {
    test('divide its width, so that each has a place', () {
      // As the platform reports Khmer: nothing for a letter of a stack, the
      // whole of it for both.
      check(
        _stackedLetters(const <(int, int), (double, double)>{
          (0, 1): (0, 10),
          (1, 3): (10, 30),
          (3, 4): (30, 40),
        }),
      ).deepEquals(<(double, double)>[(5, 15), (15, 25), (25, 35), (35, 45)]);
    });

    test('divide it from the right in right-to-left text', () {
      check(
        _stackedLetters(const <(int, int), (double, double)>{
          (0, 1): (30, 40),
          (1, 3): (10, 30),
          (3, 4): (0, 10),
        }, rtl: true),
      ).deepEquals(<(double, double)>[(35, 45), (25, 35), (15, 25), (5, 15)]);
    });

    test('do not overlap when the first one reports all of it', () {
      // As the platform reports the Tamil ligature க்ஷ.
      check(
        _stackedLetters(const <(int, int), (double, double)>{
          (0, 1): (0, 10),
          (1, 2): (10, 30),
          (2, 3): (18, 30),
          (3, 4): (30, 40),
        }),
      ).deepEquals(<(double, double)>[(5, 15), (15, 23), (23, 35), (35, 45)]);
    });
  });

  group('the fonts', () {
    const own = <String>['Noto Sans Sundanese', 'Noto Sans Javanese'];

    testWidgets("of the app's theme are used for measuring and painting", (
      tester,
    ) async {
      Future<RenderMathEditableBox> pump(List<String> fonts) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamilyFallback: fonts),
            home: const Material(child: MathView(r'\text{ᮃᮊ᮪ᮞᮛ}')),
          ),
        );
        await tester.pumpAndSettle();
        return _box(tester);
      }

      final box = await pump(own);
      final root = box.root;
      check(box.fontFamilyFallback).deepEquals(own);

      // The same fonts again do not lay the formula out again.
      await pump(List<String>.of(own));
      check(identical(box.root, root)).isTrue;

      await pump(const <String>['Another']);
      check(box.fontFamilyFallback).deepEquals(const <String>['Another']);
      check(identical(box.root, root)).isFalse;
    });

    test('of the app come before those of the platform', () {
      const main = KatexFont(KatexFontFamily.main, KatexFontVariant.bold);
      final style = textRunStyleFor(main, 10, fontFamilyFallback: own);
      check(style.fontFamily)
          .equals('packages/flutter_math_editor/KaTeX_Main-Regular');
      check(style.fontWeight).equals(FontWeight.w700);
      check(style.fontFamilyFallback)
          .isNotNull()
          .deepEquals(<String>[...own, 'Times New Roman', 'serif']);
      const sans = KatexFont(
        KatexFontFamily.sansSerif,
        KatexFontVariant.regular,
      );
      check(textRunStyleFor(sans, 10).fontFamilyFallback).isNotNull().isEmpty;
    });

    testWidgets('that arrive late are measured again', (tester) async {
      Future<void> announceFonts() =>
          tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            SystemChannels.system.name,
            SystemChannels.system.codec.encodeMessage(<String, String>{
              'type': 'fontsChange',
            }),
            (_) {},
          );

      final (_, box) = await _field(tester, _text('ไทย'));
      final root = box.root;
      final layouts = box.debugLayoutCount;
      await announceFonts();
      await tester.pump();
      check(identical(box.root, root)).isFalse;
      check(box.debugLayoutCount).isGreaterThan(layouts);

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: MathView(r'\text{ไทย}'),
        ),
      );
      final view = _box(tester);
      final viewRoot = view.root;
      await announceFonts();
      await tester.pump();
      check(identical(view.root, viewRoot)).isFalse;

      // A widget that is gone does not listen any more.
      await tester.pumpWidget(const SizedBox());
      await announceFonts();
      check(tester.takeException()).isNull;
    });

    test('of the run decide its width', () {
      final measure = textRunMeasurerFor(const <String>[]);
      const mono = KatexFont(
        KatexFontFamily.typewriter,
        KatexFontVariant.regular,
      );
      const plainRun = TextRunRequest('mm ł');
      const monoRun = TextRunRequest('mm ł', font: mono);
      check(measure(plainRun).width).isGreaterThan(0);
      check(measure(monoRun).width == measure(plainRun).width).isFalse;
      check(identical(measure(monoRun), measure(monoRun))).isTrue;
    });

    test('of a run in each direction are measured apart', () {
      final measure = textRunMeasurerFor(const <String>[]);
      const leftToRight = TextRunRequest('aمرة');
      const rightToLeft = TextRunRequest('aمرة', rtl: true);
      final first = measure(leftToRight);
      check(identical(measure(rightToLeft), first)).isFalse;
      check(identical(measure(leftToRight), first)).isTrue;
    });
  });

  testWidgets('a caret is as tall as the letters of its script', (
    tester,
  ) async {
    Future<double> caretHeight(String text) async {
      final (controller, box) = await _field(tester, _text(text));
      return box.hitMap.caretRect(_inText(controller, 0)).height;
    }

    final latin = await caretHeight('x');
    check(await caretHeight('ꦏ꧀ꦱ')).isGreaterThan(1.5 * latin);
    check(await caretHeight('မြို့')).isGreaterThan(1.5 * latin);
  });
}
