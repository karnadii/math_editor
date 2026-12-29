import 'dart:io' show ProcessInfo;

/// Returns the current process resident set size on native targets.
int? readResidentBytes() => ProcessInfo.currentRss;
