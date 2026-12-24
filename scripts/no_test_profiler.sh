#!/bin/bash
# For GitHub's Linux machines: run flutter test without the Dart profiler.
#
# flutter test always starts its test runner with --enable-dart-profiling.
# On Linux that profiler interrupts sleeping code about 1,000 times a second,
# which uses up SQLite's 5 second lock wait in 0.1 seconds, so
# locked_database_test fails there while the app is fine. Release builds have
# no profiler, and Apple systems do not interrupt this way. This drops that
# one flag; every test runs as written.
set -euo pipefail

flutter precache --universal > /dev/null
tester="$(dirname "$(readlink -f "$(command -v flutter)")")/cache/artifacts/engine/linux-x64/flutter_tester"
[ -x "$tester" ] || { echo "no_test_profiler: no test runner at $tester" >&2; exit 1; }
[ ! -e "$tester.real" ] || { echo "Profiler already off."; exit 0; }
mv "$tester" "$tester.real"
cat > "$tester" <<'W'
#!/bin/bash
args=()
for a in "$@"; do [ "$a" = "--enable-dart-profiling" ] || args+=("$a"); done
exec "$0.real" "${args[@]}"
W
chmod +x "$tester"
echo "Profiler off for tests."
