/// Which panel shows on a keyboard, and what its panels remember.
///
/// A standalone keyboard has its own [KeyboardPanels]. A hosting
/// `MathKeyboardViewInsets` shares one through [KeyboardPanelsScope], so what
/// was used and copied last survives the keyboard going away between fields.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Something that takes the place of the keys, or stands above them.
enum MathKeyboardPanel {
  /// The person's choices for the keyboard.
  options,

  /// The languages of the regular keyboard.
  languages,

  /// The search over functions, structures and symbols.
  search,

  /// Moving the caret, selecting, copying and pasting.
  editing,

  /// What was copied last.
  clipboard,

  /// The pointing stick and the radial menu, above the live keys.
  controls,
}

/// The open panel, the last picks of the search, and the copied formulas.
class KeyboardPanels extends ChangeNotifier {
  /// Creates the state of a keyboard without an open panel.
  KeyboardPanels({DateTime Function()? now}) : clipboard = CopiedFormulas(now);

  /// The most picks that are remembered.
  static const int _maxRecents = 8;

  /// The formulas copied last.
  final CopiedFormulas clipboard;

  /// The open panel, or null while the keys show.
  MathKeyboardPanel? get open => _open;
  MathKeyboardPanel? _open;

  /// The group the search starts at, or null for the top.
  String? get searchGroup => _searchGroup;
  String? _searchGroup;

  /// Ids of the templates picked last, the newest first.
  List<String> get recentIds => _recentIds;
  List<String> _recentIds = const <String>[];

  /// Shows [panel]; [group] is where the search starts.
  void show(MathKeyboardPanel panel, {String? group}) {
    if (_open == panel && _searchGroup == group) return;
    _open = panel;
    _searchGroup = group;
    notifyListeners();
  }

  /// Goes back to the keys.
  void close() {
    if (_open == null) return;
    _open = null;
    _searchGroup = null;
    notifyListeners();
  }

  /// Puts the template [id] at the front of [recentIds].
  void remember(String id) {
    _recentIds = List<String>.unmodifiable(
      <String>[
        id,
        ..._recentIds.where((other) => other != id),
      ].take(_maxRecents),
    );
    notifyListeners();
  }
}

/// The formulas copied while a keyboard was there, kept in memory for an hour.
class CopiedFormulas {
  /// Creates an empty list; [now] is the clock.
  CopiedFormulas([DateTime Function()? now]) : _now = now ?? DateTime.now;

  static const int _maxEntries = 20;
  static const Duration _lifetime = Duration(hours: 1);

  final DateTime Function() _now;
  final List<({String latex, DateTime at})> _entries =
      <({String latex, DateTime at})>[];

  /// The LaTeX of each formula, the newest first.
  List<String> get values {
    final oldest = _now().subtract(_lifetime);
    _entries.removeWhere((entry) => entry.at.isBefore(oldest));
    return <String>[for (final entry in _entries) entry.latex];
  }

  /// Puts [latex] at the front.
  void add(String latex) {
    if (latex.trim().isEmpty) return;
    _entries
      ..removeWhere((entry) => entry.latex == latex)
      ..insert(0, (latex: latex, at: _now()))
      ..length = math.min(_entries.length, _maxEntries);
  }

  /// Forgets every formula.
  void clear() => _entries.clear();
}

/// Hands a host's [KeyboardPanels] to its keyboard.
class KeyboardPanelsScope extends InheritedWidget {
  /// Shares [panels] with the keyboard in [child].
  const KeyboardPanelsScope({
    super.key,
    required this.panels,
    required this.isPrivateField,
    required super.child,
  });

  /// The state the host owns.
  final KeyboardPanels panels;

  /// Whether the focused field asks for its copies not to be kept.
  final bool Function() isPrivateField;

  /// The scope above [context], if any.
  static KeyboardPanelsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KeyboardPanelsScope>();

  @override
  bool updateShouldNotify(KeyboardPanelsScope oldWidget) =>
      !identical(panels, oldWidget.panels);
}
