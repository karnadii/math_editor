/// Shared source-parsing helpers for the architecture guards.
///
/// All detectors take an explicit root [Directory] so the same function can be
/// run against the real package tree and against a synthetic temp tree. That
/// is what makes the mutation tests meaningful: they prove the detector fires
/// on an injected offender instead of merely passing the real tree.
library;

import 'dart:io';

/// A parsed `import` / `export` / `part` directive.
///
/// [uris] contains **every** quoted URI in the directive. Capturing all of
/// them (rather than just the first) is what makes conditional imports such as
/// `import 'x.dart' if (dart.library.js_interop) 'dart:js_interop';` visible to
/// the guards: the second URI used to slip past a "first quoted token" parser.
class Directive {
  const Directive(this.keyword, this.uris, this.text);

  final String keyword;
  final List<String> uris;
  final String text;

  bool get isPart => keyword == 'part';
}

/// Removes `//` and `/* … */` comments while preserving line structure.
String stripComments(String source) {
  final out = StringBuffer();
  var inLine = false;
  var inBlock = false;
  var inSingle = false;
  var inDouble = false;
  for (var i = 0; i < source.length; i++) {
    final c = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (inLine) {
      if (c == '\n') {
        inLine = false;
        out.write(c);
      }
      continue;
    }
    if (inBlock) {
      if (c == '*' && next == '/') {
        inBlock = false;
        i++;
      } else if (c == '\n') {
        out.write(c);
      }
      continue;
    }
    if (inSingle) {
      out.write(c);
      if (c == "'") inSingle = false;
      continue;
    }
    if (inDouble) {
      out.write(c);
      if (c == '"') inDouble = false;
      continue;
    }
    if (c == '/' && next == '/') {
      inLine = true;
      i++;
    } else if (c == '/' && next == '*') {
      inBlock = true;
      i++;
    } else if (c == "'") {
      inSingle = true;
      out.write(c);
    } else if (c == '"') {
      inDouble = true;
      out.write(c);
    } else {
      out.write(c);
    }
  }
  return out.toString();
}

/// Parses all import/export/part directives, including multi-line ones,
/// conditional imports and `show`/`hide`/`as` clauses.
List<Directive> parseDirectives(String source) {
  final clean = stripComments(source);
  final pattern = RegExp(r'\b(import|export|part)\s+([^;]+);', dotAll: true);
  final quoted = RegExp(r'''["']([^"']+)["']''');
  final out = <Directive>[];
  for (final match in pattern.allMatches(clean)) {
    final body = match.group(2)!.trim();
    // `part of x;` carries no URI and is not an edge.
    if (match.group(1) == 'part' && body.startsWith('of ')) continue;
    final uris = <String>[];
    for (final uri in quoted.allMatches(body)) {
      uris.add(uri.group(1)!);
    }
    out.add(Directive(match.group(1)!, uris, match.group(0)!.trim()));
  }
  return out;
}

/// Finds a package/workspace root by walking up from the test script and the
/// current directory, so guards are independent of the launch cwd.
Directory findRoot(String packageName) {
  for (final start in <Directory>[
    File.fromUri(Platform.script).parent,
    Directory.current,
  ]) {
    var dir = start;
    for (var i = 0; i < 14; i++) {
      final pubspec = File('${dir.path}${Platform.pathSeparator}pubspec.yaml');
      if (pubspec.existsSync() &&
          pubspec.readAsStringSync().contains('name: $packageName')) {
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  // When `dart test <path>` is launched from the workspace root, neither the
  // cwd nor Platform.script is the package directory. Walk down from the
  // workspace root in that case.
  for (final start in <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ]) {
    var dir = start;
    for (var i = 0; i < 14; i++) {
      final pubspec = File('${dir.path}${Platform.pathSeparator}pubspec.yaml');
      if (pubspec.existsSync() &&
          pubspec.readAsStringSync().contains('name: math_editor_workspace')) {
        for (final child in Directory(
          '${dir.path}${Platform.pathSeparator}packages',
        ).listSync()) {
          if (child is! Directory) continue;
          final candidate = File(
            '${child.path}${Platform.pathSeparator}pubspec.yaml',
          );
          if (candidate.existsSync() &&
              candidate.readAsStringSync().contains('name: $packageName')) {
            return child;
          }
          // The example package is nested one level deeper.
          final nested = Directory(
            '${child.path}${Platform.pathSeparator}example',
          );
          final nestedPubspec = File(
            '${nested.path}${Platform.pathSeparator}pubspec.yaml',
          );
          if (nested.existsSync() &&
              nestedPubspec.existsSync() &&
              nestedPubspec.readAsStringSync().contains('name: $packageName')) {
            return nested;
          }
        }
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  throw StateError('Could not locate the root of $packageName');
}

/// Lists Dart files below [relative] inside [root], sorted by path.
List<File> dartFiles(Directory root, String relative) {
  final dir = Directory(
    '${root.path}${Platform.pathSeparator}'
    '${relative.replaceAll('/', Platform.pathSeparator)}',
  );
  if (!dir.existsSync()) return const <File>[];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

/// Names of the Dart files directly under `lib/`, sorted.
///
/// Only `lib/` is scanned: tests may import `src/` directly, but every file
/// directly under `lib/` is a package entrypoint with its own API surface, so
/// a new one must be added to the curated snapshots.
List<String> libEntrypoints(Directory root) {
  final lib = Directory('${root.path}${Platform.pathSeparator}lib');
  if (!lib.existsSync()) return const <String>[];
  return lib
      .listSync()
      .whereType<File>()
      .map((file) => file.uri.pathSegments.last)
      .where((name) => name.endsWith('.dart'))
      .toList()
    ..sort();
}

/// Entrypoints in `lib/` that are missing from [known], sorted.
List<String> unexpectedLibEntrypoints(Directory root, Set<String> known) =>
    libEntrypoints(root).where((name) => !known.contains(name)).toList();

/// Module name (first path segment under `lib/src`) of a Dart file path.
String? moduleOf(String filePath) {
  final marker =
      '${Platform.pathSeparator}lib${Platform.pathSeparator}src'
      '${Platform.pathSeparator}';
  final index = filePath.lastIndexOf(marker);
  if (index < 0) return null;
  final rest = filePath.substring(index + marker.length);
  final parts = rest.split(Platform.pathSeparator);
  if (parts.isEmpty) return null;
  return parts.length == 1
      ? parts.single.replaceFirst(RegExp(r'\.dart$'), '')
      : parts.first;
}

/// Resolves a relative URI against the importing file's directory.
String resolveRelative(String filePath, String uri) {
  return Uri.directory(File(filePath).parent.path).resolve(uri).toFilePath();
}

/// The set of Dart core libraries that a pure/native package must not import.
const coreForbiddenDartLibraries = <String>{
  'dart:ffi',
  'dart:isolate',
  'dart:mirrors',
  'dart:html',
  'dart:ui',
  'dart:io',
  'dart:js_interop',
};

/// Flutter may use `dart:ui` (it is a Flutter foundation library) but not the
/// other interop/isolate/mirror libraries in a native editor.
const flutterForbiddenDartLibraries = <String>{
  'dart:ffi',
  'dart:isolate',
  'dart:mirrors',
  'dart:html',
  'dart:js_interop',
};

/// Finds forbidden directives in a Dart tree.
///
/// [flavor] selects the rule set: `core`, `flutter` or `example`.
List<String> forbiddenDirectiveOffenders(
  Directory root, {
  required String packageName,
  required String flavor,
  String subPath = 'lib',
}) {
  final forbiddenDart = flavor == 'flutter'
      ? flutterForbiddenDartLibraries
      : coreForbiddenDartLibraries;
  final offenders = <String>[];
  for (final file in dartFiles(root, subPath)) {
    for (final directive in parseDirectives(file.readAsStringSync())) {
      for (final uri in directive.uris) {
        if (uri.startsWith('dart:') && forbiddenDart.contains(uri)) {
          offenders.add('${file.path}: $uri');
        }
        if (flavor == 'core') {
          if (uri.startsWith('package:flutter')) {
            offenders.add('${file.path}: $uri');
          }
          if (uri.startsWith('package:katex_layout') &&
              !file.path.contains(
                '${Platform.pathSeparator}katex_bridge${Platform.pathSeparator}',
              )) {
            offenders.add('${file.path}: $uri');
          }
        }
        // A package importing its own barrel creates a false self-edge in the
        // module graph and must be rejected.
        if (uri == 'package:$packageName/$packageName.dart') {
          offenders.add('${file.path}: $uri (self-import)');
        }
        if (directive.isPart &&
            (uri.startsWith('../') || uri.startsWith('./'))) {
          final targetModule = moduleOf(resolveRelative(file.path, uri));
          final sourceModule = moduleOf(file.path);
          if (targetModule != null &&
              sourceModule != null &&
              targetModule != sourceModule) {
            offenders.add(
              '${file.path}: part crosses module $sourceModule -> $targetModule',
            );
          }
        }
      }
    }
  }
  return offenders..sort();
}

/// Finds imports of another package's `src/` library in a Dart tree.
///
/// A package may use its own `src/`; reaching into a dependency's `src/` is
/// the boundary leak this guard forbids. Relative URIs are resolved as well:
/// one that escapes the package root (for example
/// `../../../../math_editor_core/lib/src/model/ast.dart`) reaches another
/// package's source in disguise. Only [subPath] (normally `lib/`) is scanned;
/// tests are allowed to import `src/` directly. [allowed] records existing
/// debt so a known offender does not mask a new one. Returns sorted
/// `path: uri` lines.
List<String> crossPackageSrcImportOffenders(
  Directory root, {
  required String packageName,
  String subPath = 'lib',
  Set<String> allowed = const <String>{},
}) {
  // The package root is the parent of the scanned `lib/` directory.
  final packageRoot = Directory(
    '${root.path}${Platform.pathSeparator}'
    '${subPath.replaceAll('/', Platform.pathSeparator)}',
  ).parent.absolute.path;
  final offenders = <String>[];
  for (final file in dartFiles(root, subPath)) {
    for (final directive in parseDirectives(file.readAsStringSync())) {
      for (final uri in directive.uris) {
        if (allowed.contains(uri)) continue;
        if (uri.startsWith('package:')) {
          final slash = uri.indexOf('/');
          if (slash < 0) continue;
          final owner = uri.substring('package:'.length, slash);
          if (owner == packageName) continue;
          if (!uri.substring(slash).startsWith('/src/')) continue;
          offenders.add('${file.path}: $uri');
          continue;
        }
        if (!_isRelativeUri(uri)) continue;
        final resolved = File(resolveRelative(file.path, uri)).absolute.path;
        if (!_isWithin(packageRoot, resolved)) {
          offenders.add('${file.path}: $uri (escapes package root)');
        }
      }
    }
  }
  return offenders..sort();
}

/// Whether [uri] is a relative file reference (`./`, `../` or a bare name).
bool _isRelativeUri(String uri) {
  final parsed = Uri.tryParse(uri);
  return parsed != null && !parsed.hasScheme && parsed.path.isNotEmpty;
}

/// Whether [path] is [root] or lies below it.
bool _isWithin(String root, String path) {
  if (path == root) return true;
  final prefix = root.endsWith(Platform.pathSeparator)
      ? root
      : '$root${Platform.pathSeparator}';
  return path.startsWith(prefix);
}

/// Parses only the immediate child keys of a pubspec's top-level
/// `dependencies:` block. Nested keys such as `sdk: flutter` are ignored.
Set<String> runtimeDependencies(String pubspec) {
  final section = pubspec.split(RegExp(r'^dependencies:', multiLine: true));
  if (section.length < 2) return <String>{};
  final deps = <String>{};
  for (final line in section[1].split('\n')) {
    if (line.isEmpty) continue;
    final trimmed = line.trimLeft();
    if (line.startsWith(' ') == false) {
      if (trimmed.isNotEmpty) break;
      continue;
    }
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    if (line.length - trimmed.length != 2) continue;
    final match = RegExp(r'^(?:[a-z_][a-z0-9_]*):').firstMatch(trimmed);
    if (match != null) deps.add(trimmed.split(':').first);
  }
  return deps;
}

/// Builds the directed module graph of a `lib/src` tree.
Map<String, Set<String>> srcGraph(Directory srcDir, String packageName) {
  final modules = <String>{};
  if (srcDir.existsSync()) {
    for (final entity in srcDir.listSync()) {
      if (entity is Directory) {
        modules.add(entity.path.split(Platform.pathSeparator).last);
      }
    }
  }
  final graph = <String, Set<String>>{};
  if (!srcDir.existsSync()) return graph;
  for (final file
      in srcDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))) {
    final source = moduleOf(file.path);
    if (source == null) continue;
    final packagePrefix = 'package:$packageName/src/';
    for (final directive in parseDirectives(file.readAsStringSync())) {
      for (final uri in directive.uris) {
        final String? target;
        if (uri.startsWith(packagePrefix)) {
          final srcRoot = file.path.substring(
            0,
            file.path.lastIndexOf(
                  '${Platform.pathSeparator}src${Platform.pathSeparator}',
                ) +
                5,
          );
          target = moduleOf(
            Uri.directory(srcRoot)
                .resolve(uri.substring(packagePrefix.length))
                .toFilePath(),
          );
        } else if (uri.startsWith('../') || uri.startsWith('./')) {
          target = moduleOf(resolveRelative(file.path, uri));
        } else {
          target = null;
        }
        if (target != null && target != source && modules.contains(target)) {
          graph.putIfAbsent(source, () => <String>{}).add(target);
        }
      }
    }
  }
  return graph;
}

/// Canonical labels for all simple cycles in a directed graph.
List<String> cycleLabels(Map<String, Set<String>> graph) {
  final found = <List<String>>{};
  void visit(String node, List<String> path, Set<String> onPath) {
    for (final next in graph[node] ?? const <String>{}) {
      if (onPath.contains(next)) {
        final cycle = path.sublist(path.indexOf(next));
        final rotations = <List<String>>[
          for (var i = 0; i < cycle.length; i++)
            <String>[...cycle.sublist(i), ...cycle.take(i)],
        ];
        rotations.sort((a, b) => a.join('>').compareTo(b.join('>')));
        found.add(rotations.first);
      } else {
        visit(next, <String>[...path, next], <String>{...onPath, next});
      }
    }
  }

  for (final node in graph.keys) {
    visit(node, <String>[node], <String>{node});
  }
  return found
      .map((cycle) => [...cycle, cycle.first].join(' -> '))
      .toSet()
      .toList()
    ..sort();
}

/// Edges outside the allowed DAG.
List<String> edgeViolations(
  Map<String, Set<String>> graph,
  Map<String, Set<String>> allowed,
) {
  final violations = <String>[];
  for (final entry in graph.entries) {
    for (final target in entry.value) {
      if (!(allowed[entry.key] ?? const <String>{}).contains(target)) {
        violations.add('${entry.key} -> $target');
      }
    }
  }
  return violations..sort();
}

/// Types whose `final` instances still expose in-place mutation. A top-level
/// or `static` field of one of these types is global mutable state.
const mutableTypes = <String>{
  'List',
  'Map',
  'Set',
  'Queue',
  'IdGenerator',
  'ValueNotifier',
  'ChangeNotifier',
  'StreamController',
  'ByteData',
  'Stopwatch',
};

/// True when [text] contains an assignment `=` (not `==`, `>=`, `+=`, …).
bool _hasPlainEquals(String text) {
  for (var i = 0; i < text.length; i++) {
    if (text[i] != '=') continue;
    final previous = i > 0 ? text[i - 1] : '';
    final next = i + 1 < text.length ? text[i + 1] : '';
    if ('=!><+-*/%&|^'.contains(previous) || next == '=') continue;
    return true;
  }
  return false;
}

bool _isMutableType(String declaration) {
  for (final type in mutableTypes) {
    if (RegExp('\\b$type\\b(<|\\s|\\.|;|\$)').hasMatch(declaration)) {
      return true;
    }
  }
  return false;
}

/// Decides whether a single normalized declaration is mutable global state.
bool _isMutableDeclaration(String declaration) {
  var text = declaration.trim();
  if (text.isEmpty) return false;
  // Strip annotations.
  while (text.startsWith('@')) {
    final end = text.indexOf(' ');
    if (end < 0) return false;
    text = text.substring(end + 1).trimLeft();
  }
  // Functions, getters, setters, operators and declarations without an
  // initializer are not mutable fields.
  if (text.startsWith('get ') ||
      text.startsWith('set ') ||
      text.startsWith('operator ') ||
      text.startsWith('Future<') && text.contains(' async')) {
    return false;
  }
  if (!_hasPlainEquals(text) || !text.endsWith(';')) return false;
  final head = text.substring(0, text.indexOf('=')).trim();
  if (head.contains('(')) return false;
  if (head.startsWith('var ')) return true;
  // `const` collections are deeply immutable, so they are never a problem.
  if (head.startsWith('const ')) return false;
  final isFinal = head.startsWith('final ');
  if (isFinal) return _isMutableType(head);
  // A typed, non-final variable with an initializer.
  return RegExp(r'^\w[\w<>?,.\s]*\s+\w+\s*$').hasMatch(head);
}

/// Detects top-level and `static` mutable fields in a Dart source string.
///
/// Top-level fields start at column zero in this codebase; locals are always
/// indented. `static` only ever appears on class members, so no brace tracking
/// is needed for the static case either. Returns `file:line: declaration`.
List<String> mutableStateOffenders(String path, String source) {
  final offenders = <String>[];
  final lines = stripComments(source).split('\n');
  const statementKeywords = <String>{
    'return',
    'throw',
    'yield',
    'assert',
    'if',
    'for',
    'while',
    'switch',
    'break',
    'continue',
    'await',
    'super',
    'this',
    'new',
    'else',
    'do',
    'try',
    'on',
    'catch',
    'part',
    'library',
    'import',
    'export',
    'typedef',
  };
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trim();
    final firstWord = trimmed.split(RegExp(r'\s')).first;
    if (statementKeywords.contains(firstWord)) continue;
    final isStatic = trimmed.startsWith('static ');
    final isTopLevel = line.isNotEmpty && line[0] != ' ' && line[0] != '\t';
    final candidate = isStatic ? trimmed.substring('static '.length) : trimmed;
    if (!_isMutableDeclaration(candidate)) continue;
    if (isStatic || isTopLevel) {
      offenders.add('$path:${i + 1}: $trimmed');
    }
  }
  return offenders;
}

/// Runs [mutableStateOffenders] over every Dart file under `lib`.
List<String> mutableStateInTree(Directory root, {String subPath = 'lib'}) {
  final offenders = <String>[];
  for (final file in dartFiles(root, subPath)) {
    offenders.addAll(mutableStateOffenders(file.path, file.readAsStringSync()));
  }
  return offenders..sort();
}

/// Creates a throwaway tree from a map of `path -> contents`.
Directory tempTree(Map<String, String> files, {String prefix = 'arch_guard_'}) {
  final root = Directory.systemTemp.createTempSync(prefix);
  for (final entry in files.entries) {
    File(
        '${root.path}${Platform.pathSeparator}'
        '${entry.key.replaceAll('/', Platform.pathSeparator)}',
      )
      ..createSync(recursive: true)
      ..writeAsStringSync(entry.value);
  }
  return root;
}

/// A `lib/src` directory of a throwaway tree.
Directory srcOf(Directory root) => Directory(
  '${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}src',
);

/// True when [filePath] lies under a package's `lib/src/keyboard/` directory.
///
/// Confines `package:flutter_layered_keyboard` imports to that directory.
bool isKeyboardSource(String filePath) {
  final marker =
      '${Platform.pathSeparator}lib${Platform.pathSeparator}src'
      '${Platform.pathSeparator}keyboard${Platform.pathSeparator}';
  return filePath.contains(marker);
}

/// Finds misplaced `package:flutter_layered_keyboard` directives under [root].
///
/// Only an `import` in `lib/src/keyboard/**` is allowed; `export` is always
/// reported, including from the public barrel. Every quoted URI
/// of each directive is inspected, so `show`/`hide`/`as` clauses and the
/// second URI of a conditional import cannot hide an offender.
List<String> layeredKeyboardOffenders(
  Directory root, {
  String subPath = 'lib',
}) {
  final offenders = <String>[];
  for (final file in dartFiles(root, subPath)) {
    for (final directive in parseDirectives(file.readAsStringSync())) {
      for (final uri in directive.uris) {
        if (!uri.startsWith('package:flutter_layered_keyboard/')) continue;
        final allowed =
            directive.keyword == 'import' && isKeyboardSource(file.path);
        if (!allowed) {
          offenders.add('${file.path}: ${directive.keyword} $uri');
        }
      }
    }
  }
  return offenders..sort();
}
