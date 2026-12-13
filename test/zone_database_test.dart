import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tz_matrix/tz_matrix.dart';

/// A probe that reports the expected offsets for every zone.
class _HonestProbe implements ZoneProbe {
  @override
  Future<ProbeResult> probe(String zone) async =>
      expectedOffsets[zone] ?? const ProbeResult(540, 540);
}

/// A runner that records every zone it was asked to run.
class _RecordingRunner implements TestProcessRunner {
  final zones = <String>[];

  @override
  Future<TestProcessResult> run(
    List<String> command, {
    required String zone,
    required String workingDirectory,
  }) async {
    zones.add(zone);
    return const TestProcessResult(exitCode: 0, stdoutLines: []);
  }
}

void main() {
  late Directory zoneDir;
  late Directory project;

  setUp(() {
    zoneDir = Directory.systemTemp.createTempSync('tz_db_');
    for (final zone in ['UTC', 'Europe/Paris']) {
      File(p.join(zoneDir.path, zone))
        ..createSync(recursive: true)
        ..writeAsStringSync('TZif');
    }
    project = Directory.systemTemp.createTempSync('tz_project_');
    File(
      p.join(project.path, 'pubspec.yaml'),
    ).writeAsStringSync('name: sample\n');
  });

  tearDown(() {
    zoneDir.deleteSync(recursive: true);
    project.deleteSync(recursive: true);
  });

  test('knows zones that have a file in one of its dirs', () {
    final db = ZoneDatabase([p.join(zoneDir.path, 'missing'), zoneDir.path]);

    expect(db.unknown(['UTC', 'Europe/Paris', 'Mars/Olympus']), [
      'Mars/Olympus',
    ]);
  });

  test('rejects directories and names that escape the database', () {
    final db = ZoneDatabase([zoneDir.path]);

    expect(db.unknown(['Europe', '../etc/passwd', '/etc/passwd', '']), [
      'Europe',
      '../etc/passwd',
      '/etc/passwd',
      '',
    ]);
  });

  test('default dirs come from TZDIR, else the system locations', () {
    expect(ZoneDatabase.system(environment: {'TZDIR': '/opt/tz'}).dirs, [
      '/opt/tz',
    ]);
    expect(ZoneDatabase.system(environment: {}).dirs, [
      '/usr/share/zoneinfo',
      '/var/db/timezone/zoneinfo',
    ]);
  });

  test('unknown zone exits 2 before any run', () async {
    final runner = _RecordingRunner();

    final result = await runMatrix(
      parseOptions(['--zones', 'UTC,Europe/Pariss']),
      probe: _HonestProbe(),
      isWindows: false,
      projectDir: project.path,
      runner: runner,
      zoneDatabase: ZoneDatabase([zoneDir.path]),
    );

    expect(result.exitCode, 2);
    expect(result.output, contains('Europe/Pariss'));
    expect(runner.zones, isEmpty);
  });
}
