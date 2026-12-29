/// `\sin -x`: the minus belongs to the argument.
library;

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

const _options = MathExportOptions(
  entryPoint: MathExportEntryPoint.expression,
  knownFunctions: <String>{'f'},
);

MathExportResult _exportDocument(MathDocument document) =>
    MathExportConverter(options: _options).convertDocument(document);

MathExportResult _export(String latex) =>
    _exportDocument(LatexCodec.decode(latex));

String _json(MathExportNode? node) =>
    node == null ? 'null' : jsonEncode(MathExportJson.toJson(node));

void main() {
  group('a leading minus starts the argument', () {
    const grouped = <String, String>{
      r'\sin -1': r'\sin(-1)',
      r'\sin -x^2': r'\sin(-(x^2))',
      r'\sin -2x+1': r'\sin(-2x)+1',
      r'\sin -x-1': r'\sin(-x)-1',
      r'\sin -x/2': r'\sin(-x)/2',
      r'\sin -x\cdot 2': r'\sin(-x)\cdot 2',
      r'\sin -3!': r'\sin(-3!)',
      r'\sin -30^\circ': r'\sin(-30^\circ)',
      r'\sin -\frac{1}{2}x': r'\sin(-\frac{1}{2}x)',
      r'\sin -|x|': r'\sin(-|x|)',
      r'\sin -(x+1)': r'\sin(-(x+1))',
      r'\sin -\cos x': r'\sin(-\cos x)',
      r'\sin\cos -x': r'\sin(\cos(-x))',
      r'\sin --1': r'\sin(--1)',
      r'2\sin -x': r'2\sin(-x)',
      r'a-\sin -1': r'a-\sin(-1)',
      r'\sin^2 -x': r'\sin^2(-x)',
      r'\ln -x+1': r'\ln(-x)+1',
      r'\log -8': r'\log(-8)',
      r'\log_2 -8': r'\log_2(-8)',
      r'\exp -x': r'\exp(-x)',
      r'\operatorname{sqrt} -4': r'\operatorname{sqrt}(-4)',
      r'\operatorname{f} -1': r'\operatorname{f}(-1)',
    };
    for (final MapEntry(key: latex, value: same) in grouped.entries) {
      test('$latex is $same', () {
        final result = _export(latex);
        check(result.errors).isEmpty;
        check(_json(result.node)).equals(_json(_export(same).node));
      });
    }

    test('a derivative reads its body the same way', () {
      check(
        _json(_export(r'\frac{d}{dx} -x^2+1').node),
      ).equals('["Add",["Derivative",["Negate",["Power","x",2]],"x"],1]');
    });

    test('and so does an inverse', () {
      final result = _export(r'\sin^{-1} -x');
      check(_json(result.node)).equals('["Asin",["Negate","x"]]');
      check(result.ambiguities).length.equals(1);
    });

    test('the sign keeps its own id', () {
      final document = LatexCodec.decode(r'\sin -1');
      final function = _exportDocument(document).node! as FunctionExpression;
      final [name, minus, _] = document.root.children;
      check(function.nodeId).equals(name.id);
      check(function.argument).isA<NegateExpression>();
      check(function.argument.nodeId).equals(minus.id);
    });
  });

  test('an operator after the argument still ends it', () {
    const same = <String, String>{
      r'\sin x-1': '["Subtract",["Sin","x"],1]',
      r'\sin x/2': '["Divide",["Sin","x"],2]',
      r'\sin(x)-1': '["Subtract",["Sin","x"],1]',
      r'\sin 2x+1': '["Add",["Sin",["Multiply",2,"x"]],1]',
    };
    for (final MapEntry(key: latex, value: expected) in same.entries) {
      check(_json(_export(latex).node), because: latex).equals(expected);
    }
  });

  test('other signs and operators are still a missing argument', () {
    for (final latex in <String>[
      r'\sin +1',
      r'\sin \cdot 2',
      r'\sin /2',
      r'\log +1',
      r'\sin',
    ]) {
      final document = LatexCodec.decode(latex);
      final error = _exportDocument(document).errors.single;
      check(
        error.code,
        because: latex,
      ).equals(MathExportErrorCode.missingFunctionArgument);
      check(
        error.nodeId,
        because: latex,
      ).equals(document.root.children.first.id);
    }
  });

  test('an unfinished sign is reported where it stands', () {
    for (final latex in <String>[r'\sin -', r'\ln -', r'\frac{d}{dx} -']) {
      final document = LatexCodec.decode(latex);
      final error = _exportDocument(document).errors.single;
      check(
        error.code,
        because: latex,
      ).equals(MathExportErrorCode.missingOperand);
      check(
        error.nodeId,
        because: latex,
      ).equals(document.root.children.last.id);
    }
  });
}
