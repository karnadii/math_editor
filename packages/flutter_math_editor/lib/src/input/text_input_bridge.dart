/// Flutter `TextInputClient` bridge for a WYSIWYG math field.
///
/// A math field is not a flat text buffer, so the bridge mirrors the platform's
/// [TextEditingValue] as canonical LaTeX, as plain source during a raw-LaTeX
/// edit, or as the plain body of the active `\text{…}` node while the caret is
/// inside one (in any surrounding document). Each
/// [MathTextInputBridge.updateEditingValue] diffs the incoming text
/// against the last *stable* (non-composing) text and inserts only the net new
/// content into the controller. Intermediate IME candidates and dead-key
/// previews are never committed; the final composed text lands exactly once
/// when the composing range collapses. The one mid-composition edit that is
/// applied immediately is a pure deletion of already-committed text (a
/// Backspace reported while the IME still holds a composing range).
library;

import 'dart:async' show Timer;

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter/services.dart'
    show
        AutofillScope,
        DeltaTextInputClient,
        RawFloatingCursorPoint,
        Size,
        TextEditingDelta,
        TextEditingDeltaDeletion,
        TextEditingDeltaInsertion,
        TextEditingDeltaNonTextUpdate,
        TextEditingDeltaReplacement,
        TextEditingValue,
        TextInputAction,
        TextInputClient,
        TextRange,
        TextSelection;
// widgets.dart re-exports package:characters, the grapheme-cluster source.
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:math_editor_core/editor_internals.dart' show SmartInput;
import 'package:math_editor_core/math_editor_core.dart'
    show
        LatexCodec,
        LatexDecodeException,
        MathDocument,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        RawLatexNode,
        SlotSegment,
        SymbolKind,
        SymbolNode,
        TextNode,
        escapeLatexText;

import '../controller/math_editing_controller.dart'
    show ControllerHostBinding, MathEditingController;
import 'effective_keyboard_type.dart' show caretIsInTextMode;
import 'raw_latex_editing.dart'
    show RawLatexEditSession, RawLatexSourceBuffer, RawLatexSourceSelection;
import 'text_mode_input.dart' show TextModeEditingX, insertTextCharacter;

/// Connects the platform text-input protocol to a [MathEditingController].
///
/// Committed platform text is always inserted *literally*: a single grapheme
/// takes the same smart-input path as the matching hardware key, while a
/// longer run (voice input, autocorrect, a suggestion strip, an emoji panel or
/// an IME composition) becomes plain literal characters that are never parsed
/// as LaTeX. Clipboard semantics live in [MathEditingController]; paste goes
/// through `controller.pasteAt` and never reaches this bridge.
class MathTextInputBridge with TextInputClient, DeltaTextInputClient {
  /// Creates a bridge for [controller].
  ///
  /// [onSubmit] is called from [performAction] when the platform reports a
  /// submit action. The bridge does not own the connection; the `MathField`
  /// that created it attaches and detaches the `TextInputConnection`.
  ///
  /// While [rawSession] returns a live session, the platform mirror contains
  /// only that session's source and [onRawCommit] handles input actions instead
  /// of [onSubmit].
  MathTextInputBridge({
    required MathEditingController controller,
    VoidCallback? onSubmit,
    bool Function(String character)? onCommittedCharacter,
    bool Function()? onBackspace,
    VoidCallback? onMirrorResync,
    void Function(String text)? onPaste,
    RawLatexEditSession? Function()? rawSession,
    VoidCallback? onRawCommit,
  }) : _controller = controller,
       // The private field is fed by a public named parameter, so an
       // initializing formal cannot express this assignment.
       // ignore: prefer_initializing_formals
       _onSubmit = onSubmit,
       // A private field fed by a public named parameter cannot use an
       // initializing formal here (mirrors `_onSubmit` above).
       // ignore: prefer_initializing_formals
       _onCommittedCharacter = onCommittedCharacter,
       // A private field fed by a public named parameter cannot use an
       // initializing formal here (mirrors `_onSubmit` above).
       // ignore: prefer_initializing_formals
       _onBackspace = onBackspace,
       // A private field fed by a public named parameter cannot use an
       // initializing formal here (mirrors the fields above).
       // ignore: prefer_initializing_formals
       _onMirrorResync = onMirrorResync,
       // A private field fed by a public named parameter cannot use an
       // initializing formal here (mirrors the fields above).
       // ignore: prefer_initializing_formals
       _onPaste = onPaste,
       // Private fields fed by public named parameters cannot use
       // initializing formals (mirrors `_onSubmit` above).
       // ignore: prefer_initializing_formals
       _rawSession = rawSession,
       // ignore: prefer_initializing_formals
       _onRawCommit = onRawCommit,
       _stableText = controller.latex;

  final MathEditingController _controller;
  final VoidCallback? _onSubmit;

  /// Returns the field's live raw-source session, when one is active.
  final RawLatexEditSession? Function()? _rawSession;

  /// Commits the live raw-source session without submitting the field.
  final VoidCallback? _onRawCommit;

  /// Asks the field to re-send the authoritative mirror when the platform's
  /// value was ignored or rewritten (for example a soft Space in math mode).
  final VoidCallback? _onMirrorResync;

  /// Receives text pasted natively through the platform `<input>` on web.
  final void Function(String text)? _onPaste;

  static const Duration _kNativePasteWindow = Duration(milliseconds: 100);
  bool _nativePasteArmed = false;
  Timer? _nativePasteTimer;

  /// Arms the next platform text delta to be routed through [_onPaste].
  ///
  /// Used on web when the browser's native paste shortcut (`Cmd+V` / `Ctrl+V`)
  /// is allowed through to the DOM `<input>` instead of calling
  /// `Clipboard.getData`.
  void armNativePaste() {
    _nativePasteArmed = true;
    _nativePasteTimer?.cancel();
    _nativePasteTimer = Timer(_kNativePasteWindow, _disarmNativePaste);
  }

  void _disarmNativePaste() {
    _nativePasteTimer?.cancel();
    _nativePasteTimer = null;
    _nativePasteArmed = false;
  }

  /// Gives a single committed character to inline command mode first.
  ///
  /// When it returns true the character was consumed (e.g. `\` opened a
  /// buffer), so the normal smart-insertion path must not run.
  final bool Function(String character)? _onCommittedCharacter;

  /// Gives an end-anchored platform deletion (soft Backspace) to inline
  /// command mode first so it trims the active buffer instead of cancelling it
  /// through `smartBackspace`.
  final bool Function()? _onBackspace;

  /// The last non-composing text the platform reported, used as diff baseline.
  String _stableText;

  /// The composing range currently reported by the platform, if any.
  TextRange _composing = TextRange.empty;

  /// The authoritative platform mirror of the controller's current state.
  ///
  /// Whole-document mode exposes canonical LaTeX with the caret at its end.
  /// Raw-source mode exposes only the source buffer, its grapheme-mapped UTF-16
  /// selection and any active composing range. Text mode (the selection lies
  /// inside one `\text{…}` body, in any surrounding document) exposes only
  /// that body's plain unescaped text with the real selection mapped onto it.
  @override
  TextEditingValue get currentTextEditingValue {
    final raw = _activeRawSession();
    if (raw != null) {
      final source = raw.sourceIn(_controller.value);
      if (source != null) {
        final length = source.characters.length;
        final selection =
            raw.sourceSelectionIn(_controller.value) ??
            RawLatexSourceSelection(base: length, extent: length);
        return TextEditingValue(
          text: source,
          selection: selection.toTextSelection(source),
          composing: _composingForSource(source),
        );
      }
    }
    final scope = _activeTextScope();
    if (scope != null) {
      final buffer = RawLatexSourceBuffer(scope.text);
      int toUtf16(int slotOffset) =>
          buffer.graphemeOffsetToUtf16(scope.graphemeAtSlot(slotOffset)) ??
          scope.text.length;
      final selection = _controller.selection;
      return TextEditingValue(
        text: scope.text,
        selection: TextSelection(
          baseOffset: toUtf16(selection.base.offset),
          extentOffset: toUtf16(selection.extent.offset),
        ),
        composing: _composingForSource(scope.text),
      );
    }
    final text = _controller.latex;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// Identity of the mirror scope the platform buffer currently represents:
  /// the raw node id in raw mode, the text-body path in text mode, or null
  /// for the whole-document math mirror. The input connection compares this
  /// across caret moves so crossing a `\text{}` boundary (including between
  /// two different text nodes) re-sends the mirror.
  String? get textMirrorScopeKey {
    final raw = _activeRawSession();
    if (raw != null) return 'raw:${raw.nodeId}';
    final scope = _activeTextScope();
    if (scope == null) return null;
    return 'text:${scope.path.map((s) => '${s.nodeId}:${s.slotIndex}').join('/')}';
  }

  /// The active `\text{…}` body scope, when both selection ends address the
  /// same text body directly and that body is plain text symbols only.
  _ScopedText? _activeTextScope() {
    final selection = _controller.selection;
    if (!_sameSlotPath(selection.base.slotPath, selection.extent.slotPath)) {
      return null;
    }
    final path = selection.base.slotPath;
    if (path.isEmpty) return null;
    var slot = _controller.document.root;
    TextNode? textNode;
    for (var i = 0; i < path.length; i++) {
      final segment = path[i];
      final index = slot.children.indexWhere(
        (node) => node.id == segment.nodeId,
      );
      if (index < 0) return null;
      final owner = slot.children[index];
      if (i == path.length - 1) {
        if (owner is! TextNode || segment.slotIndex != 0) return null;
        textNode = owner;
      } else {
        if (segment.slotIndex < 0 || segment.slotIndex >= owner.slots.length) {
          return null;
        }
        slot = owner.slots[segment.slotIndex];
      }
    }
    final body = textNode!.body;
    bool inRange(int offset) => offset >= 0 && offset <= body.length;
    if (!inRange(selection.base.offset) || !inRange(selection.extent.offset)) {
      return null;
    }
    final starts = <int>[0];
    final text = StringBuffer();
    for (final child in body.children) {
      // The codec keeps some body graphemes (non-ASCII, emoji) as raw nodes;
      // their verbatim source is the plain text. Any other structured child
      // has no plain-body form, so the scope falls back to the math mirror.
      final String piece;
      if (child is SymbolNode && child.kind == SymbolKind.text) {
        piece = child.value;
      } else if (child is RawLatexNode) {
        piece = child.latex;
      } else {
        return null;
      }
      text.write(piece);
      starts.add(starts.last + piece.characters.length);
    }
    return _ScopedText(
      path: List<SlotSegment>.unmodifiable(path),
      text: text.toString(),
      starts: starts,
    );
  }

  static bool _sameSlotPath(List<SlotSegment> a, List<SlotSegment> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Converts a UTF-16 offset in [text] to a grapheme offset, rejecting
  /// offsets that split a grapheme cluster.
  static int? _graphemeOffset(String text, int utf16Offset) =>
      RawLatexSourceBuffer(text).utf16OffsetToGrapheme(utf16Offset);

  /// Applies a platform selection (UTF-16 offsets into [scope.text]) to the
  /// controller. Returns false when either end cannot be mapped exactly.
  bool _applyScopedSelection(_ScopedText scope, TextSelection selection) {
    final base = _graphemeOffset(scope.text, selection.baseOffset);
    final extent = _graphemeOffset(scope.text, selection.extentOffset);
    if (base == null || extent == null) return false;
    final baseSlot = scope.slotAtGrapheme(base);
    final extentSlot = scope.slotAtGrapheme(extent);
    if (baseSlot == null || extentSlot == null) return false;
    _controller.selection = MathSelection(
      base: MathPosition(slotPath: scope.path, offset: baseSlot),
      extent: MathPosition(slotPath: scope.path, offset: extentSlot),
    );
    return true;
  }

  TextRange _composingForSource(String source) {
    if (!_composing.isValid) return TextRange.empty;
    final length = source.length;
    return TextRange(
      start: _composing.start.clamp(0, length),
      end: _composing.end.clamp(0, length),
    );
  }

  RawLatexEditSession? _activeRawSession() {
    final session = _rawSession?.call();
    if (session == null ||
        !ControllerHostBinding.of(_controller).hasTransientEdit ||
        !session.isValid(_controller.value)) {
      return null;
    }
    return session;
  }

  @override
  AutofillScope? get currentAutofillScope => null;

  /// Whether the caret is inside a `\text{}` body, where IME suggestions and
  /// glide typing are useful.
  bool get caretInTextMode =>
      caretIsInTextMode(_controller.document, _controller.selection.extent);

  /// The composing range currently in effect, or [TextRange.empty].
  TextRange get composing => _composing;

  /// Applies a text update reported by the platform.
  ///
  /// While [TextEditingValue.composing] is non-empty the update is a preview
  /// (an IME candidate or a dead-key combination) and is ignored, unless it
  /// purely deletes already-committed text (a Backspace reported
  /// mid-composition). When the range is empty the delta against the
  /// last stable text is applied: a replacement first deletes the run the
  /// platform replaced, then the new text is inserted literally as
  /// individual graphemes.
  @override
  void updateEditingValue(TextEditingValue value) {
    if (_nativePasteArmed) {
      final delta = _platformDelta(_stableText, value.text);
      if (delta.inserted.isEmpty && delta.deleted.isEmpty) return;
      _disarmNativePaste();
      if (delta.inserted.isNotEmpty) _onPaste?.call(delta.inserted);
      _onMirrorResync?.call();
      return;
    }
    final raw = _activeRawSession();
    if (raw != null) {
      _updateRawEditingValue(value, raw);
      return;
    }
    // Text mode: the platform buffer holds only the active `\text{…}` body,
    // so diffs and selections map onto that body directly — no LaTeX
    // escaping, in any surrounding document.
    final scope = _activeTextScope();
    if (scope != null) {
      _updateScopedTextValue(value, scope);
      return;
    }
    final isComposing = value.composing.isValid && !value.composing.isCollapsed;
    // A composing update whose only change from the stable baseline
    // is a deletion is a real Backspace, not a preview (Gboard keeps a
    // composing range over the word after a dead-key/long-press commit, so
    // every backspace arrived as composing and was swallowed — `é` became
    // undeletable on device). Fall through and apply it; preview insertions
    // and replacements are still ignored until the range collapses.
    if (isComposing && !_deletesCommittedText(value.text)) {
      updateCompositionInfo(value.composing);
      return;
    }

    // `_stableText` is always the exact value last exchanged with the
    // platform — sent by `setEditingState` (syncPlatformState) or received
    // here. Hardware typing never inflates it, so every delta is computed
    // against the platform's own buffer, never against a local mirror.
    final previous = _stableText;
    // A selection-only or unchanged update after a programmatic edit
    // must not be diffed against an inflated mirror and delete a character.
    if (value.text != previous && value.text == currentTextEditingValue.text) {
      _stableText = value.text;
      updateCompositionInfo(TextRange.empty);
      return;
    }
    final delta = _platformDelta(previous, value.text);
    _stableText = value.text;
    updateCompositionInfo(TextRange.empty);

    // The platform offset is `delta.prefix` graphemes into the
    // previous LaTeX mirror. A single `\text{…}` document can map those
    // offsets exactly, but only through the *escaped* body: the encoder
    // writes a space as `\ ` (two graphemes), `%` as `\%`, and so on. Build
    // the real per-child boundaries and require the offset to land exactly
    // on one of them; never clamp to a wrong slot.
    final mirrorMap = _mirrorTextMap(previous);
    final startBody = delta.prefix - _kTextPrefixGraphemes;
    final endBody = startBody + delta.deleted.characters.length;
    final startSlot = mirrorMap?.slotAt(startBody);
    final endSlot = delta.deleted.isEmpty
        ? startSlot
        : mirrorMap?.slotAt(endBody);
    // A deleted range that crosses an encoder separator is not a real text
    // range, so it is not mappable either.
    ({List<SlotSegment> path, int start, int end})? mapped;
    if (mirrorMap != null &&
        startSlot != null &&
        endSlot != null &&
        !mirrorMap.hasSeparator(startBody, endBody)) {
      mapped = (path: mirrorMap.path, start: startSlot, end: endSlot);
    }
    // With no exact mapping, *any* edit that leaves trailing text
    // after the changed run (insert, delete or replace) has an unknown AST
    // position. Ignore it and let the re-sync restore the authoritative
    // mirror. End-anchored edits (suffix == 0) keep the normal typing /
    // Backspace behaviour.
    final unMappable = delta.suffix > 0;
    // A mapped edit targets a text-node body even when the caret was still
    // at the document root (the platform caret lives at the mirror end), so
    // inserted graphemes must stay in that text node rather than becoming a
    // nested `\text{…}`.
    final inText =
        mapped != null ||
        caretIsInTextMode(_controller.document, _controller.selection.extent);

    if (delta.deleted.isNotEmpty && delta.inserted.isEmpty) {
      // A pure platform deletion is only a Backspace when it is
      // end-anchored. A single `\text{…}` document maps the platform offset
      // onto the text slot, so delete exactly that range. Any other
      // mid-mirror deletion with trailing text is unmappable and is ignored
      // (the re-sync below restores the authoritative mirror).
      if (mapped != null) {
        _controller.selection = MathSelection(
          base: MathPosition(slotPath: mapped.path, offset: mapped.start),
          extent: MathPosition(slotPath: mapped.path, offset: mapped.end),
        );
        _controller.deleteForward();
      } else if (!unMappable) {
        if (!(_onBackspace?.call() ?? false)) {
          _controller.smartBackspace();
        }
      }
    } else if (unMappable && mapped == null) {
      // Safe behaviour: do not corrupt the document with an edit we cannot
      // place. The re-sync below restores the authoritative mirror.
    } else {
      if (delta.deleted.isNotEmpty) {
        if (mapped != null) {
          _controller.selection = MathSelection(
            base: MathPosition(slotPath: mapped.path, offset: mapped.start),
            extent: MathPosition(slotPath: mapped.path, offset: mapped.end),
          );
          _controller.deleteForward();
        } else {
          // End-anchored replacement (suffix == 0): the AST caret is at the
          // end of the mirror, so delete backwards from it.
          for (var i = 0; i < delta.deleted.characters.length; i++) {
            _controller.applyEdit(SmartInput.backspace(_controller.value));
          }
        }
      }
      if (delta.inserted.isNotEmpty) {
        if (mapped != null && delta.deleted.isEmpty) {
          _controller.selection = MathSelection.collapsed(
            MathPosition(slotPath: mapped.path, offset: mapped.start),
          );
        }
        _insertCommitted(
          delta.inserted,
          inText: inText,
          // Only a lone committed grapheme takes the hardware smart path;
          // every other commit is literal, composing or not (no LaTeX parse).
          smart: delta.deleted.isEmpty && delta.inserted.characters.length == 1,
        );
      }
    }
    // When the platform's value was ignored or transformed, its buffer still
    // holds the old text. Re-send the authoritative mirror so the next delta
    // is computed against the document the editor actually shows. When the controller changed, `_handleEdit` has already done
    // this; the second call is harmless.
    // A consumed composing deletion also re-sends the mirror: the platform
    // composition is over, and the authoritative value clears it.
    if (isComposing || value.text != currentTextEditingValue.text) {
      _onMirrorResync?.call();
    }
  }

  /// Applies a platform update against the active `\text{…}` body mirror.
  ///
  /// The baseline [_stableText] must be the scope text last mirrored to the
  /// platform; a stale baseline (a programmatic edit not yet mirrored) is
  /// never diffed against, exactly as in raw mode. Composing previews are
  /// deferred, but a pure deletion of committed body text applies at once. Offsets must land on body-child boundaries; anything else is
  /// dropped and the authoritative mirror is re-sent.
  void _updateScopedTextValue(TextEditingValue value, _ScopedText scope) {
    final isComposing = value.composing.isValid && !value.composing.isCollapsed;
    final previous = _stableText;
    // An echo of the authoritative body after a programmatic edit
    // only re-baselines the diff.
    if (value.text != previous && value.text == scope.text) {
      _stableText = value.text;
      updateCompositionInfo(TextRange.empty);
      return;
    }
    if (previous != scope.text) {
      _onMirrorResync?.call();
      return;
    }
    if (isComposing && !_deletesCommittedText(value.text)) {
      updateCompositionInfo(value.composing);
      return;
    }
    if (value.text == previous) {
      _composing = TextRange.empty;
      if (!_applyScopedSelection(scope, value.selection)) {
        _onMirrorResync?.call();
      }
      return;
    }
    final delta = _platformDelta(previous, value.text);
    final startSlot = scope.slotAtGrapheme(delta.prefix);
    final endSlot = scope.slotAtGrapheme(
      delta.prefix + delta.deleted.characters.length,
    );
    if (startSlot == null || endSlot == null) {
      _composing = TextRange.empty;
      _stableText = scope.text;
      _onMirrorResync?.call();
      return;
    }
    if (delta.deleted.isNotEmpty) {
      _controller.selection = MathSelection(
        base: MathPosition(slotPath: scope.path, offset: startSlot),
        extent: MathPosition(slotPath: scope.path, offset: endSlot),
      );
      _controller.deleteForward();
    } else {
      _controller.selection = MathSelection.collapsed(
        MathPosition(slotPath: scope.path, offset: startSlot),
      );
    }
    if (delta.inserted.isNotEmpty) {
      _insertCommitted(
        delta.inserted,
        inText: true,
        smart:
            !_isApplyingLiteralValue &&
            delta.deleted.isEmpty &&
            delta.inserted.characters.length == 1,
      );
    }
    _composing = TextRange.empty;
    _stableText = currentTextEditingValue.text;
    if (isComposing || value.text != currentTextEditingValue.text) {
      _onMirrorResync?.call();
    }
  }

  /// Applies granular [TextEditingDelta]s from a delta-model platform.
  ///
  /// Each delta carries exact UTF-16 ranges into the platform buffer, so
  /// edits land at the reported offset even when the inserted or deleted
  /// text is ambiguous in a whole-value diff (an `a` inserted into `aaa`).
  /// Composing insertion/replacement previews are deferred in every mode; a
  /// deletion delta is a committed deletion and applies at once.
  /// Returns false from a per-delta helper when the delta was dropped or a
  /// composing deletion landed, both of which re-send the authoritative
  /// mirror once after the batch.
  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> textEditingDeltas) {
    if (_nativePasteArmed) {
      for (final delta in textEditingDeltas) {
        switch (delta) {
          case TextEditingDeltaNonTextUpdate():
            continue;
          case TextEditingDeltaInsertion(:final textInserted):
            _disarmNativePaste();
            if (textInserted.isNotEmpty) _onPaste?.call(textInserted);
            _onMirrorResync?.call();
            return;
          case TextEditingDeltaReplacement(:final replacementText):
            _disarmNativePaste();
            if (replacementText.isNotEmpty) _onPaste?.call(replacementText);
            _onMirrorResync?.call();
            return;
          case TextEditingDeltaDeletion():
            _disarmNativePaste();
            _onMirrorResync?.call();
            return;
        }
      }
      return;
    }
    var needsResync = false;
    for (final delta in textEditingDeltas) {
      final raw = _activeRawSession();
      final bool applied;
      if (raw != null) {
        applied = _applyRawDelta(delta, raw);
      } else {
        final scope = _activeTextScope();
        applied = scope != null
            ? _applyScopedDelta(delta, scope)
            : _applyMathDelta(delta);
      }
      if (!applied) needsResync = true;
    }
    if (needsResync) _onMirrorResync?.call();
  }

  static bool _isComposingDelta(TextEditingDelta delta) =>
      delta.composing.isValid && !delta.composing.isCollapsed;

  /// The platform text after [delta], used to keep the math-mode diff
  /// baseline aligned with the platform's own buffer progression.
  static String _deltaNewText(TextEditingDelta delta) => delta
      .apply(
        TextEditingValue(
          text: delta.oldText,
          selection: delta.selection,
          composing: delta.composing,
        ),
      )
      .text;

  /// Deletes [count] graphemes in math/command mode: the command buffer
  /// first (`_onBackspace`), then `smartBackspace`.
  void _deleteMathGraphemes(int count) {
    for (var i = 0; i < count; i++) {
      if (!(_onBackspace?.call() ?? false)) {
        _controller.smartBackspace();
      }
    }
  }

  bool _applyMathDelta(TextEditingDelta delta) {
    if (_controller.effectiveReadOnly &&
        delta is! TextEditingDeltaNonTextUpdate) {
      return false;
    }
    final composingNow = _isComposingDelta(delta);
    switch (delta) {
      case TextEditingDeltaNonTextUpdate():
        updateCompositionInfo(delta.composing);
        return true;
      case TextEditingDeltaInsertion(:final textInserted):
        if (composingNow) {
          updateCompositionInfo(delta.composing);
          return true;
        }
        _insertCommitted(
          textInserted,
          inText: false,
          smart: textInserted.characters.length == 1,
        );
        _composing = TextRange.empty;
        _stableText = _deltaNewText(delta);
        return true;
      case TextEditingDeltaDeletion(:final deletedRange):
        if (!deletedRange.isValid || deletedRange.end != delta.oldText.length) {
          return false;
        }
        _deleteMathGraphemes(delta.textDeleted.characters.length);
        _composing = TextRange.empty;
        _stableText = _deltaNewText(delta);
        // A composing deletion consumed committed text: re-send the mirror
        // so the platform composition clears, as in the value path.
        return !composingNow;
      case TextEditingDeltaReplacement(
        :final replacementText,
        :final replacedRange,
      ):
        if (composingNow) {
          updateCompositionInfo(delta.composing);
          return true;
        }
        if (!replacedRange.isValid ||
            replacedRange.end != delta.oldText.length) {
          return false;
        }
        _deleteMathGraphemes(delta.textReplaced.characters.length);
        if (replacementText.isNotEmpty) {
          _insertCommitted(replacementText, inText: false, smart: false);
        }
        _composing = TextRange.empty;
        _stableText = _deltaNewText(delta);
        return true;
    }
    return false;
  }

  bool _applyScopedDelta(TextEditingDelta delta, _ScopedText scope) {
    final composingNow = _isComposingDelta(delta);
    // Composing insertion/replacement previews never touch the body.
    if (composingNow &&
        (delta is TextEditingDeltaInsertion ||
            delta is TextEditingDeltaReplacement)) {
      updateCompositionInfo(delta.composing);
      return true;
    }
    if (delta.oldText != scope.text) return false;
    switch (delta) {
      case TextEditingDeltaNonTextUpdate():
        updateCompositionInfo(delta.composing);
        return _applyScopedSelection(scope, delta.selection);
      case TextEditingDeltaInsertion(
        :final textInserted,
        :final insertionOffset,
      ):
        final grapheme = _graphemeOffset(scope.text, insertionOffset);
        final slot = grapheme == null ? null : scope.slotAtGrapheme(grapheme);
        if (slot == null) return false;
        _controller.selection = MathSelection.collapsed(
          MathPosition(slotPath: scope.path, offset: slot),
        );
        _insertCommitted(
          textInserted,
          inText: true,
          smart: textInserted.characters.length == 1,
        );
      case TextEditingDeltaDeletion(:final deletedRange):
        final start = _graphemeOffset(scope.text, deletedRange.start);
        final end = _graphemeOffset(scope.text, deletedRange.end);
        final startSlot = start == null ? null : scope.slotAtGrapheme(start);
        final endSlot = end == null ? null : scope.slotAtGrapheme(end);
        if (startSlot == null || endSlot == null) return false;
        _controller.selection = MathSelection(
          base: MathPosition(slotPath: scope.path, offset: startSlot),
          extent: MathPosition(slotPath: scope.path, offset: endSlot),
        );
        _controller.deleteForward();
        _composing = TextRange.empty;
        _stableText = currentTextEditingValue.text;
        _applyDeltaSelection(delta);
        return !composingNow;
      case TextEditingDeltaReplacement(
        :final replacementText,
        :final replacedRange,
      ):
        final start = _graphemeOffset(scope.text, replacedRange.start);
        final end = _graphemeOffset(scope.text, replacedRange.end);
        final startSlot = start == null ? null : scope.slotAtGrapheme(start);
        final endSlot = end == null ? null : scope.slotAtGrapheme(end);
        if (startSlot == null || endSlot == null) return false;
        _controller.selection = MathSelection(
          base: MathPosition(slotPath: scope.path, offset: startSlot),
          extent: MathPosition(slotPath: scope.path, offset: endSlot),
        );
        if (startSlot != endSlot) _controller.deleteForward();
        if (replacementText.isNotEmpty) {
          _insertCommitted(replacementText, inText: true, smart: false);
        }
      default:
        return false;
    }
    _composing = TextRange.empty;
    _stableText = currentTextEditingValue.text;
    _applyDeltaSelection(delta);
    return true;
  }

  /// Re-applies a delta's resulting selection inside a fresh text scope
  /// after an edit (whose offsets refer to the new body text). Best effort:
  /// the caret left by the edit itself stands when mapping fails.
  void _applyDeltaSelection(TextEditingDelta delta) {
    final scope = _activeTextScope();
    if (scope != null) _applyScopedSelection(scope, delta.selection);
  }

  bool _applyRawDelta(TextEditingDelta delta, RawLatexEditSession session) {
    final composingNow = _isComposingDelta(delta);
    if (composingNow &&
        (delta is TextEditingDeltaInsertion ||
            delta is TextEditingDeltaReplacement)) {
      updateCompositionInfo(delta.composing);
      return true;
    }
    final source = session.sourceIn(_controller.value);
    if (source == null || delta.oldText != source) return false;

    ({String source, RawLatexSourceSelection selection})? edit;
    var isDeletion = false;
    switch (delta) {
      case TextEditingDeltaNonTextUpdate():
        updateCompositionInfo(delta.composing);
        final selection = RawLatexSourceSelection.fromTextSelection(
          source,
          delta.selection,
        );
        if (selection == null) return false;
        _controller.selection = MathSelection(
          base: MathPosition(
            slotPath: session.textPath,
            offset: selection.base,
          ),
          extent: MathPosition(
            slotPath: session.textPath,
            offset: selection.extent,
          ),
        );
        return true;
      case TextEditingDeltaInsertion(
        :final textInserted,
        :final insertionOffset,
      ):
        final grapheme = _graphemeOffset(source, insertionOffset);
        if (grapheme == null) return false;
        edit = RawLatexSourceBuffer(source).replace(
          RawLatexSourceSelection(base: grapheme, extent: grapheme),
          textInserted,
        );
      case TextEditingDeltaDeletion(:final deletedRange):
        isDeletion = true;
        final start = _graphemeOffset(source, deletedRange.start);
        final end = _graphemeOffset(source, deletedRange.end);
        if (start == null || end == null) return false;
        edit = RawLatexSourceBuffer(source)
            .replace(RawLatexSourceSelection(base: start, extent: end), '');
      case TextEditingDeltaReplacement(
        :final replacementText,
        :final replacedRange,
      ):
        final start = _graphemeOffset(source, replacedRange.start);
        final end = _graphemeOffset(source, replacedRange.end);
        if (start == null || end == null) return false;
        edit = RawLatexSourceBuffer(source).replace(
          RawLatexSourceSelection(base: start, extent: end),
          replacementText,
        );
      default:
        return false;
    }
    final result = edit;
    final selection =
        RawLatexSourceSelection.fromTextSelection(
          result.source,
          delta.selection,
        ) ??
        result.selection;
    final next = session.applySource(
      _controller.value,
      result.source,
      selection,
      ids: _controller.ids,
    );
    _composing = TextRange.empty;
    _stableText = result.source;
    if (next == null ||
        !ControllerHostBinding.of(_controller).applyTransientEdit(next)) {
      return false;
    }
    // A composing deletion consumed committed source: re-send the mirror.
    return !(isDeletion && composingNow);
  }

  /// Whether [next] deletes committed graphemes from the stable baseline
  /// without inserting anything (a Backspace reported mid-composition).
  ///
  /// A pure deletion is strictly shorter than the baseline, so the common
  /// growing-preview case short-circuits here instead of paying for a full
  /// grapheme delta on every composing keystroke.
  bool _deletesCommittedText(String next) {
    if (next.length >= _stableText.length) return false;
    final delta = _platformDelta(_stableText, next);
    return delta.deleted.isNotEmpty && delta.inserted.isEmpty;
  }

  void _updateRawEditingValue(
    TextEditingValue value,
    RawLatexEditSession session,
  ) {
    final isComposing = value.composing.isValid && !value.composing.isCollapsed;

    final source = session.sourceIn(_controller.value);
    if (source == null || !identical(_activeRawSession(), session)) {
      _onMirrorResync?.call();
      return;
    }
    final previous = _stableText;
    if (previous != source) {
      // A programmatic raw edit has not yet been mirrored. Never diff a platform
      // value against a different source generation.
      _onMirrorResync?.call();
      return;
    }

    // Candidates are platform-only previews: the AST and stable diff baseline
    // remain untouched until the composition range collapses. The exception
    // is a pure deletion of committed source (same rule as the
    // non-raw path): a Backspace reported mid-composition is applied now
    // instead of being swallowed.
    if (isComposing && !_deletesCommittedText(value.text)) {
      updateCompositionInfo(value.composing);
      return;
    }

    if (value.text == previous) {
      final selection = RawLatexSourceSelection.fromTextSelection(
        source,
        value.selection,
      );
      _composing = TextRange.empty;
      if (selection == null) {
        _onMirrorResync?.call();
        return;
      }
      _controller.selection = MathSelection(
        base: MathPosition(slotPath: session.textPath, offset: selection.base),
        extent: MathPosition(
          slotPath: session.textPath,
          offset: selection.extent,
        ),
      );
      return;
    }

    final delta = _platformDelta(previous, value.text);
    final edit = RawLatexSourceBuffer(previous).replace(
      RawLatexSourceSelection(
        base: delta.prefix,
        extent: delta.prefix + delta.deleted.characters.length,
      ),
      delta.inserted,
    );
    final selection =
        RawLatexSourceSelection.fromTextSelection(
          edit.source,
          value.selection,
        ) ??
        edit.selection;
    final next = session.applySource(
      _controller.value,
      edit.source,
      selection,
      ids: _controller.ids,
    );
    _composing = TextRange.empty;
    _stableText = edit.source;
    if (next == null ||
        !ControllerHostBinding.of(_controller).applyTransientEdit(next)) {
      _onMirrorResync?.call();
      return;
    }
    if (isComposing ||
        !identical(_activeRawSession(), session) ||
        value.text != currentTextEditingValue.text) {
      _onMirrorResync?.call();
    }
  }

  /// `\text{` occupies six graphemes in the mirror before its body.
  static const int _kTextPrefixGraphemes = 6;

  /// Builds the exact grapheme boundary of every child in a single
  /// `\text{…}` mirror body.
  ///
  /// Text-mode values are stored unescaped in the AST but written escaped by
  /// the codec (`' '` -> `\ `, `'%'` -> `\%`, backslash ->
  /// `\textbackslash{}`, …), so a mirror grapheme offset is *not* a text-slot
  /// offset. The real pieces are reproduced here with the same escaping the
  /// encoder uses and walked against [mirror]; the walk permits the single
  /// separator space that `_encodeSlot` inserts between adjacent pieces. If
  /// the body does not match exactly, there is no safe mapping and null is
  /// returned. This is O(n) and only runs for a one-`TextNode` document.
  _MirrorTextMap? _mirrorTextMap(String mirror) {
    const prefix = r'\text{';
    if (!mirror.startsWith(prefix) || !mirror.endsWith('}')) return null;
    final children = _controller.document.root.children;
    if (children.length != 1 || children.single is! TextNode) return null;
    final textNode = children.single as TextNode;
    final pieces = <String>[];
    for (final child in textNode.body.children) {
      if (child is SymbolNode && child.kind == SymbolKind.text) {
        pieces.add(escapeLatexText(child.value));
      } else {
        pieces.add(
          LatexCodec.encode(MathDocument(root: MathSlot(<MathNode>[child]))),
        );
      }
    }
    final body = mirror.substring(prefix.length, mirror.length - 1);
    final bodyGraphemes = body.characters.toList();
    final starts = <int>[];
    final ends = <int>[];
    final owners = <int>[];
    var cursor = 0;
    for (var i = 0; i < pieces.length; i++) {
      final piece = pieces[i].characters.toList();
      var pieceCursor = cursor;
      var matched = _matchesAt(bodyGraphemes, pieceCursor, piece);
      // `_encodeSlot` may insert one separator space between pieces. Only
      // skip it when the piece does not match at the current cursor; a
      // leading space that belongs to the piece itself must not be consumed.
      if (!matched &&
          i > 0 &&
          pieceCursor < bodyGraphemes.length &&
          bodyGraphemes[pieceCursor] == ' ') {
        owners.add(-1);
        pieceCursor++;
        matched = _matchesAt(bodyGraphemes, pieceCursor, piece);
      }
      if (!matched) return null;
      starts.add(pieceCursor);
      for (final _ in piece) {
        owners.add(i);
        pieceCursor++;
      }
      ends.add(pieceCursor);
      cursor = pieceCursor;
    }
    if (cursor != bodyGraphemes.length) return null;
    return _MirrorTextMap(
      path: <SlotSegment>[SlotSegment(textNode.id, 0)],
      starts: starts,
      ends: ends,
      owners: owners,
      length: bodyGraphemes.length,
    );
  }

  /// Whether [piece] matches [body] starting exactly at [start].
  static bool _matchesAt(List<String> body, int start, List<String> piece) {
    if (start < 0 || start + piece.length > body.length) return false;
    for (var i = 0; i < piece.length; i++) {
      if (body[start + i] != piece[i]) return false;
    }
    return true;
  }

  /// LaTeX-special characters that would be interpreted as commands or
  /// structure if inserted raw into a math slot.
  static const _katexSpecial = <String>{
    '%',
    '#',
    '&',
    '_',
    '^',
    r'\',
    '{',
    '}',
    '~',
    r'$',
  };

  /// Whether a grapheme must become a text-kind symbol inside a `\text{…}`
  /// node: LaTeX-special characters are escaped there, and KaTeX re-encodes
  /// non-ASCII graphemes and whitespace more faithfully from text mode, which
  /// keeps the public-LaTeX round trip (emoji, combined accents, spaces).
  static bool _needsTextNode(String grapheme) =>
      _katexSpecial.contains(grapheme) ||
      grapheme.runes.any((rune) => rune > 127 || rune == 0x20);

  void _insertCommitted(
    String text, {
    required bool inText,
    required bool smart,
  }) {
    if (smart) {
      if (text == ' ' && !inText) {
        // Hardware Space is ignored in math mode (it only commits
        // a command buffer and a typed name). Soft Space must be identical.
        if (_onCommittedCharacter?.call(' ') ?? false) return;
        _controller.typeCharacter(' ');
        return;
      }
      if (_onCommittedCharacter?.call(text) ?? false) return;
      if (inText) {
        if (text.length == 1) {
          _controller.typeTextAware(text);
        } else {
          // One grapheme, several UTF-16 code units (emoji, combined accent):
          // `typeTextAware`'s length check would fall through to math mode.
          _controller.applyEdit(
            insertTextCharacter(_controller.value, text, ids: _controller.ids),
            coalescible: true,
          );
        }
      } else {
        _controller.typeCharacter(text);
      }
      return;
    }
    // A multi-character commit (or a replacement) is literal text. Count
    // grapheme clusters so an emoji or a combined accent is one character.
    for (final grapheme in text.characters) {
      if (inText) {
        // Append into the CURRENT TextNode, not a nested `\text{…}`.
        _controller.applyEdit(
          insertTextCharacter(
            _controller.value,
            grapheme,
            ids: _controller.ids,
          ),
          coalescible: true,
        );
      } else if (_needsTextNode(grapheme)) {
        // A platform commit must not create a TextNode when the host
        // policy forbids text. Dropping the grapheme matches the math-mode
        // treatment of spaces and keeps the policy uniform across IMEs.
        if (!_controller.constructPolicy.allowTextNodes) continue;
        // One text-kind symbol per grapheme, with controller-owned ids.
        // `nodes.text` splits by runes, which would break the round trip
        // for a combined accent such as `e\u0301`.
        final id = _controller.nodes.text('').id;
        final symbol = _controller.nodes.symbol(
          grapheme,
          kind: SymbolKind.text,
        );
        _controller.insertNode(
          TextNode(id: id, body: MathSlot(<MathNode>[symbol])),
        );
      } else {
        // Same per-character path hardware typing uses for printable keys.
        _controller.insertSymbol(grapheme);
      }
    }
  }

  /// Feeds a printable character produced by a hardware key into the same
  /// committed-text path used by platform text-input updates.
  ///
  /// With `TextInputType.none` the engine does not deliver text updates, so
  /// `MathField` forwards `KeyEvent.character` here. Layout-specific characters
  /// (German QWERTZ, AZERTY, dead-key results) then reach the bridge and are
  /// inserted exactly once with the smart rules and inline command
  /// mode applied, without a whole-document mirror round-trip.
  void insertCharacterFromKey(String character) {
    _disarmNativePaste();
    if (character.isEmpty) return;
    final raw = _activeRawSession();
    if (raw != null) {
      // A hardware character supersedes any platform composing preview. Keep the
      // raw source and caret authoritative, and do not replay the stale range on
      // the next mirror update.
      _composing = TextRange.empty;
      final source = raw.sourceIn(_controller.value);
      final selection = raw.sourceSelectionIn(_controller.value);
      if (source == null || selection == null) return;
      final edit = RawLatexSourceBuffer(source).insert(selection, character);
      final next = raw.applySource(
        _controller.value,
        edit.source,
        edit.selection,
        ids: _controller.ids,
      );
      _stableText = edit.source;
      if (next != null) {
        ControllerHostBinding.of(_controller).applyTransientEdit(next);
      }
      return;
    }
    // Inside a `\text{}` body the virtual keyboard must edit at the caret, as
    // the hardware path does. Going through the platform delta would place the
    // edit at the mirror's end (the platform caret is always at the LaTeX end)
    // and could move a mid-body caret. Insert literally instead.
    if (caretIsInTextMode(_controller.document, _controller.selection.extent)) {
      _insertCommitted(
        character,
        inText: true,
        smart: character.characters.length == 1,
      );
      _syncPlatformFromController();
      return;
    }
    // Math mode (outside a `\text{}` body): insert directly at the caret
    // through the committed path instead of synthesizing a whole-document
    // mirror update and diffing it back. A hardware key supersedes any
    // platform composing preview, so clear it first (the raw-mode
    // invariant above); then re-baseline `_stableText` on the controller
    // and push the mirror to the platform. The resync matters when the
    // key produced no controller change — command mode consumed `\`, an
    // ignored Space, a rejected construct — because `_handleEdit` then
    // never fires to refresh the platform value; when the controller did
    // change, the second refresh is harmless.
    _composing = TextRange.empty;
    _insertCommitted(
      character,
      inText: false,
      smart: character.characters.length == 1,
    );
    _syncPlatformFromController();
    _onMirrorResync?.call();
  }

  /// Whether an edit from the app's own text keyboard is being applied, so
  /// every character is literal.
  bool _isApplyingLiteralValue = false;

  /// Applies a whole edited [value] from the app's own text keyboard.
  ///
  /// The keyboard edits the same mirror the platform sees, so it goes through
  /// the same diff. Two things differ from a platform update: no character
  /// is smart (`}` does not step out and a backslash opens nothing), and the
  /// caret always lands where [value] says, which a diff alone cannot tell
  /// in a run of equal letters. A composing range is the keyboard's own
  /// business: its text is typed for real, so [value]'s range is dropped.
  ///
  /// Does nothing outside a `\text{…}` body and raw source.
  void applyLiteralValue(TextEditingValue value) {
    if (_activeRawSession() == null && _activeTextScope() == null) return;
    syncPlatformState();
    _isApplyingLiteralValue = true;
    try {
      updateEditingValue(value.copyWith(composing: TextRange.empty));
    } finally {
      _isApplyingLiteralValue = false;
    }
    final scope = _activeTextScope();
    if (_activeRawSession() == null &&
        scope != null &&
        scope.text == value.text) {
      _applyScopedSelection(scope, value.selection);
    }
  }

  /// Re-syncs the diff baseline after a programmatic controller edit. The platform mirror is refreshed by the field at the same
  /// time through `TextInputConnection.setEditingState`.
  void syncPlatformState() {
    _disarmNativePaste();
    _stableText = currentTextEditingValue.text;
    _composing = TextRange.empty;
  }

  void _syncPlatformFromController() => syncPlatformState();

  /// Records the [composing] range reported by the platform.
  ///
  /// Flutter 3.50 conveys composition through
  /// [TextEditingValue.composing] in [updateEditingValue], so this method is
  /// not part of the `TextInputClient` contract. It is kept public so callers
  /// and tests can observe composition state and so a future delta-based
  /// client can report it explicitly.
  void updateCompositionInfo(TextRange composing) {
    _composing = composing;
  }

  /// Decodes [latex] and inserts its nodes at the caret.
  ///
  /// This is the public entry point used by paste: valid LaTeX is inserted as
  /// structured nodes, while input the codec rejects is escaped into a
  /// `\text{…}` node so the pasted characters are preserved literally.
  void insertLatex(String latex) {
    if (latex.isEmpty) return;
    void insertAsText() =>
        _controller.insertLatex('\\text{${escapeLatexText(latex)}}');
    try {
      _controller.insertLatex(latex);
    } on LatexDecodeException {
      insertAsText();
    } catch (_) {
      // An unexpected decode error is a codec bug, not a
      // reason to crash the app. Paste the literal text instead.
      insertAsText();
    }
  }

  /// Handles a platform input action, submitting on any action button.
  @override
  void performAction(TextInputAction action) {
    if (_activeRawSession() != null) {
      _onRawCommit?.call();
      return;
    }
    _onSubmit?.call();
  }

  /// Resets composing bookkeeping when the platform closes the connection.
  @override
  void connectionClosed() {
    _disarmNativePaste();
    _composing = TextRange.empty;
    _stableText = currentTextEditingValue.text;
  }

  /// Reserves no visual space; math fields have no embedded text placeholder.
  @override
  void insertTextPlaceholder(Size size) {}

  /// Removes nothing; [insertTextPlaceholder] is a no-op here.
  @override
  void removeTextPlaceholder() {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  /// The replacement expressed by [next] relative to [previous].
  ///
  /// The longest common prefix and suffix are removed from both values. The
  /// middle of [previous] was deleted, the middle of [next] was inserted, and
  /// [suffix] graphemes at the end are unchanged (needed to place the caret
  /// before a replacement that is not at the end). Grapheme clusters, not code
  /// units or runes, are the unit of change so emoji and combined accents stay
  /// whole.
  static ({String deleted, String inserted, int prefix, int suffix})
  _platformDelta(String previous, String next) {
    if (previous == next) {
      return (deleted: '', inserted: '', prefix: 0, suffix: 0);
    }
    final oldGraphemes = previous.characters.toList();
    final newGraphemes = next.characters.toList();
    final min = oldGraphemes.length < newGraphemes.length
        ? oldGraphemes.length
        : newGraphemes.length;
    var prefix = 0;
    while (prefix < min && oldGraphemes[prefix] == newGraphemes[prefix]) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < min - prefix &&
        oldGraphemes[oldGraphemes.length - 1 - suffix] ==
            newGraphemes[newGraphemes.length - 1 - suffix]) {
      suffix++;
    }
    return (
      deleted: oldGraphemes
          .sublist(prefix, oldGraphemes.length - suffix)
          .join(),
      inserted: newGraphemes
          .sublist(prefix, newGraphemes.length - suffix)
          .join(),
      prefix: prefix,
      suffix: suffix,
    );
  }
}

/// Exact mirror-to-slot mapping for a single `\text{…}` document.
///
/// [starts]/[ends] hold the first body-grapheme offset and one-past-the-end
/// offset of each child. [owners] records the child index of each body
/// grapheme, or -1 for an encoder separator space.
final class _MirrorTextMap {
  const _MirrorTextMap({
    required this.path,
    required this.starts,
    required this.ends,
    required this.owners,
    required this.length,
  });

  final List<SlotSegment> path;
  final List<int> starts;
  final List<int> ends;
  final List<int> owners;
  final int length;

  /// The slot offset for [bodyOffset].
  ///
  /// Offsets inside an escaped piece stay unmappable: only a child's start,
  /// its end, and the gap between a child's end and the next child's start
  /// (the encoder's optional separator space) map to a slot offset.
  int? slotAt(int bodyOffset) {
    if (bodyOffset < 0 || bodyOffset > length) return null;
    if (starts.isEmpty) return bodyOffset == 0 ? 0 : null;
    for (var i = 1; i < starts.length; i++) {
      if (bodyOffset >= ends[i - 1] && bodyOffset <= starts[i]) return i;
    }
    if (bodyOffset == starts.first) return 0;
    if (bodyOffset == ends.last) return starts.length;
    return null;
  }

  /// Whether the body range `[from, to)` contains an encoder separator.
  bool hasSeparator(int from, int to) {
    for (var i = from; i < to && i < owners.length; i++) {
      if (owners[i] == -1) return true;
    }
    return false;
  }
}

/// The active `\text{…}` body as the platform sees it in text mode: the
/// plain unescaped body [text] plus, for each body child, the grapheme
/// offset where it starts ([starts] holds one entry per child plus the
/// total at the end). A grapheme offset maps to a slot offset only on a
/// child boundary, so an edit landing inside a multi-grapheme symbol is
/// unmappable rather than clamped to a wrong slot.
final class _ScopedText {
  const _ScopedText({
    required this.path,
    required this.text,
    required this.starts,
  });

  /// The slot path of the text body.
  final List<SlotSegment> path;

  /// The plain unescaped body text.
  final String text;

  /// Grapheme offset of each child boundary; `starts.length` is
  /// `body.length + 1` and the last entry is the total grapheme count.
  final List<int> starts;

  /// The grapheme offset for slot offset [slot] (clamped to the body).
  int graphemeAtSlot(int slot) {
    if (slot <= 0) return 0;
    if (slot >= starts.length) return starts.last;
    return starts[slot];
  }

  /// The slot offset for grapheme offset [grapheme], or null when it does
  /// not fall on a child boundary.
  int? slotAtGrapheme(int grapheme) {
    for (var i = 0; i < starts.length; i++) {
      if (starts[i] == grapheme) return i;
    }
    return null;
  }
}
