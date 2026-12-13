import 'dart:convert';

import 'package:test/test.dart';
import 'package:tz_matrix/tz_matrix.dart';

String _j(Map<String, Object?> m) => jsonEncode(m);

String _suite(int id, String path) => _j({
  'type': 'suite',
  'suite': {'id': id, 'path': path},
});

String _start(int id, String name, int suiteId) => _j({
  'type': 'testStart',
  'test': {'id': id, 'name': name, 'suiteID': suiteId},
});

String _done(
  int id,
  String result, {
  bool skipped = false,
  bool hidden = false,
}) => _j({
  'type': 'testDone',
  'testID': id,
  'result': result,
  'skipped': skipped,
  'hidden': hidden,
});

String _error(int id, String message) => _j({
  'type': 'error',
  'testID': id,
  'error': message,
  'stackTrace': '',
  'isFailure': true,
});

ZoneRun _run(
  String zone,
  Map<String, String> outcomes, {
  String suite = 'a_test.dart',
}) {
  final lines = <String>[_suite(1, suite)];
  var id = 10;
  outcomes.forEach((name, outcome) {
    lines.add(_start(id, name, 1));
    if (outcome == 'fail') lines.add(_error(id, 'boom $name'));
    lines.add(
      _done(
        id,
        outcome == 'fail' ? 'failure' : 'success',
        skipped: outcome == 'skip',
      ),
    );
    id++;
  });
  return parseZoneRun(zone, lines);
}

void main() {
  test('counts passed failed skipped from reporter events', () {
    final run = parseZoneRun('UTC', [
      _suite(1, 'test/a_test.dart'),
      _start(2, 'hidden setup', 1),
      _done(2, 'success', hidden: true),
      _start(3, 'adds', 1),
      _done(3, 'success'),
      _start(4, 'subtracts', 1),
      _error(4, 'Expected: 3\n  Actual: 4'),
      _done(4, 'failure'),
      _start(5, 'later', 1),
      _done(5, 'success', skipped: true),
      'not json at all',
      _j({'type': 'done', 'success': false}),
    ]);
    expect(run.passed, 1);
    expect(run.failed, 1);
    expect(run.skipped, 1);
    final failure = run.results.singleWhere(
      (r) => r.status == TestStatus.failed,
    );
    expect(failure.name, 'subtracts');
    expect(failure.suite, 'test/a_test.dart');
    expect(failure.message, 'Expected: 3\n  Actual: 4');
  });

  test('compile failure and zero tests are failures', () {
    final compile = parseZoneRun('UTC', [
      _suite(1, ''),
      _start(2, 'loading /p/test/bad_test.dart', 1),
      _error(2, 'Failed to load: syntax error'),
      _done(2, 'error', hidden: true),
    ]);
    expect(compile.failed, 1);
    expect(compile.results.single.suite, '/p/test/bad_test.dart');
    expect(compile.results.single.message, contains('syntax error'));

    final empty = parseZoneRun('UTC', [
      _j({'type': 'done', 'success': true}),
    ]);
    expect(empty.failed, 1);
    expect(empty.passed, 0);
    expect(empty.results.single.name, 'no tests ran');
  });

  test('groups some-zone and every-zone failures', () {
    final m = groupResults([
      _run('UTC', {
        'paris': 'pass',
        'broken': 'fail',
        'flaky': 'skip',
        'ok': 'pass',
      }),
      _run('Europe/Paris', {
        'paris': 'fail',
        'broken': 'fail',
        'flaky': 'fail',
        'ok': 'pass',
      }),
      _run('Asia/Kolkata', {
        'paris': 'pass',
        'broken': 'fail',
        'flaky': 'pass',
        'ok': 'pass',
      }),
    ]);
    expect(m.someZones.map((f) => f.name), ['flaky', 'paris']);
    expect(m.someZones.first.zones, ['Europe/Paris']);
    expect(m.everyZone.map((f) => f.name), ['broken']);
    expect(m.everyZone.single.zones, ['UTC', 'Europe/Paris', 'Asia/Kolkata']);
    expect(m.hasFailures, isTrue);
  });

  test('orders some-zone failures by zone count, file, then name', () {
    final m = groupResults([
      _run('A', {'z': 'fail', 'b': 'fail', 'c': 'fail'}, suite: 'x.dart'),
      _run('B', {'z': 'pass', 'b': 'pass', 'c': 'fail'}, suite: 'x.dart'),
      _run('C', {'z': 'pass', 'b': 'pass', 'c': 'pass'}, suite: 'x.dart'),
    ]);
    expect(m.someZones.map((f) => f.name), ['c', 'b', 'z']);
  });

  test('a failure in one zone only is zone-specific, not every-zone', () {
    final m = groupResults([
      _run('UTC', {'t': 'pass'}),
      _run('Europe/Paris', {'test command failed': 'fail'}),
    ]);
    expect(m.someZones.map((f) => f.name), ['test command failed']);
    expect(m.everyZone, isEmpty);
  });
}
