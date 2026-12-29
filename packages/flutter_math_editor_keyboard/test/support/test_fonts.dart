/// Test-only loader for the real Roboto and MaterialIcons fonts.
///
/// `flutter_test` otherwise paints every `Text`/`Icon` with Ahem, so a golden
/// and an ink-bounds assertion would measure solid squares, not glyphs. The
/// fonts are loaded **per test file** by calling [loadKeyboardFonts] from
/// `setUpAll`; they are deliberately NOT added to `flutter_test_config.dart`,
/// because that would swap the font of every other golden in the package.
///
/// The KaTeX families are already loaded globally by `flutter_test_config.dart`
/// and are left alone here.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The blue seed used by every keyboard golden and ink measurement.
const Color keyboardSeed = Color(0xFF0061A4);

bool _loaded = false;

/// The directory holding the Flutter SDK's material fonts.
///
/// Resolution order: `FLUTTER_ROOT`, then ancestors of the running Dart VM
/// (the `dart` binary shipped inside the SDK), then asdf's Flutter installs.
/// Throws a [StateError] with the tried locations when nothing is found, so a
/// missing font cache can never silently fall back to Ahem.
Directory materialFontsDirectory() {
  final sep = Platform.pathSeparator;
  final tried = <String>[];

  String candidate(String root) =>
      <String>[root, 'bin', 'cache', 'artifacts', 'material_fonts'].join(sep);

  final envRoot = Platform.environment['FLUTTER_ROOT'];
  if (envRoot != null && envRoot.isNotEmpty) {
    final dir = Directory(candidate(envRoot));
    if (dir.existsSync()) return dir;
    tried.add(dir.path);
  }

  var dir = Directory(File(Platform.resolvedExecutable).parent.path);
  for (var i = 0; i < 12; i++) {
    final fonts = Directory(candidate(dir.path));
    if (fonts.existsSync()) return fonts;
    tried.add(fonts.path);
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }

  final home = Platform.environment['HOME'];
  if (home != null) {
    final installs = Directory(
      <String>[home, '.asdf', 'installs', 'flutter'].join(sep),
    );
    if (installs.existsSync()) {
      final versions =
          installs
              .listSync()
              .whereType<Directory>()
              .map((d) => Directory(candidate(d.path)))
              .where((d) => d.existsSync())
              .toList()
            ..sort((a, b) => b.path.compareTo(a.path));
      if (versions.isNotEmpty) return versions.first;
    }
  }

  throw StateError(
    'Could not find material_fonts for the keyboard font tests. '
    'Set FLUTTER_ROOT to a Flutter SDK whose '
    'bin/cache/artifacts/material_fonts directory exists. Tried: '
    '${tried.join(', ')}',
  );
}

/// Loads Roboto (Regular/Medium/Bold) and MaterialIcons once per process.
///
/// Call from `setUpAll` in a keyboard test file. Idempotent: a second call is
/// a no-op, so several `setUpAll` hooks in one executable are harmless.
Future<void> loadKeyboardFonts() async {
  if (_loaded) return;
  TestWidgetsFlutterBinding.ensureInitialized();
  final fonts = materialFontsDirectory();
  final sep = Platform.pathSeparator;

  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final name in files) {
      final file = File('${fonts.path}$sep$name');
      if (!file.existsSync()) {
        throw StateError('Missing keyboard test font: ${file.path}');
      }
      final bytes = await file.readAsBytes();
      loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await load('Roboto', <String>[
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]);
  // BoldItalic/Italic are not needed by the keyboard but load them too when a
  // future key uses an italic style.
  await load('MaterialIcons', const <String>['MaterialIcons-Regular.otf']);
  _loaded = true;
}
