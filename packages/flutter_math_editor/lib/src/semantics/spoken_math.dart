/// Deterministic English verbalization of a math document.
///
/// All user-facing strings live in this library, never in `math_editor_core`,
/// because the core has no localization. An embedding app can supply
/// its own wording by injecting a [SpokenMathStrings] into [SpokenMath].
library;

import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, FutureMathNode;
import 'package:math_editor_core/math_editor_core.dart'
    show
        BigOpNode,
        ChemistryNode,
        CommandBufferNode,
        DelimiterNode,
        EditorState,
        FractionNode,
        FunctionNode,
        MathDecimalSeparator,
        MathDocument,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        MatrixNode,
        RadicalNode,
        RawLatexNode,
        ScriptNode,
        SlotSegment,
        SymbolKind,
        SymbolNode,
        TextNode;

/// Collapses runs of whitespace and trims the edges.
///
/// Every composed phrase passes through this so a missing slot never leaves a
/// doubled space in the spoken value.
String _tidy(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Escapes XML text content for SSML export.
String _escapeXml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// Horizontal-spacing commands decode to raw LaTeX nodes in math mode.
///
/// They change geometry, not content, so they must not be spoken.
/// `~` is a macro for `\nobreakspace`; the aliases cover the other common
/// spacing commands KaTeX accepts.
const _silentSpacing = <String>{
  r'\,',
  r'\;',
  r'\:',
  r'\!',
  r'\quad',
  r'\qquad',
  r'\ ',
  '~',
  r'\nobreakspace',
  r'\thinspace',
  r'\medspace',
  r'\thickspace',
  r'\enspace',
  r'\negthinspace',
  r'\negmedspace',
  r'\negthickspace',
  '\u00a0',
};

/// Whether [node] is purely a horizontal-spacing command.
bool _isSilentSpacing(MathNode node) =>
    node is RawLatexNode && _silentSpacing.contains(node.latex);

/// Flat (non-[DelimiterNode]) opening fences recognised in [_slot].
const _kFlatOpeners = <String>{
  '(',
  '[',
  '{',
  '|',
  r'\{',
  r'\lfloor',
  r'\lceil',
  r'\langle',
  r'\lvert',
  r'\lVert',
  r'\|',
};

/// Flat closing fences recognised in [_slot].
const _kFlatClosers = <String>{
  ')',
  ']',
  '}',
  '|',
  r'\}',
  r'\rfloor',
  r'\rceil',
  r'\rangle',
  r'\rvert',
  r'\rVert',
  r'\|',
};

/// The default wording of a matrix, with every row labelled.
String _defaultMatrixRows(String environment, List<List<String>> rows) {
  final buffer = StringBuffer(environment);
  for (var i = 0; i < rows.length; i++) {
    buffer.write(i == 0 ? ', ' : ' ');
    buffer.write('row ${i + 1}: ${rows[i].join(', ')};');
  }
  buffer.write(' end matrix');
  return _tidy(buffer.toString());
}

/// How much structural wording [SpokenMath] includes.
///
/// - [brief] drops closing markers (`end power`, `end root`, …) and the
///   fraction frame, for fast scanning. Caret-context announcements are
///   not verbosity-styled; document verbalization is.
/// - [normal] is the historic default wording, unchanged.
/// - [verbose] names every boundary even for simple forms (a simple
///   fraction still says `fraction, …, end fraction`).
///
/// The variants are the `brief…` and `verbose…` methods of
/// [SpokenMathStrings]. The built-in English and localized bundles have them;
/// custom strings that do not override them are spoken at normal
/// phrasing for every level, which is always safe.
enum SpokenMathVerbosity {
  /// Shortest phrasing: no end markers, no fraction frame.
  brief,

  /// The default ClearSpeak-style phrasing.
  normal,

  /// Most explicit phrasing: every boundary is named.
  verbose,
}

/// The English phrases used by [SpokenMath].
///
/// Extend this class and override any getter or method to change the wording.
/// Methods receive the already-verbalized strings of child constructs, so an
/// override can reorder phrases without walking the AST itself.
///
/// A phrase added in a later release always has a default, so an existing
/// subclass keeps compiling. That is why this class cannot be implemented.
base class SpokenMathStrings {
  /// Creates the default ClearSpeak-style English strings.
  const SpokenMathStrings();

  /// The built-in English strings with brief/verbose variants.
  ///
  /// This is the instance [SpokenMath] uses by default. A bare
  /// `SpokenMathStrings()` has the same normal wording, but its brief and
  /// verbose variants fall back to it, so a translated subclass never mixes
  /// in English.
  factory SpokenMathStrings.english() => const _EnglishSpokenMathStrings();

  /// Spoken for an empty slot or an empty document.
  String get empty => 'empty';

  /// Spoken for [base] raised to the second power.
  String squared(String base) => '$base squared';

  /// Spoken for [base] raised to the third power.
  String cubed(String base) => '$base cubed';

  /// Spoken for [base] raised to an arbitrary [power].
  String toThePower(String base, String power) =>
      '$base to the power $power, end power';

  /// Spoken for [base] with the subscript [index].
  String sub(String base, String index) => '$base sub $index';

  /// Spoken for a fraction whose numerator and denominator are both simple.
  String simpleFraction(String numerator, String denominator) =>
      '$numerator over $denominator';

  /// Spoken for a fraction with a compound numerator or denominator.
  String complexFraction(String numerator, String denominator) =>
      'fraction, $numerator, over $denominator, end fraction';

  /// Spoken for the square root of [radicand].
  String squareRoot(String radicand) => 'square root of $radicand, end root';

  /// Spoken for the cube root of [radicand].
  String cubeRoot(String radicand) => 'cube root of $radicand, end root';

  /// Spoken for the [index]-th root of [radicand].
  String nthRoot(String index, String radicand) =>
      '$index root of $radicand, end root';

  /// Spoken for a big operator named [name] with [lower] and [upper] limits.
  String bigOperator(String name, String lower, String upper) =>
      '$name from $lower to $upper of';

  /// Spoken for a big operator with only a lower limit.
  String bigOperatorLowerOnly(String name, String lower) =>
      '$name from $lower of';

  /// Spoken for a limit where [variable] approaches [target] (ClearSpeak).
  ///
  /// Both arguments are already-verbalized AST parts, not a single rewritten
  /// string, so overrides can reorder or localize them safely.
  String limitApproaches(String variable, String target) =>
      'limit as $variable approaches $target of';

  /// Spoken for a limit approached from the right (`0^+`).
  String limitFromRight(String target) => '$target from the right';

  /// Spoken for a limit approached from the left (`0^-`).
  String limitFromLeft(String target) => '$target from the left';

  /// Spoken for a two-sided limit whose target is approached from one side.
  String limitApproachesToUpper(String variable, String target, String upper) =>
      'limit as $variable approaches $target to $upper of';

  /// Spoken for a decimal number, e.g. `"3.14"` becomes `"3 point 1 4"`.
  ///
  /// This is the wording for the canonical dot. [decimalComma] is the comma
  /// wording; [SpokenMath] picks one from its configured separator.
  String decimal(String whole, String fraction) =>
      '$whole point ${fraction.split('').join(' ')}';

  /// Spoken for a decimal number written with a comma separator.
  String decimalComma(String whole, String fraction) =>
      '$whole comma ${fraction.split('').join(' ')}';

  /// Spoken for a [environment] matrix with [rows] of cells.
  ///
  /// Each row is labelled and terminated explicitly so screen-reader users can
  /// tell where one row ends and the next begins.
  String matrix(String environment, List<List<String>> rows) =>
      _defaultMatrixRows(environment, rows);

  /// Describes a floor operation.
  String floor(String body) => 'floor of $body, end floor';

  /// Describes a ceiling operation.
  String ceiling(String body) => 'ceiling of $body, end ceiling';

  /// The name of the symbol with source [value]; [fallback] is the English
  /// name.
  String symbolName(String value, String fallback) => fallback;

  /// The name of the big [operator] (`\sum`, `\int`, …); [fallback] is the
  /// English name.
  String operatorName(String operator, String fallback) => fallback;

  /// Spoken for a degree superscript (`90^{\circ}`), given its [base].
  String degrees(String base) =>
      base.trim().isEmpty ? 'degrees' : '$base degrees';

  /// The word spoken for each prime in a superscript (`x'`).
  String get prime => 'prime';

  /// [toThePower] at [SpokenMathVerbosity.brief].
  String briefToThePower(String base, String power) => toThePower(base, power);

  /// [complexFraction] at [SpokenMathVerbosity.brief].
  String briefComplexFraction(String numerator, String denominator) =>
      complexFraction(numerator, denominator);

  /// [simpleFraction] at [SpokenMathVerbosity.verbose].
  String verboseSimpleFraction(String numerator, String denominator) =>
      simpleFraction(numerator, denominator);

  /// [squareRoot] at [SpokenMathVerbosity.brief].
  String briefSquareRoot(String radicand) => squareRoot(radicand);

  /// [squareRoot] at [SpokenMathVerbosity.verbose].
  String verboseSquareRoot(String radicand) => squareRoot(radicand);

  /// [cubeRoot] at [SpokenMathVerbosity.brief].
  String briefCubeRoot(String radicand) => cubeRoot(radicand);

  /// [cubeRoot] at [SpokenMathVerbosity.verbose].
  String verboseCubeRoot(String radicand) => cubeRoot(radicand);

  /// [nthRoot] at [SpokenMathVerbosity.brief].
  String briefNthRoot(String index, String radicand) =>
      nthRoot(index, radicand);

  /// [absoluteValue] at [SpokenMathVerbosity.brief].
  String briefAbsoluteValue(String body) => absoluteValue(body);

  /// [parentheses] at [SpokenMathVerbosity.brief].
  String briefParentheses(String body) => parentheses(body);

  /// [squared] at [SpokenMathVerbosity.verbose].
  String verboseSquared(String base) => squared(base);

  /// [cubed] at [SpokenMathVerbosity.verbose].
  String verboseCubed(String base) => cubed(base);

  /// Announced when the caret enters a fraction's numerator.
  String get inNumerator => 'in numerator';

  /// Announced when the caret enters a fraction's denominator.
  String get inDenominator => 'in denominator';

  /// Announced when the caret enters an exponent.
  String get inExponent => 'in exponent';

  /// Announced when the caret enters a subscript.
  String get inSubscript => 'in subscript';

  /// Announced when the caret enters a big operator's upper limit.
  String get inUpperLimit => 'in upper limit';

  /// Announced when the caret enters a big operator's lower limit.
  String get inLowerLimit => 'in lower limit';

  /// Announced when the caret enters any cell of a matrix.
  String get inMatrixCell => 'in matrix cell';

  /// Announced when the caret enters a radical's radicand.
  String get inRadicand => 'in radicand';

  /// Announced when the caret enters a radical's index.
  String get inRootIndex => 'in root index';

  /// Announced when the caret enters a delimiter's body.
  String get inDelimiter => 'in delimiter';

  /// Announced when the caret enters a text node's body.
  String get inText => 'in text';

  /// Announced after the container phrase when the caret is at its start.
  String get startOfContainer => 'start of container';

  /// Announced after the container phrase when the caret is at its end.
  String get endOfContainer => 'end of container';

  /// Announced before the [token] that follows the caret.
  String beforeToken(String token) => 'before $token';

  /// Spoken for an absolute-value delimited group.
  String absoluteValue(String body) =>
      'absolute value of $body, end absolute value';

  /// Spoken for a parenthesised group.
  String parentheses(String body) => 'open parenthesis $body close parenthesis';

  /// Spoken for a big operator with only an upper limit.
  String bigOperatorUpperOnly(String name, String upper) =>
      '$name to $upper of';

  /// Announced for a node the host marked as an error.
  String errorIn(String expression) => 'Error in $expression';
}

/// The built-in English strings with brief and verbose variants.
final class _EnglishSpokenMathStrings extends SpokenMathStrings {
  const _EnglishSpokenMathStrings();

  @override
  String briefToThePower(String base, String power) =>
      '$base to the power $power';

  @override
  String briefComplexFraction(String numerator, String denominator) =>
      simpleFraction(numerator, denominator);

  @override
  String verboseSimpleFraction(String numerator, String denominator) =>
      complexFraction(numerator, denominator);

  @override
  String briefSquareRoot(String radicand) => 'square root of $radicand';

  @override
  String verboseSquareRoot(String radicand) =>
      'square root of $radicand, end square root';

  @override
  String briefCubeRoot(String radicand) => 'cube root of $radicand';

  @override
  String verboseCubeRoot(String radicand) =>
      'cube root of $radicand, end cube root';

  @override
  String briefNthRoot(String index, String radicand) =>
      '$index root of $radicand';

  @override
  String briefAbsoluteValue(String body) => 'absolute value of $body';

  @override
  String briefParentheses(String body) => 'open parenthesis $body';

  @override
  String verboseSquared(String base) => '$base squared, end power';

  @override
  String verboseCubed(String base) => '$base cubed, end power';
}

/// Whether two pronunciation maps have the same contents.
///
/// A null map and an empty map are the same configuration (no token is
/// remapped), so both are treated as having no entries.
bool _samePronunciations(Map<String, String>? a, Map<String, String>? b) {
  if (identical(a, b)) return true;
  final left = a ?? const <String, String>{};
  final right = b ?? const <String, String>{};
  if (left.length != right.length) return false;
  for (final entry in left.entries) {
    if (right[entry.key] != entry.value) return false;
  }
  return true;
}

/// An order-independent hash of a pronunciation map's contents.
int _pronunciationsHash(Map<String, String>? pronunciations) =>
    Object.hashAllUnordered(
      (pronunciations?.entries ?? const <MapEntry<String, String>>[]).map(
        (entry) => Object.hash(entry.key, entry.value),
      ),
    );

/// How a field verbalizes its document for assistive technology.
///
/// Bundles the three spoken-math settings a `MathField` accepts — the
/// [strings] wording, the [verbosity] level and the host
/// [pronunciations] — into one immutable value that hosts pass as the
/// field's `spokenMath` parameter. Every member is optional: null fields
/// fall back to the built-in English strings, [SpokenMathVerbosity.normal]
/// and no pronunciation overrides, exactly as a field with no config did
/// before this type existed. A null pronunciation map and an empty one
/// are equal configurations.
final class SpokenMathConfig {
  /// Creates a spoken-math configuration; every setting is optional.
  const SpokenMathConfig({this.strings, this.verbosity, this.pronunciations});

  /// The phrases used for every spoken construct, or null for the
  /// built-in English strings.
  final SpokenMathStrings? strings;

  /// How much structural wording to include, or null for
  /// [SpokenMathVerbosity.normal].
  final SpokenMathVerbosity? verbosity;

  /// Host pronunciation overrides keyed as documented on
  /// [SpokenMath.pronunciations], or null for no overrides.
  final Map<String, String>? pronunciations;

  /// Returns a copy with the supplied settings replaced.
  ///
  /// A null argument keeps the current value, so a setting cannot be
  /// cleared back to null through [copyWith].
  SpokenMathConfig copyWith({
    SpokenMathStrings? strings,
    SpokenMathVerbosity? verbosity,
    Map<String, String>? pronunciations,
  }) => SpokenMathConfig(
    strings: strings ?? this.strings,
    verbosity: verbosity ?? this.verbosity,
    pronunciations: pronunciations ?? this.pronunciations,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SpokenMathConfig &&
          other.strings == strings &&
          other.verbosity == verbosity &&
          _samePronunciations(other.pronunciations, pronunciations);

  @override
  int get hashCode =>
      Object.hash(strings, verbosity, _pronunciationsHash(pronunciations));
}

/// Verbalizes a [MathDocument] and announces the caret's enclosing slot.
///
/// The generation is pure and deterministic: the same document and caret
/// always produce the same strings. All wording is delegated to [strings].
final class SpokenMath {
  /// Creates a verbalizer using [strings] for all wording.
  ///
  /// [decimalSeparator] only selects the spoken word for a decimal number:
  /// the AST keeps its canonical `.`, and [SpokenMathStrings.decimal] /
  /// [SpokenMathStrings.decimalComma] remain the overridable hooks.
  const SpokenMath({
    this.strings = const _EnglishSpokenMathStrings(),
    this.decimalSeparator = MathDecimalSeparator.dot,
    this.verbosity = SpokenMathVerbosity.normal,
    this.pronunciations = const <String, String>{},
  });

  /// The strings used for every phrase this verbalizer produces.
  final SpokenMathStrings strings;

  /// The decimal separator whose wording this verbalizer speaks.
  final MathDecimalSeparator decimalSeparator;

  /// How much structural wording to include. Defaults to
  /// [SpokenMathVerbosity.normal], the historic phrasing.
  final SpokenMathVerbosity verbosity;

  /// Host pronunciation overrides, keyed by symbol value
  /// (`\pi`), bare command name (`pi`), function name (`sin`; the
  /// backslash form does not match functions), big operator (`\sum` or
  /// `sum`), or single-letter variable (`x`). An override wins over
  /// localized symbol names; an empty override silences the token.
  /// Unmapped tokens are spoken normally; digit runs and `\text{}`
  /// contents are never remapped.
  final Map<String, String> pronunciations;

  bool get _isBrief => verbosity == SpokenMathVerbosity.brief;
  bool get _isVerbose => verbosity == SpokenMathVerbosity.verbose;

  /// The host pronunciation for [key], exact key first, then without a
  /// leading backslash, or null when unmapped.
  String? _pronunciation(String key) {
    final direct = pronunciations[key];
    if (direct != null) return direct;
    if (key.startsWith(r'\')) return pronunciations[key.substring(1)];
    return null;
  }

  /// Returns the spoken form of [document].
  String verbalize(MathDocument document) => _tidy(_slot(document.root));

  /// The spoken form of [document] as a standalone SSML document.
  ///
  /// The text comes from the same pipeline as [verbalize] (verbosity and
  /// pronunciations included) and is XML-escaped inside a single
  /// `<speak>`/`<p>` pair suitable for a speech engine.
  String verbalizeSsml(MathDocument document, {String languageCode = 'en-US'}) {
    final language = languageCode
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .trim();
    final langAttribute = language.isEmpty ? '' : ' xml:lang="$language"';
    return '<speak version="1.0" '
        'xmlns="http://www.w3.org/2001/10/synthesis"$langAttribute>'
        '<p>${_escapeXml(verbalize(document))}</p></speak>';
  }

  /// The spoken text of the block (slot) containing [position].
  ///
  /// A root caret speaks the whole document. Returns null for a stale
  /// position whose owner can no longer be resolved.
  String? currentBlockText(MathDocument document, MathPosition position) {
    if (position.slotPath.isEmpty) return verbalize(document);
    final target = _caretTarget(document, position.slotPath);
    if (target == null) return null;
    // A TextNode body is one verbatim run (_textBody), mirroring caret
    // offsets; _slot would spell it out letter by letter.
    if (target.owner is TextNode) return _tidy(_textBody(target.slot));
    return _tidy(_slot(target.slot));
  }

  /// The spoken text of the construct enclosing [position].
  ///
  /// A caret in a fraction's numerator speaks the whole fraction; a root
  /// caret speaks the whole document. Returns null for stale positions.
  String? parentBlockText(MathDocument document, MathPosition position) {
    if (position.slotPath.isEmpty) return verbalize(document);
    final target = _caretTarget(document, position.slotPath);
    if (target == null) return null;
    final owner = target.owner;
    if (owner is ScriptNode) {
      // Scripts merge with their base, so the parent phrase includes the
      // preceding siblings instead of an empty standalone script.
      final parentSlot = _slotAtPath(
        document,
        position.slotPath.sublist(0, position.slotPath.length - 1),
      );
      if (parentSlot == null) return _tidy(_node(owner));
      final index = parentSlot.children.indexWhere(
        (node) => node.id == owner.id,
      );
      if (index < 0) return _tidy(_node(owner));
      final previous = _slot(MathSlot(parentSlot.children.sublist(0, index)));
      return _tidy(_spokenSpan(owner, previous));
    }
    return _tidy(_node(owner));
  }

  /// The spoken text of the nodes covered by [selection].
  ///
  /// Returns null for a collapsed selection or one covering no nodes.
  String? selectionText(MathDocument document, MathSelection selection) {
    final state = EditorState(document: document, selection: selection);
    if (state.selection.isCollapsed) return null;
    final selected = EditorActions.selectedNodes(state);
    if (selected.isEmpty) return null;
    return _tidy(_slot(MathSlot(selected)));
  }

  /// Resolves the slot at [path] (root for an empty path), or null.
  MathSlot? _slotAtPath(MathDocument document, List<SlotSegment> path) {
    var slot = document.root;
    for (final segment in path) {
      final index = slot.children.indexWhere(
        (node) => node.id == segment.nodeId,
      );
      if (index < 0) return null;
      final slots = slot.children[index].slots;
      if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) {
        return null;
      }
      slot = slots[segment.slotIndex];
    }
    return slot;
  }

  /// Announcements for every node in [nodeIds] that is present in [document].
  ///
  /// The field uses this for both its semantics label and its live error
  /// announcement. A node with no spoken span still produces an
  /// `errorIn` phrase so the host's mark is never silent.
  String errorAnnouncement(MathDocument document, Set<String> nodeIds) {
    if (nodeIds.isEmpty) return '';
    // Reuse the normal verbalizer's grouping (number runs, decimal points and
    // flat delimiter groups) so a marked script speaks the same base phrase as
    // the field value, including multi-atom bases such as `12 sub 1` or
    // `open parenthesis x plus 1 close parenthesis squared`.
    final spans = <String, String>{};
    _slot(document.root, spans: spans);
    final messages = <String>[];
    void visit(MathSlot slot) {
      for (final node in slot.children) {
        if (nodeIds.contains(node.id)) {
          final spoken = spans[node.id] ?? _node(node, spans: spans);
          messages.add(
            strings.errorIn(spoken.isEmpty ? strings.empty : spoken),
          );
        }
        for (final child in node.slots) {
          visit(child);
        }
      }
    }

    visit(document.root);
    return _tidy(messages.join('. '));
  }

  /// Relation symbols that introduce the target of an approach (`x \to 0`).
  static const _approachArrows = <String>{
    r'\to',
    r'\rightarrow',
    r'\longrightarrow',
    r'\nearrow',
    r'\searrow',
    r'\swarrow',
    r'\nwarrow',
    '→',
    '↗',
    '↘',
  };

  /// Splits a limit's lower slot into its variable, target and side.
  ///
  /// Returns null when there is no approach arrow. A trailing superscript of
  /// `+` or `-` on the target is reported as side `1` or `-1` and is excluded
  /// from the target text, so `"0^+"` never reads as a power expression.
  ({String variable, String target, int side})? _limitApproach(
    MathSlot? lower, {
    Map<String, String>? spans,
  }) {
    if (lower == null) return null;
    final children = lower.children;
    final arrow = children.indexWhere(
      (child) => child is SymbolNode && _approachArrows.contains(child.value),
    );
    if (arrow < 0 || arrow + 1 >= children.length) return null;

    var end = children.length;
    var side = 0;
    final last = children.last;
    if (last is ScriptNode &&
        last.subscript == null &&
        last.superscript != null &&
        last.superscript!.length == 1) {
      final script = last.superscript!.children.single;
      if (script is SymbolNode &&
          (script.value == '+' || script.value == '-')) {
        side = script.value == '+' ? 1 : -1;
        end--;
      }
    }
    if (end <= arrow + 1) return null;
    return (
      variable: _slot(MathSlot(children.sublist(0, arrow)), spans: spans),
      target: _slot(MathSlot(children.sublist(arrow + 1, end)), spans: spans),
      side: side,
    );
  }

  /// Applies the one-sided phrase to a target, when present.
  String _limitTarget(String target, int side) => switch (side) {
    1 => strings.limitFromRight(target),
    -1 => strings.limitFromLeft(target),
    _ => target,
  };

  /// Maps every caret position of [document] to an offset into [value].
  ///
  /// The walk mirrors [_caretPositions] in `math_field_semantics.dart`: each
  /// node's own spoken text is located inside [value] after the previous
  /// node's text, and its slots are located recursively inside that span.
  /// Constructs without an independent spoken span (scripts merge with their
  /// base) map their carets to the start of the merged phrase. Every result is
  /// clamped to `[0, value.length]`, so text-field selection offsets always
  /// index the spoken value rather than the linear caret list.
  Map<MathPosition, int> caretOffsets(MathDocument document, String value) {
    final anchors = <MathPosition, int>{};
    final limit = value.length;

    void visitSlot(MathSlot slot, List<SlotSegment> path, int start, int end) {
      var cursor = start;
      var previousStart = start;
      var previousText = '';
      for (var i = 0; i <= slot.length; i++) {
        anchors[MathPosition(slotPath: path, offset: i)] = cursor.clamp(
          0,
          limit,
        );
        if (i == slot.length) break;
        final child = slot.children[i];
        final text = _spokenSpan(child, previousText);
        final searchFrom = child is ScriptNode ? previousStart : cursor;
        final found = value.indexOf(text, searchFrom);
        final located = found >= 0 && found <= end;
        final childStart = located ? found : cursor;
        final childEnd = located
            ? (childStart + text.length).clamp(start, limit)
            : (cursor + text.length).clamp(start, limit);
        for (var s = 0; s < child.slots.length; s++) {
          // A TextNode's slot is spoken as one word run; use the
          // same text here so caret offsets still anchor in the spoken value.
          final slotText = child is TextNode
              ? _textBody(child.slots[s])
              : _slot(child.slots[s]);
          final slotFound = value.indexOf(slotText, childStart);
          final slotLocated = slotFound >= 0 && slotFound <= childEnd;
          final slotStart = slotLocated ? slotFound : childStart;
          final slotEnd = slotLocated
              ? (slotStart + slotText.length).clamp(childStart, childEnd)
              : childStart;
          visitSlot(
            child.slots[s],
            <SlotSegment>[...path, SlotSegment(child.id, s)],
            slotStart,
            slotEnd,
          );
        }
        previousStart = childStart;
        previousText = text;
        cursor = childEnd;
      }
    }

    visitSlot(document.root, const <SlotSegment>[], 0, limit);
    return anchors;
  }

  /// The text a child contributes to the spoken value.
  ///
  /// A [ScriptNode] is spoken together with its base, so its span is the
  /// combined phrase rather than the empty string returned by [_node].
  String _spokenSpan(MathNode child, String previousText) {
    if (child is ScriptNode) {
      final pieces = previousText.isEmpty ? <String>[] : <String>[previousText];
      _appendScript(pieces, child);
      return _tidy(pieces.join(' '));
    }
    return _node(child);
  }

  /// Returns the announcement for a caret at [position], or null at root.
  ///
  /// The announcement names the enclosing container and then the context at
  /// the caret: [SpokenMathStrings.startOfContainer] at its start,
  /// [SpokenMathStrings.endOfContainer] at its end, or
  /// [SpokenMathStrings.beforeToken] for the token that follows the caret.
  /// A null result also covers stale positions whose owner node can no longer
  /// be resolved, which keeps announcements safe during an edit rebuild.
  String? caretAnnouncement(MathDocument document, MathPosition position) {
    if (position.slotPath.isEmpty) return null;
    final target = _caretTarget(document, position.slotPath);
    if (target == null) return null;
    final index = position.slotPath.last.slotIndex;
    final owner = target.owner;
    final container = switch (owner) {
      FractionNode() =>
        index == 0 ? strings.inNumerator : strings.inDenominator,
      ScriptNode() => _scriptAnnouncement(owner, index),
      RadicalNode() => _radicalAnnouncement(owner, index),
      BigOpNode() => _bigOpAnnouncement(owner, index),
      MatrixNode() => strings.inMatrixCell,
      DelimiterNode() => strings.inDelimiter,
      TextNode() => strings.inText,
      _ => null,
    };
    if (container == null) return null;
    return _caretContext(container, target.slot, position.offset);
  }

  /// The container phrase plus the caret's context inside the slot.
  String _caretContext(String container, MathSlot slot, int offset) {
    final index = offset.clamp(0, slot.length);
    final parts = <String>[container];
    if (index == 0) {
      parts.add(strings.startOfContainer);
    } else if (index == slot.length) {
      parts.add(strings.endOfContainer);
    } else {
      final token = _adjacentToken(slot, index);
      if (token.trim().isNotEmpty) parts.add(strings.beforeToken(token));
    }
    return _tidy(parts.join(', '));
  }

  /// The spoken form of the token at [offset].
  ///
  /// A script is spoken together with its base, so the preceding siblings are
  /// verbalized first instead of announcing a bare "squared".
  String _adjacentToken(MathSlot slot, int offset) {
    final child = slot.children[offset];
    if (child is ScriptNode) {
      final previous = _slot(MathSlot(slot.children.sublist(0, offset)));
      return _spokenSpan(child, previous);
    }
    return _node(child);
  }

  /// Resolves the node and slot that own the last segment of [path].
  ({MathNode owner, MathSlot slot})? _caretTarget(
    MathDocument document,
    List<SlotSegment> path,
  ) {
    var children = document.root.children;
    MathNode? owner;
    MathSlot? slot;
    for (final segment in path) {
      final i = children.indexWhere((node) => node.id == segment.nodeId);
      if (i < 0) return null;
      owner = children[i];
      final slots = owner.slots;
      if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) {
        return null;
      }
      slot = slots[segment.slotIndex];
      children = slot.children;
    }
    if (owner == null || slot == null) return null;
    return (owner: owner, slot: slot);
  }

  String? _scriptAnnouncement(ScriptNode node, int index) {
    if (node.superscript != null && index == 0) return strings.inExponent;
    if (node.subscript != null) return strings.inSubscript;
    return null;
  }

  String? _radicalAnnouncement(RadicalNode node, int index) {
    if (node.index != null) {
      return index == 0 ? strings.inRootIndex : strings.inRadicand;
    }
    return index == 0 ? strings.inRadicand : null;
  }

  String? _bigOpAnnouncement(BigOpNode node, int index) {
    if (node.lower != null) {
      return index == 0 ? strings.inLowerLimit : strings.inUpperLimit;
    }
    return index == 0 ? strings.inUpperLimit : null;
  }

  String _slot(MathSlot slot, {Map<String, String>? spans}) {
    if (slot.isEmpty) return strings.empty;
    final pieces = <String>[];
    final buffer = StringBuffer();
    final bufferIds = <String>[];
    String? pendingFunction;
    void flush() {
      if (buffer.isNotEmpty) {
        final text = buffer.toString();
        pieces.add(text);
        if (spans != null) {
          for (final id in bufferIds) {
            spans[id] = text;
          }
        }
        buffer.clear();
        bufferIds.clear();
      }
    }

    String combineFunction(String phrase) {
      if (pendingFunction == null || pieces.isEmpty) return phrase;
      final function = pieces.removeLast();
      return '$function $phrase';
    }

    for (var index = 0; index < slot.children.length; index++) {
      final child = slot.children[index];
      // Spacing commands change geometry, not spoken content.
      if (_isSilentSpacing(child)) continue;
      // A decimal is one number ("3 point 1 4"), not three tokens.
      if (_isNumber(child) &&
          index + 2 < slot.children.length &&
          _isDot(slot.children[index + 1]) &&
          _isNumber(slot.children[index + 2])) {
        final whole = buffer.isEmpty
            ? (child as SymbolNode).value
            : '$buffer${(child as SymbolNode).value}';
        final decimalIds = <String>[...bufferIds];
        buffer.clear();
        bufferIds.clear();
        var end = index + 2;
        final fraction = StringBuffer();
        while (end < slot.children.length && _isNumber(slot.children[end])) {
          fraction.write((slot.children[end] as SymbolNode).value);
          end++;
        }
        final decimal = decimalSeparator == MathDecimalSeparator.comma
            ? strings.decimalComma(whole, fraction.toString())
            : strings.decimal(whole, fraction.toString());
        pieces.add(decimal);
        if (spans != null) {
          for (var i = index; i < end; i++) {
            decimalIds.add(slot.children[i].id);
          }
          for (final id in decimalIds) {
            spans[id] = decimal;
          }
        }
        pendingFunction = null;
        index = end - 1;
        continue;
      }
      if (child is SymbolNode &&
          child.value == '!' &&
          index + 1 < slot.children.length &&
          (slot.children[index + 1] is SymbolNode &&
              (slot.children[index + 1] as SymbolNode).value == '!')) {
        flush();
        final phrase = _symbol('!!');
        pieces.add(phrase);
        if (spans != null) {
          spans[child.id] = phrase;
          spans[slot.children[index + 1].id] = phrase;
        }
        pendingFunction = null;
        index++;
        continue;
      }
      if (child is SymbolNode && _kFlatOpeners.contains(child.value)) {
        final token = child.value;
        final close = _flatCloseIndex(slot.children, index);
        if (close > index) {
          flush();
          final inner = _slot(
            MathSlot(slot.children.sublist(index + 1, close)),
            spans: spans,
          );
          final closerToken = (slot.children[close] as SymbolNode).value;
          var phrase = _delimiterPhrase(token, closerToken, inner);
          phrase = combineFunction(phrase);
          pieces.add(phrase);
          if (spans != null) {
            spans[child.id] = phrase;
            spans[slot.children[close].id] = phrase;
          }
          pendingFunction = null;
          index = close;
          continue;
        }
      }
      if (child is ScriptNode) {
        flush();
        _appendScript(pieces, child, spans: spans);
        if (spans != null) spans[child.id] = pieces.last;
        pendingFunction = null;
      } else if (child is SymbolNode &&
          child.kind == SymbolKind.number &&
          RegExp(r'^[0-9]+$').hasMatch(child.value)) {
        // "12" is one number, not "1 2".
        buffer.write(child.value);
        bufferIds.add(child.id);
        pendingFunction = null;
      } else if (child is SymbolNode && child.kind == SymbolKind.variable) {
        // Keep variables separate from a preceding multi-digit number.
        flush();
        final text = _node(child, spans: spans);
        pieces.add(text);
        if (spans != null) spans[child.id] = text;
        pendingFunction = null;
      } else {
        flush();
        var text = _node(child, spans: spans);
        text = combineFunction(text);
        pieces.add(text);
        if (spans != null) spans[child.id] = text;
        pendingFunction = child is FunctionNode ? text : null;
      }
    }
    flush();
    return _tidy(pieces.join(' '));
  }

  /// Whether [node] is an integer number atom.
  bool _isNumber(MathNode node) =>
      node is SymbolNode &&
      node.kind == SymbolKind.number &&
      RegExp(r'^[0-9]+$').hasMatch(node.value);

  /// Whether [node] is the decimal-point symbol.
  bool _isDot(MathNode node) => node is SymbolNode && node.value == '.';

  /// Merges [script] with the most recently appended piece (its base).
  void _appendScript(
    List<String> pieces,
    ScriptNode script, {
    Map<String, String>? spans,
  }) {
    final base = pieces.isEmpty ? '' : pieces.removeLast();
    final buffer = StringBuffer();
    final subscript = script.subscript;
    if (subscript != null) {
      buffer.write(strings.sub(base, _slot(subscript, spans: spans)));
    }
    final superscript = script.superscript;
    if (superscript != null) {
      var primeCount = 0;
      for (final child in superscript.children) {
        if (child is! SymbolNode || child.value != r'\prime') break;
        primeCount++;
      }
      if (primeCount > 0) {
        final primes = List<String>.filled(primeCount, strings.prime).join(' ');
        if (subscript == null && base.isNotEmpty) {
          buffer
            ..write(base)
            ..write(' $primes');
        } else {
          if (buffer.isNotEmpty) buffer.write(', ');
          buffer.write(primes);
        }
        final remainder = MathSlot(
          superscript.children.skip(primeCount).toList(),
        );
        if (!remainder.isEmpty) {
          if (buffer.isNotEmpty) buffer.write(', ');
          buffer.write(_power('', _slot(remainder, spans: spans)).trim());
        }
      } else {
        // With a subscript already spoken, the superscript continues
        // without repeating the base ("x sub i, squared").
        final effectiveBase = subscript == null ? base : '';
        final piece = _power(
          effectiveBase,
          _slot(superscript, spans: spans),
        ).trim();
        if (buffer.isNotEmpty && piece.isNotEmpty) buffer.write(', ');
        buffer.write(piece);
      }
    }
    if (buffer.isEmpty) {
      pieces.add(base);
    } else {
      pieces.add(_tidy(buffer.toString()));
    }
  }

  String _power(String base, String power) {
    if (power == '2') {
      return _isVerbose ? strings.verboseSquared(base) : strings.squared(base);
    }
    if (power == '3') {
      return _isVerbose ? strings.verboseCubed(base) : strings.cubed(base);
    }
    // `90^{\circ}` is the standard degree spelling; `\circ` infix is
    // composition and never reaches this superscript path.
    if (power == 'circ') return strings.degrees(base);
    return _isBrief
        ? strings.briefToThePower(base, power)
        : strings.toThePower(base, power);
  }

  /// Absolute-value phrase at this verbalizer's verbosity.
  String _absolutePhrase(String body) =>
      _isBrief ? strings.briefAbsoluteValue(body) : strings.absoluteValue(body);

  /// Parentheses phrase at this verbalizer's verbosity.
  String _parenthesisPhrase(String body) =>
      _isBrief ? strings.briefParentheses(body) : strings.parentheses(body);

  /// Floor phrase, honouring a localized fence word when one is supplied.
  String _floorPhrase(String body) {
    final localized = _localizedFencePair(
      r'\lfloor',
      r'\rfloor',
      'floor of',
      'end floor',
    );
    if (localized != null) {
      return _tidy('${localized.$1} $body, ${localized.$2}');
    }
    return strings.floor(body);
  }

  /// Ceiling phrase, honouring a localized fence word when one is supplied.
  String _ceilingPhrase(String body) {
    final localized = _localizedFencePair(
      r'\lceil',
      r'\rceil',
      'ceiling of',
      'end ceiling',
    );
    if (localized != null) {
      return _tidy('${localized.$1} $body, ${localized.$2}');
    }
    return strings.ceiling(body);
  }

  /// The localized opening/closing fence words for a pair, or null when the
  /// localization answers with the English fallbacks unchanged (in which
  /// case the [SpokenMathStrings] phrase hooks, including bundle templates,
  /// take over).
  (String, String)? _localizedFencePair(
    String left,
    String right,
    String openFallback,
    String closeFallback,
  ) {
    final open = strings.symbolName(left, openFallback);
    final close = strings.symbolName(right, closeFallback);
    if (open == openFallback && close == closeFallback) return null;
    return (open, close);
  }

  /// Spoken phrase for a fence pair, distinguishing every fence kind
  ///: floor and ceiling keep their names, brackets and braces
  /// are not parentheses, and a mismatched/half-open pair speaks both of
  /// its actual fences (`(0,1]` differs from `(0,1)` in speech).
  String _delimiterPhrase(String left, String right, String body) {
    if (_isVerticalBar(left) && _isVerticalBar(right)) {
      return _absolutePhrase(body);
    }
    if (left == r'\lfloor' && right == r'\rfloor') return _floorPhrase(body);
    if (left == r'\lceil' && right == r'\rceil') return _ceilingPhrase(body);
    if (left == '(' && right == ')') return _parenthesisPhrase(body);
    final open = _fenceWord(left, _openFenceFallback(left));
    final close = _fenceWord(right, _closeFenceFallback(right));
    return _tidy('$open $body $close');
  }

  /// Whether [token] is a single vertical-bar fence.
  bool _isVerticalBar(String token) =>
      token == '|' || token == r'\lvert' || token == r'\vert';

  /// The spoken word for one [token] fence: a host pronunciation wins, then
  /// the localization's symbol name, then the English [fallback].
  String _fenceWord(String token, String fallback) {
    final pronounced = _pronunciation(token);
    if (pronounced != null) return pronounced;
    return strings.symbolName(token, fallback);
  }

  String _openFenceFallback(String token) => switch (token) {
    '(' => 'open parenthesis',
    '[' => 'open bracket',
    '{' || r'\{' => 'open brace',
    r'\lfloor' => 'floor of',
    r'\lceil' => 'ceiling of',
    r'\langle' => 'open angle bracket',
    '|' || r'\lvert' || r'\vert' => 'vertical bar',
    r'\lVert' || r'\|' => 'double vertical bar',
    '.' => '',
    _ => _bareFenceWord(token),
  };

  String _closeFenceFallback(String token) => switch (token) {
    ')' => 'close parenthesis',
    ']' => 'close bracket',
    '}' || r'\}' => 'close brace',
    r'\rfloor' => 'end floor',
    r'\rceil' => 'end ceiling',
    r'\rangle' => 'close angle bracket',
    '|' || r'\rvert' || r'\vert' => 'end vertical bar',
    r'\rVert' || r'\|' => 'end double vertical bar',
    '.' => '',
    _ => _bareFenceWord(token),
  };

  /// An unknown fence's own name, without the backslash (`\uparrow` reads
  /// as "uparrow" rather than vanishing).
  String _bareFenceWord(String token) =>
      token.startsWith(r'\') ? token.substring(1) : token;

  /// The index of the flat fence closing the opener at [openIndex] in
  /// [children], pairing fences by depth.
  ///
  /// A nested opener pushes on the stack and only its own closer pops it,
  /// so `((x+1)*2)` closes at the last `)`, not the first. A mismatched
  /// closer (`(0,1]`) closes its opener when it appears at the opener's own
  /// depth. A bare `|` opener keeps the historic first-match behaviour:
  /// absolute-value bars cannot be depth-paired unambiguously.
  int _flatCloseIndex(List<MathNode> children, int openIndex) {
    final opener = (children[openIndex] as SymbolNode).value;
    if (opener == '|' || opener == r'\|') {
      return children.indexWhere(
        (other) => other is SymbolNode && other.value == opener,
        openIndex + 1,
      );
    }
    final stack = <String>[opener];
    for (var i = openIndex + 1; i < children.length; i++) {
      final node = children[i];
      if (node is! SymbolNode) continue;
      final value = node.value;
      if ((value == '|' || value == r'\|') && stack.last == value) {
        stack.removeLast();
        if (stack.isEmpty) return i;
      } else if (_kFlatOpeners.contains(value)) {
        stack.add(value);
      } else if (_kFlatClosers.contains(value) &&
          _flatCloserMatches(stack.last, value)) {
        stack.removeLast();
        if (stack.isEmpty) return i;
      }
    }
    return -1;
  }

  /// Whether [closer] closes an innermost flat opener [opener], allowing
  /// the half-open mismatches between round and square fences.
  bool _flatCloserMatches(String opener, String closer) => switch (opener) {
    '(' => closer == ')' || closer == ']',
    '[' => closer == ']' || closer == ')',
    '{' || r'\{' => closer == '}' || closer == r'\}',
    r'\lfloor' => closer == r'\rfloor',
    r'\lceil' => closer == r'\rceil',
    r'\langle' => closer == r'\rangle',
    r'\lvert' || r'\vert' => closer == '|' || closer == r'\rvert',
    r'\lVert' => closer == r'\rVert' || closer == r'\|',
    '|' => closer == '|',
    r'\|' => closer == r'\|',
    _ => false,
  };

  String _node(MathNode node, {Map<String, String>? spans}) {
    return switch (node) {
      FutureMathNode() => throw StateError('Unknown node ${node.id}'),
      SymbolNode(:final value) => _symbol(value),
      FractionNode(:final numerator, :final denominator) => _fraction(
        numerator,
        denominator,
        spans: spans,
      ),
      RadicalNode(:final index, :final radicand) => _radical(
        index,
        radicand,
        spans: spans,
      ),
      // Scripts are merged with their base by [_slot].
      ScriptNode() => '',
      DelimiterNode(:final left, :final right, :final body) => _delimiterPhrase(
        left,
        right,
        _slot(body, spans: spans),
      ),
      BigOpNode(:final operator, :final lower, :final upper) => _bigOperator(
        operator,
        lower,
        upper,
        spans: spans,
      ),
      FunctionNode(:final name) => _pronunciation(name) ?? name,
      TextNode(:final body) => _textBody(body, spans: spans),
      MatrixNode(:final environment, :final rows) => strings.matrix(
        _environmentName(environment),
        [
          for (final row in rows)
            [for (final cell in row) _slot(cell, spans: spans)],
        ],
      ),
      CommandBufferNode(:final buffer) => buffer,
      ChemistryNode(:final latex) => _spokenChemistry(latex),
      RawLatexNode(:final latex) => _silentSpacing.contains(latex) ? '' : latex,
    };
  }

  /// Spoken form of a [TextNode] body.
  ///
  /// KaTeX decodes `\text{hello world}` into one text-kind [SymbolNode] per
  /// character, including the space. [_slot] joins its pieces with spaces,
  /// which would spell the word out and lose the separation between words. Adjacent text atoms are therefore concatenated verbatim here;
  /// other children (nested constructs) keep their normal spoken form.
  String _textBody(MathSlot body, {Map<String, String>? spans}) {
    if (body.isEmpty) return strings.empty;
    final pieces = <String>[];
    final buffer = StringBuffer();
    void flush() {
      if (buffer.isNotEmpty) {
        pieces.add(buffer.toString());
        buffer.clear();
      }
    }

    for (final child in body.children) {
      if (child is SymbolNode && child.kind == SymbolKind.text) {
        buffer.write(child.value);
      } else {
        flush();
        pieces.add(_node(child, spans: spans));
      }
    }
    flush();
    return _tidy(pieces.join(' '));
  }

  String _fraction(
    MathSlot numerator,
    MathSlot denominator, {
    Map<String, String>? spans,
  }) {
    final spokenNumerator = _slot(numerator, spans: spans);
    final spokenDenominator = _slot(denominator, spans: spans);
    final simple = _isSimple(numerator) && _isSimple(denominator);
    if (simple) {
      return _isVerbose
          ? strings.verboseSimpleFraction(spokenNumerator, spokenDenominator)
          : strings.simpleFraction(spokenNumerator, spokenDenominator);
    }
    return _isBrief
        ? strings.briefComplexFraction(spokenNumerator, spokenDenominator)
        : strings.complexFraction(spokenNumerator, spokenDenominator);
  }

  /// Whether a slot is a single terminal atom, allowing "a over b".
  bool _isSimple(MathSlot slot) {
    if (slot.length != 1) return false;
    final child = slot.children.single;
    return child is SymbolNode || child is FunctionNode;
  }

  String _radical(
    MathSlot? index,
    MathSlot radicand, {
    Map<String, String>? spans,
  }) {
    final spokenRadicand = _slot(radicand, spans: spans);
    if (index == null) {
      return switch (verbosity) {
        SpokenMathVerbosity.brief => strings.briefSquareRoot(spokenRadicand),
        SpokenMathVerbosity.normal => strings.squareRoot(spokenRadicand),
        SpokenMathVerbosity.verbose => strings.verboseSquareRoot(
          spokenRadicand,
        ),
      };
    }
    final spokenIndex = _slot(index, spans: spans);
    if (spokenIndex == '3') {
      return switch (verbosity) {
        SpokenMathVerbosity.brief => strings.briefCubeRoot(spokenRadicand),
        SpokenMathVerbosity.normal => strings.cubeRoot(spokenRadicand),
        SpokenMathVerbosity.verbose => strings.verboseCubeRoot(spokenRadicand),
      };
    }
    return _isBrief
        ? strings.briefNthRoot(spokenIndex, spokenRadicand)
        : strings.nthRoot(spokenIndex, spokenRadicand);
  }

  String _bigOperator(
    String operator,
    MathSlot? lower,
    MathSlot? upper, {
    Map<String, String>? spans,
  }) {
    final name = _operatorName(operator);
    final spokenLower = lower == null ? '' : _slot(lower, spans: spans);
    final spokenUpper = upper == null ? '' : _slot(upper, spans: spans);
    final hasLower = spokenLower.isNotEmpty;
    final hasUpper = spokenUpper.isNotEmpty;
    if (!hasLower && !hasUpper) return name;
    if (!hasLower) return strings.bigOperatorUpperOnly(name, spokenUpper);

    // A limit's lower slot often contains "x -> 0": split it structurally
    // instead of rewriting the already-spoken string.
    final approach = operator == r'\lim'
        ? _limitApproach(lower, spans: spans)
        : null;
    if (approach == null) {
      return hasUpper
          ? strings.bigOperator(name, spokenLower, spokenUpper)
          : strings.bigOperatorLowerOnly(name, spokenLower);
    }
    final target = _limitTarget(approach.target, approach.side);
    return hasUpper
        ? strings.limitApproachesToUpper(approach.variable, target, spokenUpper)
        : strings.limitApproaches(approach.variable, target);
  }

  String _environmentName(String environment) => switch (environment) {
    'pmatrix' || 'bmatrix' || 'vmatrix' || 'Vmatrix' => 'matrix',
    'cases' => 'cases',
    'aligned' => 'aligned',
    _ => environment,
  };

  String _operatorName(String operator) {
    const names = <String, String>{
      r'\sum': 'sum',
      r'\prod': 'product',
      r'\int': 'integral',
      r'\iint': 'double integral',
      r'\iiint': 'triple integral',
      r'\iiiint': 'quadruple integral',
      r'\oint': 'contour integral',
      r'\lim': 'limit',
      r'\bigcup': 'union',
      r'\bigcap': 'intersection',
    };
    final pronounced = _pronunciation(operator);
    if (pronounced != null) return pronounced;
    final english = names[operator];
    final fallback =
        english ??
        (operator.startsWith('\\') ? operator.substring(1) : operator);
    return strings.operatorName(operator, fallback);
  }

  String _symbol(String value) {
    const spoken = <String, String>{
      '!': 'factorial',
      '!!': 'double factorial',
      '+': 'plus',
      '-': 'minus',
      '−': 'minus',
      r'\pm': 'plus or minus',
      '±': 'plus or minus',
      '=': 'equals',
      '<': 'less than',
      '>': 'greater than',
      '≤': 'less than or equal to',
      '≥': 'greater than or equal to',
      r'\times': 'times',
      '×': 'times',
      '*': 'times',
      r'\cdot': 'times',
      '·': 'times',
      r'\div': 'divided by',
      '÷': 'divided by',
      r'\ne': 'not equal to',
      r'\neq': 'not equal to',
      '≠': 'not equal to',
    };
    const more = <String, String>{
      r'\infty': 'infinity',
      r'\le': 'less than or equal to',
      r'\leq': 'less than or equal to',
      r'\ge': 'greater than or equal to',
      r'\geq': 'greater than or equal to',
      r'\approx': 'approximately equal to',
      r'\in': 'in',
      r'\alpha': 'alpha',
      r'\beta': 'beta',
      r'\pi': 'pi',
    };
    final pronounced = _pronunciation(value);
    if (pronounced != null) return pronounced;
    if (value == r'\degree') return strings.degrees('').trim();
    final fallback =
        spoken[value] ??
        more[value] ??
        (value.startsWith('\\') ? value.substring(1) : value);
    return strings.symbolName(value, fallback);
  }
}

/// Speaks the bounded mhchem source accepted by [ChemistryNode].
///
/// Chemistry is source-atomic, so there is no child AST to walk. This small
/// reader mirrors the accepted formula/reaction tokens without exposing the
/// outer `\ce` command or charge braces to a screen reader.
String _spokenChemistry(String latex) => _ChemistrySpeaker(latex).speak();

const _chemistryStates = <String, String>{
  's': 'solid',
  'l': 'liquid',
  'g': 'gas',
  'aq': 'aqueous',
};

const _chemistryArrows = <String, String>{
  r'\rightleftharpoons': 'is in equilibrium with',
  r'\leftrightarrow': 'reversibly yields',
  r'\rightarrow': 'yields',
  '<=>': 'is in equilibrium with',
  '<->': 'reversibly yields',
  '->': 'yields',
  '⇌': 'is in equilibrium with',
  '↔': 'reversibly yields',
  '→': 'yields',
};

const _chemistryBonds = <String, String>{
  '-': 'single bond',
  '=': 'double bond',
  '#': 'triple bond',
  ':': 'dative bond',
};

const _chemistryHydrates = <String>{'.', '·', '*'};
final _chemistryChargePattern = RegExp(r'^(?:([0-9]+)([+-])|([+-])([0-9]*))$');

String _chemistryBody(String latex) {
  final command = latex.indexOf(r'\ce');
  if (command < 0) return '';
  var open = command + 3;
  while (true) {
    while (open < latex.length && RegExp(r'\s').hasMatch(latex[open])) {
      open++;
    }
    if (open >= latex.length ||
        latex[open] != '%' ||
        _isEscapedPercent(latex, open)) {
      break;
    }
    final newline = latex.indexOf('\n', open);
    if (newline < 0) return '';
    open = newline + 1;
  }
  final close = latex.lastIndexOf('}');
  if (open >= latex.length || latex[open] != '{' || close <= open) return '';
  return latex.substring(open + 1, close);
}

bool _isEscapedPercent(String text, int index) {
  var backslashes = 0;
  for (var i = index - 1; i >= 0 && text[i] == r'\'; i--) {
    backslashes++;
  }
  return backslashes.isOdd;
}

class _ChemistrySpeaker {
  _ChemistrySpeaker(String latex) : _body = _chemistryBody(latex);

  _ChemistrySpeaker.fromBody(this._body);

  final String _body;
  int _index = 0;

  String speak() {
    if (_body.trim().isEmpty) return 'empty';
    final pieces = <String>[];
    while (!_atEnd) {
      _skipWhitespace();
      if (_atEnd) break;

      final arrow = _arrowAt();
      if (arrow != null) {
        pieces.add(_chemistryArrows[arrow]!);
        _index += arrow.length;
        continue;
      }
      final character = _body[_index];
      if (character == '+') {
        pieces.add('plus');
        _index++;
        continue;
      }
      if (character == '^') {
        _readCharge(pieces);
        continue;
      }
      if (character == '(') {
        _readGroup(pieces);
        continue;
      }
      if (_isUppercase(character)) {
        final start = _index++;
        if (!_atEnd && _isLowercase(_body[_index])) _index++;
        pieces.add(_body.substring(start, _index));
        continue;
      }
      if (_isDigit(character)) {
        final start = _index++;
        while (!_atEnd && _isDigit(_body[_index])) {
          _index++;
        }
        pieces.add(_body.substring(start, _index));
        continue;
      }
      final bond = _chemistryBonds[character];
      if (bond != null) {
        pieces.add(bond);
        _index++;
        continue;
      }
      if (_chemistryHydrates.contains(character)) {
        pieces.add('hydrate');
        _index++;
        continue;
      }
      // Braces belong to charge syntax, never to the spoken formula. Valid
      // chemistry has no other punctuation; skipping it keeps manually built
      // nodes safe without announcing internal source delimiters.
      _index++;
    }
    return _tidy(pieces.join(' '));
  }

  void _readGroup(List<String> pieces) {
    _index++;
    final start = _index;
    var depth = 1;
    while (!_atEnd && depth > 0) {
      if (_body[_index] == '(') {
        depth++;
      } else if (_body[_index] == ')') {
        depth--;
      }
      _index++;
    }
    if (depth != 0) return;
    final inner = _body.substring(start, _index - 1).trim();
    final state = _chemistryStates[inner];
    if (state != null) {
      pieces.add(state);
    } else {
      pieces
        ..add('open parenthesis')
        ..add(_ChemistrySpeaker.fromBody(inner).speak())
        ..add('close parenthesis');
    }
  }

  void _readCharge(List<String> pieces) {
    _index++;
    _skipWhitespace();
    if (_atEnd) return;
    String compact;
    if (_body[_index] == '{') {
      final close = _body.indexOf('}', _index + 1);
      if (close < 0) return;
      compact = _body
          .substring(_index + 1, close)
          .replaceAll(RegExp(r'\s'), '');
      _index = close + 1;
    } else {
      compact = _body[_index];
      _index++;
    }
    final match = _chemistryChargePattern.firstMatch(compact);
    if (match == null) return;
    final magnitude = match.group(1) ?? match.group(4) ?? '';
    final sign = match.group(2) ?? match.group(3);
    if (magnitude.isNotEmpty && magnitude != '1') pieces.add(magnitude);
    pieces.add(sign == '+' ? 'plus' : 'minus');
  }

  String? _arrowAt() {
    for (final arrow in _chemistryArrows.keys) {
      if (_body.startsWith(arrow, _index)) return arrow;
    }
    return null;
  }

  void _skipWhitespace() {
    while (!_atEnd && RegExp(r'\s').hasMatch(_body[_index])) {
      _index++;
    }
  }

  bool _isUppercase(String character) =>
      character.codeUnitAt(0) >= 0x41 && character.codeUnitAt(0) <= 0x5A;

  bool _isLowercase(String character) =>
      character.codeUnitAt(0) >= 0x61 && character.codeUnitAt(0) <= 0x7A;

  bool _isDigit(String character) =>
      character.codeUnitAt(0) >= 0x30 && character.codeUnitAt(0) <= 0x39;

  bool get _atEnd => _index >= _body.length;
}
