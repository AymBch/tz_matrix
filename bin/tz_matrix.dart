import 'dart:io';

import 'package:tz_matrix/tz_matrix.dart';

Future<void> main(List<String> args) async {
  final Options options;
  try {
    options = parseOptions(args);
  } on UsageException catch (e) {
    stderr.writeln('${e.message}\n\n$usageText');
    exitCode = 2;
    return;
  }

  final result = await runMatrix(
    options,
    probe: ProcessZoneProbe(),
    isWindows: Platform.isWindows,
    projectDir: Directory.current.path,
    runner: const IoTestProcessRunner(),
    zoneDatabase: ZoneDatabase.system(),
  );
  if (result.exitCode == 2) {
    stderr.writeln(result.output);
  } else {
    stdout.write(result.output);
  }
  exitCode = result.exitCode;
}
