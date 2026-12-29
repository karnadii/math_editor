/// Pure-Dart foundation for the native WYSIWYG math editor.
///
/// This library contains the immutable math AST, selection and editing model,
/// and the LaTeX codec. It has no Flutter dependency.
///
/// Every re-export is an explicit `show` list so the public surface is curated
/// rather than incidental; `test/api_surface/api_surface_test.dart` snapshots
/// this exact set and fails the build on drift. Internal helpers (traversal,
/// command-buffer editing, fuzzy ranking, the command table and the stateless
/// id fallback) stay in `lib/src` and are imported there directly by tests.
///
/// The neutral export pipeline is not re-exported here: it lives
/// exclusively in the focused `export.dart` sub-entrypoint beside this
/// library, while `editor_internals.dart` shares non-host internals with
/// companion packages in this workspace under no stability promise.
library;

export 'src/editing/command_mode.dart'
    show CommandEntry, CommandCatalogue, defaultCommandCatalogue;
export 'src/editing/editor_state.dart' show EditorState;
export 'src/editing/math_paste_normalizer.dart'
    show
        MathPasteDocument,
        MathPasteNormalizer,
        MathPasteRepair,
        MathPasteRepairKind,
        MathPasteSource;
export 'src/katex_bridge/latex_codec.dart'
    show
        InputLimitDiagnostic,
        InputLimitKind,
        LatexCodec,
        LatexDecodeException,
        MathDocumentLatexX,
        mathDocumentFromLatex;
export 'src/katex_bridge/latex_text_escape.dart'
    show escapeLatexText, unescapeLatexText;
export 'src/model/ast.dart'
    show
        MathSlot,
        MathNode,
        EditableSourceNode,
        SymbolKind,
        SymbolNode,
        FractionNode,
        RadicalNode,
        ScriptNode,
        DelimiterNode,
        BigOpNode,
        FunctionNode,
        TextNode,
        MatrixNode,
        CommandBufferNode,
        RawLatexNode,
        ChemistryNode;
export 'src/model/construct_policy.dart' show MathConstructPolicy;
export 'src/model/math_decimal_separator.dart' show MathDecimalSeparator;
export 'src/model/id_generator.dart'
    show
        IdGenerator,
        SequentialIdGenerator,
        MonotonicIdGenerator,
        NamespacedIdGenerator;
export 'src/model/math_document.dart' show MathDocument;
export 'src/model/math_node_factory.dart' show MathNodeBuilder, MathNodeFactory;
export 'src/model/symbol_registry.dart'
    show
        MathAssociativity,
        MathSymbolCategory,
        MathSymbolDefinition,
        MathSymbolRegistry;
export 'src/selection/math_position.dart' show MathPosition;
export 'src/selection/math_selection.dart' show MathSelection;
export 'src/selection/slot_segment.dart' show SlotSegment;
