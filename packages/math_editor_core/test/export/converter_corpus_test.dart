import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:collection/collection.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import '../architecture/guard_support.dart' show findRoot;

// A curated converter corpus. Each expected tree is checked twice: as
// MathJSON output and as a structural round trip. Error entries pin the
// positioned failure code.

void main() {
  final root = findRoot('math_editor_core');
  final file = File(
    '${root.path}${Platform.pathSeparator}test'
    '${Platform.pathSeparator}export${Platform.pathSeparator}corpus.json',
  );
  final corpus = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  final entries = (corpus['entries']! as List<Object?>)
      .cast<Map<String, Object?>>();

  test('the corpus has exactly 66 unique entries', () {
    check(entries.length).equals(66);
    final names = entries.map((entry) => entry['name']).toList();
    check(names.toSet().length).equals(names.length);
  });

  test('the corpus covers every required family', () {
    final names = entries.map((entry) => entry['name']! as String).toList();
    for (final prefix in <String>[
      'algebra',
      'trig',
      'calc',
      'inequality',
      'piecewise',
      'point',
      'list',
      'typed',
      'paste',
      'unbalanced',
    ]) {
      check(
        names.where((name) => name.startsWith(prefix)),
        because: prefix,
      ).isNotEmpty;
    }
  });

  test('every row of a pasted multi-expression payload converts', () {
    final entry = entries.singleWhere(
      (entry) => entry['name'] == 'paste-geogebra-multirow',
    );
    final normalized = MathPasteNormalizer.normalize(entry['raw']! as String);
    check(normalized.expressions.length).equals(2);
    for (final latex in normalized.expressions) {
      final result = MathExportConverter().convertDocument(
        LatexCodec.decode(latex),
      );
      check(result.errors, because: latex).isEmpty;
      check(result.node, because: latex).isNotNull;
    }
  });

  for (final entry in entries) {
    final name = entry['name']! as String;
    test(name, () {
      final options = MathExportOptions(
        knownFunctions: _strings(entry['knownFunctions']),
        userFunctionNames: _strings(entry['userFunctionNames']),
        implicitMultiplication: entry['implicitMultiplication'] != false,
        entryPoint: switch (entry['entryPoint'] as String?) {
          'expression' => MathExportEntryPoint.expression,
          'statement' => MathExportEntryPoint.statement,
          _ => MathExportEntryPoint.auto,
        },
      );
      final document = _documentFor(entry);
      final result = MathExportConverter(
        options: options,
      ).convertDocument(document);
      final expectedError = entry['error'] as String?;
      if (expectedError != null) {
        check(result.node, because: name).isNull;
        check(result.errors, because: name).isNotEmpty;
        check(
          result.errors.first.code.name,
          because: name,
        ).equals(expectedError);
        final errorNodeId = result.errors.first.nodeId;
        check(errorNodeId, because: name).isNotNull;
        final expectedNode = entry['errorNode'];
        if (expectedNode is Map<String, Object?>) {
          check(
            _findTypedNodeId(document, expectedNode['type']! as String),
            because: '$name exact error node',
          ).equals(errorNodeId!);
        } else {
          final expectedValue = entry['errorNodeValue'] as String?;
          if (expectedValue != null) {
            check(
              _findNodeId(document, expectedValue),
              because: '$name exact error node',
            ).equals(errorNodeId!);
          }
        }
        return;
      }
      check(result.errors, because: name).isEmpty;
      final node = result.node;
      check(node, because: name).isNotNull;
      final expected = entry['expected'];
      check(
        const DeepCollectionEquality().equals(
          MathExportJson.toJson(node!),
          expected,
        ),
        because: name,
      ).isTrue;
      final restored = MathExportJson.fromJson(expected);
      check(restored.equalsIgnoringIds(node), because: name).isTrue;
    });
  }
}

MathDocument _documentFor(Map<String, Object?> entry) {
  if (entry['input'] == 'typed') {
    return _typedDocument(entry['raw']! as String);
  }
  final source = entry['source'] as String?;
  if (source == 'desmos' || source == 'geogebra') {
    final normalized = MathPasteNormalizer.normalize(entry['raw']! as String);
    return LatexCodec.decode(normalized.expressions.first);
  }
  return LatexCodec.decode(entry['latex']! as String);
}

MathDocument _typedDocument(String input) {
  var state = EditorState(
    document: const MathDocument(),
    selection: MathSelection.collapsed(MathPosition(offset: 0)),
  );
  for (final character in input.split('')) {
    final smart = SmartInput.applyCharacter(state, character);
    state = identical(smart, state)
        ? EditorActions.insertSymbol(state, character)
        : smart;
  }
  return state.document;
}

String _findTypedNodeId(MathDocument document, String type) {
  String? visit(MathSlot slot) {
    for (final node in slot.children) {
      if (node.runtimeType.toString() == type) return node.id;
      for (final child in node.slots) {
        final found = visit(child);
        if (found != null) return found;
      }
    }
    return null;
  }

  final found = visit(document.root);
  if (found == null) throw StateError('No AST node of type "$type"');
  return found;
}

String _findNodeId(MathDocument document, String value) {
  String? visit(MathSlot slot) {
    for (final node in slot.children) {
      if (node is SymbolNode && node.value == value) return node.id;
      if (node is FunctionNode && node.name == value) return node.id;
      for (final child in node.slots) {
        final found = visit(child);
        if (found != null) return found;
      }
    }
    return null;
  }

  final found = visit(document.root);
  if (found == null) throw StateError('No AST node with value "$value"');
  return found;
}

Set<String> _strings(Object? value) {
  if (value is! List) return const <String>{};
  return <String>{for (final item in value) item! as String};
}
