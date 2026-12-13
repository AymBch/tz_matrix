## 0.1.1

- Added a demo GIF to the README. No code changes.

## 0.1.0

- First release: runs `dart test` or `flutter test` once per time zone and reports tests that fail only in some zones.
- `--zones`, `--jobs` and pass-through test arguments after `--`.
- Zone check against the system zone database and an offset probe per zone.
- Exit codes 0, 1 and 2.
