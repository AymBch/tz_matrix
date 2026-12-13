import 'results.dart';

/// Renders [matrix] as the text report.
///
/// Order: one line per zone, "Fails only in some zones", then
/// "Fails in every zone".
String renderReport(Matrix matrix) {
  final out = StringBuffer();
  final width = matrix.runs.fold<int>(
    0,
    (w, r) => r.zone.length > w ? r.zone.length : w,
  );
  for (final run in matrix.runs) {
    out.writeln(
      '${run.zone.padRight(width)}  ${run.passed} passed, '
      '${run.failed} failed, ${run.skipped} skipped',
    );
  }
  out.writeln();
  _section(out, 'Fails only in some zones', matrix.someZones);
  out.writeln();
  _section(out, 'Fails in every zone', matrix.everyZone);
  return out.toString();
}

void _section(StringBuffer out, String title, List<ZoneFailure> items) {
  out.writeln('$title (${items.length})');
  if (items.isEmpty) {
    out.writeln('  none');
    return;
  }
  for (final f in items) {
    out.writeln('  ${f.name}');
    out.writeln('    file: ${f.suite.isEmpty ? '-' : f.suite}');
    out.writeln('    zones: ${f.zones.join(', ')}');
    final message = f.message.trimRight();
    if (message.isNotEmpty) {
      out.writeln('    message:');
      for (final line in message.split('\n')) {
        out.writeln('      $line');
      }
    }
  }
}
