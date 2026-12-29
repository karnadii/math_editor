/// Touches that say when they happened, as they do on a device.
library;

import 'package:flutter_test/flutter_test.dart';

/// Taps [target], [at] milliseconds after the device was started.
///
/// `tester.tap` gives its touches no time, so they happen as they arrive: how
/// far apart two of them are depends on how busy the test machine is. Use this
/// one where that matters, as for a double tap.
Future<void> touchAt(
  WidgetTester tester,
  Finder target, {
  required int at,
}) async {
  final gesture = await tester.createGesture();
  await gesture.down(
    tester.getCenter(target),
    timeStamp: Duration(milliseconds: at),
  );
  await gesture.up(timeStamp: Duration(milliseconds: at + 40));
  await tester.pump();
}
