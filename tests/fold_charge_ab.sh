#!/usr/bin/env bash
# Canonical pin-vs-fix A/B for the folded taken-branch charge, in one vendored
# state, with the generated-state conventions stated rather than assumed.
#
#   leg P  the vendored framework at the pin plus the port's three patches
#   leg F  the same, plus tools/pace_folded_taken_charge_framework.patch
#
# For each leg: delete the three emit caches, regenerate all three editions with
# the fold witness hook attached, snapshot the emitted trees, rebuild, and run
# tests/parity.sh with that build. Then compare the trees file by file.
#
# Generated state, stated because it changes bytes: the cfg-dir headers
# (recomp/funcs.h, recomp-lle/funcs.h) are present in both legs, i.e. the
# second-generation state tools/regen.sh itself leaves behind. A fresh clone's
# first regen has no such headers and emits a different tree;
# tests/regen_generation_probe.sh measures that difference. Both legs here are
# the same generation, so a P/F difference is the patch's doing alone.
#
#   tests/fold_charge_ab.sh
#   ROMS=/path/to/dumps BUILD=build-macos-arm64 tests/fold_charge_ab.sh
#
# WARNING: normalizes snesrecomp/ the way tests/fold_charge_census.sh does (see
# its header). Rebuild is part of each leg, so the build tree it uses must already
# be configured against this checkout. Both legs link into that one build tree, so
# each leg's executable is copied to $OUT/ShadowrunSNESRecomp-{P,F} and compared
# byte for byte there; that scratch is about 19 MB on top of the tree snapshots.

set -uo pipefail
cd "$(dirname "$0")/.."

pin=$(sed -n 's/^snesrecomp=//p' framework_pins.txt)
fw=${FRAMEWORK:-$PWD/snesrecomp}
roms=${ROMS:-$PWD}
build=${BUILD:-build-macos-arm64}
out=${OUT:-tests/out/foldcharge-ab}
foldpatch=$PWD/tools/pace_folded_taken_charge_framework.patch
BASE=(recompiler/snes65816.py recompiler/v2/decoder.py recompiler/v2/emit_function.py)
exe=$build/ShadowrunSNESRecomp
mkdir -p "$out/trees"

normalize() {
  git -C "$fw" checkout -- .
  # files the port's patches create: untracked at the pin, so `git checkout`
  # alone leaves them behind and a later `git apply` stops with
  # "already exists in working directory"
  rm -f "$fw/runner/src/cpu_plain_rom_read.h" \
        "$fw/tests/v2/test_folded_branch_cycles.py"
  git -C "$fw" apply "$PWD/tools/mouse_mod_framework.patch" \
                    "$PWD/tools/interp_fused_rom_read_framework.patch" \
                    "$PWD/tools/msvc_program_module_framework.patch"
}

emitter_state() {
  printf '  emitter: const_z_fold_taken in v2/decoder.py = %s  fold charge in v2/emit_function.py = %s\n' \
    "$(grep -c 'const_z_fold_taken' "$fw/recompiler/v2/decoder.py")" \
    "$(grep -c '_folded_taken_cycles' "$fw/recompiler/v2/emit_function.py")"
}

vendored_state() {
  echo "vendored recompiler/ dirty: [$(git -C "$fw" status --porcelain -- recompiler | tr '\n' ' ')]"
  echo "vendored HEAD=$(git -C "$fw" rev-parse --short HEAD) pin=$pin"
}

funcs_h_state() {
  for d in recomp recomp-lle; do
    if [ -f "$d/funcs.h" ]; then
      printf '  %s/funcs.h present sha=%s lines=%s\n' "$d" \
        "$(shasum -a 256 "$d/funcs.h" | cut -c1-16)" "$(wc -l < "$d/funcs.h" | tr -d ' ')"
    else
      printf '  %s/funcs.h ABSENT\n' "$d"
    fi
  done
}

regen() { # $1 = leg
  local lab=$1
  rm -f src/gen/.snesrecomp-cache.json src/gen-de/.snesrecomp-cache.json \
        src/gen-sv/.snesrecomp-cache.json
  PYTHONPATH="$PWD/tests/hooks/foldprobe" SNESRECOMP_ROOT="$fw" \
    bash tools/regen-all-editions.sh --rom-dir "$roms" > "$out/regen-$lab.log" 2>&1
  echo "$lab regen exit=$?"
  echo "$lab fold counters: $(grep -h 'foldprobe:' "$out/regen-$lab.log" | grep -v 'calls=0' | tr '\n' '|')"
}

snap() { # $1 = leg
  local lab=$1
  local n=$out/trees/$lab t
  rm -rf "$n"; mkdir -p "$n"
  for t in gen gen-de gen-sv; do
    mkdir -p "$n/$t"
    ( cd "src/$t" && find . -type f \( -name '*.c' -o -name '*.h' -o -name '*.json' \) \
        | while read -r f; do mkdir -p "$n/$t/$(dirname "$f")"; cp "$f" "$n/$t/$f"; done )
    printf '  %s/%-6s files=%-4s build=%s config=%s generator=%s FR_bodies=%-4s I_NMI_alias=%s unwinds=%s\n' \
      "$lab" "$t" \
      "$(find "$n/$t" -type f | wc -l | tr -d ' ')" \
      "$(grep -h 'build_digest = ' "$n/$t/module_v2.c" | sed 's/.*"\(.\{16\}\).*/\1/')" \
      "$(python3 -c "import json;print(json.load(open('$n/$t/.snesrecomp-cache.json'))['config_digest'][:16])")" \
      "$(python3 -c "import json;print(json.load(open('$n/$t/.snesrecomp-cache.json'))['generator_digest'][:16])")" \
      "$(cat "$n/$t"/*.c | grep -c 'void FR_')" \
      "$(grep -c 'void I_NMI(CpuState' "$n/$t/bank00_v2.c")" \
      "$(cat "$n/$t"/bank*.c | grep -c 'deadline unwind')"
  done
}

echo "=== 0. vendored state: pin + the port's three framework patches ==="
normalize
vendored_state
emitter_state
funcs_h_state
echo "  (the emitter above must show 0 0 for leg P; the fold patch is what turns"
echo "   those to 1+ -- a leg F that still prints 0 0 generated from an unpatched"
echo "   emitter, i.e. the two legs would be the same program twice)"

for leg in P F; do
  echo "=== leg $leg: $([ "$leg" = P ] && echo 'pristine pin emitter' || echo 'pin + folded taken-branch charge fix') ==="
  if [ "$leg" = F ]; then
    git -C "$fw" apply --check "$foldpatch" || {
      echo "leg F: fold patch does not apply to this state" >&2; exit 2; }
    echo "  fold patch applies cleanly to this state"
    git -C "$fw" apply "$foldpatch" || {
      echo "leg F: fold patch failed to apply" >&2; exit 2; }
    vendored_state
    emitter_state
  fi
  regen "$leg"
  snap "$leg"
  cmake --build "$build" --parallel 8 > "$out/build-$leg.log" 2>&1
  echo "build $leg exit=$? exe_sha256=$(shasum -a 256 "$exe" | cut -d' ' -f1) size=$(wc -c < "$exe" | tr -d ' ')"
  # one build directory serves both legs, so the second link overwrites the first:
  # keep a copy of each leg's binary beside its tree snapshot.
  cp "$exe" "$out/ShadowrunSNESRecomp-$leg"
  PORT_BIN="$PWD/$exe" bash tests/parity.sh > "$out/parity-$leg.md" 2>&1
  echo "parity $leg exit=$? -> $(tail -1 "$out/parity-$leg.md")"
  normalize
done

echo "=== 3. P vs F: which generated files differ ==="
for t in gen gen-de gen-sv; do
  n=$(find "$out/trees/P/$t" -type f | wc -l | tr -d ' ')
  d=$(diff -rq "$out/trees/P/$t" "$out/trees/F/$t" | sed "s#$out/##g")
  echo "$t: ${n} files compared; differing: ${d:-none}"
  while read -r a b _; do
    [ "${a:-}" = "Files" ] || continue
    f=$(echo "$b" | sed 's/.*\///')
    echo "   $t/$f diff:"
    diff "$out/trees/P/$t/$f" "$out/trees/F/$t/$f" | sed 's/^/     /'
  done < <(diff -rq "$out/trees/P/$t" "$out/trees/F/$t")
done

echo "=== 3b. the two link outputs (kept under $out because one build dir serves both legs) ==="
for leg in P F; do
  b="$out/ShadowrunSNESRecomp-$leg"
  printf '  %s  %s  %sB\n' "$(shasum -a 256 "$b" | cut -d' ' -f1)" "$leg" "$(wc -c < "$b" | tr -d ' ')"
done
printf '  bytes differing between the two images: %s\n' \
  "$(cmp -l "$out/ShadowrunSNESRecomp-P" "$out/ShadowrunSNESRecomp-F" 2>/dev/null | wc -l | tr -d ' ')"

echo "=== 4. baseline restored ==="
vendored_state
echo "logs and tree snapshots: $out"
