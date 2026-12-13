import 'package:test/test.dart';

void main() {
  test('paris: day after the October DST change is the 26th', () {
    // 2026-10-25 has 25 hours in Europe/Paris, so adding 24 hours there
    // lands on the 25th at 23:00 instead of the 26th.
    expect(DateTime(2026, 10, 25).add(const Duration(days: 1)).day, 26);
  });

  test('always passes', () {
    expect(1 + 1, 2);
  });
}
