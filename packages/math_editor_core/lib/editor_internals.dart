/// Cross-package internals shared with `flutter_math_editor`.
///
/// **This library is not host API and carries no stability promise.** Names
/// here may be added, renamed or removed in any release, including a patch
/// release, without a deprecation cycle. Host apps should import
/// `package:math_editor_core/math_editor_core.dart` (or `export.dart` for the
/// export pipeline) instead.
///
/// It exists so a companion package in this workspace can reach the pieces the
/// public barrel deliberately hides - the pure editing engine, command-buffer
/// editing, fuzzy command ranking, KaTeX lowering, soft-wrap markers and line
/// breaking, caret traversal and vertical candidates - without importing
/// `src/` files directly. The explicit `show` lists keep that shared surface
/// minimal. A host edits a document through `MathEditingController`.
library;

export 'src/editing/caret_navigation.dart' show CaretNavigation;
export 'src/editing/command_mode.dart'
    show
        appendToCommand,
        backspaceInCommand,
        cancelCommand,
        commitCommand,
        findCommandBuffer,
        fuzzyRank,
        ghostCompletionSuffix,
        rankCommandEntries,
        startCommand;
export 'src/editing/text_body.dart' show isInTextBody, leaveTextBody;
export 'src/editing/editor_actions.dart' show EditorActions;
export 'src/editing/matrix_editing.dart' show MatrixEditing, MatrixLocation;
export 'src/editing/smart_input.dart' show SmartInput, TabResult;
export 'src/editing/undo_stack.dart' show UndoStack;
export 'src/katex_bridge/katex_lowering.dart' show KatexLowering;
export 'src/katex_bridge/latex_codec.dart'
    show
        StructuredLatexCommand,
        buildStructuredLatexNode,
        findStructuredLatexCommand;
export 'src/katex_bridge/soft_wrap_marker.dart' show SoftWrapMarker;
export 'src/katex_bridge/source_ref.dart' show SourceRef;
export 'src/model/ast.dart' show FutureMathNode, slotDepth;
export 'src/model/math_document.dart' show documentDepth;
export 'src/model/text_letters.dart' show isOneLetter;
export 'src/selection/caret_order.dart' show compareCaretPositions;
export 'src/selection/line_breaker.dart' show computeLineRanges;
export 'src/selection/traversal.dart' show moveRight;
export 'src/selection/vertical_navigation.dart' show verticalCandidates;
