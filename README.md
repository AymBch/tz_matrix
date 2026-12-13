# tz_matrix

Tests that pass on your machine can fail in another time zone, for example around a daylight saving change. `tz_matrix` runs your existing tests once per time zone and lists the tests that fail only in some zones.

![dart test passes, then tz_matrix runs the same tests in six time zones and finds one that fails only in Europe/Paris.](https://raw.githubusercontent.com/AymBch/tz_matrix/main/doc/demo.gif)

## Install

```sh
dart pub add --dev tz_matrix
```

## Run

```sh
dart run tz_matrix
```

It runs `dart test` (or `flutter test` when the project depends on the Flutter SDK) once for each of six default zones: UTC, America/New_York, Europe/Paris, Asia/Kolkata, Pacific/Auckland and America/St_Johns. Options:

- `--zones UTC,Europe/Paris` runs exactly those zones.
- `--jobs 2` runs up to two zones at once (default 1).
- Everything after `--` goes to the test command unchanged, for example `dart run tz_matrix -- test/date_test.dart`.

Exit codes: `0` no failures, `1` at least one test failed, `2` usage or setup problem (unknown zone, no `pubspec.yaml`, missing test tool, or the zone did not take effect).

## Example output

Real output from the fixture project [`fixtures/paris_project`](https://github.com/AymBch/tz_matrix/tree/main/fixtures/paris_project) (in the source repository, not in the pub package), copied unchanged:

```text
UTC               2 passed, 0 failed, 0 skipped
America/New_York  2 passed, 0 failed, 0 skipped
Europe/Paris      1 passed, 1 failed, 0 skipped
Asia/Kolkata      2 passed, 0 failed, 0 skipped
Pacific/Auckland  2 passed, 0 failed, 0 skipped
America/St_Johns  2 passed, 0 failed, 0 skipped

Fails only in some zones (1)
  paris: day after the October DST change is the 26th
    file: test/paris_test.dart
    zones: Europe/Paris
    message:
      Expected: <26>
        Actual: <25>

Fails in every zone (0)
  none
```

## GitHub Actions

```yaml
name: tz-matrix
on: [push, pull_request]
jobs:
  zones:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: dart-lang/setup-dart@v1
      - run: dart pub get
      - run: dart run tz_matrix
```

For a Flutter project, install Flutter (for example with `subosito/flutter-action`) instead of `setup-dart`.

## Limits

- macOS and Linux only. Zones are set with the `TZ` environment variable. Before each run `tz_matrix` starts a small probe process and checks its January and July offsets against what the zone should give; if they do not match, it stops with exit 2 and names the zone.
- On Windows the zone-name check is skipped. The probe shows no change, so the run stops with exit 2 and a message that suggests WSL or a Linux CI runner.
- Zone names are checked against the system zone database (`TZDIR`, `/usr/share/zoneinfo` or `/var/db/timezone/zoneinfo`). An unknown name exits 2 before any test runs. Offsets are checked exactly for the six default zones and for zones that are at UTC+0 all year, such as Africa/Accra; other zones are only checked to not probe as UTC.
- It changes the time zone only, not the date or the clock. Tests that read `DateTime.now()` still see the real date. To pin it, inject the time into your code, for example with [`package:clock`](https://pub.dev/packages/clock) and `withClock`.
- Tests are identified by file and name. Hidden passing tests (such as `setUpAll`) are ignored. A file that fails to load, or a run with no tests, counts as a failure in that zone.
- Only `dart test` and `flutter test` are supported.

### Running Flutter zones in parallel

With `--jobs 2` on a Flutter project we ran `flutter test` for two zones at once in one throwaway project, 3 tries on one Intel Mac. All six runs passed with complete output; the only effect was that one run waited for Flutter's startup lock. So no warning is printed. This is a small sample: a tiny project, one machine, and tests that write shared files under `build/` were not tried. If your Flutter tests do that, keep `--jobs 1`. Flutter also needs write access to `~/.config/flutter`, so it fails in a read-only sandbox.

## License

MIT, see [LICENSE](LICENSE).
