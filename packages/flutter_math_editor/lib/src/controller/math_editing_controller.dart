/// The stateful bridge between input events and the immutable editor model.
library;

import 'package:flutter/foundation.dart' show setEquals, visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:math_editor_core/editor_internals.dart'
    show
        cancelCommand,
        CaretNavigation,
        documentDepth,
        EditorActions,
        MatrixEditing,
        isInTextBody,
        isOneLetter,
        leaveTextBody,
        SmartInput,
        startCommand,
        UndoStack;
import 'package:math_editor_core/math_editor_core.dart';

import '../foundation/math_clipboard.dart'
    show MathClipboard, SystemMathClipboard;
// DOCUMENTED ONE-WAY EDGE: the controller exposes spokenText; semantics never
// imports the controller.
import '../semantics/spoken_math.dart' show SpokenMath;

part 'controller_host_binding.dart';

/// Mirrors `TextEditingController` for a math field.
///
/// The controller owns a single [EditorState] as its source of truth. Structural
/// edits push an undo snapshot and notify [listeners]; caret and selection
/// changes take a separate [repaintNotifier] path so widgets repaint without
/// re-lowering the document. Field-owned view state (render
/// geometry, focus, per-field read-only and transient editing) lives on the
/// package-internal [ControllerHostBinding], so the controller itself stays a
/// model object. Vertical navigation asks the attached field for a
/// caret target; with no field attached it is a no-op.
final class MathEditingController extends ChangeNotifier {
  /// Prefix reserved for automatically derived default id namespaces.
  ///
  /// An explicit [idNamespace] that starts with this marker is escaped with
  /// [_explicitNamespacePrefix], so an explicit namespace can never equal a
  /// default one. No process-wide mutable counter is involved.
  static const String _defaultNamespacePrefix = '@default:';
  static const String _explicitNamespacePrefix = '@user:';

  /// Creates a controller, optionally initialized from [initialLatex].
  ///
  /// [ids] supplies node identities. When omitted, the controller creates a
  /// deterministic [NamespacedIdGenerator] whose namespace is [idNamespace] or
  /// a derivation of this controller's identity and its initial document:
  /// no clock seed and no process-wide counter are used, so two default
  /// controllers can never share ids. The initial document is
  /// decoded with that same generator so decoded and later-inserted nodes are
  /// disjoint. Invalid [initialLatex] throws a `LatexDecodeException`, and so
  /// does one nested deeper than the policy's `maxConstructDepth`: every later
  /// edit of such a document would be rejected.
  MathEditingController({
    String? initialLatex,
    IdGenerator? ids,
    String? idNamespace,
    CommandCatalogue? commandCatalogue,
    MathClipboard? clipboard,
    MathSymbolRegistry? symbolRegistry,
    this.constructPolicy = MathConstructPolicy.all,
  }) : commandCatalogue = commandCatalogue ?? defaultCommandCatalogue,
       symbolRegistry = symbolRegistry ?? MathSymbolRegistry.standard {
    final generator =
        ids ??
        NamespacedIdGenerator(_resolveNamespace(idNamespace, initialLatex));
    _ids = generator;
    // Every controller owns its clipboard; there is no process-wide
    // `systemMathClipboard` mirror shared between editors.
    _clipboard = clipboard ?? SystemMathClipboard();
    _nodes = MathNodeFactory(generator);
    _state = _initialState(initialLatex, generator);
  }

  /// Resolves the namespace for the default generator.
  ///
  /// Defaults always start with [_defaultNamespacePrefix] and mix the
  /// controller's identity with a stable hash of the initial document. An
  /// explicit namespace never collides: if it already uses the reserved
  /// prefix it is rewritten to [_explicitNamespacePrefix].
  String _resolveNamespace(String? explicit, String? latex) {
    if (explicit != null) {
      return explicit.startsWith(_defaultNamespacePrefix)
          ? '$_explicitNamespacePrefix$explicit'
          : explicit;
    }
    var hash = identityHashCode(this);
    final source = latex ?? '';
    for (var i = 0; i < source.length; i++) {
      hash = ((hash << 5) - hash + source.codeUnitAt(i)) & 0x3fffffff;
    }
    return '$_defaultNamespacePrefix$hash';
  }

  EditorState _initialState(String? latex, IdGenerator ids) {
    final document = latex == null || latex.isEmpty
        ? const MathDocument()
        : mathDocumentFromLatex(latex, ids: ids);
    _checkDepth(document);
    return EditorState(
      document: document,
      selection: MathSelection.collapsed(
        MathPosition(offset: document.root.length),
      ),
    );
  }

  late final IdGenerator _ids;
  final UndoStack _undo = UndoStack();

  /// The last conversion of a typed name, to take it back with one key.
  ({EditorState letters, EditorState result, String? boundary})?
  _lastConversion;

  /// The letters the person took back, by the id of the last one. Another
  /// letter makes another name.
  ({String runEndId, String? boundary})? _keptLetters;
  final ChangeNotifier _repaintNotifier = ChangeNotifier();

  late EditorState _state;
  int _documentRevision = 0;

  EditorState get _value => _state;

  set _value(EditorState next) {
    // A pending Paste may keep its requested caret through selection-only
    // moves, but not through any document change, including edit then undo.
    if (!identical(next.document, _state.document)) _documentRevision++;
    _state = next;
  }

  /// Whether [dispose] has run; clipboard completions check it after awaits.
  bool _disposed = false;

  /// Node ids the host marked as errors.
  ///
  /// Presentation state: it never changes the document, so setting it repaints
  /// the field and updates semantics instead of firing `onChanged`.
  Set<String> _errorNodeIds = const <String>{};

  /// The document the current error marks were set against.
  ///
  /// A later document mutation invalidates the marks, which
  /// [setErrorNodeIds]'s `clearOnEdit` option uses to clear them.
  MathDocument? _errorDocument;

  /// Whether [setErrorNodeIds] marks clear on the next document mutation.
  bool _clearErrorOnEdit = false;

  /// Factory for nodes whose ids come from this controller's generator.
  MathNodeFactory get nodes => _nodes;
  late final MathNodeFactory _nodes;

  bool _readOnly = false;

  /// Whether every document-mutating operation is a no-op.
  ///
  /// Caret movement, selection and clipboard reads still work. This is the one
  /// gate all input paths flow through: hardware shortcuts, typing, the IME,
  /// cut/paste, the virtual keyboard, command mode, matrix keys and undo/redo. Programmatic [latex]/[value] replacement is intentionally
  /// not gated so an app can still load content into a read-only field.
  /// Setting this to true cancels an active transient transaction and restores
  /// its exact baseline without adding history.
  bool get readOnly => _readOnly;

  set readOnly(bool value) {
    if (_readOnly == value) return;
    _readOnly = value;
    ControllerHostBinding.of(this)._cancelTransientIfReadOnly();
  }

  /// The effective gate for document mutations.
  ///
  /// Exactly `readOnly || focused field.readOnly`. A field that is
  /// not focused does not gate controller-level calls; its own input paths
  /// carry its read-only check instead of relying on a global fallback.
  bool get effectiveReadOnly =>
      ControllerHostBinding.of(this).effectiveReadOnly;

  /// The command catalogue used by inline command mode.
  ///
  /// Defaults to [defaultCommandCatalogue]; injecting one here (or through
  /// `MathField.commandCatalogue`) overrides the global default for this
  /// editor only.
  final CommandCatalogue commandCatalogue;

  /// The symbol identities used by typed-name conversion.
  ///
  /// Defaults to [MathSymbolRegistry.standard]. Inject an extended registry to
  /// add host function or symbol names without changing the shipped table.
  final MathSymbolRegistry symbolRegistry;

  /// The editable constructs this editor accepts from user input.
  ///
  /// Defaults to [MathConstructPolicy.all] (construct gates open; the
  /// input-semantics switches keep their on-by-default typing
  /// model — see the policy's constructor doc). Every input path checks
  /// this policy before it mutates the
  /// document; programmatic [latex] assignment is deliberately exempt so a
  /// loaded construct stays readable and deletable.
  ///
  /// Assignment replaces the policy without touching the document, so a host
  /// may tighten it after loading content. Set it before the field mounts, or
  /// pass it through `MathField.constructPolicy`, so the field also rebuilds
  /// its command-mode catalogue.
  MathConstructPolicy constructPolicy;

  /// The clipboard this editor writes to and pastes from.
  ///
  /// Injected through the constructor so every controller owns its own mirror.
  MathClipboard get clipboard => _clipboard;
  late final MathClipboard _clipboard;

  /// The id generator owned by this controller.
  ///
  /// Exposed so Flutter-side input helpers inject the *same* generator instead
  /// of falling back to a process-wide default.
  IdGenerator get ids => _ids;

  /// The complete current editor snapshot.
  ///
  /// Assigning a new state replaces both document and selection and notifies.
  EditorState get value => _value;

  set value(EditorState newState) {
    if (newState == _value) return;
    final documentChanged = newState.document != _value.document;
    // Only replacing the document starts a new undo baseline and
    // supersedes a transient transaction. Selection-only assignment preserves
    // both history and the active transaction.
    if (documentChanged) {
      ControllerHostBinding.of(this).supersedeTransientEdit();
      _undo.clear();
      _value = newState;
      _notifyAll();
      return;
    }
    // A selection-only assignment that leaves a matrix
    // must prune its placeholders exactly like _setSelectionOnly, or the
    // grown row/column would leak into the exported LaTeX forever (later
    // moves start outside, so no exit prune would ever fire again).
    if (constructPolicy.autoGrowMatrix &&
        !effectiveReadOnly &&
        !ControllerHostBinding.of(this).hasTransientEdit) {
      final pruned = _prunedOnExit(_value, newState);
      if (pruned != null) {
        _undo.push(_value, coalescible: false);
        _value = pruned;
        _notifyAll();
        return;
      }
    }
    _value = newState;
    _notifyAll();
  }

  /// The current immutable document.
  MathDocument get document => _value.document;

  /// The current caret or selection with raw [MathSelection.base] and
  /// [MathSelection.extent] endpoints.
  ///
  /// Setting this only takes the repaint path: listeners on
  /// [repaintNotifier] are notified, but document listeners are not. Assignment
  /// never normalizes the endpoints; consumers choose when to call
  /// [MathSelection.normalized].
  MathSelection get selection => _value.selection;

  set selection(MathSelection newSelection) {
    if (newSelection == _value.selection) return;
    _setSelectionOnly(newSelection);
  }

  /// Notifies on caret/selection changes and on structural edits.
  ///
  /// Widgets listen here to update the painted caret and selection without
  /// rebuilding the lowered box tree.
  Listenable get repaintNotifier => _repaintNotifier;

  /// The canonical LaTeX of the whole document.
  String get latex => _value.document.toLatex();

  /// The spoken form of the current document.
  ///
  /// Hosts can use this for a screen-reader label or a live announcement
  /// without constructing [SpokenMath] themselves. The caret's enclosing-slot
  /// context stays available through [SpokenMath.caretAnnouncement].
  String get spokenText => const SpokenMath().verbalize(document);

  /// The spoken text of the block (slot) containing the caret.
  ///
  /// Pure read with the default verbalizer, like [spokenText]: the caret
  /// and document are not touched. The `spokenMath` config (verbosity
  /// and pronunciations) on a `MathField` applies to the field's own
  /// semantics speak actions. Returns null for a stale caret.
  String? speakCurrentBlock() =>
      const SpokenMath().currentBlockText(document, selection.extent);

  /// The spoken text of the construct enclosing the caret.
  ///
  /// A caret in a numerator speaks the whole fraction. Pure read; returns
  /// null for a stale caret.
  String? speakParentBlock() =>
      const SpokenMath().parentBlockText(document, selection.extent);

  /// The spoken text of the selected nodes, or null when the selection is
  /// collapsed.
  ///
  /// Pure read: speaking a selection never moves it.
  String? speakSelection() =>
      const SpokenMath().selectionText(document, selection);

  /// Decodes [latex] into a new document and places the caret at the end.
  ///
  /// Throws `LatexDecodeException` on invalid input. Like a direct [value]
  /// assignment, a successful replacement is not an undoable edit. A failed
  /// decode leaves the current document and any transient transaction intact.
  set latex(String latex) {
    // Echoing the current canonical value back into the controller is
    // a no-op. Re-decoding it would mint new node ids and look like a different
    // document, wiping undo history even though nothing changed.
    if (latex == this.latex) return;
    // Decode before invalidating the transaction: a thrown LatexDecodeException
    // must not strand the transient document without its restore baseline.
    final document = latex.isEmpty
        ? const MathDocument()
        : _decodeOrText(latex);
    // Depth guard (small backlog): `latex =` is the decode entrypoint,
    // so an over-deep payload is rejected like a decode failure, before
    // any state is touched.
    _checkDepth(document);
    ControllerHostBinding.of(this).supersedeTransientEdit();
    _undo.clear();
    _value = EditorState(
      document: document,
      selection: MathSelection.collapsed(
        MathPosition(offset: document.root.length),
      ),
    );
    _notifyAll();
  }

  /// Throws when [document] is nested deeper than the policy allows.
  void _checkDepth(MathDocument document) {
    final maxDepth = constructPolicy.maxConstructDepth;
    if (maxDepth == null) return;
    final depth = documentDepth(document);
    if (depth <= maxDepth) return;
    throw LatexDecodeException(
      'Maximum construct depth $maxDepth exceeded (was $depth).',
      null,
    );
  }

  /// The canonical LaTeX of the nodes covered by the current selection.
  String get selectedLatex {
    final selected = EditorActions.selectedNodes(_value);
    if (selected.isEmpty) return '';
    return MathDocument(root: MathSlot(selected)).toLatex();
  }

  /// Copies [selectedLatex] to [clipboard] (this controller's by default).
  ///
  /// A collapsed selection is a no-op. The document is left unchanged.
  Future<void> copySelection({MathClipboard? clipboard}) async {
    final latex = selectedLatex;
    if (latex.isEmpty) return;
    await (clipboard ?? _clipboard).setPlainText(latex);
    ControllerHostBinding._bindings[this]?.onCopied?.call(latex);
  }

  /// Copies [selectedLatex] to [clipboard] and deletes the selection.
  ///
  /// The deletion is an undoable edit. A collapsed selection is a no-op.
  ///
  /// Document and selection are captured before the asynchronous clipboard
  /// write. If either changes while the write is in flight — or the
  /// controller is disposed — the deletion is cancelled rather than
  /// deleting whatever happens to be selected when the write lands; the
  /// captured text still reaches the clipboard.
  Future<void> cutSelection({MathClipboard? clipboard}) async {
    final captured = _value;
    final latex = selectedLatex;
    if (latex.isEmpty) return;
    await (clipboard ?? _clipboard).setPlainText(latex);
    ControllerHostBinding._bindings[this]?.onCopied?.call(latex);
    if (_disposed || _value != captured) return;
    // A cut is a separate undoable action, not part of a typing burst.
    _apply(EditorActions.deleteForward);
  }

  /// Why the most recent [paste]/[pasteAt] was rejected, if it was.
  ///
  /// Set when the paste preflight refuses oversized or over-nested input;
  /// cleared by the next accepted paste. Typing and caret moves do not
  /// clear it, so a host can keep showing the explanation until the user
  /// pastes something that works. Reading it never throws.
  InputLimitDiagnostic? get lastPasteDiagnostic => _lastPasteDiagnostic;

  InputLimitDiagnostic? _lastPasteDiagnostic;

  /// Records a rejected paste and repaints so a host listening for feedback
  /// (the example app's error banner, semantics) can surface it. The
  /// document, the selection and the undo history are left exactly as
  /// they were, and no `onChanged` fires.
  void _recordPasteRejection(InputLimitDiagnostic diagnostic) {
    _lastPasteDiagnostic = diagnostic;
    _repaintNotifier.notifyListeners();
  }

  /// Inserts [text] at the caret, decoding LaTeX or falling back to `\text{}`.
  ///
  /// Invalid LaTeX is inserted verbatim as a [TextNode].
  /// Oversized or over-nested input is rejected instead: nothing
  /// is inserted and [lastPasteDiagnostic] explains why.
  void paste(String text) => pasteAt(text);

  /// Inserts [text] at [at] (the caret when paste was requested) or the caret.
  ///
  /// Balanced plain parentheses are canonicalized to `\left…\right`, and
  /// calculator payloads are normalized first: Desmos LaTeX loses its
  /// control spaces and GeoGebra `label: value` rows lose their labels. The
  /// [constructPolicy] also gates the repair stage, which fixes common
  /// foreign shapes (doubled backslashes, Arabic-Indic digits, Word's Unicode
  /// math and single-character `\text{}` runs, unbalanced braces) before
  /// decoding. A multi-row GeoGebra payload inserts its first expression; an
  /// expression list host can call `MathPasteNormalizer.normalize` directly to
  /// distribute every row across fields.
  ///
  /// Kept on the controller so the input facade does not need to import an
  /// `input/` helper that would create a `controller ↔ input` cycle.
  ///
  /// Input limits are preflighted before anything else — before
  /// payload detection (which itself repairs and trial-decodes), before
  /// paren canonicalization, and before [at] is applied — so an oversized
  /// or over-nested paste is rejected with the document, the selection
  /// (including a not-yet-applied [at]) and the undo history untouched;
  /// [lastPasteDiagnostic] carries the recoverable reason. The normalized
  /// LaTeX is re-checked because conversion can expand the payload
  /// (`(` -> `\left(`, Unicode scripts -> `^{…}`). A limit rejection never
  /// falls back to inserting the raw text.
  void pasteAt(String text, {MathSelection? at}) {
    if (text.isEmpty) return;
    final rejection = MathPasteNormalizer.checkLimits(text);
    if (rejection != null) {
      _recordPasteRejection(rejection);
      return;
    }
    final target = at ?? selection;
    if (isInTextBody(document, target.extent.slotPath) &&
        !_mathMarkup.hasMatch(text)) {
      // Plain words pasted into `\text{…}` keep their spaces and punctuation
      // instead of being read as math.
      _lastPasteDiagnostic = null;
      if (at != null) selection = at;
      final characters = nodes.text(text).body.children;
      _apply((state) => EditorActions.insertNodes(state, characters));
      return;
    }
    var latex = MathPasteNormalizer.canonicalizePastedParens(text);
    if (MathPasteNormalizer.looksLikeCalculatorPayload(text)) {
      final normalized = MathPasteNormalizer.normalize(
        text,
        policy: constructPolicy,
      );
      final diagnostic = normalized.diagnostic;
      if (diagnostic != null) {
        _recordPasteRejection(diagnostic);
        return;
      }
      if (normalized.expressions.isNotEmpty) {
        latex = normalized.expressions.first;
      }
    }
    final expanded = MathPasteNormalizer.checkLimits(latex);
    if (expanded != null) {
      _recordPasteRejection(expanded);
      return;
    }
    _lastPasteDiagnostic = null;
    final before = _value;
    if (at != null) selection = at;
    try {
      insertLatex(latex);
    } on LatexDecodeException catch (error) {
      final diagnostic = error.limitDiagnostic;
      if (diagnostic != null) {
        // Unreachable given the preflights above (the codec limits are
        // looser); restore the pre-paste selection rather than falling
        // back to inserting the oversized text.
        selection = before.selection;
        _recordPasteRejection(diagnostic);
        return;
      }
      _pasteAsText(text);
    } catch (_) {
      // A decode bug must never crash the app.
      _pasteAsText(text);
    }
  }

  /// Markup that makes a payload pasted into `\text{…}` math, not words.
  static final RegExp _mathMarkup = RegExp(r'[\\^_]');

  /// Inserts [text] as a literal `\text{…}` fallback when the policy allows it.
  ///
  /// With [MathConstructPolicy.allowTextNodes] off the paste is a no-op rather
  /// than an unreadable block of symbols.
  void _pasteAsText(String text) {
    if (!constructPolicy.allowTextNodes) return;
    insertNode(nodes.text(text));
  }

  /// Decodes [latex], falling back to a literal text node only when decode
  /// fails for an *unexpected* reason.
  ///
  /// [LatexDecodeException] still propagates so callers can apply the normal
  /// invalid-paste fallback and so `latex=` keeps its documented
  /// contract. Any other error is a codec bug: publishing the source as text
  /// keeps the editor usable instead of crashing the app.
  MathDocument _decodeOrText(String latex) {
    try {
      return mathDocumentFromLatex(latex, ids: _ids);
    } on LatexDecodeException {
      rethrow;
    } catch (_) {
      return MathDocument(root: MathSlot(<MathNode>[nodes.text(latex)]));
    }
  }

  /// Whether an undo snapshot is available.
  bool get canUndo => _undo.canUndo;

  /// Whether a redo snapshot is available.
  bool get canRedo => _undo.canRedo;

  /// The exact number of undo snapshots currently held.
  ///
  /// Tests use this to assert that a structural edit starts a new group
  /// instead of coalescing with adjacent typing.
  @visibleForTesting
  int get undoDepth => _undo.undoDepth;

  /// Decodes [latex] and inserts its nodes at the caret in one undoable edit.
  ///
  /// The insert is a no-op when the decoded nodes contain a construct the
  /// current [constructPolicy] rejects, so a template or paste cannot smuggle
  /// rejected syntax into the document.
  void insertLatex(String latex) {
    if (latex.isEmpty) return;
    final inserted = _decodeOrText(latex).root.children;
    if (inserted.isEmpty) return;
    if (!inserted.every(constructPolicy.allowsNode)) return;
    _apply((state) => EditorActions.insertNodes(state, inserted));
  }

  /// Inserts a new symbol node holding [symbol].
  void insertSymbol(String symbol) => _apply(
    (state) => EditorActions.insertSymbol(state, symbol, ids: _ids),
    coalescible: true,
  );

  /// Inserts an already-constructed [node].
  ///
  /// Like [insertLatex] and [insertStructure], this is a no-op when the
  /// current [constructPolicy] rejects [node].
  void insertNode(MathNode node) {
    if (!constructPolicy.allowsNode(node)) return;
    _apply((state) => EditorActions.insertNode(state, node));
  }

  /// Inserts a structure and places the caret in its [slotIndex] slot.
  ///
  /// The insertion is a structural edit, so it always starts a new undo group. Used by virtual keys that create empty placeholders. D6b: a
  /// non-empty selection is moved into slot 0 of the new structure instead of
  /// being deleted; the caret lands after that content only when [slotIndex]
  /// is 0, otherwise at the start of the requested slot. A big operator's body
  /// is not one of its limit slots, so selected content follows the operator as
  /// siblings and its limits stay empty. A slotless node with a selection
  /// simply replaces it.
  void insertStructure(MathNode node, {int slotIndex = 0}) {
    if (!constructPolicy.allowsNode(node)) return;
    _applyMath((state) {
      final selected = EditorActions.selectedNodes(state);
      if (node is BigOpNode && selected.isNotEmpty) {
        final inserted = EditorActions.insertNode(state, node);
        return EditorActions.insertNodes(inserted, selected);
      }
      if (node.slots.isEmpty) return EditorActions.insertNode(state, node);
      final target = slotIndex >= 0 && slotIndex < node.slots.length
          ? slotIndex
          : 0;
      var content = selected.isEmpty
          ? node
          : node.withSlot(0, MathSlot(List<MathNode>.of(selected)));
      var caretOffset = selected.isEmpty || target != 0 ? 0 : selected.length;
      // A fresh summation/product structure gets its `n=` lower
      // prefill under the opt-in policy; the caret lands after it.
      if (selected.isEmpty &&
          target == 0 &&
          content is BigOpNode &&
          constructPolicy.prefillSumLowerLimit &&
          SmartInput.isSummationOperator(content.operator) &&
          (content.lower == null || content.lower!.isEmpty)) {
        final op = content;
        final prefill = SmartInput.summationLowerPrefill(_ids);
        content = BigOpNode(
          id: op.id,
          operator: op.operator,
          lower: prefill,
          upper: op.upper,
          limits: op.limits,
        );
        caretOffset = prefill.length;
      }
      final inserted = EditorActions.insertNode(state, content);
      return EditorState(
        document: inserted.document,
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[
              ...inserted.selection.extent.slotPath,
              SlotSegment(node.id, target),
            ],
            offset: caretOffset,
          ),
        ),
      );
    });
  }

  /// Inserts a calculator function call as one atomic undoable edit.
  ///
  /// Builds `\operatorname{name}` plus a `\left(…\right)` pair in ONE state
  /// transform, so a single undo restores the exact pre-tap document.
  /// A non-collapsed selection is wrapped inside the delimiters — before
  /// the separator when [binary] — and the caret lands right after the wrapped
  /// content; a collapsed caret leaves the first argument empty. Any open
  /// command buffer is cancelled and a pending typed name is materialized in the
  /// same edit, so the new call is always the only history entry.
  void insertCalculatorFunction(String name, {bool binary = false}) {
    _applyMath((state) {
      final materialized = _withTypedName(
        state,
        autoParenthesizeFunctions: constructPolicy.autoParenthesizeFunctions,
      );
      final base = cancelCommand(materialized);
      final selected = EditorActions.selectedNodes(base);
      final body = <MathNode>[...selected];
      if (binary) {
        body.add(nodes.symbol(',', kind: SymbolKind.punctuation));
      }
      final function = FunctionNode(id: _ids.next(), name: name);
      final delimiter = DelimiterNode(
        id: _ids.next(),
        left: '(',
        right: ')',
        body: MathSlot(body),
      );
      final inserted = EditorActions.insertNodes(base, <MathNode>[
        function,
        delimiter,
      ]);
      return EditorState(
        document: inserted.document,
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[
              ...inserted.selection.extent.slotPath,
              SlotSegment(delimiter.id, 0),
            ],
            offset: selected.isEmpty ? 0 : selected.length,
          ),
        ),
      );
    });
  }

  /// Inserts an empty fraction and puts the caret in the numerator.
  ///
  /// With a selection, the selected content becomes the numerator and the
  /// caret goes to the empty denominator, matching hardware `/`.
  void insertFraction() {
    if (!selection.isCollapsed) {
      wrapSelectionInFraction();
      return;
    }
    insertStructure(nodes.fraction());
  }

  /// Inserts an empty square root and puts the caret in the radicand.
  void insertRadical() => insertStructure(nodes.radical(MathSlot.empty));

  /// Inserts an empty script and puts the caret in its first slot.
  ///
  /// No literal `x` or `2` is ever inserted: the placeholder is the script's
  /// own empty slot, matching the hardware `^` / `_` rules.
  void insertScript({required bool superscript}) => applyEdit(
    SmartInput.applyScript(
      leaveTextBody(_value),
      superscript: superscript,
      ids: _ids,
      prefillSumLowerLimit: constructPolicy.prefillSumLowerLimit,
      supSubsRequireOperand: constructPolicy.supSubsRequireOperand,
    ),
  );

  /// Squares the preceding base (or the selection) as one undoable edit.
  ///
  /// A pending typed name materializes in the same edit, without its
  /// automatic argument pair: the square attaches to the name itself
  /// (`sin` becomes `\sin^2`). An already powered term is grouped first
  /// (`x^3` becomes `\left(x^3\right)^2`); a caret with no base — an empty
  /// field or right after an operator — instead inserts an editable
  /// placeholder base squared (`\left(\right)^2`, caret inside the empty
  /// base), never a bare stray `2`. The whole square is one undo step.
  void insertSquare() {
    _applyMath((state) {
      final materialized = _withTypedName(state);
      final base = cancelCommand(materialized);
      return SmartInput.square(base, ids: _ids);
    });
  }

  /// Wraps the selection in a new fraction and moves into its denominator.
  void wrapSelectionInFraction() =>
      _apply((state) => EditorActions.wrapInFraction(state, ids: _ids));

  /// Inserts a fresh matrix environment at the caret and enters its first cell.
  ///
  /// [rows] and [cols] default to 2×2; ids come from this controller's
  /// generator. The insertion is one undoable edit and is a no-op
  /// when [constructPolicy] rejects [environment].
  void insertMatrix(String environment, {int rows = 2, int cols = 2}) {
    if (!constructPolicy.allowsMatrixEnvironment(environment)) return;
    _applyMath(
      (state) =>
          MatrixEditing.insertMatrix(state, environment, rows, cols, ids: _ids),
    );
  }

  /// Adds a row to the matrix containing the caret (Ctrl+Enter).
  ///
  /// Explicit structural ops bypass placeholder growth: they produce exactly the grid the host asked for, with no
  /// auto-grown trailing row/column composed on top.
  void addMatrixRow() =>
      _apply(MatrixEditing.addRow, growMatrixPlaceholders: false);

  /// Removes the caret's row from its matrix.
  void removeMatrixRow() =>
      _apply(MatrixEditing.removeRow, growMatrixPlaceholders: false);

  /// Adds a column to the matrix containing the caret (Ctrl+,).
  void addMatrixColumn() =>
      _apply(MatrixEditing.addColumn, growMatrixPlaceholders: false);

  /// Removes the caret's column from its matrix.
  void removeMatrixColumn() =>
      _apply(MatrixEditing.removeColumn, growMatrixPlaceholders: false);

  /// Duplicates the caret's matrix row below it with fresh node ids.
  void duplicateMatrixRow() => _apply(
    (state) => MatrixEditing.duplicateRow(state, ids: _ids),
    growMatrixPlaceholders: false,
  );

  /// Duplicates the caret's matrix column to its right with fresh ids.
  void duplicateMatrixColumn() => _apply(
    (state) => MatrixEditing.duplicateColumn(state, ids: _ids),
    growMatrixPlaceholders: false,
  );

  /// Moves the caret to the start of the next matrix cell.
  ///
  /// Uses [MatrixEditing.nextCell]. This is caret navigation, so it does not
  /// push an undo snapshot and leaves `Tab`'s placeholder rule untouched.
  void nextMatrixCell() =>
      _setSelectionOnly(MatrixEditing.nextCell(_value).selection);

  /// Moves the caret to the start of the previous matrix cell.
  ///
  /// Uses [MatrixEditing.previousCell]. Like [nextMatrixCell], it is a pure
  /// caret move with no undo entry.
  void previousMatrixCell() =>
      _setSelectionOnly(MatrixEditing.previousCell(_value).selection);

  /// Smart Backspace: moves left, deleting plain characters.
  ///
  /// The virtual keyboard's Backspace key calls this method while hardware
  /// and IME paths call [smartBackspace]; both route through
  /// [SmartInput.backspace] so every input mode shares the rule. The method keeps its name because it remains the "delete before
  /// the caret" entry point for callers outside this package.
  void deleteBackward() => smartBackspace();

  /// Deletes the selection or the node after the caret (undoable).
  void deleteForward() =>
      _apply(EditorActions.deleteForward, coalescible: true);

  /// Deletes from the caret to the start of its slot (Ctrl+Backspace).
  void deleteToSlotStart() => _apply(EditorActions.deleteToSlotStart);

  /// Deletes from the caret to the end of its slot (Ctrl+Delete).
  void deleteToSlotEnd() => _apply(EditorActions.deleteToSlotEnd);

  /// Empties the document and resets the caret (undoable).
  void clear() => _apply(
    (state) => EditorState(
      document: const MathDocument(),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    ),
  );

  /// Moves the caret one step in [direction], optionally [extend]ing it.
  ///
  /// Left/right use pure core traversal. Up/down ask the attached field's
  /// [MathFieldGeometry] for a caret target. Returns whether the caret actually
  /// moved; a false result at the top/bottom edge is what a host expression
  /// list uses to move focus to another row.
  bool moveCursor(TraversalDirection direction, {bool extend = false}) {
    commitTypedName();
    final before = _value.selection;
    switch (direction) {
      case TraversalDirection.left:
        _setSelectionOnly(
          EditorActions.moveLeft(
            _value,
            extend: extend,
            intoTopSlot: constructPolicy.leftRightIntoTopSlot,
          ).selection,
        );
      case TraversalDirection.right:
        _setSelectionOnly(
          EditorActions.moveRight(
            _value,
            extend: extend,
            intoTopSlot: constructPolicy.leftRightIntoTopSlot,
          ).selection,
        );
      case TraversalDirection.up:
      case TraversalDirection.down:
        final target = ControllerHostBinding.of(this).resolveVerticalMove(
          _value.selection.extent,
          up: direction == TraversalDirection.up,
        );
        if (target == null) return false;
        _setSelectionOnly(
          extend
              ? MathSelection(base: _value.selection.base, extent: target)
              : MathSelection.collapsed(target),
        );
    }
    return _value.selection != before;
  }

  /// Moves the caret to the next empty slot in document order.
  void jumpToNextPlaceholder() {
    commitTypedName();
    _setSelectionOnly(EditorActions.jumpToNextPlaceholder(_value).selection);
  }

  /// Restores the most recently undone snapshot, if any.
  void undo() {
    if (effectiveReadOnly) return;
    final baseline = ControllerHostBinding.of(this).discardTransientEdit();
    final conversion = _lastConversion;
    final isConversion =
        conversion != null &&
        identical(conversion.result.document, _value.document);
    final restored = _undo.undo(_value);
    if (restored == null) {
      if (baseline != null) _notifyAll();
      return;
    }
    _value = restored;
    if (isConversion) _keepLetters(conversion.letters);
    _notifyAll();
  }

  /// Reapplies the most recently undone edit, if any.
  void redo() {
    if (effectiveReadOnly) return;
    final baseline = ControllerHostBinding.of(this).discardTransientEdit();
    final restored = _undo.redo(_value);
    if (restored == null) {
      if (baseline != null) _notifyAll();
      return;
    }
    _value = restored;
    _notifyAll();
  }

  /// Replaces the document and the caret with [next] as one undoable edit.
  ///
  /// Assigning [value] instead starts a new undo history. Every input path of
  /// the editor ends here. A [next] that only moves the caret takes the
  /// repaint path and pushes no undo snapshot. Committing or cancelling a command buffer
  /// always starts a new undo group, even when the caller passed
  /// `coalescible: true` for the surrounding typing.
  void applyEdit(EditorState next, {bool coalescible = false}) {
    if (effectiveReadOnly) return;
    // A smart result may have been computed from the transient draft. Cancel
    // first and ignore it rather than allowing that draft into history.
    if (ControllerHostBinding.of(this).discardTransientEdit() != null) {
      _notifyAll();
      return;
    }
    final before = _value;
    if (next == before) return;
    final adjusted = _afterEdit(before, next);
    if (_exceedsDepthLimit(adjusted)) return;
    if (adjusted.document == before.document) {
      _setSelectionOnly(adjusted.selection);
      return;
    }
    final endsCommand = _endsCommandBuffer(before, adjusted);
    _recordEdit(before, coalescible: coalescible && !endsCommand);
    _value = adjusted;
    _notifyAll();
  }

  /// Types one character, applying a structural rule when one matches.
  ///
  /// Structural characters (`/`, `^`, `_`, delimiters) are never coalesced
  /// with the typing around them. A smart result that only moves the
  /// caret is applied without an undo entry. A non-letter character is also a
  /// typed-name boundary, so the conversion and that character share
  /// one undo step. A space is never a math symbol: text mode
  /// inserts real spaces through `typeTextAware`; in math mode it only
  /// materializes a typed name.
  ///
  /// The calculator input semantics run in order: a completing relation
  /// sequence first (`>=` -> `\ge`), then script break-out for an operator or
  /// relation at the end of a non-empty script slot — and for a letter
  /// after a plain numeric or parenthesised script token, matching plain
  /// paste (`x^12y` types `x^{12}y`) — then the smart
  /// rules. [completeRelations] is false when the caller knows the character
  /// belongs to command mode.
  ///
  /// Inside a `\text{…}` body every character is literal text: the structural
  /// rules above would put math where LaTeX does not allow it.
  void typeCharacter(String character, {bool completeRelations = true}) {
    if (isOneLetter(character) &&
        !ControllerHostBinding.of(this).hasTransientEdit &&
        isInTextBody(document, selection.extent.slotPath)) {
      final characters = nodes.text(character).body.children;
      _apply(
        (state) => EditorActions.insertNodes(state, characters),
        coalescible: true,
      );
      return;
    }
    final before = _value;
    final opened =
        SmartInput.isTypedNameBoundary(character) &&
            !ControllerHostBinding.of(this).hasTransientEdit &&
            !_keepsLetters(before, boundary: character)
        ? SmartInput.openTypedStructure(
            before,
            character,
            ids: _ids,
            prefillSumLowerLimit: constructPolicy.prefillSumLowerLimit,
          )
        : null;
    if (opened != null) {
      applyEdit(opened);
      _rememberConversion(before, boundary: character);
      return;
    }
    if (character == ' ') {
      // Opt-in Space-as-Tab escapes the current block from a
      // collapsed caret inside a nested slot (smartTab also materializes
      // any pending typed name). Everywhere else Space keeps its meaning:
      // not a math symbol, only a typed-name boundary.
      if (constructPolicy.spaceEscapesBlock &&
          !ControllerHostBinding.of(this).hasTransientEdit &&
          _value.selection.isCollapsed &&
          _value.selection.extent.slotPath.isNotEmpty) {
        smartTab();
        return;
      }
      commitTypedName();
      return;
    }
    // An explicit `(` or script marker is the typed function's own opener:
    // materialize without the automatic pair so the character itself opens
    // the argument group (`sin(0)+1`, not `sin((0)+1)`) or scripts the
    // function (`sin^2`, `log_2(8)`) instead of landing inside a generated
    // empty pair. Every other boundary keeps the automatic pair.
    final opensTypedFunction =
        character == '(' || character == '^' || character == '_';
    final base = SmartInput.isTypedNameBoundary(character)
        ? _withTypedName(
            before,
            boundary: character,
            autoParenthesizeFunctions:
                constructPolicy.autoParenthesizeFunctions &&
                !opensTypedFunction,
          )
        : before;
    _typeAfterName(character, base, completeRelations: completeRelations);
    if (base != before) _rememberConversion(before, boundary: character);
  }

  /// Types [character] after [base], which is the value with a typed name
  /// before the caret already converted.
  void _typeAfterName(
    String character,
    EditorState base, {
    required bool completeRelations,
  }) {
    // Small backlog: supSubsRequireOperand refuses operand-less scripts
    // outright instead of falling through to a literal `^`/`_` symbol.
    // Any typed-name materialization above is still committed.
    if ((character == '^' || character == '_') &&
        constructPolicy.supSubsRequireOperand &&
        SmartInput.scriptOperandMissing(base)) {
      if (base != _value) applyEdit(base);
      return;
    }
    // A typed comma becomes the canonical decimal point only when the
    // host opted in and the caret makes it unambiguous. The AST stays `1.5`;
    // display and speech follow the field's separator separately.
    if (character == ',' &&
        constructPolicy.acceptDecimalComma &&
        !ControllerHostBinding.of(this).hasTransientEdit &&
        SmartInput.isUnambiguousDecimalComma(base)) {
      applyEdit(
        EditorActions.insertSymbol(base, '.', ids: _ids),
        coalescible: true,
      );
      return;
    }
    if (completeRelations &&
        constructPolicy.completeRelations &&
        !ControllerHostBinding.of(this).hasTransientEdit) {
      final completed = SmartInput.completeRelation(base, character, ids: _ids);
      if (completed != null) {
        // Join the typing run so one undo removes the completed symbol and
        // the characters it replaced.
        applyEdit(completed, coalescible: true);
        return;
      }
    }
    final brokenOut = constructPolicy.breakOutOfScript
        ? SmartInput.breakOutOfScript(
            base,
            character: character,
            digitExitsSuperscript: constructPolicy.digitExitsSuperscript,
          )
        : base;
    final next = SmartInput.applyCharacter(
      brokenOut,
      character,
      ids: _ids,
      policy: constructPolicy,
    );
    if (next != brokenOut) {
      applyEdit(next);
      return;
    }
    if (brokenOut != _value) {
      // The boundary character has no smart rule: one undo step covers the
      // conversion/break-out and the inserted character together.
      applyEdit(EditorActions.insertSymbol(brokenOut, character, ids: _ids));
      return;
    }
    insertSymbol(character);
  }

  /// Materializes the typed name immediately before the caret, if any.
  ///
  /// This is the single conversion entry point for typed input. It is called
  /// on a name boundary, on Enter and when the caret leaves the run. It never
  /// fires during a transient source session or in a read-only field.
  void commitTypedName() {
    if (effectiveReadOnly || ControllerHostBinding.of(this).hasTransientEdit) {
      return;
    }
    final before = _value;
    final next = _withTypedName(
      before,
      autoParenthesizeFunctions: constructPolicy.autoParenthesizeFunctions,
    );
    if (next == before) return;
    applyEdit(next);
    _rememberConversion(before);
  }

  /// [state] with the typed name before its caret converted, unless the person
  /// took those letters back.
  EditorState _withTypedName(
    EditorState state, {
    String? boundary,
    bool autoParenthesizeFunctions = false,
  }) => _keepsLetters(state, boundary: boundary)
      ? state
      : SmartInput.materializeTypedName(
          state,
          ids: _ids,
          registry: symbolRegistry,
          autoParenthesizeFunctions: autoParenthesizeFunctions,
        );

  /// Whether the letters before the caret stay letters after [boundary].
  ///
  /// Undo keeps them for good. Backspace also takes back the character after
  /// the name, which may have been the mistake, so there only the same
  /// character again keeps the letters.
  bool _keepsLetters(EditorState state, {String? boundary}) {
    final kept = _keptLetters;
    return kept != null &&
        kept.runEndId == SmartInput.typedRunEndId(state) &&
        (boundary == null ||
            kept.boundary == null ||
            kept.boundary == boundary);
  }

  /// Notes that the last edit turned the letters of [before] into a name.
  void _rememberConversion(EditorState before, {String? boundary}) {
    if (_value == before) return;
    _lastConversion = (letters: before, result: _value, boundary: boundary);
  }

  /// Opens an inline command buffer, the same state hardware `\` typing enters.
  ///
  /// Used by the virtual keyboard's Command key. A policy that
  /// disables command mode makes this a no-op.
  void beginCommand() {
    if (!constructPolicy.allowCommandMode) return;
    applyEdit(startCommand(_value, ids: _ids), coalescible: true);
  }

  /// Smart Backspace: move left, deleting plain characters.
  ///
  /// Right after a typed name became a function, a symbol or a structure, it
  /// brings the letters back instead, as [undo] does. The same character again
  /// then leaves them as letters, so `s·i·n` can still be typed.
  ///
  /// A structural change starts a new undo group.
  void smartBackspace() {
    final conversion = _lastConversion;
    if (conversion == null || !identical(conversion.result, _value)) {
      applyEdit(SmartInput.backspace(_value));
      return;
    }
    applyEdit(conversion.letters);
    _keepLetters(conversion.letters, boundary: conversion.boundary);
  }

  void _keepLetters(EditorState letters, {String? boundary}) {
    final runEndId = SmartInput.typedRunEndId(letters);
    if (runEndId == null || _value.document != letters.document) return;
    _keptLetters = (runEndId: runEndId, boundary: boundary);
  }

  /// Smart Tab: jumps to the next placeholder or exits one structure.
  ///
  /// Returns true when the caret moved; false means no placeholder or structural
  /// move remains and the caller should move focus to the next field.
  bool smartTab() {
    commitTypedName();
    final result = CaretNavigation.tabWithFocus(_value);
    if (result.state != _value) applyEdit(result.state);
    return !result.moveFocusToNextField;
  }

  @override
  void dispose() {
    _disposed = true;
    ControllerHostBinding.disposeFor(this);
    _repaintNotifier.dispose();
    super.dispose();
  }

  void _apply(
    EditorState Function(EditorState) action, {
    bool coalescible = false,
    bool growMatrixPlaceholders = true,
  }) {
    if (effectiveReadOnly) return;
    final baseline = ControllerHostBinding.of(this).discardTransientEdit();
    final before = _value;
    final after = _afterEdit(
      before,
      action(before),
      growPlaceholders: growMatrixPlaceholders,
    );
    if (_exceedsDepthLimit(after)) {
      if (baseline != null) _notifyAll();
      return;
    }
    if (after == before) {
      if (baseline != null) _notifyAll();
      return;
    }
    _recordEdit(before, coalescible: coalescible);
    _value = after;
    _notifyAll();
  }

  /// Applies a structural [action], leaving a `\text{…}` body first.
  ///
  /// The math keyboard does the same before a structure key, so an app button
  /// that calls the controller directly behaves like the key.
  void _applyMath(EditorState Function(EditorState) action) =>
      _apply((state) => action(leaveTextBody(state)));

  void _recordEdit(EditorState before, {required bool coalescible}) {
    // Replacing or deleting an explicit selection is a separate edit, even
    // when a typing run is still open. Undo must restore the exact selected
    // content and both raw endpoints rather than dropping the whole run.
    _undo.push(
      before,
      coalescible: coalescible && before.selection.isCollapsed,
    );
  }

  /// Whether [state] exceeds the policy's construct-depth limit.
  bool _exceedsDepthLimit(EditorState state) {
    final limit = constructPolicy.maxConstructDepth;
    return limit != null && documentDepth(state.document) > limit;
  }

  /// Applies the matrix placeholder policy to an edit result.
  ///
  /// Leaving a matrix prunes its trailing empty placeholder row/column;
  /// an edit that stays inside grows a fresh placeholder when the last
  /// row/column gained content. Both ride the same undo step as the edit
  /// that triggered them. A no-op unless the host opted in with
  /// [MathConstructPolicy.autoGrowMatrix].
  EditorState _afterEdit(
    EditorState before,
    EditorState after, {
    bool growPlaceholders = true,
  }) {
    if (!constructPolicy.autoGrowMatrix || effectiveReadOnly) return after;
    final pruned = _prunedOnExit(before, after);
    if (pruned != null) return pruned;
    if (growPlaceholders && after.document != before.document) {
      return MatrixEditing.ensurePlaceholders(after);
    }
    return after;
  }

  /// The [after] state with the exited matrix pruned, or null when the
  /// caret did not leave a matrix (or nothing prunes).
  EditorState? _prunedOnExit(EditorState before, EditorState after) {
    final inside = MatrixEditing.locate(before);
    if (inside == null) return null;
    final stillInside = after.selection.extent.slotPath.any(
      (segment) => segment.nodeId == inside.matrix.id,
    );
    if (stillInside) return null;
    final pruned = MatrixEditing.pruneMatrixById(after, inside.matrix.id);
    return pruned.document == after.document ? null : pruned;
  }

  /// True when [before] held an open command buffer that [after] removed.
  ///
  /// Both commit and cancel remove the buffer, and both are structural edits
  /// that must break the typing undo run.
  bool _endsCommandBuffer(EditorState before, EditorState after) =>
      _hasCommandBuffer(before.document) && !_hasCommandBuffer(after.document);

  bool _hasCommandBuffer(MathDocument document) {
    for (final node in document.root.children) {
      if (_nodeHasCommandBuffer(node)) return true;
    }
    return false;
  }

  bool _nodeHasCommandBuffer(MathNode node) {
    if (node is CommandBufferNode) return true;
    for (final slot in node.slots) {
      for (final child in slot.children) {
        if (_nodeHasCommandBuffer(child)) return true;
      }
    }
    return false;
  }

  /// The node ids the host currently marks as errors.
  Set<String> get errorNodeIds => _errorNodeIds;

  /// Replaces the set of node ids marked as errors.
  ///
  /// The field paints an error highlight under each node and announces the
  /// marked expressions. This does not change the document or fire
  /// `onChanged`; it schedules a repaint and the owning field writes the marks
  /// to its render box.
  ///
  /// The marks are cleared automatically on the next document mutation
  /// (typing, deleting, pasting, undo/redo, or a programmatic document
  /// replacement) when [clearOnEdit] is true, which is the default.
  /// Selection and caret changes never clear them. Pass false to keep the
  /// marks until the host replaces them.
  void setErrorNodeIds(Iterable<String> ids, {bool clearOnEdit = true}) {
    final next = Set<String>.unmodifiable(ids);
    if (setEquals(next, _errorNodeIds) && clearOnEdit == _clearErrorOnEdit) {
      return;
    }
    _errorNodeIds = next;
    _clearErrorOnEdit = clearOnEdit;
    _errorDocument = next.isEmpty ? null : _value.document;
    _repaintNotifier.notifyListeners();
  }

  /// Clears every error mark.
  void clearErrorNodeIds() => setErrorNodeIds(const <String>{});

  /// Drops `clearOnEdit` marks once the document no longer matches them.
  void _clearStaleErrorNodeIds() {
    final marked = _errorDocument;
    if (!_clearErrorOnEdit || marked == null) return;
    if (_value.document == marked) return;
    _errorNodeIds = const <String>{};
    _errorDocument = null;
    _clearErrorOnEdit = false;
  }

  void _setSelectionOnly(MathSelection selection) {
    if (selection == _value.selection) return;
    final before = _value;
    final next = EditorState(document: before.document, selection: selection);
    // A pure caret move out of a matrix prunes its placeholder
    // row/column; that document change is a real (undoable) edit, so it
    // takes the history path instead of the repaint-only path. Never
    // during a transient (raw-source) session: the draft is not history
    // and must not be pushed as an undo snapshot.
    final pruned =
        constructPolicy.autoGrowMatrix &&
            !effectiveReadOnly &&
            !ControllerHostBinding.of(this).hasTransientEdit
        ? _prunedOnExit(before, next)
        : null;
    if (pruned != null) {
      _undo.push(before, coalescible: false);
      _value = pruned;
      _notifyAll();
      return;
    }
    _value = next;
    _repaintNotifier.notifyListeners();
  }

  void _notifyAll() {
    _clearStaleErrorNodeIds();
    notifyListeners();
    _repaintNotifier.notifyListeners();
  }
}
