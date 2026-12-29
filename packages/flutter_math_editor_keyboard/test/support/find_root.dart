import 'dart:io';

/// Finds a package root by walking up from the test script and the cwd.
Directory findRoot(String packageName) {
  for (final start in <Directory>[
    File.fromUri(Platform.script).parent,
    Directory.current,
  ]) {
    var dir = start;
    for (var i = 0; i < 14; i++) {
      final pubspec = File('${dir.path}${Platform.pathSeparator}pubspec.yaml');
      if (pubspec.existsSync() &&
          pubspec.readAsStringSync().contains('name: $packageName\n')) {
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  throw StateError('Could not locate package root for $packageName');
}
