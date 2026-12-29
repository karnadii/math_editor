/// Helpers for reading the 0.2 engine's layout-tree keymaps as rows.
///
/// The engine now keeps bindings on a layout instead of rows of key objects;
/// these helpers recover the binding of a row item without re-parsing slot ids.
library;

import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show KeyBinding, KeyboardLayer, RowItem, RowSpan;

/// Every binding of [layer], in slot order.
List<KeyBinding> layerBindings(KeyboardLayer layer) =>
    layer.bindings.values.toList();

/// The binding shown by [item], or null for a gap.
KeyBinding? bindingOf(RowItem item) {
  if (item is RowSpan) return item.binding;
  return item is KeyBinding ? item : null;
}

/// The bindings of [items], gaps left out.
List<KeyBinding> bindingsOf(Iterable<RowItem> items) => [
  for (final item in items) ?bindingOf(item),
];
