import 'export_tree.dart';

/// Every function name the converter reads as a [MathFunctionKind].
///
/// Internal: the converter and the expression-list exporter share it.
const Map<String, MathFunctionKind> semanticFunctions =
    <String, MathFunctionKind>{
      'sin': MathFunctionKind.sin,
      'cos': MathFunctionKind.cos,
      'tan': MathFunctionKind.tan,
      'arcsin': MathFunctionKind.asin,
      'asin': MathFunctionKind.asin,
      'arccos': MathFunctionKind.acos,
      'acos': MathFunctionKind.acos,
      'arctan': MathFunctionKind.atan,
      'atan': MathFunctionKind.atan,
      'abs': MathFunctionKind.abs,
      'ceil': MathFunctionKind.ceil,
      'floor': MathFunctionKind.floor,
      'round': MathFunctionKind.round,
      'sgn': MathFunctionKind.sgn,
      'sec': MathFunctionKind.sec,
      'csc': MathFunctionKind.csc,
      'cot': MathFunctionKind.cot,
      'arcsec': MathFunctionKind.asec,
      'asec': MathFunctionKind.asec,
      'arccsc': MathFunctionKind.acsc,
      'acsc': MathFunctionKind.acsc,
      'arccot': MathFunctionKind.acot,
      'acot': MathFunctionKind.acot,
      'sinh': MathFunctionKind.sinh,
      'cosh': MathFunctionKind.cosh,
      'tanh': MathFunctionKind.tanh,
      'coth': MathFunctionKind.coth,
      // ISO 80000-2 writes `arsinh`; `arcsinh` is just as common.
      'arsinh': MathFunctionKind.asinh,
      'arcsinh': MathFunctionKind.asinh,
      'asinh': MathFunctionKind.asinh,
      'arcosh': MathFunctionKind.acosh,
      'arccosh': MathFunctionKind.acosh,
      'acosh': MathFunctionKind.acosh,
      'artanh': MathFunctionKind.atanh,
      'arctanh': MathFunctionKind.atanh,
      'atanh': MathFunctionKind.atanh,
      'arcoth': MathFunctionKind.acoth,
      'arccoth': MathFunctionKind.acoth,
      'acoth': MathFunctionKind.acoth,
    };

/// The inverse that a superscript −1 on [function] names, or null when the
/// notation has only its ordinary meaning there.
MathFunctionKind? inverseFunction(MathFunctionKind function) =>
    switch (function) {
      MathFunctionKind.sin => MathFunctionKind.asin,
      MathFunctionKind.cos => MathFunctionKind.acos,
      MathFunctionKind.tan => MathFunctionKind.atan,
      MathFunctionKind.sec => MathFunctionKind.asec,
      MathFunctionKind.csc => MathFunctionKind.acsc,
      MathFunctionKind.cot => MathFunctionKind.acot,
      MathFunctionKind.sinh => MathFunctionKind.asinh,
      MathFunctionKind.cosh => MathFunctionKind.acosh,
      MathFunctionKind.tanh => MathFunctionKind.atanh,
      MathFunctionKind.coth => MathFunctionKind.acoth,
      _ => null,
    };
