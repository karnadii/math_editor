/// Field-owned view state and transient editing live on the
/// package-internal [ControllerHostBinding], not on the public controller.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

/// A geometry handle that records the calls the controller makes.
class _RecordingGeometry implements MathFieldGeometry {
  final List<({MathPosition from, bool up})> moves =
      <({MathPosition from, bool up})>[];
  MathPosition? target;

  @override
  bool canMoveVertically(MathPosition from, {required bool up}) =>
      resolveVerticalMove(from, up: up) != null;

  @override
  MathPosition? resolveVerticalMove(MathPosition from, {required bool up}) {
    moves.add((from: from, up: up));
    return target;
  }
}

void main() {
  group('effective read-only', () {
    test('is controller.readOnly or the focused field readOnly', () {
      final controller = MathEditingController(initialLatex: 'x');
      addTearDown(controller.dispose);
      final binding = ControllerHostBinding.of(controller);
      final editable = Object();
      final readOnly = Object();
      binding
        ..registerField(editable, readOnly: false)
        ..registerField(readOnly, readOnly: true);

      check(controller.effectiveReadOnly).isFalse;
      binding.setFieldFocus(readOnly, focused: true);
      check(controller.effectiveReadOnly).isTrue;
      binding.setFieldFocus(readOnly, focused: false);
      check(controller.effectiveReadOnly).isFalse;
      binding.setFieldFocus(editable, focused: true);
      check(controller.effectiveReadOnly).isFalse;

      controller.readOnly = true;
      check(controller.effectiveReadOnly).isTrue;
    });

    test('has no single-registered-field fallback', () {
      final controller = MathEditingController(initialLatex: 'x');
      addTearDown(controller.dispose);
      final binding = ControllerHostBinding.of(controller);
      final readOnly = Object();
      binding.registerField(readOnly, readOnly: true);

      // The old contract gated every controller call from one registered
      // read-only field. Read-only is now per field and only the focused (or
      // originating) field gates its own path.
      check(controller.effectiveReadOnly).isFalse;
      check(binding.readOnlyFor(readOnly)).isTrue;
    });

    test('unregistering the focused field clears its gate', () {
      final controller = MathEditingController(initialLatex: 'x');
      addTearDown(controller.dispose);
      final binding = ControllerHostBinding.of(controller);
      final owner = Object();
      binding
        ..registerField(owner, readOnly: true)
        ..setFieldFocus(owner, focused: true);
      check(controller.effectiveReadOnly).isTrue;

      binding.unregisterField(owner);
      check(controller.effectiveReadOnly).isFalse;
    });
  });

  group('tap-region group', () {
    test('follows the focused field through the binding', () {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      final binding = ControllerHostBinding.of(controller);
      final group = Object();
      final seen = <Object?>[];
      void listen() => seen.add(binding.focusedTapRegionGroup.value);
      binding.focusedTapRegionGroup.addListener(listen);
      addTearDown(() => binding.focusedTapRegionGroup.removeListener(listen));

      binding.setFocusedTapRegionGroup(group);
      binding.setFocusedTapRegionGroup(null);

      check(seen).deepEquals(<Object?>[group, null]);
    });
  });

  group('vertical geometry', () {
    test('moveCursor uses the attached field geometry', () {
      final controller = MathEditingController(initialLatex: 'x+y');
      addTearDown(controller.dispose);
      final binding = ControllerHostBinding.of(controller);
      final owner = Object();
      final geometry = _RecordingGeometry()..target = MathPosition(offset: 1);
      binding.attachGeometry(owner, geometry);

      check(controller.moveCursor(TraversalDirection.down)).isTrue;
      check(geometry.moves.single.up).isFalse;
      check(controller.selection.extent).equals(MathPosition(offset: 1));
    });

    test('moveCursor is a no-op without geometry', () {
      final controller = MathEditingController(initialLatex: 'x');
      addTearDown(controller.dispose);
      check(controller.moveCursor(TraversalDirection.up)).isFalse;
    });
  });

  group('disposal', () {
    test('a disposed controller keeps its inert binding', () {
      final controller = MathEditingController();
      final binding = ControllerHostBinding.of(controller);
      controller.dispose();

      check(ControllerHostBinding.of(controller)).identicalTo(binding);
      check(
        () => binding.focusedTapRegionGroup.addListener(() {}),
        because: 'the binding notifier is disposed',
      ).throws<FlutterError>();

      // Every mutator is inert once the binding is disposed.
      binding
        ..registerField(Object(), readOnly: true)
        ..setFocusedTapRegionGroup(Object());
      check(binding.fieldCount).equals(0);
      check(binding.focusedTapRegionGroup.value).isNull;
    });
  });

  group('transient transaction', () {
    EditorState draft(String value) => EditorState(
      document: MathDocument(
        root: MathSlot(<MathNode>[
          SymbolNode(
            id: 'draft-$value',
            value: value,
            kind: SymbolKind.variable,
          ),
        ]),
      ),
      selection: MathSelection.collapsed(MathPosition(offset: 1)),
    );

    test('entry, apply and commit keep history exact', () {
      final controller = MathEditingController(initialLatex: 'x');
      addTearDown(controller.dispose);
      final binding = ControllerHostBinding.of(controller);
      final baseline = controller.value;

      check(binding.hasTransientEdit).isFalse;
      check(binding.beginTransientEdit(draft('d'))).isTrue;
      check(binding.hasTransientEdit).isTrue;
      check(controller.undoDepth).equals(0);

      check(binding.applyTransientEdit(draft('n'))).isTrue;
      check(controller.undoDepth).equals(0);

      check(binding.commitTransientEdit(draft('c'))).isTrue;
      check(binding.hasTransientEdit).isFalse;
      check(controller.undoDepth).equals(1);

      controller.undo();
      check(controller.value).equals(baseline);
    });

    test('cancel restores the exact baseline and keeps redo', () {
      final controller = MathEditingController(initialLatex: 'x');
      addTearDown(controller.dispose);
      controller.insertSymbol('y');
      controller.undo();
      final binding = ControllerHostBinding.of(controller);
      final baseline = controller.value;
      check(controller.canRedo).isTrue;

      check(binding.beginTransientEdit(draft('d'))).isTrue;
      check(binding.cancelTransientEdit()).isTrue;
      check(controller.value).equals(baseline);
      check(controller.canRedo).isTrue;
      check(binding.cancelTransientEdit()).isFalse;
    });
  });
}
