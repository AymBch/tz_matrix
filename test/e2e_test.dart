@Tags(['e2e'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Runs the real `tz_matrix` executable against the fixture project.
Future<ProcessResult> _tzMatrix(List<String> args) {
  final root = Directory.current.path;
  return Process.run(Platform.resolvedExecutable, [
    p.join(root, 'bin', 'tz_matrix.dart'),
    ...args,
  ], workingDirectory: p.join(root, 'fixtures', 'paris_project'));
}

void main() {
  test('e2e: paris test fails only in Europe/Paris', () async {
    final result = await _tzMatrix(['--zones', 'UTC,Europe/Paris']);
    final out = result.stdout as String;

    expect(result.exitCode, 1, reason: out + result.stderr.toString());
    final someZones = out.indexOf('Fails only in some zones');
    expect(someZones, isNonNegative, reason: out);
    final section = out.substring(someZones);
    expect(section, contains('paris: day after the October DST change'));
    expect(section, contains('Europe/Paris'));
    expect(section, isNot(contains('always passes')));
    final utcLine = out.split('\n').firstWhere((l) => l.contains('UTC'));
    expect(utcLine, contains('0 failed'));
  });

  test('e2e: UTC only passes with exit 0', () async {
    final result = await _tzMatrix(['--zones', 'UTC']);

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });
}
