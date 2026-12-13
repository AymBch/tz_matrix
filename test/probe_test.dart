import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tz_matrix/tz_matrix.dart';

/// A probe that returns fixed offsets per zone, else [fallback].
class _FakeProbe implements ZoneProbe {
  _FakeProbe(this.offsets, {this.fallback = const ProbeResult(0, 0)});

  final Map<String, ProbeResult> offsets;
  final ProbeResult fallback;

  @override
  Future<ProbeResult> probe(String zone) async => offsets[zone] ?? fallback;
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
  late _RecordingRunner runner;

  setUp(() {
    zoneDir = Directory.systemTemp.createTempSync('tz_db_');
    for (final zone in [
      'UTC',
      'GMT',
      'Europe/Paris',
      'Asia/Tokyo',
      'America/New_York',
    ]) {
      File(p.join(zoneDir.path, zone)).createSync(recursive: true);
    }
    project = Directory.systemTemp.createTempSync('tz_project_');
    File(
      p.join(project.path, 'pubspec.yaml'),
    ).writeAsStringSync('name: sample\n');
    runner = _RecordingRunner();
  });

  tearDown(() {
    zoneDir.deleteSync(recursive: true);
    project.deleteSync(recursive: true);
  });

  Future<MatrixResult> run(
    String zones,
    ZoneProbe probe, {
    bool isWindows = false,
    ProbeResult hostOffsets = const ProbeResult(60, 120),
  }) => runMatrix(
    parseOptions(['--zones', zones]),
    probe: probe,
    isWindows: isWindows,
    projectDir: project.path,
    runner: runner,
    zoneDatabase: ZoneDatabase([zoneDir.path]),
    hostOffsets: hostOffsets,
  );

  test('mismatched probe stops the run with exit 2', () async {
    // Paris silently stayed on UTC.
    final result = await run('UTC,Europe/Paris', _FakeProbe({}));

    expect(result.exitCode, 2);
    expect(result.output, contains('Europe/Paris'));
    expect(result.output, isNot(contains('Zone UTC')));
    expect(runner.zones, isEmpty);
  });

  test('custom zone that probes as UTC stops the run with exit 2', () async {
    final result = await run('Asia/Tokyo', _FakeProbe({}));

    expect(result.exitCode, 2);
    expect(result.output, contains('Asia/Tokyo'));
    expect(runner.zones, isEmpty);
  });

  test('custom UTC-like zone may be UTC, custom zone off UTC runs', () async {
    final result = await run(
      'GMT,Asia/Tokyo',
      _FakeProbe({'Asia/Tokyo': const ProbeResult(540, 540)}),
    );

    expect(result.exitCode, isNot(2), reason: result.output);
    expect(runner.zones, ['GMT', 'Asia/Tokyo']);
  });

  test('a zone that really is at UTC+0 may probe as UTC', () {
    const utc = ProbeResult(0, 0);
    const host = ProbeResult(60, 120);
    for (final zone in ['Atlantic/Reykjavik', 'Africa/Accra', 'Etc/GMT+0']) {
      expect(
        checkProbe(zone, utc, isWindows: false, hostOffsets: host),
        isNull,
        reason: zone,
      );
      expect(
        checkProbe(zone, host, isWindows: false, hostOffsets: host),
        contains(zone),
      );
    }
  });

  test('windows probe failure suggests WSL or Linux CI', () async {
    // On Windows TZ is ignored: every zone sees the machine's own offsets.
    const host = ProbeResult(-300, -240);
    final result = await run(
      'Asia/Tokyo',
      _FakeProbe({}, fallback: host),
      isWindows: true,
      hostOffsets: host,
    );

    expect(result.exitCode, 2);
    expect(result.output, contains('Asia/Tokyo'));
    expect(result.output, contains('WSL'));
    expect(result.output, contains('Linux CI'));
    expect(runner.zones, isEmpty);
  });

  test('windows with no zoneinfo dir still shows the WSL message', () async {
    const host = ProbeResult(-300, -240);
    final result = await runMatrix(
      parseOptions(['--zones', 'UTC,Europe/Paris']),
      probe: _FakeProbe({}, fallback: host),
      isWindows: true,
      projectDir: project.path,
      runner: runner,
      zoneDatabase: ZoneDatabase(['/nonexistent/zoneinfo']),
      hostOffsets: host,
    );

    expect(result.exitCode, 2);
    expect(result.output, isNot(contains('Unknown time zone')));
    expect(result.output, contains('WSL'));
    expect(runner.zones, isEmpty);
  });

  test('windows host in the expected zone is still not checked', () {
    const paris = ProbeResult(60, 120);
    final message = checkProbe(
      'Europe/Paris',
      paris,
      isWindows: true,
      hostOffsets: paris,
    );

    expect(message, contains('Linux CI'));
    expect(
      checkProbe('Europe/Paris', paris, isWindows: false, hostOffsets: paris),
      isNull,
    );
  });

  test('a probe that cannot run exits 2', () async {
    final result = await runMatrix(
      parseOptions(['--zones', 'UTC']),
      probe: ProcessZoneProbe(dartExecutable: 'no-such-dart-binary'),
      isWindows: false,
      projectDir: project.path,
      runner: runner,
      zoneDatabase: ZoneDatabase([zoneDir.path]),
    );

    expect(result.exitCode, 2);
    expect(result.output, contains('no-such-dart-binary'));
    expect(runner.zones, isEmpty);
  });

  test('process probe sees the zone set for the child', () async {
    final probe = ProcessZoneProbe();

    expect(await probe.probe('Europe/Paris'), const ProbeResult(60, 120));
    expect(
      await probe.probe('America/St_Johns'),
      const ProbeResult(-210, -150),
    );
  }, testOn: 'mac-os || linux');
}
