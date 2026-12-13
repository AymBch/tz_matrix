import 'package:test/test.dart';
import 'package:tz_matrix/tz_matrix.dart';

TestResult _r(String name, TestStatus s, [String message = '']) => TestResult(
  suite: 'test/a_test.dart',
  name: name,
  status: s,
  message: message,
);

void main() {
  test('sections appear in order with test, file, zones, message', () {
    final matrix = groupResults([
      ZoneRun('UTC', [
        _r('paris', TestStatus.passed),
        _r('broken', TestStatus.failed, 'always bad'),
      ]),
      ZoneRun('Europe/Paris', [
        _r('paris', TestStatus.failed, 'Expected 26\nActual 25'),
        _r('broken', TestStatus.failed, 'always bad'),
        _r('later', TestStatus.skipped),
      ]),
    ]);
    final out = renderReport(matrix);

    expect(out, contains('UTC           1 passed, 1 failed, 0 skipped'));
    expect(out, contains('Europe/Paris  0 passed, 2 failed, 1 skipped'));

    final zoneLine = out.indexOf('Europe/Paris  0 passed');
    final some = out.indexOf('Fails only in some zones');
    final every = out.indexOf('Fails in every zone');
    expect(zoneLine, lessThan(some));
    expect(some, lessThan(every));

    final someBlock = out.substring(some, every);
    expect(someBlock, contains('paris'));
    expect(someBlock, contains('file: test/a_test.dart'));
    expect(someBlock, contains('zones: Europe/Paris'));
    expect(someBlock, contains('Expected 26'));
    expect(someBlock, contains('Actual 25'));
    expect(someBlock, isNot(contains('broken')));
    expect(out.substring(every), contains('broken'));
    expect(out.substring(every), contains('zones: UTC, Europe/Paris'));
  });

  test('empty sections say none', () {
    final out = renderReport(
      groupResults([
        ZoneRun('UTC', [_r('ok', TestStatus.passed)]),
      ]),
    );
    expect(out, contains('Fails only in some zones (0)\n  none'));
    expect(out, contains('Fails in every zone (0)\n  none'));
  });
}
