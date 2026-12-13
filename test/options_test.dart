import 'package:test/test.dart';
import 'package:tz_matrix/tz_matrix.dart';

void main() {
  test('defaults to six zones and one job', () {
    final o = parseOptions([]);
    expect(o.zones, [
      'UTC',
      'America/New_York',
      'Europe/Paris',
      'Asia/Kolkata',
      'Pacific/Auckland',
      'America/St_Johns',
    ]);
    expect(o.jobs, 1);
    expect(o.testArgs, isEmpty);
  });

  test('zones, jobs and pass-through args', () {
    final o = parseOptions([
      '--zones',
      'UTC,Europe/Paris',
      '--jobs',
      '3',
      '--',
      '--name',
      'foo',
      '--jobs',
      '9',
    ]);
    expect(o.zones, ['UTC', 'Europe/Paris']);
    expect(o.jobs, 3);
    expect(o.testArgs, ['--name', 'foo', '--jobs', '9']);
  });

  test('a repeated zone runs once', () {
    final o = parseOptions(['--zones', 'UTC,Europe/Paris, UTC']);
    expect(o.zones, ['UTC', 'Europe/Paris']);
  });

  test('rejects bad usage', () {
    for (final args in [
      ['--nope'],
      ['--jobs', '0'],
      ['--jobs', 'x'],
      ['--zones', ''],
      ['--zones', ' , '],
      ['stray'],
    ]) {
      expect(
        () => parseOptions(args),
        throwsA(isA<UsageException>()),
        reason: args.join(' '),
      );
    }
  });
}
