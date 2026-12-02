#!/usr/bin/env bash
# Why a fresh clone's first regeneration and a later one are not the same bytes.
#
# tools/regen.sh copies the generated <out-dir>/funcs.h into the cfg dir
# (recomp/funcs.h) and writes recomp-lle/funcs.h for a prefixed tree. The emitter
# takes --host-alias-header, defaults it to <cfg_dir>/funcs.h, and both its
# config digest and its host-alias emission read that file. So the headers a
# previous regen left behind change what the next regen emits -- which matters
# whenever a record compares two generated trees, or a digest from a clean build
# is expected to reappear.
#
# Three legs, one vendored state, every emit cache deleted before each regen:
#   A  cfg-dir funcs.h absent  -> the shape a fresh clone's first regen produces
#   B  the same command again   -> the shape the very next build command produces
#   C  a third regen            -> whether the second generation is stable
#
#   tests/regen_generation_probe.sh
#   ROM="/path/to/Shadowrun (USA).sfc" tests/regen_generation_probe.sh
#
# Only the USA tree is regenerated (the effect is the same in all three trees and
# this keeps the run to a few minutes). The vendored framework is left as it was
# found; the generated trees are left at leg C, so rebuild afterwards.

set -uo pipefail
cd "$(dirname "$0")/.."

fw=${FRAMEWORK:-$PWD/snesrecomp}
rom=${ROM:-"$PWD/Shadowrun (USA).sfc"}
out=${OUT:-tests/out/regen-generation-probe}
mkdir -p "$out"
[ -f "$rom" ] || { echo "regen_generation_probe.sh: no such ROM: $rom" >&2; exit 2; }

measure() { # $1 = leg label
  printf '  %-6s .c=%-3s parts=%-3s I_NMI_alias=%-2s FR_alias_bodies=%-3s unwinds=%s\n' "$1" \
    "$(ls src/gen/*.c | wc -l | tr -d ' ')" \
    "$(ls src/gen | grep -c part | tr -d ' ')" \
    "$(grep -c 'void I_NMI(CpuState' src/gen/bank00_v2.c)" \
    "$(cat src/gen/*.c | grep -c 'void FR_')" \
    "$(cat src/gen/bank*_v2.c | grep -c 'deadline unwind')"
  printf '  %-6s build=%s config=%s generator=%s analysis=%s\n' "" \
    "$(grep -h 'build_digest = ' src/gen/module_v2.c | sed 's/.*"\(.\{16\}\).*/\1/')" \
    "$(python3 -c "import json;print(json.load(open('src/gen/.snesrecomp-cache.json'))['config_digest'][:16])")" \
    "$(python3 -c "import json;print(json.load(open('src/gen/.snesrecomp-cache.json'))['generator_digest'][:16])")" \
    "$(python3 -c "import json;print(json.load(open('src/gen/.snesrecomp-cache.json'))['analysis_input_digest'][:16])")"
}

regen_us() { # $1 = leg label
  rm -f src/gen/.snesrecomp-cache.json
  SNESRECOMP_ROOT="$fw" bash tools/regen.sh --rom "$rom" > "$out/regen-$1.log" 2>&1
  echo "  regen exit=$? (log $out/regen-$1.log)"
}

funcs_h() {
  for d in recomp recomp-lle; do
    if [ -f "$d/funcs.h" ]; then
      printf '  %s/funcs.h sha=%s lines=%s\n' "$d" \
        "$(shasum -a 256 "$d/funcs.h" | cut -c1-16)" "$(wc -l < "$d/funcs.h" | tr -d ' ')"
    else
      printf '  %s/funcs.h ABSENT\n' "$d"
    fi
  done
}

echo "=== 0. vendored framework: the pin plus the port's patches, emitter untouched ==="
git -C "$fw" checkout -- recompiler/snes65816.py recompiler/v2/decoder.py recompiler/v2/emit_function.py
echo "  HEAD=$(git -C "$fw" rev-parse --short HEAD) pin=$(sed -n 's/^snesrecomp=//p' framework_pins.txt)"
echo "  dirty recompiler/ = [$(git -C "$fw" status --porcelain -- recompiler | tr '\n' ' ')]"
echo "  (only program_emit.py = the msvc patch's emitter hunk; no cycle-charge fix here)"
echo "  headers as the previous command left them:"; funcs_h
echo "  where they come from: tools/regen.sh copies <out-dir>/funcs.h into the cfg dir"
echo "  after generating, and writes recomp-lle/funcs.h for a prefixed tree;"
echo "  tools/v2_emit.py defaults --host-alias-header to <cfg_dir>/funcs.h, and both"
echo "  _config_digest and the alias emission read it."

echo "=== A. cfg-dir funcs.h removed, cache removed: a fresh clone's first regen ==="
mkdir -p "$out/aside"
mv -f recomp/funcs.h "$out/aside/recomp_funcs.h" 2>/dev/null
mv -f recomp-lle/funcs.h "$out/aside/recomp-lle_funcs.h" 2>/dev/null
funcs_h
regen_us A
measure "leg A"
rm -rf "$out/genA"; mkdir -p "$out/genA"; cp -R src/gen/. "$out/genA/"
echo "  headers the regen just wrote:"; funcs_h

echo "=== B. same command again, cache removed: the header exists now, so the tree moves ==="
regen_us B
measure "leg B"
echo "  A vs B, files that differ (the emit cache is excluded):"
diff -rq "$out/genA" src/gen | grep -v snesrecomp-cache | sed 's/^/    /'
for f in bank00_v2.c bank80_v2.c funcs.h; do
  printf '    %-16s diff lines=%s\n' "$f" "$(diff "$out/genA/$f" "src/gen/$f" | grep -c '')"
done
rm -rf "$out/genB"; mkdir -p "$out/genB"; cp -R src/gen/. "$out/genB/"

echo "=== C. third regen, cache removed: is the second generation stable? ==="
regen_us C
measure "leg C"
echo "  B vs C, every file compared (the emit cache excluded):"
diff -rq "$out/genB" src/gen | grep -v snesrecomp-cache | sed 's/^/    /'
echo "    (no lines above = the second generation regenerates byte for byte)"

echo "=== what the extra bodies are ==="
echo "  leg A -> leg C, bank00_v2.c interrupt aliases:"
diff <(grep -n 'void I_NMI' "$out/genA/bank00_v2.c") <(grep -n 'void I_NMI' src/gen/bank00_v2.c) | sed 's/^/    /'
echo "  leg A -> leg C, bank80_v2.c LLE alias wrappers (first 6 added lines):"
diff "$out/genA/bank80_v2.c" src/gen/bank80_v2.c | grep '^>' | grep 'FR_\|void ' | head -6 | sed 's/^/    /'
echo "  counts: I_NMI alias body 0 -> $(grep -c 'void I_NMI(CpuState' src/gen/bank00_v2.c);" \
     "FR_* bodies $(cat "$out/genA"/*.c | grep -c 'void FR_') -> $(cat src/gen/*.c | grep -c 'void FR_')"

echo "=== restore the headers the port's own scripts leave behind ==="
mv -f "$out/aside/recomp_funcs.h" recomp/funcs.h 2>/dev/null
mv -f "$out/aside/recomp-lle_funcs.h" recomp-lle/funcs.h 2>/dev/null
funcs_h
echo "logs and tree snapshots: $out"
