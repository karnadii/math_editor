/// Every golden PNG has exactly one baseline per supported host platform
///: Linux keeps the files next to the test (`goldens/<name>.png`),
/// macOS keeps its own under `goldens/macos/<name>.png`. A missing counterpart
/// means one host silently tests nothing; an orphan means a renamed or deleted
/// test left a stale baseline behind.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';

import '../architecture/guard_support.dart' show findRoot;

/// Normalizes a file path to forward slashes for set comparisons.
String _normalize(String path) => path.replaceAll(r'\', '/');

/// Returns every golden PNG under [testDir], split by platform.
({Set<String> linux, Set<String> macos}) _goldenFiles(Directory testDir) {
  const macosSegment = '/goldens/macos/';
  final linux = <String>{};
  final macos = <String>{};
  for (final entity in testDir.listSync(recursive: true)) {
    if (entity is! File) {
      continue;
    }
    final path = _normalize(entity.path);
    if (!path.endsWith('.png') || !path.contains('/goldens/')) {
      continue;
    }
    final int index = path.indexOf(macosSegment);
    if (index < 0) {
      linux.add(path);
    } else {
      macos.add(
        '${path.substring(0, index)}/goldens/'
        '${path.substring(index + macosSegment.length)}',
      );
    }
  }
  return (linux: linux, macos: macos);
}

void main() {
  test('every golden PNG has a baseline for each supported host', () {
    final root = findRoot('flutter_math_editor');
    final files = _goldenFiles(
      Directory('${root.path}${Platform.pathSeparator}test'),
    );
    check(files.linux).isNotEmpty;
    check(
      files.macos.difference(files.linux),
      because: 'macOS baseline without a Linux counterpart',
    ).isEmpty;
    check(
      files.linux.difference(files.macos),
      because: 'Linux golden without a macOS baseline',
    ).isEmpty;
  });
}
