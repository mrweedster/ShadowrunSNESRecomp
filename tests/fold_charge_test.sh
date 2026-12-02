#!/usr/bin/env bash
# Does the pinned framework charge the taken cycle of a constant-Z-folded branch?
#
# A BEQ/BNE whose Z the constant-Z fold proves statically is rewritten into an
# unconditional goto with one live successor. A live conditional branch pays its
# taken cycle (+1 CPU cycle, +6 master clocks) at the block terminator, and a
# folded branch has no terminator left to pay it -- so every folded-taken block
# runs one CPU cycle light against the interpreter.
#
# Upstream's tests/v2/test_folded_branch_cycles.py is the witness: twelve
# hand-authored branches, six taken and six not, each emitted and then compared
# against the interpreter's own cycle count, register for register.
#
#   pin     the framework at framework_pins.txt plus that test file and nothing
#           else   -> the test fails, six taken cases light by one CPU cycle
#   pin+fix the same tree plus tools/pace_folded_taken_charge_framework.patch
#           (fix and test in one diff) -> it passes, in the bus-paced default
#           and with SNESRECOMP_AOT_PACE=0
#   suite   the whole tests/v2 directory on both trees -> the failure lists differ
#           by exactly that one test
#
# The fix is NOT applied to the vendored framework, and applying it changes no
# generated C on this title, because the fold it pays for never fires on
# Shadowrun -- tests/fold_charge_census.sh counts that. This run is evidence that
# the framework defect is real and reproducible, not evidence that our binary
# should differ from the pinned one.
#
#   tests/fold_charge_test.sh
#   FRAMEWORK=/path/to/snesrecomp tests/fold_charge_test.sh
#
# Each leg is exported with `git archive` into tests/out (gitignored scratch), so
# the port's vendored framework is never touched, and the pin is read from
# framework_pins.txt rather than remembered.
#
# The framework's tests need pytest. PYTEST_PY names the interpreter to run it
# with; a plain `python3 -m venv venv && venv/bin/pip install pytest` is enough,
# and this script's own default is ./venv/bin/python.

set -uo pipefail
cd "$(dirname "$0")/.."

pin=$(sed -n 's/^snesrecomp=//p' framework_pins.txt)
fw=${FRAMEWORK:-$PWD/snesrecomp}
patch=$PWD/tools/pace_folded_taken_charge_framework.patch
out=${OUT:-tests/out/foldcharge-test}
testfile=tests/v2/test_folded_branch_cycles.py

ppy=${PYTEST_PY:-}
if [ -z "$ppy" ]; then
  for cand in "$PWD/venv/bin/python" python3; do
    if [ -n "$cand" ] && "$cand" -m pytest --version >/dev/null 2>&1; then ppy=$cand; break; fi
  done
fi
[ -n "$ppy" ] && "$ppy" -m pytest --version >/dev/null 2>&1 || {
  echo "fold_charge_test.sh: no pytest interpreter; set PYTEST_PY (e.g. PYTEST_PY=venv/bin/python)" >&2; exit 2; }
echo "pytest interpreter: $ppy ($("$ppy" -m pytest --version 2>&1 | head -1))"

[ -f "$patch" ] || { echo "fold_charge_test.sh: no such patch: $patch" >&2; exit 2; }
git -C "$fw" cat-file -e "$pin" 2>/dev/null || {
  echo "fold_charge_test.sh: $fw does not contain $pin" >&2; exit 2; }

rm -rf "$out"; mkdir -p "$out"

export_leg() { # $1 = tree name, $2 = with|without the source fix
  # bash 3.2: assign the positional args before reusing them in the same local
  local tree=$1
  local mode=$2
  local dir=$out/fw-$tree
  rm -rf "$dir"; mkdir -p "$dir"
  git -C "$fw" archive "$pin" | tar -x -C "$dir"
  if [ "$mode" = without ]; then
    # the test without the fix: the reproduction, not a regression we shipped
    git -C "$dir" apply --include="$testfile" "$patch" || {
      echo "tree $tree: could not add $testfile" >&2; return 1; }
  else
    git -C "$dir" apply "$patch" || { echo "tree $tree: patch failed" >&2; return 1; }
  fi
  echo "tree $tree: $(git -C "$fw" rev-parse --short "$pin")$(
    [ "$mode" = without ] && echo ' + test file only' || echo ' + the whole patch')"
}

run() { # $1 = tree, $2 = log name, $3 = pytest target, $4.. = env assignments
  local tree=$1 name=$2 target=$3 log=$out/pytest-$2.log
  shift 3
  ( cd "$out/fw-$tree" && env "$@" "$ppy" -m pytest -q "$target" ) > "$log" 2>&1
  local rc=$?
  printf '%-34s exit=%s  %s\n' "$name" "$rc" \
    "$(grep -E '^[0-9]+ (passed|failed)|no tests ran' "$log" | tail -1)"
  grep -E "^(FAILED|ERROR) $testfile" "$log" | sed 's/^/    /'
  grep -E 'CPU cycles native=' "$log" | sed 's/^/    /'
  grep -cE 'CPU cycles native=' "$log" > "$out/cycles-$name.count"
  return $rc
}

failed_list() { grep -E '^FAILED' "$out/pytest-$1.log" | sort > "$out/failed-$1.txt"; }

echo "=== 1. the folded-branch test, one tree per framework state ==="
export_leg pin without
run pin pin tests/v2/test_folded_branch_cycles.py; rc_pin=$?
export_leg fix with
run fix fix tests/v2/test_folded_branch_cycles.py; rc_fix=$?

echo "=== 2. the same test on the fix tree, pace knobs moved ==="
run fix fix-pace0 tests/v2/test_folded_branch_cycles.py SNESRECOMP_AOT_PACE=0
run fix fix-insn0 tests/v2/test_folded_branch_cycles.py SNESRECOMP_AOT_PACE=1 SNESRECOMP_INSN_DEADLINE=0

echo "=== 3. the whole tests/v2 directory, both trees ==="
run pin pin-suite tests/v2
run fix fix-suite tests/v2
failed_list pin-suite; failed_list fix-suite
echo "--- failure-list difference (pin -> fix), the only line pair that matters ---"
diff "$out/failed-pin-suite.txt" "$out/failed-fix-suite.txt" | sed 's/^/  /'

echo "=== 4. taken-cycle comparison lines each tree printed ==="
for n in pin fix fix-pace0 fix-insn0 pin-suite fix-suite; do
  printf '  %-12s %s\n' "$n" "$(cat "$out/cycles-$n.count" | tr -d ' ')"
done
echo "raw logs: $out/pytest-*.log"
echo "=== verdict ==="
echo "folded-branch test on the pin tree: exit=$rc_pin (1 = the taken cycle is not charged)"
echo "folded-branch test on the pin+fix tree: exit=$rc_fix (0 = the patch charges it)"
exit $rc_fix
