import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'options.dart';
import 'probe.dart';
import 'report.dart';
import 'results.dart';
import 'zones.dart';

/// Whether parallel `flutter test` runs in one project are unsafe, so a
/// Flutter project with more than one job gets a warning. Off, because 3 of 3
/// tries were safe; see "Running Flutter zones in parallel" in the README.
const bool warnParallelFlutter = false;

/// The output of one test-command child process.
class TestProcessResult {
  /// Creates a result.
  const TestProcessResult({
    required this.exitCode,
    required this.stdoutLines,
    this.stderr = '',
  });

  /// The child's exit code.
  final int exitCode;

  /// The child's standard output, one entry per line.
  final List<String> stdoutLines;

  /// The child's standard error.
  final String stderr;
}

/// Thrown by a [TestProcessRunner] when the test tool cannot be started.
class TestToolMissing implements Exception {
  /// Creates the error for [tool].
  TestToolMissing(this.tool, [this.detail = '']);

  /// The executable that could not be started.
  final String tool;

  /// Extra detail from the operating system.
  final String detail;

  @override
  String toString() => 'TestToolMissing: $tool $detail';
}

/// Runs the project's test command in one zone.
abstract interface class TestProcessRunner {
  /// Runs [command] in [workingDirectory] with the time zone set to [zone].
  ///
  /// Throws [TestToolMissing] when the executable cannot be started.
  Future<TestProcessResult> run(
    List<String> command, {
    required String zone,
    required String workingDirectory,
  });
}

/// A [TestProcessRunner] that starts a real child process with `TZ` set.
class IoTestProcessRunner implements TestProcessRunner {
  /// Creates the runner.
  const IoTestProcessRunner();

  @override
  Future<TestProcessResult> run(
    List<String> command, {
    required String zone,
    required String workingDirectory,
  }) async {
    final Process process;
    try {
      process = await Process.start(
        command.first,
        command.sublist(1),
        workingDirectory: workingDirectory,
        environment: {'TZ': zone},
        runInShell: Platform.isWindows,
      );
    } on ProcessException catch (e) {
      throw TestToolMissing(command.first, e.message);
    }
    unawaited(process.stdin.close());
    final stdoutLines = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .toList();
    final stderr = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final exitCode = await process.exitCode;
    return TestProcessResult(
      exitCode: exitCode,
      stdoutLines: await stdoutLines,
      stderr: await stderr,
    );
  }
}

/// What a whole tz_matrix run produced.
class MatrixResult {
  /// Creates a result.
  const MatrixResult(this.exitCode, this.output);

  /// 0: all tests pass in all zones. 1: a test failed in a zone.
  /// 2: wrong usage, or the tests cannot run.
  final int exitCode;

  /// Text for the user: the report, or the reason for exit code 2.
  final String output;
}

/// The test command for the project whose `pubspec.yaml` is [pubspec].
///
/// A project that depends on the Flutter SDK uses `flutter test`, any other
/// `dart test`; both with the JSON reporter, then [testArgs] unchanged.
List<String> testCommand(String pubspec, List<String> testArgs) {
  final flutter = _dependsOnFlutter(pubspec);
  return [
    flutter ? 'flutter' : 'dart',
    'test',
    '--reporter',
    'json',
    ...testArgs,
  ];
}

/// Matches `sdk: flutter` on its own line or inline (`{sdk: flutter}`), with
/// or without quotes or a trailing comment, but not inside a comment.
final RegExp _flutterSdk = RegExp(
  r'''^[^#\n]*\bsdk:[ \t]*["']?flutter["']?[ \t]*(?:[,}#\r].*)?$''',
  multiLine: true,
);

bool _dependsOnFlutter(String pubspec) => _flutterSdk.hasMatch(pubspec);

/// Runs the project in [projectDir] once per zone of [options].
///
/// Checks every zone name against [zoneDatabase] and probes every zone
/// with [probe] before any test runs; runs at most `options.jobs` zones at
/// once with [runner]; reports in zone order. [hostOffsets] are this
/// machine's own offsets (default: those of the current process).
Future<MatrixResult> runMatrix(
  Options options, {
  required ZoneProbe probe,
  required bool isWindows,
  required String projectDir,
  required TestProcessRunner runner,
  required ZoneDatabase zoneDatabase,
  ProbeResult? hostOffsets,
}) async {
  if (options.help) return const MatrixResult(0, usageText);

  // Windows has no zone database; the probe reports that case with the WSL
  // hint instead.
  final unknown = isWindows ? <String>[] : zoneDatabase.unknown(options.zones);
  if (unknown.isNotEmpty) {
    return MatrixResult(
      2,
      'Unknown time zone${unknown.length == 1 ? '' : 's'}: '
      '${unknown.join(', ')}.\n'
      'Zone names come from the zone database in '
      '${zoneDatabase.dirs.join(' or ')}, e.g. Europe/Paris.',
    );
  }

  final pubspecFile = File(p.join(projectDir, 'pubspec.yaml'));
  if (!pubspecFile.existsSync()) {
    return MatrixResult(
      2,
      'No pubspec.yaml in $projectDir. Run tz_matrix in a Dart or Flutter '
      'project folder.\n\n$usageText',
    );
  }
  final String pubspec;
  try {
    pubspec = await pubspecFile.readAsString();
  } on IOException catch (e) {
    return MatrixResult(2, 'Could not read ${pubspecFile.path}: $e');
  } on FormatException catch (e) {
    return MatrixResult(2, 'Could not read ${pubspecFile.path}: ${e.message}');
  }
  final command = testCommand(pubspec, options.testArgs);

  final host = hostOffsets ?? ProbeResult.local();
  final List<String?> problems;
  try {
    problems = await _pool(options.jobs, options.zones, (zone) async {
      final result = await probe.probe(zone);
      return checkProbe(zone, result, isWindows: isWindows, hostOffsets: host);
    });
  } on ProbeException catch (e) {
    return MatrixResult(2, e.message);
  } on IOException catch (e) {
    return MatrixResult(2, 'Could not probe the zones: $e');
  }
  final failedProbes = problems.whereType<String>().toList();
  if (failedProbes.isNotEmpty) {
    return MatrixResult(2, failedProbes.join('\n'));
  }

  final out = StringBuffer();
  if (warnParallelFlutter && options.jobs > 1 && command.first == 'flutter') {
    out.writeln(
      'Warning: parallel flutter test runs in one project may interfere. '
      'Use --jobs 1 if results look wrong.\n',
    );
  }

  final List<ZoneRun> runs;
  try {
    runs = await _pool(options.jobs, options.zones, (zone) async {
      final result = await runner.run(
        command,
        zone: zone,
        workingDirectory: projectDir,
      );
      return _zoneRun(zone, result);
    });
  } on TestToolMissing catch (e) {
    return MatrixResult(
      2,
      'Could not start ${e.tool}. Is it installed and on the PATH? '
              '${e.detail}'
          .trimRight(),
    );
  } on IOException catch (e) {
    return MatrixResult(2, 'Could not run the tests: $e');
  }

  final matrix = groupResults(runs);
  out.write(renderReport(matrix));
  return MatrixResult(matrix.hasFailures ? 1 : 0, out.toString());
}

/// Reads one child's output; a non-zero exit with no failing test still
/// counts as a failure, never a pass.
///
/// When the command failed before any test ran, the failure shows what the
/// command printed, for example that `package:test` is missing.
ZoneRun _zoneRun(String zone, TestProcessResult result) {
  final run = parseZoneRun(zone, result.stdoutLines);
  if (result.exitCode == 0) return run;
  final noTests = run.results.every(
    (r) => r.suite.isEmpty && r.name == noTestsRan,
  );
  if (run.failed > 0 && !noTests) return run;
  final printed = [
    ...result.stdoutLines.where((line) => !line.startsWith('{')),
    result.stderr,
  ].join('\n').trim();
  return ZoneRun(zone, [
    if (!noTests) ...run.results,
    TestResult(
      suite: '',
      name: noTests ? noTestsRan : 'test command failed',
      status: TestStatus.failed,
      message: 'The test command exited with code ${result.exitCode}.\n$printed'
          .trimRight(),
    ),
  ]);
}

/// Runs [task] for each of [zones], at most [jobs] at once; results keep
/// the order of [zones].
Future<List<T>> _pool<T>(
  int jobs,
  List<String> zones,
  Future<T> Function(String zone) task,
) async {
  final results = List<T?>.filled(zones.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < zones.length) {
      final i = next++;
      results[i] = await task(zones[i]);
    }
  }

  final workers = jobs < zones.length ? jobs : zones.length;
  await Future.wait([for (var w = 0; w < workers; w++) worker()]);
  return results.cast<T>();
}
