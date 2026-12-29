import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/export.dart'
    show FunctionDefinitionStatement, MathExportErrorCode;
import 'package:math_editor_core/math_editor_core.dart'
    show EditorState, LatexCodec, MathPosition, MathSelection;
import 'package:math_editor_expressions/math_editor_expressions.dart';

const _sampleExpression =
    r'\left(\left(4.2 - \left(\frac{\cos\left(x\right)}{\left(\left(x^3\right) - \sin\left(x\right)\right)}\right)\right) + e^{\left(4^2\right)}\right)';
const _chemistryExpression = r'\ce{2H2 + O2 -> 2H2O}';

void main() {
  registerKatexFontLicense();
  runApp(const MathEditorPlayground());
}

/// Live controller of the playground, exposed for integration-test
/// introspection and for translating math positions into screen points.
///
/// The authoritative assertions read the keyed [Text] readouts below; this
/// handle is only used to locate atoms for pointer gestures.
MathEditingController? playgroundController;

/// A playground hosting a WYSIWYG [MathField] above the virtual keyboard.
class MathEditorPlayground extends StatefulWidget {
  /// Creates the playground root widget.
  const MathEditorPlayground({super.key});

  @override
  State<MathEditorPlayground> createState() => _MathEditorPlaygroundState();
}

class _MathEditorPlaygroundState extends State<MathEditorPlayground> {
  final MathEditingController _controller = MathEditingController();
  final MathEditingController _numberController = MathEditingController(
    initialLatex: '42',
  );

  late final List<MathEditingController> _expressionControllers;
  late final List<FocusNode> _expressionFocus;
  String? _lastExpressionSubmitted;

  // Lets the integration suite gate the field through a real tap. MathField
  // rebuilds with this value, which is the only supported way to flip readOnly
  // at runtime (didUpdateWidget mirrors it onto the controller).
  MathAngleMode _angleMode = MathAngleMode.radians;
  bool _readOnly = false;
  bool _softWrap = false;
  bool _showDiagnostics = false;
  String _evaluationReadout = '';

  // What the person chose on the keyboard. A real app saves
  // `_keyboardPreferences.toJson()` and starts from it the next time.
  MathKeyboardPreferences _keyboardPreferences =
      const MathKeyboardPreferences();

  // Formulas that worked, for the search of the keyboard to offer again. A
  // real app takes them from its own history.
  List<String> _recentFormulas = const <String>[];

  @override
  void initState() {
    super.initState();
    _expressionControllers = <MathEditingController>[
      for (var i = 0; i < 3; i++) MathEditingController(),
    ];
    _expressionFocus = <FocusNode>[
      for (var i = 0; i < 3; i++) FocusNode(debugLabel: 'expression-$i'),
    ];
    for (final controller in _expressionControllers) {
      controller.addListener(_handleChange);
      controller.repaintNotifier.addListener(_handleChange);
    }
    playgroundController = _controller;
    _controller.addListener(_handleChange);
    _controller.repaintNotifier.addListener(_handleChange);
    _numberController.addListener(_handleChange);
    _numberController.repaintNotifier.addListener(_handleChange);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleChange);
    _controller.repaintNotifier.removeListener(_handleChange);
    _numberController.removeListener(_handleChange);
    _numberController.repaintNotifier.removeListener(_handleChange);
    if (identical(playgroundController, _controller)) {
      playgroundController = null;
    }
    for (final controller in _expressionControllers) {
      controller.removeListener(_handleChange);
      controller.repaintNotifier.removeListener(_handleChange);
      controller.dispose();
    }
    for (final focus in _expressionFocus) {
      focus.dispose();
    }
    _controller.dispose();
    _numberController.dispose();
    super.dispose();
  }

  void _handleChange() {
    if (!mounted) return;
    setState(() {});
  }

  void _rememberFormula(String latex) {
    if (latex.trim().isEmpty) return;
    _recentFormulas = <String>[
      latex,
      ..._recentFormulas.where((other) => other != latex),
    ].take(10).toList();
  }

  Widget _pasteFeedback(MathEditingController controller) {
    final diagnostic = controller.lastPasteDiagnostic;
    if (diagnostic == null) return const SizedBox.shrink();
    return Semantics(liveRegion: true, child: Text(diagnostic.message));
  }

  /// Converts the field, evaluates it, and marks every node that failed.
  void _evaluate() {
    final graph = [
      _controller,
      ..._expressionControllers,
    ].exportExpressionRows();
    final conversion = graph.rows.first;
    final ids = <String>{};
    for (final error in conversion.errors) {
      final id = error.nodeId ?? error.slotOwnerId;
      if (id != null) ids.add(id);
    }
    var readout = '';
    if (!conversion.isSuccess) {
      final error = conversion.errors.first;
      readout = switch (error.code) {
        MathExportErrorCode.emptySlot => 'Fill in the empty box to evaluate.',
        MathExportErrorCode.missingOperand =>
          'Complete both sides of the operator.',
        MathExportErrorCode.incompleteCommand =>
          'Finish the command or choose a suggestion.',
        MathExportErrorCode.missingFunctionArgument =>
          'Enter a value for the function.',
        MathExportErrorCode.unmatchedDelimiter =>
          'Check the opening and closing brackets.',
        _ => error.message,
      };
    } else if (graph.diagnostics.isNotEmpty) {
      final issue = graph.diagnostics.first;
      if (issue.rowIndex == 0 && issue.nodeId != null) ids.add(issue.nodeId!);
      readout = issue.message;
    } else {
      // The host supplies the numerical meaning of declared row functions.
      // Build once per evaluation, so edited definitions cannot go stale.
      final bodies = <String, MathExpressionsResult>{};
      final handlers = <String, double Function(List<double>)>{};
      final active = <String>{};
      var calls = 0;
      for (final row in graph.rows.skip(1)) {
        final node = row.node;
        if (node is! FunctionDefinitionStatement) continue;
        handlers[node.name] = (arguments) {
          if (++calls > 1000) throw StateError('Too many function calls.');
          if (!active.add(node.name)) {
            throw StateError('Check the circular definition of ${node.name}.');
          }
          try {
            final bindings = Map<String, num>.fromIterables(
              node.parameters,
              arguments,
            );
            return bodies[node.name]!.evaluate(variables: bindings).toDouble();
          } finally {
            active.remove(node.name);
          }
        };
      }
      final adapter = MathExpressionsAdapter(
        angleMode: _angleMode,
        hostFunctions: handlers,
      );
      for (final row in graph.rows.skip(1)) {
        final node = row.node;
        if (node is FunctionDefinitionStatement) {
          bodies[node.name] = adapter.build(node.body);
        }
      }
      final built = adapter.build(conversion.node!);
      final evaluation = built.tryEvaluate();
      ids.addAll(evaluation.errorNodeIds);
      if (!evaluation.isSuccess) {
        final error = evaluation.errors.first;
        readout = switch (error.message) {
          'Division by zero' =>
            'Cannot divide by zero. Change the denominator.',
          'Square root of a negative number' =>
            'No real square root. Use a nonnegative number.',
          _ => error.message,
        };
        // A failure that has no positioned node (for example a non-finite
        // result) still marks the whole expression.
        if (ids.isEmpty) {
          final topId = conversion.node!.nodeId;
          if (topId != null) ids.add(topId);
        }
      } else {
        readout = '= ${_formatValue(evaluation.value!)}';
        _rememberFormula(_controller.latex);
      }
    }
    _controller.setErrorNodeIds(ids);
    setState(() => _evaluationReadout = readout);
  }

  String _formatValue(num value) {
    if (value.isNaN) return 'undefined';
    if (value.isInfinite) return value.isNegative ? '-infinity' : 'infinity';
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  void _handleExpressionBoundary(int index, MathFieldBoundaryEvent event) {
    switch (event) {
      case MathFieldBoundaryEvent.upAtTop:
        if (index > 0) _expressionFocus[index - 1].requestFocus();
      case MathFieldBoundaryEvent.downAtBottom:
        if (index < _expressionControllers.length - 1) {
          _expressionFocus[index + 1].requestFocus();
        }
      case MathFieldBoundaryEvent.backspaceAtStart:
        _removeExpressionRow(index);
    }
  }

  void _removeExpressionRow(int index) {
    if (index <= 0 || index >= _expressionControllers.length) return;
    final removed = _expressionControllers.removeAt(index);
    final removedFocus = _expressionFocus.removeAt(index);
    removed.removeListener(_handleChange);
    removed.repaintNotifier.removeListener(_handleChange);
    setState(() {});
    _expressionFocus[index - 1].requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      removed.dispose();
      removedFocus.dispose();
    });
  }

  // A desktop toolbar can fit the actions on one row. Below this width,
  // or at large text sizes, keep the same controls accessible in the
  // scrollable body instead of clipping them in an AppBar.
  bool _wrapToolbar(BuildContext context, double width) =>
      width < 600 || MediaQuery.textScalerOf(context).scale(14) > 17.5;

  List<Widget> _toolbarActions() => <Widget>[
    TextButton(
      key: const Key('load-sample-button'),
      onPressed: _readOnly ? null : () => _loadExample(_sampleExpression),
      child: const Text('Sample'),
    ),
    TextButton(
      key: const Key('evaluate-button'),
      onPressed: _evaluate,
      child: const Text('Evaluate'),
    ),
    TextButton(
      key: const Key('clear-button'),
      onPressed: _readOnly ? null : _controller.clear,
      child: const Text('Clear'),
    ),
    IconButton(
      key: const Key('read-only-toggle'),
      tooltip: _readOnly ? 'Allow editing' : 'Read-only',
      onPressed: () => setState(() => _readOnly = !_readOnly),
      icon: Icon(_readOnly ? Icons.lock : Icons.lock_open),
    ),
    IconButton(
      key: const Key('soft-wrap-toggle'),
      tooltip: _softWrap ? 'Disable soft wrap' : 'Enable soft wrap',
      isSelected: _softWrap,
      selectedIcon: const Icon(Icons.wrap_text),
      icon: const Icon(Icons.wrap_text_outlined),
      onPressed: () => setState(() => _softWrap = !_softWrap),
    ),
    IconButton(
      key: const Key('debug-toggle'),
      tooltip: 'Toggle diagnostics',
      onPressed: () => setState(() => _showDiagnostics = !_showDiagnostics),
      icon: Icon(_showDiagnostics ? Icons.bug_report : Icons.code),
    ),
  ];

  void _loadExample(String latex) {
    final document = LatexCodec.decode(latex, ids: _controller.ids);
    if (document.equalsIgnoringIds(_controller.document)) return;
    // A built-in example is a user edit, not a new programmatic baseline.
    // Record it as one replacement so Undo restores the preceding formula.
    _controller.applyEdit(
      EditorState(
        document: document,
        selection: MathSelection.collapsed(
          MathPosition(offset: document.root.length),
        ),
      ),
    );
  }

  Widget _chemistryAction() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Align(
      alignment: Alignment.centerRight,
      child: TextButton(
        key: const Key('load-chemistry-button'),
        onPressed: _readOnly ? null : () => _loadExample(_chemistryExpression),
        child: const Text('Load chemistry'),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4)),
    ),
    home: LayoutBuilder(builder: _buildPlayground),
  );

  Widget _buildPlayground(BuildContext context, BoxConstraints constraints) {
    final wrapToolbar = _wrapToolbar(context, constraints.maxWidth);
    final selection = _controller.selection;
    final base = selection.base;
    final extent = selection.extent;
    final basePath = base.slotPath.isEmpty
        ? 'root'
        : base.slotPath
              .map((segment) => '${segment.nodeId}#${segment.slotIndex}')
              .join('/');
    final extentPath = extent.slotPath.isEmpty
        ? 'root'
        : extent.slotPath
              .map((segment) => '${segment.nodeId}#${segment.slotIndex}')
              .join('/');

    return MathKeyboardViewInsets(
      preferences: _keyboardPreferences,
      onPreferencesChanged: (value) =>
          setState(() => _keyboardPreferences = value),
      recentFormulas: _recentFormulas,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Math Editor',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: wrapToolbar ? const <Widget>[] : _toolbarActions(),
        ),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (!wrapToolbar) _chemistryAction(),
              if (_showDiagnostics)
                // Flexible + scrollable: long readouts (spoken text,
                // selections) must not overflow the column or squeeze
                // the field area below when the keyboard is open.
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'LaTeX',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          _controller.latex,
                          key: const Key('latex-readout'),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Caret',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'offset=${selection.extent.offset} path=$extentPath',
                          key: const Key('caret-readout'),
                        ),
                        Text(
                          'collapsed=${selection.isCollapsed} '
                          'base=$basePath extent=$extentPath '
                          'selected=${_controller.selectedLatex}',
                          key: const Key('selection-readout'),
                        ),
                        const Text(
                          'Spoken',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          _controller.spokenText,
                          key: const Key('spoken-readout'),
                        ),
                        Text(
                          const SpokenMath().caretAnnouncement(
                                _controller.document,
                                selection.extent,
                              ) ??
                              '',
                          key: const Key('caret-context-readout'),
                        ),
                        Text(
                          'readOnly=$_readOnly',
                          key: const Key('readonly-readout'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_showDiagnostics) const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SizedBox(
                        // Keep the default single-line path unconstrained. The
                        // opt-in wrapped path gets a bounded viewport so its
                        // vertical scrolling and caret reveal are usable.
                        height: _softWrap ? 180 : null,
                        child: KeyedSubtree(
                          // The wrap mode replaces the field's scroll subtree;
                          // recreate its state so focus and input attachments
                          // follow the newly mounted render box.
                          key: ValueKey<String>(
                            _softWrap ? 'wrapped-field' : 'single-line-field',
                          ),
                          child: MathField(
                            key: const Key('math-field'),
                            controller: _controller,
                            keyboardType: MathKeyboardType.custom,
                            autofocus: true,
                            readOnly: _readOnly,
                            softWrap: _softWrap,
                            onChanged: (_) {
                              // An edit invalidates the last evaluation. The
                              // controller clears its own frame error marks
                              // via `clearOnEdit`; drop the readout too.
                              if (_evaluationReadout.isEmpty) return;
                              setState(() => _evaluationReadout = '');
                            },
                            decoration: InputDecoration(
                              labelText: 'Expression math field',
                              hintText: 'Enter a math expression',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              filled: true,
                            ),
                          ),
                        ),
                      ),
                      _pasteFeedback(_controller),
                      if (wrapToolbar) ...<Widget>[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: _toolbarActions(),
                        ),
                        _chemistryAction(),
                      ],
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          key: const Key('angle-mode'),
                          onPressed: () {
                            _controller.setErrorNodeIds(<String>{});
                            setState(() {
                              _angleMode = _angleMode == MathAngleMode.radians
                                  ? MathAngleMode.degrees
                                  : MathAngleMode.radians;
                              _evaluationReadout = '';
                            });
                          },
                          child: Text(
                            _angleMode == MathAngleMode.radians
                                ? 'Angles in radians (RAD)'
                                : 'Angles in degrees (DEG)',
                          ),
                        ),
                      ),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _evaluationReadout,
                          key: const Key('evaluation-readout'),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'Expression list',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      for (
                        var i = 0;
                        i < _expressionControllers.length;
                        i++
                      ) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: MathField(
                            key: Key('expression-row-$i'),
                            controller: _expressionControllers[i],
                            focusNode: _expressionFocus[i],
                            keyboardType: MathKeyboardType.custom,
                            decoration: InputDecoration(
                              labelText: 'Expression ${i + 1}',
                              hintText: 'Define a function, e.g. f(x) = x²',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              filled: true,
                            ),
                            onChanged: (_) {
                              if (_evaluationReadout.isEmpty) return;
                              _controller.setErrorNodeIds(<String>{});
                              setState(() => _evaluationReadout = '');
                            },
                            onBoundary: (event) =>
                                _handleExpressionBoundary(i, event),
                            onSubmitted: (latex) => setState(() {
                              _lastExpressionSubmitted = latex;
                              _rememberFormula(latex);
                            }),
                          ),
                        ),
                        _pasteFeedback(_expressionControllers[i]),
                      ],
                      Text(
                        _expressionControllers
                            .map((controller) => controller.latex)
                            .join(' | '),
                        key: const Key('expression-list-readout'),
                      ),
                      Text(
                        'lastSubmitted=${_lastExpressionSubmitted ?? ''}',
                        key: const Key('expression-submit-readout'),
                      ),
                      const SizedBox(height: 24),
                      MathField(
                        key: const Key('number-math-field'),
                        controller: _numberController,
                        keyboardType: MathKeyboardType.custom,
                        readOnly: _readOnly,
                        decoration: InputDecoration(
                          labelText: 'Number-only math field',
                          hintText: 'Enter a number',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          filled: true,
                        ),
                      ),
                      _pasteFeedback(_numberController),
                      const SizedBox(height: 24),
                      // The same switch as on the keyboard, in the app's own
                      // settings.
                      SwitchListTile(
                        key: const Key('device-keyboard-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text("Use the phone's own keyboard"),
                        value: _keyboardPreferences.useDeviceKeyboard,
                        onChanged: (value) => setState(
                          () => _keyboardPreferences = _keyboardPreferences
                              .copyWith(useDeviceKeyboard: value),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('pointing-stick-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Pointing stick between the keys'),
                        subtitle: const Text(
                          'Push it to move the caret up, down, left and right.',
                        ),
                        value: _keyboardPreferences.showPointingStick,
                        onChanged: (value) => setState(
                          () => _keyboardPreferences = _keyboardPreferences
                              .copyWith(showPointingStick: value),
                        ),
                      ),
                      SwitchListTile(
                        key: const Key('radial-menu-switch'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Menu of structures on the letters'),
                        subtitle: const Text(
                          'Flick it for a root, fraction, power or subscript.',
                        ),
                        value: _keyboardPreferences.showRadialMenu,
                        onChanged: (value) => setState(
                          () => _keyboardPreferences = _keyboardPreferences
                              .copyWith(showRadialMenu: value),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
