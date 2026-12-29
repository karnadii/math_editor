/// Architecture guards for `flutter_math_editor`.
///
/// All detectors live in `guard_support.dart`, take an explicit root, and are
/// exercised against both the real tree (non-vacuity) and synthetic temp trees
/// (mutation tests). Root discovery tries the test script first, then the cwd,
/// so the suite passes from the repo root, the package root or `test/`.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'guard_support.dart';

const _allowedEdges = <String, Set<String>>{
  // DOCUMENTED ONE-WAY EDGE (file level): the keyboard port files
  // in foundation/ reference MathEditingController; controller files only
  // reference leaf foundation value types, never a port file, so the file
  // graph stays acyclic (see the cycle exemption below).
  'foundation': <String>{'controller'},
  'theme': <String>{},
  'caching': <String>{},
  'license_registration': <String>{},
  'semantics': <String>{},
  // DOCUMENTED ONE-WAY EDGE: render uses SpokenMath for semantics labels only.
  // Render also calls the one-time license registration from
  // createRenderObject; license_registration imports no src module, so the
  // edge stays acyclic.
  'render': <String>{'license_registration', 'semantics'},
  // DOCUMENTED ONE-WAY EDGE: the controller exposes spokenText; semantics
  // never imports the controller.
  'controller': <String>{'foundation', 'semantics'},
  'input': <String>{'controller', 'foundation'},
  // Templates build nodes through the controller's factory and add
  // insertTemplate as an extension, so the edge is one-way.
  'templates': <String>{'controller'},
  'overlays': <String>{'controller', 'foundation', 'render', 'theme'},
  // Widgets/ must not import keyboard/ at all; the keyboard host
  // is reached only through the foundation port seam.
  'widgets': <String>{
    'caching',
    'controller',
    'foundation',
    'input',
    'overlays',
    'render',
    'semantics',
    'theme',
  },
};

const _allowedDeps = <String>{
  'flutter',
  'material_ui',
  'katex_layout',
  'math_editor_core',
  'meta',
  'collection',
  // The hosted keyboard (and its `flutter_layered_keyboard`
  // engine) moved to `flutter_math_editor_keyboard`; this package must not
  // depend on either.
};

const _exampleAllowedDeps = <String>{
  'flutter',
  'material_ui',
  'flutter_math_editor',
  'flutter_math_editor_keyboard',
  'katex_layout',
  'math_editor_core',
  // The playground evaluates through the optional adapter package.
  'math_editor_expressions',
  'meta',
  'collection',
};

void main() {
  final root = findRoot('flutter_math_editor');
  final graph = srcGraph(
    Directory(
      '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}src',
    ),
    'flutter_math_editor',
  );

  group('real Flutter tree (non-vacuity)', () {
    test('lib/src modules exist so the guards cannot pass vacuously', () {
      for (final relative in <String>[
        'lib/src/render',
        'lib/src/controller',
        'lib/src/foundation',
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

    test('graph is non-empty with the expected edges', () {
      check(graph.isEmpty, because: 'parsed lib/src graph').isFalse;
      const expected = <String>{
        'render->semantics',
        'foundation->controller',
        'widgets->foundation',
        'widgets->controller',
        'widgets->input',
        'input->controller',
        'overlays->render',
      };
      final missing = <String>[];
      for (final edge in expected) {
        final parts = edge.split('->');
        if (!(graph[parts[0]] ?? const <String>{}).contains(parts[1])) {
          missing.add(edge);
        }
      }
      check(missing, because: 'expected module edges').isEmpty;
    });

    test('graph is acyclic and only uses allowed edges', () {
      // The coarse module graph pairs foundation <-> controller:
      // foundation port files reference the controller type, while controller
      // files reference only leaf foundation value types. At file level the
      // graph is acyclic; no controller file imports a foundation port file
      // (asserted by the marker test below), so exempt exactly that pair.
      check(
        cycleLabels(graph)
            .where((label) => label != 'controller -> foundation -> controller')
            .toList(),
        because: 'import cycles in lib/src',
      ).isEmpty;
      check(
        edgeViolations(graph, _allowedEdges),
        because: 'edges outside the allowed DAG',
      ).isEmpty;
    });

    test('documented one-way edges carry their marker comment', () {
      final render = File(
        '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}src'
        '${Platform.pathSeparator}render${Platform.pathSeparator}'
        'render_math_editable.dart',
      ).readAsStringSync();
      check(render.contains('DOCUMENTED ONE-WAY EDGE')).isTrue;
      final controller = File(
        '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}src'
        '${Platform.pathSeparator}controller${Platform.pathSeparator}'
        'math_editing_controller.dart',
      ).readAsStringSync();
      check(controller.contains('DOCUMENTED ONE-WAY EDGE')).isTrue;
      final port = File(
        '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}src'
        '${Platform.pathSeparator}foundation${Platform.pathSeparator}'
        'keyboard_field_port.dart',
      ).readAsStringSync();
      check(port.contains('DOCUMENTED ONE-WAY EDGE')).isTrue;
    });

    test('widgets does not import keyboard', () {
      final offenders = <String>[];
      for (final file in dartFiles(root, 'lib/src/widgets')) {
        for (final directive in parseDirectives(file.readAsStringSync())) {
          for (final uri in directive.uris) {
            if (uri.contains('/keyboard/')) {
              offenders.add('${file.path}: $uri');
            }
          }
        }
      }
      check(offenders, because: 'widgets importing keyboard/').isEmpty;
    });

    test('controller never imports a foundation keyboard port file', () {
      // Backs the foundation <-> controller cycle exemption above: the
      // module-level pair is one-way at file level.
      final offenders = <String>[];
      for (final file in dartFiles(root, 'lib/src/controller')) {
        for (final directive in parseDirectives(file.readAsStringSync())) {
          for (final uri in directive.uris) {
            if (uri.contains('keyboard_field_port') ||
                uri.contains('keyboard_host_port') ||
                uri.contains('foundation/math_key_input')) {
              offenders.add('${file.path}: $uri');
            }
          }
        }
      }
      check(
        offenders,
        because: 'controller importing a foundation port file',
      ).isEmpty;
    });

    test('render does not import widgets, keyboard or overlays', () {
      final offenders = <String>[];
      for (final file in dartFiles(root, 'lib/src/render')) {
        for (final directive in parseDirectives(file.readAsStringSync())) {
          for (final uri in directive.uris) {
            if (uri.contains('/widgets/') ||
                uri.contains('/keyboard/') ||
                uri.contains('/overlays/')) {
              offenders.add('${file.path}: $uri');
            }
          }
        }
      }
      check(offenders, because: 'render importing upper layers').isEmpty;
    });

    test('pubspec runtime dependencies match the allowlist', () {
      final deps = runtimeDependencies(
        File('${root.path}${Platform.pathSeparator}pubspec.yaml')
            .readAsStringSync(),
      );
      check(deps.difference(_allowedDeps).toList()..sort()).isEmpty;
      check(deps.contains('flutter_math_editor')).isFalse;
      // The keyboard package and its engine are not dependencies
      // of the core editor package (not even as dev dependencies: the
      // pubspec text is checked whole so a dev entry cannot sneak in).
      final pubspecText = File(
        '${root.path}${Platform.pathSeparator}pubspec.yaml',
      ).readAsStringSync();
      check(pubspecText.contains('flutter_layered_keyboard')).isFalse;
      check(pubspecText.contains('flutter_math_editor_keyboard')).isFalse;
    });

    test('example: no forbidden directives and an allowed dependency set', () {
      final files = <File>[
        ...dartFiles(root, 'example/lib'),
        ...dartFiles(root, 'example/test'),
        ...dartFiles(root, 'example/integration_test'),
      ];
      check(files, because: 'example Dart files').isNotEmpty;
      final offenders = <String>[];
      for (final file in files) {
        // Integration tests are host diagnostics: they deliberately read frame
        // timings and process/browser memory, so `dart:ui`, `dart:io` and
        // `dart:js_interop` are allowed there. The shipped example `lib/` and
        // `test/` trees stay under the library rule.
        final isIntegrationTest = file.path.contains(
          '${Platform.pathSeparator}integration_test${Platform.pathSeparator}',
        );
        for (final directive in parseDirectives(file.readAsStringSync())) {
          for (final uri in directive.uris) {
            if (uri.startsWith('package:flutter_math_editor/src/') ||
                (!isIntegrationTest &&
                    coreForbiddenDartLibraries.contains(uri))) {
              offenders.add('${file.path}: $uri');
            }
          }
        }
      }
      check(
        offenders,
        because: 'example importing internals/forbidden libs',
      ).isEmpty;
      final deps = runtimeDependencies(
        File(
          '${root.path}${Platform.pathSeparator}example${Platform.pathSeparator}pubspec.yaml',
        ).readAsStringSync(),
      );
      check(deps.difference(_exampleAllowedDeps).toList()..sort()).isEmpty;
    });

    test('no process-wide clipboard or id fallback in library code', () {
      final offenders = <String>[];
      for (final file in dartFiles(root, 'lib')) {
        final code = stripComments(file.readAsStringSync());
        if (RegExp(r'\b(systemMathClipboard|defaultIdGenerator)\b')
            .hasMatch(code)) {
          offenders.add(file.path);
        }
      }
      check(offenders, because: 'removed globals referenced from lib/').isEmpty;
    });

    test('no top-level or static mutable state in lib/', () {
      // The one exemption is `_katexFontLicenseRegistered` in
      // lib/src/license_registration.dart. The one-time flag is the only
      // process-wide mutable state allowed in lib/; it guards adding the
      // LicenseRegistry collector once and is cleared only by its
      // @visibleForTesting reset helper. Any other mutable declaration in
      // that file (or anywhere else) still fails this guard.
      final offenders = mutableStateInTree(root)
          .where(
            (offender) => !RegExp(
              r'license_registration\.dart:\d+: '
              r'bool _katexFontLicenseRegistered = false;$',
            ).hasMatch(offender),
          )
          .toList();
      check(
        offenders,
        because: 'global mutable fields in Flutter lib/',
      ).isEmpty;
    });

    test('the field is the only production view-state writer', () {
      // Caret, selection and error marks go through
      // RenderMathEditableBox.applyViewState, called only from MathFieldState.
      final offenders = <String>[];
      for (final file in dartFiles(root, 'lib')) {
        final code = stripComments(file.readAsStringSync());
        if (!RegExp(r'\.applyViewState\s*\(').hasMatch(code)) continue;
        if (!file.path.endsWith('math_field_state.dart')) {
          offenders.add(file.path);
        }
      }
      check(offenders, because: 'second view-state writer').isEmpty;
    });
  });

  group('guard bypasses fail on a mutated temp tree', () {
    test('self-import of the own barrel is reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import 'package:flutter_math_editor/flutter_math_editor.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = forbiddenDirectiveOffenders(
        temp,
        packageName: 'flutter_math_editor',
        flavor: 'flutter',
      );
      check(offenders, because: 'barrel self-import').isNotEmpty;
      check(offenders.single).contains('self-import');
    });

    test('conditional dart:js_interop import is reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/model/m.dart':
            "import 'x.dart' if (dart.library.js_interop) 'dart:js_interop';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      check(
        forbiddenDirectiveOffenders(
          temp,
          packageName: 'flutter_math_editor',
          flavor: 'flutter',
        ),
        because: 'conditional import',
      ).isNotEmpty;
    });

    test('forbidden dart: libraries are each reported', () {
      for (final library in flutterForbiddenDartLibraries) {
        final temp = tempTree(<String, String>{
          'lib/src/model/m.dart': "import '$library';\n",
        });
        addTearDown(() => temp.deleteSync(recursive: true));
        check(
          forbiddenDirectiveOffenders(
            temp,
            packageName: 'flutter_math_editor',
            flavor: 'flutter',
          ),
          because: 'forbidden $library',
        ).isNotEmpty;
      }
    });

    test('a part directive crossing a module boundary is reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/widgets/w.dart': "part '../editing/e.dart';\n",
        'lib/src/editing/e.dart': "part of 'w.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = forbiddenDirectiveOffenders(
        temp,
        packageName: 'flutter_math_editor',
        flavor: 'flutter',
      );
      check(offenders, because: 'cross-module part').isNotEmpty;
      check(offenders.single).contains('widgets -> editing');
    });

    test('multi-line imports with show / hide / as are parsed', () {
      final temp = tempTree(<String, String>{
        'lib/src/input/a.dart': '''
import
  '../widgets/b.dart'
  show B;
import '../controller/c.dart' hide C;
import '../foundation/f.dart' as f;
''',
        'lib/src/widgets/b.dart': 'library;\n',
        'lib/src/controller/c.dart': 'library;\n',
        'lib/src/foundation/f.dart': 'library;\n',
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final injected = srcGraph(srcOf(temp), 'flutter_math_editor');
      check(
        injected['input'] ?? const <String>{},
        because: 'input edges',
      ).contains('widgets');
      check(injected['input']!, because: 'hide edge').contains('controller');
      check(injected['input']!, because: 'as edge').contains('foundation');
    });

    test('a reversed render/semantics edge is rejected', () {
      final temp = tempTree(<String, String>{
        'lib/src/render/r.dart': "import '../semantics/s.dart';\n",
        'lib/src/semantics/s.dart': "import '../render/r.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final injected = srcGraph(srcOf(temp), 'flutter_math_editor');
      check(
        cycleLabels(injected),
        because: 'injected cycle',
      ).contains('render -> semantics -> render');
      check(
        edgeViolations(injected, _allowedEdges),
        because: 'semantics -> render is not allowed',
      ).contains('semantics -> render');
    });

    test(
      'out-of-allowlist dependencies are detected for package and example',
      () {
        final deps = runtimeDependencies('''
name: flutter_math_editor
dependencies:
  flutter:
    sdk: flutter
  evil_dep: ^1.0.0
dev_dependencies:
  test: ^1.0.0
''');
        check(deps).contains('evil_dep');
        check(deps.difference(_allowedDeps)).contains('evil_dep');
        final exampleDeps = runtimeDependencies('''
name: math_editor_example
dependencies:
  flutter:
    sdk: flutter
  evil_dep: ^1.0.0
''');
        check(exampleDeps.difference(_exampleAllowedDeps)).contains('evil_dep');
      },
    );
  });

  group('cross-package src imports are forbidden', () {
    test('the library imports only its own src/', () {
      check(
        crossPackageSrcImportOffenders(
          root,
          packageName: 'flutter_math_editor',
        ),
        because: 'cross-package src imports in flutter_math_editor/lib',
      ).isEmpty;
    });

    test('the example imports only its own src/', () {
      check(
        crossPackageSrcImportOffenders(
          root,
          packageName: 'math_editor_example',
          subPath: 'example${Platform.pathSeparator}lib',
        ),
        because: 'cross-package src imports in example/lib',
      ).isEmpty;
    });

    // This package has no guard suite of its own.
    test('math_editor_expressions imports only its own src/', () {
      final expressions = Directory.fromUri(
        root.uri.resolve('../math_editor_expressions/'),
      );
      check(dartFiles(expressions, 'lib').toList()).isNotEmpty;
      check(
        crossPackageSrcImportOffenders(
          expressions,
          packageName: 'math_editor_expressions',
        ),
        because: 'cross-package src imports in math_editor_expressions/lib',
      ).isEmpty;
    });

    test('an injected dependency src import is reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/widgets/w.dart': "import 'package:math_editor_core/src/editing/command_mode.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = crossPackageSrcImportOffenders(
        temp,
        packageName: 'flutter_math_editor',
      );
      check(offenders, because: 'injected flutter -> core/src').isNotEmpty;
      check(offenders.single).contains('package:math_editor_core/src/');
    });

    test('multi-line imports and the package own src are handled', () {
      final temp = tempTree(<String, String>{
        'lib/src/widgets/w.dart': '''
import
  'package:math_editor_core/src/selection/traversal.dart'
  show moveRight;
import 'package:flutter_math_editor/src/widgets/w.dart' as own;
''',
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = crossPackageSrcImportOffenders(
        temp,
        packageName: 'flutter_math_editor',
      );
      check(offenders.length, because: 'one cross-package offender').equals(1);
      check(offenders.single).contains('traversal.dart');
    });

    test('a relative import escaping the package root is reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/widgets/w.dart':
            "import '../../../../math_editor_core/lib/src/model/ast.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = crossPackageSrcImportOffenders(
        temp,
        packageName: 'flutter_math_editor',
      );
      check(offenders, because: 'relative escape').isNotEmpty;
      check(offenders.single).contains('escapes package root');
    });

    test('an example relative import escaping example/ is reported', () {
      final temp = tempTree(<String, String>{
        'example/lib/main.dart': "import '../../../lib/src/widgets/w.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = crossPackageSrcImportOffenders(
        temp,
        packageName: 'math_editor_example',
        subPath: 'example/lib',
      );
      check(
        offenders,
        because: 'the example package root is example/, not the repo root',
      ).isNotEmpty;
    });

    test('in-package relative imports and parts are not reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/widgets/w.dart': '''
import './w_part.dart';
import '../render/r.dart';
export '../overlays/o.dart';
part 'w_more.dart';
''',
        'lib/src/widgets/w_part.dart': 'library;\n',
        'lib/src/widgets/w_more.dart': "part of 'w.dart';\n",
        'lib/src/render/r.dart': 'library;\n',
        'lib/src/overlays/o.dart': 'library;\n',
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      check(
        crossPackageSrcImportOffenders(
          temp,
          packageName: 'flutter_math_editor',
        ),
        because: 'normal in-package relative directives',
      ).isEmpty;
    });
  });

  group('detector fires on injected globals', () {
    test('top-level and static mutable fields are reported', () {
      final offenders = mutableStateOffenders('lib/src/widgets/leak.dart', '''
library;
int leaked = 0;
final ValueNotifier<Object?> notifier = ValueNotifier<Object?>(null);
class Holder {
  static int staticLeak = 0;
}
''');
      check(offenders, because: 'injected globals').isNotEmpty;
      check(offenders.any((o) => o.contains('leaked'))).isTrue;
      check(offenders.any((o) => o.contains('notifier'))).isTrue;
      check(offenders.any((o) => o.contains('staticLeak'))).isTrue;
    });
  });

  test('an empty module tree is reported, not silently passed', () {
    final temp = tempTree(<String, String>{});
    addTearDown(() => temp.deleteSync(recursive: true));
    check(srcGraph(srcOf(temp), 'flutter_math_editor').isEmpty).isTrue;
    check(graph.isEmpty).isFalse;
  });

  group('flutter_layered_keyboard imports are keyboard-only', () {
    // The keyboard module moved to `flutter_math_editor_keyboard`,
    // so this package now has no allowed location for the engine at all; the
    // mutation tests below keep proving the detector fires.
    test('real tree is clean and the keyboard module is gone', () {
      check(
        Directory(
          '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}'
          'src${Platform.pathSeparator}keyboard',
        ).existsSync(),
        because: 'lib/src/keyboard must not exist',
      ).isFalse;
      check(
        layeredKeyboardOffenders(root),
        because: 'flutter_layered_keyboard imports in flutter_math_editor',
      ).isEmpty;
    });

    for (final location in <String>[
      'lib/src/widgets/w.dart',
      'lib/src/render/r.dart',
      'lib/src/controller/c.dart',
      'lib/flutter_math_editor.dart',
    ]) {
      test('an import in $location is reported', () {
        final temp = tempTree(<String, String>{
          location: "import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';\n",
        });
        addTearDown(() => temp.deleteSync(recursive: true));
        final offenders = layeredKeyboardOffenders(temp);
        check(offenders, because: location).isNotEmpty;
        check(offenders.single)
            .contains(location.replaceAll('/', Platform.pathSeparator));
      });
    }

    test('an import in a lib entrypoint is reported', () {
      final temp = tempTree(<String, String>{
        'lib/advanced.dart': "import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = layeredKeyboardOffenders(temp);
      check(offenders, because: 'advanced entrypoint import').isNotEmpty;
      check(offenders.single).contains('advanced.dart');
    });

    test(
      'multi-line show / hide / as imports in wrong places are reported',
      () {
        final temp = tempTree(<String, String>{
          'lib/src/widgets/w.dart': '''
import
  'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
  show LayeredKeyboard;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    hide KeyDefinition;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart' as vk;
''',
        });
        addTearDown(() => temp.deleteSync(recursive: true));
        check(
          layeredKeyboardOffenders(temp).length,
          because: 'three misplaced directives',
        ).equals(3);
      },
    );

    test('a conditional import hiding the bad URI second is reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/widgets/w.dart':
            "import 'other.dart' if (dart.library.js_interop) "
            "'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      check(
        layeredKeyboardOffenders(temp),
        because: 'conditional import',
      ).isNotEmpty;
    });

    test('an export from the public barrel is reported', () {
      final temp = tempTree(<String, String>{
        'lib/flutter_math_editor.dart': "export 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      final offenders = layeredKeyboardOffenders(temp);
      check(offenders, because: 'barrel export').isNotEmpty;
      check(offenders.single).contains('flutter_math_editor.dart');
    });

    test('an export from a src file is also reported', () {
      final temp = tempTree(<String, String>{
        'lib/src/widgets/w.dart': "export 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';\n",
      });
      addTearDown(() => temp.deleteSync(recursive: true));
      check(
        layeredKeyboardOffenders(temp),
        because: 're-export of the generic engine',
      ).isNotEmpty;
    });

    test(
      'a flutter_layered_keyboard import is still reported from another cwd',
      () {
        final original = Directory.current;
        final other = Directory.systemTemp.createTempSync('fme_other_cwd_');
        final temp = tempTree(<String, String>{
          'lib/src/widgets/w.dart': "import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart';\n",
        });
        addTearDown(() {
          Directory.current = original;
          temp.deleteSync(recursive: true);
          other.deleteSync(recursive: true);
        });
        Directory.current = other;
        check(findRoot('flutter_math_editor').path).equals(root.path);
        check(
          layeredKeyboardOffenders(temp),
          because: 'bad import scanned from another cwd',
        ).isNotEmpty;
      },
    );
  });
}
