import 'package:checks/checks.dart';
import 'package:test/test.dart';

void main() {
  test('workspace scaffold is wired up', () {
    check(1 + 1).equals(2);
  });
}
