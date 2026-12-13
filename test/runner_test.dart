import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tz_matrix/tz_matrix.dart';

class _HonestProbe implements ZoneProbe {
  @override
  Future<ProbeResult> probe(String zone) async =>
      expectedOffsets[zone] ?? const ProbeResult(540, 540);
}

/// JSON reporter lines for one passing test, failing in [failIn].
List<String> _events(String zone, {Set<String> failIn = const {}}) {
  final failed = failIn.contains(zone);
  return [
    jsonEncode({
      'type': 'suite',
      'suite': {'id': 0, 'path': 'test/date_test.dart'},
    }),
    jsonEncode({
      'type': 'testStart',
      'test': {'id': 1, 'name': 'adds a day', 'suiteID': 0},
    }),
    if (failed)
      jsonEncode({
        'type': 'error',
        'testID': 1,
        'error': 'Expected: 26 Actual: 25',
      }),
    jsonEncode({
      'type': 'testDone',
      'testID': 1,
      'result': failed ? 'failure' : 'success',
      'skipped': false,
      'hidden': false,
    }),
  ];
}

/// A runner that answers with [_events], with per-zone delays, and records
/// commands and how many runs were in flight at once.
class _FakeRunner implements TestProcessRunner {
  _FakeRunner({this.delays = const {}, this.failIn = const {}});

  final Map<String, int> delays;
  final Set<String> failIn;
  final commands = <List<String>>[];
  var inFlight = 0;
  var maxInFlight = 0;

  @override
  Future<TestProcessResult> run(
    List<String> command, {
    required String zone,
    required String workingDirectory,
  }) async {
    commands.add(command);
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    await Future<void>.delayed(Duration(milliseconds: delays[zone] ?? 0));
    inFlight--;
    return TestProcessResult(
      exitCode: failIn.contains(zone) ? 1 : 0,
      stdoutLines: _events(zone, failIn: failIn),
    );
  }
}

class _MissingToolRunner implements TestProcessRunner {
  @override
  Future<TestProcessResult> run(
    List<String> command, {
    required String zone,
    required String workingDirectory,
  }) => throw TestToolMissing(command.first, 'No such file or directory');
}

class _IoErrorRunner implements TestProcessRunner {
  @override
  Future<TestProcessResult> run(
    List<String> command, {
    required String zone,
    required String workingDirectory,
  }) => throw const FileSystemException('disk gone');
}

void main() {
  late Directory zoneDir;
  late Directory project;

  setUp(() {
    zoneDir = Directory.systemTemp.createTempSync('tz_db_');
    for (final zone in [...defaultZones, 'Asia/Tokyo']) {
      File(p.join(zoneDir.path, zone)).createSync(recursive: true);
    }
    project = Directory.systemTemp.createTempSync('tz_project_');
  });

  tearDown(() {
    zoneDir.deleteSync(recursive: true);
    project.deleteSync(recursive: true);
  });

  void writePubspec(String content) =>
      File(p.join(project.path, 'pubspec.yaml')).writeAsStringSync(content);

  Future<MatrixResult> run(List<String> args, TestProcessRunner runner) =>
      runMatrix(
        parseOptions(args),
        probe: _HonestProbe(),
        isWindows: false,
        projectDir: project.path,
        runner: runner,
        zoneDatabase: ZoneDatabase([zoneDir.path]),
      );

  test('picks flutter or dart test command', () async {
    writePubspec('''
name: app
dependencies:
  flutter:
    sdk: flutter
''');
    final flutterRunner = _FakeRunner();
    await run(['--zones', 'UTC', '--', '--name', 'adds'], flutterRunner);

    writePubspec('''
name: pkg
dependencies:
  path: ^1.9.0
''');
    final dartRunner = _FakeRunner();
    await run(['--zones', 'UTC'], dartRunner);

    expect(flutterRunner.commands.single, [
      'flutter',
      'test',
      '--reporter',
      'json',
      '--name',
      'adds',
    ]);
    expect(dartRunner.commands.single, ['dart', 'test', '--reporter', 'json']);
  });

  test('finds the Flutter SDK in inline and commented pubspecs', () {
    for (final dependency in [
      '  flutter: {sdk: flutter}',
      '  flutter: { sdk: "flutter" }',
      '  flutter:\n    sdk: flutter # the SDK',
      "  flutter:\n    sdk: 'flutter'",
    ]) {
      final pubspec = 'name: app\ndependencies:\n$dependency\n';
      expect(testCommand(pubspec, []).first, 'flutter', reason: pubspec);
    }
    for (final pubspec in [
      'name: pkg\n# sdk: flutter\n',
      'name: pkg\nenvironment:\n  sdk: ^3.11.0\n  flutter: ">=3.41.0"\n',
    ]) {
      expect(testCommand(pubspec, []).first, 'dart', reason: pubspec);
    }
  });

  test('missing project exits 2', () async {
    final runner = _FakeRunner();

    final result = await run(['--zones', 'UTC'], runner);

    expect(result.exitCode, 2);
    expect(result.output, contains('pubspec.yaml'));
    expect(runner.commands, isEmpty);
  });

  test('missing test tool exits 2', () async {
    writePubspec('name: pkg\n');

    final result = await run(['--zones', 'UTC'], _MissingToolRunner());

    expect(result.exitCode, 2);
    expect(result.output, contains('dart'));
  });

  test('exit 0 when all pass, 1 when a test fails in a zone', () async {
    writePubspec('name: pkg\n');

    final pass = await run(['--zones', 'UTC,Europe/Paris'], _FakeRunner());
    final fail = await run([
      '--zones',
      'UTC,Europe/Paris',
    ], _FakeRunner(failIn: {'Europe/Paris'}));

    expect(pass.exitCode, 0);
    expect(fail.exitCode, 1);
    expect(fail.output, contains('Fails only in some zones (1)'));
    expect(fail.output, contains('zones: Europe/Paris'));
  });

  test('a test command that exits non-zero with no failures fails', () async {
    writePubspec('name: pkg\n');
    final runner = _ExitOnlyRunner();

    final result = await run(['--zones', 'UTC'], runner);

    expect(result.exitCode, 1);
    expect(result.output, contains('exited with code 255'));
  });

  test('a test command that dies before any test shows its error', () async {
    writePubspec('name: pkg\n');

    final result = await run(['--zones', 'UTC'], _NoTestsRunner());

    expect(result.exitCode, 1);
    expect(result.output, contains('exited with code 65'));
    expect(result.output, contains('Could not find package `test`'));
    expect(result.output, contains('from stderr'));
  });

  test('output that is not valid UTF-8 does not crash the run', () async {
    final result = await const IoTestProcessRunner().run(
      ['printf', r'\377\n'],
      zone: 'UTC',
      workingDirectory: project.path,
    );

    expect(result.exitCode, 0);
    expect(result.stdoutLines, hasLength(1));
  }, testOn: 'mac-os || linux');

  test('jobs limit concurrency and keep zone order', () async {
    writePubspec('name: pkg\n');
    // Later zones finish first, so completion order differs from zone order.
    final runner = _FakeRunner(
      delays: {
        'UTC': 60,
        'America/New_York': 40,
        'Europe/Paris': 20,
        'Asia/Kolkata': 5,
      },
    );

    final result = await run([
      '--jobs',
      '2',
      '--zones',
      'UTC,America/New_York,Europe/Paris,Asia/Kolkata',
    ], runner);

    expect(runner.maxInFlight, 2);
    final zoneLines = LineSplitter.split(
      result.output,
    ).takeWhile((l) => l.isNotEmpty).map((l) => l.split(' ').first).toList();
    expect(zoneLines, [
      'UTC',
      'America/New_York',
      'Europe/Paris',
      'Asia/Kolkata',
    ]);
  });

  test(
    'flutter project with jobs above 1 prints no warning (parallel runs are safe)',
    () async {
      writePubspec('name: app\ndependencies:\n  flutter:\n    sdk: flutter\n');

      final parallel = await run([
        '--jobs',
        '2',
        '--zones',
        'UTC',
      ], _FakeRunner());
      final serial = await run(['--zones', 'UTC'], _FakeRunner());

      expect(parallel.output, isNot(contains('Warning')));
      expect(serial.output, isNot(contains('Warning')));
    },
  );

  test('an unreadable pubspec exits 2', () async {
    File(
      p.join(project.path, 'pubspec.yaml'),
    ).writeAsBytesSync([0xff, 0xfe, 0xfd]);

    final result = await run(['--zones', 'UTC'], _FakeRunner());

    expect(result.exitCode, 2);
    expect(result.output, contains('pubspec.yaml'));
  });

  test('an I/O error from the test runner exits 2', () async {
    writePubspec('name: pkg\n');

    final result = await run(['--zones', 'UTC'], _IoErrorRunner());

    expect(result.exitCode, 2);
    expect(result.output, contains('disk gone'));
  });
}

class _ExitOnlyRunner implements TestProcessRunner {
  @override
  Future<TestProcessResult> run(
    List<String> command, {
    required String zone,
    required String workingDirectory,
  }) async => TestProcessResult(
    exitCode: 255,
    stdoutLines: _events(zone),
    stderr: 'crashed',
  );
}

class _NoTestsRunner implements TestProcessRunner {
  @override
  Future<TestProcessResult> run(
    List<String> command, {
    required String zone,
    required String workingDirectory,
  }) async => const TestProcessResult(
    exitCode: 65,
    stdoutLines: ['Could not find package `test` or file `test:test`'],
    stderr: 'from stderr',
  );
}
