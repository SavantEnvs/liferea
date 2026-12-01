#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}


# Upstream's own GLib unit tests (src/tests/*.c, the list from upstream's top-level meson.build
# minus the network/server ones, and parse_enclosure, which upstream compiles to an empty
# suite on libxml2 < 2.14 (github #1628); trixie ships 2.12), each run as `liferea-tests --test <name>` like upstream's
# `liferea --test <name>`. Every case asserts parsed values / JSON against golden strings.
# GLib's test harness prints TAP ("ok N" / "not ok N"); a suite that dies or prints no
# results counts as one failure.
RUNNER="$SRC/mayhem/out/liferea-tests"
[ -x "$RUNNER" ] || { echo "missing $RUNNER — run mayhem/build.sh first" >&2; emit_ctrf glib-test 0 1; exit 1; }

export GSETTINGS_SCHEMA_DIR="$SRC/mayhem/build-test/schemas"
export GSETTINGS_BACKEND=memory
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" XDG_CACHE_HOME="$tmp/cache"

passed=0; failed=0; skipped=0
for name in favicon parse_atom parse_date parse_html parse_rss parse_uri parse_xml rule social subscription; do
  out="$tmp/$name.log"
  "$RUNNER" --test "$name" > "$out" 2>&1; rc=$?
  p=$(grep -cE '^ok [0-9]+' "$out" | grep -v '# SKIP' || true)
  s=$(grep -cE '^ok [0-9]+ .*# SKIP' "$out" || true)
  f=$(grep -cE '^not ok [0-9]+' "$out" || true)
  p=$(( p - s ))
  if [ "$rc" -ne 0 ] && [ "$f" -eq 0 ]; then f=1; fi
  if [ $(( p + f + s )) -eq 0 ]; then f=1; fi
  echo "$name: passed=$p failed=$f skipped=$s (exit $rc)"
  [ "$f" -eq 0 ] || sed 's/^/    /' "$out" | tail -20
  passed=$(( passed + p )); failed=$(( failed + f )); skipped=$(( skipped + s ))
done

emit_ctrf glib-test "$passed" "$failed" "$skipped"
