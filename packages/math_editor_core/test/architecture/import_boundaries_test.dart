/// Core import-boundary guard.
///
/// Uses the same cwd-independent root discovery and directive parser as the
/// other architecture guards. The real-tree checks below are the non-vacuity
/// half; the mutation half lives in `boundaries_test.dart`.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:test/test.dart';

import 'guard_support.dart';

/// The known cross-package `src/` imports.
///
/// `katex_layout` does not export its symbol table.
const _crossPackageSrcDebt = <String>{
  'package:katex_layout/src/symbols/symbols.dart',
};

void main() {
  final root = findRoot('math_editor_core');

  test('lib directories exist so the guard cannot pass vacuously', () {
    for (final relative in <String>[
      'lib',
      'lib/src/model',
      'lib/src/katex_bridge',
      'lib/src/export',
    ]) {
      check(
        Directory(
          '${root.path}${Platform.pathSeparator}'
          '${relative.replaceAll('/', Platform.pathSeparator)}',
        ).existsSync(),
        because: relative,
      ).isTrue;
    }
  });

  test('no file under lib/ references package:flutter', () {
    final offenders = <String>[];
    for (final file in dartFiles(root, 'lib')) {
      for (final directive in parseDirectives(file.readAsStringSync())) {
        for (final uri in directive.uris) {
          if (uri.startsWith('package:flutter')) {
            offenders.add('${file.path}: $uri');
          }
        }
      }
    }
    check(offenders, because: 'package:flutter in core').isEmpty;
  });

  test('src/model/ does not import selection, editing or katex_bridge', () {
    final offenders = <String>[];
    for (final file in dartFiles(root, 'lib/src/model')) {
      for (final directive in parseDirectives(file.readAsStringSync())) {
        for (final uri in directive.uris) {
          if (uri.contains('/selection/') ||
              uri.contains('/editing/') ||
              uri.contains('/katex_bridge/')) {
            offenders.add('${file.path}: $uri');
          }
        }
      }
    }
    check(offenders, because: 'model importing upper layers').isEmpty;
  });

  test('src/export/ never imports the codec or a parser', () {
    final offenders = <String>[];
    for (final file in dartFiles(root, 'lib/src/export')) {
      for (final directive in parseDirectives(file.readAsStringSync())) {
        for (final uri in directive.uris) {
          if (uri.contains('/katex_bridge/') ||
              uri.contains('/editing/') ||
              uri.contains('/selection/') ||
              uri.startsWith('package:katex_layout')) {
            offenders.add('${file.path}: $uri');
          }
        }
      }
    }
    check(offenders, because: 'export must consume the AST, not LaTeX').isEmpty;
  });

  test('only src/katex_bridge/ imports package:katex_layout', () {
    final offenders = <String>[];
    for (final file in dartFiles(root, 'lib')) {
      if (file.path.contains('katex_bridge')) continue;
      for (final directive in parseDirectives(file.readAsStringSync())) {
        for (final uri in directive.uris) {
          if (uri.startsWith('package:katex_layout')) {
            offenders.add('${file.path}: $uri');
          }
        }
      }
    }
    check(offenders, because: 'bridge boundary violations').isEmpty;
  });

  test('a relative self-import in model is detected on a temp copy', () {
    final temp = tempTree(<String, String>{
      'lib/src/model/m.dart': "import './m.dart';\n",
    });
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File(
      '${temp.path}${Platform.pathSeparator}lib${Platform.pathSeparator}src'
      '${Platform.pathSeparator}model${Platform.pathSeparator}m.dart',
    );
    final directives = parseDirectives(file.readAsStringSync());
    check(directives.single.uris.single).equals('./m.dart');
    check(
      resolveRelative(file.path, './m.dart'),
      because: 'relative self-reference resolves to the same file',
    ).equals(file.path);
  });

  test('lib/ imports no other package src/ library', () {
    check(
      crossPackageSrcImportOffenders(
        root,
        packageName: 'math_editor_core',
        allowed: _crossPackageSrcDebt,
      ),
      because: 'cross-package src imports in core lib/',
    ).isEmpty;
  });

  group('cross-package src guard fails on a violation', () {
    test('a dependency src import is reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import 'package:katex_layout/src/symbols/symbols.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = crossPackageSrcImportOffenders(
        temp,
        packageName: 'math_editor_core',
      );
      check(offenders, because: 'injected core -> katex_layout/src').isNotEmpty;
      check(offenders.single).contains('package:katex_layout/src/');
    });

    test('the recorded debt is only hidden when explicitly allowed', () {
      final temp = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import 'package:katex_layout/src/symbols/symbols.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      check(
        crossPackageSrcImportOffenders(
          temp,
          packageName: 'math_editor_core',
          allowed: _crossPackageSrcDebt,
        ),
        because: 'the allowlist covers the known import',
      ).isEmpty;
    });

    test('the package own src import is allowed', () {
      final temp = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import 'package:math_editor_core/src/model/ast.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      check(
        crossPackageSrcImportOffenders(temp, packageName: 'math_editor_core'),
        because: 'own src/ is not cross-package',
      ).isEmpty;
    });

    test('a relative import escaping the package root is reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import '../../../../math_editor_core/lib/src/model/ast.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = crossPackageSrcImportOffenders(
        temp,
        packageName: 'math_editor_core',
      );
      check(offenders, because: 'relative escape').isNotEmpty;
      check(offenders.single).contains('escapes package root');
    });

    test('in-package relative imports and parts are not reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/model/m.dart': '''
import './n.dart';
import '../export/e.dart';
part 'm_part.dart';
''',
        'lib/src/model/n.dart': 'library;\n',
        'lib/src/model/m_part.dart': "part of 'm.dart';\n",
        'lib/src/export/e.dart': 'library;\n',
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      check(
        crossPackageSrcImportOffenders(temp, packageName: 'math_editor_core'),
        because: 'normal in-package relative directives',
      ).isEmpty;
    });
  });
}
