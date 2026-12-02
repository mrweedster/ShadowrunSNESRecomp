#!/usr/bin/env bash
# Does the generation of the emitted tree change the built executable?
#
# The port has two generated states, and which one a tree is depends on whether
# recomp/funcs.h and recomp-lle/funcs.h existed when the last regeneration ran
# (tools/regen.sh reads them through v2_emit.py --host-alias-header and rewrites
# them at the end). tests/regen_generation_probe.sh measures the emitted C. This
# script takes it one step further and builds both states in one tree, so the
# claim "a second regeneration changes the shipped binary" is measured, not
# inferred from two records.
#
#   tests/regen_generation_build_ab.sh
#   ROMS=/path/to/dumps BUILD=build-macos-arm64 tests/regen_generation_build_ab.sh
#
# Leg 1 is what a fresh clone does first: both cfg-dir headers deleted, all three
# emit caches deleted, one regeneration. Leg 2 is the same command a second time,
# which is the state tools/regen.sh itself leaves behind for the next run. Both
# legs rebuild the same configured build tree, so the only input that moves is the
# emitted C. Each leg's binary is copied into tests/out because the build tree is
# shared.
#
# WARNING: regenerates src/gen, src/gen-de and src/gen-sv from scratch twice, and
# rebuilds, so it leaves the tree in the second-generation state the other
# round-6 scripts expect. Needs cargo on PATH for the first leg.

set -uo pipefail
cd "$(dirname "$0")/.."

roms=${ROMS:-$PWD}
build=${BUILD:-build-macos-arm64}
out=${OUT:-tests/out/regen-generation-build}
exe=$build/ShadowrunSNESRecomp
hdrs=(recomp/funcs.h recomp-lle/funcs.h)

[ -f "$exe" ] || { echo "regen_generation_build_ab.sh: $exe is not configured/built yet" >&2; exit 2; }
ls "$build/CMakeCache.txt" >/dev/null 2>&1 || {
  echo "regen_generation_build_ab.sh: $build has no CMakeCache.txt" >&2; exit 2; }

rm -rf "$out"; mkdir -p "$out"

tree_state() { # $1 = leg
  local leg=$1 t n
  for t in gen gen-de gen-sv; do
    n=$out/trees/$leg/$t
    mkdir -p "$n"
    cp src/$t/*.c src/$t/*.c.part "$n/" 2>/dev/null
    printf '  %s/%-6s .c=%s parts=%s I_NMI_alias=%s FR_alias_bodies=%s config=%s generator=%s\n' \
      "$leg" "$t" \
      "$(ls src/$t/*.c 2>/dev/null | wc -l | tr -d ' ')" \
      "$(ls src/$t/*.c.part 2>/dev/null | wc -l | tr -d ' ')" \
      "$(grep -c 'void I_NMI(CpuState' src/$t/bank00_v2.c 2>/dev/null || true)" \
      "$(cat src/$t/bank*.c 2>/dev/null | grep -c 'void FR_')" \
      "$(python3 -c "import json;print(json.load(open('src/$t/.snesrecomp-cache.json'))['config_digest'][:16])" 2>/dev/null || echo '-')" \
      "$(python3 -c "import json;print(json.load(open('src/$t/.snesrecomp-cache.json'))['generator_digest'][:16])" 2>/dev/null || echo '-')"
  done
}

for leg in 1 2; do
  echo "=== leg $leg: $([ "$leg" = 1 ] && echo "cfg-dir funcs.h deleted, caches deleted: a fresh clone's first regen" || echo "same command again, headers now present: the state regen.sh leaves behind") ==="
  # Caches go in both legs, so every edition really emits: a leg that reuses cached
  # banks would report "0 emitted, 4 reused" and its tree equality would be the
  # emitter's own digest-unchanged claim rather than a measured fresh emit.
  rm -f src/gen/.snesrecomp-cache.json src/gen-de/.snesrecomp-cache.json src/gen-sv/.snesrecomp-cache.json
  if [ "$leg" = 1 ]; then
    rm -f "${hdrs[@]}"
  fi
  printf '  headers before regen: %s\n' \
    "$(for h in "${hdrs[@]}"; do [ -f "$h" ] && printf '%s ' "$h"; done)$([ -f "${hdrs[0]}" ] || echo '(none)')"
  bash tools/regen-all-editions.sh --rom-dir "$roms" > "$out/regen-$leg.log" 2>&1
  echo "  regen $leg exit=$?  $(grep -c . "$out/regen-$leg.log") log lines"
  tree_state "$leg"
  cmake --build "$build" --parallel 8 > "$out/build-$leg.log" 2>&1
  echo "  build $leg exit=$? exe_sha256=$(shasum -a 256 "$exe" | cut -d' ' -f1) size=$(wc -c < "$exe" | tr -d ' ')"
  cp "$exe" "$out/ShadowrunSNESRecomp-$leg"
done

echo "=== 3. the two emitted trees, file by file ==="
for t in gen gen-de gen-sv; do
  n=$(find "$out/trees/1/$t" -type f | wc -l | tr -d ' ')
  echo "  $t: $n files compared; differing:"
  diff -q "$out/trees/1/$t" "$out/trees/2/$t" | sed 's/^/    /'
  for f in bank00_v2.c bank80_v2.c module_v2.c; do
    if ! cmp -s "$out/trees/1/$t/$f" "$out/trees/2/$t/$f" 2>/dev/null; then
      printf '    %s/%s diff lines=%s\n' "$t" "$f" \
        "$(diff "$out/trees/1/$t/$f" "$out/trees/2/$t/$f" | wc -l | tr -d ' ')"
    fi
  done
done

echo "=== 4. the two binaries ==="
for leg in 1 2; do
  b="$out/ShadowrunSNESRecomp-$leg"
  printf '  leg %s  %s  %sB\n' "$leg" "$(shasum -a 256 "$b" | cut -d' ' -f1)" "$(wc -c < "$b" | tr -d ' ')"
done
printf '  size delta leg1 -> leg2: %s bytes\n' \
  "$(( $(wc -c < "$out/ShadowrunSNESRecomp-2") - $(wc -c < "$out/ShadowrunSNESRecomp-1") ))"
printf '  bytes differing between the two images: %s\n' \
  "$(cmp -l "$out/ShadowrunSNESRecomp-1" "$out/ShadowrunSNESRecomp-2" 2>/dev/null | wc -l | tr -d ' ')"
echo "  strings that appear in leg 2 only (first 3 added symbols):"
diff <(strings -a "$out/ShadowrunSNESRecomp-1" | sort -u) <(strings -a "$out/ShadowrunSNESRecomp-2" | sort -u) \
  | grep '^>' | head -3 | sed 's/^/    /'
echo "logs, tree copies and both binaries: $out"
