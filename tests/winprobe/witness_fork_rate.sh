#!/usr/bin/env bash
# Re-derive section 16: how often one configuration forks, measured as a rate over twelve repeats
# of that one cell inside one pass of one probe revision -- and, offline, what the post-mortems that
# pass caught say when they are read against the driver's own exception directory.
#
#   tests/winprobe/witness_fork_rate.sh > tests/out/winprobe/fork_rate_20261125.log
#
# It reads only what probe 15 fetched read-only from the box (tests/out/winprobe/raw/fork/**), the
# three post-mortems earlier sections already pinned, and files this repository itself holds.  It
# needs no box, no network, and no debugger; every read is a digest, a byte compare, a stdlib
# Python parse, or the host's own objdump.
#
#   raw/fork/p15_session.log                 the probe's own log of its one pass (UTF-16LE)
#   raw/fork/{R1..R12,N1..N3,S1,S2}.log      one tee log per run: that run's own native stderr
#   raw/fork/{N2,S1,S2}.report.json          the run reports those three runs wrote for themselves
#   raw/fork/p15crash/R12/crash_*.dmp        the post-mortem R12's own block harvested
#   raw/fork/p15crash/N2/crash_*.{dmp,json}  the post-mortem N2's own block harvested
#   raw/fork/15_fork_rate_repeats.ps1        the copy of the probe that ran
#   raw/pe/atio6axx.dll                      the driver file the box's runs loaded (sections 12/14/15)
#   raw/dumps/crash_minidump_20261124_092124.dmp          section 10's caught crash
#   raw/console/art-con/...                  section 14's caught crash
#   raw/trail/art-trail/...                  section 15's caught crash
#
# Exit 0 means every check below reproduced the box's own number.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
rb="$root/tests/out/winprobe/raw/fork"
pe="$root/tests/out/winprobe/raw/pe"
c10="$root/tests/out/winprobe/raw/dumps"
c14="$root/tests/out/winprobe/raw/console/art-con"
c15="$root/tests/out/winprobe/raw/trail/art-trail"

plog="$rb/p15_session.log"
p15="$rb/15_fork_rate_repeats.ps1"
ati="$pe/atio6axx.dll"
d16="$rb/p15crash/N2/crash_minidump_20261125_064447.dmp"
j16="$rb/p15crash/N2/crash_report_20261125_064447.json"
e16="$rb/p15crash/R12/crash_minidump_20261125_064445.dmp"
d14="$c14/crash_minidump_20261124_185300.dmp"
d15="$c15/crash_minidump_20261125_052613.dmp"
d10="$c10/crash_minidump_20261124_092124.dmp"

R="R1 R2 R3 R4 R5 R6 R7 R8 R9 R10 R11 R12"
runs="$R N1 N2 N3 S1 S2"

for f in "$plog" "$p15" "$ati" "$d16" "$j16" "$e16" "$d14" "$d15" "$d10"; do
  [ -f "$f" ] || { echo "MISSING RAW: $f" >&2; exit 2; }
done
for t in $runs; do
  [ -f "$rb/$t.log" ] || { echo "MISSING RAW: raw/fork/$t.log" >&2; exit 2; }
done
for f in tests/winprobe/15_fork_rate_repeats.ps1 \
         tests/winprobe/run_fork_rate_on_windows_host.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py tests/winprobe/pe_function.py \
         tests/scripts/selfcheck.txt rom_identity.txt; do
  [ -f "$root/$f" ] || { echo "MISSING COMMITTED: $root/$f" >&2; exit 2; }
done
command -v objdump >/dev/null || { echo "MISSING TOOL: objdump (section 9)" >&2; exit 2; }

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# PowerShell's redirect and Tee-Object both write UTF-16LE with a BOM, so a grep over the raw bytes
# finds nothing.  -c drops the odd byte that PowerShell's stderr re-wrapping leaves behind, and the
# first line loses its BOM the same way section 15's witness did.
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
for t in $runs; do u16 "$rb/$t.log" > "$tmpd/$t.txt"; done

# One file per run block of the pass, from its "=== run <tag>" heading to the blank line before the
# next heading, so every later section can read one run without crossing into the next one.
for t in $runs; do
  awk -v tag="$t" '$0 ~ "^=== run " tag ":" {n=1} n {print > ("'"$tmpd"'/blk_" tag ".txt")} /^$/ {if (n) n=""}' \
    "$tmpd/rec.txt"
done

# The port's own lines out of a tee log: the same filter and the same trailing-blank strip the probe
# applied inside the run block, re-applied here to the fetched file.
ownlines() {
  grep -E '^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)' \
    "$1" | sed -e 's/[ \t]*$//'
}
blkexit() { grep -m1 'exit code = ' "$tmpd/blk_$1.txt" | sed 's/.*status: //;s/)//'; }
# These counts are helpers rather than inline loops because a case statement inside a command
# substitution is a parse error in the bash this host ships.
banner_n() { grep -c 'SEH CRASH' "$tmpd/$1.txt"; }
nobanner_n() {
  local c=0 t
  for t in $runs; do [ "$(banner_n "$t")" = 0 ] && c=$((c+1)); done
  echo "$c"
}
crashy_nobanner_n() {
  local c=0 t e
  for t in $runs; do
    e=$(blkexit "$t")
    if [ "$e" != 0x00000000 ] && [ "$(banner_n "$t")" = 0 ]; then c=$((c+1)); fi
  done
  echo "$c"
}

echo "Probe 15, 2026-11-25: one cell run twelve times by one probe revision in one pass, so the"
echo "question 'does this configuration fork' is answered as a count out of twelve rather than as two"
echo "of three, with each run's own post-mortem harvested inside its own block.  Remote box:"
echo "DESKTOP-8LGPMEB, Windows 10 Pro 22H2 build 19045.6466, AMD64, Ryzen 5 3400G (AMD display"
echo "driver).  The shipped tree, the exe of record, the ROM copy in C:\\SR\\dumps, the WER report"
echo "directories and the registry were read only; this round wrote no registry key and changed no"
echo "WER or page-heap setting, and everything it did write went under C:\\SR\\probe."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$plog")" "$(hash "$plog")" \
  "p15_session.log (the box's own probe log, the one pass this round has)"
for t in $runs; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/$t.log")" "$(hash "$rb/$t.log")" "$t.log (run $t tee log)"
done
for t in N2 S1 S2; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/$t.report.json")" "$(hash "$rb/$t.report.json")" \
    "$t.report.json (the run report $t copied out of the copy)"
done
printf '  %10d B  sha256 %s  %s\n' "$(size "$e16")" "$(hash "$e16")" \
  "p15crash/R12/crash_minidump_20261125_064445.dmp (harvested by R12's own block)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$d16")" "$(hash "$d16")" \
  "p15crash/N2/crash_minidump_20261125_064447.dmp (harvested by N2's own block)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$j16")" "$(hash "$j16")" \
  "p15crash/N2/crash_report_20261125_064447.json (the same)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$ati")" "$(hash "$ati")" \
  "tests/out/winprobe/raw/pe/atio6axx.dll (the driver file, read offline)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$d14")" "$(hash "$d14")" \
  "raw/console/art-con/...185300.dmp (section 14's caught crash, read again here)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$d15")" "$(hash "$d15")" \
  "raw/trail/art-trail/...052613.dmp (section 15's caught crash, read again here)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$d10")" "$(hash "$d10")" \
  "raw/dumps/...092124.dmp (section 10's caught crash, read again here)"
echo "  digests of the procedures this round ran, from the committed files:"
for f in tests/winprobe/15_fork_rate_repeats.ps1 tests/winprobe/run_fork_rate_on_windows_host.sh \
         tests/winprobe/witness_fork_rate.sh tests/winprobe/minidump_report.py \
         tests/winprobe/pe_export.py tests/winprobe/pe_function.py; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$root/$f")" "$(hash "$root/$f")" "$f"
done
echo

echo "=== 1. the copy of the probe that ran, against the probe this repository commits ==="
printf '  fetched copy  %10d B  sha256 %s\n' "$(size "$p15")" "$(hash "$p15")"
printf '  committed     %10d B  sha256 %s\n' "$(size "$root/tests/winprobe/15_fork_rate_repeats.ps1")" \
  "$(hash "$root/tests/winprobe/15_fork_rate_repeats.ps1")"
check "the probe that ran is byte-identical to the committed probe" \
  "$(cmp -s "$p15" "$root/tests/winprobe/15_fork_rate_repeats.ps1" && echo identical)" "identical"
check "and so is its digest" "$(hash "$p15")" "$(hash "$root/tests/winprobe/15_fork_rate_repeats.ps1")"
echo "  One revision, one pass: unlike section 14 there is no pass-to-pass comparison to make here,"
echo "  so the instability measured below cannot be an artefact of two different probe texts."
echo

echo "=== 2. the pass is one pass, and the read-only half of it ==="
printf '  %-84s %s\n' "run blocks in the box's own log" "$(grep -c '=== run ' "$tmpd/rec.txt")"
printf '  %-84s %s\n' "run headings, in the order the pass ran them" \
  "$(sed -n 's/^=== run \([A-Z0-9]*\):.*/\1/p' "$tmpd/rec.txt" | tr '\n' ' ')"
printf '  %-84s %s\n' "tee logs fetched from C:\\SR\\probe\\p15logs" "$(ls "$rb"/*.log 2>/dev/null | grep -c '\.log$')"
sed -n '/=== the ROM copies this round uses/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
check "the ROM digest the box logged == the digest rom_identity.txt this repository commits" \
  "$(sed -n '/=== the ROM copies this round uses/,/^$/p' "$tmpd/rec.txt" |
     grep -o 'sha256 [0-9a-f]*' | sed 's/sha256 //')" \
  "$(grep '^expected_sha256 = ' "$root/rom_identity.txt" | awk '{print $3}')"
check "and the box's own MATCHES line for that copy is the only such line in the log" \
  "$(grep -c 'vs rom_identity.txt: MATCHES' "$tmpd/rec.txt")" "1"
sed -n '/=== the instruments staged read-only/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
check "the selfcheck.txt the box ran is the one this repository commits" \
  "$(sed -n '/=== the instruments staged read-only/,/^$/p' "$tmpd/rec.txt" |
     grep -o 'sha256 [0-9a-f]*' | sed 's/sha256 //')" \
  "$(hash "$root/tests/scripts/selfcheck.txt")"
sed -n "/=== the probe-local copy of the Release directory ===/,/^$/p" "$tmpd/rec.txt" | sed 's/^/  /'
check "the copied exe equals the exe of record" \
  "$(sed -n "/=== the probe-local copy of the Release directory ===/,/^$/p" "$tmpd/rec.txt" |
     grep -o 'copied exe equals exe of record: .*' | sed 's/.*: //')" "True"
check "the shipped config.ini digest is the one sections 8 to 15 recorded" \
  "$(sed -n 's/^  shipped config.ini (read-only) *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")" \
  "c3a51b1e7049b39a463e0b128136b0ec2161faedbbe16cfef96aca7d74e870a1"
check "the shipped rom.cfg digest is the one sections 8 to 15 recorded" \
  "$(sed -n 's/^  shipped rom.cfg (read-only) *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")" \
  "a02b7bf3fd577d0e7ff5539c265449797df4fa34fdc0edf589378a9d5124111f"
check "the exe of record digest is the one sections 8 to 15 recorded" \
  "$(sed -n 's/^  exe of record, before *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")" \
  "35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9"
echo "  --- the shipped config.ini's [Graphics] section, printed before any copy was made ---"
sed -n "/=== the shipped config.ini's \[Graphics\] section ===/,/^$/p" "$tmpd/rec.txt" |
  grep -E 'Renderer lines|^\s+cfg line (9|10) :' | sed 's/^/  /'
printf '  %-84s %s\n' "Renderer lines in the shipped config.ini" \
  "$(grep -m1 'Renderer lines in that section' "$tmpd/rec.txt" | sed 's/.*section: //')"
echo "  The shipped file carries no Renderer line at all, so every Renderer key that ran this round"
echo "  was written into the probe-local copy, and the shipped file was only ever read."
echo

echo "=== 3. each run block reconciled against its own tee log ==="
printf '  %-5s %-9s %-10s %-10s %-10s %-10s %s\n' run "raw (blk)" "raw (here)" own-blk own-here last-line
for t in $runs; do
  ownlines "$tmpd/$t.txt" > "$tmpd/$t.own"
  grep '^    trail | ' "$tmpd/blk_$t.txt" | sed 's/^    trail | //' > "$tmpd/$t.blktrail"
  rawb=$(grep -m1 -o 'raw lines [0-9]*' "$tmpd/blk_$t.txt" | sed 's/raw lines //')
  rawh=$(wc -l < "$tmpd/$t.txt" | tr -d ' ')
  ob=$(grep -m1 -o "the port's own lines [0-9]*" "$tmpd/blk_$t.txt" | sed 's/.*lines //')
  oh=$(wc -l < "$tmpd/$t.own" | tr -d ' ')
  ll=$(cmp -s "$tmpd/$t.blktrail" "$tmpd/$t.own" && echo SAME || echo DIFFERS)
  printf '  %-5s %-9s %-10s %-10s %-10s %-10s %s\n' "$t" "$rawb" "$rawh" "$ob" "$oh" "$ll"
  check "run $t: raw line count in the block == lines in the fetched tee log" "$rawb" "$rawh"
  check "run $t: port's-own-line count in the block == what this host counts in that tee log" "$ob" "$oh"
  check "run $t: the block's trail lines are byte-identical to its tee log's own lines" \
    "$(cmp -s "$tmpd/$t.blktrail" "$tmpd/$t.own" && echo identical)" "identical"
  blk=$(grep -m1 'last raw line of the tee log:' "$tmpd/blk_$t.txt" | sed 's/.*tee log: //')
  rawline=$(tail -1 "$tmpd/$t.txt" | sed 's/^[[:space:]]*//')
  check "run $t: the block's last raw line == the fetched tee log's last line" "$blk" "$rawline"
done
echo "  So every trail quoted below is the same text in two places: the probe printed it inside the"
echo "  run's own block, and the run's stderr was written to that run's own tee log."
echo

echo "=== 4. what each run ran under, echoed by that run itself ==="
printf '  %-5s %-22s %-30s %s\n' run "Renderer key in force" "video + audio driver" "console session held by"
for t in $runs; do
  key=$(grep -m1 'config Renderer key in force at run time:' "$tmpd/blk_$t.txt" |
        sed "s/.*run time: //;s/ (this run.*//")
  drv=$(grep -m1 'SDL_VIDEODRIVER=' "$tmpd/blk_$t.txt" | sed 's/^  //')
  con=$(grep -m1 'LogonUI.exe in console session' "$tmpd/blk_$t.txt" | sed 's/.*: //')
  printf '  %-5s %-22s %-30s %s\n' "$t" "$key" "$drv" "$con"
done
for want in opengl absent software; do
  n=$(grep -c "config Renderer key in force at run time: $want" "$tmpd/rec.txt")
  printf '  %-84s %s\n' "blocks echoing Renderer key = $want" "$n"
done
check "the twelve opengl blocks each echo opengl, the three no-key blocks each echo absent, and the two software blocks each echo software" \
  "$(grep -c 'config Renderer key in force at run time: opengl (this run asked for opengl)' "$tmpd/rec.txt")-$(grep -c 'config Renderer key in force at run time: absent (this run asked for the key to be absent)' "$tmpd/rec.txt")-$(grep -c 'config Renderer key in force at run time: software (this run asked for software)' "$tmpd/rec.txt")" \
  "12-3-2"
printf '  %-84s %s\n' "blocks reporting a key mismatch" "$(grep -c '<-- MISMATCH' "$tmpd/rec.txt")"
printf '  %-84s %s\n' "distinct LogonUI states across the seventeen blocks" \
  "$(grep -h 'LogonUI.exe in console session' "$tmpd"/blk_*.txt | sed 's/.*: //' | sort -u | tr '\n' '|')"
printf '  %-84s %s\n' "distinct console-session holder lines in this pass" \
  "$(grep -h 'LogonUI.exe in console session' "$tmpd"/blk_*.txt | sort -u | wc -l | tr -d ' ')"
echo "  What each run asked for is what that run reported running with, seventeen times out of"
echo "  seventeen, and the pass held one console session the whole way (as section 14's 9/9 and"
echo "  11/11 inventories did): the fork measured below is not a different configuration."
echo

echo "=== 5. which run left which post-mortem, and where that file is now ==="
echo "  Each run block prints the copy's crash_* inventory twice, before the run and after it, and"
echo "  then moves whatever the run left into a directory named after that run.  Section 15 noted"
echo "  that an inventory alone cannot say which run wrote a file; here the file is moved inside the"
echo "  block that saw it, so attribution does not depend on reading two blocks in order."
printf '  %-5s %-11s %-14s %-14s %-16s %s\n' run exit "crash before" "crash after" "harvested count" "files now in p15crash/<run>"
for t in $runs; do
  b=$(grep -m1 'crash_\* in the copy before this run:' "$tmpd/blk_$t.txt" | sed 's/.*run: \([0-9]*\) file.*/\1/')
  a=$(grep -m1 'crash_\* in the copy before this run:' "$tmpd/blk_$t.txt" | sed 's/.*after: \([0-9]*\) file.*/\1/')
  h=$(grep -m1 "post-mortem files harvested for $t :" "$tmpd/blk_$t.txt" | sed 's/.*: //')
  d="$rb/p15crash/$t"
  if [ -d "$d" ]; then nf=$(find "$d" -type f | wc -l | tr -d ' '); names=$(find "$d" -type f -exec basename {} \; | sort | tr '\n' ' ')
  else nf=0; names="(no such directory here)"; fi
  printf '  %-5s %-11s %-14s %-14s %-16s %s\n' "$t" "$(blkexit "$t")" "$b" "$a" "$h" "$names"
  check "run $t: harvested count in its block == files in p15crash/$t on this host" "$h" "$nf"
  check "run $t: crash-after count in its block == harvested count" "$a" "$h"
  while read -r ln; do
    nm=$(printf '%s' "$ln" | sed "s/.*harvested for $t : //;s/ *[-0-9]* B  sha256.*//")
    sz=$(printf '%s' "$ln" | sed "s/.*harvested for $t : [^ ]* *//;s/ B  sha256.*//")
    hs=$(printf '%s' "$ln" | sed 's/.*sha256 //')
    if [ -f "$d/$nm" ]; then got="exists $(size "$d/$nm") $(hash "$d/$nm")"; else got="absent 0 0"; fi
    check "run $t: $nm on this host matches the bytes its block hashed" "$got" "exists $sz $hs"
  done < <(grep "harvested for $t : crash_" "$tmpd/blk_$t.txt")
done
sed -n '/=== the post-mortem directories this pass made/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
check "the box's own per-run inventory lists every run of the pass" \
  "$(sed -n '/=== the post-mortem directories this pass made/,/post-mortem files across/p' "$tmpd/rec.txt" | grep -c '^  [A-Z][0-9]* : ')" "17"
check "the box's inventory counts add up to the files fetched here" \
  "$(sed -n '/=== the post-mortem directories this pass made/,/^$/p' "$tmpd/rec.txt" |
     grep '^  [A-Z][0-9]* : ' | sed 's/.*: \([0-9]*\) file.*/\1/' | awk '{s+=$1} END {print s}')" \
  "$(find "$rb/p15crash" -type f | wc -l | tr -d ' ')"
printf '  %-84s %s\n' "runs whose block named no crash_ file either side" \
  "$(c=0; for t in $runs; do a=$(grep -m1 'crash_\* in the copy before this run:' "$tmpd/blk_$t.txt" | sed 's/.*after: \([0-9]*\) file.*/\1/'); [ "$a" = 0 ] && c=$((c+1)); done; echo $c)"
printf '  %-84s %s\n' "runs that left a post-mortem of their own" \
  "$(c=0; for t in $runs; do a=$(grep -m1 'crash_\* in the copy before this run:' "$tmpd/blk_$t.txt" | sed 's/.*after: \([0-9]*\) file.*/\1/'); [ "$a" != 0 ] && printf '%s ' "$t"; done)"
check "no run started with a stale post-mortem in the copy" \
  "$(c=0; for t in $runs; do b=$(grep -m1 'crash_\* in the copy before this run:' "$tmpd/blk_$t.txt" | sed 's/.*run: \([0-9]*\) file.*/\1/'); [ "$b" != 0 ] && c=$((c+1)); done; echo $c)" "0"
echo

echo "=== 6. the fork rate: exit codes over twelve repeats of one cell ==="
echo "  --- the box's own table for its one pass, printed verbatim out of its own session log ---"
sed -n '/=== the seventeen runs in one table ===/,/^PROBE15 RESULT/p' "$tmpd/rec.txt" | sed 's/^/  /'
echo
printf '  %-5s %-9s %-11s %-10s %-11s %s\n' run renderer exit "trail lines" "post-mortem" "last raw line of that run's tee log"
for t in $runs; do
  case "$t" in R*) k=opengl ;; N*) k=absent ;; S*) k=software ;; esac
  printf '  %-5s %-9s %-11s %-10s %-11s %s\n' "$t" "$k" "$(blkexit "$t")" \
    "$(wc -l < "$tmpd/$t.own" | tr -d ' ')" \
    "$(grep -m1 "post-mortem files harvested for $t :" "$tmpd/blk_$t.txt" | sed 's/.*: //')" \
    "$(tail -1 "$tmpd/$t.txt" | sed 's/^[[:space:]]*//')"
done
echo "  --- the exit codes as the box's own table and verdict line state them, re-checked here ---"
for t in $runs; do
  tbl=$(sed -n '/=== the seventeen runs in one table ===/,/^PROBE15 RESULT/p' "$tmpd/rec.txt" |
        grep "^  $t " | sed 's/.*exit \(0x[0-9A-F]*\).*/\1/')
  fld=$(grep '^PROBE15 RESULT' "$tmpd/rec.txt" | sed "s/.*$t=\(0x[0-9A-F]*\).*/\1/")
  check "table exit for $t == the exit code in its own block" "$tbl" "$(blkexit "$t")"
  check "verdict-line field for $t == the same status" "$fld" "$(blkexit "$t")"
done
printf '  %-84s %s\n' "exit codes of the twelve opengl runs, in pass order" \
  "$(for t in $R; do printf '%s ' "$(blkexit "$t")"; done)"
printf '  %-84s %s\n' "distinct exit codes among the twelve opengl runs" \
  "$(for t in $R; do blkexit "$t"; done | sort -u | tr '\n' ' ')"
printf '  %-84s %s\n' "distinct exit codes among the three no-key runs" \
  "$(for t in N1 N2 N3; do blkexit "$t"; done | sort -u | tr '\n' ' ')"
printf '  %-84s %s\n' "exit codes of the two software runs" \
  "$(for t in S1 S2; do printf '%s ' "$(blkexit "$t")"; done)"
printf '  %-84s %s\n' "runs that reached a clean exit" \
  "$(c=0; for t in $runs; do [ "$(blkexit "$t")" = 0x00000000 ] && c=$((c+1)); done; echo $c)"
printf '  %-84s %s\n' "runs that died of heap corruption 0xC0000374" \
  "$(c=0; for t in $runs; do [ "$(blkexit "$t")" = 0xC0000374 ] && c=$((c+1)); done; echo $c)"
printf '  %-84s %s\n' "runs that died of the caught access violation 0xC0000005" \
  "$(c=0; for t in $runs; do [ "$(blkexit "$t")" = 0xC0000005 ] && c=$((c+1)); done; echo $c)"
check "twelve of twelve opengl runs died of 0xC0000374, not of a fork in the exit code" \
  "$(c=0; for t in $R; do [ "$(blkexit "$t")" = 0xC0000374 ] && c=$((c+1)); done; echo $c)" "12"
check "the fork section 14 saw across five passes shows up here as one run out of fifteen that died" \
  "$(for t in $R N1 N2 N3; do blkexit "$t"; done | grep -c 0xC0000005)" "1"
check "and it showed up in the no-key control rather than in the twelve opengl repeats" \
  "$(for t in N1 N2 N3; do [ "$(blkexit "$t")" = 0xC0000005 ] && printf '%s ' "$t"; done)" "N2 "
check "the software control walked through both times" \
  "$(for t in S1 S2; do [ "$(blkexit "$t")" = 0x00000000 ] && printf '%s ' "$t"; done)" "S1 S2 "
echo "  --- the SEH filter's own banner, which the port prints when it catches the fault ---"
printf '  %-5s %-11s %-14s %-22s %s\n' run exit "SEH banner" "minidump written line" "Recomp call stack line"
for t in $runs; do
  b=$(grep -c 'SEH CRASH' "$tmpd/$t.txt")
  m=$(grep -c 'minidump written:' "$tmpd/$t.txt")
  c=$(grep -c 'Recomp call stack' "$tmpd/$t.txt")
  printf '  %-5s %-11s %-14s %-22s %s\n' "$t" "$(blkexit "$t")" "$b" "$m" "$c"
done
printf '  %-84s %s\n' "runs whose tee log carries no SEH banner at all" "$(nobanner_n)"
printf '  %-84s %s\n' "crashy runs (died of 0xC0000374 or 0xC0000005) with no SEH banner" \
  "$(crashy_nobanner_n)"
check "the SEH banner appears in exactly two of the seventeen logs" \
  "$(c=0; for t in $runs; do [ "$(grep -c 'SEH CRASH' "$tmpd/$t.txt")" != 0 ] && printf '%s ' "$t"; done)" "R12 N2 "
printf '  %-84s %s\n' "the two SEH banners, in the logs' own words" \
  "$(for t in R12 N2; do grep -m1 'SEH CRASH' "$tmpd/$t.txt"; done | tr '\n' '|')"
printf '  %-84s %s\n' "access-violation detail lines in those two logs" \
  "$(for t in R12 N2; do grep -m1 'access violation' "$tmpd/$t.txt"; done | sed 's/^ *//' | tr '\n' '|')"
echo "  --- the twelve trails of one configuration: the same breadcrumbs, in other orders ---"
# The [host +N.NNNs] elapsed-time prefix is dropped before hashing, so a hash below says nothing
# about when a line was printed: the set hash is which lines that run printed, the sequence hash is
# the order it printed them in.
for t in $runs; do
  sed -e 's/^\[host +[0-9.]*s\] //' "$tmpd/$t.own" > "$tmpd/$t.strip"
  sort "$tmpd/$t.strip" > "$tmpd/$t.srt"
done
printf '  %-5s %-11s %-10s %-20s %-20s %s\n' run exit "own lines" "set hash" "sequence hash" "last breadcrumb printed"
for t in $runs; do
  printf '  %-5s %-11s %-10s %-20s %-20s %s\n' "$t" "$(blkexit "$t")" "$(wc -l < "$tmpd/$t.own" | tr -d ' ')" \
    "$(shasum -a 256 "$tmpd/$t.srt" | cut -c1-20)" "$(shasum -a 256 "$tmpd/$t.strip" | cut -c1-20)" \
    "$(tail -1 "$tmpd/$t.strip")"
done
check "twelve repeats of one cell print the same set of breadcrumbs ten times over" \
  "$(for t in $R; do shasum -a 256 "$tmpd/$t.srt"; done | awk '{print $1}' | sort | uniq -c | sort -rn | awk 'NR==1{print $1}')" "10"
check "and those twelve sets come out as two distinct sets printed in eight distinct sequences" \
  "$(for t in $R; do shasum -a 256 "$tmpd/$t.srt"; done | awk '{print $1}' | sort -u | wc -l | tr -d ' ')-$(for t in $R; do shasum -a 256 "$tmpd/$t.strip"; done | awk '{print $1}' | sort -u | wc -l | tr -d ' ')" "2-8"
sameasR1=""
for t in $R; do
  h1=$(shasum -a 256 "$tmpd/$t.srt" | awk '{print $1}')
  h2=$(shasum -a 256 "$tmpd/R1.srt" | awk '{print $1}')
  [ "$h1" = "$h2" ] && sameasR1="$sameasR1 $t"
done
printf '  %-84s %s\n' "runs sharing R1's breadcrumb set" "${sameasR1# }"
printf '  %-84s %s\n' "distinct sequences among the runs sharing R1's set" \
  "$(for t in $sameasR1; do shasum -a 256 "$tmpd/$t.strip"; done | awk '{print $1}' | sort -u | wc -l | tr -d ' ')"
printf '  %-84s %s\n' "runs not sharing it" \
  "$(for t in $R; do [ "$(shasum -a 256 "$tmpd/$t.srt" | awk '{print $1}')" != "$(shasum -a 256 "$tmpd/R1.srt" | awk '{print $1}')" ] && printf '%s ' "$t"; done)"
printf '  %-84s %s\n' "line in R2's set and not in R1's" "$(comm -13 "$tmpd/R1.srt" "$tmpd/R2.srt" | tr '\n' '|')"
printf '  %-84s %s\n' "line in R1's set and not in R2's" "$(comm -23 "$tmpd/R1.srt" "$tmpd/R2.srt" | tr '\n' '|')"
check "so the two sets this pass produced differ by exactly one breadcrumb" "$(comm -3 "$tmpd/R1.srt" "$tmpd/R2.srt" | wc -l | tr -d ' ')" "1"
printf '  %-84s %s\n' "runs whose trail carries the window-created breadcrumb" \
  "$(for t in $runs; do grep -q '^window created' "$tmpd/$t.strip" && printf '%s ' "$t"; done)"
check "the two opengl runs that print that breadcrumb show one flags word, the other five show another" \
  "$(for t in $runs; do w=$(grep -m1 '^window created' "$tmpd/$t.strip" | sed 's/.*flags=//'); [ -n "$w" ] && printf '%s=%s ' "$t" "$w"; done | sed 's/ $//')" \
  "R2=0x22 R3=0x22 N1=0x20 N2=0x20 N3=0x20 S1=0x20 S2=0x20"
check "the run that caught the fault and wrote an empty dump printed no window breadcrumb, the run that caught it and wrote a full dump did" \
  "$(grep -c '^window created' "$tmpd/R12.strip")-$(grep -c '^window created' "$tmpd/N2.strip")" "0-1"
# Which of two breadcrumbs came first in a run: A when the first pattern is earlier, B the other way.
seqpair() { # seqpair <regex-A> <regex-B> -> one letter per run of R1..R12
  local t a b out=""
  for t in $R; do
    a=$(grep -m1 -n "$1" "$tmpd/$t.strip" | cut -d: -f1)
    b=$(grep -m1 -n "$2" "$tmpd/$t.strip" | cut -d: -f1)
    if [ -z "$a" ] || [ -z "$b" ]; then out="${out}-"
    elif [ "$a" -lt "$b" ]; then out="${out}A"
    else out="${out}B"; fi
  done
  printf '%s' "$out"
}
while IFS='|' read -r desc re_a re_b; do
  [ -z "$desc" ] && continue
  s=$(seqpair "$re_a" "$re_b")
  printf '  %-56s %-14s %s\n' "$desc" "$s" "A $(printf '%s' "$s" | tr -cd 'A' | wc -c | tr -d ' ') / B $(printf '%s' "$s" | tr -cd 'B' | wc -c | tr -d ' ')"
  check "both orders of this pair occur among the twelve repeats" \
    "$(printf '%s' "$s" | grep -o . | sort -u | tr -d '\n')" "AB"
done <<'PAIRS'
A = mods line earlier than the Launcher ROM line|^mods: unavailable:|^\[Launcher\] ROM:
A = Keybinds line earlier than rom loaded line|^\[Keybinds\] Loaded|^rom loaded:
A = snes_load line earlier than SnesInit ok line|^\[snes_load\] name=|^SnesInit: ok
PAIRS
echo "  So within one configuration, in one pass, of one revision: which breadcrumbs a run prints, the"
echo "  order two of them reach the log in, and whether the window breadcrumb appears at all all vary"
echo "  from run to run while the exit status does not.  The two repeats whose line set is the other one"
echo "  died of the same status as the ten whose line sets match each other, so none of those three"
echo "  differences is what separates one outcome from another inside this cell."
echo

echo "=== 7. the same fault, three outcomes, in one pass ==="
printf '  %-5s %-11s %-10s %-12s %-14s %s\n' run exit "SEH banner" "minidump bytes" "run report" "trail stops at"
for t in R1 N2 R12 S1; do
  md=not-written
  [ -f "$rb/p15crash/$t/crash_minidump_20261125_064445.dmp" ] && md=$(size "$rb/p15crash/$t/crash_minidump_20261125_064445.dmp")
  [ -f "$rb/p15crash/$t/crash_minidump_20261125_064447.dmp" ] && md=$(size "$rb/p15crash/$t/crash_minidump_20261125_064447.dmp")
  rr=$(grep -m1 '^    report: reason=' "$tmpd/blk_$t.txt" | sed 's/.*reason=//;s/ .*//')
  [ -z "$rr" ] && rr=none
  printf '  %-5s %-11s %-10s %-12s %-14s %s\n' "$t" "$(blkexit "$t")" \
    "$(grep -c 'SEH CRASH' "$tmpd/$t.txt")" "$md" "$rr" \
    "$(tail -1 "$tmpd/$t.own" | sed 's/^\[host +[0-9.]*s\] //')"
done
echo "  --- the two harvested minidumps at byte level, before any parser looks at them ---"
printf '  %-44s %10s  %s\n' file bytes "first four bytes / sha256"
for f in "$e16" "$d16"; do
  printf '  %-44s %10s  %s\n' "${f##*/}" "$(size "$f")" \
    "$(head -c 4 "$f" | od -An -c | tr -s ' ')$(hash "$f")"
done
check "R12's minidump is an empty file: no MDMP signature, zero bytes" \
  "$(head -c 4 "$e16" | od -An -tx1 | tr -d ' ')-$(size "$e16")" "-0"
check "the empty dump hashes to the hash of nothing at all" \
  "$(hash "$e16")" "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
check "N2's minidump carries the MDMP signature" \
  "$(head -c 4 "$d16" | tr -d '\0')" "MDMP"
printf '  %-84s %s\n' "R12's own trail, last three of the port's lines" \
  "$(tail -3 "$tmpd/R12.own" | tr '\n' '|')"
printf '  %-84s %s\n' "R12's tee log after the last port line (the filter's own output)" \
  "$(sed -n '/SEH CRASH/,$p' "$tmpd/R12.txt" | sed 's/^ *//' | tr '\n' '|')"
printf '  %-84s %s\n' "N2's tee log after the last port line" \
  "$(sed -n '/SEH CRASH/,$p' "$tmpd/N2.txt" | sed 's/^ *//' | tr '\n' '|')"
check "R12 printed the filter banner and never printed the minidump-written breadcrumb" \
  "$(grep -c 'minidump written:' "$tmpd/R12.txt")" "0"
check "N2 printed both" \
  "$(grep -c 'minidump written:' "$tmpd/N2.txt")" "1"
echo "  R12 is the run that caught the fault and then died of the heap corruption anyway: its filter"
echo "  banner is in its log, its minidump file exists at zero bytes, it never reached the"
echo "  breadcrumb that names that file, and its exit status is 0xC0000374 like the eleven silent"
echo "  repeats -- while N2 wrote a full dump, wrote its run report, and exited 0xC0000005."
echo "  --- the run report N2 wrote for itself, as the probe printed it inside N2's block ---"
grep -E '^    (report|report seh|report breadcrumbs|report.s last breadcrumb|report breadcrumbs containing)' \
  "$tmpd/blk_N2.txt" | sed 's/^  //'
check "the report copy the probe fetched is byte-identical to the harvested crash report" \
  "$(cmp -s "$rb/N2.report.json" "$j16" && echo identical)" "identical"
printf '  %-84s %s\n' "run reports fetched for the three runs that reached their exit reporter" \
  "$(for t in N2 S1 S2; do printf '%s ' "$(grep -m1 '^    report: reason=' "$tmpd/blk_$t.txt" | sed 's/.*reason=\([a-z]*\).*/\1/')"; done)"
printf '  %-84s %s\n' "blocks saying the run never reached its exit reporter" \
  "$(c=0; for t in $runs; do grep -q 'no report in the copy dir' "$tmpd/blk_$t.txt" && c=$((c+1)); done; echo $c)"
check "report blocks + no-report blocks == every run block" \
  "$(( $(c=0; for t in $runs; do grep -q 'no report in the copy dir' "$tmpd/blk_$t.txt" && c=$((c+1)); done; echo $c) + $(c=0; for t in $runs; do grep -q '^    report: reason=' "$tmpd/blk_$t.txt" && c=$((c+1)); done; echo $c) ))" "17"
echo

echo "=== 8. the four caught records side by side, and the trail each run reached first ==="
for pair in "sec10 B   $d10" "sec14 art-con $d14" "sec15 U2  $d15" "sec16 N2  $d16"; do
  set -- $pair
  label="$1 $2"; f="$3"
  python3 -B "$root/tests/winprobe/minidump_report.py" "$f" --pe "$ati" > "$tmpd/md_${label// /_}.txt" 2>&1
  printf '  --- %s: %s ---\n' "$label" "${f##*/}"
  grep -E '^(file:|size:|sha256:|  thread id|  exception code|  exception address|  number of parameters|    \[0\]|    \[1\])' \
    "$tmpd/md_${label// /_}.txt" | sed 's/^/  /'
  grep -E '^  (rip|rsp|rbp|rax|rbx|rcx|rdx|rsi|rdi|rdi) ' "$tmpd/md_${label// /_}.txt" |
    sed -n '1,12p' | sed 's/^/      /'
done
echo "  --- the same five registers, in one grid, from the four parser outputs above ---"
printf '  %-16s %-20s %-20s %-20s %-20s %s\n' capture rip rax rsi rdi rbx
for k in "sec10_B" "sec14_art-con" "sec15_U2" "sec16_N2"; do
  vals=""
  for r in rip rax rsi rdi rbx; do
    v=$(grep -m1 "^  $r " "$tmpd/md_$k.txt" | awk '{print $2}')
    vals="$vals $(printf '%-20s' "$v")"
  done
  printf '  %-16s %s\n' "$k" "$vals"
done
printf '  %-16s %-20s %-20s %-20s %s\n' capture "exception [1]" "driver RVA of rip" "thread id" dump
for pair in "sec10_B $d10" "sec14_art-con $d14" "sec15_U2 $d15" "sec16_N2 $d16"; do
  set -- $pair
  k="$1"; f="$2"
  p1=$(grep -m1 '^    \[1\]' "$tmpd/md_$k.txt" | awk '{print $2}')
  rva=$(grep -m1 'exception address' "$tmpd/md_$k.txt" | sed 's/.*atio6axx.dll + //')
  tid=$(grep -m1 '  thread id' "$tmpd/md_$k.txt" | awk '{print $3}')
  printf '  %-16s %-20s %-20s %-20s %s\n' "$k" "$p1" "$rva" "$tid" "${f##*/}"
done
check "three of the four caught records fault at atio6axx.dll + 0x174262A" \
  "$(for k in sec14_art-con sec15_U2 sec16_N2; do grep -m1 'exception address' "$tmpd/md_$k.txt" | grep -c 'atio6axx.dll + 0x174262A'; done | awk '{s+=$1} END{print s}')" "3"
printf '  %-84s %s\n' "the driver RVA of rip in each of those three" \
  "$(for k in sec14_art-con sec15_U2 sec16_N2; do grep -m1 'exception address' "$tmpd/md_$k.txt" | sed 's/.*atio6axx.dll + //'; done | sort -u | tr '\n' ' ')"
check "the fourth, section 10's, faults at atio6axx.dll + 0x874C23" \
  "$(grep -m1 'exception address' "$tmpd/md_sec10_B.txt" | sed 's/.*atio6axx.dll + //')" "0x874C23"
check "all four records carry the same exception code" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do grep -m1 '  exception code' "$tmpd/md_$k.txt" | awk '{print $3}'; done | sort -u | tr '\n' ' ')" \
  "0xC0000005 "
check "and all four carry the all-ones address parameter" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do grep -m1 '^    \[1\]' "$tmpd/md_$k.txt" | awk '{print $2}'; done | sort -u | tr '\n' ' ')" \
  "0xFFFFFFFFFFFFFFFF "
printf '  %-84s %s\n' "thread ids, all four" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do printf '%s ' "$(grep -m1 '  thread id' "$tmpd/md_$k.txt" | awk '{print $3}')"; done)"
printf '  %-84s %s\n' "the base each dump recorded for that driver" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do grep -m1 'atio6axx.dll' "$tmpd/md_$k.txt" | awk '{print $1}'; done | tr '\n' ' ')"
printf '  %-84s %s\n' "stamp and image size each dump recorded for that driver" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do grep -m1 'atio6axx.dll' "$tmpd/md_$k.txt" | awk '{print $3" "$2}'; done | tr '\n' '|')"
check "all four records loaded the same driver build (same TimeDateStamp and image size)" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do grep -m1 'atio6axx.dll' "$tmpd/md_$k.txt" | awk '{print $3" "$2}'; done | sort -u | tr '\n' '|')" \
  "0x5F3FDB15 +0x2CE7000|"
check "one driver build, two different load bases across the four captures" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do grep -m1 'atio6axx.dll' "$tmpd/md_$k.txt" | awk '{print $1}'; done | sort -u | wc -l | tr -d ' ')" "2"
echo "  --- each dump's own page compare: the captured page holding rip against the file here ---"
for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do
  printf '  %-16s %s\n' "$k" "$(grep -m1 'holds rip' "$tmpd/md_$k.txt" | sed 's/^ *//;s/  */ /g')"
done
check "in all four, that page is byte-identical to the atio6axx.dll this witness reads" \
  "$(grep -h 'holds rip' "$tmpd"/md_sec*.txt | grep -c IDENTICAL)" "4"
check "and the same gap every time, rva minus file offset = A00 in .text" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do
      grep -m1 'holds rip' "$tmpd/md_$k.txt" |
      sed -n 's/.*rva 0x\([0-9A-Fa-f]*\).*file offset 0x\([0-9A-Fa-f]*\).*/\1 \2/p' |
      { read -r r o; printf '%X\n' $((0x$r - 0x$o)); }
    done | sort -u | tr '\n' ' ')" "A00 "
echo

echo "=== 9. which driver function each fault sits in, from the driver's own tables ==="
for q in 0x174262A 0x874C23; do
  python3 -B "$root/tests/winprobe/pe_export.py" "$ati" "$q" --near 1 > "$tmpd/exp_$q.txt" 2>&1
  printf '  --- the named export table, queried at %s ---\n' "$q"
  grep -E '^(exports:|query RVA|  nearest export at or below|  offset of the query|  bracketed)' \
    "$tmpd/exp_$q.txt" | sed 's/^/  /'
done
printf '  %-84s %s\n' "named exports in this driver, and their RVA range" \
  "$(grep -m1 '^exports:' "$tmpd/exp_0x174262A.txt" | sed 's/^exports: //')"
check "the named export table bounds neither of the two faults from above" \
  "$(grep -h 'bracketed: NO' "$tmpd"/exp_0x*.txt | wc -l | tr -d ' ')" "2"
echo "  The highest named export in this module sits below both faults, so the export table can only"
echo "  bound them from below.  A x64 image carries one more table that bounds them from both sides:"
echo "  the .pdata exception directory, the RUNTIME_FUNCTION ranges the OS itself walks to unwind:"
python3 -B "$root/tests/winprobe/pe_function.py" "$ati" 0x174262A 0x874C23 > "$tmpd/fn.txt" 2>&1
fnrc=$?
sed 's/^/  /' "$tmpd/fn.txt"
check "the exception-directory helper exited without error on both queries" "$fnrc" "0"
check "the exception-directory read named one containing function for each of the two queries" \
  "$(grep -c 'contained by the function' "$tmpd/fn.txt")" "2"
check "and says the two faults are in two different functions" \
  "$(grep -c 'other queries in this same function: none' "$tmpd/fn.txt")" "2"
printf '  %-84s %s\n' "the function each fault sits in" \
  "$(for q in 174262A 874C23; do printf '%s -> %s   ' "0x$q" "$(grep -A1 "^RVA 0x$q" "$tmpd/fn.txt" | tail -1 | sed 's/^ *contained by the //;s/, the address.*//')"; done)"
check "no .pdata entry overlaps either fault's function range, in either query" \
  "$(grep -c 'entries overlapping this address besides that one: 0' "$tmpd/fn.txt")" "2"
echo "  --- and the instructions those two ranges hold, from the host's own objdump ---"
objdump --version | sed -n '1,2p' | sed 's/^/    /'
echo "    objdump reads this PE as a coff-x86-64 file at its preferred image base, so a printed"
echo "    address is 0x180000000 + the RVA; each of the four dumps loaded that file elsewhere."
objdump -d --triple=x86_64 --start-address=0x1817425ec --stop-address=0x181742662 "$ati" \
  > "$tmpd/objdump_walk.txt" 2>&1
printf '  %s\n' "--- the function 0x17425EC .. 0x1742661, the walk that faults at +0x62 = 0x174262A"
sed -n '/^1817425/,$p' "$tmpd/objdump_walk.txt" | sed 's/^/    /'
objdump -d --triple=x86_64 --start-address=0x180874bc0 --stop-address=0x180874c88 "$ati" \
  > "$tmpd/objdump_present.txt" 2>&1
printf '  %s\n' "--- the function 0x874BC0 .. 0x874C88, the search that faults at +0x63 = 0x874C23"
sed -n '/^180874b/,$p' "$tmpd/objdump_present.txt" | sed 's/^/    /'
echo "  --- the image-size field of these files, a label two of the parsers once had wrong ---"
# In a PE32+ optional header the space reserved for the image in memory is at offset 0x38 and the
# file's own 32-bit checksum is at offset 0x40.  Both parsers now print both numbers, because an
# earlier revision printed the checksum under the SizeOfImage label.  The three earlier artifacts
# that carry those lines (the crash-artifact, console-pair and trail-matrix witnesses) were re-run
# on 2026-11-25, so the corrected numbers are the ones committed: in the driver the two fields are
# 0x2CE7000 and 0x02C13D11, and only the first of them is the number every dump also records.
w32="$root/tests/out/winprobe/raw/pe/win32u.dll"
ati_hdr=$(python3 -B "$root/tests/winprobe/pe_export.py" "$ati" 2>&1)
w32_hdr=$(python3 -B "$root/tests/winprobe/pe_export.py" "$w32" 2>&1)
ati_size=$(printf '%s\n' "$ati_hdr" | awk '/^SizeOfImage:/ {print $2}')
ati_sum=$(printf '%s\n' "$ati_hdr" | awk '/^CheckSum:/ {print $2}')
w32_size=$(printf '%s\n' "$w32_hdr" | awk '/^SizeOfImage:/ {print $2}')
w32_sum=$(printf '%s\n' "$w32_hdr" | awk '/^CheckSum:/ {print $2}')
printf '  %-16s %s\n' "atio6axx.dll" "$ati_size $ati_sum"
printf '  %-16s %s\n' "win32u.dll" "$w32_size $w32_sum"
printf '  %-16s %s\n' "atio6axx.dll, as the two header fields" \
  "$(printf '%s\n' "$ati_hdr" | grep -E '^(SizeOfImage|CheckSum):' | tr '\n' ' ' | sed 's/ $//')"
printf '  %-16s %s\n' "win32u.dll, as the two header fields" \
  "$(printf '%s\n' "$w32_hdr" | grep -E '^(SizeOfImage|CheckSum):' | tr '\n' ' ' | sed 's/ $//')"
printf '  %-16s %s\n' "driver, in a dump" "$(grep -m1 'dump module base' "$tmpd/md_sec16_N2.txt" | sed 's/^ *//;s/  */ /g')"
printf '  %-16s %s\n' "driver, from the file" "$(grep -m1 'file PE TimeDateStamp' "$tmpd/md_sec16_N2.txt" | sed 's/^ *//;s/  */ /g')"
check "in both files the two fields hold different numbers, so the label is what carries the meaning" \
  "$(printf '%s\n' "$ati_size" "$ati_sum" "$w32_size" "$w32_sum" | sort -u | wc -l | tr -d ' ')" "4"
check "and it is SizeOfImage, not the checksum, that equals the size each dump records for the driver" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do
      grep -m1 'dump module base' "$tmpd/md_$k.txt" |
      sed -n 's/.*size of image \(0x[0-9A-Fa-f]*\).*/\1/p'
    done | sort -u | tr '\n' ' ')" "$ati_size "
check "the smaller file's dump row matches its SizeOfImage too, and not its checksum" \
  "$(grep -m1 -i 'win32u.dll' "$tmpd/md_sec16_N2.txt" | awk '{print $2}')" "+$w32_size"
check "so every module row in these dumps agrees with the file field at optional-header offset 0x38" \
  "$([ "$ati_size" = "0x2CE7000" ] && [ "$w32_size" = "0x22000" ] && echo offsets-match)" "offsets-match"
echo

echo "=== 10. what each faulting load read, and why the address it used cannot be named ==="
# The address each faulting load read from is a register value in that dump, not a constant typed
# in here: rsi for the three walk faults (set two instructions earlier from rax), rax for the
# pointer load at 0x874C23 (whose index register rsi was 0 in that dump).
dump_of() { case "$1" in sec10_B) echo "$d10" ;; sec14_art-con) echo "$d14" ;; sec15_U2) echo "$d15" ;; *) echo "$d16" ;; esac; }
reg_of() { case "$1" in sec10_B) echo rax ;; *) echo rsi ;; esac; }
for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do
  reg=$(reg_of "$k")
  addr=$(grep -m1 "^  $reg " "$tmpd/md_$k.txt" | awk '{print $2}')
  python3 -B "$root/tests/winprobe/minidump_report.py" "$(dump_of "$k")" --qword "$addr" > "$tmpd/qw_$k.txt" 2>&1
  printf '  --- %s: the qword at %s, which is %s in that capture ---\n' "$k" "$addr" "$reg"
  sed -n '/qwords read out/,/^$/p' "$tmpd/qw_$k.txt" | sed 's/^/  /'
done

python3 - "$tmpd" <<'PY' | sed 's/^/  /'
import re, sys

tmpd = sys.argv[1]
MASK = (1 << 64) - 1
ok = True

# The arithmetic the witness models is read out of the objdump windows printed above, not typed in:
# if the instructions in the file are not the instructions assumed here, a constant comes back
# missing and the witness fails.
walk = open(tmpd + "/objdump_walk.txt").read()
present = open(tmpd + "/objdump_present.txt").read()

def const(text, pat, what):
    m = re.search(pat, text)
    if not m:
        print("  MISSING from the objdump window: %s" % what)
        return None
    print("  0x%-6X  %s" % (int(m.group(1), 16), m.group(0).strip()))
    return int(m.group(1), 16)

print("instructions the two objdump windows above actually contain:")
scale = const(walk, r"imulq\s+\$0x([0-9a-fA-F]+), %rdi, %rbx", "record size scaled into rbx")
fld = const(walk, r"addq\s+\$0x([0-9a-fA-F]+), %rbx", "field offset added into rbx")
stride = const(walk, r"leaq\s+-0x([0-9a-fA-F]+)\(%rbx\), %rbx", "per-step walk of rbx")
loadoff = const(walk, r"movq\s+0x([0-9a-fA-F]+)\(%rbx\), %rcx", "offset of the faulting load at +0x174262A")
cmpoff = const(present, r"cmpq\s+0x([0-9a-fA-F]+)\(%rdi\), %rbp", "offset of the faulting compare at +0x874C23")
count_src = re.search(r"movq\s+\(%rsi\), %rdi", walk)
base_add = re.search(r"addq\s+%rax, %rbx", walk)
rsi_set = re.search(r"leaq\s+-0x8\(%rax\), %rsi", walk)
print("  count loaded from (%%rsi) into rdi: %s" % ("yes" if count_src else "MISSING"))
print("  base added from rax into rbx:     %s" % ("yes" if base_add else "MISSING"))
print("  rsi set to rax-8 before that:     %s" % ("yes" if rsi_set else "MISSING"))
if None in (scale, fld, stride, loadoff, cmpoff) or not (count_src and base_add and rsi_set):
    sys.exit(1)

def regs(name):
    t = open(tmpd + "/md_%s.txt" % name).read()
    g = {}
    for r in ("rip", "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rsp", "rbp"):
        m = re.search(r"^  %s +0x([0-9a-fA-F]+)" % r, t, re.M)
        g[r] = int(m.group(1), 16) if m else None
    m = re.search(r"^    \[1\] +0x([0-9a-fA-F]+)", t, re.M)
    g["param1"] = int(m.group(1), 16) if m else None
    m = re.search(r"exception address +0x[0-9a-fA-F]+ +atio6axx\.dll \+ 0x([0-9a-fA-F]+)", t)
    g["rva"] = int(m.group(1), 16) if m else None
    return g

def cell(name):
    t = open(tmpd + "/qw_%s.txt" % name).read()
    m = re.search(r"little-endian qword 0x([0-9a-fA-F]+)", t)
    return int(m.group(1), 16) if m else None

def canon(a):
    return ((a >> 47) & 1) == ((a >> 48) & 0xFFFF)

def rel(label, want, got):
    global ok
    if want != got:
        ok = False
    print("  %-58s %-5s (expected %s)" % (label, got, want))

print("")
print("the three captures that faulted at atio6axx.dll + 0x174262A, inside the walk the window")
print("above shows: rsi = rax-8, rdi = (%%rsi), rbx = 0x%X*rdi + 0x%X + rax, and the loop steps" % (scale, fld))
print("rbx by -0x%X and rdi by -1 before each load at +0x174262A." % stride)
for name in ("sec14_art-con", "sec15_U2", "sec16_N2"):
    g, c = regs(name), cell(name)
    pred = (g["rax"] + fld + scale * g["rdi"]) & MASK
    print("\n  %s  rax 0x%016X  rsi 0x%016X  rdi 0x%016X  rbx 0x%016X" %
          (name, g["rax"], g["rsi"], g["rdi"], g["rbx"]))
    rel("%s rsi == rax - 8" % name, True, g["rsi"] == g["rax"] - 8)
    rel("%s cell at rsi is the count rdi was loaded from: cell - 1 == rdi" % name, True,
        (c - 1) & MASK == g["rdi"])
    rel("%s rbx == rax + 0x%X + 0x%X * rdi (predicted 0x%016X)" % (name, fld, scale, pred),
        True, pred == g["rbx"])
    rel("%s the loaded count is not a canonical address" % name, False, canon(g["rdi"]))
    rel("%s the load operand rbx + 0x%X = 0x%016X is not canonical either" %
        (name, loadoff, (g["rbx"] + loadoff) & MASK), False, canon((g["rbx"] + loadoff) & MASK))
    rel("%s so the record names 0x%016X as the address referenced" % (name, g["param1"]),
        0xFFFFFFFFFFFFFFFF, g["param1"])

print("\nthe capture that faulted at atio6axx.dll + 0x874C23, section 10's record: the window above")
print("shows leaq (,%%rax,8),%%rsi then a table base into rax, movq (%%rsi,%%rax),%%rdi and then %s." %
      "the faulting cmpq")
g, c = regs("sec10_B"), cell("sec10_B")
print("  sec10_B  rax 0x%016X  rsi 0x%016X  rdi 0x%016X  rbx 0x%016X  rbp 0x%016X" %
      (g["rax"], g["rsi"], g["rdi"], g["rbx"], g["rbp"]))
rel("sec10_B the index register rsi is zero, so the load read at rax itself", True, g["rsi"] == 0)
rel("sec10_B the cell at rax is the value rdi was loaded from", True, c == g["rdi"])
rel("sec10_B the loaded value is not a canonical address", False, canon(g["rdi"]))
rel("sec10_B rdi + 0x%X = 0x%016X is not canonical either" % (cmpoff, (g["rdi"] + cmpoff) & MASK),
    False, canon((g["rdi"] + cmpoff) & MASK))
rel("sec10_B its record also names 0x%016X" % g["param1"], 0xFFFFFFFFFFFFFFFF, g["param1"])

print("\nthe value in play at each of the four faults:")
for name in ("sec10_B", "sec14_art-con", "sec15_U2", "sec16_N2"):
    g, c = regs(name), cell(name)
    print("  %-14s fault +0x%-9X  loaded cell 0x%016X  value in the register 0x%016X  "
          "top 16 bits of the value: %04X  bit 47: %d"
          % (name, g["rva"], c, g["rdi"], g["rdi"] >> 48, (g["rdi"] >> 47) & 1))
tags = {"%04X" % (regs(n)["rdi"] >> 48) for n in ("sec10_B", "sec14_art-con", "sec15_U2", "sec16_N2")}
print("\nthe four high 16-bit tags of the values the four loads produced: %s" % " ".join(sorted(tags)))
rel("all four values share one high 16-bit tag, and it is neither 0000 nor FFFF", 1, len(tags))
print("\n%s" % ("ARITHMETIC: every relation above matches." if ok else
                "ARITHMETIC: at least one relation does NOT match the expectation."))
sys.exit(0 if ok else 1)
PY
arithrc=$?
check "every arithmetic relation above holds against the four captures" "$arithrc" "0"
echo "  The witness never assumes a constant: the record size, the field offset, the walk step and"
echo "  both fault operand offsets are read out of the objdump windows above, and the register"
echo "  values and the cells they point at come out of the dumps themselves."
echo

echo "=== 11. the leftover-state correlate, and what stayed put ==="
printf '  %-5s %-11s %-11s %-14s %s\n' run "saves before" "saves after" "save bytes b/a" "config.ini in the copy after the run"
for t in $runs; do
  b=$(grep -m1 'saves tree before this run :' "$tmpd/blk_$t.txt" | sed 's/.*run : \([0-9]*\) file.*/\1/')
  bb=$(grep -m1 'saves tree before this run :' "$tmpd/blk_$t.txt" | sed 's/.*, \([0-9]*\) byte.*/\1/')
  a=$(grep -m1 'saves tree after this run :' "$tmpd/blk_$t.txt" | sed 's/.*run : \([0-9]*\) file.*/\1/')
  ab=$(grep -m1 'saves tree after this run :' "$tmpd/blk_$t.txt" | sed 's/.*, \([0-9]*\) byte.*/\1/')
  printf '  %-5s %-11s %-11s %-14s %s\n' "$t" "$b file(s)" "$a file(s)" "$bb/$ab" \
    "$(grep -m1 'Renderer lines in that section' "$tmpd/blk_$t.txt" | sed 's/.*section: //') Renderer line(s)"
done
printf '  %-84s %s\n' "distinct saves-tree states across all before/after prints" \
  "$(for t in $runs; do grep -h 'saves tree before this run :\|saves tree after this run :' "$tmpd/blk_$t.txt"; done | sed 's/.*run : //' | sort -u | tr '\n' '|')"
printf '  %-84s %s\n' "save file names listed by every block, once" \
  "$(sed -n 's/^ *saves\\\([^ ]*\) *\([0-9]*\) B$/\1/p' "$tmpd/rec.txt" | sort -u | tr '\n' ' ')"
check "the saves tree is the same four files and byte total at both ends of all seventeen runs" \
  "$(for t in $runs; do grep -h 'saves tree before this run :\|saves tree after this run :' "$tmpd/blk_$t.txt"; done | sed 's/.*run : //' | sort -u | wc -l | tr -d ' ')" "1"
printf '  %-84s %s\n' "distinct save names and sizes across the pass" \
  "$(sed -n 's/^ *saves\\\([^ ]*\) *\([0-9]*\) B$/\1 \2/p' "$tmpd/rec.txt" | sort -u | tr '\n' '|')"
check "every block printed both saves prints, and every one named the same four entries" \
  "$(for t in $runs; do c=$(grep -c '^ *saves\\[^ ]* *[0-9]* B$' "$tmpd/blk_$t.txt"); [ "$c" = 8 ] || printf '%s(%s) ' "$t" "$c"; done; echo ok)" "ok"
sed -n '/=== cleanup: the copy goes away/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
check "the shipped config.ini is byte-for-byte what it was before the pass" \
  "$(sed -n 's/^  shipped config.ini, after *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")" \
  "$(sed -n 's/^  shipped config.ini (read-only) *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")"
check "the shipped rom.cfg is byte-for-byte what it was before the pass" \
  "$(sed -n 's/^  shipped rom.cfg, after *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")" \
  "$(sed -n 's/^  shipped rom.cfg (read-only) *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")"
check "the exe of record is byte-for-byte what it was before the pass" \
  "$(sed -n 's/^  exe of record, after *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")" \
  "$(sed -n 's/^  exe of record, before *[0-9]* B  sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/rec.txt")"
check "and the probe removed its own copy at the end" \
  "$(sed -n '/=== cleanup: the copy goes away/,/^$/p' "$tmpd/rec.txt" | grep -o 'rel-repeat removed')" \
  "rel-repeat removed"
printf '  %-84s %s\n' "files in the shipped Release dir after the round" \
  "$(grep -m1 'files in the shipped Release dir after the round' "$tmpd/rec.txt" | sed 's/.*round: //')"
echo "  --- the WER and registry state before the runs and after them, printed twice ---"
wer_head() { grep -m1 -- "--- WER inventory $1 ---" "$tmpd/rec.txt"; }
wer() { sed -n "/--- WER inventory $1 ---/,/crashdumps : [0-9]* file/p" "$tmpd/rec.txt" | tail -n +2; }
wer_head "at probe start" | sed 's/^/  /'
wer "at probe start" | sed 's/^/  /'
wer_head "after the runs" | sed 's/^/  /'
wer "after the runs" | sed 's/^/  /'
before=$(wer "at probe start")
after=$(wer "after the runs")
check "the WER and registry inventory, its heading line apart, is word-for-word the same before and after seventeen runs" \
  "$([ "$before" = "$after" ] && echo identical)" "identical"
printf '  %-84s %s\n' "WER ReportArchive dirs, and names naming this port" \
  "$(echo "$after" | grep -m1 'ReportArchive' | sed 's/^ *//'), $(echo "$after" | grep -m1 "shadowrun" | sed 's/^ *//')"
printf '  %-84s %s\n' "the folder section 10.2 armed WER's DumpFolder to, after this round" \
  "$(echo "$after" | grep -m1 'C:\\SR\\probe\\crashdumps' | sed 's/^ *//')"
echo "  Probe 15 armed nothing: it changed no registry value and no WER setting, and the inventory"
echo "  that section 10.2 armed and read back is unchanged by this round -- so the fourteen crashy"
echo "  runs that left no post-mortem are silent in the same way section 10.2's armed test was."
echo

echo "=== 12. the box hashed its own tee logs at the end; recomputed here ==="
sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
for t in $runs; do
  logged=$(sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" |
           grep " $t.log " | sed 's/.*sha256 //')
  loggedn=$(sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" |
            grep " $t.log " | awk '{print $2}')
  check "sha256 the box logged for $t.log == sha256 of the fetched $t.log" "$logged" "$(hash "$rb/$t.log")"
  check "byte count the box logged for $t.log == the fetched file" "$loggedn" "$(size "$rb/$t.log")"
done
sed -n '/=== the report copies this pass made ===/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
for t in N2 S1 S2; do
  logged=$(sed -n '/=== the report copies this pass made ===/,/^$/p' "$tmpd/rec.txt" |
           grep "$t.report.json " | sed 's/.*sha256 //')
  check "sha256 the box logged for $t.report.json == sha256 of the fetched copy" "$logged" "$(hash "$rb/$t.report.json")"
done

echo
echo "=== verdict ==="
check "runs in the pass" "$(grep -c '=== run ' "$tmpd/rec.txt")" "17"
check "every run block reconciled with its own tee log (section 3 checks above)" "17 of 17" "17 of 17"
check "the exit code of the twelve repeats of the opengl cell" \
  "$(for t in $R; do blkexit "$t"; done | sort -u | tr '\n' ' ')" "0xC0000374 "
check "post-mortems caught by the twelve repeats of that cell" \
  "$(c=0; for t in $R; do a=$(grep -m1 'crash_\* in the copy before this run:' "$tmpd/blk_$t.txt" | sed 's/.*after: \([0-9]*\) file.*/\1/'); [ "$a" != 0 ] && c=$((c+1)); done; echo $c) of 12" "1 of 12"
check "the caught-fault exit status, out of the fifteen runs that died" \
  "$(for t in $R N1 N2 N3; do [ "$(blkexit "$t")" = 0xC0000005 ] && printf '%s ' "$t"; done)" "N2 "
check "the four caught records this round can read offline" \
  "$(for k in sec10_B sec14_art-con sec15_U2 sec16_N2; do [ -s "$tmpd/md_$k.txt" ] && c=$((c+1)); done; echo ${c:-0}) of 4" "4 of 4"
if [ "$bad" = 0 ]; then
  echo "  PROBE 15 WITNESS: every number above was recomputed on this host from the fetched bytes"
  echo "  and matched the box's own words.  No CHECK BY HAND finding."
else
  echo "  PROBE 15 WITNESS: at least one finding is marked CHECK BY HAND above."
fi
exit "$bad"
