import 'package:meta/meta.dart';

import 'ast.dart';

/// The editable constructs and input behaviours a host accepts.
///
/// A graphing-calculator host can use [MathConstructPolicy.calculator] to keep
/// `\ce{}` chemistry, `\text{}` nodes and general matrices out of typed,
/// pasted and virtual-keyboard input without removing them from the library.
/// Programmatic `latex =` loading is never filtered: a document that already
/// contains a rejected construct stays readable and deletable.
///
/// Besides constructs, the policy carries the input-semantics switches of the
/// calculator typing model ([allowIntervalBrackets], [breakOutOfScript],
/// [digitExitsSuperscript] and [completeRelations]), the paste-repair
/// switch ([repairPaste]) and the calculator-parity options
/// ([leftRightIntoTopSlot], [groupDigits], [spaceEscapesBlock],
/// [prefillSumLowerLimit], [visualCasesComma] and [autoGrowMatrix]). They
/// live here so a host has one object to configure and every input path
/// (hardware, IME, virtual keyboard, matrix cells, paste) reads the same
/// value. Every option defaults off; [calculator] enables them all.
///
/// The policy is pure Dart and deeply immutable, so it can be stored on a
/// controller and compared structurally.
@immutable
final class MathConstructPolicy {
  /// Creates a policy with every construct allowed.
  ///
  /// Construct gates default to allowing everything. Note the
  /// input-semantics switches ([allowIntervalBrackets],
  /// [breakOutOfScript], [completeRelations]) also default ON, so the
  /// default policy types with the calculator input model (script
  /// break-out, relation completion, half-open interval closers) rather
  /// than the pre-policy typing rules; pass explicit `false` values to
  /// opt back out. Use [all] for the same value when passing a policy
  /// explicitly.
  const MathConstructPolicy({
    this.allowChemistry = true,
    this.allowRawLatexEditing = true,
    this.allowTextNodes = true,
    this.allowMatrices = true,
    this.allowPiecewise = true,
    this.allowCommandMode = true,
    this.allowIntervalBrackets = true,
    this.breakOutOfScript = true,
    this.digitExitsSuperscript = false,
    this.completeRelations = true,
    this.repairPaste = true,
    this.acceptDecimalComma = false,
    this.leftRightIntoTopSlot = false,
    this.groupDigits = false,
    this.spaceEscapesBlock = false,
    this.prefillSumLowerLimit = false,
    this.visualCasesComma = false,
    this.autoGrowMatrix = false,
    this.maxConstructDepth,
    this.autoParenthesizeFunctions = false,
    this.supSubsRequireOperand = false,
  });

  /// Every construct allowed; input-semantics switches keep their
  /// constructor defaults (see the constructor).
  static const MathConstructPolicy all = MathConstructPolicy();

  /// A calculator-style policy: chemistry, raw-source editing, `\text{}` and
  /// general matrices are rejected, while piecewise `cases` and the inline
  /// `\command` buffer stay available.
  ///
  /// Its input semantics are the calculator typing defaults: interval brackets
  /// on, script break-out on, digit-exits-superscript off, relation
  /// completion on, foreign-paste repair on and every parity option
  /// on.
  static const MathConstructPolicy calculator = MathConstructPolicy(
    allowChemistry: false,
    allowRawLatexEditing: false,
    allowTextNodes: false,
    allowMatrices: false,
    allowPiecewise: true,
    allowCommandMode: true,
    allowIntervalBrackets: true,
    breakOutOfScript: true,
    digitExitsSuperscript: false,
    completeRelations: true,
    repairPaste: true,
    leftRightIntoTopSlot: true,
    groupDigits: true,
    spaceEscapesBlock: true,
    prefillSumLowerLimit: true,
    visualCasesComma: true,
    autoGrowMatrix: true,
    maxConstructDepth: 64,
    autoParenthesizeFunctions: true,
    supSubsRequireOperand: true,
  );

  /// Whether `\ce{…}` chemistry may be created or pasted.
  final bool allowChemistry;

  /// Whether double-tap raw-LaTeX source editing may start.
  ///
  /// This only gates *entering* source mode; a raw or chemistry node already in
  /// the document still renders, navigates and deletes normally.
  final bool allowRawLatexEditing;

  /// Whether `\text{…}` nodes may be created.
  final bool allowTextNodes;

  /// Whether general matrix environments may be created or pasted.
  ///
  /// `cases` is governed by [allowPiecewise] instead, so a calculator can keep
  /// its piecewise editor while rejecting arbitrary grids.
  final bool allowMatrices;

  /// Whether the `cases` environment may be created or pasted.
  final bool allowPiecewise;

  /// Whether typing `\` opens the inline command buffer.
  final bool allowCommandMode;

  /// Whether `[a,b)` and `(a,b]` close a `[` / `(` delimiter body.
  ///
  /// Mismatched interval fences are accepted only for the square/round pair:
  /// `)` closes a `[` body and `]` closes a `(` body. A brace closer (`[x}`)
  /// and a bar after `\langle` stay rejected. The delimiter's right fence is
  /// updated to the typed closer so the document encodes the half-open
  /// interval losslessly.
  final bool allowIntervalBrackets;

  /// Whether typing an operator or relation at the end of a non-empty script
  /// slot steps out to the parent slot before insertion.
  ///
  /// This turns `x^2+` into `x^2+` at the base instead of appending the
  /// operator to the exponent. An empty script slot stays in place, so
  /// `10^-3` keeps `-3` in the exponent.
  final bool breakOutOfScript;

  /// Whether typing a digit at the end of a non-empty superscript steps out.
  ///
  /// Off by default, so `x^23` stays a two-digit exponent. It is independent
  /// of [breakOutOfScript].
  final bool digitExitsSuperscript;

  /// Whether a two-character relation typed in one slot becomes one symbol.
  ///
  /// `>=`, `<=`, `!=` and `->` complete to `\ge`, `\le`, `\ne` and `\to`; `~` already canonicalizes to `\sim`. Never applies in
  /// text, raw-source or command mode.
  final bool completeRelations;

  /// Whether foreign clipboard payloads may be repaired before decoding.
  ///
  /// `MathPasteRepair.apply` fixes JSON-doubled backslashes, Arabic-Indic
  /// digits, Word's Unicode math and single-character `\text{}` runs, and
  /// balances braces after a strict decode failure. It never runs on typed
  /// input, and a payload that needs no repair is returned unchanged. On by
  /// default and in [calculator]; a host can turn it off to paste exotic
  /// LaTeX exactly as copied.
  final bool repairPaste;

  /// Whether a typed comma may become a decimal point when unambiguous.
  ///
  /// This is a separate, off-by-default policy from the display separator
  /// (`MathDecimalSeparator`): a comma is also the function-argument,
  /// coordinate and matrix separator, so it is never rewritten inside a
  /// parenthesised group, a function argument list, a matrix cell or a text
  /// body. It applies to typed input (hardware keys, IME and the virtual comma
  /// key) through `SmartInput.isUnambiguousDecimalComma`; pasted and
  /// programmatic LaTeX are never rewritten.
  final bool acceptDecimalComma;

  /// Whether Left/Right enters the top slot of a fraction instead of
  /// walking linearly through every slot.
  ///
  /// With this on, Right from before a fraction enters the numerator,
  /// Right out of the numerator skips the denominator and lands past the
  /// fraction, and Left into a fraction likewise goes up into the
  /// numerator; the denominator is skipped by horizontal movement and
  /// reached with Up/Down. Off (the default) is the linear walk through
  /// numerator then denominator of earlier versions. Only fraction slots
  /// are stacked this way; every other structure keeps the linear order.
  final bool leftRightIntoTopSlot;

  /// Whether the editor paints a thin space every three digits in the
  /// whole part of a number.
  ///
  /// Display only: the AST, public LaTeX and export stay ungrouped. A run
  /// with more than one decimal point or a space symbol is never grouped,
  /// and digits after the decimal point are left alone.
  final bool groupDigits;

  /// Whether Space in math mode escapes the current block like Tab.
  ///
  /// Applies only with a collapsed caret inside a nested slot: Space
  /// materializes any pending typed name and then jumps to the next
  /// placeholder or leaves the enclosing structure, exactly like Tab.
  /// At the root, in text mode and in raw-source editing Space keeps its
  /// existing meaning (a typed-name boundary in math mode, a real space
  /// in text).
  final bool spaceEscapesBlock;

  /// Whether a newly entered `\sum`/`\prod` lower limit is prefilled with
  /// `n=`.
  ///
  /// Applies to typed and inserted input only (command-mode commits, the
  /// `_` script rule and structure insertion), never to decoded LaTeX:
  /// `\sum` loaded from a document stays limit-free. The caret lands
  /// after the prefill so the host user types the start value.
  final bool prefillSumLowerLimit;

  /// Whether `cases` rows paint a comma between the value and condition
  /// cells.
  ///
  /// Display only in the lowering: the comma is never serialized, so a
  /// row's LaTeX is unchanged and toggling the option cannot alter a
  /// saved document.
  final bool visualCasesComma;

  /// Whether editing inside a matrix keeps a trailing empty placeholder
  /// row (and, outside `cases`, column) available.
  ///
  /// Typing in the last row or column appends one fresh empty row/column
  /// as part of the same undo step; moving the caret out of the matrix
  /// prunes trailing fully-empty rows/columns (the grid keeps at least
  /// one cell). `cases` grows and prunes rows only. The codec is
  /// untouched, so decode/encode round-trips stay lossless; growth and
  /// pruning are controller-level edits under this opt-in.
  final bool autoGrowMatrix;

  /// Maximum allowed construct nesting depth, or null for unlimited.
  ///
  /// Depth is measured by `documentDepth` (flat documents are depth 1).
  /// When set (the [calculator] preset uses 64), the controller rejects
  /// typed, pasted and structure-inserted edits that would exceed the
  /// limit, and `latex =` assignment throws a decode exception for
  /// over-deep input. This editing policy is separate from the codec’s
  /// source length and lexical nesting limits.
  final int? maxConstructDepth;

  /// Whether materializing a typed function name also opens an empty
  /// parenthesised argument group (small backlog, Desmos-style).
  ///
  /// Typing `sin` followed by a name boundary yields `\sin()` with the
  /// caret inside the parentheses. Off by default; on in [calculator].
  final bool autoParenthesizeFunctions;

  /// Whether `^`/`_` require a preceding operand (small backlog).
  ///
  /// When on, typing a script character at a slot start or right after
  /// an operator/relation/opening delimiter is a no-op instead of
  /// creating an empty-base script. Off by default; on in [calculator].
  final bool supSubsRequireOperand;

  /// Returns a copy with the named flags replaced.
  MathConstructPolicy copyWith({
    bool? allowChemistry,
    bool? allowRawLatexEditing,
    bool? allowTextNodes,
    bool? allowMatrices,
    bool? allowPiecewise,
    bool? allowCommandMode,
    bool? allowIntervalBrackets,
    bool? breakOutOfScript,
    bool? digitExitsSuperscript,
    bool? completeRelations,
    bool? repairPaste,
    bool? acceptDecimalComma,
    bool? leftRightIntoTopSlot,
    bool? groupDigits,
    bool? spaceEscapesBlock,
    bool? prefillSumLowerLimit,
    bool? visualCasesComma,
    bool? autoGrowMatrix,
    Object? maxConstructDepth = _unsetDepth,
    bool? autoParenthesizeFunctions,
    bool? supSubsRequireOperand,
  }) => MathConstructPolicy(
    allowChemistry: allowChemistry ?? this.allowChemistry,
    allowRawLatexEditing: allowRawLatexEditing ?? this.allowRawLatexEditing,
    allowTextNodes: allowTextNodes ?? this.allowTextNodes,
    allowMatrices: allowMatrices ?? this.allowMatrices,
    allowPiecewise: allowPiecewise ?? this.allowPiecewise,
    allowCommandMode: allowCommandMode ?? this.allowCommandMode,
    allowIntervalBrackets: allowIntervalBrackets ?? this.allowIntervalBrackets,
    breakOutOfScript: breakOutOfScript ?? this.breakOutOfScript,
    digitExitsSuperscript: digitExitsSuperscript ?? this.digitExitsSuperscript,
    completeRelations: completeRelations ?? this.completeRelations,
    repairPaste: repairPaste ?? this.repairPaste,
    acceptDecimalComma: acceptDecimalComma ?? this.acceptDecimalComma,
    leftRightIntoTopSlot: leftRightIntoTopSlot ?? this.leftRightIntoTopSlot,
    groupDigits: groupDigits ?? this.groupDigits,
    spaceEscapesBlock: spaceEscapesBlock ?? this.spaceEscapesBlock,
    prefillSumLowerLimit: prefillSumLowerLimit ?? this.prefillSumLowerLimit,
    visualCasesComma: visualCasesComma ?? this.visualCasesComma,
    autoGrowMatrix: autoGrowMatrix ?? this.autoGrowMatrix,
    maxConstructDepth: identical(maxConstructDepth, _unsetDepth)
        ? this.maxConstructDepth
        : maxConstructDepth as int?,
    autoParenthesizeFunctions:
        autoParenthesizeFunctions ?? this.autoParenthesizeFunctions,
    supSubsRequireOperand: supSubsRequireOperand ?? this.supSubsRequireOperand,
  );

  static const Object _unsetDepth = Object();

  /// Whether [environment] may be inserted under this policy.
  ///
  /// `cases` follows [allowPiecewise]; every other environment follows
  /// [allowMatrices].
  bool allowsMatrixEnvironment(String environment) =>
      environment == 'cases' ? allowPiecewise : allowMatrices;

  /// Whether [node] and every node in its child slots are allowed.
  ///
  /// Used by paste and template insertion so a rejected construct can never
  /// enter the document as part of a larger expression. Raw-LaTeX fallbacks
  /// are inspected textually because an unsupported construct such as
  /// `\ce{H2O(solid)}` decodes to [RawLatexNode], not to its structured node.
  bool allowsNode(MathNode node) {
    if (node is ChemistryNode && !allowChemistry) return false;
    if (node is TextNode && !allowTextNodes) return false;
    if (node is MatrixNode && !allowsMatrixEnvironment(node.environment)) {
      return false;
    }
    if (node is CommandBufferNode && !allowCommandMode) return false;
    if (node is RawLatexNode && !_allowsRawLatex(node.latex)) return false;
    for (final slot in node.slots) {
      for (final child in slot.children) {
        if (!allowsNode(child)) return false;
      }
    }
    return true;
  }

  /// Whether a raw-LaTeX fallback contains only constructs this policy allows.
  ///
  /// The decoder keeps unsupported chemistry, text and matrix/environment
  /// bodies as exact [RawLatexNode] sources. A construct policy must inspect
  /// those sources too, otherwise pasting an unsupported variant would bypass
  /// the corresponding flag.
  bool _allowsRawLatex(String latex) {
    if (!allowChemistry && _chemistryCommand.hasMatch(latex)) return false;
    if (!allowTextNodes && _textCommand.hasMatch(latex)) return false;
    if (!allowMatrices || !allowPiecewise) {
      for (final match in _environmentCommand.allMatches(latex)) {
        final environment = match.group(1);
        if (environment == null) continue;
        if (environment == 'cases') {
          if (!allowPiecewise) return false;
        } else if (!allowMatrices) {
          return false;
        }
      }
    }
    return true;
  }

  /// Whether the inline command [name] (without a leading backslash) is
  /// offered and may commit under this policy.
  ///
  /// Only construct-bearing names are filtered; ordinary symbols such as
  /// `\alpha`, `\frac` or `\sqrt` stay available.
  bool allowsCommandName(String name) {
    switch (name) {
      case 'text':
        return allowTextNodes;
      case 'ce':
        return allowChemistry;
      case 'cases':
        return allowPiecewise;
      case 'matrix':
      case 'pmatrix':
      case 'bmatrix':
      case 'vmatrix':
      case 'Vmatrix':
      case 'aligned':
        return allowMatrices;
      default:
        return true;
    }
  }

  // Whitespace and comments TeX skips between a command and its argument.
  static const String _gap = r'(?:\s|%[^\n]*(?:\n|$))*';
  static final RegExp _chemistryCommand = RegExp('\\\\ce$_gap\\{');
  static final RegExp _textCommand = RegExp(
    r'\\(?:text|textnormal|textbf|textit|texttt|textsf|textrm|textmd|textup|emph|mbox|hbox)'
    '$_gap\\{',
  );
  static final RegExp _environmentCommand = RegExp(
    '\\\\begin$_gap\\{([A-Za-z]+\\*?)\\}',
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathConstructPolicy &&
          other.allowChemistry == allowChemistry &&
          other.allowRawLatexEditing == allowRawLatexEditing &&
          other.allowTextNodes == allowTextNodes &&
          other.allowMatrices == allowMatrices &&
          other.allowPiecewise == allowPiecewise &&
          other.allowCommandMode == allowCommandMode &&
          other.allowIntervalBrackets == allowIntervalBrackets &&
          other.breakOutOfScript == breakOutOfScript &&
          other.digitExitsSuperscript == digitExitsSuperscript &&
          other.completeRelations == completeRelations &&
          other.repairPaste == repairPaste &&
          other.acceptDecimalComma == acceptDecimalComma &&
          other.leftRightIntoTopSlot == leftRightIntoTopSlot &&
          other.groupDigits == groupDigits &&
          other.spaceEscapesBlock == spaceEscapesBlock &&
          other.prefillSumLowerLimit == prefillSumLowerLimit &&
          other.visualCasesComma == visualCasesComma &&
          other.autoGrowMatrix == autoGrowMatrix &&
          other.maxConstructDepth == maxConstructDepth &&
          other.autoParenthesizeFunctions == autoParenthesizeFunctions &&
          other.supSubsRequireOperand == supSubsRequireOperand;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    allowChemistry,
    allowRawLatexEditing,
    allowTextNodes,
    allowMatrices,
    allowPiecewise,
    allowCommandMode,
    allowIntervalBrackets,
    breakOutOfScript,
    digitExitsSuperscript,
    completeRelations,
    repairPaste,
    acceptDecimalComma,
    leftRightIntoTopSlot,
    groupDigits,
    spaceEscapesBlock,
    prefillSumLowerLimit,
    visualCasesComma,
    autoGrowMatrix,
    maxConstructDepth,
    autoParenthesizeFunctions,
    supSubsRequireOperand,
  ]);

  @override
  String toString() =>
      'MathConstructPolicy('
      'allowChemistry: $allowChemistry, '
      'allowRawLatexEditing: $allowRawLatexEditing, '
      'allowTextNodes: $allowTextNodes, '
      'allowMatrices: $allowMatrices, '
      'allowPiecewise: $allowPiecewise, '
      'allowCommandMode: $allowCommandMode, '
      'allowIntervalBrackets: $allowIntervalBrackets, '
      'breakOutOfScript: $breakOutOfScript, '
      'digitExitsSuperscript: $digitExitsSuperscript, '
      'completeRelations: $completeRelations, '
      'repairPaste: $repairPaste, '
      'acceptDecimalComma: $acceptDecimalComma, '
      'leftRightIntoTopSlot: $leftRightIntoTopSlot, '
      'groupDigits: $groupDigits, '
      'spaceEscapesBlock: $spaceEscapesBlock, '
      'prefillSumLowerLimit: $prefillSumLowerLimit, '
      'visualCasesComma: $visualCasesComma, '
      'autoGrowMatrix: $autoGrowMatrix, '
      'maxConstructDepth: $maxConstructDepth, '
      'autoParenthesizeFunctions: $autoParenthesizeFunctions, '
      'supSubsRequireOperand: $supSubsRequireOperand)';
}
