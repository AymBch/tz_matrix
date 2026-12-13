import 'dart:io';

import 'package:path/path.dart' as p;

/// The system's time-zone database, used to check zone names before any run.
class ZoneDatabase {
  /// Creates a database that looks for zone files in [dirs], in order.
  ZoneDatabase(List<String> dirs) : dirs = List.unmodifiable(dirs);

  /// The database at `TZDIR` from [environment], else the usual system
  /// locations (`/usr/share/zoneinfo`, `/var/db/timezone/zoneinfo`).
  factory ZoneDatabase.system({Map<String, String>? environment}) {
    final tzDir = (environment ?? Platform.environment)['TZDIR'];
    return ZoneDatabase(
      tzDir != null && tzDir.isNotEmpty
          ? [tzDir]
          : const ['/usr/share/zoneinfo', '/var/db/timezone/zoneinfo'],
    );
  }

  /// Directories searched for zone files.
  final List<String> dirs;

  /// Whether [zone] names a zone file in one of [dirs].
  ///
  /// Empty names, absolute paths and names with `.` or `..` segments are
  /// never zones.
  bool contains(String zone) {
    if (zone.isEmpty || p.posix.isAbsolute(zone) || p.isAbsolute(zone)) {
      return false;
    }
    final segments = zone.split('/');
    if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) return false;
    return dirs.any(
      (dir) => FileSystemEntity.isFileSync(p.joinAll([dir, ...segments])),
    );
  }

  /// The names in [zones] that are not in the database, in order.
  List<String> unknown(Iterable<String> zones) => [
    for (final zone in zones)
      if (!contains(zone)) zone,
  ];
}
