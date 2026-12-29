// Loads the bundled KaTeX fonts for every flutter_test executable in this
// package. Without this, flutter_test falls back to the Ahem test font (solid
// squares), which would make the painter goldens verify nothing about glyph
// rendering.
//
// Fonts are read from the package directory rather than `rootBundle`: the
// bundle's root follows the launch cwd, which made the architecture guards
// fail when `flutter test` was invoked from the workspace root.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'architecture/guard_support.dart' show findRoot;

/// The 20 font families declared in `pubspec.yaml`.
const List<String> katexFontFamilies = <String>[
  'KaTeX_Main-Regular',
  'KaTeX_Main-Bold',
  'KaTeX_Main-Italic',
  'KaTeX_Main-BoldItalic',
  'KaTeX_Math-Italic',
  'KaTeX_Math-BoldItalic',
  'KaTeX_AMS-Regular',
  'KaTeX_Size1-Regular',
  'KaTeX_Size2-Regular',
  'KaTeX_Size3-Regular',
  'KaTeX_Size4-Regular',
  'KaTeX_Caligraphic-Regular',
  'KaTeX_Caligraphic-Bold',
  'KaTeX_Fraktur-Regular',
  'KaTeX_Fraktur-Bold',
  'KaTeX_SansSerif-Regular',
  'KaTeX_SansSerif-Bold',
  'KaTeX_SansSerif-Italic',
  'KaTeX_Script-Regular',
  'KaTeX_Typewriter-Regular',
];

/// Golden PNG baselines are per host OS because font rasterization differs. Linux keeps them next to the test (`goldens/<name>.png`);
/// macOS reads and writes `goldens/macos/<name>.png`. Non-PNG snapshots (for
/// example the keyboard geometry JSON) stay shared.
class PlatformGoldenFileComparator extends LocalFileComparator {
  PlatformGoldenFileComparator(super.testFile);

  @override
  Uri getTestUri(Uri key, int? version) {
    final Uri resolved = super.getTestUri(key, version);
    if (!Platform.isMacOS || !resolved.path.endsWith('.png')) {
      return resolved;
    }
    final int slash = resolved.path.lastIndexOf('/');
    final String directory = slash < 0
        ? '.'
        : resolved.path.substring(0, slash);
    final String name = resolved.path.substring(slash + 1);
    return resolved.replace(path: '$directory/macos/$name');
  }
}

/// Routes golden reads and writes to the current host's baseline directory.
void installPlatformGoldenComparator() {
  if (!Platform.isMacOS) {
    return;
  }
  final GoldenFileComparator current = goldenFileComparator;
  if (current is LocalFileComparator) {
    // LocalFileComparator derives its basedir from the test file's directory;
    // an anchor inside the existing basedir keeps that directory unchanged.
    goldenFileComparator = PlatformGoldenFileComparator(
      current.basedir.resolve('golden_anchor.dart'),
    );
  }
}

/// Loads every bundled KaTeX font before the tests run.
Future<void> testExecutable(Future<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  installPlatformGoldenComparator();
  final packageRoot = findRoot('flutter_math_editor');
  for (final family in katexFontFamilies) {
    final file = File(
      '${packageRoot.path}${Platform.pathSeparator}fonts'
      '${Platform.pathSeparator}$family.ttf',
    );
    final bytes = await file.readAsBytes();
    final loader = FontLoader('packages/flutter_math_editor/$family')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
  await testMain();
}
