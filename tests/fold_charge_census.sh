#!/usr/bin/env bash
# Count the constant-Z fold's decisions on Shadowrun, edition by edition.
#
# The fold (_apply_constant_z_fold in the framework's v2/decoder.py) proves a
# BEQ/BNE's Z statically and rewrites the branch into an unconditional goto. That
# is the only path for which tools/pace_folded_taken_charge_framework.patch pays a
# taken cycle, so the question this probe answers is how often the fold actually
# runs on this title, and how often it applies:
#
#   leg P   the vendored framework: pin + the port's three framework patches
#   leg F   the same, plus the folded taken-branch charge patch
#
# Each leg regenerates all three editions with the witness hook on PYTHONPATH
# (tests/hooks/foldprobe/sitecustomize.py) and prints, per emit process,
# `foldprobe: fold_calls=N fold_applied=N graph_fold_records=N`. The call count is
# one per AOT variant, so it doubles as a check that the hook really is attached:
# it has to match the shipped batch (240 AOT variants for the USA tree, 213 for
# each translation).
#
#   tests/fold_charge_census.sh
#   ROMS=/path/to/dumps tests/fold_charge_census.sh
#
# WARNING: this script normalizes the vendored framework checkout --
# `git checkout -- .` in snesrecomp/, then re-applies the three patches from
# tools/, exactly as BUILDING.md step 1 does. Do not run it with uncommitted work
# in snesrecomp/. It leaves the fold patch unapplied and the generated trees at
# leg F's output, so rebuild after running it. `cargo` must be on PATH if the
# framework's Rust analyser has not been built in that checkout yet.

set -uo pipefail
cd "$(dirname "$0")/.."

pin=$(sed -n 's/^snesrecomp=//p' framework_pins.txt)
fw=${FRAMEWORK:-$PWD/snesrecomp}
roms=${ROMS:-$PWD}
out=${OUT:-tests/out/foldcharge-census}
foldpatch=$PWD/tools/pace_folded_taken_charge_framework.patch
BASE=(recompiler/snes65816.py recompiler/v2/decoder.py recompiler/v2/emit_function.py)
mkdir -p "$out"

normalize() {
  git -C "$fw" checkout -- .
  rm -f "$fw/runner/src/cpu_plain_rom_read.h"
  git -C "$fw" apply "$PWD/tools/mouse_mod_framework.patch" \
                    "$PWD/tools/interp_fused_rom_read_framework.patch" \
                    "$PWD/tools/msvc_program_module_framework.patch"
}

vendored() {
  echo "vendored framework HEAD=$(git -C "$fw" rev-parse --short HEAD) " \
       "(framework_pins.txt says $pin)"
  echo "  dirty recompiler/ = [$(git -C "$fw" status --porcelain -- recompiler | tr '\n' ' ')]"
}

echo "=== 0. vendored framework: the pin plus the port's three patches ==="
normalize
vendored

for leg in P F; do
  echo "=== leg $leg ==="
  if [ "$leg" = F ]; then
    git -C "$fw" apply "$foldpatch" || { echo "leg $leg: fold patch failed" >&2; exit 2; }
    echo "  fold patch applied: $(git -C "$fw" diff --stat -- "${BASE[@]}" | tail -1)"
  fi
  rm -f src/gen/.snesrecomp-cache.json src/gen-de/.snesrecomp-cache.json \
        src/gen-sv/.snesrecomp-cache.json
  PYTHONPATH="$PWD/tests/hooks/foldprobe" SNESRECOMP_ROOT="$fw" \
    bash tools/regen-all-editions.sh --rom-dir "$roms" > "$out/leg-$leg.log" 2>&1
  echo "  regen exit=$?"
  echo "  batch shape: $(grep -h -E 'analysis: [0-9]+ roots|analysis: [0-9]+ AOT' "$out/leg-$leg.log" | tr '\n' '|')"
  echo "  fold counters (one line per emit process):"
  grep -h 'foldprobe:' "$out/leg-$leg.log" | sed 's/^/    /'
  echo "  fold keys surviving in the emit caches:"
  for d in gen gen-de gen-sv; do
    printf '    %-7s %s\n' "$d" "$(grep -c 'const_z_fold' "src/$d/.snesrecomp-cache.json" 2>/dev/null || echo 0)"
  done
  normalize
done

echo "=== 3. baseline restored ==="
vendored
echo "logs: $out/leg-{P,F}.log"
