import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/export.dart';

// Flutter glue: expression-row controllers export together with
// functions declared in any row, and the tracker follows edits/removals.

void main() {
  late MathEditingController call;
  late MathEditingController definition;

  setUp(() {
    call = MathEditingController(initialLatex: 'f(2)');
    definition = MathEditingController(initialLatex: 'f(x)=x^2');
  });

  tearDown(() {
    call.dispose();
    definition.dispose();
  });

  test('the stateless extension resolves a forward reference', () {
    final result = <MathEditingController>[
      call,
      definition,
    ].exportExpressionRows();

    check(result.declaredFunctionNames).deepEquals(<String>{'f'});
    check(result.rows[0].isSuccess).isTrue;
    check(result.rows[1].node).isA<FunctionDefinitionStatement>();
    final statement = result.rows[0].node as ExpressionStatement;
    check(statement.expression).isA<HostFunctionExpression>();
  });

  test('the tracker follows edits and row removals', () {
    final tracker = MathExpressionListExportController(
      controllers: <MathEditingController>[call, definition],
    );
    addTearDown(tracker.dispose);
    var notifications = 0;
    tracker.addListener(() => notifications++);

    check(tracker.result.declaredFunctionNames).deepEquals(<String>{'f'});

    definition.latex = 'f(x)=x^3';
    check(notifications).equals(1);
    check(tracker.result.declaredFunctionNames).deepEquals(<String>{'f'});

    tracker.setControllers(<MathEditingController>[call]);
    check(notifications).equals(2);
    check(tracker.result.declaredFunctionNames).isEmpty;
    check(tracker.result.rows).length.equals(1);
    final statement = tracker.result.rows[0].node as ExpressionStatement;
    check(statement.expression).isA<BinaryExpression>();
  });

  test('the tracker listens once per controller instance', () {
    final tracker = MathExpressionListExportController(
      controllers: <MathEditingController>[definition],
    );
    addTearDown(tracker.dispose);
    var notifications = 0;
    tracker.addListener(() => notifications++);

    tracker.setControllers(<MathEditingController>[call, call]);
    check(tracker.result.rows).length.equals(2);
    final before = notifications;
    call.latex = 'f(5)';
    check(notifications).equals(before + 1);
  });

  test('disposing the tracker detaches it from its controllers', () {
    final tracker = MathExpressionListExportController(
      controllers: <MathEditingController>[call, definition],
    );
    var notifications = 0;
    tracker.addListener(() => notifications++);
    tracker.dispose();

    definition.latex = 'h(x)=x';
    check(notifications).equals(0);
    check(tracker.result.declaredFunctionNames).deepEquals(<String>{'f'});
  });
}
