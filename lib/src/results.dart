import 'dart:convert';

/// The name of the synthetic failure for a run that reported no tests.
const String noTestsRan = 'no tests ran';

/// How one test ended in one zone.
enum TestStatus {
  /// The test passed.
  passed,

  /// The test failed, errored, or could not be loaded.
  failed,

  /// The test was skipped.
  skipped,
}

/// One visible test outcome in one zone.
class TestResult {
  /// Creates a result.
  const TestResult({
    required this.suite,
    required this.name,
    required this.status,
    this.message = '',
  });

  /// The test file path ("" when unknown).
  final String suite;

  /// The full test name.
  final String name;

  /// How the test ended.
  final TestStatus status;

  /// The error message when [status] is [TestStatus.failed].
  final String message;
}

/// All results of one run of the project's tests in one zone.
class ZoneRun {
  /// Creates a run. A run with no [results] gets one synthetic failure.
  factory ZoneRun(String zone, List<TestResult> results) {
    final all = results.isEmpty
        ? const [
            TestResult(
              suite: '',
              name: noTestsRan,
              status: TestStatus.failed,
              message: 'The test run reported no tests.',
            ),
          ]
        : List<TestResult>.unmodifiable(results);
    return ZoneRun._(zone, all);
  }

  ZoneRun._(this.zone, this.results);

  /// The zone name.
  final String zone;

  /// Visible test results, in the order they finished.
  final List<TestResult> results;

  int _count(TestStatus s) => results.where((r) => r.status == s).length;

  /// Number of passed tests.
  int get passed => _count(TestStatus.passed);

  /// Number of failed tests.
  int get failed => _count(TestStatus.failed);

  /// Number of skipped tests.
  int get skipped => _count(TestStatus.skipped);
}

/// Reads the JSON reporter [jsonLines] of one test run in [zone].
///
/// Lines that are not JSON objects are ignored. Hidden passing tests are
/// ignored; a failing `loading <file>` test counts as a failure of that
/// file. A run with no visible tests gets one synthetic "no tests ran"
/// failure.
ZoneRun parseZoneRun(String zone, Iterable<String> jsonLines) {
  final suites = <int, String>{};
  final starts = <int, ({String name, int? suiteId})>{};
  final messages = <int, String>{};
  final results = <TestResult>[];

  for (final line in jsonLines) {
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (decoded is! Map<String, dynamic>) continue;
    final Map<String, dynamic> event = decoded;
    switch (event['type']) {
      case 'suite':
        final suite = event['suite'] as Map<String, dynamic>;
        suites[suite['id'] as int] = (suite['path'] as String?) ?? '';
      case 'testStart':
        final test = event['test'] as Map<String, dynamic>;
        starts[test['id'] as int] = (
          name: test['name'] as String,
          suiteId: test['suiteID'] as int?,
        );
      case 'error':
        messages.putIfAbsent(
          event['testID'] as int,
          () => (event['error'] as String?) ?? '',
        );
      case 'testDone':
        final id = event['testID'] as int;
        final start = starts[id];
        if (start == null) continue;
        final failed = event['result'] != 'success';
        final hidden = event['hidden'] == true;
        if (hidden && !failed) continue;
        final loading = start.name.startsWith('loading ');
        final suite = loading
            ? start.name.substring('loading '.length)
            : suites[start.suiteId] ?? '';
        results.add(
          TestResult(
            suite: suite,
            name: start.name,
            status: failed
                ? TestStatus.failed
                : event['skipped'] == true
                ? TestStatus.skipped
                : TestStatus.passed,
            message: failed ? messages[id] ?? '' : '',
          ),
        );
    }
  }
  return ZoneRun(zone, results);
}

/// A test that fails in one or more zones.
class ZoneFailure {
  /// Creates a failure entry.
  const ZoneFailure({
    required this.suite,
    required this.name,
    required this.zones,
    required this.message,
  });

  /// The test file path.
  final String suite;

  /// The full test name.
  final String name;

  /// Zones where the test failed, in run order.
  final List<String> zones;

  /// The error message from the first failing zone.
  final String message;
}

/// The grouped outcome of all zone runs.
class Matrix {
  /// Creates a matrix.
  const Matrix({
    required this.runs,
    required this.someZones,
    required this.everyZone,
  });

  /// The zone runs, in run order (for the zone lines).
  final List<ZoneRun> runs;

  /// Tests that fail in some zones only, most important first.
  final List<ZoneFailure> someZones;

  /// Tests that fail in every zone that ran.
  final List<ZoneFailure> everyZone;

  /// Whether any test failed in any zone.
  bool get hasFailures => someZones.isNotEmpty || everyZone.isNotEmpty;
}

/// Groups [runs] into zone-specific and everywhere failures.
///
/// A failure is in the every-zone group only when it failed in all
/// [runs]; a failure seen in fewer zones (a crash, a load error) is
/// zone-specific. A skipped test counts as not failing in that zone.
/// "Some zones" is ordered by more failing zones first, then file, then test name.
Matrix groupResults(List<ZoneRun> runs) {
  final failedIn = <(String, String), List<String>>{};
  final messages = <(String, String), String>{};

  for (final run in runs) {
    for (final r in run.results) {
      final key = (r.suite, r.name);
      if (r.status == TestStatus.failed) {
        final zones = failedIn.putIfAbsent(key, () => []);
        if (!zones.contains(run.zone)) zones.add(run.zone);
        messages.putIfAbsent(key, () => r.message);
      }
    }
  }

  final some = <ZoneFailure>[];
  final every = <ZoneFailure>[];
  failedIn.forEach((key, zones) {
    final entry = ZoneFailure(
      suite: key.$1,
      name: key.$2,
      zones: zones,
      message: messages[key] ?? '',
    );
    (zones.length == runs.length ? every : some).add(entry);
  });

  some.sort((a, b) {
    final byCount = b.zones.length.compareTo(a.zones.length);
    if (byCount != 0) return byCount;
    final bySuite = a.suite.compareTo(b.suite);
    return bySuite != 0 ? bySuite : a.name.compareTo(b.name);
  });
  every.sort((a, b) {
    final bySuite = a.suite.compareTo(b.suite);
    return bySuite != 0 ? bySuite : a.name.compareTo(b.name);
  });

  return Matrix(
    runs: List.unmodifiable(runs),
    someZones: List.unmodifiable(some),
    everyZone: List.unmodifiable(every),
  );
}
