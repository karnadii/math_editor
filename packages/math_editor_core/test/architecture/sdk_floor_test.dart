import 'dart:io';

import 'package:checks/checks.dart';
import 'package:test/test.dart';

/// The pure-Dart packages, which also work without Flutter.
const List<String> _pureDartPubspecs = <String>[
  'packages/math_editor_core/pubspec.yaml',
  'packages/math_editor_expressions/pubspec.yaml',
];

/// The Flutter packages and the workspace.
const List<String> _flutterPubspecs = <String>[
  'pubspec.yaml',
  'packages/flutter_math_editor/pubspec.yaml',
  'packages/flutter_math_editor_keyboard/pubspec.yaml',
  'packages/flutter_math_editor/example/pubspec.yaml',
];

/// Matches only an environment-level SDK constraint, never `sdk: flutter`.
final RegExp _sdkFloor311 = RegExp(
  r'^\s+sdk:\s*\^3\.11\.0\s*$',
  multiLine: true,
);
final RegExp _sdkFloor313 = RegExp(
  r'^\s+sdk:\s*\^3\.13\.0\s*$',
  multiLine: true,
);

/// Finds the workspace root by walking up from the working directory, then
/// from the test script, so the guard passes regardless of the launch cwd.
Directory _repoRoot() {
  for (final start in <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ]) {
    var dir = start;
    for (var i = 0; i < 12; i++) {
      final pubspec = File('${dir.path}${Platform.pathSeparator}pubspec.yaml');
      if (pubspec.existsSync() &&
          pubspec.readAsStringSync().contains('name: math_editor_workspace')) {
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  throw StateError('Could not locate the workspace root');
}

/// Asserts every pubspec in [paths] declares the SDK floor matched by [floor].
void _expectSdkFloor(List<String> paths, RegExp floor, String label) {
  for (final relativePath in paths) {
    final file = File(
      '${_repoRoot().path}${Platform.pathSeparator}'
      '${relativePath.split('/').join(Platform.pathSeparator)}',
    );
    check(file.existsSync(), because: relativePath).isTrue;
    check(
      floor.hasMatch(file.readAsStringSync()),
      because: '$relativePath declares the $label SDK floor',
    ).isTrue;
  }
}

void main() {
  test('pure-Dart pubspecs declare sdk: ^3.11.0', () {
    _expectSdkFloor(_pureDartPubspecs, _sdkFloor311, '^3.11.0');
  });

  test('Flutter and workspace pubspecs declare sdk: ^3.13.0', () {
    _expectSdkFloor(_flutterPubspecs, _sdkFloor313, '^3.13.0');
  });
}
