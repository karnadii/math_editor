import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:material_ui/material_ui.dart';

/// Number of fields in the list.
const int manyFieldsCount = 100;

/// A distinct canonical expression for every row.
///
/// The list restores one saved expression per row (`x^p`, the form
/// `LatexCodec.encode` writes), so mount, fling and typing lower and lay out
/// real math instead of empty fields and the codec takes its fast path.
String manyFieldsExpression(int index) {
  final numerator = index % 9 + 1;
  final denominator = index % 7 + 2;
  final power = index % 3 + 2;
  final constant = index % 11;
  return 'y=\\frac{$numerator}{$denominator}x^$power+$constant';
}

/// A standalone app hosting the 100-field list.
class ManyFieldsApp extends StatelessWidget {
  /// Creates the app.
  const ManyFieldsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(home: ManyFieldsPage());
  }
}

/// A lazy list of 100 [MathField]s, each with its own controller and focus.
///
/// The list is the realistic host shape: controllers and focus nodes exist for
/// every row, while the viewport only builds and lays out visible fields.
class ManyFieldsPage extends StatefulWidget {
  /// Creates the page.
  const ManyFieldsPage({super.key});

  @override
  State<ManyFieldsPage> createState() => _ManyFieldsPageState();
}

class _ManyFieldsPageState extends State<ManyFieldsPage> {
  late final List<MathEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  late final List<Widget> _fields;
  int? _focusedIndex;

  @override
  void initState() {
    super.initState();
    _controllers = <MathEditingController>[
      for (var i = 0; i < manyFieldsCount; i++)
        MathEditingController(initialLatex: manyFieldsExpression(i)),
    ];
    _focusNodes = <FocusNode>[
      for (var i = 0; i < manyFieldsCount; i++)
        FocusNode(debugLabel: 'many-field-$i')
          ..addListener(() => _handleFocus(i)),
    ];
    // Rows are configuration, not state: build them once so scrolling does
    // not recreate 100 widgets every frame. The lazy list still mounts only
    // visible fields.
    _fields = <Widget>[
      for (var i = 0; i < manyFieldsCount; i++)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: MathField(
            key: Key('many-field-$i'),
            controller: _controllers[i],
            focusNode: _focusNodes[i],
            decoration: InputDecoration(
              labelText: 'Expression ${i + 1}',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              isDense: true,
            ),
          ),
        ),
    ];
  }

  void _handleFocus(int index) {
    if (!_focusNodes[index].hasFocus || !mounted) return;
    setState(() => _focusedIndex = index);
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final focus in _focusNodes) {
      focus.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('100 expression fields')),
      body: ListView.builder(
        key: const Key('many-fields-list'),
        itemExtent: 64,
        itemCount: manyFieldsCount,
        itemBuilder: (context, index) => _fields[index],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'focused=${_focusedIndex ?? -1}',
            key: const Key('many-fields-focused'),
          ),
        ),
      ),
    );
  }
}
