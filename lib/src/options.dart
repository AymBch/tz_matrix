import 'package:args/args.dart';

/// The six zones used when no `--zones` flag is given.
const List<String> defaultZones = [
  'UTC',
  'America/New_York',
  'Europe/Paris',
  'Asia/Kolkata',
  'Pacific/Auckland',
  'America/St_Johns',
];

/// Thrown when the command line is wrong. The CLI maps it to exit code 2.
class UsageException implements Exception {
  /// Creates a usage error with a human-readable [message].
  UsageException(this.message);

  /// What is wrong with the command line.
  final String message;

  @override
  String toString() => 'UsageException: $message';
}

/// Usage text for the command line.
const String usageText = '''
Usage: dart run tz_matrix [options] [-- <test arguments>]

Runs the project's tests once per time zone.

  -z, --zones=<a,b,...>   Comma-separated zone names (default: six zones).
  -j, --jobs=<n>          Zones to run at once (default: 1).
  -h, --help              Show this help.

Everything after "--" is passed to the test command unchanged.''';

/// Parsed command-line options.
class Options {
  /// Creates options.
  const Options({
    required this.zones,
    required this.jobs,
    required this.testArgs,
    this.help = false,
  });

  /// Zone names to run, in order.
  final List<String> zones;

  /// How many zones run at once.
  final int jobs;

  /// Arguments passed unchanged to the test command.
  final List<String> testArgs;

  /// Whether `--help` was requested.
  final bool help;
}

final ArgParser _parser = ArgParser()
  ..addOption('zones', abbr: 'z')
  ..addOption('jobs', abbr: 'j', defaultsTo: '1')
  ..addFlag('help', abbr: 'h', negatable: false);

/// Parses [args] into [Options].
///
/// Throws [UsageException] for an unknown flag, a non-positive `--jobs`,
/// an empty zone list or stray positional arguments.
Options parseOptions(List<String> args) {
  final separator = args.indexOf('--');
  final ours = separator < 0 ? args : args.sublist(0, separator);
  final testArgs = separator < 0
      ? const <String>[]
      : List<String>.unmodifiable(args.sublist(separator + 1));

  final ArgResults results;
  try {
    results = _parser.parse(ours);
  } on FormatException catch (e) {
    throw UsageException(e.message);
  }
  if (results.rest.isNotEmpty) {
    throw UsageException('Unexpected argument: ${results.rest.first}');
  }

  final jobs = int.tryParse(results['jobs'] as String);
  if (jobs == null || jobs < 1) {
    throw UsageException('--jobs must be a whole number of 1 or more.');
  }

  final zonesValue = results['zones'] as String?;
  final List<String> zones;
  if (zonesValue == null) {
    zones = defaultZones;
  } else {
    zones = zonesValue
        .split(',')
        .map((z) => z.trim())
        .where((z) => z.isNotEmpty)
        .toSet() // a repeated zone runs once
        .toList();
    if (zones.isEmpty) {
      throw UsageException('--zones needs at least one zone name.');
    }
  }

  return Options(
    zones: List.unmodifiable(zones),
    jobs: jobs,
    testArgs: testArgs,
    help: results['help'] as bool,
  );
}
