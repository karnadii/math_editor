import 'dart:io';

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart'
    show BuildContext, Color, SizedBox, Widget;
import 'package:flutter_math_editor/editor_internals.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

import '../architecture/guard_support.dart'
    show findRoot, tempTree, unexpectedLibEntrypoints;

// API-surface guard for `flutter_math_editor`.
//
// It checks explicit `show` lists, the known entrypoints, and a compile-time
// contract for the public constructors.

/// Every library that a package may import from outside.
const _entrypoints = <String>[
  'editor_internals.dart',
  'flutter_math_editor.dart',
  'material.dart',
];

/// Parses the barrel and returns every name listed in an explicit `show`.
List<String> _exportedNames(String barrel) {
  final code = barrel
      .split('\n')
      .map((line) {
        final cut = line.indexOf('//');
        return cut < 0 ? line : line.substring(0, cut);
      })
      .join('\n');
  final showPattern = RegExp(
    r"export\s+'[^']+'\s*show\s+([^;]+);",
    dotAll: true,
  );
  final names = <String>[];
  for (final match in showPattern.allMatches(code)) {
    for (final name in match.group(1)!.split(',')) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty) names.add(trimmed);
    }
  }
  return names..sort();
}

void main() {
  final root = findRoot('flutter_math_editor');
  String source(String name) =>
      File('${root.path}/lib/$name').readAsStringSync();

  for (final entrypoint in _entrypoints) {
    test('$entrypoint uses only explicit show exports', () {
      final withoutComments = source(entrypoint)
          .split('\n')
          .map((line) {
            final cut = line.indexOf('//');
            return cut < 0 ? line : line.substring(0, cut);
          })
          .join('\n');
      final exports = RegExp(r"export\s+'[^']+'").allMatches(withoutComments);
      check(exports).isNotEmpty;
      check(<String>[
        for (final match in exports)
          if (!RegExp(r'^\s*show\s')
              .hasMatch(withoutComments.substring(match.end)))
            match.group(0)!,
      ], because: 'exports without a show list').isEmpty;
    });
  }

  test('no name is both supported API and internal plumbing', () {
    final internals = _exportedNames(source('editor_internals.dart')).toSet();
    for (final entrypoint in _entrypoints) {
      if (entrypoint == 'editor_internals.dart') continue;
      check(
        _exportedNames(source(entrypoint)).toSet().intersection(internals),
        because: entrypoint,
      ).isEmpty;
    }
  });

  test('lib/ exposes only the known entrypoints', () {
    // A new lib/*.dart entrypoint is public API with no snapshot above.
    check(
      unexpectedLibEntrypoints(root, _entrypoints.toSet()),
      because: 'add every lib/*.dart entrypoint to the API snapshot',
    ).isEmpty;
  });

  test('an extra lib/ entrypoint is reported', () {
    final temp = tempTree(<String, String>{
      'lib/flutter_math_editor.dart': '',
      'lib/zz_extra.dart': "export 'src/render/render_math_editable.dart';\n",
    });
    addTearDown(() => temp.deleteSync(recursive: true));
    check(
      unexpectedLibEntrypoints(temp, _entrypoints.toSet()),
      because: 'mutation test: the entrypoint guard must fire',
    ).deepEquals(<String>['zz_extra.dart']);
  });

  test('every public signature compiles as written', () {
    _signatureContract();
  });
}

/// A `MathFieldDecorationBuilder` with the spelled-out parameter types.
Widget _decorationBuilderContract(
  BuildContext context,
  MathFieldDecorationDetails details,
) => details.child;

/// A `MathContextMenuBuilder` with the spelled-out parameter types.
Widget _menuBuilderContract(
  BuildContext context,
  MathContextMenuDetails details,
) => const SizedBox.shrink();

/// Compile-time snapshot of every exported public constructor and function.
void _signatureContract() {
  final MathEditingController controller = MathEditingController(
    initialLatex: r'x',
    ids: SequentialIdGenerator(),
    idNamespace: 'contract',
    commandCatalogue: CommandCatalogue(),
    clipboard: InMemoryMathClipboard(),
  );
  final MathClipboard clipboard = InMemoryMathClipboard(initialText: 'y');
  final MathClipboard systemClipboard = SystemMathClipboard();
  final MathNodeFactory nodes = MathNodeFactory(SequentialIdGenerator());
  final CommandModeController commandMode = CommandModeController(
    controller,
    enabled: true,
    ids: controller.ids,
    catalogue: CommandCatalogue(),
  );
  final CachedKatexLowering cache = CachedKatexLowering();
  final loweredNodes = cache.lower(controller.document);

  final SpokenMath spoken = const SpokenMath(strings: SpokenMathStrings());
  final SpokenMathConfig spokenConfig = const SpokenMathConfig(
    strings: SpokenMathStrings(),
    verbosity: SpokenMathVerbosity.brief,
    pronunciations: <String, String>{r'\pi': 'pee'},
  );
  final MathRenderStyle renderStyle = const MathRenderStyle(fontSize: 24);
  final String Function(MathDocument) verbalize = spoken.verbalize;
  final String? Function(MathDocument, MathPosition) announce =
      spoken.caretAnnouncement;

  final MathTemplateCatalog templateCatalog = MathTemplateCatalog.standard;
  final MathTemplate template = templateCatalog.templates.first;
  final List<MathTemplate> templateMatches = templateCatalog.search('frac');
  final List<MathTemplate> allowedTemplates = templateCatalog.availableUnder(
    MathConstructPolicy.calculator,
  );
  // The keyboard types (`MathKeyboard`, `MathKeyConfig`, ...) moved to
  // `flutter_math_editor_keyboard`; `MathKeyboardInput` stays
  // on this barrel because `MathField` sinks implement it.
  final MathKeyboardType type = MathKeyboardType.platformDefault.resolve();
  final Type keyboardInputType = MathKeyboardInput;

  final MathField field = MathField(
    controller: controller,
    clipboard: clipboard,
    keyboardType: type,
    autofocus: true,
    spokenMath: spokenConfig,
  );
  final MathFieldDecorationBuilder decorationBuilder =
      _decorationBuilderContract;
  final EditableMath editable = EditableMath(
    controller: controller,
    clipboard: clipboard,
    decorationBuilder: decorationBuilder,
    keyboardType: type,
    autofocus: true,
    spokenMath: spokenConfig,
  );
  final MathContextMenuBuilder menuBuilder = _menuBuilderContract;
  final MathFormField formField = MathFormField(
    controller: controller,
    clipboard: clipboard,
    autofocus: true,
    readOnly: true,
    enableCommandMode: false,
    commandCatalogue: CommandCatalogue(),
    constructPolicy: MathConstructPolicy.all,
    spokenMath: spokenConfig,
    onSubmitted: (latex) {},
    onEditingComplete: () {},
  );
  final MathView view = MathView(r'x');
  final MathView documentView = MathView.document(controller.document);
  controller.setErrorNodeIds(const <String>{}, clearOnEdit: true);
  final MathFieldStyle style = const MathFieldStyle(fontSize: 24);
  final MathFieldStyle merged = style.merge(null);
  final MathFieldThemeData fieldTheme = const MathFieldThemeData(fontSize: 24);
  final MathFieldThemeData fieldThemeCopy = fieldTheme.copyWith(
    color: const Color(0xFF000000),
  );
  final Type formState = MathFormFieldState;
  final Type overlay = MathSelectionOverlay;

  final MathKeyboardType Function(MathEditingController, MathKeyboardType)
  effective = effectiveKeyboardType;
  final MathKeyboardType Function(BuildContext, MathKeyboardType)
  resolveForField = resolveKeyboardTypeForField;
  final EditorState? Function(EditorState) step = stepOutOfText;
  final void Function() register = registerKatexFontLicense;

  check(loweredNodes).isNotNull;
  check(verbalize(controller.document)).isA<String>();
  check(announce(controller.document, controller.selection.extent)).isNull;
  check(templateMatches).isNotEmpty;
  check(allowedTemplates).isNotEmpty;
  check(keyboardInputType).isNotNull;
  check(field).isA<MathField>();
  check(editable).isA<EditableMath>();
  check(decorationBuilder).isNotNull;
  check(menuBuilder).isNotNull;
  check(formField).isA<MathFormField>();
  check(view).isA<MathView>();
  check(documentView).isA<MathView>();
  check(merged).isA<MathFieldStyle>();
  check(fieldThemeCopy.fontSize).equals(24);
  check(fieldThemeCopy.color).equals(const Color(0xFF000000));
  check(fieldTheme.lerp(fieldThemeCopy, 0)).equals(fieldTheme);
  check(formState).isNotNull;
  check(overlay).isNotNull;
  check(effective(controller, type)).isA<MathKeyboardType>();
  check(resolveForField).isNotNull;
  check(step(controller.value)).isNull;
  check(register).isNotNull;
  check(nodes).isA<MathNodeFactory>();
  check(commandMode).isA<CommandModeController>();
  check(clipboard).isA<MathClipboard>();
  check(systemClipboard).isA<MathClipboard>();
  check(renderStyle).isA<MathRenderStyle>();
  check(spokenConfig.copyWith()).equals(spokenConfig);
  check(spokenConfig.verbosity).equals(SpokenMathVerbosity.brief);
  // Runs last: the insertion moves the caret into the new structure.
  controller.insertTemplate(template);
}
