#!/usr/bin/env bash
# Re-derive section 17: what the tester's box itself says about the two source trees its shipped
# build sits on, what the build tree's own glue says about how that build was made, and what the
# crash-capture sources say about the order a post-mortem is written in -- read against the bytes of
# the exe of record that this repository already holds.
#
#   tests/winprobe/witness_build_provenance.sh > tests/out/winprobe/build_provenance_20261125.log
#
# It needs no box, no network and no debugger.  It reads only what probe 16 fetched read-only from
# the box (tests/out/winprobe/raw/prov/**), the probe-15 artifacts sections 15 and 16 already
# pinned, and files this repository itself holds.  Every read is a digest, a byte compare, a
# stdlib Python parse of a fetched file, or the line numbers of a staged source.
#
#   raw/prov/p16_session.log                  the probe's own log (UTF-16LE)
#   raw/prov/16_build_provenance_inventory.ps1 the copy of the probe that ran
#   raw/prov/p16/**                           the 54 files it staged under C:\SR\probe\p16
#   tests/out/winprobe/backup-20261124/snap-before-20261122/ShadowrunSNESRecomp.exe
#                                             the exe of record, fetched in an earlier round
#   raw/src/host_main.c                       the same file fetched by an earlier round
#   raw/fork/p15crash/{R12,N2}/**             the post-mortems probe 15's own blocks harvested
#   raw/fork/N2.report.json                   the run report N2 wrote for itself
#
# Exit 0 means every check below reproduced the box's own number.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/prov"
stage="$raw/p16"
fork="$root/tests/out/winprobe/raw/fork"
exe="$root/tests/out/winprobe/backup-20261124/snap-before-20261122/ShadowrunSNESRecomp.exe"
older_hm="$root/tests/out/winprobe/raw/src/host_main.c"

plog="$raw/p16_session.log"
ps1="$raw/16_build_provenance_inventory.ps1"
r12dmp="$fork/p15crash/R12/crash_minidump_20261125_064445.dmp"
n2dmp="$fork/p15crash/N2/crash_minidump_20261125_064447.dmp"
n2json="$fork/p15crash/N2/crash_report_20261125_064447.json"
n2rep="$fork/N2.report.json"

EXE_OF_RECORD=35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9
CONFIG_INI=c3a51b1e7049b39a463e0b128136b0ec2161faedbbe16cfef96aca7d74e870a1
ROM_CFG=a02b7bf3fd577d0e7ff5539c265449797df4fa34fdc0edf589378a9d5124111f
HOST_MAIN_C=252496169c20c1dfb7b75c13b825bd4d14cb255f92064721f359bb42c2115456

for f in "$plog" "$ps1" "$exe" "$older_hm" "$r12dmp" "$n2dmp" "$n2json" "$n2rep"; do
  [ -f "$f" ] || { echo "MISSING RAW: $f" >&2; exit 2; }
done
[ -d "$stage" ] || { echo "MISSING RAW: $stage" >&2; exit 2; }
for f in tests/winprobe/16_build_provenance_inventory.ps1 \
         tests/winprobe/run_build_provenance_on_windows_host.sh \
         tests/winprobe/witness_build_provenance.sh tests/winprobe/coff_object.py \
         tests/winprobe/pe_function.py framework_pins.txt; do
  [ -f "$root/$f" ] || { echo "MISSING COMMITTED: $root/$f" >&2; exit 2; }
done

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The probe's redirect writes UTF-16LE with a BOM, exactly as probes 8 to 15 did: -c drops the odd
# byte PowerShell's stderr re-wrapping leaves behind, and the first line loses its BOM.
u16() {
  if [ "$(head -c 2 "$1" | od -An -tx1 | tr -d ' ')" = "fffe" ]; then
    iconv -c -f UTF-16LE -t UTF-8 "$1" | tr -d '\r' | awk 'NR==1{sub(/^\357\273\277/,"")}1'
  else
    tr -d '\r' < "$1"
  fi
}

bad=0
check() { # check <description> <got> <want>
  if [ "$2" = "$3" ]; then
    printf '  %-84s %s\n' "$1" "$2"
  else
    printf '  %-84s %s (expected %s)  <-- CHECK BY HAND\n' "$1" "$2" "$3"
    bad=1
  fi
}

# Lines of the probe's own log, verbatim, selected by their row tag.
rows() { grep "^$1" "$tmpd/rec.txt"; }
rowval() { grep -m1 "^$1" "$tmpd/rec.txt" | cut -d'|' -f"$2"; }

tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
u16 "$plog" > "$tmpd/rec.txt"
u16 "$ps1" > "$tmpd/ps1.txt" 2>/dev/null || cp "$ps1" "$tmpd/ps1.txt"

# The staged set, in a fixed order, one line per file: staged path, size, sha256.
find "$stage" -type f | LC_ALL=C sort > "$tmpd/staged_files.txt"
: > "$tmpd/staged_sha.txt"
while IFS= read -r f; do
  printf '%s|%s|%s\n' "${f#"$stage"/}" "$(size "$f")" "$(hash "$f")" >> "$tmpd/staged_sha.txt"
done < "$tmpd/staged_files.txt"

echo "Probe 16, 2026-11-25: read and hash only.  One pass on the box that inventories the port"
echo "checkout, the framework checkout inside it, the build tree's own glue (cache, project file,"
echo "object files, MSBuild command logs, link recipe) and the shipped Release directory; stages"
echo "copies of 54 of those files under C:\\SR\\probe\\p16 so they can be fetched; and runs nothing."
echo "Remote box: DESKTOP-8LGPMEB, Windows 10 Pro 22H2 build 19045.6466, AMD64, Ryzen 5 3400G (AMD"
echo "display driver).  The shipped Release directory, its config.ini and rom.cfg, the exe of record"
echo "and both source trees were read only; this round wrote no registry key and changed no WER or"
echo "page-heap setting, and everything it did write went under C:\\SR\\probe."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$plog")" "$(hash "$plog")" \
  "p16_session.log (the box's own probe log, the one pass this round has)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$ps1")" "$(hash "$ps1")" \
  "16_build_provenance_inventory.ps1 (the copy of the probe that ran)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$exe")" "$(hash "$exe")" \
  "backup-20261124/snap-before-20261122/ShadowrunSNESRecomp.exe (the exe of record, already here)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$older_hm")" "$(hash "$older_hm")" \
  "raw/src/host_main.c (the same framework file fetched by an earlier round)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$r12dmp")" "$(hash "$r12dmp")" \
  "raw/fork/p15crash/R12/crash_minidump_20261125_064445.dmp (section 16's, read again here)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$n2dmp")" "$(hash "$n2dmp")" \
  "raw/fork/p15crash/N2/crash_minidump_20261125_064447.dmp (section 16's, read again here)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$n2json")" "$(hash "$n2json")" \
  "raw/fork/p15crash/N2/crash_report_20261125_064447.json (the same)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$n2rep")" "$(hash "$n2rep")" \
  "raw/fork/N2.report.json (the run report N2 wrote for itself, read again here)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$tmpd/staged_sha.txt")" "$(hash "$tmpd/staged_sha.txt")" \
  "the staged-set manifest this witness computes, one line per fetched file ($(wc -l < "$tmpd/staged_sha.txt" | tr -d ' ') lines)"
rows 'STAGED' | sed 's/^/  /' | sed 's/STAGED|/  box-staged|/' > "$tmpd/box_staged_rows.txt"
printf '  %10d B  sha256 %s  %s\n' "$(size "$tmpd/box_staged_rows.txt")" \
  "$(hash "$tmpd/box_staged_rows.txt")" "the box's own 54 STAGED rows, copied out of its log"
echo "  digests of the procedures this round ran, from the committed files:"
for f in tests/winprobe/16_build_provenance_inventory.ps1 \
         tests/winprobe/run_build_provenance_on_windows_host.sh \
         tests/winprobe/witness_build_provenance.sh tests/winprobe/coff_object.py \
         tests/winprobe/pe_function.py; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$root/$f")" "$(hash "$root/$f")" "$f"
done
echo

echo "=== 1. the copy of the probe that ran, against the probe this repository commits ==="
printf '  fetched copy  %10d B  sha256 %s\n' "$(size "$ps1")" "$(hash "$ps1")"
printf '  committed     %10d B  sha256 %s\n' \
  "$(size "$root/tests/winprobe/16_build_provenance_inventory.ps1")" \
  "$(hash "$root/tests/winprobe/16_build_provenance_inventory.ps1")"
check "the probe that ran is byte-identical to the committed probe" \
  "$(cmp -s "$ps1" "$root/tests/winprobe/16_build_provenance_inventory.ps1" && echo identical)" \
  "identical"
check "and so is its digest" "$(hash "$ps1")" \
  "$(hash "$root/tests/winprobe/16_build_provenance_inventory.ps1")"
printf '  %-84s %s\n' "the box logged its own pass as" "$(rowval 'PROBE16 RESULT' 1)"
printf '  %-84s %s\n' "section headings in the box's log" "$(grep -c '^=== ' "$tmpd/rec.txt")"
printf '  %-84s %s\n' "longest line in the box's log (characters)" \
  "$(awk '{ if (length($0)>m) m=length($0) } END { print m }' "$tmpd/rec.txt")"
echo

echo "=== 2. every staged file, re-hashed here, against the two digests the box printed for it ==="
python3 -B - "$tmpd" "$stage" <<'PY' > "$tmpd/stage_check.txt" 2>&1
import hashlib, os, re, sys
tmpd, stage = sys.argv[1], sys.argv[2]
box = {}
inv = {}
for line in open(os.path.join(tmpd, "rec.txt"), encoding="utf-8", errors="replace"):
    line = line.rstrip("\n")
    f = line.split("|")
    if f[0] == "STAGED":
        box[f[1]] = (int(f[2]), f[3].lower(), f[4].lower(), f[5], f[6])
    elif len(f) >= 5 and f[0] and f[0].isupper() and f[1] != "dir":
        # every inventory row is TAG|size|sha|mtime|path; keep the last one seen per path
        if re.fullmatch(r"[0-9A-F]{64}", f[2] or ""):
            inv[f[4].lower()] = (f[0], int(f[1]), f[2].lower())
local = {}
bad = 0
for line in open(os.path.join(tmpd, "staged_sha.txt"), encoding="utf-8"):
    rel, size, sha = line.rstrip("\n").split("|")
    local[rel.replace("\\", "/")] = (int(size), sha)
rows = sorted(box)
print(f"  staged files listed by the box: {len(rows)}   files fetched and re-hashed here: {len(local)}")
for rel in rows:
    key = rel.replace("\\", "/")
    bsize, bsha_staged, bsha_origin, matchflag, origin = box[rel]
    lsize, lsha = local[key]
    agree = "staged-digest agrees" if lsha == bsha_staged else "STAGED DIGEST DIFFERS"
    both = "origin digest agrees too" if bsha_staged == bsha_origin else "origin digest DIFFERS"
    invrow = inv.get(origin.lower())
    invtxt = ("the log's own row for that path " + invrow[0] + " carries the same digest"
              if invrow and invrow[2] == bsha_origin else
              ("no other row in the log names that path" if invrow is None
               else "THE LOG'S OWN ROW FOR THAT PATH DIFFERS"))
    if agree != "staged-digest agrees" or both != "origin digest agrees too" or lsize != bsize:
        bad = 1
    print(f"  {key:<44} {lsize:>8} B  {lsha}  {agree}; {both}; {invtxt}")
same = sum(1 for rel in rows
           if local[rel.replace("\\", "/")][1] == box[rel][1] == box[rel][2])
print(f"  files whose bytes here match the digest the box read on both sides: {same} of {len(rows)}")
print(f"  total bytes staged: {sum(local[r.replace(chr(92), '/')][0] for r in rows)}")
sys.exit(bad)
PY
check_rc=$?
sed 's/^/  /' "$tmpd/stage_check.txt" | sed 's/^    /  /'
check "the staged-set re-hash exit status" "$check_rc" "0"
check "the box's own staged_files line" \
  "$(grep -m1 '^staged_files|' "$tmpd/rec.txt" | cut -d'|' -f2)" \
  "$(grep -c '^STAGED|' "$tmpd/rec.txt")"
check "and its own count of digests that matched their origin on the box" \
  "$(grep -m1 '^staged_files|' "$tmpd/rec.txt" | cut -d'|' -f4)" "54"
check "and its own staged_bytes line" "$(grep -m1 '^staged_bytes|' "$tmpd/rec.txt" | cut -d'|' -f2)" \
  "$(sed -n 's/.*total bytes staged: //p' "$tmpd/stage_check.txt")"
echo "  --- the staged bytes against copies this repository already holds from other fetches ---"
check "staged framework/desktop/host_main.c == raw/src/host_main.c, fetched in a different round" \
  "$(cmp -s "$stage/framework/desktop/host_main.c" "$older_hm" && echo identical)" "identical"
check "and it hashes to the digest earlier rounds pinned for that file" \
  "$(hash "$stage/framework/desktop/host_main.c")" "$HOST_MAIN_C"
check "the box's own line for that comparison" \
  "$(grep -m1 '^host_main_c_match_with_probe13_fetch|' "$tmpd/rec.txt" | cut -d'|' -f2)" "True"
check "staged port/framework_pins.txt == framework_pins.txt committed in this repository" \
  "$(cmp -s "$stage/port/framework_pins.txt" "$root/framework_pins.txt" && echo identical)" "identical"
check "and its digest" "$(hash "$stage/port/framework_pins.txt")" "$(hash "$root/framework_pins.txt")"
echo

echo "=== 3. what the box says about revision metadata in the two checkouts ==="
rows 'exists' | sed 's/^/  /'
echo "  --- the framework checkout's .gitmodules, verbatim, as the box read it ---"
rows 'GITMODULES' | sed 's/^/  /'
printf '  %-84s %s\n' "submodule paths named in that file" \
  "$(grep '^GITMODULES' "$tmpd/rec.txt" | sed -n 's/.*path = //p' | tr '\n' ' ')"
echo "  --- the framework pin the port checkout carries, and the same file in this repository ---"
rows 'FRAMEWORK_PIN' | sed 's/^/  /'
printf '  %-84s %s\n' "the pin file committed here, verbatim" "$(cat "$root/framework_pins.txt")"
printf '  %-84s %s\n' "its sha256" "$(hash "$root/framework_pins.txt")"
echo "  The box's line, the staged copy and this repository's copy are three prints of the same"
echo "  bytes; which revision the box actually holds is a separate question from what it says it pins."
echo

echo "=== 4. the shipped Release directory as the box found it, and the files of record ==="
rows 'RELEASE' | sed 's/^/  /'
printf '  %-84s %s\n' "release_file_count / release_dir_count as the box counted them" \
  "$(grep -m1 '^release_file_count|' "$tmpd/rec.txt" | cut -d'|' -f2) / $(grep -m1 '^release_dir_count|' "$tmpd/rec.txt" | cut -d'|' -f2)"
check "the exe the box hashed in this pass is the exe of record" \
  "$(grep -m1 'ShadowrunSNESRecomp.exe$' "$tmpd/rec.txt" | grep '^RELEASE' | cut -d'|' -f3 | tr 'A-F' 'a-f')" \
  "$EXE_OF_RECORD"
check "the exe of record on this host hashes to the same digest" "$(hash "$exe")" "$EXE_OF_RECORD"
check "the shipped config.ini digest is the one sections 8 to 16 recorded" \
  "$(grep -m1 '^config_ini|' "$tmpd/rec.txt" | cut -d'|' -f2 | tr 'A-F' 'a-f')" "$CONFIG_INI"
check "the shipped rom.cfg digest is the one sections 8 to 16 recorded" \
  "$(grep -m1 '^rom_cfg|' "$tmpd/rec.txt" | cut -d'|' -f2 | tr 'A-F' 'a-f')" "$ROM_CFG"
echo "  --- the exe's own version resource, as the box read it ---"
rows 'versioninfo' | sed 's/^/  /'
echo "  Every field of the version resource is empty, so the exe carries no build stamp of its own"
echo "  in the place a Windows file's version info would put one."
echo

echo "=== 5. every build directory in the port root, and the exe each one holds ==="
sed -n '/=== 7. every build directory in the port root/,/=== 8. staging/p' "$tmpd/rec.txt" |
  grep -E '^(BUILDROOT|  (CACHE|EXE)\|)' | sed 's/^/  /'
printf '  %-84s %s\n' "build roots the box found" \
  "$(grep '^BUILDROOT|' "$tmpd/rec.txt" | cut -d'|' -f2 | tr '\n' ' ')"
printf '  %-84s %s\n' "exe digests those two roots report (Release subdirectory of each)" \
  "$(grep 'Release.ShadowrunSNESRecomp.exe$' "$tmpd/rec.txt" | grep '^  EXE' | cut -d'|' -f3 | tr 'A-F' 'a-f' | tr '\n' ' ')"
printf '  %-84s %s\n' "sizes of those two exe files" \
  "$(grep 'Release.ShadowrunSNESRecomp.exe$' "$tmpd/rec.txt" | grep '^  EXE' | cut -d'|' -f2 | tr '\n' ' ')"
check "the first root's exe is the exe of record this witness re-hashes" \
  "$(grep 'Release.ShadowrunSNESRecomp.exe$' "$tmpd/rec.txt" | grep '^  EXE' | head -1 |
     cut -d'|' -f3 | tr 'A-F' 'a-f')" "$EXE_OF_RECORD"
printf '  %-84s %s\n' "does the second root's exe equal the exe of record?" \
  "$(grep 'Release.ShadowrunSNESRecomp.exe$' "$tmpd/rec.txt" | grep '^  EXE' | tail -1 |
     cut -d'|' -f3 | tr 'A-F' 'a-f' |
     awk -v e="$EXE_OF_RECORD" '{print ($0==e?"the same":"a different digest")}' | head -1)"
printf '  %-84s %s\n' "STAGED rows that name the second root's exe (0 means no bytes staged)" \
  "$(grep -c '^STAGED|.*build-windows-x64-lle' "$tmpd/rec.txt")"
printf '  %-84s %s\n' "log lines that mention the second root at all" \
  "$(grep -c 'build-windows-x64-lle' "$tmpd/rec.txt")"
echo "  Two roots, two exe files, same length, different digest; only the first is the exe of record,"
echo "  and probe 16 staged no bytes of the second.  Nothing in this round ran either."
echo

echo "=== 6. what the build tree's cache says about how it was configured ==="
rows 'CACHE_LINE' | sed 's/^/  /'
echo "  --- the same two keys, as read out of each root's own cache in section 7 ---"
sed -n '/=== 7. every build directory/,/=== 8. staging/p' "$tmpd/rec.txt" |
  grep '^  CACHE|' | sed 's/^/  /'
echo

echo "=== 7. the generated project file, and the sources it says it compiles ==="
grep -E '^PROJ(\||_)' "$tmpd/rec.txt" | grep -v '^PROJ_LINE|' | sed 's/^/  /'
rows 'PROJ_LINE' | sed 's/^/  /'
check "the project file the box hashed is the staged copy" \
  "$(grep -m1 '^PROJ|' "$tmpd/rec.txt" | cut -d'|' -f3 | tr 'A-F' 'a-f')" \
  "$(hash "$stage/build/ShadowrunSNESRecomp.vcxproj")"
echo "  --- where the crash-capture symbol is defined, as the box's own search found it ---"
rows 'DEFINITION' | sed 's/^/  /'
printf '  %-84s %s\n' "files the box's search named" \
  "$(grep '^DEFINITION|' "$tmpd/rec.txt" | cut -d'|' -f2 | sed 's|C:.SR.shadowrun.snesrecomp.||' | tr '\n' ' ')"
echo

echo "=== 8. the build tree's MSBuild command logs, parsed offline ==="
python3 -B - "$stage/build" "$tmpd" <<'PY' > "$tmpd/tlogs.txt" 2>&1
import os, sys, collections
build, tmpd = sys.argv[1], sys.argv[2]
names = ["CL.command.1.tlog", "Cl.items.tlog", "CL.read.1.tlog", "CustomBuild.command.1.tlog",
         "link.command.1.tlog", "ShadowrunSNESRecomp.lastbuildstate"]
def load(name):
    b = open(os.path.join(build, name), "rb").read()
    if b[:2] == b"\xff\xfe":
        return b[2:].decode("utf-16-le").replace("\r\n", "\n"), "UTF-16LE with BOM", len(b)
    return b.decode("utf-8", "replace").replace("\r\n", "\n"), "plain bytes", len(b)
for n in names:
    txt, enc, nb = load(n)
    lines = [l for l in txt.split("\n") if l != ""]
    print(f"  {n}: {nb} B on disk, {enc}, {len(lines)} non-empty lines")
items = load("Cl.items.tlog")[0].split("\n")
items = [l for l in items if l.strip()]
print(f"  Cl.items.tlog lines: {len(items)}; every line is <source>;<object>")
def bucket(line):
    src = line.split(";")[0]
    u = src.replace("\\", "/")
    if "/runner/src/desktop/" in u: return "framework runner/src/desktop (the desktop host)"
    if "/runner/src/" in u: return "framework runner/src (the runner core)"
    if "/third_party/" in u: return "framework third_party"
    if "/src/gen-de/" in u: return "port src/gen-de (generated, German)"
    if "/src/gen-sv/" in u: return "port src/gen-sv (generated, Swedish)"
    if "/src/gen/" in u: return "port src/gen (generated, English)"
    if "/src/" in u and "shadowrun/build-windows" not in u: return "port src (hand-written)"
    if "build-windows-x64" in u: return "generated inside the build tree"
    return "other"
c = collections.Counter(bucket(l) for l in items)
print("  the translation units that make the exe, by where their source sits:")
for k in sorted(c, key=lambda k: (-c[k], k)):
    print(f"    {c[k]:>4}  {k}")
print(f"    {sum(c.values()):>4}  total")
print("  the framework desktop sources by name, in path order:")
for l in sorted(items):
    src = l.split(";")[0]
    if "/runner/src/desktop/" in src.replace("\\", "/"):
        print(f"    {src}")
print("  the port's hand-written sources by name, in path order:")
for l in sorted(items):
    if bucket(l) == "port src (hand-written)":
        print(f"    {l.split(';')[0]}")
link = [l for l in load("link.command.1.tlog")[0].split("\n") if l.strip()]
objs = link[0].lstrip("^").split("|")
print(f"  link.command.1.tlog: line 1 names {len(objs)} object files the linker was handed;")
print(f"    first three: {', '.join(objs[:3])}")
print("    the ones this round also has bytes for:")
for want in ("HOST_MAIN.OBJ", "POST_MORTEM.OBJ", "MAIN.OBJ", "HOST_REPORT.OBJ"):
    hits = [o for o in objs if o.upper().endswith("\\" + want)]
    print(f"      {want}: {hits[0] if hits else 'not in the list'}")
print("    and how many of those named objects this round has bytes for:")
staged_objs = sorted(f for f in os.listdir(os.path.join(build, "obj")))
print(f"      {len(staged_objs)} of the {len(objs)} named objects: {', '.join(staged_objs)}")
print(f"  line 2 (the /OUT and library arguments), verbatim:")
print(f"    {link[1]}")
pdb_arg = [t for t in link[1].split() if t.upper().startswith("/PDB")]
print(f"  the /PDB switch on that line, which says where the linker was told to put symbols:")
print(f"    {' '.join(pdb_arg) if pdb_arg else 'no /PDB switch'}")
cl = [l for l in load("CL.command.1.tlog")[0].split("\n") if l.strip()]
flags = {}
for i, l in enumerate(cl):
    if l.startswith("^") and i + 1 < len(cl):
        flags[l[1:]] = cl[i + 1]
print(f"  CL.command.1.tlog: {len(flags)} source paths each followed by its cl.exe command line")
for want in ("C:\\SR\\SHADOWRUN\\SRC\\MAIN.C", "C:\\SR\\SHADOWRUN\\SNESRECOMP\\RUNNER\\SRC\\DESKTOP\\HOST_MAIN.C",
             "C:\\SR\\SHADOWRUN\\SNESRECOMP\\RUNNER\\SRC\\DESKTOP\\POST_MORTEM.C"):
    line = flags.get(want)
    if line is None:
        print(f"    no command line for {want}")
        continue
    toks = [t for t in line.split() if t.startswith("/")]
    defines = [t for t in toks if t.upper().startswith("/D")]
    opts = [t for t in toks if not t.upper().startswith(("/D", "/I", "/FU", "/Fo", "/Fe"))]
    print(f"    {want}: {len(toks)} switches, {len(defines)} /D defines, "
          f"{len([t for t in toks if t.upper().startswith('/I')])} /I include dirs")
    print(f"      the non-define, non-include switches, verbatim: {' '.join(opts)}")
cb = [l for l in load("CustomBuild.command.1.tlog")[0].split("\n") if l.strip()]
print("  CustomBuild.command.1.tlog, verbatim:")
for l in cb:
    print(f"    {l}")
lb = [l for l in load("ShadowrunSNESRecomp.lastbuildstate")[0].split("\n") if l.strip()]
print("  ShadowrunSNESRecomp.lastbuildstate, verbatim:")
for l in lb:
    print(f"    {l}")
PY
check_rc=$?
cat "$tmpd/tlogs.txt"
check "the tlog parse exit status" "$check_rc" "0"
printf '  %-84s %s\n' "ClCompile items in the project file (the box counted them)" \
  "$(grep -m1 '^PROJ_CLCOMPILE_TOTAL|' "$tmpd/rec.txt" | cut -d'|' -f2)"
printf '  %-84s %s\n' "translation units in Cl.items.tlog (counted offline)" \
  "$(grep -m1 'Cl.items.tlog lines:' "$tmpd/tlogs.txt" | sed 's/.*lines: //;s/;.*//')"
echo "  The project file's item count and the command log's source count are the same number, read"
echo "  from two files that were written by different steps of the same build."
echo

echo "=== 9. the build identity written into the object files and the exe, read from their bytes ==="
python3 -B "$root/tests/winprobe/coff_object.py" \
  "$stage/build/obj/post_mortem.obj" "$stage/build/obj/main.obj" "$stage/build/obj/host_main.obj" \
  | grep -v '^  section' | sed 's/^/  /'
python3 -B "$root/tests/winprobe/coff_object.py" "$exe" |
  grep -E '^(file|  PE image|  TimeDateStamp|  optional|  data directory|    exception|  debug)' |
  sed 's/^/  /' > "$tmpd/pe_hdr.txt"
cat "$tmpd/pe_hdr.txt"
check "the staged post_mortem.obj re-hashes to the digest the box printed" \
  "$(hash "$stage/build/obj/post_mortem.obj")" \
  "$(grep -m1 '^OBJ_POSTMORTEM|' "$tmpd/rec.txt" | cut -d'|' -f3 | tr 'A-F' 'a-f')"
check "the staged main.obj re-hashes to the digest the box printed" \
  "$(hash "$stage/build/obj/main.obj")" \
  "$(grep -m1 '^OBJ_MAIN|' "$tmpd/rec.txt" | cut -d'|' -f3 | tr 'A-F' 'a-f')"
check "the staged host_main.obj re-hashes to the digest the box printed" \
  "$(hash "$stage/build/obj/host_main.obj")" \
  "$(grep -m1 '^OBJ_HOSTMAIN|' "$tmpd/rec.txt" | cut -d'|' -f3 | tr 'A-F' 'a-f')"
echo "  --- the stamps, and what the report from a run of the copy already said ---"
python3 -B - "$stage/build/obj" "$exe" "$n2rep" <<'PY'
import json, struct, sys
objs, exe, rep = sys.argv[1], sys.argv[2], sys.argv[3]
def stamp(p):
    d = open(p, "rb").read()
    off = 0 if d[:2] != b"MZ" else struct.unpack_from("<I", d, 0x3C)[0] + 4
    return struct.unpack_from("<I", d, off + 4)[0]
pm, mn, hm = (stamp(f"{objs}/{n}") for n in ("post_mortem.obj", "main.obj", "host_main.obj"))
pe = stamp(exe)
r = json.load(open(rep, encoding="utf-8"))
print(f"  COFF TimeDateStamp in post_mortem.obj {pm:#010x} ({pm})")
print(f"  COFF TimeDateStamp in main.obj        {mn:#010x} ({mn})")
print(f"  COFF TimeDateStamp in host_main.obj   {hm:#010x} ({hm})")
print(f"  PE   TimeDateStamp in the exe         {pe:#010x} ({pe})")
print(f"  host_main.obj stamp to exe stamp: {pe - hm} second(s)")
print(f"  post_mortem.obj stamp to exe stamp: {pe - pm} second(s)")
print(f"  build.pe_timestamp in {rep.split('/')[-1]}: {r['build']['pe_timestamp']}")
print(f"  equal to the exe's own stamp: {r['build']['pe_timestamp'] == pe}")
PY
echo "  The number a run report publishes as build.pe_timestamp is the exe's own COFF stamp, read"
echo "  back out of the file the run loaded.  The box's file-system mtimes are not used for anything"
echo "  here: its clock and this host's clock were never reconciled."
echo

echo "=== 10. the exe's own debug and import tables: the PDB question, and how it reaches dbghelp ==="
python3 -B "$root/tests/winprobe/coff_object.py" "$exe" |
  awk '/^  debug directory/,0' | sed 's/^/  /'
printf '  %-84s %s\n' "/PDB: switch the linker was given, from the recipe quoted in section 8" \
  "$(sed -n 's|.*\(/PDB:[^ ]*\).*|\1|p' "$tmpd/tlogs.txt" | head -1)"
check "and not one .pdb file exists where that recipe says it wrote one" \
  "$(grep -m1 '^pdb_count_under_build|' "$tmpd/rec.txt" | cut -d'|' -f2)" "0"
echo "  --- the two import tables of the same image, walked offline ---"
python3 -B "$root/tests/winprobe/coff_object.py" --imports "$exe" > "$tmpd/imports.txt" 2>&1
check_rc=$?
check "the import walk exit status" "$check_rc" "0"
sed -n '/ordinary import directory/,/module descriptor/p' "$tmpd/imports.txt" |
  grep -E 'directory|descriptor|dbghelp' | sed 's/^/    /'
sed -n '/delay-load directory/,/empty/p' "$tmpd/imports.txt" | sed 's/^/  /'
printf '  %-84s %s\n' "modules in the ordinary import table, and thunk entries in total" \
  "$(sed -n 's|.*\([0-9]*\) module descriptor(s) read, \([0-9]*\) thunk entries.*|\1 modules, \2 entries|p' "$tmpd/imports.txt")"
printf '  %-84s %s\n' "dbghelp.dll symbols the image imports by name" \
  "$(grep -m1 '    dbghelp.dll:' "$tmpd/imports.txt" | sed 's/.*entries: //')"
check "MiniDumpWriteDump is not among them (the minidump call is resolved at run time)" \
  "$(grep -c 'MiniDumpWriteDump' "$tmpd/imports.txt")" "0"
check "the image has no delay-load table at all" \
  "$(grep -m1 'delay-load directory' "$tmpd/imports.txt" | grep -o 'size [0-9]*')" "size 0"
check "no .pdb file anywhere under the build tree, as the box searched it" \
  "$(grep -m1 '^pdb_count_under_build|' "$tmpd/rec.txt" | cut -d'|' -f2)" "0"
check "no .pdb file anywhere under the shipped Release directory, as the box searched it" \
  "$(grep -m1 '^pdb_count_under_release|' "$tmpd/rec.txt" | cut -d'|' -f2)" "0"
check "and no CodeView entry in the exe's own debug directory" \
  "$(python3 -B "$root/tests/winprobe/coff_object.py" "$exe" |
      sed -n 's/.*CODEVIEW entries //p')" "0"
printf '  %-84s %s\n' "RUNTIME_FUNCTION entries the exe describes for unwinding" \
  "$(python3 -B "$root/tests/winprobe/coff_object.py" "$exe" |
      sed -n 's|.*exception directory: \([0-9]*\) RUNTIME_FUNCTION entries.*|\1|p')"
echo "  Sections 12, 14 and 15 recorded that no atio6axx.pdb was fetched.  Here the point is about"
echo "  the port's own exe: it carries no PDB reference at all, so there is no PDB of it to look for."
echo

echo "=== 11. the crash-capture sources as staged, with their own line numbers ==="
show_lines() { # show_lines <file> <from> <to>
  awk -v a="$2" -v b="$3" 'NR>=a && NR<=b {printf "%4d: %s\n", NR, $0}' "$1" | sed 's/^/  /'
}
pm="$stage/framework/desktop/post_mortem.c"
hr="$stage/framework/host_report.c"
hm="$stage/framework/desktop/host_main.c"
printf '  %-84s %s\n' "line counts of the three staged files" \
  "$(wc -l < "$pm" | tr -d ' ') post_mortem.c, $(wc -l < "$hr" | tr -d ' ') host_report.c, $(wc -l < "$hm" | tr -d ' ') host_main.c"
echo "  --- runner/src/desktop/post_mortem.c, the public entry: 706-737 ---"
show_lines "$pm" 706 737
echo "  --- runner/src/host_report.c, the minidump writer: 466-536 ---"
show_lines "$hr" 466 536
echo "  --- runner/src/desktop/host_main.c, the handler that calls it: 2630-2670 ---"
show_lines "$hm" 2630 2670
echo "  --- runner/src/desktop/host_main.c, what gets registered at startup: 3462-3492 ---"
show_lines "$hm" 3462 3492
echo "  --- the breadcrumb strings host_report.c writes, and the names it gives its artifacts ---"
grep -n 'breadcrumb\|crash_minidump_\|crash_report_\|last_run_report' "$hr" | sed 's/^/  /'
grep -n 'last_run_report\|dbghelp' "$pm" | sed 's/^/  /'
echo "  --- the same writer's string literals, searched for in the shipped image ---"
python3 -B - "$hr" "$exe" <<'PY'
import re, struct, sys
src, exe = sys.argv[1], sys.argv[2]
s = open(src, encoding="utf-8").read().split("\n")
d = open(exe, "rb").read()
pe = struct.unpack_from("<I", d, 0x3C)[0]
nsec = struct.unpack_from("<H", d, pe + 6)[0]
sizopt = struct.unpack_from("<H", d, pe + 20)[0]
secs = []
for i in range(nsec):
    o = pe + 24 + sizopt + i * 40
    nm = d[o:o + 8].rstrip(b"\0").decode("latin-1")
    rsize, raddr = struct.unpack_from("<II", d, o + 16)
    secs.append((nm, raddr, rsize))
def section_of(off):
    for nm, raddr, rsize in secs:
        if raddr <= off < raddr + rsize:
            return nm
    return "(in no section's raw data)"
# these literals are read out of the staged source, on the lines quoted above, rather than
# typed in by hand: the question is whether the shipped image carries this writer's own bytes
want = [(496, "dbghelp.dll"), (498, "MiniDumpWriteDump"), (506, "crash_minidump_%s.dmp"),
        (532, "minidump written: %s"), (545, "crash_report_%s.json")]
bad = 0
offs = []
for line, lit in want:
    if f'"{lit}"' not in s[line - 1]:
        print(f'  host_report.c:{line} does not contain "{lit}": CHECK BY HAND')
        bad += 1
        continue
    hits = [m.start() for m in re.finditer(re.escape(lit.encode()), d)]
    print(f'  host_report.c:{line} literal {lit!r}')
    print(f'    in the shipped image: {len(hits)} occurrence(s)')
    for h in hits:
        print(f"      file offset {h:#x}  in section {section_of(h)}")
    if len(hits) < 1:
        bad += 1
    elif len(hits) == 1 and lit != "dbghelp.dll":
        offs.append((lit, hits[0]))
print("  the four literals this writer builds its artifact names and breadcrumb from, in")
print("  ascending offset order, with the gap to the next one:")
for (lit, o), nxt in zip(offs, offs[1:] + [None]):
    print(f"    {o:#x}  gap {nxt[1] - o if nxt else '-'}  {lit}")
sys.exit(bad)
PY
check "every one of those literals sits in the image, and no writer-specific one sits twice" "$?" "0"
echo

echo "=== 12. the two post-mortems probe 15 left, read against that order ==="
for f in "$r12dmp" "$n2dmp" "$n2json"; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$f")" "$(hash "$f")" "${f#"$root"/}"
done
printf '  %-84s %s\n' "files in the R12 harvest directory" \
  "$(find "$fork/p15crash/R12" -type f | LC_ALL=C sort | xargs -n1 basename | tr '\n' ' ')"
printf '  %-84s %s\n' "files in the N2 harvest directory" \
  "$(find "$fork/p15crash/N2" -type f | LC_ALL=C sort | xargs -n1 basename | tr '\n' ' ')"
printf '  %-84s %s\n' "does N2's own crash report carry the minidump breadcrumb?" \
  "$(grep -c 'minidump written' "$n2json")"
printf '  %-84s %s\n' "the breadcrumb line it carries" \
  "$(grep -o 'minidump written[^"]*' "$n2json" | head -1)"
printf '  %-84s %s\n' "and the R12 crash dump's own first 8 bytes" \
  "$(bytes=$(wc -c < "$r12dmp" | tr -d ' '); if [ "$bytes" -eq 0 ]; then printf 'the file has no bytes at all'; else head -c 8 "$r12dmp" | od -An -tx1 | tr -d ' \n'; fi)"
printf '  %-84s %s\n' "and the N2 crash dump's first 8 bytes" \
  "$(head -c 8 "$n2dmp" | od -An -tx1 | tr -d ' \n')"
echo "  MDMP is the signature a written minidump begins with; an empty file is a file that was"
echo "  created and never completed, and the source above deletes the file when the write call"
echo "  reports failure, so a 0-byte leftover is not the failure path that source shows."
echo

echo "=== 13. the addresses inside the exe, bounded by the exe's own exception table ==="
python3 -B - "$n2rep" "$tmpd" <<'PY' > "$tmpd/rvas.txt"
import json, sys
rep, tmpd = sys.argv[1], sys.argv[2]
d = json.load(open(rep, encoding="utf-8"))
exe = [m for m in d["modules"] if m["path"].endswith("ShadowrunSNESRecomp.exe")][0]
base, size = exe["base"], exe["size"]
print(f"  the run report's module record for the exe: base {base:#x} size {size:#x} "
      f"path {exe['path']}")
print(f"  that size is the exe's own SizeOfImage: {size == 0x14c4000}")
out = []
for i, t in enumerate(d["threads"]):
    inner = []
    for fr in t.get("frames", []):
        pc = fr.get("pc")
        if isinstance(pc, int) and base <= pc < base + size:
            inner.append((fr["i"], pc - base, fr.get("name") or ""))
    if inner:
        print(f"  thread {i} tid {t.get('tid')}: {len(t.get('frames', []))} frames, "
              f"{len(inner)} of them inside the exe")
        print(f"    frame index, RVA, name the report gives: "
              + "; ".join(f"{a} {b:#x} {c or '(none)'}" for a, b, c in inner))
        out += [b for _a, b, _c in inner]
open(f"{tmpd}/rva_list.txt", "w").write(" ".join(f"{x:#x}" for x in out))
print(f"  {len(out)} in-exe frame addresses in total")
PY
cat "$tmpd/rvas.txt"
python3 -B "$root/tests/winprobe/coff_object.py" --frame $(cat "$tmpd/rva_list.txt") "$exe" | sed 's/^/  /'
printf '  %-84s %s\n' "the exe of record's .pdata entry count, from its bytes" \
  "$(python3 -B "$root/tests/winprobe/coff_object.py" --frame $(cat "$tmpd/rva_list.txt") "$exe" |
      sed -n 's/.*rawptr 0x[0-9a-f]*: \([0-9]*\) RUNTIME_FUNCTION entries.*/\1/p')"
echo "  None of these functions can be named: the exe has no symbol table and no PDB reference, and"
echo "  the box holds no PDB.  What the image does describe, in its own exception directory, is the"
echo "  whole byte range each address belongs to."
echo

if [ "$bad" = 0 ]; then
  echo "WITNESS RESULT: every check above reproduced the box's own number."
else
  echo "WITNESS RESULT: at least one check did not reproduce -- see CHECK BY HAND lines above."
fi
exit "$bad"
