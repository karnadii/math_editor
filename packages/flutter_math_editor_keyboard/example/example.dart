import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const MathKeyboardExampleApp());

class MathKeyboardExampleApp extends StatefulWidget {
  const MathKeyboardExampleApp({super.key});

  @override
  State<MathKeyboardExampleApp> createState() => _MathKeyboardExampleAppState();
}

class _MathKeyboardExampleAppState extends State<MathKeyboardExampleApp> {
  final MathEditingController _controller = MathEditingController(
    initialLatex: r'\frac{a}{b}',
  );
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: MathField(
                keyboardType: MathKeyboardType.custom,
                controller: _controller,
                focusNode: _focusNode,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
