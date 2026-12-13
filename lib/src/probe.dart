import 'dart:io';

import 'package:path/path.dart' as p;

/// The UTC offsets, in minutes, that a process sees in one zone.
class ProbeResult {
  /// Creates a result from the January and July offsets in minutes.
  const ProbeResult(this.januaryOffset, this.julyOffset);

  /// The UTC offset in minutes on 15 January at noon local time.
  final int januaryOffset;

  /// The UTC offset in minutes on 15 July at noon local time.
  final int julyOffset;

  /// The offsets the current process sees.
  factory ProbeResult.local() => ProbeResult(
    DateTime(2026, 1, 15, 12).timeZoneOffset.inMinutes,
    DateTime(2026, 7, 15, 12).timeZoneOffset.inMinutes,
  );

  @override
  bool operator ==(Object other) =>
      other is ProbeResult &&
      other.januaryOffset == januaryOffset &&
      other.julyOffset == julyOffset;

  @override
  int get hashCode => Object.hash(januaryOffset, julyOffset);

  @override
  String toString() =>
      'January ${_format(januaryOffset)}, July ${_format(julyOffset)}';
}

String _format(int minutes) {
  final sign = minutes < 0 ? '-' : '+';
  final abs = minutes.abs();
  final hours = (abs ~/ 60).toString().padLeft(2, '0');
  final mins = (abs % 60).toString().padLeft(2, '0');
  return 'UTC$sign$hours:$mins';
}

/// Expected offsets of the default zones under current rules.
const Map<String, ProbeResult> expectedOffsets = {
  'UTC': ProbeResult(0, 0),
  'America/New_York': ProbeResult(-300, -240),
  'Europe/Paris': ProbeResult(60, 120),
  'Asia/Kolkata': ProbeResult(330, 330),
  'Pacific/Auckland': ProbeResult(780, 720),
  'America/St_Johns': ProbeResult(-210, -150),
};

/// Zone names that are at UTC+0 all year: the UTC aliases, and places such as
/// Atlantic/Reykjavik and Africa/Accra.
const Set<String> utcLikeZones = {
  'UTC',
  'GMT',
  'GMT+0',
  'GMT-0',
  'GMT0',
  'Greenwich',
  'UCT',
  'Universal',
  'Zulu',
  'Etc/GMT',
  'Etc/GMT+0',
  'Etc/GMT-0',
  'Etc/GMT0',
  'Etc/Greenwich',
  'Etc/UCT',
  'Etc/UTC',
  'Etc/Universal',
  'Etc/Zulu',
  'Africa/Abidjan',
  'Africa/Accra',
  'Africa/Bamako',
  'Africa/Banjul',
  'Africa/Bissau',
  'Africa/Conakry',
  'Africa/Dakar',
  'Africa/Freetown',
  'Africa/Lome',
  'Africa/Monrovia',
  'Africa/Nouakchott',
  'Africa/Ouagadougou',
  'Africa/Sao_Tome',
  'Africa/Timbuktu',
  'America/Danmarkshavn',
  'Atlantic/Reykjavik',
  'Atlantic/St_Helena',
  'Iceland',
};

/// Thrown when the probe process cannot run or prints no offsets.
class ProbeException implements Exception {
  /// Creates a probe error with a human-readable [message].
  ProbeException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'ProbeException: $message';
}

/// Reports the UTC offsets a child process sees when run in a zone.
abstract interface class ZoneProbe {
  /// Runs the probe in [zone]. Throws [ProbeException] when it cannot.
  Future<ProbeResult> probe(String zone);
}

const String _probeSource = '''
void main() {
  print('\${DateTime(2026, 1, 15, 12).timeZoneOffset.inMinutes} '
      '\${DateTime(2026, 7, 15, 12).timeZoneOffset.inMinutes}');
}
''';

/// A [ZoneProbe] that runs a tiny Dart program with `TZ` set to the zone.
class ProcessZoneProbe implements ZoneProbe {
  /// Creates a probe that runs [dartExecutable] (default: the running VM
  /// when it is `dart`, else `dart` on the PATH).
  ProcessZoneProbe({String? dartExecutable})
    : dartExecutable = dartExecutable ?? _defaultDart();

  /// The Dart executable used to run the probe program.
  final String dartExecutable;

  static String _defaultDart() {
    final vm = Platform.resolvedExecutable;
    return p.basenameWithoutExtension(vm) == 'dart' ? vm : 'dart';
  }

  @override
  Future<ProbeResult> probe(String zone) async {
    final dir = await Directory.systemTemp.createTemp('tz_matrix_probe_');
    try {
      final script = File(p.join(dir.path, 'probe.dart'));
      await script.writeAsString(_probeSource);
      final ProcessResult result;
      try {
        result = await Process.run(
          dartExecutable,
          [script.path],
          environment: {'TZ': zone},
        );
      } on ProcessException catch (e) {
        throw ProbeException('Could not start $dartExecutable: ${e.message}');
      }
      final match = RegExp(
        r'^(-?\d+) (-?\d+)\s*$',
        multiLine: true,
      ).firstMatch(result.stdout as String);
      if (result.exitCode != 0 || match == null) {
        throw ProbeException(
          'The zone probe for $zone failed (exit ${result.exitCode}): '
          '${(result.stderr as String).trim()}',
        );
      }
      return ProbeResult(int.parse(match[1]!), int.parse(match[2]!));
    } finally {
      await dir.delete(recursive: true);
    }
  }
}

/// Checks a probe [result] for [zone]; returns an error message, or null
/// when the zone took effect.
///
/// A default zone must match [expectedOffsets]. A UTC-like zone must be
/// UTC. Any other zone must not be UTC. On Windows ([isWindows]) a result
/// equal to [hostOffsets] means the zone did not change, even when it
/// matches the expected offsets, and the message suggests WSL or Linux CI.
String? checkProbe(
  String zone,
  ProbeResult result, {
  required bool isWindows,
  required ProbeResult hostOffsets,
}) {
  const utc = ProbeResult(0, 0);
  final expected =
      expectedOffsets[zone] ?? (utcLikeZones.contains(zone) ? utc : null);
  String? problem;
  if (isWindows && result == hostOffsets) {
    problem = 'the probe saw this machine\'s own offsets ($result)';
  } else if (expected != null && result != expected) {
    problem = 'expected $expected, the probe saw $result';
  } else if (expected == null && result == utc) {
    problem = 'the probe saw UTC, so the zone did not take effect';
  }
  if (problem == null) return null;
  final hint = isWindows
      ? '\nThe time zone cannot be changed for a process on Windows. '
            'Run tz_matrix in WSL or on Linux CI.'
      : '';
  return 'Zone $zone did not take effect: $problem.$hint';
}
