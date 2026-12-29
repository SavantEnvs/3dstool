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
: "${SRC:=/mayhem}"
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

T="$SRC/build/3dstool"
[ -x "$T" ] || { echo "missing $T (build.sh should have produced it)" >&2; exit 2; }
F="$SRC/mayhem/fixtures"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
touch "$SRC/build/ignore_3dstool.txt" 2>/dev/null || true
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "PASS $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1" >&2; }
sha() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }

# Known-answer compression: the compressed bytes are pinned by sha256, and the round trip must
# reproduce the original exactly.
check_codec() { # <type> <sha256 of compressed plain.bin>
  local t="$1" want="$2"
  "$T" -z --compress-type "$t" -f "$F/plain.bin" --compress-out "$W/c_$t" >/dev/null 2>&1
  [ "$(sha "$W/c_$t")" = "$want" ] && ok "compress $t" || bad "compress $t"
  "$T" -u --compress-type "$t" -f "$W/c_$t" --compress-out "$W/u_$t" >/dev/null 2>&1
  cmp -s "$W/u_$t" "$F/plain.bin" && ok "roundtrip $t" || bad "roundtrip $t"
}
check_codec lz    337116af0188bdd9fc79dabb49c631208b6a8c9d043423fbb22a4c497d88b502
check_codec lzex  4e204f1ba4083088f3adde6df0f8fb25cda0957a4658b755c7756b024901b54e
check_codec blz   a9d29289e4338e894d09241d202580aecbdfc6dbe5654003d0955a645ab6a2ba
check_codec h4    6056281092b63ae5f607187a9b4795a910b9c2f67afa3c03c033aa75fc6cbc52
check_codec h8    b6d5cc02a66242a58aa709e5200075c4113aa835943456b248a8c13f7ea4d9ad
check_codec rl    44a9b30febb59e98d168b198a637417fb18b35e0c8fd9060043c009fe6eccac7
check_codec yaz0  1f81a243a6335e4da96231abfb8ed346b4bb1d677884dff1afb54b3c6c4576e1

# diff -> patch: the patch file is pinned, and applying it to old must yield new.
"$T" --diff --old "$F/old.bin" --new "$F/new.bin" --patch-file "$W/p.3ps" >/dev/null 2>&1
[ "$(sha "$W/p.3ps")" = "e46216ec8daf8baab0f2fa871006ded6cd1369915cf20d0807ecdc2ac87328ba" ] && ok "diff" || bad "diff"
cp "$F/old.bin" "$W/target.bin"
"$T" --patch -f "$W/target.bin" --patch-file "$W/p.3ps" >/dev/null 2>&1
cmp -s "$W/target.bin" "$F/new.bin" && ok "patch" || bad "patch"

# RomFS extract: known tree and contents.
"$T" -x -t romfs --romfs-dir "$W/rfo" -f "$F/romfs.bin" >/dev/null 2>&1
[ "$(cat "$W/rfo/b.txt" 2>/dev/null)" = "top" ] && ok "romfs extract b.txt" || bad "romfs extract b.txt"
[ "$(cat "$W/rfo/dir/a.txt" 2>/dev/null)" = "world" ] && ok "romfs extract dir/a.txt" || bad "romfs extract dir/a.txt"
# RomFS create from that tree reproduces the fixture byte for byte.
"$T" -c -t romfs --romfs-dir "$W/rfo" -f "$W/rebuilt.bin" >/dev/null 2>&1
cmp -s "$W/rebuilt.bin" "$F/romfs.bin" && ok "romfs create" || bad "romfs create"

emit_ctrf "3dstool-cli" "$pass" "$fail" 0
