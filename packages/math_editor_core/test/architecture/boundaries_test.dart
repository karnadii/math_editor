/// Architecture guards for `math_editor_core`.
///
/// Every detector lives in `guard_support.dart` and takes an explicit root, so
/// the same function is exercised against the real tree (non-vacuity) and
/// against synthetic temp trees (mutation tests). A bypass only counts as
/// fixed when injecting it into a temp copy makes the detector report it.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:test/test.dart';

import 'guard_support.dart';

const _allowedEdges = <String, Set<String>>{
  'model': <String>{},
  'selection': <String>{'model'},
  'katex_bridge': <String>{'model'},
  'editing': <String>{'katex_bridge', 'model', 'selection'},
  // The export tree reads the AST and registry; it never reaches the
  // parser or the KaTeX bridge.
  'export': <String>{'model'},
};

const _coreAllowedDeps = <String>{
  'characters',
  'katex_layout',
  'meta',
  'collection',
};

void main() {
  final root = findRoot('math_editor_core');
  final graph = srcGraph(
    Directory(
      '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}src',
    ),
    'math_editor_core',
  );

  group('real core tree (non-vacuity)', () {
    test('lib/src exists and the parsed graph has the expected edges', () {
      check(
        File('${root.path}${Platform.pathSeparator}pubspec.yaml').existsSync(),
      ).isTrue;
      check(graph.isEmpty, because: 'parsed core module graph').isFalse;
      const expected = <String>{
        'editing->katex_bridge',
        'editing->model',
        'editing->selection',
        'katex_bridge->model',
        'export->model',
        'selection->model',
      };
      final missing = <String>[];
      for (final edge in expected) {
        final parts = edge.split('->');
        if (!(graph[parts[0]] ?? const <String>{}).contains(parts[1])) {
          missing.add(edge);
        }
      }
      check(missing, because: 'expected core edges').isEmpty;
    });

    test('no forbidden directives in lib/', () {
      check(
        forbiddenDirectiveOffenders(
          root,
          packageName: 'math_editor_core',
          flavor: 'core',
        ),
        because: 'forbidden core directives',
      ).isEmpty;
    });

    test('only katex_bridge imports katex_layout', () {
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

    test('graph is acyclic and only uses allowed edges', () {
      check(cycleLabels(graph), because: 'core import cycles').isEmpty;
      check(
        edgeViolations(graph, _allowedEdges),
        because: 'core edge DAG',
      ).isEmpty;
    });

    test('editing uses the bridge port only from documented files', () {
      const portFiles = <String>{
        'command_mode.dart',
        'math_paste_normalizer.dart',
      };
      final offenders = <String>[];
      for (final file in dartFiles(root, 'lib/src/editing')) {
        if (portFiles.any(file.path.endsWith)) continue;
        for (final directive in parseDirectives(file.readAsStringSync())) {
          for (final uri in directive.uris) {
            if (uri.contains('katex_bridge')) {
              offenders.add('${file.path}: $uri');
            }
          }
        }
      }
      check(offenders, because: 'editing -> bridge outside the port').isEmpty;
      for (final port in portFiles) {
        final source = File(
          '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}'
          'src${Platform.pathSeparator}editing${Platform.pathSeparator}$port',
        ).readAsStringSync();
        check(source, because: port).contains('DOCUMENTED ONE-WAY PORT');
      }
    });

    test('pubspec runtime dependencies match the allowlist', () {
      final deps = runtimeDependencies(
        File(
          '${root.path}${Platform.pathSeparator}pubspec.yaml',
        ).readAsStringSync(),
      );
      check(deps.difference(_coreAllowedDeps).toList()..sort()).isEmpty;
    });

    test('no process-wide id-generator fallback in production lib code', () {
      final offenders = <String>[];
      for (final file in dartFiles(root, 'lib')) {
        if (file.path.endsWith('id_generator.dart') ||
            file.path.endsWith('math_editor_core.dart')) {
          continue;
        }
        final code = stripComments(file.readAsStringSync());
        if (RegExp(r'\bdefaultIdGenerator\b').hasMatch(code)) {
          offenders.add(file.path);
        }
      }
      check(
        offenders,
        because: 'global id generator referenced from lib/',
      ).isEmpty;
    });

    test('no top-level or static mutable state in lib/', () {
      check(
        mutableStateInTree(root),
        because: 'global mutable fields in core lib/',
      ).isEmpty;
    });
  });

  group('guard bypasses fail on a mutated temp tree', () {
    test('self-import of the own barrel is reported', () {
      final root = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import 'package:math_editor_core/math_editor_core.dart';\n",
      });
      addTearDown(() => root.deleteSync(recursive: true));
      final offenders = forbiddenDirectiveOffenders(
        root,
        packageName: 'math_editor_core',
        flavor: 'core',
      );
      check(offenders, because: 'barrel self-import').isNotEmpty;
      check(offenders.single).contains('self-import');
    });

    test('conditional dart:js_interop import is reported', () {
      final root = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import 'x.dart' if (dart.library.js_interop) 'dart:js_interop';\n",
      });
      addTearDown(() => root.deleteSync(recursive: true));
      check(
        forbiddenDirectiveOffenders(
          root,
          packageName: 'math_editor_core',
          flavor: 'core',
        ),
        because: 'conditional dart:js_interop',
      ).isNotEmpty;
    });

    test('forbidden dart: libraries are each reported', () {
      for (final library in coreForbiddenDartLibraries) {
        final root = tempTree(<String, String>{
          'lib/src/model/m.dart': "import '$library';\n",
        });
        addTearDown(() => root.deleteSync(recursive: true));
        check(
          forbiddenDirectiveOffenders(
            root,
            packageName: 'math_editor_core',
            flavor: 'core',
          ),
          because: 'forbidden $library import',
        ).isNotEmpty;
      }
    });

    test('a part directive crossing a module boundary is reported', () {
      final root = tempTree(<String, String>{
        'lib/src/model/m.dart': "part '../editing/e.dart';\n",
        'lib/src/editing/e.dart': "part of 'm.dart';\n",
      });
      addTearDown(() => root.deleteSync(recursive: true));
      final offenders = forbiddenDirectiveOffenders(
        root,
        packageName: 'math_editor_core',
        flavor: 'core',
      );
      check(offenders, because: 'cross-module part').isNotEmpty;
      check(offenders.single).contains('model -> editing');
    });

    test('multi-line imports with show / hide / as are parsed', () {
      final root = tempTree(<String, String>{
        'lib/src/model/m.dart': '''
import
  '../selection/s.dart'
  show S;
import '../editing/e.dart' hide E;
import '../katex_bridge/k.dart' as k;
''',
        'lib/src/selection/s.dart': 'library;\n',
        'lib/src/editing/e.dart': 'library;\n',
        'lib/src/katex_bridge/k.dart': 'library;\n',
      });
      addTearDown(() => root.deleteSync(recursive: true));
      final directives = parseDirectives(
        File(
          '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}'
          'src${Platform.pathSeparator}model${Platform.pathSeparator}m.dart',
        ).readAsStringSync(),
      );
      check(directives.length).equals(3);
      final graph = srcGraph(srcOf(root), 'math_editor_core');
      check(
        graph['model'] ?? const <String>{},
        because: 'model edges',
      ).contains('selection');
      check(graph['model']!, because: 'hide edge').contains('editing');
      check(graph['model']!, because: 'as edge').contains('katex_bridge');
    });

    test('a forbidden package:flutter import in core is reported', () {
      for (final source in <String>[
        "import 'package:flutter/widgets.dart';\n",
        "import\n  'package:flutter/material.dart'\n  show Widget;\n",
      ]) {
        final root = tempTree(<String, String>{'lib/src/model/m.dart': source});
        addTearDown(() => root.deleteSync(recursive: true));
        check(
          forbiddenDirectiveOffenders(
            root,
            packageName: 'math_editor_core',
            flavor: 'core',
          ),
          because: 'package:flutter in core',
        ).isNotEmpty;
      }
    });

    test('katex_layout outside katex_bridge is reported', () {
      final root = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import 'package:katex_layout/katex_layout.dart';\n",
        'lib/src/katex_bridge/k.dart':
            "import 'package:katex_layout/katex_layout.dart';\n",
      });
      addTearDown(() => root.deleteSync(recursive: true));
      final offenders = forbiddenDirectiveOffenders(
        root,
        packageName: 'math_editor_core',
        flavor: 'core',
      );
      check(offenders.length).equals(1);
      check(offenders.single).contains('model');
    });

    test('an out-of-allowlist runtime dependency is reported', () {
      final deps = runtimeDependencies('''
name: math_editor_core
dependencies:
  katex_layout: ^0.1.0
  evil_package: ^1.0.0
dev_dependencies:
  test: ^1.0.0
''');
      check(deps).contains('evil_package');
      check(deps.difference(_coreAllowedDeps)).contains('evil_package');
    });

    test('a forbidden module edge is reported by the graph guard', () {
      final root = tempTree(<String, String>{
        'lib/src/model/m.dart': "import '../editing/e.dart';\n",
        'lib/src/editing/e.dart': 'library;\n',
      });
      addTearDown(() => root.deleteSync(recursive: true));
      final injected = srcGraph(srcOf(root), 'math_editor_core');
      check(
        edgeViolations(injected, _allowedEdges),
        because: 'model -> editing is outside the core DAG',
      ).contains('model -> editing');
    });
  });

  group('global-state detector fires on injected fields', () {
    test(
      'a top-level mutable and a static mutable field are both reported',
      () {
        final offenders = mutableStateOffenders('lib/src/model/leak.dart', '''
library;
import 'dart:collection';
int leakedCounter = 0;
final List<String> leakedList = <String>[];
final Map<String, int> leakedMap = <String, int>{};
class Holder {
  static int staticLeak = 0;
  static final ValueNotifier<int> notifier = ValueNotifier<int>(0);
  int instanceField = 0;
}
''');
        check(offenders, because: 'injected global mutable fields').isNotEmpty;
        check(offenders.any((o) => o.contains('leakedCounter'))).isTrue;
        check(offenders.any((o) => o.contains('leakedList'))).isTrue;
        check(offenders.any((o) => o.contains('leakedMap'))).isTrue;
        check(offenders.any((o) => o.contains('staticLeak'))).isTrue;
        check(offenders.any((o) => o.contains('notifier'))).isTrue;
        check(offenders.any((o) => o.contains('instanceField'))).isFalse;
      },
    );
  });

  test('an empty module tree is reported, not silently passed', () {
    final root = tempTree(<String, String>{});
    addTearDown(() => root.deleteSync(recursive: true));
    check(srcGraph(srcOf(root), 'math_editor_core').isEmpty).isTrue;
    check(graph.isEmpty).isFalse;
  });
}
