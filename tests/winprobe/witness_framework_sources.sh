#!/usr/bin/env bash
# Re-derive, from bytes alone, everything this document says about the box's two source checkouts,
# about the build configuration behind the shipped executable, and about the crash dumps probe 19 left.
#
#   tests/winprobe/witness_framework_sources.sh
#
# Probe 20 (tests/winprobe/20_framework_source_inventory.ps1) walked the box's port checkout, the
# framework checkout inside it, both build trees, the settings files beside the shipped executable, and
# probe 19's own post-mortem set, and staged a copy of every source file it named.  This witness reads
# the fetch that driver made and re-derives each claim offline: it recomputes the staged corpus manifest
# the probe hashed, pairs every staged file with the digest the box printed for that path, compares the
# staged port files with this branch's own copies, pairs every staged framework file with the object
# stored at the framework commit this branch pins, decides from those same bytes which of this branch's
# five patch files the box's framework tree carries, quotes the source ranges this section cites, and
# runs the minidump stack-window decoder (tests/winprobe/minidump_stack_scan.py) over all twenty-eight
# probe 19 dumps.
#
# One part needs something besides the fetch: the framework comparison reads the pinned commit's own
# objects out of a local framework checkout, so the box's framework files can be compared against the
# source the port says it builds.  Where that checkout is not present the section says so and makes no
# claim instead.
#
# Nothing here writes outside tests/out/winprobe.  The fetch under tests/out/winprobe/raw/sources is
# read as it arrived.  This witness samples no clock of its own: two runs over the same bytes produce
# the same log, byte for byte.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/sources"
src="$raw/p20src"
scan="$root/tests/out/winprobe/raw/scan"
out="$root/tests/out/winprobe/framework_sources_20261126.log"

probe="$root/tests/winprobe/20_framework_source_inventory.ps1"
dumpexe="$raw/p19pe/ShadowrunSNESRecomp.exe"
atio="$root/tests/out/winprobe/raw/pe/atio6axx.dll"
win32u="$root/tests/out/winprobe/raw/pe/win32u.dll"
plog="$raw/p20_session.log"
decoded="$scan/p20_session.decoded.txt"
shipped="35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9"

# The framework commit this branch pins, read out of the branch's own pin file, and the local checkout
# whose object store holds it.  The comparison below reads that commit's objects and never any working
# tree, so it does not depend on how that checkout is checked out or whether it is dirty.
pin=$(cut -d= -f2 "$root/framework_pins.txt")
fwlocal="${SNESRECOMP_FRAMEWORK_CHECKOUT:-$HOME/Documents/work/snesrecomp}"

# The four code ranges section 8 names as read by every dump, as RVAs in the image.
ranges="0x63FFEC:0x6400BF 0x640B70:0x640CEC 0x640EC8:0x640F24 0x6440DC:0x644134"

log() { printf '%s\n' "$1"; }
check() { # label, expected, actual
  local verdict="CHECK FAILED"
  if [ "$2" = "$3" ]; then verdict="ok"; fi
  printf '  %-64s %s  (%s)\n' "$1" "$3" "$verdict"
}
dig() { shasum -a 256 "$1" | cut -c1-64; }
bytecmp() { # label, a, b
  if cmp -s "$2" "$3"; then printf '  %-64s identical\n' "$1"
  else printf '  %-64s DIFFERS\n' "$1"; fi
}
logblock() { # text of the line that opens the block, text of the line that closes it
  awk -v a="$1" -v b="$2" 'index($0, a) { on = 1 }
                           index($0, b) { exit }
                           on { print }' "$decoded" | sed 's/^  //'
}

{
log "=== 1. the pass this witness reads, and the bytes it pins that pass to ==="
if [ ! -f "$plog" ]; then
  log "  $plog is not present: run tests/winprobe/run_framework_source_inventory_on_windows_host.sh first"
  exit 1
fi
rm -rf "$scan"
mkdir -p "$scan"
iconv -c -f UTF-16LE -t UTF-8 "$plog" | tr -d '\r' > "$decoded"

log "  session log lines (UTF-16LE decoded)                                $(wc -l < "$decoded" | tr -d ' ')"
fetch_n=$(find "$raw" -type f | wc -l | tr -d ' ')
fetch_b=$(find "$raw" -type f -print0 | xargs -0 stat -f '%z' | awk '{ t += $1 } END { print t+0 }')
log "  files in the fetch                                                  $fetch_n"
log "  bytes in the fetch                                                  $fetch_b"
log "  staged source copies under p20src                                   $(find "$src" -type f | wc -l | tr -d ' ')"
log "  probe 19 minidumps and crash reports fetched                        $(find "$raw/p19crash" -name '*.dmp' | wc -l | tr -d ' ') / $(find "$raw/p19crash" -name '*.json' | wc -l | tr -d ' ')"
log ''
log "  the probe the box ran is byte-for-byte the probe committed beside this witness"
bytecmp "20_framework_source_inventory.ps1" "$raw/20_framework_source_inventory.ps1" "$probe"
log "  sha256 of that probe      : $(dig "$probe")"
log "  sha256 of the session log : $(dig "$plog")"
log ''
log "  the executable the probes launch, as the box reported it and as the fetched copy of it reads here"
log "  probe 20 line      : $(grep -m1 'shipped exe of record' "$decoded" | sed 's/^ *//')"
log "  fetched p19pe copy : $(stat -f '%z' "$dumpexe") B  sha256 $(dig "$dumpexe")"
check "the fetched copy of the exe carries the digest of record" "yes" \
  "$([ "$(dig "$dumpexe")" = "$shipped" ] && echo yes || echo no)"
log ''

log "=== 2. the staged corpus, recomputed from the fetched copies ==="
# The probe hashed one line per staged file - path below p20src with forward slashes, length, SHA-256 -
# sorted ordinally and joined with newlines.  Recomputing that hash here from the fetched tree is what
# makes "these are the bytes the box digested" checkable without the box.
( cd "$src" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r f; do
    printf '%s|%s|%s\n' "$f" "$(stat -f '%z' "$f")" "$(dig "$f")"
  done | perl -0pe 's/\n\z//' ) > "$scan/manifest.txt"
witness_manifest=$(shasum -a 256 "$scan/manifest.txt" | awk '{print $1}')
probe_manifest=$(grep -m1 'staged manifest sha256' "$decoded" | sed 's/.*: //')
log "  staged files, witness recomputation  : $(awk 'END { print NR }' "$scan/manifest.txt")"
log "  staged files, probe 20 printed       : $(grep -m1 'staged files ' "$decoded" | sed 's/.*: //')"
log "  staged bytes, witness recomputation  : $(awk -F'|' '{ t += $2 } END { print t+0 }' "$scan/manifest.txt")"
log "  staged bytes, probe 20 printed       : $(grep -m1 'staged bytes' "$decoded" | sed 's/.*: //')"
log "  staged manifest sha256               : $witness_manifest"
log "  probe 20 printed                     : $probe_manifest"
check "the witness recomputes the probe's staged manifest digest" "same" \
  "$([ "$witness_manifest" = "$probe_manifest" ] && echo same || echo different)"
log ''
log "  every staged file against the digest the box printed for that path"
# Section 4 of the probe's log gives one line per staged file: its path below the checkout it came from,
# its size, its line count, the SHA-256 of the file as it sits on the box, and the probe's own verdict
# that the copy it staged has that same digest.  Each set of lines sits under a header naming the
# checkout, so the path below p20src is rebuilt from that header and re-read here.
awk '
  /^=== 4\./ { on = 1; next }
  /^=== 5\./ { on = 0 }
  on && /^--- (framework|port) \(files under/ { label = $2; next }
  on && /^--- every file this branch/        { label = "framework"; next }
  on && /^--- the generated ROM identity/    { label = "port"; next }
  on && /^--- the named files of the port/   { label = ""; next }
     on && /^--- the settings files the shipped/ { label = ""; next }
  on && label != "" {
    sha = "";
    for (i = 1; i <= NF; i++) if ($i ~ /^[0-9a-f]{64}$/) sha = $i;
    if (sha != "") { gsub(/\\/, "/", $1); print label "/" $1 "\t" sha }
  }' "$decoded" | LC_ALL=C sort -u > "$scan/log_named.tsv"
total_named=$(wc -l < "$scan/log_named.tsv" | tr -d ' ')
match=0; differ=0; missing=0
while IFS=$'\t' read -r rel want; do
  f="$src/$rel"
  if [ ! -f "$f" ]; then missing=$((missing + 1)); log "    NAMED BUT NOT FETCHED: $rel"; continue; fi
  got=$(dig "$f")
  if [ "$got" = "$want" ]; then match=$((match + 1)); else differ=$((differ + 1)); log "    DIGEST DIFFERS: $rel"; fi
done < "$scan/log_named.tsv"
# The other direction too: a staged file the log never names would be an unexplained file in the corpus.
cut -d'|' -f1 "$scan/manifest.txt" | LC_ALL=C sort -u > "$scan/staged_rel.txt"
grep -Fxv -f <(cut -f1 "$scan/log_named.tsv" | LC_ALL=C sort -u) "$scan/staged_rel.txt" > "$scan/unnamed.txt" || true
staged_count=$(wc -l < "$scan/staged_rel.txt" | tr -d ' ')
log "  staged paths the probe log names, and the fetched copy of each one"
log "  (the shipped tree's three settings files are digested on the box but deliberately not staged;"
log "  section 7 prints those lines as the log has them, so they are outside this pairing)"
log "  paths named by the log                                             $total_named"
log "  fetched copies whose digest agrees with the box's digest            $match"
log "  fetched copies whose digest differs                                $differ"
log "  paths named by the log with no fetched copy                        $missing"
log "  staged files the log never names                                   $(wc -l < "$scan/unnamed.txt" | tr -d ' ')"
sed 's/^/      unnamed: /' "$scan/unnamed.txt"
check "one fetched copy per staged path, digest matching the box's" \
  "$staged_count agreed, 0 differing, 0 missing" "$match agreed, $differ differing, $missing missing"
check "no staged file is left unexplained by the probe log" "0" "$(wc -l < "$scan/unnamed.txt" | tr -d ' ')"
log ''
log "  the probe's own machine-readable line, as the fetched log holds it, and the fields this witness"
log "  recomputed from fetched bytes independently of it"
probe_json=$(grep -m1 '{"probe":"20"' "$decoded")
log "  $probe_json"
w_files=$(awk 'END { print NR }' "$scan/manifest.txt")
w_bytes=$(awk -F'|' '{ t += $2 } END { print t+0 }' "$scan/manifest.txt")
check "the probe's own staged-file count, against this witness's recomputation" \
  "$w_files" "$(sed 's/.*"staged_files":\([0-9]*\).*/\1/' <<<"$probe_json")"
check "the probe's own staged-byte total, against this witness's recomputation" \
  "$w_bytes" "$(sed 's/.*"staged_bytes":\([0-9]*\).*/\1/' <<<"$probe_json")"
check "the probe's own staged manifest digest, against this witness's recomputation" \
  "$witness_manifest" "$(sed 's/.*"staged_manifest_sha256":"\([0-9a-f]*\)".*/\1/' <<<"$probe_json")"
check "the probe's own shipped-exe digest, against the fetched copy's digest" \
  "$(dig "$dumpexe")" "$(sed 's/.*"shipped_exe_sha256":"\([0-9a-f]*\)".*/\1/' <<<"$probe_json")"
check "the probe's own minidump count, against the copies this fetch holds" \
  "$(find "$raw/p19crash" -name '*.dmp' | wc -l | tr -d ' ')" "$(sed 's/.*"p19_minidumps":\([0-9]*\).*/\1/' <<<"$probe_json")"
log ''

log "=== 3. the staged port checkout, against this branch's own files ==="
# Every port file the probe staged is compared, path by path, with this branch's copy of the same path.
port_same=0; port_diff=0; port_none=0; port_diff_files=""
for f in CMakeLists.txt CMakePresets.json framework_pins.txt BUILDING.md VERSION src/main.c src/edition.c \
         src/host_contract.c src/game_rtl.c src/gen_stubs.c src/variables.h src/mouse_cursor.c \
         rom_identity.txt rom_identity.de.txt rom_identity.sv.txt README.md LICENSE .gitignore; do
  if [ ! -f "$src/port/$f" ]; then
    printf '  %-26s NOT STAGED by probe 20\n' "$f"
    port_none=$((port_none + 1)); continue
  fi
  b=$(dig "$root/$f"); s=$(dig "$src/port/$f")
  if [ "$b" = "$s" ]; then
    printf '  %-26s identical to this branch   %s\n' "$f" "$b"
    port_same=$((port_same + 1))
  else
    printf '  %-26s DIFFERS  branch %s  box %s\n' "$f" "$b" "$s"
    port_diff=$((port_diff + 1)); port_diff_files="$port_diff_files $f"
  fi
done
log ''
log "  the file above that differs, and how"
gi_box="$src/port/.gitignore"; gi_branch="$root/.gitignore"
log "  box copy    : $(stat -f '%z' "$gi_box") B  $(wc -l < "$gi_box" | tr -d ' ') lines  $(dig "$gi_box")"
log "  branch copy : $(stat -f '%z' "$gi_branch") B  $(wc -l < "$gi_branch" | tr -d ' ') lines  $(dig "$gi_branch")"
log "  lines in the branch copy and absent from the box copy:"
LC_ALL=C comm -23 <(LC_ALL=C sort "$gi_branch") <(LC_ALL=C sort "$gi_box") | sed 's/^/    /'
log "  lines in the box copy and absent from the branch copy:"
LC_ALL=C comm -13 <(LC_ALL=C sort "$gi_branch") <(LC_ALL=C sort "$gi_box") | sed 's/^/    /'
check "this branch and the box's staged port copy differ in one path, .gitignore" \
  "17 identical, 1 differing (.gitignore), 0 not staged" \
  "$port_same identical, $port_diff differing$( [ "$port_diff_files" = " .gitignore" ] && echo ' (.gitignore)' || echo " ($port_diff_files)"), $port_none not staged"
check "that path differs by lines this branch has and the box copy does not" \
  "1 line only in the branch copy, 0 only in the box copy" \
  "$(LC_ALL=C comm -23 <(LC_ALL=C sort "$gi_branch") <(LC_ALL=C sort "$gi_box") | wc -l | tr -d ' ') line only in the branch copy, $(LC_ALL=C comm -13 <(LC_ALL=C sort "$gi_branch") <(LC_ALL=C sort "$gi_box") | wc -l | tr -d ' ') only in the box copy"
log ''
log "  the box's own record of version control in either checkout"
grep -E '\.git present|\.gitmodules' "$decoded" | sed 's/^ *//;s/^/  probe 20: /'
log ''

log "=== 4. the box's framework tree, against the framework commit this branch pins ==="
# framework_pins.txt names one commit.  This branch's copy of that file is byte-identical to the box's
# copy (section 3), so the box's checkout and this branch name the same framework revision.  The
# comparison below reads that commit's objects, not a working tree, and pairs each staged framework file
# with the object stored for it at that commit.
log "  branch framework_pins.txt : $(cat "$root/framework_pins.txt")"
if git -C "$fwlocal" cat-file -e "$pin^{commit}" 2>/dev/null; then
  log "  framework checkout read for the objects : $fwlocal"
  git -C "$fwlocal" show -s --format='  pinned commit %H  %s' "$pin"
  python3 -B - "$src/framework" "$fwlocal" "$pin" "$scan" <<'PY'
import hashlib, os, subprocess, sys
stage, fwlocal, pin, scan = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
same, diff, missing = [], [], []
for dirpath, dirs, files in os.walk(stage):
    dirs.sort()
    for fn in sorted(files):
        p = os.path.join(dirpath, fn)
        rel = os.path.relpath(p, stage)
        r = subprocess.run(["git", "-C", fwlocal, "cat-file", "blob", "%s:%s" % (pin, rel)],
                           capture_output=True)
        box = hashlib.sha256(open(p, "rb").read()).hexdigest()
        if r.returncode != 0:
            missing.append((rel, box))
            continue
        up = hashlib.sha256(r.stdout).hexdigest()
        (same if up == box else diff).append((rel, box, up))
for name, rows in (("pin_identical", same), ("pin_diff", diff), ("pin_absent", missing)):
    with open(os.path.join(scan, name + ".txt"), "w") as fh:
        fh.writelines("%s\n" % r[0] for r in rows)
print("  staged framework files compared                : %d" % (len(same) + len(diff) + len(missing)))
print("  byte-identical to that commit's object          : %d" % len(same))
print("  differ from that commit's object                : %d" % len(diff))
print("  no path by that name at that commit             : %d" % len(missing))
for rel, box, up in diff:
    print("    DIFFERS  %-44s box %s  pinned %s" % (rel, box[:20], up[:20]))
for rel, box in missing:
    print("    NOT AT THAT COMMIT  %-33s box %s" % (rel, box[:20]))
PY
else
  log "  the pinned commit is not in any framework checkout readable from here"
  log "  (set SNESRECOMP_FRAMEWORK_CHECKOUT to a framework checkout that holds it)"
  log "  no claim about the box's framework tree against that commit is made from this run"
fi
log ''
log "  the same question asked without a second checkout: do the staged bytes reverse-apply this branch's patches?"
# Each patch file is tried in reverse against a fresh copy of the staged framework tree.  A clean
# reverse apply means the staged bytes already carry the patch; a failing one means they do not.  The
# paths each patch names are listed first, because a patch whose target the corpus does not carry cannot
# be judged from these bytes at all.  -p1 is how the port applies them (a/ and b/ prefixes).
tmpfw="$scan/fw_tree"
: > "$scan/carry_targets.txt"
: > "$scan/patch_verdicts.txt"
for p in "$root"/tools/*_framework.patch; do
  name="$(basename "$p")"
  printf -- '  --- %s ---\n' "$name"
  grep '^diff --git' "$p" | sed -E 's|^diff --git a/[^ ]+ b/||' > "$scan/patch_paths.txt"
  while IFS= read -r t; do
    if [ -f "$src/framework/$t" ]; then
      printf '      %-48s staged from the box\n' "$t"
    else
      printf '      %-48s not in the staged corpus (the box log names this path absent)\n' "$t"
    fi
  done < "$scan/patch_paths.txt"
  rm -rf "$tmpfw"; cp -R "$src/framework" "$tmpfw"
  # GIT_CEILING_DIRECTORIES keeps git from reading this repository's index for a copy that happens to
  # sit inside it: the check must read the staged bytes and nothing else.
  if err=$(cd "$tmpfw" && GIT_CEILING_DIRECTORIES="$scan" git apply -p1 -R --check "$p" 2>&1); then
    printf '      %-48s the staged bytes carry this patch (reverse apply is clean)\n' "$name"
    printf '%s\t%s\n' "$name" carries >> "$scan/patch_verdicts.txt"
    sed -E 's|^|'"$name"'\t|' "$scan/patch_paths.txt" >> "$scan/carry_targets.txt"
  else
    printf '      %-48s the staged bytes do not carry this patch\n' "$name"
    printf '%s\t%s\n' "$name" absent >> "$scan/patch_verdicts.txt"
    printf '%s\n' "$err" | grep -E '^error|^Checking' | sed 's/^/        /'
  fi
done
log ''
log "  the two questions answered from different bytes: which framework files differ from the pinned"
log "  commit, and which files are named by the patches the staged tree already carries"
if [ -f "$scan/pin_diff.txt" ]; then
  cut -f2 "$scan/carry_targets.txt" | LC_ALL=C sort -u > "$scan/expected_changed.txt"
  LC_ALL=C cat "$scan/pin_diff.txt" "$scan/pin_absent.txt" 2>/dev/null | LC_ALL=C sort -u > "$scan/actually_changed.txt"
  log "  patches whose reverse apply is clean, with their target-path counts:"
  while IFS=$'\t' read -r nm verdict; do
    n=$(cut -f1 "$scan/carry_targets.txt" | grep -cx "$(printf "%s" "$nm" | sed "s/[.]/[.]/g")" || true)
    printf '    %-46s %-8s %s target paths\n' "$nm" "$verdict" "$n"
  done < "$scan/patch_verdicts.txt"
  log "  framework paths differing from the pin, or absent at it:"
  sed 's/^/    /' "$scan/actually_changed.txt"
  log "  target paths of the carrying patches:"
  sed 's/^/    /' "$scan/expected_changed.txt"
  check "the set of framework files the pin says changed is the set the carrying patches name" \
    "identical sets" "$(cmp -s "$scan/expected_changed.txt" "$scan/actually_changed.txt" && echo identical sets || echo different sets)"
else
  log "  the pinned commit is not readable from here, so this pairing is not attempted"
fi
log ''

log "=== 5. what the box's two build trees are, in the box's own words ==="
log "  the two checkouts, as the box listed them:"
logblock '=== 1. the two checkouts' '=== 2.' | grep -E '^---|^\.git present|files outside|^\.pdb |^\.exe |^\.c  |^\.py |^\.obj'
log ''
log "  every cache line naming a build or port setting, from each tree's own CMakeCache.txt"
for tree in 'build-windows-x64' 'build-windows-x64-lle'; do
  log "  --- C:\SR\shadowrun\$tree ---"
  sed -n "/^=== C:.SR.shadowrun.$tree ===\$/,/^=== [0-9C]/p" "$decoded" \
    | sed -n '/--- every cache line naming a build or port setting/,/--- .pdb \/ .ilk/p' \
    | grep -v 'STDLIB_EXTENSIONLESS_HEADERS' | grep -v '^  --- .pdb / .ilk' | sed 's/^  //'
done
log ''
log "  how the two cache blocks differ (first block: the tree the shipped exe came from)"
for tree in 'build-windows-x64' 'build-windows-x64-lle'; do
  sed -n "/^=== C:.SR.shadowrun.$tree ===\$/,/^=== [0-9C]/p" "$decoded" \
    | sed -n '/--- every cache line naming a build or port setting/,/--- .pdb \/ .ilk/p' \
    | grep -v 'STDLIB_EXTENSIONLESS_HEADERS' | grep -v '^  --- .pdb / .ilk' | sed 's/^  //' \
    > "$scan/cache_$tree.txt"
done
diff "$scan/cache_build-windows-x64.txt" "$scan/cache_build-windows-x64-lle.txt" \
  | sed 's/^/  /;s/</release tree has/;s/>/lle tree has/'
check "the two cache blocks agree except for these setting names" \
  "CMAKE_DISABLE_FIND_PACKAGE_SDL3 FETCHCONTENT_BASE_DIR SNESRECOMP_FRAME_IMPL ShadowrunSNESRecomp_BINARY_DIR" \
  "$(diff "$scan/cache_build-windows-x64.txt" "$scan/cache_build-windows-x64-lle.txt" \
     | grep '^[<>]' | sed 's/^[<>] //; s/[:=].*//' | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//')"
log ''
log "  what each tree's own project file says about debug information for the executable target"
for tree in 'build-windows-x64' 'build-windows-x64-lle'; do
  log "  --- C:\SR\shadowrun\$tree ---"
  sed -n "/^=== C:.SR.shadowrun.$tree ===\$/,/^=== [0-9C]/p" "$decoded" \
    | sed -n '/--- what the project files say about the linker/,/--- object files/p' \
    | grep -E 'project files matched|vcxproj|GenerateDebugInformation|ProgramDataBaseFile' | sed 's/^  //'
  sed -n "/^=== C:.SR.shadowrun.$tree ===\$/,/^=== [0-9C]/p" "$decoded" \
    | sed -n '/--- .pdb \/ .ilk \/ .exp \/ .lib anywhere under this tree/,/--- what the project files/p' \
    | grep -E 'count:|bytes:|^    [0-9]+ \.|\.pdb files under this tree' | sed 's/^  /  /'
done
log ''
log "  the outputs of each tree's Release directory, with the digests the box read"
for tree in 'build-windows-x64' 'build-windows-x64-lle'; do
  sed -n "/^=== C:.SR.shadowrun.$tree ===\$/,/^=== [0-9C]/p" "$decoded" \
    | sed -n "/--- the Release (or sub-directory) outputs of this tree/,/^$/p" | sed 's/^  //'
done
log ''
log "  every .pdb, .ilk, .exp, .lib and .exe the box has outside its two build trees"
logblock '--- every .pdb / .ilk / .exp / .lib / .exe outside the build trees' '=== 4.' | sed 's/^ *//'
log ''
log "  the generated ROM identity headers, and the identity files they come from"
logblock '--- the generated ROM identity headers' '=== 5.' | sed 's/^ *//' | grep -v '^$'
log "  the defines in the staged copy from the Release tree:"
grep -E '^#define' "$src/port/build-windows-x64/snesrecomp_rom_identity/snesrecomp_rom_identity.h" | sed 's/^/    /'
log ''

log "=== 6. why every witnessed run says mods: unavailable: with no reason after it ==="
log "  the host line that prints it:"
sed -n '3648,3656p' "$src/framework/runner/src/desktop/host_main.c" | sed 's/^/    /'
log "  the C wrapper that hands it that string:"
sed -n '3196,3210p' "$src/framework/runner/src/mod_runtime.cpp" | sed 's/^/    /'
log "  the initialize that fails, and the check it fails:"
sed -n '3019,3042p' "$src/framework/runner/src/mod_runtime.cpp" | sed 's/^/    /'
log "  set_error and valid_sha256:"
sed -n '303,309p' "$src/framework/runner/src/mod_runtime.cpp" | sed 's/^/    /'
sed -n '395,401p' "$src/framework/runner/src/mod_runtime.cpp" | sed 's/^/    /'
log "  the digest the universal port build passes in:"
grep -n 'SHADOWRUN_UNIVERSAL' -A 8 -B 2 "$src/port/src/main.c" | sed 's/^/    /'
log "  and the catalog side of the same question, from the box's own directory inventory:"
logblock '=== 6. the mods question' '=== 7.' | sed 's/^ *//'
log "  what this branch carries under mods/, path by path:"
( cd "$root" && find mods -type f | LC_ALL=C sort | while IFS= read -r f; do
    printf '    %-44s %9d B  %s\n' "$f" "$(stat -f '%z' "$root/$f")" "$(dig "$root/$f")"
  done )
log "  the framework's build-time proof for a declared catalog, first 12 lines:"
sed -n '1,12p' "$src/framework/runner/snes_check_mod_catalog.cmake" | sed 's/^/    /'
log "  where the mod switch is set for this port (this branch's own CMakeLists.txt, box copy identical):"
grep -n 'SNESRECOMP_ENABLE_MODS' -B 4 -A 2 "$root/CMakeLists.txt" | sed 's/^/    /'
log ''

log "=== 7. the control surface a scripted round can use ==="
log "  the renderer control: comment, list, enumeration, choice with its fallback, and application:"
sed -n '764,841p' "$src/framework/runner/src/desktop/host_main.c" | sed 's/^/    /'
log "  where that setting is read and written back by the config layer:"
grep -n 'Renderer' "$src/framework/runner/src/desktop/mmx_config.c" | sed 's/^/    /'
log "  the script commands a run can issue:"
sed -n '1064,1076p' "$src/framework/runner/src/desktop/host_main.c" | sed 's/^/    /'
grep -n 'script: unknown command\|script: loaded\|SNESRECOMP_DUMP_DIR' \
  "$src/framework/runner/src/desktop/host_main.c" | sed 's/^/    /'
log "  the gate guest keyboard input sits behind:"
sed -n '4835,4847p' "$src/framework/runner/src/desktop/host_main.c" | sed 's/^/    /'
log "  the seat defaults, and the config keys that carry them:"
sed -n '680,692p' "$src/framework/runner/src/desktop/mmx_config.c" | sed 's/^/    /'
sed -n '947,958p' "$src/framework/runner/src/desktop/mmx_config.c" | sed 's/^/    /'
grep -n 'ConfigHasPlayerSource' "$src/framework/runner/src/desktop/host_main.c" | head -4 | sed 's/^/    /'
log "  the joypad names a keybinds.ini line may use, and the default bindings that file is written from:"
sed -n '27,66p' "$src/framework/runner/src/keybinds.c" | sed 's/^/    /'
sed -n '79,93p' "$src/framework/runner/src/keybinds.c" | sed 's/^/    /'
log "  how a bound key becomes a pad bit, and what an unbound one does:"
sed -n '318,340p' "$src/framework/runner/src/keybinds.c" | sed 's/^/    /'
log "  the settings files the shipped tree carries, printed as the box read their bytes:"
logblock '--- the settings files the shipped tree carries' '=== 6. the mods question' | sed 's/^ *//' \
  | grep -v '^$' | head -80
log ''

log "=== 8. the captured stack windows of all twenty-eight probe 19 dumps ==="
# This is not a stack walk and nothing here names a call chain.  The decoder reads the bytes a dump
# captured from rsp upward and reports which of them are addresses inside a module the dump's own module
# list names, with that module's own section table saying whether the address falls in executable code,
# and with the image's own exception metadata (.pdata) naming the function range a code address falls in.
log "  module files this run has, with their digests:"
for f in "$dumpexe" "$atio" "$win32u"; do
  log "    $(stat -f '%z' "$f") B  sha256 $(dig "$f")  $(basename "$f")"
done
log ''
python3 -B "$root/tests/winprobe/minidump_stack_scan.py" "$raw"/p19crash/*/*.dmp \
  --pe "$dumpexe" --pe "$atio" --pe "$win32u" --show-words 0 --agg-limit 12 > "$scan/stack_window_scan.txt" 2>&1
check "the decoder exits cleanly" "0" "$?"
log "  full decoder output : $(wc -l < "$scan/stack_window_scan.txt" | tr -d ' ') lines  sha256 $(dig "$scan/stack_window_scan.txt")"
grep -E '^(pe_files_supplied|dumps_in_scope|aggregate)' "$scan/stack_window_scan.txt" | sed 's/^/  /'
log "  dumps fetched here : $(find "$raw"/p19crash -name '*.dmp' | wc -l | tr -d ' ')   dumps the decoder says it scanned : $(grep -c '^scan_dump: ' "$scan/stack_window_scan.txt")"
d_fetched=$(find "$raw"/p19crash -name '*.dmp' | wc -l | tr -d ' ')
d_scanned=$(grep -c '^scan_dump: ' "$scan/stack_window_scan.txt")
d_reported=$(grep -m1 '^dumps_in_scope: ' "$scan/stack_window_scan.txt" | sed 's/[^0-9]*//g')
check "the decoder scanned one window per fetched dump, and reports that count itself" \
  "$d_fetched,$d_fetched,$d_fetched" "$d_fetched,$d_scanned,$d_reported"
log ''
log "  per dump: words in the captured window, words inside executable sections, nearest such word"
awk '/^scan_dump: / { tag = $2 }
     /^scan_file: /  { file = $2 }
     /^scan_words: / { w = $2 }
     /^scan_code_words: / { c = $2 }
     /^scan_data_words: / { d = $2 }
     /^scan_words_in_modules_with_no_file_here: / { n = $2 }
     /^scan_first_code_word_above_rsp: / { printf "    %-6s %-44s words %4d  code %3d  data %3d  module with no file here %3d  first code word at %s\n", tag, file, w, c, d, n, $2 }' \
  "$scan/stack_window_scan.txt"
log ''
log "  the offsets those captured windows name, and in how many of the twenty-eight dumps"
sed -n '/# offsets named by the captured windows/,$p' "$scan/stack_window_scan.txt"
log ''

log "=== 9. what the image itself says about the code ranges every dump names ==="
# The offsets named by all twenty-eight dumps sit in the last few pages of the image's .text.  Their
# ranges come from the image's own .pdata table (section 8).  The header fields, section table and
# disassembly below come from the host's objdump over the fetched copy of the image, and the import slot
# names come from the image's own import directory.  The file carries no COFF symbol table, so no name is
# claimed for any of these ranges: what follows is what the bytes do.
log "  the image's own optional header fields (objdump -p):"
objdump -p "$dumpexe" 2>/dev/null | sed -n '/file format coff-x86-64/,/^NumberOf/p' | sed 's/^/    /'
log "  the image's own section table (objdump -h, VMA as the file states it):"
objdump -h "$dumpexe" 2>/dev/null | sed -n '/Sections:/,$p' | sed 's/^/    /'
log "  the COFF symbol table the file carries:"
objdump -t "$dumpexe" 2>/dev/null | sed -n '/SYMBOL TABLE/,$p' | sed 's/^/    /' | head -6
log "  the image's data directories, as the host tool reads them from the file:"
objdump -p "$dumpexe" 2>/dev/null | sed -n '/^Entry /p' | sed 's/^/    /'
log "  what the file does not declare, and does not carry:"
python3 -B - "$dumpexe" "$root/tests/winprobe" <<'PY'
import re, struct, sys
sys.path.insert(0, sys.argv[2])
import pe_export

data = open(sys.argv[1], "rb").read()
hdr = pe_export.parse(data)
lrva, lsz = hdr["ddirs"][10]
names = ["export", "import", "resource", "exception", "certificate", "base relocation", "debug",
         "architecture", "global pointer", "TLS", "load configuration", "bound import",
         "import address table", "delay import", "CLR", "reserved"]
for i, n in enumerate(names):
    rva, sz = hdr["ddirs"][i]
    if rva or sz:
        print("    directory %-20s rva 0x%X size 0x%X" % (n, rva, sz))
    else:
        print("    directory %-20s empty" % n)
coff, _ = pe_export.rva_to_off(data, hdr, lrva)
cfg_size = struct.unpack_from("<I", data, coff)[0]
guard_rva, guard_count = struct.unpack_from("<QQ", data, coff + 0xC8)
print("    load configuration size %d at rva 0x%X; guard-function table rva 0x%X count %d"
      % (cfg_size, lrva, guard_rva, guard_count))
print("    occurrences of the byte sequence pdb in any case anywhere in the file: %d"
      % len(re.findall(rb"(?i)pdb", data)))
PY
log "  objdump identity (the host tool the disassembly came from):"
objdump --version 2>/dev/null | sed -n '1,2p' | sed 's/^/    /'
: > "$scan/disasm_named_ranges.txt"
for r in $ranges; do
  lo="${r%%:*}"; hi="${r##*:}"
  log ''
  log "  disassembly of $lo through $hi, written against the file's own image base:"
  objdump -d --section=.text --start-address="$(( 0x140000000 + lo ))" --stop-address="$(( 0x140000000 + hi + 1 ))" \
    "$dumpexe" 2>/dev/null | sed -n '/^Disassembly/,$p' | tee -a "$scan/disasm_named_ranges.txt" | sed 's/^/    /'
done
log ''
log "  the three offsets every dump names, and the image entry point, as instructions, each with the"
log "  instruction the file puts just before it (the disassembly above, same bytes, same tool)"
for off in 640000 640C7C 640EC8 6440DC 640CEC; do
  off="$(printf '%06x' "0x$off")"
  printf '    0x%s\n' "$off"
  awk -v tgt="140${off}:" '
    /^Disassembly of section/ { prev = ""; next }
    $0 ~ ("^" tgt) {
      if (prev == "") print "      this range begins here, so the output above holds no earlier instruction"
      else printf "      before  %s\n", prev
      printf "      at      %s\n", $0; found = 1 }
    /^[0-9a-f]+:/ { prev = $0 }
    END { if (!found) print "      no instruction at this address in the ranges above" }' \
    "$scan/disasm_named_ranges.txt" | sed 's/^/    /'
done
before_640C7C=$(awk '/^140640c7c:/ { print prev } /^[0-9a-f]+:/ { prev = $0 }' \
  "$scan/disasm_named_ranges.txt" | awk -F'\t' '{ printf "%s %s", $2, $3 }' | sed 's/ <.*//' | tr -s ' ')
before_640000=$(awk '/^140640000:/ { print prev } /^[0-9a-f]+:/ { prev = $0 }' \
  "$scan/disasm_named_ranges.txt" | awk -F'\t' '{ printf "%s %s", $2, $3 }' | sed 's/ <.*//' | tr -s ' ')
check "the 0x640C7C every dump names is the instruction after a direct call in the image" \
  "callq 0x14006dd80" "$before_640C7C"
check "the 0x640000 every dump names is the instruction after an indirect call through an import slot" \
  "callq *0x5480(%rip) # 0x140645480" "$before_640000"
log ''
log "  the exception directory (.pdata): the table's own numbers, and the records holding those offsets"
# Data directory 3 is the exception directory: a sorted array of 12-byte records, each one a begin RVA,
# an end RVA, and the RVA of an unwind-info block (its low 3 bits are the record's version and flags
# fields).  This reads the array itself: how many records, whether they are sorted, whether one unwind
# block serves many records, what version the records carry, and which record holds each named offset.
# It does not decode the unwind codes inside those blocks, so it names no handler and no frame layout.
python3 -B - "$dumpexe" "$root/tests/winprobe" <<'PY' | tee "$scan/pdata_named.txt"
import collections, struct, sys
sys.path.insert(0, sys.argv[2])
import pe_export

path = sys.argv[1]
data = open(path, "rb").read()
hdr = pe_export.parse(data)
prva, prsz = hdr["ddirs"][3]
poff, _ = pe_export.rva_to_off(data, hdr, prva)
records = [struct.unpack_from("<III", data, poff + 12 * i) for i in range(prsz // 12)]
print("  exception directory rva 0x%X size 0x%X   records %d" % (prva, prsz, len(records)))
print("  records ordered by begin RVA throughout the table: %s"
      % all(records[i][0] < records[i + 1][0] for i in range(len(records) - 1)))
print("  version field values across all records: %s"
      % ", ".join("%d in %d" % (k, v) for k, v in sorted(collections.Counter(r[2] & 3 for r in records).items())))
share = collections.Counter(r[2] & ~7 for r in records)
print("  distinct unwind-info RVAs: %d   most-served block: rva 0x%X used by %d records"
      % (len(share), share.most_common(1)[0][0], share.most_common(1)[0][1]))
print("  blocks used by 100 or more records: %d" % sum(1 for v in share.values() if v >= 100))
print("  the four ranges section 8 reports, as the exception directory states the records that begin at them:")
for b0 in (0x63FFEC, 0x640B70, 0x640EC8, 0x6440DC):
    recs = [(b, e, u) for b, e, u in records if b == b0]
    if not recs:
        print("    no record begins at 0x%06X" % b0)
    for b, e, u in recs:
        print("    record 0x%06X-0x%06X covers 0x%06X through 0x%06X (%d B)  unwind rva 0x%X  that block"
              "  serves %d records  version %d  flags %d"
              % (b, e, b, e - 1, e - b, u & ~7, share[u & ~7], u & 3, (u >> 2) & 7))
named_offsets = (0x640000, 0x640C7C, 0x640EC8)
for t in named_offsets:
    hits = [(b, e, u) for b, e, _ in records if b <= t < e]
    if not hits:
        print("    0x%06X  no record reaches this address" % t)
    for b, e, _u in hits:
        print("    0x%06X  held by record 0x%06X-0x%06X (begin inclusive, end exclusive)" % (t, b, e))
named_offsets = (0x640000, 0x640C7C, 0x640EC8)
held = sum(1 for t in named_offsets if len([1 for b, e, _ in records if b <= t < e]) == 1)
print("  the three offsets every dump names, each inside exactly one record: %d of %d"
      % (held, len(named_offsets)))
tail = [(b, e) for b, e, _ in records if b >= 0x63FFEC]
print("  records beginning at or above 0x63FFEC: %d, spanning 0x%X-0x%X, %d B of begin-to-end range in all"
      % (len(tail), tail[0][0], max(e for _, e in tail), sum(e - b for b, e in tail)))
PY
check "each offset every dump names sits in exactly one exception-directory record" "3 of 3" \
  "$(grep -m1 'each inside exactly one record' "$scan/pdata_named.txt" | sed 's/.*: //')"

log ''
log "  where the three offsets every dump names fall, by the file's own section table, and whether the"
log "  file declares a COFF symbol table"
secs=$(python3 -B - "$dumpexe" "$root/tests/winprobe" <<'PY'
import struct, sys
sys.path.insert(0, sys.argv[2])
import pe_export

data = open(sys.argv[1], "rb").read()
hdr = pe_export.parse(data)
coff = struct.unpack_from("<I", data, 0x3C)[0]
print("    COFF file header: symbol table pointer %d, symbol count %d"
      % (struct.unpack_from("<I", data, coff + 12)[0], struct.unpack_from("<I", data, coff + 16)[0]))
for name, va, vs, rawp, rawsz in hdr["sections"]:
    print("    section %-8s rva 0x%X  virtual size 0x%X  raw pointer 0x%X  raw size 0x%X"
          % (name, va, vs, rawp, rawsz))
for rec in pe_export.debug_records(data, hdr):
    print("    debug directory entry: type %d (%s) size %d rva 0x%X"
          % (rec["type"], rec["name"], rec["size"], rec["rva"]))
for off in (0x640000, 0x640C7C, 0x640EC8):
    _o, name = pe_export.rva_to_off(data, hdr, off)
    print("    0x%06X is in section %s" % (off, name or "no section"))
PY
)
log "$secs"
check "the three offsets named by all twenty-eight dumps fall in .text" \
  "3 of 3 named offsets in section .text" \
  "$(printf '%s\n' "$secs" | grep -c 'is in section .text') of 3 named offsets in section .text"
check "the file declares no COFF symbol table" \
  "symbol table pointer 0, symbol count 0" \
  "$(printf '%s\n' "$secs" | grep -m1 'COFF file header' | sed -E 's/.*symbol table pointer ([0-9]+), symbol count ([0-9]+)/symbol table pointer \1, symbol count \2/')"
check "the image's one debug directory entry is not a CodeView record naming a program database" \
  "1 entry, EXCODE, 0 CodeView entries" \
  "$(printf '%s\n' "$secs" | grep -c 'debug directory entry') entry, $(printf '%s\n' "$secs" | grep -m1 -o 'EXCODE\|CodeView\|REPRO'), $(printf '%s\n' "$secs" | grep -c 'CodeView') CodeView entries"
log ''
log "  every indirect call or jump in those ranges, resolved through the image's own import directory"
python3 -B - "$dumpexe" "$root/tests/winprobe" <<'PY'
import re, struct, subprocess, sys
sys.path.insert(0, sys.argv[2])
import pe_export

path = sys.argv[1]
data = open(path, "rb").read()
hdr = pe_export.parse(data)
irva, isz = hdr["ddirs"][1]
off, _ = pe_export.rva_to_off(data, hdr, irva)


def cstr(rva):
    o, _ = pe_export.rva_to_off(data, hdr, rva)
    return data[o:data.index(b"\0", o)].decode("ascii", "replace")


slots, dlls, k = {}, 0, 0
while True:
    ent = struct.unpack_from("<IIIII", data, off + 20 * k)
    if not any(ent):
        break
    ilt, _t, _f, nrva, iat = ent
    tbl = ilt or iat
    to, _ = pe_export.rva_to_off(data, hdr, tbl)
    j = 0
    while True:
        q = struct.unpack_from("<Q", data, to + 8 * j)[0]
        if q == 0:
            break
        if q & (1 << 63):
            name = "#ordinal %d" % (q & 0xFFFF)
        elif q & (1 << 62):
            name = "forwarded " + cstr(q & 0x7FFFFFFF)
        else:
            ho, _ = pe_export.rva_to_off(data, hdr, q & 0x7FFFFFFF)
            name = data[ho + 2:data.index(b"\0", ho + 2)].decode("ascii", "replace")
        slots[iat + 8 * j] = (cstr(nrva), name)
        j += 1
    dlls += 1
    k += 1
iat_rva, iat_size = hdr["ddirs"][0xc]
print("  import directory rva 0x%X size 0x%X   dlls %d   import slots %d"
      % (irva, isz, dlls, len(slots)))
print("  import address table rva 0x%X size 0x%X" % (iat_rva, iat_size))
base = hdr["image_base"] if "image_base" in hdr else 0x140000000
for lo, hi in ((0x63FFEC, 0x6400BF), (0x640B70, 0x640CEC), (0x640EC8, 0x640F23), (0x6440DC, 0x644133)):
    out = subprocess.run(["objdump", "-d", "--section=.text",
                          "--start-address=0x%X" % (base + lo), "--stop-address=0x%X" % (base + hi + 1), path],
                         capture_output=True, text=True).stdout
    for line in out.splitlines():
        m = re.match(r"\s*([0-9a-f]+):\s.*\s(?:call|jmp|qword ptr \[rip)\S*\s+\*.*#\s*(0x[0-9a-f]+)$", line)
        if not m:
            continue
        addr = int(m.group(2), 16) - base
        tgt = slots.get(addr)
        if tgt:
            print("    %s  slot rva 0x%X -> %s!%s" % (m.group(1), addr, tgt[0], tgt[1]))
        elif iat_rva <= addr < iat_rva + iat_size:
            print("    %s  slot rva 0x%X -> inside the import address table, no entry named here"
                  % (m.group(1), addr))
        else:
            o, sec = pe_export.rva_to_off(data, hdr, addr)
            print("    %s  target rva 0x%X -> not an import slot; %s"
                  % (m.group(1), addr, ("in section " + sec) if sec else "no section covers it"))
PY
log ''

log "=== 10. provenance of this witness ==="
for f in "$probe" "$root/tests/winprobe/run_framework_source_inventory_on_windows_host.sh" \
         "$root/tests/winprobe/minidump_stack_scan.py" "$root/tests/winprobe/pe_export.py" \
         "$root/tests/winprobe/19_rate_and_audio_cell.ps1" "$plog" \
         "$raw/20_framework_source_inventory.ps1" "$dumpexe" "$atio" "$win32u"; do
  log "  $(stat -f '%z' "$f") B  $(dig "$f")  $(basename "$f")"
done
log ''
log "probe 20 witness complete"
} | tee "$out"
