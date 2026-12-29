/// Words of other languages in `\text{…}` bodies: what they are saved as, how
/// they are split into letters, and that KaTeX's accents survive lowering.
library;

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// Words KaTeX draws with its own letters and accents.
const Map<String, String> _accented = <String, String>{
  'Spanish': 'área del círculo, año',
  'French': 'élève, français, où, naïf, forêt',
  'German': 'Fläche für Größe',
  'Portuguese': 'região, avô, português',
  'Italian': 'perché è così',
  'Turkish': 'ışık şeğü ölçü',
  'Polish': 'ść żźń',
  'Vietnamese': 'tích hình tròn, số',
  'Pinyin': 'yuán de miànjī, nǐ',
};

/// Words whose letters are more than one code point, split into letters.
const Map<String, List<String>> _letters = <String, List<String>>{
  'Hindi': <String>['क्षे', 'त्र', 'फ', 'ल'],
  'Punjabi': <String>['ਚੱ', 'ਕ', 'ਰ'],
  'Bengali': <String>['বৃ', 'ত্তে', 'র'],
  'Tamil': <String>['வ', 'ட்', 'ட', 'ம்'],
  'Telugu': <String>['వృ', 'త్త'],
  'Thai': <String>['พื้', 'น', 'ที่'],
  'Lao': <String>['ເ', 'ນື້', 'ອ'],
  // Unicode keeps the last sign a letter of its own, as every text field does.
  'Burmese': <String>['စ', 'က်', 'ဝို', 'င်', 'း'],
  'Arabic with vowel signs': <String>['مُ', 'ثَ', 'لَّ', 'ث'],
  'an accent of its own': <String>['e\u0301', 't', 'e\u0301'],
  'emoji': <String>['👩‍🔬', '👍🏽', '🇮🇩'],
};

String _source(String text) => '\\text{${text.replaceAll(' ', r'\ ')}}';

MathDocument _decode(String latex) =>
    LatexCodec.decode(latex, ids: SequentialIdGenerator());

List<String> _values(MathDocument document) => <String>[
  for (final child in (document.root.children.single as TextNode).body.children)
    (child as SymbolNode).value,
];

/// Types [characters] into a text body, one after the other.
EditorState _type(Iterable<String> characters) {
  final ids = SequentialIdGenerator();
  final body = TextNode(id: 'text', body: MathSlot.empty);
  var state = EditorState(
    document: MathDocument(root: MathSlot(<MathNode>[body])),
    selection: MathSelection.collapsed(
      MathPosition(
        slotPath: const <SlotSegment>[SlotSegment('text', 0)],
        offset: 0,
      ),
    ),
  );
  for (final character in characters) {
    state = EditorActions.insertNode(
      state,
      SymbolNode(id: ids.next(), value: character, kind: SymbolKind.text),
    );
  }
  return state;
}

/// The glyphs of [root] with their width, as one line.
String _drawn(BoxNode root) {
  final result = StringBuffer();
  void visit(BoxNode node) {
    switch (node) {
      case GlyphNode():
        result.write('${node.text}${node.font.fontName}@${node.width} ');
      case HBoxNode(:final children) || SpanNode(:final children):
        children.forEach(visit);
      case VListNode(:final positions):
        for (final position in positions) {
          result.write('^${position.shift} ');
          visit(position.box);
        }
      default:
        result.write('$node ');
    }
  }

  visit(root);
  return '$result${root.width}';
}

void main() {
  group('accented letters', () {
    _accented.forEach((language, words) {
      test('$language is drawn as KaTeX draws it', () {
        final source = _source(words);
        final expected = _drawn(renderToBox(source));

        final reopened = _decode(source);
        check(
          _drawn(renderNodesToBox(KatexLowering.lower(reopened))),
        ).equals(expected);

        final typed = _type(words.split('')).document;
        check(
          _drawn(renderNodesToBox(KatexLowering.lower(typed))),
        ).equals(expected);
        check(LatexCodec.encode(typed)).equals(source);
      });
    });

    test('are letters of the text, not raw LaTeX', () {
      check(
        _values(_decode(r'\text{déjà}')),
      ).deepEquals(<String>['d', 'é', 'j', 'à']);
    });

    test('written as a command stay a command and are drawn upright', () {
      const source = r"\text{\c{s}\'e}";
      final document = _decode(source);
      check(LatexCodec.encode(document)).equals(source);
      check(
        _drawn(renderNodesToBox(KatexLowering.lower(document))),
      ).equals(_drawn(renderToBox(source)));
    });

    test('outside a text body are drawn as KaTeX draws them', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          SymbolNode(id: 'a', value: 'é', kind: SymbolKind.variable),
        ]),
      );
      check(
        _drawn(renderNodesToBox(KatexLowering.lower(document))),
      ).equals(_drawn(renderToBox('é')));
    });
  });

  group('letters of several code points', () {
    _letters.forEach((script, letters) {
      final word = letters.join();

      test('$script is split into letters when it is opened', () {
        final document = _decode(_source(word));
        check(_values(document)).deepEquals(letters);
        check(LatexCodec.encode(document)).equals(_source(word));
      });

      test('$script typed one code point at a time gives the same', () {
        final state = _type(word.runes.map(String.fromCharCode));
        check(_values(state.document)).deepEquals(letters);
        check(state.selection.extent.offset).equals(letters.length);
      });

      test('Backspace deletes a whole letter of $script', () {
        final state = SmartInput.backspace(
          _type(word.runes.map(String.fromCharCode)),
        );
        check(
          _values(state.document),
        ).deepEquals(letters.sublist(0, letters.length - 1));
      });

      test('text() makes the same letters of $script', () {
        final node = MathNodeFactory(SequentialIdGenerator()).text(word);
        check(<String>[
          for (final child in node.body.children) (child as SymbolNode).value,
        ]).deepEquals(letters);
      });
    });

    test('a mark typed after moving the caret joins the letter there', () {
      final typed = _type(<String>['ก', 'น']);
      final state = EditorActions.insertNode(
        EditorState(
          document: typed.document,
          selection: MathSelection.collapsed(
            MathPosition(slotPath: typed.selection.extent.slotPath, offset: 1),
          ),
        ),
        SymbolNode(id: 'mark', value: 'ี', kind: SymbolKind.text),
      );
      check(_values(state.document)).deepEquals(<String>['กี', 'น']);
      check(state.selection.extent.offset).equals(1);
    });

    test('a mark at the start of the text stands alone', () {
      check(
        _values(_type(<String>['ี', 'ก']).document),
      ).deepEquals(<String>['ี', 'ก']);
    });
  });
}
