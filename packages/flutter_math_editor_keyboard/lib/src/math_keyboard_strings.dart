/// Tab-independent user-facing strings for the shipped math keyboard.
///
/// Ids describe the key, not its position, so a key that moves between tabs
/// keeps one label and one spoken form. New preset keys must
/// take their user-facing text from here instead of spelling a literal in the
/// layout file.
library;

import 'package:meta/meta.dart';

/// A catalogue of keyboard labels keyed by tab-independent semantic ids.
@immutable
final class MathKeyboardStrings {
  /// Creates a catalogue from [values].
  const MathKeyboardStrings(this._values);

  final Map<String, String> _values;

  /// Returns the label for [id].
  ///
  /// Debug builds assert that the id exists so a typo cannot silently ship the
  /// id as a spoken label; release builds fall back to the id.
  String label(String id) {
    final value = _values[id];
    assert(value != null, 'Missing MathKeyboardStrings entry: $id');
    return value ?? id;
  }

  /// The label for [id], or null when the catalogue does not define it.
  String? operator [](String id) => _values[id];

  /// The shipped defaults.
  static const MathKeyboardStrings standard = MathKeyboardStrings(
    <String, String>{
      'tab.123': 'Numbers and operators',
      'tab.fx': 'Functions and calculus',
      'tab.abc': 'Letters',
      'tab.greek': 'Greek letters',
      'key.command': 'Command',
      'key.tab': 'Tab',
      'key.shift': 'Shift',
      'key.up': 'Up arrow',
      'key.down': 'Down arrow',
      'key.left': 'Left arrow',
      'key.right': 'Right arrow',
      'key.enter': 'Enter',
      'key.backspace': 'Backspace',
      'key.sum': 'Sum',
      'key.integral': 'Integral',
      'key.product': 'Product',
      'key.power': 'Power',
      'key.subscript': 'Subscript',
      'key.lparen': 'Left parenthesis',
      'key.rparen': 'Right parenthesis',
      'key.lbracket': 'Left bracket',
      'key.rbracket': 'Right bracket',
      'key.lbrace': 'Left brace',
      'key.rbrace': 'Right brace',
      'key.x': 'x',
      'key.y': 'y',
      'key.pm': 'Plus or minus',
      'key.comma': 'Comma',
      'key.square': 'Square',
      'key.abs': 'Absolute value',
      'key.nthRoot': 'Nth root',
      'key.degree': 'Degree',
      'key.ne': 'Not equal',
      'key.approx': 'Approximately equal',
      'key.cdot': 'Multiply dot',
      'key.le': 'Less than or equal',
      'key.ge': 'Greater than or equal',
      'key.to': 'Rightwards arrow',
      'key.numbersPage': 'Show numbers',
      'key.lettersPage': 'Show letters',
      'key.functionsPage': 'Show functions',
      'key.greekPage': 'Show Greek letters',
      'key.textKeyboard': 'Text keyboard',
      'key.mathKeyboard': 'Math keyboard',
      'key.spaceLanguage': 'Space, hold for languages',
      'key.semicolon': 'Semicolon',
      'key.colon': 'Colon',
      'key.ldots': 'Dots',
      'key.fraction': 'Fraction',
      'key.sqrt': 'Square root',
      'key.pi': 'pi',
      'key.infinity': 'Infinity',
      'key.times': 'Multiply',
      'key.divide': 'Divide',
      'key.partial': 'Partial derivative',
      'key.derivative': 'Derivative',
      'key.nabla': 'Nabla',
      'key.limit': 'Limit',
      'key.aligned': 'Aligned',
      'key.cases': 'Cases',
      'key.pmatrix': 'Parenthesized matrix',
      'key.bmatrix': 'Bracketed matrix',
      'key.removeRow': 'Remove row',
      'key.removeColumn': 'Remove column',
      'key.prevCell': 'Previous cell',
      'key.nextCell': 'Next cell',
      'key.equals': 'Equals',
      'key.minus': 'Subtract',
      'key.plus': 'Add',
      'key.dot': 'Decimal point',
      'key.lt': 'Less than',
      'key.gt': 'Greater than',
      'key.sine': 'Sine',
      'key.cosine': 'Cosine',
      'key.tangent': 'Tangent',
      'key.arcsine': 'Arcsine',
      'key.arccosine': 'Arccosine',
      'key.arctangent': 'Arctangent',
      'key.log': 'Logarithm',
      'key.ln': 'Natural logarithm',
      'key.exp': 'Exponential',
      'key.floor': 'Floor',
      'key.ceil': 'Ceiling',
      'key.round': 'Round',
      'key.mod': 'Modulo',
      'key.factorial': 'Factorial',
      'key.mean': 'Mean',
      'key.median': 'Median',
      'key.stdev': 'Standard deviation',
      'key.ncr': 'Combinations',
      'key.npr': 'Permutations',
    },
  );
}
