#!/usr/bin/env bash
# Re-derive section 18: how often each of three configurations leaves which shape of crash capture,
# measured as rates over sixty-five repeats inside one pass of one probe revision -- and, offline,
# what the six captures that pass left say when their three records are read against each other and
# against the display driver's own tables.
#
#   tests/winprobe/witness_dump_shape.sh > tests/out/winprobe/dump_shape_20261125.log
#
# It reads only what probe 17 fetched read-only from the box (tests/out/winprobe/raw/shape/**), the
# driver file earlier sections already fetched and pinned (raw/pe/atio6axx.dll), and files this
# repository itself holds.  It needs no box, no network, and no debugger; every read is a digest, a
# byte compare, a stdlib Python parse, or the host's own objdump.
#
#   raw/shape/p17_session.log                    the probe's own log of its one pass (UTF-16LE)
#   raw/shape/{R1..R40,N1..N20,S1..S5}.log       one tee log per run: that run's own native stderr
#   raw/shape/<tag>.report.json                  the run reports of the 13 runs that reached their
#                                                exit reporter (last_run_report.json in the copy)
#   raw/shape/p17crash/<tag>/crash_*.{dmp,json}  the post-mortem each run's own block harvested
#   raw/shape/17_dump_shape_repeats.ps1          the copy of the probe that ran
#   raw/pe/atio6axx.dll                          the driver file those runs loaded (sections 12/14/15)
#
# Exit 0 means every check below reproduced the box's own number.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
rb="$root/tests/out/winprobe/raw/shape"
tools="$root/tests/winprobe"
ati="$root/tests/out/winprobe/raw/pe/atio6axx.dll"
plog="$rb/p17_session.log"
p17="$rb/17_dump_shape_repeats.ps1"

R="R1 R2 R3 R4 R5 R6 R7 R8 R9 R10 R11 R12 R13 R14 R15 R16 R17 R18 R19 R20 \
R21 R22 R23 R24 R25 R26 R27 R28 R29 R30 R31 R32 R33 R34 R35 R36 R37 R38 R39 R40"
N="N1 N2 N3 N4 N5 N6 N7 N8 N9 N10 N11 N12 N13 N14 N15 N16 N17 N18 N19 N20"
S="S1 S2 S3 S4 S5"
cells="$R $N $S"
runs="$cells"
caught="R5 R12 R21 R25 N4 N16"
rep13="R5 R12 R21 R25 N1 N4 N14 N16 S1 S2 S3 S4 S5"

for f in "$plog" "$p17" "$ati"; do
  [ -f "$f" ] || { echo "MISSING RAW: $f" >&2; exit 2; }
done
for t in $cells; do
  [ -f "$rb/$t.log" ] || { echo "MISSING RAW: raw/shape/$t.log" >&2; exit 2; }
  [ -d "$rb/p17crash/$t" ] || { echo "MISSING RAW: raw/shape/p17crash/$t" >&2; exit 2; }
done
for t in $rep13; do
  [ -f "$rb/$t.report.json" ] || { echo "MISSING RAW: raw/shape/$t.report.json" >&2; exit 2; }
done
for f in tests/winprobe/17_dump_shape_repeats.ps1 \
         tests/winprobe/run_dump_shape_on_windows_host.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py tests/winprobe/pe_function.py \
         tests/scripts/selfcheck.txt rom_identity.txt; do
  [ -f "$root/$f" ] || { echo "MISSING COMMITTED: $root/$f" >&2; exit 2; }
done
command -v objdump >/dev/null || { echo "MISSING TOOL: objdump (section 9)" >&2; exit 2; }

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# PowerShell's redirect and Tee-Object both write UTF-16LE with a BOM, so a grep over the raw bytes
# finds nothing.  -c drops the odd byte that PowerShell's stderr re-wrapping leaves behind, and the
# first line loses its BOM the same way sections 15 to 17's witnesses did.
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

tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
u16 "$plog" > "$tmpd/rec.txt"
for t in $cells; do u16 "$rb/$t.log" > "$tmpd/$t.txt"; done

# One file per run block of the pass, from its "=== run <tag>" heading to the blank line before the
# next heading, so every later section can read one run without crossing into the next one.
for t in $cells; do
  awk -v tag="$t" '$0 ~ "^=== run " tag ":" {n=1} n {print > ("'"$tmpd"'/blk_" tag ".txt")} /^$/ {if (n) n=""}' \
    "$tmpd/rec.txt"
done

# The port's own lines out of a tee log: the same filter and the same trailing-blank strip the probe
# applied inside the run block, re-applied here to the fetched file.
ownlines() {
  grep -E '^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)' \
    "$1" | sed -e 's/[ \t]*$//'
}
# Helpers rather than inline loops, because a case statement or a nested for inside a command
# substitution is a parse error in the bash this host ships.
banner_n() { grep -c 'SEH CRASH' "$tmpd/$1.txt"; }
winflag() { grep -m1 -o 'window created: [0-9x]* flags=0x[0-9a-f]*' "$tmpd/$1.txt" | sed 's/.*flags=//'; }
exitof() { sed -n "s/^=== the sixty-five runs in one table ===//p; s/^  $1  .*exit \(0x[0-9A-F]*\).*/\1/p" \
           "$tmpd/rec.txt" | tail -1; }
cell_of() {
  local t c
  for c in $R; do [ "$c" = "$1" ] && { echo opengl; return; }; done
  for c in $N; do [ "$c" = "$1" ] && { echo absent; return; }; done
  echo software
}

echo "Probe 17, 2026-11-25: three cells repeated sixty-five times in one pass of one probe revision,"
echo "so the questions about forks and about the shape of a crash capture are answered as rates rather"
echo "than as single samples, with every run's own post-mortem harvested inside its own block.  Remote"
echo "box: DESKTOP-8LGPMEB, Windows 10 Pro 22H2 build 19045.6466, AMD64, Ryzen 5 3400G (AMD display"
echo "driver).  The shipped tree, the exe of record, the ROM copies in C:\\SR\\dumps, the WER report"
echo "directories and the registry were read only; this round wrote no registry key and changed no WER"
echo "or page-heap setting, and everything it did write went under C:\\SR\\probe."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$plog")" "$(hash "$plog")" \
  "p17_session.log (the box's own probe log, the one pass this round has)"
for t in $cells; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/$t.log")" "$(hash "$rb/$t.log")" "$t.log (run $t tee log)"
done
for t in $rep13; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/$t.report.json")" "$(hash "$rb/$t.report.json")" \
    "$t.report.json (the run report $t copied out of the copy)"
done
for t in $caught; do
  for g in "$rb"/p17crash/$t/*; do
    printf '  %10d B  sha256 %s  %s\n' "$(size "$g")" "$(hash "$g")" "p17crash/$t/$(basename "$g")"
  done
done
printf '  %10d B  sha256 %s  %s\n' "$(size "$ati")" "$(hash "$ati")" \
  "tests/out/winprobe/raw/pe/atio6axx.dll (the driver file, read offline, as sections 12/14/15 pinned it)"
echo "  digests of the procedures this round ran, from the committed files:"
for f in tests/winprobe/17_dump_shape_repeats.ps1 tests/winprobe/run_dump_shape_on_windows_host.sh \
         tests/winprobe/witness_dump_shape.sh tests/winprobe/minidump_report.py \
         tests/winprobe/pe_export.py tests/winprobe/pe_function.py; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$root/$f")" "$(hash "$root/$f")" "$f"
done
echo

echo "=== 1. the copy of the probe that ran, against the probe this repository commits ==="
printf '  fetched copy  %10d B  sha256 %s\n' "$(size "$p17")" "$(hash "$p17")"
printf '  committed     %10d B  sha256 %s\n' "$(size "$root/tests/winprobe/17_dump_shape_repeats.ps1")" \
  "$(hash "$root/tests/winprobe/17_dump_shape_repeats.ps1")"
check "the probe that ran is byte-identical to the committed probe" \
  "$(cmp -s "$p17" "$root/tests/winprobe/17_dump_shape_repeats.ps1" && echo identical)" "identical"
check "and so is its digest" "$(hash "$p17")" "$(hash "$root/tests/winprobe/17_dump_shape_repeats.ps1")"
printf '  %-84s %s\n' "lines in that one probe file" \
  "$(wc -l < "$root/tests/winprobe/17_dump_shape_repeats.ps1" | tr -d ' ')"
echo "  One revision, one pass: the rates below are all counts out of one pass, so no rate here is a"
echo "  comparison across probe revisions, and no run's numbers depend on a pass that came earlier."
echo

echo "=== 2. the pass is one pass, and the read-only half of it ==="
printf '  %-84s %s\n' "run blocks in the box's own log" "$(grep -c '^=== run ' "$tmpd/rec.txt")"
printf '  %-84s %s\n' "blocks, in the order the pass ran them" \
  "$(sed -n 's/^=== run \([A-Z0-9]*\):.*/\1/p' "$tmpd/rec.txt" | tr '\n' ' ')"
printf '  %-84s %s\n' "tee logs fetched from C:\\SR\\probe\\p17logs" "$(ls "$rb"/*.log | grep -vc 'p17_session')"
sed -n '/=== the ROM copies this round uses/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
check "the ROM digest the box logged == the digest rom_identity.txt this repository commits" \
  "$(sed -n '/=== the ROM copies this round uses/,/^$/p' "$tmpd/rec.txt" |
     grep -o 'sha256 [0-9a-f]*' | sed 's/sha256 //')" \
  "$(grep '^expected_sha256 = ' "$root/rom_identity.txt" | awk '{print $3}')"
check "and the box's own MATCHES line for that copy is the only such line in the log" \
  "$(grep -c ': MATCHES' "$tmpd/rec.txt")" "1"
sed -n '/=== the instruments staged read-only/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
check "the selfcheck.txt the box ran is the one this repository commits" \
  "$(sed -n '/=== the instruments staged read-only/,/^$/p' "$tmpd/rec.txt" |
     grep -o 'sha256 [0-9a-f]*' | sed 's/sha256 //')" "$(hash "$root/tests/scripts/selfcheck.txt")"
sed -n "/=== the probe-local copy of the Release directory ===/,/^$/p" "$tmpd/rec.txt" | sed 's/^/  /'
check "the copied exe equals the exe of record" \
  "$(sed -n "/=== the probe-local copy of the Release directory ===/,/^$/p" "$tmpd/rec.txt" |
     grep -o 'copied exe equals exe of record: .*' | sed 's/.*: //')" "True"
printf '  %-84s %s\n' "shipped config.ini, hashed at the start and again at the end" \
  "$(grep 'shipped config.ini' "$tmpd/rec.txt" | grep -o 'sha256 [0-9a-f]*' | sed 's/sha256 //' |
     sort -u | tr '\n' ' ')"
printf '  %-84s %s\n' "shipped rom.cfg, hashed at the start and again at the end" \
  "$(grep 'shipped rom.cfg' "$tmpd/rec.txt" | grep -o 'sha256 [0-9a-f]*' | sed 's/sha256 //' |
     sort -u | tr '\n' ' ')"
printf '  %-84s %s\n' "exe of record, hashed at the start and again at the end" \
  "$(grep 'exe of record' "$tmpd/rec.txt" | grep -o 'sha256 [0-9a-f]*' | sed 's/sha256 //' |
     sort -u | tr '\n' ' ')"
check "shipped config.ini digest, both readings, == sections 8 to 17" \
  "$(grep -E 'config\.ini( \(read-only\)|, after)' "$tmpd/rec.txt" | grep -o 'sha256 [0-9a-f]*' | \
     sed 's/sha256 //' | sort -u | paste -sd, -)" \
  "c3a51b1e7049b39a463e0b128136b0ec2161faedbbe16cfef96aca7d74e870a1"
check "shipped rom.cfg digest, both readings, == sections 8 to 17" \
  "$(grep -E 'rom\.cfg( \(read-only\)|, after)' "$tmpd/rec.txt" | grep -o 'sha256 [0-9a-f]*' | \
     sed 's/sha256 //' | sort -u | paste -sd, -)" \
  "a02b7bf3fd577d0e7ff5539c265449797df4fa34fdc0edf589378a9d5124111f"
check "exe of record digest, both readings, == the exe of record" \
  "$(grep -E 'exe of record, (before|after)' "$tmpd/rec.txt" | grep -o 'sha256 [0-9a-f]*' | \
     sed 's/sha256 //' | sort -u | paste -sd, -)" \
  "35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9"
printf '  %-84s %s\n' "files in the shipped Release dir, counted at the end of the round" \
  "$(grep -o 'files in the shipped Release dir after the round: [0-9]*' "$tmpd/rec.txt" | sed 's/.*: //')"
check "the shipped Release dir still holds the eleven files section 17.3 counted in it" \
  "$(grep -o 'files in the shipped Release dir after the round: [0-9]*' "$tmpd/rec.txt" | sed 's/.*: //')" "11"
printf '  %-84s %s\n' "the two leftovers the box removed from its copy of the tree" \
  "$(sed -n 's/^    removing \(.*\)$/\1/p' "$tmpd/rec.txt" | tr '\n' '|')"
check "and the shipped originals of those two were left where they were" \
  "$(sed -n '/=== the probe-local copy of the Release directory ===/,/^$/p' "$tmpd/rec.txt" |
     grep -c 'the shipped originals are not touched')" "1"
check "and the probe removed its own copy at the end" \
  "$(grep -m1 'rel-repeat removed' "$tmpd/rec.txt" | sed 's/^ *//')" "rel-repeat removed"
printf '  %-84s %s\n' "WER ReportArchive dirs, at probe start / after the runs" \
  "$(sed -n 's/^    C:\\ProgramData\\Microsoft\\Windows\\WER\\ReportArchive : \([0-9]*\) report dir.*/\1/p' \
      "$tmpd/rec.txt" | tr '\n' ' ')"
printf '  %-84s %s\n' "WER names containing shadowrun, both roots, both readings" \
  "$(sed -n 's/^      names containing .shadowrun.: \([0-9]*\).*/\1/p' "$tmpd/rec.txt" | tr '\n' ' ')"
printf '  %-84s %s\n' "LocalDumps key, at both readings" \
  "$(sed -n 's/^    HKLM:.*LocalDumps : \(.*\)/\1/p' "$tmpd/rec.txt" | tr '\n' '|')"
echo "  Nothing was written to WER by these crashes, and the key section 10.2 armed was still empty"
echo "  and value-free at the end of the pass, exactly as section 10.2 left it."
echo

echo "=== 3. the box's own per-run table, and the same facts recomputed from the fetched files ==="
# The box printed one row per run in one table.  Parse it into one tab-separated row per run, then
# recompute the same facts from the fetched files (the run's own tee log and its own harvest
# directory) and compare, field by field.  The exit status and the saves-tree sizes are the two facts
# in the row that only the box could measure, so they are kept as the box logged them.
awk '
/^=== the sixty-five runs in one table ===$/ { f = 1; next }
f && !/^  [A-Z][0-9]+  / { f = 0 }
f {
  line = $0; sub(/^ +/, "", line)
  tag = line; sub(/ .*/, "", tag)
  cell = "opengl"; if (line ~ /\(absent\)/) cell = "absent"; else if (line ~ / software /) cell = "software"
  v[3] = line;  sub(/^.*exit /, "", v[3]);                   sub(/ .*/, "", v[3])
  v[4] = line;  sub(/^.*SHAPE /, "", v[4]);                  sub(/  minidumps.*/, "", v[4])
  v[5] = line;  sub(/^.*minidumps \[/, "", v[5]);            sub(/\] B heads.*/, "", v[5]); if (v[5] == "") v[5] = "-"
  v[6] = line;  sub(/^.*heads \[/, "", v[6]);                sub(/\]  crash json.*/, "", v[6]); if (v[6] == "") v[6] = "-"
  v[7] = line;  sub(/^.*crash json \[/, "", v[7]);           sub(/\] B  run report.*/, "", v[7]); if (v[7] == "") v[7] = "-"
  v[8] = line;  sub(/^.*run report /, "", v[8]);             sub(/ .*/, "", v[8])
  v[9] = line;  sub(/^.*breadcrumbs /, "", v[9]);            sub(/ minidump-written .*/, "", v[9])
  v[10] = line; sub(/^.*minidump-written /, "", v[10]);      sub(/  banner .*/, "", v[10])
  v[11] = line; sub(/^.* banner /, "", v[11]);               sub(/ seh .*/, "", v[11])
  v[12] = line; sub(/^.* seh /, "", v[12]);                  sub(/ fault .*/, "", v[12])
  v[13] = line; sub(/^.* fault /, "", v[13]);                sub(/  writer.*/, "", v[13])
  v[14] = line; sub(/^.*writer breadcrumb in output /, "", v[14]); sub(/  trail .*/, "", v[14])
  v[15] = line; sub(/^.*crash files before\/after /, "", v[15]);   sub(/  saves .*/, "", v[15])
  v[16] = line; sub(/^.* saves /, "", v[16])
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", \
    tag, cell, v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11], v[12], v[13], v[14], v[15], v[16]
}' "$tmpd/rec.txt" > "$tmpd/box.tsv"
printf '  %-84s %s\n' "rows in the box's own table of all the runs" "$(wc -l < "$tmpd/box.tsv" | tr -d ' ')"

# The four patterns the probe counts as crash-banner lines in a tee log, read the same way here.
BPAT='SEH CRASH code=0x[0-9A-Fa-f]+ at [0-9A-Fa-f]+.*last recomp func: |access violation: [A-Za-z]+ at |minidump written: |\[post_mortem\]'

# Breadcrumb ring counts out of each run report copy, with the standard library json module.
python3 - "$rb" "$tmpd/bc.tsv" <<'PY'
import json, os, sys
rb, out_path = sys.argv[1], sys.argv[2]
out = open(out_path, 'w')
for name in sorted(os.listdir(rb)):
    if not name.endswith('.report.json'):
        continue
    tag = name[:-len('.report.json')]
    j = json.load(open(os.path.join(rb, name)))
    ev = (j.get('breadcrumbs') or {}).get('events')
    if ev is None:
        out.write('%s\t-1\t-1\t%s\n' % (tag, j.get('reason') or ''))
        continue
    md = [e for e in ev if 'minidump written' in (e.get('msg') or '')]
    out.write('%s\t%d\t%d\t%s\n' % (tag, len(ev), len(md), j.get('reason') or ''))
out.close()
PY

# The shapes of the files a run left, listed the way the probe lists them: sorted by name, sizes
# joined with a comma and a space, leading four bytes of each minidump joined with a space.
dmp_sizes()   { r=""; for g in $(ls -1 "$1" 2>/dev/null | grep '^crash_minidump_' | sort); do s=$(size "$1/$g"); if [ -z "$r" ]; then r="$s"; else r="$r, $s"; fi; done; printf '%s' "$r"; }
dmp_heads()   { r=""; for g in $(ls -1 "$1" 2>/dev/null | grep '^crash_minidump_' | sort); do h=$(od -An -tx1 -N4 "$1/$g" | tr -d ' \n'); if [ -z "$r" ]; then r="$h"; else r="$r $h"; fi; done; printf '%s' "$r"; }
json_sizes()  { r=""; for g in $(ls -1 "$1" 2>/dev/null | grep '^crash_report_' | sort); do s=$(size "$1/$g"); if [ -z "$r" ]; then r="$s"; else r="$r, $s"; fi; done; printf '%s' "$r"; }
zero_dumps()  { r=0; for g in "$1"/crash_minidump_*; do [ -f "$g" ] || continue; [ "$(size "$g")" = "0" ] && r=$((r + 1)); done; printf '%s' "$r"; }
nzm_dumps()   { r=0; for g in "$1"/crash_minidump_*; do [ -f "$g" ] || continue; [ "$(size "$g")" != "0" ] && r=$((r + 1)); done; printf '%s' "$r"; }

: > "$tmpd/derived.tsv"
for t in $cells; do
  hdir="$rb/p17crash/$t"
  bn=$(grep -cE "$BPAT" "$tmpd/$t.txt")
  se=$(grep -o 'SEH CRASH code=0x[0-9A-Fa-f]* at [0-9A-Fa-f]*' "$tmpd/$t.txt" | tail -1 | sed 's/.* at //')
  fa=$(grep -o 'access violation: [A-Za-z]* at 0x[0-9A-Fa-f]*' "$tmpd/$t.txt" | tail -1 | sed 's/.* at //')
  bp=$(grep -o 'minidump written: [^ ]*' "$tmpd/$t.txt" | tail -1 | sed 's/.*: //')
  ml=$(dmp_sizes "$hdir"); hd=$(dmp_heads "$hdir"); jl=$(json_sizes "$hdir")
  nd=$(ls -1 "$hdir" 2>/dev/null | grep -c '^crash_minidump_')
  nj=$(ls -1 "$hdir" 2>/dev/null | grep -c '^crash_report_')
  ncrash=$(ls -1 "$hdir" 2>/dev/null | wc -l | tr -d ' ')
  zd=$(zero_dumps "$hdir")
  nzm=$(nzm_dumps "$hdir")
  wl=$(grep -o '\[host +[0-9.]*s\] window created: [0-9x]* flags=0x[0-9A-Fa-f]*' "$tmpd/$t.txt" | tail -1)
  win=0; flg=-; wt=-
  if [ -n "$wl" ]; then
    win=1
    flg=$(printf '%s' "$wl" | sed 's/.*flags=//')
    wt=$(printf '%s' "$wl" | sed 's/\[host  *\([0-9.]*\)s\].*/+\1s/')
  fi
  rp=no; bc=-1; bm=-1
  if [ -f "$rb/$t.report.json" ]; then
    rp=yes
    bc=$(awk -F'\t' -v t="$t" '$1==t{print $2}' "$tmpd/bc.tsv")
    bm=$(awk -F'\t' -v t="$t" '$1==t{print $3}' "$tmpd/bc.tsv")
  fi
  sh=nothing
  if [ "$nd" -gt 0 ] && [ "$nj" -gt 0 ]; then sh='dump + report'
  elif [ "$nd" -gt 0 ]; then sh='dump only'
  elif [ "$nj" -gt 0 ]; then sh='report only'; fi
  [ -z "$se" ] && se=-; [ -z "$fa" ] && fa=-; [ -z "$bp" ] && bp=-
  [ -z "$ml" ] && ml=-; [ -z "$hd" ] && hd=-; [ -z "$jl" ] && jl=-
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$t" "$(cell_of "$t")" "$bn" "$se" "$fa" "$bp" "$ml" "$hd" "$jl" "$rp" "$bc" "$bm" "$sh" "$ncrash" "$zd" \
    "$nzm" "$win" "$flg" "$wt" >> "$tmpd/derived.tsv"
done
printf '  %-84s %s\n' "rows recomputed from the fetched files" "$(wc -l < "$tmpd/derived.tsv" | tr -d ' ')"

# Compare, field by field: box column -> recomputed column.
awk -F'\t' '
NR == FNR { d[$1] = $0; next }
{
  t = $1; rows++
  if (!(t in d)) { print "!! no recomputed row for " t; bad++; next }
  split(d[t], v, "\t")
  n = split("11 3, 12 4, 13 5, 14 6, 5 7, 6 8, 7 9, 8 10, 9 11, 10 12, 4 13", p, ", ")
  rowbad = 0
  for (i = 1; i <= n; i++) {
    split(p[i], q, " ")
    if ($(q[1]) != v[q[2]]) { print "!! " t ": box=" $(q[1]) "  recomputed=" v[q[2]]; bad++; rowbad++ }
  }
  if ($2 != v[2]) { print "!! " t ": cell box=" $2 " recomputed=" v[2]; bad++; rowbad++ }
  split($15, c, "/")
  if (c[1] != "0") { print "!! " t ": post-mortem files already in the copy before the run: " c[1]; bad++; rowbad++ }
  if (c[2] != v[14]) { print "!! " t ": files harvested " v[14] " but the row logged after=" c[2]; bad++; rowbad++ }
  if (rowbad) badrows++
}
END { printf "compared=%d badfields=%d badrows=%d\n", rows, bad, badrows + 0 }
' "$tmpd/derived.tsv" "$tmpd/box.tsv" > "$tmpd/cmp.txt"
grep '^!!' "$tmpd/cmp.txt" | sed 's/^!! /  <-- /'
printf '  %-84s %s\n' "the box's own fields vs the recomputed ones, in one line" "$(tail -1 "$tmpd/cmp.txt")"
check "rows the comparison covered" "$(tail -1 "$tmpd/cmp.txt" | sed 's/.*compared=\([0-9]*\).*/\1/')" "$(echo $cells | wc -w | tr -d ' ')"
check "fields that disagree between the box row and the recomputed facts" \
  "$(tail -1 "$tmpd/cmp.txt" | sed 's/.*badfields=\([0-9]*\).*/\1/')" "0"
check "runs whose logged row disagrees with the fetched files anywhere" \
  "$(tail -1 "$tmpd/cmp.txt" | sed 's/.*badrows=\([0-9]*\)/\1/')" "0"
echo "  The eleven facts compared for every run: the crash-banner line count, the faulting instruction"
echo "  address, the fault address, the writer's own success print, the minidump sizes, their leading"
echo "  four bytes, the JSON post-mortem sizes, whether a run report reached the disk, the breadcrumb"
echo "  ring count, how often that ring names a written minidump, and the SHAPE the probe derived from"
echo "  those.  Two more: the row says the copy held no post-mortem file before each run, and the count"
echo "  after each run equals the files in that run's own harvest directory.  Only the exit status and"
echo "  the saves-tree sizes stay as the box measured them: nothing fetched here records those."
echo "  The rows the box logged for the six runs that left a post-mortem, verbatim:"
sed -n '/^=== the sixty-five runs in one table ===$/,/^$/p' "$tmpd/rec.txt" |
  grep -E '^  (R5|R12|R21|R25|N4|N16)  ' | sed 's/^ */    /'
echo

echo "=== 4. the configuration each run actually ran under ==="
printf '  %-84s %s\n' "lines stating the Renderer key in force at run time" \
  "$(grep -c 'config Renderer key in force at run time:' "$tmpd/rec.txt")"
printf '  %-84s %s\n' "of those, lines the probe marked as a mismatch" \
  "$(grep -c 'in force at run time: .*<-- MISMATCH' "$tmpd/rec.txt")"
check "every run block states the key in force once" \
  "$(grep -c 'config Renderer key in force at run time:' "$tmpd/rec.txt")" "$(echo $cells | wc -w | tr -d ' ')"
printf '  %-84s %s\n' "runs whose stated key was opengl / absent / software" \
  "$(printf '%s ' "$(grep -c 'in force at run time: opengl' "$tmpd/rec.txt")" \
      "$(grep -c 'in force at run time: absent' "$tmpd/rec.txt")" \
      "$(grep -c 'in force at run time: software' "$tmpd/rec.txt")")"
printf '  %-84s %s\n' "the state the probe states for the key-absent cell, verbatim" \
  "$(grep -m1 'config Renderer key in force at run time: absent' "$tmpd/rec.txt" | sed 's/^ *//')"
cfgcount() { for t in $cells; do grep -c 'cfg line [0-9]* : Renderer = ' "$tmpd/blk_$t.txt"; done | grep -c "^$1\$"; }
printf '  %-84s %s\n' "runs whose copy listing showed exactly one Renderer line" "$(cfgcount 1)"
printf '  %-84s %s\n' "runs whose copy listing showed no Renderer line" "$(cfgcount 0)"
onecell() { for t in $1; do grep -c "$2" "$tmpd/blk_$t.txt"; done | tr -d '\n'; }
check "every opengl run's copy showed Renderer = opengl" \
  "$(onecell "$R" 'cfg line [0-9]* : Renderer = opengl')" "$(printf '1%.0s' $R)"
check "every software run's copy showed Renderer = software" \
  "$(onecell "$S" 'cfg line [0-9]* : Renderer = software')" "$(printf '1%.0s' $S)"
check "no key-absent run's copy showed a Renderer line" \
  "$(onecell "$N" 'cfg line [0-9]* : Renderer = ')" "$(printf '0%.0s' $N)"
printf '  %-84s %s\n' "the shipped tree's own [Graphics] Renderer line, before any copy was made" \
  "$(sed -n "/=== the shipped config.ini.s \[Graphics\] section/,/^$/p" "$tmpd/rec.txt" |
     grep 'cfg line [0-9]* : Renderer = ' | sed 's/^ *//')"
printf '  %-84s %s\n' "the line the box printed counting Renderer lines in that section" \
  "$(sed -n "/=== the shipped config.ini.s \[Graphics\] section/,/^$/p" "$tmpd/rec.txt" |
     grep 'Renderer lines in that section' | sed 's/^ *//')"
echo "  The three cells are not a claim about what the probe meant to write: each of the sixty-five"
echo "  blocks records the configuration file that run actually read, and the box compared its own"
echo "  setting against what that file said and logged no mismatch."
echo

echo "=== 5. what the pass wrote, against what the fetch brought back ==="
inv() { # inv <block-start regex> -> name, size and sha256 of every file an inventory block lists
  sed -n "/$1/,/^$/p" "$tmpd/rec.txt" | grep -o '^  [^ ]* \+[0-9]* B  sha256 [0-9a-f]*' |
    sed 's/^  //; s/   *\([0-9][0-9]*\) B  sha256 /\t\1\t/'
}
inv '=== what this pass wrote into C:.SR.probe.p17logs' > "$tmpd/log_inv.tsv"
inv '=== the report copies this pass made' > "$tmpd/rep_inv.tsv"
printf '  %-84s %s\n' "files in the pass's own log-dir inventory" "$(wc -l < "$tmpd/log_inv.tsv" | tr -d ' ')"
match_inv() { # match_inv <tsv> <dir> <suffix> <tags> -> "k of n" fetched files equal to the inventory
  c=0; n=0; sfx="$3"
  for t in $4; do
    n=$((n + 1))
    got=$(awk -F'	' -v k="$t$sfx" '$1==k{print $2 "	" $3}' "$1")
    want=$(printf '%s\t%s' "$(size "$2/$t$sfx")" "$(hash "$2/$t$sfx")")
    [ "$got" = "$want" ] && c=$((c + 1))
  done
  printf '%s of %s' "$c" "$n"
}
printf '  %-84s %s\n' "fetched tee logs whose size and digest match the pass's inventory" \
  "$(match_inv "$tmpd/log_inv.tsv" "$rb" '.log' "$cells")"
printf '  %-84s %s\n' "fetched run reports whose size and digest match the pass's inventory" \
  "$(match_inv "$tmpd/rep_inv.tsv" "$rb" '.report.json' "$rep13")"
check "the pass inventoried exactly the report copies the fetch holds" \
  "$(wc -l < "$tmpd/rep_inv.tsv" | tr -d ' ')" "$(echo $rep13 | wc -w | tr -d ' ')"
match_harvest() { # each harvested file pinned inside the block of the run that produced it
  c=0
  for t in $caught; do
    for g in $(ls -1 "$rb/p17crash/$t" | sort); do
      got=$(grep -m1 "harvested for $t : $g" "$tmpd/blk_$t.txt" |
            sed 's/^ *harvested for [^ ]* : //; s/  leading bytes.*//' | tr -s ' ')
      want=$(printf '%s %s %s %s' "$g" "$(size "$rb/p17crash/$t/$g")" "B sha256" "$(hash "$rb/p17crash/$t/$g")" | tr -s ' ')
      [ "$got" = "$want" ] && c=$((c + 1))
    done
  done
  printf '%s of 12' "$c"
}
printf '  %-84s %s\n' "post-mortems here whose size and digest match the line that moved them" \
  "$(match_harvest)"
printf '  %-84s %s\n' "files in the whole fetch of this round" \
  "$(find "$rb" -type f | wc -l | tr -d ' ') files, $(find "$rb" -type f -exec cat {} + | wc -c | tr -d ' ') B"
echo "  Each post-mortem is pinned by name, size and digest inside the block of the run that produced"
echo "  it, and the copy that reached this host has the same bytes, so none of the six captures quoted"
echo "  below can be read as some other run's."
echo

echo "=== 6. the three cells counted again from the fetched files ==="
# Join the exit code the box measured onto each recomputed row.  The exit status is the one fact in a
# box row that no fetched file records, so it travels with the row instead of being recomputed.
awk -F'\t' -v OFS='\t' 'NR == FNR { e[$1] = $3; next } { print $0, e[$1] }' \
  "$tmpd/box.tsv" "$tmpd/derived.tsv" > "$tmpd/all.tsv"
printf '  %-84s %s\n' "rows carrying both the recomputed fields and the box exit status" \
  "$(wc -l < "$tmpd/all.tsv" | tr -d ' ')"

# The counts for one cell, worded the way the box words them, so the two texts can be compared
# line for line.  Column numbers refer to all.tsv: 3 banner lines, 10 report on disk,
# 12 ring entries naming a written minidump, 13 shape, 14 post-mortem files, 15 zero-byte dumps,
# 16 dumps with bytes, 17 tee log holds a window created line, 18 its flags value.
cell_metrics() { # cell_metrics <cell name in the recomputed rows>
  awk -F'\t' -v c="$1" '
    $2 != c { next }
    {
      n++
      if ($3 + 0 > 0)                  { bn++;  bt = bt " " $1 }
      if ($12 + 0 > 0)                 { bm++;  mt = mt " " $1 }
      if ($3 + 0 > 0 && $12 + 0 == 0)  { nb++;  nt = nt " " $1 }
      if ($15 + 0 > 0)                 { zd++;  zt = zt " " $1 }
      if ($15 + 0 > 0 && $12 + 0 == 0) { znb++; znt = znt " " $1 }
      if ($15 + 0 > 0 && $12 + 0 > 0)  { zb++;  zbt = zbt " " $1 }
      if ($16 + 0 > 0)                 { nz++;  st = st " " $1 }
      if ($14 + 0 > 0)                 { pm++;  pt = pt " " $1 }
      if ($10 == "yes")                { rp++ }
      if ($17 + 0 > 0)                 { wn++;  fl[$18] = 1; wt = wt " " $1 }
      sh[$13]++
    }
    END {
      for (k in sh) printf "shape %s: %d of %d\n", k, sh[k], n
      printf "runs whose tee log carries a crash banner: %d of %d (%s)\n",   bn + 0, n, cl(bt)
      printf "runs whose tee log carries the writer'\''s own breadcrumb: %d of %d (%s)\n", bm + 0, n, cl(mt)
      printf "runs with a banner and no writer breadcrumb: %d of %d (%s)\n",  nb + 0, n, cl(nt)
      printf "runs that left a 0 B minidump: %d of %d (%s)\n",                zd + 0, n, cl(zt)
      printf "runs that left a minidump with bytes in it: %d of %d (%s)\n",   nz + 0, n, cl(st)
      printf "a 0 B minidump and no writer breadcrumb: %d of %d (%s)\n",      znb + 0, n, cl(znt)
      printf "a 0 B minidump and a writer breadcrumb: %d of %d (%s)\n",       zb + 0, n, cl(zbt)
      printf "runs that left any post-mortem file: %d of %d (%s)\n",          pm + 0, n, cl(pt)
      printf "runs that reached their exit reporter (last_run_report.json present in the copy): %d of %d\n", rp + 0, n
      printf "runs whose tee log has a window created line: %d of %d;", wn + 0, n
      nf = 0; for (k in fl) { fs[nf++] = k }
      for (i = 0; i < nf; i++) for (j = i + 1; j < nf; j++) if (fs[j] < fs[i]) { t = fs[i]; fs[i] = fs[j]; fs[j] = t }
      printf " flags values seen:"
      for (i = 0; i < nf; i++) printf " %s", fs[i]
      printf "\n"
    }
    function cl(s) { sub(/^ /, "", s); return s }
  ' "$tmpd/all.tsv"
}
cellcmp() { # cellcmp <cell name in the recomputed rows> <the box block for that cell>
  sed -n "/$2/,/^$/p" "$tmpd/rec.txt" | sed 's/^ *//' > "$tmpd/boxcell.txt"
  cell_metrics "$1" > "$tmpd/herecell.txt"
  for k in instruction fault; do
    case "$k" in
      instruction) col=4; lbl="distinct instruction addresses in the banners of this cell" ;;
      fault)       col=5; lbl="distinct fault addresses in the banners of this cell" ;;
    esac
    list=$(awk -F'\t' -v c="$1" -v q="$col" '$2 == c && $q != "-" { print $q }' "$tmpd/all.tsv" |
           sort -u | tr '\n' ' ' | sed 's/ $//')
    cnt=$(printf '%s ' "$list" | wc -w | tr -d ' ')
    printf '%s: %s (%s)\n' "$lbl" "$cnt" "$list" >> "$tmpd/herecell.txt"
  done
  same=0; diff=0
  while IFS= read -r l; do
    if grep -Fxq "$l" "$tmpd/boxcell.txt"; then same=$((same + 1)); else
      printf '  here it reads |%s|   on the box |%s|\n' "$l" \
        "$(grep -F "${l%%: *}:" "$tmpd/boxcell.txt" | head -1)"
      diff=$((diff + 1))
    fi
  done < "$tmpd/herecell.txt"
  n="$((same + diff))"
  check "counts for the $1 cell that read the same here as the box logged them" "$same of $n" "$n of $n"
  check "counts for the $1 cell that disagreed between here and the box" "$diff" "0"
}
printf '  %-84s %s\n' "the three cells, and how many counted facts each cell block was checked on" \
  "opengl 40 runs, key absent 20 runs, software 5 runs"
cellcmp opengl "--- R1 \\.\\. R40, Renderer = opengl : 40 run(s) ---"
cellcmp absent "--- N1 \\.\\. N20, Renderer key absent : 20 run(s) ---"
cellcmp software "--- S1 \\.\\. S5, Renderer = software : 5 run(s) ---"
echo "  --- the box's own per-cell blocks, verbatim: the exit rates and the shape/exit pairs are the"
echo "      two kinds of line here that no fetched file can be read for, so they are shown as the box"
echo "      logged them rather than recomputed ---"
sed -n '/=== the three cells, counted ===/,$p' "$tmpd/rec.txt" |
  grep -E '^ *(---|exit 0x|shape\/exit pair)' | sed 's/^ */    /'
echo

echo "=== 7. the shape of what the runs left, counted as a rate ==="
printf '  %-84s %s\n' "runs of the sixty-five that left at least one post-mortem file" \
  "$(awk -F'\t' '$14 + 0 > 0' "$tmpd/all.tsv" | wc -l | tr -d ' ')"
printf '  %-84s %s\n' "minidumps those runs left, and how many of them are 0 B" \
  "$(find "$rb/p17crash" -name 'crash_minidump_*' | wc -l | tr -d ' ') dumps, $(find "$rb/p17crash" -name 'crash_minidump_*' -size 0 | wc -l | tr -d ' ') of them 0 B"
printf '  %-84s %s\n' "runs whose harvest directory holds a 0 B minidump" \
  "$(awk -F'\t' '$15 + 0 > 0 { c++ } END { print c + 0 }' "$tmpd/all.tsv")"
printf '  %-84s %s\n' "the leading four bytes of every minidump this round wrote" \
  "$(for g in $(find "$rb/p17crash" -name 'crash_minidump_*' | sort); do h=$(od -An -tx1 -N4 "$g" | tr -s ' ' | sed 's/^ //;s/ $//'); printf '%s|' "$h"; done | sed 's/|$//')"
printf '  %-84s %s\n' "the byte sizes of those minidumps, smallest to largest" \
  "$(for g in $(find "$rb/p17crash" -name 'crash_minidump_*'); do size "$g"; done | sort -n | tr '\n' ' ')"
printf '  %-84s %s\n' "runs whose tee log carries a crash banner" \
  "$(awk -F'\t' '$3 + 0 > 0 { c++ } END { print c + 0 }' "$tmpd/all.tsv") of $(wc -l < "$tmpd/all.tsv" | tr -d ' ')"
printf '  %-84s %s\n' "of those, runs whose own tee log also carries the writer's success print" \
  "$(awk -F'\t' '$3 + 0 > 0 && $6 != "-" { c++ } END { print c + 0 }' "$tmpd/all.tsv")"
printf '  %-84s %s\n' "of those, runs whose own report copy names that print once in its breadcrumb ring" \
  "$(awk -F'\t' '$3 + 0 > 0 && $12 + 0 == 1 { c++ } END { print c + 0 }' "$tmpd/all.tsv")"
printf '  %-84s %s\n' "runs with a crash banner whose tee log carries no such print" \
  "$(awk -F'\t' '$3 + 0 > 0 && $6 == "-" { c++ } END { print c + 0 }' "$tmpd/all.tsv") of $(awk -F'\t' '$3 + 0 > 0 { c++ } END { print c + 0 }' "$tmpd/all.tsv")"
check "a run with a 0 B minidump and no writer breadcrumb anywhere in the round" \
  "$(awk -F'\t' '$15 + 0 > 0 && $12 + 0 == 0 { c++ } END { print c + 0 }' "$tmpd/all.tsv")" "0"
printf '  %-84s %s\n' "the line the box printed for all the runs together on this question" \
  "$(grep -m1 'runs leaving a 0 B minidump' "$tmpd/rec.txt" | sed 's/^ *//')"
echo "  Section 16 quoted one opengl repeat that left a minidump file of 0 bytes with no writer"
echo "  breadcrumb beside it.  Sixty-five repeats here produced no such file: every capture this"
echo "  round wrote is a MINIDUMP file with bytes in it, written by a path whose own success print"
echo "  is in that run's tee log and once in that run's report ring."
echo

# The three records each caught run made of its own fault, read apart and then compared.
for t in $caught; do
  d=$(find "$rb/p17crash/$t" -name 'crash_minidump_*' | sort | head -1)
  python3 -B "$tools/minidump_report.py" "$d" > "$tmpd/md_$t.txt" 2>&1
done
python3 - "$rb" "$tmpd/rep_seh.tsv" "$caught" <<'PY'
import json, os, sys
rb, out_path = sys.argv[1], sys.argv[2]
out = open(out_path, "w")
for tag in sys.argv[3].split():
    j = json.load(open(os.path.join(rb, tag + ".report.json")))
    s = j.get("seh") or {}
    out.write("%s\t0x%08X\t0x%016X\t0x%016X\t%s\t%s\n" % (
        tag, s.get("code", 0), s.get("address", 0), s.get("fault_addr", 0),
        s.get("access", "-"), s.get("last_recomp_func", "-")))
out.close()
PY

echo "=== 8. the three records the six caught runs each made of its own fault ==="
agree=0; rows=0
for t in $caught; do
  tcode=$(grep -o 'SEH CRASH code=0x[0-9A-Fa-f]*' "$tmpd/$t.txt" | tail -1 | sed 's/.*code=//' | tr 'a-f' 'A-F')
  taddr=$(grep -o 'SEH CRASH code=0x[0-9A-Fa-f]* at [0-9A-Fa-f]*' "$tmpd/$t.txt" | tail -1 | sed 's/.* at //' | sed 's/^/0x/')
  tfault=$(grep -o 'access violation: [A-Za-z]* at 0x[0-9A-Fa-f]*' "$tmpd/$t.txt" | tail -1 | sed 's/.* at //' | tr 'a-f' 'A-F')
  tac=$(grep -o 'access violation: [A-Za-z]* at' "$tmpd/$t.txt" | tail -1 | sed 's/access violation: //; s/ at//')
  read -r rcode raddr rfault racc rfunc < <(awk -F'\t' -v t="$t" '$1 == t { print $2, $3, $4, $5, $6 }' "$tmpd/rep_seh.tsv")
  dcode=$(sed -n 's/^ *exception code *\(0x[0-9A-Fa-f]*\).*/\1/p' "$tmpd/md_$t.txt" | head -1)
  daddr=$(sed -n 's/^ *exception address *\(0x[0-9A-Fa-f]*\) *\(.*\)/\1 \2/p' "$tmpd/md_$t.txt" | head -1)
  dfault=$(sed -n 's/^ *\[1\] \(0x[0-9A-Fa-f]*\)  <- address referenced.*/\1/p' "$tmpd/md_$t.txt" | head -1)
  dri=$(sed -n 's/^  rip \(0x[0-9A-Fa-f]*\) *\(.*\)/\1 \2/p' "$tmpd/md_$t.txt" | head -1)
  printf '    %s\n' "$t"
  printf '      tee log   %s  at %s  %s at %s\n' "$tcode" "$taddr" "$tac" "$tfault"
  printf '      report    %s  at %s  %s at %s  last recomp func: %s\n' "$rcode" "$raddr" "$racc" "$rfault" "$rfunc"
  printf '      minidump  %s  at %s\n' "$dcode" "$daddr"
  printf '                %s  <- the thread context points at the same instruction\n' "$dri"
  rows=$((rows + 1))
  if [ "$tcode" = "$rcode" ] && [ "$rcode" = "$dcode" ] &&
     [ "$taddr" = "$raddr" ] && [ "$(printf '%s' "$daddr" | cut -d' ' -f1)" = "$raddr" ] &&
     [ "$tfault" = "$rfault" ] && [ "$(printf '%s' "$dfault" | tr 'a-f' 'A-F')" = "$rfault" ] &&
     [ "$tac" = "$racc" ] && [ "$(printf '%s' "$dri" | cut -d' ' -f1)" = "$(printf '%s' "$daddr" | cut -d' ' -f1)" ]; then
    agree=$((agree + 1))
  fi
done
printf '  %-84s %s\n' "caught runs whose three records name the same code, instruction and fault" \
  "$agree of $rows"
echo

echo "=== 9. the module the six captures name, and the three instruction addresses inside it ==="
# Each caught dump carries a module record for the display driver.  Read it next to the driver file
# this repository already fetched and pinned (sections 12, 14 and 15), and show for each dump whether
# the page holding its own fault offset was captured, and whether that page matches the pinned file.
: > "$tmpd/peall.txt"
for t in $caught; do
  d=$(find "$rb/p17crash/$t" -name 'crash_minidump_*' | sort | head -1)
  fr=$(sed -n 's/^ *exception address *0x[0-9a-fA-F]* *atio6axx.dll + \(0x[0-9a-fA-F]*\).*/\1/p' \
       "$tmpd/md_$t.txt" | head -1)
  python3 -B "$tools/minidump_report.py" "$d" --pe "$ati" "${fr#0x}" > "$tmpd/pe_$t.txt" 2>&1
  idn=$(grep -c 'dump window vs file window: IDENTICAL' "$tmpd/pe_$t.txt")
  cap=$(grep -o 'captured in the dump: [a-z]*' "$tmpd/pe_$t.txt" | head -1)
  printf '%s\t%s\t%s\t%s\n' "$t" "$fr" "$idn" "$cap" >> "$tmpd/peall.txt"
  printf '    %s  fault offset %s\n' "$t" "$fr"
  printf '      in the dump:  %s\n' "$(grep -m1 'dump module base' "$tmpd/pe_$t.txt" | sed 's/^ *//;s/ CheckSum.*//')"
  printf '      %s\n' "$(grep -m1 'dump module CodeView' "$tmpd/pe_$t.txt" | sed 's/^ *//;s/ c:.*//')"
  printf '      on disk:      %s\n' "$(grep -m1 '^  file PE TimeDateStamp' "$tmpd/pe_$t.txt" | sed 's/^ *//;s/ CheckSum.*//')"
  printf '      %s\n' "$(grep -m1 'file build identity' "$tmpd/pe_$t.txt" | sed 's/^ *//;s/  pdb.*//')"
  printf '      %s\n' "$(grep -m1 "^  RVA " "$tmpd/pe_$t.txt" | sed 's/^ *//')"
  printf '      %s\n' "$(grep -m1 'dump window vs file window' "$tmpd/pe_$t.txt" | sed 's/^ *//')"
done
printf '  %-84s %s\n' "caught dumps whose module record names the stamp and image size of the pinned file" \
  "$(grep -l 'file PE TimeDateStamp 0x5F3FDB15  SizeOfImage 0x2CE7000' "$tmpd"/pe_*.txt | wc -l | tr -d ' ') of $(wc -l < "$tmpd/peall.txt" | tr -d ' ')"
printf '  %-84s %s\n' "caught dumps whose CodeView guid and age match the pinned file's debug entry" \
  "$(grep -l 'RSDS 27939975-1584-4CC1-8F85-9EBDACD1FA54 age 1' "$tmpd"/pe_*.txt | wc -l | tr -d ' ') of $(wc -l < "$tmpd/peall.txt" | tr -d ' ')"
printf '  %-84s %s\n' "dumps that captured the page holding their own fault offset" \
  "$(awk -F'\t' '$4 == "captured in the dump: yes" { c++ } END { print c + 0 }' "$tmpd/peall.txt") of $(wc -l < "$tmpd/peall.txt" | tr -d ' ')"
printf '  %-84s %s\n' "dumps whose captured page compares byte-for-byte identical with the pinned file" \
  "$(awk -F'\t' '$3 + 0 == 1 { c++ } END { print c + 0 }' "$tmpd/peall.txt") of $(wc -l < "$tmpd/peall.txt" | tr -d ' ')"
printf '  %-84s %s\n' "the fault offsets these six dumps name, counted" \
  "$(cut -f2 "$tmpd/peall.txt" | sort | uniq -c | sed 's/^ *//; s/^\([^ ]*\) \(.*\)$/\2 x\1/' | tr '\n' ';' | sed 's/;$//' | tr -s ' ')"
echo
echo "  --- the driver file's own tables, queried at the three instruction addresses the banners named"
python3 -B "$tools/pe_function.py" "$ati" 0x874C23 0x174262A 0x900D89 > "$tmpd/fn3.txt" 2>&1
fn3rc=$?
check "the exception-directory helper exited without error on the three queries" "$fn3rc" "0"
check "it named one containing function for each of the three queries" \
  "$(grep -c 'contained by the function' "$tmpd/fn3.txt")" "3"
check "no other .pdata entry overlaps any of the three queries" \
  "$(grep -c 'entries overlapping this address besides that one: 0' "$tmpd/fn3.txt")" "3"
printf '  %-84s %s\n' "RUNTIME_FUNCTION entries in the driver's exception directory" \
  "$(grep -m1 '[0-9]* RUNTIME_FUNCTION entries' "$tmpd/fn3.txt" | sed 's/^ *//;s/ RUNTIME_FUNCTION.*//')"
for q in 0x874C23 0x174262A 0x900D89; do
  printf '    %s  %s\n' "$q" "$(grep -A1 "^RVA $q\$" "$tmpd/fn3.txt" | tail -1 |
        sed 's/^ *//;s/, the address.*//')"
done
for q in 0x874C23 0x174262A 0x900D89; do
  python3 -B "$tools/pe_export.py" "$ati" "$q" --near 1 > "$tmpd/exp_$q.txt" 2>&1
  printf '    %s  %s\n' "$q" "$(grep -m1 'nearest export at or below' "$tmpd/exp_$q.txt" | sed 's/^ *//')"
done
check "the named export table bounds none of the three from above" \
  "$(grep -l 'bracketed: NO' "$tmpd"/exp_0x*.txt | wc -l | tr -d ' ')" "3"
printf '  %-84s %s\n' "named exports in this driver, and their RVA range" \
  "$(grep -m1 '^exports:' "$tmpd/exp_0x900D89.txt" | sed 's/^exports: //')"
echo
echo "  --- the function the third address sits in, disassembled by the host's own objdump.  objdump"
echo "      reads this PE at the image base the file itself asks for, so a printed address is"
echo "      0x180000000 plus the RVA; the runs that faulted had loaded the file somewhere else."
objdump -d --triple=x86_64 --start-address=0x180900d80 --stop-address=0x180900dba "$ati" \
  > "$tmpd/obj900.txt" 2>&1
printf '  %s\n' "--- the function 0x900D80 .. 0x900DB9, the read that faults at +9 = 0x900D89"
sed -n '/^180900d80/,$p' "$tmpd/obj900.txt" | sed 's/^/    /'
echo

echo "=== 10. what each caught run's own records say about the instruction it faulted on ==="
# The bytes come out of the pinned driver file through its own section table; the register values and
# the address the exception record names come out of that run's dump.  Nothing here is typed in.
python3 - "$ati" "$tmpd" "$tools" $caught <<'PY'
import os, re, struct, sys
ati, tmpd, tools = sys.argv[1], sys.argv[2], sys.argv[3]
tags = sys.argv[4:]
sys.path.insert(0, tools)
data = open(ati, "rb").read()
import pe_function
secs = pe_function.parse(data)["secs"]
REG = ["rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi"]
sentinel = 0xFFFFFFFFFFFFFFFF
for tag in tags:
    md = open(os.path.join(tmpd, "md_%s.txt" % tag)).read()
    am = re.search(r"exception address +(0x[0-9a-fA-F]+) +atio6axx.dll \+ (0x[0-9a-fA-F]+)", md)
    if not am:
        continue
    off = int(am.group(2), 16)
    name, fo = pe_function.offset_of(secs, off, 12)
    ins = data[fo:fo + 12]
    i = 0
    rex = 0
    while ins[i] in (0x40 | 0x08, 0x40, 0x41, 0x42, 0x43, 0x48, 0x49, 0x4A, 0x4B):
        rex = ins[i]
        i += 1
    op = ins[i]
    i += 1
    modrm = ins[i]
    i += 1
    mod, reg, rm = (modrm >> 6) & 3, (modrm >> 3) & 7, modrm & 7
    disp = None
    base = REG[rm]
    if mod == 1:
        disp = struct.unpack_from("<b", ins, i)[0]
    elif mod == 2:
        disp = struct.unpack_from("<i", ins, i)[0]
    elif mod == 0 and rm == 5:
        base = None
        disp = struct.unpack_from("<I", ins, i)[0]
    if rm == 4:
        print("    %s  driver + 0x%X  section %s  bytes %s   [SIB encoding, not decoded here]"
              % (tag, off, name, " ".join("%02X" % b for b in ins)))
        continue
    opcode = {0x8B: "MOV r64, r/m64", 0x3B: "CMP r64, r/m64", 0x89: "MOV r/m64, r64",
              0x85: "TEST r/m64, r64"}.get(op, "opcode 0x%02X" % op)
    regs = dict(re.findall(r"\n  (r[a-z0-9]+) +(0x[0-9a-fA-F]+)", md))
    refm = re.search(r"\[1\] +(0x[0-9a-fA-F]+)  <- address referenced", md)
    ref = int(refm.group(1), 16)
    print("    %s  driver + 0x%X  in section %s at file offset 0x%X" % (tag, off, name, fo))
    print("        bytes %s -> %s, memory operand [%s%s%s]" % (
        " ".join("%02X" % b for b in ins[:(1 if rex else 0) + 2 + (1 if mod == 1 else 4 if mod == 2 else 0)]),
        opcode, base or "", "" if disp is None else "+",
        "" if disp is None else "0x%X" % (disp & 0xFFFFFFFF)))
    if base and disp is not None and base in regs:
        total = (int(regs[base], 16) + disp) & 0xFFFFFFFFFFFFFFFF
        print("        that run's CONTEXT %s = %s, so %s + %s = 0x%016X" % (
            base, regs[base], base, "0x%X" % (disp & 0xFFFFFFFF), total))
        print("        the exception record names 0x%016X  %s" % (
            ref, "the two agree" if total == ref else "the record names the all-ones sentinel, so they do not"))
PY
printf '  %-84s %s\n' "caught runs whose exception record names the all-ones sentinel as the fault address" \
  "$(for t in $caught; do sed -n 's/^ *\[1\] \(0x[0-9a-fA-F]*\)  <- address referenced.*/\1/p' "$tmpd/md_$t.txt" | head -1; done | grep -c 'FFFFFFFFFFFFFFFF')"
printf '  %-84s %s\n' "caught runs whose exception record names an address of its own" \
  "$(for t in $caught; do sed -n 's/^ *\[1\] \(0x[0-9a-fA-F]*\)  <- address referenced.*/\1/p' "$tmpd/md_$t.txt" | head -1; done | grep -vc 'FFFFFFFFFFFFFFFF')"
echo

echo "=== 11. how each of the sixty-five runs' own tee log ends ==="
# The probe printed the last non-empty line of every tee log inside its run block.  Recompute that
# line from the fetched log and compare, then group the sixty-five.
: > "$tmpd/last.tsv"
for t in $runs; do
  box=$(sed -n 's/^ *last raw line of the tee log: //p' "$tmpd/blk_$t.txt" | head -1)
  mine=$(u16 "$rb/$t.log" | grep -v '^[[:space:]]*$' | tail -1)
  printf '%s\t%s\t%s\t%s\n' "$t" "$(cell_of "$t")" "$([ "$box" = "$mine" ] && echo same || echo DIFFER)" "$mine" >> "$tmpd/last.tsv"
done
check "last line of the fetched tee log == the line the box printed, for every run" \
  "$(awk -F'\t' '$3 == "same"' "$tmpd/last.tsv" | wc -l | tr -d ' ')" "65"
cat_last() { # what the last line of a run is, put into words, next to the cell that run belongs to
  awk -F'\t' '{ l = $4
    if (l ~ /SnesInit: ok/)          k = "ends at the SnesInit ok line"
    else if (l ~ /cartType/)         k = "ends at the cartridge load line"
    else if (l ~ /window created/)   k = "ends at the window created line"
    else if (l ~ /minidump written/) k = "ends at the writer breadcrumb"
    else if (l ~ /cpu_seconds/)      k = "ends after the frame report"
    else                             k = "ends elsewhere"
    print $2 "\t" k }' "$tmpd/last.tsv"
}
echo "  --- what the sixty-five tee logs end on ---"
cat_last | cut -f2 | sort | uniq -c | sort -rn | sed 's/^ *//' | awk '{ n = $1; $1 = ""; printf "    %-40s %2d\n", substr($0, 2), n }'
echo "  --- the same count split by the three cells ---"
cat_last | sort | uniq -c |
  awk '{ n = $1; $1 = ""; sub(/^ /, "")
         cell = substr($0, 1, index($0, "\t") - 1)
         cat  = substr($0, index($0, "\t") + 1)
         printf "    %-9s %-40s %2d\n", cell, cat, n }'
echo "  --- the six caught runs: the last thing each one's own process wrote ---"
for t in $caught; do
  printf '    %-5s %s\n' "$t" "$(awk -F'\t' -v t="$t" '$1 == t { print $4 }' "$tmpd/last.tsv")"
done
echo "  --- four runs that left no post-mortem: the line the box printed inside the run block, and the last line of the fetched log ---"
# The box's line is quoted as it stands in the block, so the check above can be read next to its inputs.
for t in R1 R8 N1 S1; do
  printf '    %-5s box  %s\n' "$t" "$(sed -n 's/^ *last raw line of the tee log: //p' "$tmpd/blk_$t.txt" | head -1)"
  printf '    %-5s file %s\n' "$t" "$(awk -F'\t' -v t="$t" '$1 == t { print $4 }' "$tmpd/last.tsv")"
done
echo

echo "=== 12. the window line, and the two shapes it comes out in ==="
# Exactly thirty of the sixty-five tee logs carry a 'window created' line.  Re-derive which ones,
# their flags value and their host-relative time from the fetched logs, and compare against the
# three addresses the crash banners named in those same logs.
printf '  %-84s %s\n' "tee logs carrying the window line, recomputed" \
  "$(awk -F'\t' '$17 + 0 == 1' "$tmpd/all.tsv" | wc -l | tr -d ' ') of 65, of which $(awk -F'\t' '$17 + 0 == 1 && $3 + 0 > 0' "$tmpd/all.tsv" | wc -l | tr -d ' ') of those also carry a crash banner in the same log"
printf '  %-84s %s\n' "the two flags values, and how many runs each covers" \
  "$(awk -F'\t' '$18 != "-" { c[$18]++ } END { for (k in c) printf "%s %d;", k, c[k] }' "$tmpd/all.tsv" | tr ';' ' ')"
printf '  %-84s %s\n' "runs at each flags value, by cell" \
  "$(awk -F'\t' '$18 != "-" { c[$18 " " $2]++ } END { for (k in c) printf "%s=%d;", k, c[k] }' "$tmpd/all.tsv" | tr ';' ' ')"
echo "  --- the two groups, with the window line each log holds and the exit status the box logged ---"
# The window line is read back out of each run's own tee log, not out of the box row, so the line the
# table prints is the line the process wrote.  The exit status is the box's measurement: no fetched
# file records it (section 3).
: > "$tmpd/wline.tsv"
for t in $cells; do
  w=$(grep -m1 'window created:' "$tmpd/$t.txt" | sed 's/^ *//;s/ *$//')
  [ -n "$w" ] && printf '%s\t%s\n' "$t" "$w" >> "$tmpd/wline.tsv"
done
check "rows in this table == the logs the recomputation says hold a window line" \
  "$(wc -l < "$tmpd/wline.tsv" | tr -d ' ')" "$(awk -F'\t' '$17 + 0 == 1' "$tmpd/all.tsv" | wc -l | tr -d ' ')"
printf '  %s\n' "    tag   cell      that run's own window line, verbatim                exit status"
awk -F'\t' 'NR == FNR { st[$1] = $20; ce[$1] = $2; next }
  { printf "    %-5s %-8s %-49s %s\n", $1, ce[$1], $2, st[$1] }' "$tmpd/all.tsv" "$tmpd/wline.tsv"
printf '  %-84s %s\n' "runs that wrote the window line and nothing after it" \
  "$(awk -F'\t' 'NR == FNR { if ($4 ~ /window created/) w[$1] = 1; next }
       $17 + 0 == 1 && ($1 in w) { c++ } END { print c + 0 }' "$tmpd/last.tsv" "$tmpd/all.tsv") of 30"
check "caught runs that reached the window line, and caught runs that died before it" \
  "$(awk -F'\t' 'BEGIN { split("R5 R12 R21 R25 N4 N16", a, " "); for (i in a) w[a[i]] = 1 }
     $1 in w { if ($17 + 0 == 1) r++; else n++ } END { printf "%d reached it, %d did not", r + 0, n + 0 }' \
     "$tmpd/all.tsv")" "3 reached it, 3 did not"
echo "  --- the breadcrumb rings say the same thing from the other side ---"
python3 - "$rb" "$tmpd/ring.tsv" <<'RING'
import glob, json, os, sys
rb, out = sys.argv[1], sys.argv[2]
rows = []
for path in sorted(glob.glob(os.path.join(rb, "*.report.json"))):
    j = json.load(open(path))
    ev = (j.get("breadcrumbs") or {}).get("events") or []
    rows.append((os.path.basename(path)[:-12], j.get("reason") or "", len(ev),
                 sum(1 for e in ev if "window created" in (e.get("msg") or "")),
                 sum(1 for e in ev if "minidump written" in (e.get("msg") or ""))))
open(out, "w").write("\n".join("\t".join(map(str, r)) for r in rows) + "\n")
RING
check "report copies read by that pass" "$(wc -l < "$tmpd/ring.tsv" | tr -d ' ')" "13"
printf '  %-84s %s\n' "report copies whose ring holds a window-created event" \
  "$(awk -F'\t' '$4 + 0 > 0 { c++ } END { print c + 0 }' "$tmpd/ring.tsv") of $(wc -l < "$tmpd/ring.tsv" | tr -d ' ')"
printf '  %-84s %s\n' "report copies whose ring holds the writer breadcrumb" \
  "$(awk -F'\t' '$5 + 0 > 0 { c++ } END { print c + 0 }' "$tmpd/ring.tsv") of $(wc -l < "$tmpd/ring.tsv" | tr -d ' ')"
check "the reason each report copy gives for writing itself" \
  "$(awk -F'\t' '{ c[$2]++ } END { printf "%d seh, %d atexit", c["seh"] + 0, c["atexit"] + 0 }' \
     "$tmpd/ring.tsv")" "6 seh, 7 atexit"
printf '  %s\n' "--- the ring of each report copy: the reason it states, its event count, and how many"
printf '  %s\n' "    of those events name the window and the written minidump"
awk -F'\t' '{ printf "    %-5s  %-7s  events %3d  window %d  writer %d\n", $1, $2, $3, $4, $5 }' \
  "$tmpd/ring.tsv"
echo "  --- the shipped config's own [Graphics] section, as the probe printed it ---"
sed -n '/--- the .Graphics. section of the copy, with file line numbers ---/,/Renderer lines in that section/p' \
  "$tmpd/blk_R1.txt" | sed 's/^/    /'
echo

echo "=== 13. what this round did to the box, and what it left ==="
for t in R1 N1 S1 R25 N16 S5; do
  printf '  %s\n' "--- the $t block's own before/after lines, verbatim ---"
  grep -E '^ +crash_\* in the copy (before|after) this run :|^ +saves tree (before|after) this run' \
    "$tmpd/blk_$t.txt" | sed 's/^ */    /'
done
samesaves=0; saveval=""
for t in $runs; do
  a=$(grep -m1 'saves tree before this run' "$tmpd/blk_$t.txt" | sed 's/^ *//;s/.*: //;s/ under.*//')
  b=$(grep -m1 'saves tree after this run' "$tmpd/blk_$t.txt" | sed 's/^ *//;s/.*: //;s/ under.*//')
  [ "$a" = "$b" ] && samesaves=$((samesaves+1))
  [ -z "$saveval" ] && saveval="$a"
done
printf '  %-84s %s\n' "runs whose saves tree count and byte size were the same before and after" \
  "$samesaves of 65, holding $saveval the whole pass"
withcrash=0
for t in $runs; do
  n=$(grep -m1 'crash_\* in the copy before this run : ' "$tmpd/blk_$t.txt" |
      sed 's/.*run : //;s/ file.*//;s/^ *none$/0/;s/^ *$//')
  if [ -n "$n" ] && [ "$n" != "none" ] && [ "$n" -gt 0 ]; then withcrash=$((withcrash+1)); fi
done
printf '  %-84s %s\n' "runs that started with a crash_* file already lying in their working copy" \
  "$withcrash of 65"
echo "  --- the probe's own words about what it removed, and what stayed ---"
sed -n '/=== cleanup:/,/^$/p' "$tmpd/rec.txt" | sed 's/^/    /'
echo

echo "=== 14. the probe's own verdict line for its one pass ==="
# The box printed this line at the end of the pass; it is quoted, not recomputed, and every
# count in it is checked above out of the fetched files.
grep '^PROBE17 RESULT' "$tmpd/rec.txt" | sed 's/^/  /'
echo

echo "=== verdict ==="
check "runs in the pass" "$(grep -c '^=== run ' "$tmpd/rec.txt")" "65"
check "every run block reconciled with the fetched files of that run (section 3)" \
  "$(tail -1 "$tmpd/cmp.txt")" "compared=65 badfields=0 badrows=0"
check "the exit statuses the box logged over the sixty-five" \
  "$(cut -f20 "$tmpd/all.tsv" | sort | uniq -c | sed 's/^ *//;s/  */ /g;s/ $//' | tr '\n' ' ' | sed 's/ $//')" \
  "7 0x00000000 5 0xC0000005 52 0xC0000374 1 0xC000041D"
check "what the sixty-five left behind, from the files that reached this host" \
  "$(cut -f13 "$tmpd/all.tsv" | sort | uniq -c |
     awk '{ s = substr($0, index($0, $2)); printf "%d of %s; ", $1, s }' | sed 's/; $//')" \
  "6 of dump + report; 59 of nothing"
check "minidumps in this round that are 0 B, and runs whose own tee log carries the writer print" \
  "$(find "$rb/p17crash" -name 'crash_minidump_*' -size 0 | wc -l | tr -d ' ') 0 B, $(awk -F'\t' '$6 != "-" { c++ } END { print c + 0 }' "$tmpd/all.tsv") runs with the print" \
  "0 0 B, 6 runs with the print"
check "minidumps that begin with the MDMP signature" \
  "$(for g in $(find "$rb/p17crash" -name 'crash_minidump_*'); do od -An -tx1 -N4 "$g" | tr -d ' \n'; done | grep -o '4d444d50' | wc -l | tr -d ' ') of $(find "$rb/p17crash" -name 'crash_minidump_*' | wc -l | tr -d ' ')" \
  "6 of 6"
check "the fault offsets the six captures name, and how many of those dumps match the pinned driver" \
  "$(cut -f2 "$tmpd/peall.txt" | sort -u | tr '\n' ' ' | sed 's/ $//') and $(grep -l 'dump window vs file window: IDENTICAL' "$tmpd"/pe_*.txt | wc -l | tr -d ' ') of 6" \
  "0x174262A 0x874C23 0x900D89 and 6 of 6"
printf '  %-84s %s\n' "runs whose tee log holds a window created line, and the two flag values" \
  "$(awk -F'\t' '$17 + 0 == 1' "$tmpd/all.tsv" | wc -l | tr -d ' ') of 65 at $(awk -F'\t' '$18 != "-" { c[$18]++ } END { for (k in c) printf "%s=%d;", k, c[k] }' "$tmpd/all.tsv" | tr ';' ' ')"
check "the saves tree, as each of the sixty-five blocks measured it" \
  "$samesaves of 65 unchanged, always $saveval" "65 of 65 unchanged, always 4 file(s), 32768 byte(s)"
if [ "$bad" = 0 ]; then
  echo "  PROBE 17 WITNESS: every rate, shape, size, digest and fault offset above was recomputed on"
  echo "  this host from the bytes probe 17 fetched, and matched the box's own words.  No CHECK BY"
  echo "  HAND finding, and no third-party debugger was used: reads are digests, byte compares,"
  echo "  stdlib Python parses of the dumps and reports, and the host's own objdump on the driver PE."
else
  echo "  PROBE 17 WITNESS: at least one finding is marked CHECK BY HAND above."
fi
exit "$bad"
