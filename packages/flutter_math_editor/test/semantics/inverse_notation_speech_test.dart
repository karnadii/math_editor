/// `\sin^{-1}x` is spoken the way it is written: which of its two
/// readings a host uses is not known here, and saying one would hide it.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

void main() {
  test('the notation is spoken as written, and arcsin by its name', () {
    String speak(String latex) =>
        const SpokenMath().verbalize(LatexCodec.decode(latex));

    check(speak(r'\sin^{-1}x')).equals('sin to the power minus 1, end power x');
    check(speak(r'\arcsin x')).equals('arcsin x');
    check(speak(r'\sin\left(x\right)^{-1}')).equals(
      'sin open parenthesis x close parenthesis to the power minus 1, '
      'end power',
    );
  });
}
