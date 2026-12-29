import 'dart:convert' show jsonEncode;

import 'package:integration_test/integration_test_driver.dart';

/// Prints one `FLOW <entry>` line per integration flow and one
/// `BENCH <name> <json>` line per benchmark report on the host running
/// `flutter drive`, so
/// web runs show the same report as desktop runs.
Future<void> main() => integrationDriver(
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    // Keep the driver's default JSON report alongside the flow lines.
    await writeResponseData(data);
    final flows = data?['flows'];
    if (flows is List<dynamic>) {
      for (final entry in flows) {
        // The driver is a host CLI: print is its output interface.
        // ignore: avoid_print
        print('FLOW $entry');
      }
    }
    final bench = data?['bench'];
    if (bench is Map<String, dynamic>) {
      for (final entry in bench.entries) {
        // ignore: avoid_print
        print('BENCH ${entry.key} ${jsonEncode(entry.value)}');
      }
    }
  },
);
