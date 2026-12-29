/// Optional `math_expressions` 3.x adapter for `math_editor_core`'s neutral
/// export tree.
///
/// This is the only package that depends on `math_expressions`. Values come from the tree, never from a
/// re-parsed LaTeX string.
library;

export 'src/math_expressions_adapter.dart'
    show
        MathAngleMode,
        MathExpressionsAdapter,
        MathExpressionsError,
        MathExpressionsErrorCode,
        MathExpressionsEvaluation,
        MathExpressionsEvaluationError,
        MathExpressionsEvaluationErrorCode,
        MathExpressionsResult;
