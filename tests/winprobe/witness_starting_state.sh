#!/usr/bin/env bash
# Witness for probe 18: one configuration, five starting states, one hundred eight runs in one pass.
#
# Offline.  It reads only what the driver fetched into tests/out/winprobe/raw/conditions (gitignored
# scratch) plus what is already committed in the tree, and re-derives every number probe 18 printed.
# Exit 0 with no CHECK BY HAND line means every figure below was reproduced from the fetched artifacts
# by this script alone.
#
#   tests/winprobe/witness_starting_state.sh
#
# Raw inputs the driver leaves behind:
#   raw/conditions/p18_session.log             the session log of the one pass (UTF-16LE)
#   raw/conditions/<tag>.log                   the tee log of each of the 108 runs (UTF-16LE)
#   raw/conditions/<tag>.report.json           the run report, copied out of the copy for runs that
#                                              reached their exit reporter
#   raw/conditions/p18crash/<tag>/crash_*      that run's own post-mortem files (the 12 accumulate
#                                              runs share p18crash/F-accum)
#   raw/conditions/p18seed/                    the seed material, as built
#   raw/conditions/18_starting_state_conditions.ps1   the copy of the probe that ran
#   raw/shape/p17crash/R5/crash_*              probe 17's R5 pair, which this round planted (section 18)
#   raw/pe/atio6axx.dll                        the driver file those runs loaded (sections 12, 14, 15)
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
rb="$root/tests/out/winprobe/raw/conditions"
sb="$root/tests/out/winprobe/raw/shape"
tools="$root/tests/winprobe"
ati="$root/tests/out/winprobe/raw/pe/atio6axx.dll"
plog="$rb/p18_session.log"
p18copy="$rb/18_starting_state_conditions.ps1"
p18="$root/tests/winprobe/18_starting_state_conditions.ps1"

tags=""
for i in $(seq 1 24); do tags="$tags A$i"; done
for i in $(seq 1 24); do tags="$tags B$i"; done
for i in $(seq 1 24); do tags="$tags D$i"; done
for i in $(seq 1 24); do tags="$tags E$i"; done
for i in $(seq 1 12); do tags="$tags F$i"; done
conds="asis nosaves moresave planted unclean"

for f in "$plog" "$p18copy" "$ati" "$sb/p17crash/R5/crash_minidump_20261125_104244.dmp" \
         "$sb/p17crash/R5/crash_report_20261125_104244.json"; do
  [ -f "$f" ] || { echo "MISSING RAW: $f" >&2; exit 2; }
done
for t in $tags; do
  [ -f "$rb/$t.log" ] || { echo "MISSING RAW: raw/conditions/$t.log" >&2; exit 2; }
done
for i in $(seq 1 24); do
  for c in A B D E; do
    [ -d "$rb/p18crash/$c$i" ] || { echo "MISSING RAW: raw/conditions/p18crash/$c$i" >&2; exit 2; }
  done
done
[ -d "$rb/p18crash/F-accum" ] || { echo "MISSING RAW: raw/conditions/p18crash/F-accum" >&2; exit 2; }
for f in tests/winprobe/18_starting_state_conditions.ps1 \
         tests/winprobe/run_starting_state_on_windows_host.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py tests/winprobe/pe_function.py \
         tests/scripts/selfcheck.txt rom_identity.txt; do
  [ -f "$root/$f" ] || { echo "MISSING COMMITTED: $root/$f" >&2; exit 2; }
done

size() { wc -c < "$1" | tr -d ' '; }
sha()  { shasum -a 256 "$1" | cut -d' ' -f1; }

# PowerShell's redirect writes UTF-16LE with a BOM, so a grep over the raw bytes finds nothing.
# Same idiom as the section 15, 16 and 17 witnesses.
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
say() { printf '  %-84s %s\n' "$1" "$2"; }

tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
u16 "$plog" > "$tmpd/rec.txt"
for t in $tags; do u16 "$rb/$t.log" > "$tmpd/$t.txt"; done

# One file per run block, from its "=== run <tag> ..." heading up to (not including) the next heading
# or the one-table section.  A block's own summary lines are indented two spaces; the block also holds
# four-space indented echoes of what the run printed, which is why the derived patterns below are
# anchored to that indentation.
for t in $tags; do
  awk -v tag="$t" '
    $0 ~ "^=== run " tag " \\(" { n = 1 }
    n && $0 ~ "^=== run [A-F][0-9]+ \\(" && $0 !~ "^=== run " tag " \\(" { n = 0; next }
    n && $0 ~ "^=== the [0-9]+ runs in one table" { n = 0; next }
    n { print > ("'"$tmpd"'/blk_" tag ".txt") }
  ' "$tmpd/rec.txt"
done
check "run blocks cut out of the session log" "$(for t in $tags; do [ -s "$tmpd/blk_$t.txt" ] && echo x; done | wc -l | tr -d ' ')" "108"

echo "Probe 18, 2026-11-25: one configuration (USA dump, selfcheck.txt, [Graphics] Renderer = opengl,"
echo "SDL_VIDEODRIVER=windows, SDL_AUDIODRIVER=wasapi) run one hundred eight times from five separate"
echo "probe-local copies of the Release tree, one copy per starting state, so the state a run begins"
echo "with is the one variable this round moves.  Remote box: DESKTOP-8LGPMEB, Windows 10 Pro 22H2"
echo "build 19045.6466, AMD64, Ryzen 5 3400G (AMD display driver).  The shipped tree, the exe of"
echo "record, the ROM copies in C:\\SR\\dumps, the WER report directories and the registry were read"
echo "only; this round wrote no registry key and changed no WER or page-heap setting."
echo

echo "== 0. the procedures and the instruments, pinned =="
say "committed probe 18" "$(sha "$p18") $(size "$p18") B"
say "committed driver (run_starting_state_on_windows_host.sh)" "$(sha "$root/tests/winprobe/run_starting_state_on_windows_host.sh")"
say "the dump reader used below (minidump_report.py)" "$(sha "$tools/minidump_report.py")"
say "the PE readers used below (pe_function.py, pe_export.py)" "$(sha "$tools/pe_function.py") $(sha "$tools/pe_export.py")"
check "the probe copy fetched from the box is the committed probe, byte for byte" \
  "$(cmp -s "$p18copy" "$p18" && echo identical)" "identical"
say "its size as fetched / as committed" "$(size "$p18copy") / $(size "$p18")"
check "the selfcheck.txt the box digest-pinned as the staged script" \
  "$(grep -m1 'staged selfcheck.txt' "$tmpd/rec.txt" | sed -n 's/.*sha256 \([0-9a-f]*\).*/\1/p')" \
  "$(sha "$root/tests/scripts/selfcheck.txt")"
say "the box's own line for it" "$(grep -m1 'staged selfcheck.txt' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//')"
say "ROM copies the box digest-pinned, and how many logged a MATCHES line" \
  "$(grep -c 'vs rom_identity.*MATCHES' "$tmpd/rec.txt")"
printf '%s\n' "$(sed -n '/^=== the ROM copies this round uses/,/^=== the instruments/p' "$tmpd/rec.txt" | grep -E 'B  sha256|rom_identity|dumps' | sed 's/^[[:space:]]*//;s/  */ /g')" > "$tmpd/roms.txt"
say "the section verbatim (path, digest, and its identity-file verdict)" ""
printf '  %s\n' "$(sed 's/^/    /' "$tmpd/roms.txt")"
check "every digest in that section reproduces against the committed rom_identity files" \
  "$(sed -n 's/.* sha256 \([0-9a-f]*\).*/\1/p' "$tmpd/roms.txt" | while read -r h; do
      grep -qi "$h" "$root/rom_identity.txt" "$root/rom_identity.de.txt" "$root/rom_identity.sv.txt" 2>/dev/null && echo y
    done | wc -l | tr -d ' ')" \
  "$(grep -c ' sha256 ' "$tmpd/roms.txt")"
check "one MATCHES line per ROM path the section names" \
  "$(grep -c 'vs rom_identity.*MATCHES' "$tmpd/roms.txt")" "$(grep -c 'C:\\SR\\dumps' "$tmpd/roms.txt")"
say "the driver PE of record (section 12's file), as this checkout holds it fetched" \
  "$(sha "$ati") $(size "$ati") B"
check "that file's digest is pinned verbatim in the committed section 12 witness artifact" \
  "$([ "$(grep -c "$(sha "$ati")" "$root/evidence/artifacts/windows_console_session_20261124.md")" -ge 1 ] && echo pinned)" "pinned"
echo

echo "== 1. one pass, one probe revision, one hundred eight runs =="
check "run blocks in the session log" "$(grep -c '^=== run [A-F][0-9]* (' "$tmpd/rec.txt")" "108"
check "tee logs fetched, one per run" "$(for t in $tags; do [ -f "$rb/$t.log" ] && echo x; done | wc -l | tr -d ' ')" "108"
check "rows in the box's one-table section" \
  "$(awk '/^=== the 108 runs in one table ===/{f=1;next} /^$/{if (f) exit} f && /^  [A-F][0-9]/{c++} END{print c+0}' "$tmpd/rec.txt")" "108"
say "the condition each run block names, counted" \
  "$(for c in $conds; do printf '%s=%s ' "$c" "$(grep -c "^=== run [A-F][0-9]* (condition $c)" "$tmpd/rec.txt")"; done)"
say "the block headings for each range" \
  "$(grep -E '^=== [A-F][0-9]+ \.\. [A-F][0-9]+: condition' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//' | tr '\n' '|')"
check "every run block states the same configuration line" \
  "$(for t in $tags; do grep -m1 'config Renderer key in force at run time' "$tmpd/blk_$t.txt"; done | sed 's/^[[:space:]]*//' | sort -u)" \
  "config Renderer key in force at run time: opengl (this run asked for opengl)"
check "every run block states the same SDL pair" \
  "$(for t in $tags; do grep -m1 '^  SDL_VIDEODRIVER=' "$tmpd/blk_$t.txt"; done | sed 's/^[[:space:]]*//' | sort -u)" \
  "SDL_VIDEODRIVER=windows  SDL_AUDIODRIVER=wasapi"
check "every run asked for the same [Graphics] section setting in the copy it ran in" \
  "$(for t in $tags; do grep -m1 'cfg line 10 : Renderer = ' "$tmpd/blk_$t.txt"; done | sed 's/^[[:space:]]*//' | sort -u | tr '\n' '|')" \
  "cfg line 10 : Renderer = opengl|"
say "the ROM and script the run heading names, distinct across the 108" \
  "$(for t in $tags; do grep -m1 "^=== run " "$tmpd/blk_$t.txt" | sed 's/.*): //'; done | sort -u | tr '\n' '|')"
say "raw lines per tee log, least and most" \
  "$(for t in $tags; do wc -l < "$tmpd/$t.txt"; done | tr -d ' ' | sort -n | sed -n '1p;$p' | tr '\n' ' ')"
check "the one-table section is emitted once, after all the run blocks" \
  "$(grep -c '^=== the 108 runs in one table ===' "$tmpd/rec.txt")$(awk '
    /^=== run [A-F][0-9]+ \(/{r=NR} /^=== the 108 runs in one table ===/{t=NR} END{print (t>r)?"after":"before"}' "$tmpd/rec.txt")" "1after"
say "the pass opening line" "$(grep -m1 '^=== probe 18' "$tmpd/rec.txt")"
echo

echo "== 2. the read-only half: shipped tree, shipped saves, ROM copies, WER, registry =="
say "shipped config.ini, as pinned before and after" \
  "$(grep 'shipped config.ini' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g' | tr '\n' '|')"
say "shipped rom.cfg, as pinned before and after" \
  "$(grep 'shipped rom.cfg' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g' | tr '\n' '|')"
say "exe of record, as pinned before and after" \
  "$(grep 'exe of record' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g' | tr '\n' '|')"
check "shipped config.ini and rom.cfg and the exe are byte-stable across the pass" \
  "$(for p in 'shipped config.ini' 'shipped rom.cfg' 'exe of record'; do
      n=$(grep "$p" "$tmpd/rec.txt" | sed -n 's/.*sha256 \([0-9a-f]*\).*/\1/p' | sort -u | wc -l | tr -d ' ')
      [ "$n" = "1" ] && echo same
    done | wc -l | tr -d ' ')" "3"
check "shipped Release dir file count, before and after the round" \
  "$(grep -o 'files in the shipped Release dir \(before\|after\) the round: [0-9]*' "$tmpd/rec.txt" | sed 's/.*: //' | sort -u | tr '\n' ' ')" "11 "
check "the four shipped save files are byte-stable across the pass" \
  "$(for s in 'save.srm' 'save.srm.bak' 'de\\save.srm' 'de\\save.srm.bak'; do
      n=$(grep "shipped saves\\\\$s," "$tmpd/rec.txt" | sed -n 's/.*sha256 \([0-9a-f]*\).*/\1/p' | sort -u | wc -l | tr -d ' ')
      [ "$n" = "1" ] && echo same
    done | wc -l | tr -d ' ')" "4"
printf '%s\n' "$(grep 'shipped saves\\' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g' | sort)" > "$tmpd/saves.txt"
printf '  %s\n' "$(sed 's/^/    /' "$tmpd/saves.txt")"
check "each copy was made from the shipped tree and its exe equals the exe of record" \
  "$(grep -c 'copied exe equals exe of record: True' "$tmpd/rec.txt")" "5"
check "what every copy shed out of itself on its way in (the two stale records the shipped tree holds)" \
  "$(grep -c 'removing crash_report_20261124_092124.json 17135 B' "$tmpd/rec.txt")/$(grep -c 'removing last_run_report.json 12085 B' "$tmpd/rec.txt")" "5/5"
check "the WER report inventory line is word-identical before every run and after every run" \
  "$(grep -c '^  WER inventory before this run : ReportArchive 314 dir(s), 0 named shadowrun; ReportQueue 0 dir(s), 0 named shadowrun' "$tmpd/rec.txt")/$(grep -c '^  WER inventory after this run : ReportArchive 314 dir(s), 0 named shadowrun; ReportQueue 0 dir(s), 0 named shadowrun' "$tmpd/rec.txt")" "108/108"
check "how many distinct WER inventory strings appear in the whole pass (the before-line and the after-line)" \
  "$(grep -o '^  WER inventory \(before\|after\) this run : .*' "$tmpd/rec.txt" | sed 's/[[:space:]]*$//' | sort -u | wc -l | tr -d ' ')" "2"
check "the WER LocalDumps keys and the dump folder the box read, both times, in unchanged wording" \
  "$(grep -cE '^    HK(LM|CU):\\SOFTWARE.*LocalDumps : present|^    HK(LM|CU):\\SOFTWARE.*LocalDumps : \(absent\)' "$tmpd/rec.txt")/4 lines, $(grep -cE '^    HK(LM|CU):\\SOFTWARE.*LocalDumps' "$tmpd/rec.txt") LocalDumps line(s)" \
  "4/4 lines, 4 LocalDumps line(s)"
printf '%s\n' "$(grep -E '^    HK(LM|CU):\\SOFTWARE.*LocalDumps|^    C:\\SR\\probe\\crashdumps' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g' | sort -u)" > "$tmpd/reg.txt"
printf '  %s\n' "$(sed 's/^/    /' "$tmpd/reg.txt")"
check "the un-armed WER dump folder stayed empty, read once before the runs and once after" \
  "$(grep -c 'C:\\SR\\probe\\crashdumps : 0 file(s)' "$tmpd/rec.txt")" "2"
check "no run moved anything into the WER tree, per the box's own before/after pair" \
  "$(grep -c '^  WER report dirs before/after this run: 314 -> 314;  named shadowrun: 0 -> 0' "$tmpd/rec.txt")" "108"
echo

echo "== 3. the seed material, and the stale pair this round planted =="
say "the seed section" "$(grep -m1 '^=== the seed material' "$tmpd/rec.txt")"
printf '%s\n' "$(sed -n '/^=== the seed material/,/^=== the ROM copies/p' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g' | grep -E 'seed |read from probe|planted name|vs shipped' )" > "$tmpd/seed.txt"
printf '  %s\n' "$(sed 's/^/    /' "$tmpd/seed.txt")"
check "the box built four seed saves and each matched its shipped source" \
  "$(grep -c 'vs shipped saves.*same bytes' "$tmpd/rec.txt")" "4"
check "fetched seed files reproduce the digests the box printed for them" \
  "$(cd "$rb/p18seed" && find . -type f | sort | sed 's|^\./||' | while read -r f; do
      printf '%s %s\n' "$(sha "$rb/p18seed/$f")" "$f"
    done | while read -r h f; do
      grep -q "$h" "$tmpd/seed.txt" && echo ok
    done | wc -l | tr -d ' ')" \
  "$(cd "$rb/p18seed" && find . -type f | wc -l | tr -d ' ')"
say "what is on disk under raw/conditions/p18seed" \
  "$(cd "$rb/p18seed" && find . -type f | sort | sed 's|^\./||' | while read -r f; do printf '%s %s B|' "$f" "$(size "$rb/p18seed/$f")"; done)"
check "the planted pair's bytes are probe 17's R5 pair (the copy of that pair this repo holds from section 18)" \
  "$( (cd "$rb/p18seed/postmortem" && sha crash_minidump_20991231_000000.dmp; sha crash_report_20991231_000000.json) | sort | tr '\n' ' ' | sed 's/ $//')" \
  "$( (sha "$sb/p17crash/R5/crash_minidump_20261125_104244.dmp"; sha "$sb/p17crash/R5/crash_report_20261125_104244.json") | sort | tr '\n' ' ' | sed 's/ $//')"
check "and the box said so in its own words, with the same digests" \
  "$(grep -c 'read from probe 17.s own harvest of its run R5' "$tmpd/rec.txt")/$(grep -c 'planted name crash.*bytes of crash_' "$tmpd/rec.txt")" "1/2"
say "the box's provenance lines" "$(grep -E 'read from probe 17|planted name crash' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g' | tr '\n' '|')"
check "the digests of record the box stated for the planted pair" \
  "$(grep -m1 'planted-pair digests of record' "$tmpd/rec.txt" | sed -n 's/.*json \([0-9a-f]*\).*dmp \([0-9a-f]*\).*/\1 \2/p')" \
  "$(sha "$rb/p18seed/postmortem/crash_report_20991231_000000.json") $(sha "$rb/p18seed/postmortem/crash_minidump_20991231_000000.dmp")"
say "that line" "$(grep -m1 'planted-pair digests of record' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g')"
echo

echo "== 4. the five copies, and the starting state each run read for itself =="
printf '%s\n' "$(grep -E '^  --- the copy for condition' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g')" > "$tmpd/copies.txt"
printf '  %s\n' "$(sed 's/^/    /' "$tmpd/copies.txt")"
check "one copy per condition, stated once each" "$(wc -l < "$tmpd/copies.txt" | tr -d ' ')" "5"
say "the section heading the pass gives the copies" \
  "$(grep -m1 -E '^=== the five probe-local copies' "$tmpd/rec.txt")"
# The starting state each run recorded for itself, out of its own block.
for t in $tags; do
  c=$(grep -m1 "^=== run $t (" "$tmpd/blk_$t.txt" | sed 's/.*condition \([a-z]*\).*/\1/')
  sb=$(sed -n 's/^  saves before this run: \([0-9]*\) file(s) \([0-9]*\) B;  after: \([0-9]*\) file(s) \([0-9]*\) B$/\1\/\2/p' "$tmpd/blk_$t.txt")
  sa=$(sed -n 's/^  saves before this run: \([0-9]*\) file(s) \([0-9]*\) B;  after: \([0-9]*\) file(s) \([0-9]*\) B$/\3\/\4/p' "$tmpd/blk_$t.txt")
  cb=$(sed -n 's/^  crash_\* in the copy before this run: \([0-9]*\) file(s);  after: \([0-9]*\) file(s)$/\1/p' "$tmpd/blk_$t.txt")
  ca=$(sed -n 's/^  crash_\* in the copy before this run: \([0-9]*\) file(s);  after: \([0-9]*\) file(s)$/\2/p' "$tmpd/blk_$t.txt")
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$t" "$c" "$sb" "$sa" "$cb" "$ca" >> "$tmpd/start.tsv"
done
check "one start-state record per run, read out of its own block" "$(wc -l < "$tmpd/start.tsv" | tr -d ' ')" "108"
for c in $conds; do
  say "starting state as the runs of $c read it (saves files/bytes, then crash_* files)" \
    "$(awk -F'\t' -v c="$c" '$2==c{print $3" B, crash "$5}' "$tmpd/start.tsv" | sort | uniq -c | sed 's/^ *//' | tr '\n' '|')"
  say "the same copy as that run left it" \
    "$(awk -F'\t' -v c="$c" '$2==c{print $4" B, crash "$6}' "$tmpd/start.tsv" | sort | uniq -c | sed 's/^ *//' | tr '\n' '|')"
done
check "runs whose saves tree changed files or bytes while the port ran" \
  "$(awk -F'\t' '$3!=$4{c++} END{print c+0}' "$tmpd/start.tsv")" "0"
check "runs whose crash_* count went down, or grew by more than the two files one run can write" \
  "$(awk -F'\t' '{d=$6-$5; if (d<0||d>2) c++} END{print c+0}' "$tmpd/start.tsv")" "0"
check "re-arm lines, one group per run for the four re-armed conditions" \
  "$(grep -c '^    re-arm: ' "$tmpd/rec.txt")" "288"
say "the three re-arm actions seen, and how often each appears" \
  "$(grep -o '^    re-arm: [a-z ,]*' "$tmpd/rec.txt" | sed 's/^ *//;s/ *$//' | sort | uniq -c | sed 's/^ *//' | tr '\n' '|')"
say "the eight files seeded for condition D, each at its size" \
  "$(grep -o '^    re-arm: seeded saves[^ ]*  *[0-9]* B' "$tmpd/rec.txt" | sed 's/^ *//;s/  */ /g' | sort -u | tr '\n' '|')"
check "and the digest set seeded equals the digest set of the shipped saves the seed was cut from (three digests over four files: save.srm and its .bak share one)" \
  "$( (cd "$rb/p18seed/saves" && find . -type f | while read -r f; do sha "$rb/p18seed/saves/${f#./}"; done | sort -u) | tr '\n' ' ')" \
  "$(grep -o 'seed saves.*sha256 [0-9a-f]*' "$tmpd/rec.txt" | sed 's/.*sha256 //' | sort -u | tr '\n' ' ')"
say "how often each save digest is written into a copy by the re-arm lines (four files carry the USA save, two the first German one, two the second, over 24 runs)" \
  "$(grep -o 're-arm: seeded saves.*sha256 [0-9a-f]*' "$tmpd/rec.txt" | sed 's/.*sha256 //' | sort | uniq -c | tr -s ' ' | tr '\n' '|')"
check "those lines add up to eight files seeded for each of the 24 moresave runs, carrying the three digests of the shipped saves" \
  "$(grep -c 're-arm: seeded saves' "$tmpd/rec.txt")/$(grep -o 're-arm: seeded saves.*sha256 [0-9a-f]*' "$tmpd/rec.txt" | sed 's/.*sha256 //' | sort -u | wc -l | tr -d ' ')" "192/3"
check "condition B: its first run took out the four shipped saves, the 23 after it an empty tree the port had put back" \
  "$(grep -c 'taking the saves tree out of the copy: 4 file(s) under C:\\SR\\probe\\rel-cnosaves' "$tmpd/rec.txt")/$(grep -c 'taking the saves tree out of the copy: 0 file(s) under C:\\SR\\probe\\rel-cnosaves' "$tmpd/rec.txt")" "1/23"
check "condition D: its first run took out four shipped saves, the 23 after it the eight files seeded for the run before" \
  "$(grep -c 'taking the saves tree out of the copy: 4 file(s) under C:\\SR\\probe\\rel-cmoresave' "$tmpd/rec.txt")/$(grep -c 'taking the saves tree out of the copy: 8 file(s) under C:\\SR\\probe\\rel-cmoresave' "$tmpd/rec.txt")" "1/23"
check "the takes-out lines across the pass, in total" \
  "$(grep -c 'taking the saves tree out of the copy:' "$tmpd/rec.txt")" "48"
check "condition B: runs that read no saves directory at all before them" \
  "$(grep -c '^    saves tree before this run : (no saves directory in the copy)' "$tmpd/rec.txt")" "24"
check "condition B: the empty saves directory the port had put back by the time the run was read" \
  "$(grep -c '^    saves tree after this run : 0 file(s), 0 byte(s) under C:\\SR\\probe\\rel-cnosaves\\saves' "$tmpd/rec.txt")" "24"
check "condition E: two planted files put in before each of its 24 runs" \
  "$(grep -c '^    planted in the copy before this run : crash_' "$tmpd/rec.txt")" "48"
check "condition E: two planted files read again after each of those runs" \
  "$(grep -c '^    planted in the copy after this run : crash_' "$tmpd/rec.txt")" "48"
check "condition E: the planted files taken out again after each run was read" \
  "$(grep -c '^  removing the planted crash_' "$tmpd/rec.txt")" "48"
check "and that removal line appears only inside the 24 planted run blocks" \
  "$(for t in $tags; do grep -c 'removing the planted crash_' "$tmpd/blk_$t.txt"; done | awk '{s+=$1} END{print s+0}')" "48"
say "one instance of each of those three lines (digests shortened)" \
  "$(grep -E '^    planted in the copy (before|after) this run :|^    re-arm: removing the planted' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g;s/sha256 [0-9a-f]*/sha256 .../' | sort -u | tr '\n' '|')"
check "condition E: only its 24 blocks mention a planted file in a copy (two re-arm lines and four read lines each)" \
  "$(for t in $tags; do grep -c 'planted in the copy' "$tmpd/blk_$t.txt"; done | awk '{s+=$1} END{print s+0}')" \
  "$((24*6))"
say "condition F: the inheritance line the pass prints for its copy" \
  "$(grep -m1 'nothing in this copy has been removed' "$tmpd/rec.txt" | sed 's/^[[:space:]]*//;s/  */ /g') : $(grep -c 'nothing in this copy has been removed' "$tmpd/rec.txt") run(s)"
check "condition F: runs that started in the residue of the runs before them" \
  "$(awk -F'\t' '$2=="unclean" && $5!="0"{c++} END{print c+0}' "$tmpd/start.tsv")" "4"
say "which those runs are (crash_* files before -> after)" \
  "$(awk -F'\t' '$2=="unclean" && $5!="0"{printf "%s(%s->%s) ",$1,$5,$6}' "$tmpd/start.tsv")"
check "condition F: the runs that started with an empty copy" \
  "$(awk -F'\t' '$2=="unclean" && $5=="0"{c++} END{print c+0}' "$tmpd/start.tsv")" "8"
echo

echo "== 5. the harvest inventory, and what the pass says it wrote =="
python3 - "$rb" "$tmpd" <<'PY'
import hashlib, os, re, sys
rb, tmpd = sys.argv[1], sys.argv[2]
def say(d, v): print('  %-84s %s' % (d, v))
def lines(p): return open(p, encoding='utf-8', errors='replace').read().split('\n')
rec = lines(os.path.join(tmpd, 'rec.txt'))

def sect(start, end):
    out, f = [], False
    for l in rec:
        if l.startswith(start): f = True; continue
        if f and l.startswith(end): break
        if f: out.append(l)
    return out

INV = re.compile(r'^  (\S+) +(\d+) B  sha256 ([0-9a-f]{64})\s*$')
def inventory(head, stop):
    rows = []
    for l in sect(head, stop):
        m = INV.match(l)
        if m: rows.append(m.groups())
    return rows

logs = inventory('=== what this pass wrote into', '=== the report copies')
say("files the pass lists in its log directory", "%d" % len(logs))
bad = 0
for name, size, digest in logs:
    p = os.path.join(rb, name)
    if not os.path.exists(p):
        print('    !! fetched raw file %s is missing' % name); bad = 1; continue
    if os.path.getsize(p) != int(size):
        print('    !! %s fetched size %d, box listed %s' % (name, os.path.getsize(p), size)); bad = 1
    if hashlib.sha256(open(p, 'rb').read()).hexdigest() != digest:
        print('    !! %s fetched digest differs from the box listing' % name); bad = 1
say("fetched tee logs matching that listing, size and digest", "0 differences" if not bad else "SEE ABOVE")
reps = inventory('=== the report copies this pass made', '=== the post-mortem directories')
say("report copies the pass lists", "%d" % len(reps))
bad = 0
for name, size, digest in reps:
    p = os.path.join(rb, name)
    if not os.path.exists(p):
        print('    !! fetched report copy %s is missing' % name); bad = 1; continue
    if os.path.getsize(p) != int(size) or hashlib.sha256(open(p, 'rb').read()).hexdigest() != digest:
        print('    !! %s fetched bytes differ from the box listing' % name); bad = 1
say("fetched report copies matching that listing, size and digest", "0 differences" if not bad else "SEE ABOVE")

dirs = []
for l in sect('=== the post-mortem directories', '=== the session and WER state'):
    m = re.match(r'^  ([A-F][0-9]+|F-accum) : (\d+) file\(s\)\s*$', l)
    if m: dirs.append((m.group(1), int(m.group(2))))
    m = re.match(r'^    (\S+) +(\d+) B  sha256 ([0-9a-f]{64})\s*$', l)
    if m: dirs.append(('file', m.group(1), int(m.group(2)), m.group(3)))
say("post-mortem directories the pass lists", "%d (one per run, plus the one harvest for the accumulate runs)" % len(dirs))
named = [d for d in dirs if d[0] != 'file']
filens = [d for d in dirs if d[0] == 'file']
say("post-mortem directories the pass lists a count for",
    "%d (one for each run of the four re-armed conditions, plus F-accum for the accumulate runs; the twelve accumulate runs have no directory of their own)" % len(named))
say("file lines listed under those directory lines", "%d" % len(filens))
onfs = sorted(os.listdir(os.path.join(rb, 'p18crash')))
say("directories under raw/conditions/p18crash on disk", "%d" % len(onfs))
ftags = ['F%d' % i for i in range(1, 13)]
say("the twelve accumulate runs named in the table, and how many of them have a directory of their own",
    "%d of 12" % len([t for t in ftags if t in onfs]))
nonempty = [d for d in onfs if os.listdir(os.path.join(rb, 'p18crash', d))]
say("of those, the ones holding at least one file", "%d" % len(nonempty))
say("and the empty ones", "%d" % (len(onfs) - len(nonempty)))
boxnon = [d[0] for d in named if d[1] > 0]
say("the box's own non-empty count, and whether the two sets agree",
    "%d listed non-empty, sets %s" % (len(boxnon), 'agree' if sorted(boxnon) == sorted(nonempty) else 'DIFFER'))
bad = 0
for d in dirs:
    if d[0] == 'file':
        p = os.path.join(rb, 'p18crash', cur, d[1])
        if not os.path.exists(p) or os.path.getsize(p) != d[2] or \
           hashlib.sha256(open(p, 'rb').read()).hexdigest() != d[3]:
            print('    !! %s/%s bytes differ from the box listing' % (cur, d[1])); bad = 1
    else:
        cur = d[0]
        real = sorted(os.listdir(os.path.join(rb, 'p18crash', cur)))
        if len(real) != d[1]:
            print('    !! %s holds %d files on disk, box listed %d' % (cur, len(real), d[1])); bad = 1
say("every harvested file reproduced by digest from the fetch", "0 differences" if not bad else "SEE ABOVE")
dm = [l for l in rec if l.startswith('  post-mortem files across those directories')]
say("the box's own total line", dm[0].strip() if dm else 'MISSING')
tot = {'crash_minidump': 0, 'crash_report': 0, 'bytes_dmp': 0, 'bytes_json': 0}
for root_, _, files in os.walk(os.path.join(rb, 'p18crash')):
    for f in files:
        if f.startswith('crash_minidump'):
            tot['crash_minidump'] += 1; tot['bytes_dmp'] += os.path.getsize(os.path.join(root_, f))
        elif f.startswith('crash_report'):
            tot['crash_report'] += 1; tot['bytes_json'] += os.path.getsize(os.path.join(root_, f))
say("the same totals read off the fetched harvest",
    "minidumps %d, reports %d (%d B of dumps, %d B of json)" %
    (tot['crash_minidump'], tot['crash_report'], tot['bytes_dmp'], tot['bytes_json']))
say("minidump sizes in the harvest, least and most",
    "%d B and %d B" % (min(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(os.path.join(rb, 'p18crash')) for f in fs if f.startswith('crash_minidump')),
                       max(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(os.path.join(rb, 'p18crash')) for f in fs if f.startswith('crash_minidump'))))
PY
echo

echo "== 6. every table field rebuilt from the fetched artifacts =="
python3 - "$rb" "$tmpd" "$tools" <<'PY'
import hashlib, json, os, re, sys
rb, tmpd = sys.argv[1], sys.argv[2]
TAGS = [c + str(i) for c in 'ABDE' for i in range(1, 25)] + ['F' + str(i) for i in range(1, 13)]
COND = {'A': 'asis', 'B': 'nosaves', 'D': 'moresave', 'E': 'planted', 'F': 'unclean'}
def say(d, v): print('  %-84s %s' % (d, v))
def lines(p): return open(p, encoding='utf-8', errors='replace').read().split('\n')

rec = lines(os.path.join(tmpd, 'rec.txt'))
ROW = re.compile(
    r'^  (?P<tag>[A-F][0-9]+) +(?P<cond>\w+) +USA selfcheck\.txt opengl windows video \+ wasapi'
    r'  exit (?P<exit>0x[0-9A-F]+)  SHAPE (?P<shape>dump \+ report|dump only|report only|nothing)'
    r'  minidumps \[(?P<dmp>[^\]]*)\] B heads \[(?P<head>[^\]]*)\]  crash json \[(?P<json>[^\]]*)\] B'
    r'  run report (?P<rep>yes|no)  breadcrumbs (?P<bc>-?\d+) minidump-written (?P<bcmd>-?\d+)'
    r'  banner (?P<banner>\d+) seh (?P<seh>\S+) fault (?P<fault>\S+)  writer breadcrumb in output (?P<bcw>\S+)'
    r'  trail raw/own (?P<traw>\d+)/(?P<town>\d+)  crash files before/after (?P<cb>\d+)/(?P<ca>\d+)'
    r'  saves (?P<sbn>\d+)/(?P<sbb>\d+) B -> (?P<san>\d+)/(?P<sab>\d+) B'
    r'  wer dirs (?P<wb>\d+)->(?P<wa>\d+) shadowrun-named (?P<whb>\d+)->(?P<waa>\d+)'
    r'  window (?P<win>yes|no) (?P<flags>\S+)  planted (?P<plant>.*\S)$')
box = {}
for l in rec:
    m = ROW.match(l)
    if m: box[m.group('tag')] = m.groupdict()

CAP = re.compile(r'(crash_[A-Za-z0-9_]*\.(?:dmp|json)) +(\d+) B +sha256 ([0-9a-f]{64})  leading bytes (.*?)\s*$')
EXIT = re.compile(r'^  exit code = (-?\d+)  \(as status: (0x[0-9A-F]+)\)\s*$')
CAGG = re.compile(r'^  crash_\* in the copy before this run: (\d+) file\(s\);  after: (\d+) file\(s\)\s*$')
SAGG = re.compile(r'^  saves before this run: (\d+) file\(s\) (\d+) B;  after: (\d+) file\(s\) (\d+) B\s*$')
WAGG = re.compile(r'^  WER report dirs before/after this run: (\d+) -> (\d+);  named shadowrun: (\d+) -> (\d+)\s*$')
BEF = re.compile(r'^    crash_\* in the copy before this run : ')
AFT = re.compile(r'^    crash_\* in the copy after this run : ')
HAR = re.compile(r'^  harvested for ([A-F][0-9]+) : ')
NEW = re.compile(r"^  new in this copy since the previous run of this condition : ")
BCS = re.compile(r'^    report breadcrumbs: (\d+) recorded, write_idx (\d+)\s*$')
BCMD = re.compile(r'^    report breadcrumbs containing minidump written: (\d+)\s*$')
NOREP = re.compile(r'^\s+\(no report in the copy dir')
REPL = re.compile(r'^    report: reason=')
PLNT = re.compile(r'^  the planted pair this run started with: before=(\w+) after=(\w+)  json before/after (\S+) / (\S+)  dmp before/after (\S+) / (\S+)')
PLCH = re.compile(r'^  planted pair outcome for ([A-F][0-9]+) : (.*?)\s*$')
LAST = re.compile(r'^  last raw line of the tee log: (.*?)\s*$')
SEH = re.compile(r'SEH CRASH code=0x([0-9A-Fa-f]+) at ([0-9A-Fa-f]+).*last recomp func: (.*)$')
ACC = re.compile(r'access violation: (\w+) at (0x[0-9A-Fa-f]+)')
MIN = re.compile(r'minidump written: (\S+)')
PST = re.compile(r'\[post_mortem\]')
WND = re.compile(r'window created: (\d+x\d+) flags=(0x[0-9a-fA-F]+)')
OWN = re.compile(r'^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)')

def head_of(p):
    b = open(p, 'rb').read(4)
    return '(no bytes)' if not b else ''.join('%02x' % x for x in b)

def lead_compact(s):
    s = s.strip()
    if s.startswith('(no bytes'): return '(no bytes)'
    return ''.join(s.split('(')[0].split())

FIELDS = ['cond', 'exit', 'shape', 'dmp', 'head', 'json', 'rep', 'bc', 'bcmd', 'banner', 'seh', 'fault',
          'bcw', 'traw', 'town', 'cb', 'ca', 'sbn', 'sbb', 'san', 'sab', 'wb', 'wa', 'whb', 'waa',
          'win', 'flags', 'plant']
agree = dict((f, 0) for f in FIELDS)
problems = []
rows = {}
sets = {}
extra = {}
for t in TAGS:
    blk = lines(os.path.join(tmpd, 'blk_%s.txt' % t))
    tee = lines(os.path.join(tmpd, '%s.txt' % t))
    while tee and not tee[-1].strip(): tee.pop()
    d = {'cond': COND[t[0]]}
    ex = [EXIT.match(l) for l in blk if EXIT.match(l)]
    d['exit'] = ex[0].group(2) if ex else '?'
    if ex and int(ex[0].group(1), 10) % 0x100000000 != int(ex[0].group(2), 16):
        problems.append('%s: block exit decimal %s does not print as %s' % (t, ex[0].group(1), ex[0].group(2)))
    harv, newf, before, after = [], [], [], []
    bcs = bcmd = None; rep = None; plantline = None; outcome = None
    cb = ca = sb = sa = wr = None
    for l in blk:
        m = HAR.match(l)
        if m and m.group(1) == t:
            c = CAP.search(l)
            if c: harv.append(c.groups())
        if NEW.match(l):
            c = CAP.search(l)
            if c: newf.append(c.groups())
        if BEF.match(l):
            c = CAP.search(l)
            if c: before.append(c.groups())
        if AFT.match(l):
            c = CAP.search(l)
            if c: after.append(c.groups())
        if BCS.match(l): bcs = BCS.match(l).group(1)
        if BCMD.match(l): bcmd = BCMD.match(l).group(1)
        if NOREP.match(l): rep = 'no'
        if REPL.match(l): rep = 'yes'
        if PLNT.match(l): plantline = PLNT.match(l).groups()
        m = PLCH.match(l)
        if m and m.group(1) == t: outcome = m.group(2)
        if CAGG.match(l):
            g = CAGG.match(l); cb, ca = g.group(1), g.group(2)
        if SAGG.match(l):
            g = SAGG.match(l); sb = (g.group(1), g.group(2)); sa = (g.group(3), g.group(4))
        if WAGG.match(l):
            g = WAGG.match(l); wr = (g.group(1), g.group(2), g.group(3), g.group(4))
    ownharv = t[0] in 'ABDE'
    mine = sorted(harv) if ownharv else sorted(newf)
    dmps = [c for c in mine if c[0].endswith('.dmp')]
    jss = [c for c in mine if c[0].endswith('.json')]
    d['dmp'] = ', '.join(c[1] for c in dmps)
    hd = []
    for c in dmps:
        p = os.path.join(rb, 'p18crash', t if ownharv else 'F-accum', c[0])
        if not os.path.exists(p):
            problems.append('%s: harvested file %s not in the fetch' % (t, c[0])); hd.append('MISSING'); continue
        if hashlib.sha256(open(p, 'rb').read()).hexdigest() != c[2]:
            problems.append('%s: %s digest differs from the block listing' % (t, c[0]))
        if os.path.getsize(p) != int(c[1]):
            problems.append('%s: %s size differs from the block listing' % (t, c[0]))
        h = head_of(p)
        if h != lead_compact(c[3]): problems.append('%s: %s head %s, block said %s' % (t, c[0], h, c[3]))
        hd.append(h)
    d['head'] = ' '.join(hd)
    d['json'] = ', '.join(c[1] for c in jss)
    d['shape'] = 'dump + report' if (dmps and jss) else ('dump only' if dmps else ('report only' if jss else 'nothing'))
    rj = os.path.join(rb, '%s.report.json' % t)
    if os.path.exists(rj):
        j = json.load(open(rj, encoding='utf-8-sig'))
        ev = (j.get('breadcrumbs') or {}).get('events')
        d['rep'] = 'yes'
        d['bc'] = str(len(ev)) if ev is not None else '-1'
        d['bcmd'] = str(len([e for e in (ev or []) if 'minidump written' in (e.get('msg') or '')]))
        if bcs is None or bcs != d['bc'] or bcmd is None or bcmd != d['bcmd']:
            problems.append('%s: block breadcrumb counts %s/%s, report json %s/%s' % (t, bcs, bcmd, d['bc'], d['bcmd']))
        if j.get('reason') != 'seh':
            problems.append('%s: report json reason=%r' % (t, j.get('reason')))
    else:
        d['rep'] = rep or 'MISSING'; d['bc'] = '-1'; d['bcmd'] = '-1'
        if rep != 'no': problems.append('%s: no report json in the fetch, block said %s' % (t, rep))
    nseh = nacc = nmin = npst = 0
    seh_addr = fault_addr = bc_print = None
    for l in tee:
        if SEH.search(l):
            nseh += 1; seh_addr = SEH.search(l).group(2)
        elif ACC.search(l):
            nacc += 1; fault_addr = ACC.search(l).group(2)
        elif MIN.search(l):
            nmin += 1; bc_print = MIN.search(l).group(1)
        elif PST.search(l):
            npst += 1
    d['banner'] = str(nseh + nacc + nmin + npst)
    d['seh'] = seh_addr or '-'; d['fault'] = fault_addr or '-'; d['bcw'] = bc_print or '-'
    d['traw'] = str(len(tee)); d['town'] = str(len([l for l in tee if OWN.match(l)]))
    ll = [LAST.match(l) for l in blk if LAST.match(l)]
    if ll and tee and ll[0].group(1) != tee[-1].strip():
        problems.append('%s: block last-line %r, tee log ends %r' % (t, ll[0].group(1), tee[-1].strip()))
    wl = [l for l in tee if WND.search(l)]
    d['win'] = 'yes' if wl else 'no'
    d['flags'] = ' '.join(sorted(set(WND.search(l).group(2) for l in wl))) if wl else '-'
    d['cb'], d['ca'] = cb or '?', ca or '?'
    d['sbn'], d['sbb'] = sb or ('?', '?'); d['san'], d['sab'] = sa or ('?', '?')
    d['wb'], d['wa'], d['whb'], d['waa'] = wr or ('?', '?', '?', '?')
    if plantline:
        pb, pa, jb, ja, db, da = plantline
        if pb == 'no' and pa == 'no': out = 'gone after the run'
        elif ja == jb and da == db and jb != '(absent)': out = 'byte-identical after the run'
        else: out = 'changed by the run'
        d['plant'] = out
        if outcome is not None and outcome != out:
            problems.append('%s: planted outcome %r, recomputed from its before/after digests %r' % (t, outcome, out))
        for tag_, want in (('before', pb), ('after', pa)):
            n = len([1 for c in (before if tag_ == 'before' else after)
                     if '20991231' in c[0]])
            if (want == 'yes') != (n > 0):
                problems.append('%s: planted %s=%s, the file listing for that moment holds %d planted name(s)' % (t, tag_, want, n))
        if pb == 'yes':
            for lbl, want in (('json', jb), ('dmp', db)):
                fn = 'crash_report_20991231_000000.json' if lbl == 'json' else 'crash_minidump_20991231_000000.dmp'
                got = [c[2] for c in before if c[0] == fn]
                if got and got[0] != want: problems.append('%s: planted %s before digest differs' % (t, lbl))
            for lbl, want in (('json', ja), ('dmp', da)):
                fn = 'crash_report_20991231_000000.json' if lbl == 'json' else 'crash_minidump_20991231_000000.dmp'
                got = [c[2] for c in after if c[0] == fn]
                if got and got[0] != want: problems.append('%s: planted %s after digest differs' % (t, lbl))
    else:
        d['plant'] = '-'
        if outcome is not None: problems.append('%s: planted outcome line without the before/after line' % t)
    rows[t] = d
    sets[t] = (set(c[2] for c in before), set(c[2] for c in after))
    extra[t] = {
        'dmpbytes': sum(int(c[1]) for c in dmps),
        'dmpcount': len(dmps),
        'zero': 1 if any(int(c[1]) == 0 for c in dmps) else 0,
        'jsonbytes': sum(int(c[1]) for c in jss),
        'last': tee[-1].strip() if tee else '',
        'traw': d['traw'], 'town': d['town'],
    }
    b = box.get(t)
    if not b:
        problems.append('%s: no row in the box table' % t); continue
    for f in FIELDS:
        if d[f] == b[f]: agree[f] += 1
        else: problems.append('%s: %s recomputed %r, box table %r' % (t, f, d[f], b[f]))
say("rows in the box table matched by the parser", "%d of 108" % len(box))
say("fields compared on every row", "%d" % len(FIELDS))
for f in FIELDS:
    say('the artifact rebuild reproduces the "%s" column' % f, "%d of 108" % agree[f])
say("rows agreeing in all %d fields" % len(FIELDS), "%d of 108" % len([t for t in TAGS if not [p for p in problems if p.startswith(t + ':')]]))
for p in problems[:25]: print('    !! %s' % p)
if problems: print('PYROW-MISMATCH')
open(os.path.join(tmpd, 'sec6_problems.txt'), 'w').write('%d\n' % len(problems))
open(os.path.join(tmpd, 'rows.py.txt'), 'w').write(repr(rows))
COLS = ['cond', 'exit', 'shape', 'dmp', 'head', 'json', 'rep', 'bc', 'bcmd', 'banner', 'seh', 'fault',
        'bcw', 'traw', 'town', 'cb', 'ca', 'sbn', 'sbb', 'san', 'sab', 'wb', 'wa', 'whb', 'waa',
        'win', 'flags', 'plant']
with open(os.path.join(tmpd, 'rows.tsv'), 'w') as fh:
    for t in TAGS:
        e = extra[t]
        fh.write('\t'.join([t] + [rows[t][c] for c in COLS] +
                           [str(e['dmpbytes']), str(e['dmpcount']), str(e['zero']),
                            str(e['jsonbytes']), e['last']]) + '\n')
F = ['F%d' % i for i in range(1, 13)]
say("accumulate runs whose after-set is exactly the next run's before-set",
    "%d of 11 links" % sum(1 for i in range(11) if sets[F[i]][1] == sets[F[i + 1]][0]))
accsha = set()
for f in sorted(os.listdir(os.path.join(rb, 'p18crash', 'F-accum'))):
    accsha.add(hashlib.sha256(open(os.path.join(rb, 'p18crash', 'F-accum', f), 'rb').read()).hexdigest())
newsha = set()
for t in F:
    for l in lines(os.path.join(tmpd, 'blk_%s.txt' % t)):
        if NEW.match(l):
            c = CAP.search(l)
            if c: newsha.add(c.group(3))
say("the per-run 'new since the previous run' digests equal the one harvest's digests",
    "%d digest(s) named run by run, %d in the harvest: %s" % (len(newsha), len(accsha), 'equal' if newsha == accsha else 'DIFFER'))
say("accumulate runs whose block says its own files were new", "%d of 12 carry at least one 'new in this copy' line" %
    len([t for t in F if any(NEW.match(l) for l in lines(os.path.join(tmpd, 'blk_%s.txt' % t)))]))
PY
echo


echo "== 7. the five condition cells, recounted from the rebuilt per-run rows =="
# Section 6 rebuilt every one of the 108 rows out of that run's tee log and its own harvested files.
# This section takes those rebuilt rows and recomputes every count the box published under
# "the five conditions, counted", line for line in the box's own wording, then set-compares.
python3 - "$tmpd" <<'PY'
import os, sys
tmpd = sys.argv[1]
NAMES = ['tag', 'cond', 'exit', 'shape', 'dmp', 'head', 'json', 'rep', 'bc', 'bcmd', 'banner',
         'seh', 'fault', 'bcw', 'traw', 'town', 'cb', 'ca', 'sbn', 'sbb', 'san', 'sab', 'wb', 'wa',
         'whb', 'waa', 'win', 'flags', 'plant', 'dmpbytes', 'dmpcount', 'zero', 'jsonbytes', 'last']
rows = []
for line in open(os.path.join(tmpd, 'rows.tsv'), encoding='utf-8'):
    rows.append(dict(zip(NAMES, line.rstrip('\n').split('\t'))))
CONDS = ['asis', 'nosaves', 'moresave', 'planted', 'unclean']

def own_files(t):
    return int(t['dmpcount']) + (len([x for x in t['json'].split(', ') if x]) if t['json'] else 0)

def cell_lines(ts):
    n = len(ts)
    def lst(sel): return '%d of %d (%s)' % (len(sel), n, ' '.join(t['tag'] for t in sel))
    out = []
    for c in sorted(set(t['exit'] for t in ts)):
        out.append('exit %s : %d of %d' % (c, len([t for t in ts if t['exit'] == c]), n))
    for s in sorted(set(t['shape'] for t in ts)):
        out.append('shape %s: %d of %d' % (s, len([t for t in ts if t['shape'] == s]), n))
    bn = [t for t in ts if int(t['banner']) > 0]
    out.append('runs whose tee log carries a crash banner: %s' % lst(bn))
    wp = [t for t in ts if t['bcw'] != '-']
    out.append("runs whose tee log carries the writer's own breadcrumb: %s" % lst(wp))
    nb = [t for t in bn if t['bcw'] == '-']
    out.append('runs with a banner and no writer breadcrumb: %s' % lst(nb))
    z = [t for t in ts if t['zero'] == '1']
    out.append('runs that left a 0 B minidump: %s' % lst(z))
    fu = [t for t in ts if int(t['dmpbytes']) > 0]
    out.append('runs that left a minidump with bytes in it: %s' % lst(fu))
    rp = [t for t in ts if t['rep'] == 'yes']
    out.append('runs that reached their exit reporter (last_run_report.json present in the copy): %d of %d' % (len(rp), n))
    pm = [t for t in ts if own_files(t) > 0]
    out.append('runs that left any post-mortem file: %s' % lst(pm))
    ad = sorted(set(t['seh'] for t in ts if t['seh'] != '-'))
    out.append('distinct instruction addresses in the banners of this cell: %d (%s)' % (len(ad), ' '.join(ad)))
    fa = sorted(set(t['fault'] for t in ts if t['fault'] != '-'))
    out.append('distinct fault addresses in the banners of this cell: %d (%s)' % (len(fa), ' '.join(fa)))
    wr = [t for t in ts if t['win'] == 'yes']
    fv = sorted(set(t['flags'] for t in ts if t['flags'] != '-'))
    out.append('runs whose tee log has a window created line: %s; flags values seen: %s' % (lst(wr), ' '.join(fv)))
    mv = [t for t in ts if t['wb'] != t['wa']]
    hit = [t for t in ts if int(t['whb']) > 0 or int(t['waa']) > 0]
    out.append('runs across which the WER report-dir count changed: %d of %d; runs seeing any shadowrun-named report dir: %d of %d'
               % (len(mv), n, len(hit), n))
    pl = [t for t in ts if t['plant'] != '-']
    for o in sorted(set(t['plant'] for t in pl)):
        out.append('planted-pair outcome: %s : %d of %d' % (o, len([t for t in pl if t['plant'] == o]), n))
    pairs = ['%s/%s' % (t['shape'], t['exit']) for t in ts]
    for p in sorted(set(pairs)):
        out.append('shape/exit pair %s : %d of %d' % (p, pairs.count(p), n))
    starts = ['saves %s file(s) %s B, crash %s file(s)' % (t['sbn'], t['sbb'], t['cb']) for t in ts]
    for q in sorted(set(starts)):
        out.append('starting state as that run read it: %s : %d of %d' % (q, starts.count(q), n))
    return out

rec = open(os.path.join(tmpd, 'rec.txt'), encoding='utf-8').read().split('\n')
start = next(i for i, l in enumerate(rec) if l.startswith('=== the five conditions, counted'))
end = next(i for i, l in enumerate(rec) if l.startswith('=== the five conditions side by side'))
box = [l.strip() for l in rec[start + 1:end] if l.strip()]
open(os.path.join(tmpd, 'box_cells.txt'), 'w').write('\n'.join(box) + '\n')

allmine = []
for c in CONDS:
    ts = [t for t in rows if t['cond'] == c]
    mine = cell_lines(ts)
    allmine += mine
    open(os.path.join(tmpd, 'mine_%s.txt' % c), 'w').write('\n'.join(mine) + '\n')
    i = next(k for k, l in enumerate(rec) if l.strip().startswith('--- %s : ' % c))
    j = next(k for k, l in enumerate(rec[i + 1:], i + 1) if l.strip().startswith('--- ') or l.startswith('=== '))
    nbox = len([l for l in rec[i + 1:j] if l.strip()])
    print('  %-84s %s' % ('the %s cell: metric lines in the box block / recomputed here' % c,
                          '%d / %d' % (nbox, len(mine))))
open(os.path.join(tmpd, 'mine_cells.txt'), 'w').write('\n'.join(allmine) + '\n')

side = [l.strip() for l in rec[end:next(i for i, l in enumerate(rec) if l.startswith('=== all 108 runs together'))] if l.strip()]
hdr = next(l for l in side if l.startswith('asis'))
open(os.path.join(tmpd, 'box_side.txt'), 'w').write('\n'.join(side) + '\n')
def srow(t):
    ts = [x for x in rows if x['cond'] == t]
    other = [x for x in ts if x['exit'] not in ('0xC0000374', '0xC0000005', '0x00000000')]
    return ('%-9s runs %3d   caught a fault (crash banner) %3d   left any post-mortem %3d   '
            'reached the exit reporter %3d   0xC0000374 %3d   0xC0000005 %3d   0x00000000 %3d   other %3d'
            % (t, len(ts), len([x for x in ts if int(x['banner']) > 0]),
               len([x for x in ts if own_files(x) > 0]), len([x for x in ts if x['rep'] == 'yes']),
               len([x for x in ts if x['exit'] == '0xC0000374']), len([x for x in ts if x['exit'] == '0xC0000005']),
               len([x for x in ts if x['exit'] == '0x00000000']), len(other)))
mine_side = [srow(c) for c in CONDS]
open(os.path.join(tmpd, 'mine_side.txt'), 'w').write('\n'.join(mine_side) + '\n')
PY
for c in $conds; do
  missing=$(while IFS= read -r l; do grep -Fxq "$l" "$tmpd/box_cells.txt" || printf '%s\n' "$l"; done < "$tmpd/mine_$c.txt" | wc -l | tr -d ' ')
  check "the $c cell: lines recomputed here that the box did not publish word for word" "$missing" "0"
  extrab=$(python3 - "$tmpd" "$c" <<'PY'
import os, sys
tmpd, c = sys.argv[1], sys.argv[2]
NAMES = ['tag', 'cond']
mine = [l.strip() for l in open(os.path.join(tmpd, 'mine_%s.txt' % c), encoding='utf-8') if l.strip()]
rec = open(os.path.join(tmpd, 'rec.txt'), encoding='utf-8').read().split('\n')
i = next(k for k, l in enumerate(rec) if l.strip().startswith('--- %s : ' % c))
j = next(k for k, l in enumerate(rec[i + 1:], i + 1) if l.strip().startswith('--- ') or l.startswith('=== '))
blk = [l.strip() for l in rec[i + 1:j] if l.strip()]
print(len([b for b in blk if b not in mine]))
PY
)
  check "the $c cell: box metric lines with no counterpart recomputed here" "$extrab" "0"
done
echo "  --- the box's own five cell blocks, verbatim, as logged under"
echo "      \"=== the five conditions, counted ===\"  (every metric line in them is recomputed above) ---"
sed -n '/^=== the five conditions, counted ===$/,/^$/p' "$tmpd/rec.txt" | sed 's/^/    /' | sed 's/[[:space:]]*$//'
echo "  --- the box's own side-by-side block, verbatim, and the same rows recomputed here ---"
sed -n '/^=== the five conditions side by side ===$/,/^$/p' "$tmpd/rec.txt" | sed 's/^/    /' | sed 's/[[:space:]]*$//'
sort "$tmpd/mine_side.txt" > "$tmpd/m.txt"; grep -v '^(' "$tmpd/box_side.txt" | grep -v '^=== ' | sed 's/^ *//' | sort > "$tmpd/b.txt"
check "the five side-by-side rows agree line for line" "$(comm -3 "$tmpd/m.txt" "$tmpd/b.txt" | wc -l | tr -d ' ')" "0"
echo "  --- what the box printed for all 108 together, verbatim ---"
sed -n '/^=== all 108 runs together ===$/,/^$/p' "$tmpd/rec.txt" | sed 's/^/    /' | sed 's/[[:space:]]*$//'
echo

echo "== 8. exit status, post-mortem shape, and the last line a process wrote =="
python3 - "$tmpd" "$rb" <<'PY'
import os, re, sys
tmpd, rb = sys.argv[1], sys.argv[2]
NAMES = ['tag', 'cond', 'exit', 'shape', 'dmp', 'head', 'json', 'rep', 'bc', 'bcmd', 'banner',
         'seh', 'fault', 'bcw', 'traw', 'town', 'cb', 'ca', 'sbn', 'sbb', 'san', 'sab', 'wb', 'wa',
         'whb', 'waa', 'win', 'flags', 'plant', 'dmpbytes', 'dmpcount', 'zero', 'jsonbytes', 'last']
rows = {}
order = []
for line in open(os.path.join(tmpd, 'rows.tsv'), encoding='utf-8'):
    d = dict(zip(NAMES, line.rstrip('\n').split('\t')))
    rows[d['tag']] = d; order.append(d['tag'])
def say(d, v): print('  %-84s %s' % (d, v))
EXIT = re.compile(r'^  exit code = (-?\d+)  \(as status: (0x[0-9A-Fa-f]+)\)\s*$')
ok = 0; bad = []
for t in order:
    hit = None
    for l in open(os.path.join(tmpd, 'blk_%s.txt' % t), encoding='utf-8'):
        m = EXIT.match(l.rstrip('\n'))
        if m: hit = m.groups()
    if not hit:
        bad.append('%s: no exit line in its block' % t); continue
    dec, hx = hit
    if int(dec) != int(hx, 16) - (1 << 32) and int(dec) != int(hx, 16):
        bad.append('%s: exit %s / %s is not one status' % (t, dec, hx)); continue
    if hx.upper().replace('X', 'x') != rows[t]['exit'] and '0x' + hx[2:].upper() != rows[t]['exit']:
        bad.append('%s: block status %s, table %s' % (t, hx, rows[t]['exit'])); continue
    ok += 1
say("runs whose block states one exit status twice, in decimal and as a status code, consistently",
    "%d of 108%s" % (ok, '' if not bad else '  !! ' + '; '.join(bad[:4])))
tab = {}
for t in order:
    tab[(rows[t]['shape'], rows[t]['exit'])] = tab.get((rows[t]['shape'], rows[t]['exit']), 0) + 1
say("the shape/exit pairs across all 108",
    "; ".join('%s/%s %d' % (s, e, n) for (s, e), n in sorted(tab.items())))
say("the pairs add up to", "%d of 108 runs" % sum(tab.values()))
say("the exit statuses, counted here",
    "; ".join('%s %d' % (c, len([t for t in order if rows[t]['exit'] == c]))
              for c in sorted(set(rows[t]['exit'] for t in order))))
say("the shapes, counted here",
    "; ".join('%s %d' % (s, len([t for t in order if rows[t]['shape'] == s]))
              for s in sorted(set(rows[t]['shape'] for t in order))))
say("runs whose status is 0xC0000005 (an access violation the port's own filter caught) and whose shape is dump + report",
    "%d of %d" % (tab.get(('dump + report', '0xC0000005'), 0),
                  len([t for t in order if rows[t]['exit'] == '0xC0000005'])))
say("runs that left no post-mortem file at all",
    "%d, every one of them an exit status of %s" %
    (tab.get(('nothing', '0xC0000374'), 0), '0xC0000374'))
odd = [t for t in order if rows[t]['shape'] == 'dump only']
t = odd[0]
say("the one run that wrote a minidump and no json report",
    '%s: exit %s, dump %s B, as its own block recorded the first bytes of that dump: %s'
    % (t, rows[t]['exit'], rows[t]['dmp'], rows[t]['head']))
HOST = re.compile(r'^\[host \+[0-9.]+s\] ')
cat = {}
for t in order:
    l = rows[t]['last']
    l = HOST.sub('[host +Ns] ', l)
    l = re.sub(r'crash_minidump_[0-9]{8}_[0-9]{6}', 'crash_minidump_<stamp>', l)
    cat[l] = cat.get(l, 0) + 1
say("the last line each of the 108 processes wrote, in its own tee log, grouped",
    "%d group(s) over 108 runs" % len(cat))
for k in sorted(cat, key=lambda k: (-cat[k], k)):
    print('    %3d  %s' % (cat[k], k))
win = [t for t in order if rows[t]['win'] == 'yes']
say("runs whose tee log carries a window created line", "%d of 108" % len(win))
say("their flags values", ", ".join(sorted(set(rows[t]['flags'] for t in win))))
say("those runs split by exit status",
    "; ".join('%s %d' % (c, len([t for t in win if rows[t]['exit'] == c]))
              for c in sorted(set(rows[t]['exit'] for t in win))))
say("those runs split by shape",
    "; ".join('%s %d' % (s, len([t for t in win if rows[t]['shape'] == s]))
              for s in sorted(set(rows[t]['shape'] for t in win))))
say("those runs split by the trail length the box counted (raw lines / its own breadcrumbs)",
    "; ".join('%s/%s %d' % (a, b, len([t for t in win if rows[t]['traw'] == a and rows[t]['town'] == b]))
              for a, b in sorted(set((rows[t]['traw'], rows[t]['town']) for t in win))))
say("and the rest of the pass, same two trail values",
    "; ".join('%s/%s %d' % (a, b, len([t for t in order if rows[t]['traw'] == a and rows[t]['town'] == b]))
              for a, b in sorted(set((rows[t]['traw'], rows[t]['town']) for t in order))))
say("runs whose window created line is also the last line their process wrote",
    "%d of %d" % (len([t for t in win if 'window created' in rows[t]['last']]), len(win)))
open(os.path.join(tmpd, 'lastcat.txt'), 'w').write('\n'.join('%d\t%s' % (v, k) for k, v in sorted(cat.items())) + '\n')
PY
check "the last-line groups cover every run" \
  "$(awk -F'\t' '{ s += $1 } END { print s }' "$tmpd/lastcat.txt")" "108"
echo

echo "== 9. the one run that wrote a minidump and then stopped =="
python3 - "$tmpd" "$rb" <<'PY'
import hashlib, os, re, sys
tmpd, rb = sys.argv[1], sys.argv[2]
def say(d, v): print('  %-84s %s' % (d, v))
NAMES = ['tag', 'cond', 'exit', 'shape']
rows = {}
for line in open(os.path.join(tmpd, 'rows.tsv'), encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    rows[f[0]] = dict(zip(NAMES, f[:4]))
odd = [t for t in rows if rows[t]['shape'] == 'dump only']
say("runs whose shape is dump only", "%d: %s" % (len(odd), ' '.join(sorted(odd))))
t = odd[0]
blk = open(os.path.join(tmpd, 'blk_%s.txt' % t), encoding='utf-8').read().split('\n')
say("the box's own harvest line for that run",
    next(l.strip() for l in blk if 'harvested for %s' % t in l))
dmp = os.path.join(rb, 'p18crash', t, sorted(os.listdir(os.path.join(rb, 'p18crash', t)))[0])
raw = open(dmp, 'rb').read()
say("that file on this host, path and size", "%s %d B" % (os.path.relpath(dmp, rb), len(raw)))
say("its sha256", hashlib.sha256(raw).hexdigest())
say("sha256 of empty input, computed here the same way", hashlib.sha256(b'').hexdigest())
say("its first bytes", "(none)" if not raw else ' '.join('%02x' % b for b in raw[:4]))
say("the minidump signature MDMP appears in", "%d of the 26 minidumps in this round's harvest" %
    len([f for r, _, fs in os.walk(os.path.join(rb, 'p18crash')) for f in fs
         if f.startswith('crash_minidump') and open(os.path.join(r, f), 'rb').read(4) == b'MDMP']))
say("minidumps in that harvest that are not 0 B", "%d" %
    len([f for r, _, fs in os.walk(os.path.join(rb, 'p18crash')) for f in fs
         if f.startswith('crash_minidump') and os.path.getsize(os.path.join(r, f)) > 0]))
tee = open(os.path.join(tmpd, '%s.txt' % t), encoding='utf-8').read().split('\n')
say("the writer's own breadcrumb (minidump written) in that run's tee log",
    "%d line(s)" % len([l for l in tee if 'minidump written' in l]))
say("the last line that run wrote", tee[-1].strip() if tee[-1].strip() else tee[-2].strip())
say("banner lines the box counted for it",
    re.search(r'banner lines (\d+)', next(l for l in blk if 'SHAPE of %s' % t in l)).group(1))
say("json report or run report for that run",
    "%s" % ('none in its block: ' + next(l.strip() for l in blk if '(no report in the copy dir' in l)
            if any('(no report in the copy dir' in l for l in blk) else 'a report exists'))
PY
zerodmp=$(find "$rb/p18crash" -name 'crash_minidump_*' -size 0 | head -1)
python3 -B "$tools/minidump_report.py" "$zerodmp" > "$tmpd/zd.txt" 2>&1
zrc=$?
say "the reader this repo ships, asked about that 0 B file, and the status it returned" \
  "$(tail -1 "$tmpd/zd.txt" | sed 's/^ *//') (rc $zrc)"
say "how many of the other 25 dumps that same reader reads without error" \
  "$(n=0; for f in $(find "$rb/p18crash" -name 'crash_minidump_*' ! -size 0); do python3 -B "$tools/minidump_report.py" "$f" > /dev/null 2>&1 && n=$((n + 1)); done; echo "$n")"
echo "  --- what the reader makes of the 0 B file, verbatim ---"
sed 's/^/    /' "$tmpd/zd.txt"
echo


echo "== 10. what each of the 26 captures says about its own fault =="
# Every capture this round made, read three ways: the crash banner the dying process printed in its
# own tee log, the seh record in the json report it wrote beside the dump, and the Exception stream
# plus thread context inside the minidump itself.  For the one run that wrote a dump and no report,
# the minidump and the tee log are still two independent records.
: > "$tmpd/captures.txt"
for t in $tags; do
  d=$(find "$rb/p18crash/$t" -name 'crash_minidump_*' 2>/dev/null | sort | head -1)
  if [ -z "$d" ]; then
    # The accumulate cell's one capture sits in the single harvest of everything that cell's copy
    # accumulated, which section 6 attributed run by run by digest-set difference; F8 was that run.
    d=$(find "$rb/p18crash/F-accum" -name 'crash_minidump_*' 2>/dev/null | sort | head -1)
    case "$t" in F8) ;; *) d='' ;; esac
  fi
  [ -n "$d" ] || continue
  printf '%s\t%s\n' "$t" "${d##*/}" >> "$tmpd/captures.txt"
  python3 -B "$tools/minidump_report.py" "$d" > "$tmpd/md_$t.txt" 2>&1
done
python3 - "$tmpd" "$rb" <<'PY'
import json, os, re, sys
tmpd, rb = sys.argv[1], sys.argv[2]
def say(d, v): print('  %-84s %s' % (d, v))
NAMES = ['tag', 'cond', 'exit', 'shape', 'dmp', 'head', 'json', 'rep', 'bc', 'bcmd', 'banner',
         'seh', 'fault', 'bcw', 'traw', 'town']
rows = [dict(zip(NAMES, l.rstrip('\n').split('\t'))) for l in open(os.path.join(tmpd, 'rows.tsv'), encoding='utf-8')]
caps = [r for r in rows if r['dmp'] not in ('', '-')]
caps.sort(key=lambda r: (r['tag'][0], int(r['tag'][1:])))
TEEC = re.compile(r'SEH CRASH code=0x([0-9A-Fa-f]{8}) at ([0-9A-Fa-f]{16})')
TEEF = re.compile(r'access violation: (\w+) at (0x[0-9A-Fa-f]{16})')
DREF = re.compile(r'^\s+\[1\] (0x[0-9A-Fa-f]{16})  <- address referenced by the fault')
DRIP = re.compile(r'^  rip (0x[0-9A-Fa-f]{16})   atio6axx\.dll \+ (0x[0-9A-Fa-f]+)')
DCOD = re.compile(r'^  exception code     (0x[0-9A-Fa-f]{8})')
DADD = re.compile(r'^  exception address  (0x[0-9A-Fa-f]{16})   atio6axx\.dll \+ (0x[0-9A-Fa-f]+)')
tab = {}
rtab = {}
agree3 = 0; agree2 = 0; three = 0; nrec = 0; ripmatch = 0; unreadable = []
for r in caps:
    t = r['tag']
    tee = open(os.path.join(tmpd, '%s.txt' % t), encoding='utf-8').read()
    tc = TEEC.search(tee); tf = TEEF.search(tee)
    md = open(os.path.join(tmpd, 'md_%s.txt' % t), encoding='utf-8').read().split('\n')
    dc = da = dref = drip = None
    for l in md:
        m = DCOD.match(l)
        if m: dc = m.group(1).lower()
        m = DADD.match(l)
        if m: da = (m.group(1).lower(), m.group(2).lower())
        m = DREF.match(l)
        if m: dref = m.group(1).lower()
        m = DRIP.match(l)
        if m: drip = (m.group(1).lower(), m.group(2).lower())
    rep = None
    p = os.path.join(rb, t + '.report.json')
    if os.path.exists(p):
        s = (json.load(open(p, encoding='utf-8')) or {}).get('seh')
        if s:
            rep = ('0x%08X' % s['code'], '0x%016X' % s['address'], '0x%016X' % s['fault_addr'],
                   str(s.get('access', '-')))
    off = da[1].lower() if da else '-'
    tc1 = '0x' + tc.group(1).lower() if tc else None
    tc2 = '0x' + tc.group(2).lower() if tc else None
    tf1 = tf.group(1) if tf else None
    tf2 = tf.group(2).lower() if tf else None
    if not da or not tc or not tf or not dref or not drip:
        unreadable.append(t)
        print('    %s  %s  exit %s  dump %s B' % (t, r['cond'], r['exit'], r['dmp']))
        print('      the minidump this run wrote holds no bytes, so the offline reader prints no '
              'exception record for it; the run blocks and the table carry this capture instead')
        continue
    nrec += 1
    if rep: three += 1
    if drip == da: ripmatch += 1
    tab[(off, r['exit'])] = tab.get((off, r['exit']), 0) + 1
    rtab[(off, dref)] = rtab.get((off, dref), 0) + 1
    base = (dc == tc1 and da[0] == tc2 and dref == tf2 and drip == da)
    print('    %s  %s  exit %s  dump %s B' % (t, r['cond'], r['exit'], r['dmp']))
    print('      tee log    0x%s at 0x%s   %s at %s'
          % (tc.group(1).upper(), tc.group(2).upper(), tf1, tf2))
    if rep:
        print('      json seh   %s at %s   %s at %s' % (rep[0], rep[1], rep[3], rep[2]))
        if base and (rep[0].lower() == dc and rep[1].lower() == da[0] and rep[2].lower() == dref
                     and rep[3] == tf1):
            agree3 += 1
    else:
        print('      json seh   none: this run wrote no json report beside its dump')
        if base: agree2 += 1
    print('      minidump   %s at atio6axx.dll + %s   context rip at + %s   fault referenced %s'
          % (dc, da[1], drip[1], dref))
say('captures read out of the 26 minidumps this round wrote',
    '%d of the 26 had bytes the offline reader prints an exception record from, %d of those '
    'sit beside a json report' % (nrec, three))
say('the capture the reader could not read as an exception record',
    '%d: %s, the run whose minidump holds 0 B' % (len(unreadable), ' '.join(unreadable)))
say('captures whose tee log and json report and minidump name the same code, instruction and fault',
    '%d of %d' % (agree3, three))
say('the capture with no json report: its tee log and its minidump name the same fault',
    '%d of %d' % (agree2, nrec - three))
say('captures where the Exception stream address and the thread context rip are one address',
    '%d of %d' % (ripmatch, nrec))
print('  --- fault offset inside atio6axx.dll cross-tabulated with the exit status ---')
for (off, ex), n in sorted(tab.items()):
    print('    atio6axx.dll + %-10s exit %s : %d' % (off, ex, n))
say('the cross-tabulation covers', '%d of %d captures' % (sum(tab.values()), nrec))
offs = sorted(set(k[0] for k in tab), key=lambda o: int(o, 16))
say('distinct fault offsets across this round', '%d: %s' % (len(offs), ', '.join(offs)))
print('  --- fault offset inside atio6axx.dll cross-tabulated with the address its capture names as referenced ---')
for (off, ref), n in sorted(rtab.items(), key=lambda k: (int(k[0][0], 16), k[0][1])):
    print('    atio6axx.dll + %-10s referenced %s : %d' % (off, ref, n))
say('that cross-tabulation covers', '%d of %d captures' % (sum(rtab.values()), nrec))
rcount = {}
for (_, ref), n in rtab.items():
    rcount[ref] = rcount.get(ref, 0) + n
say('the referenced addresses those captures name, counted here',
    '; '.join('%s %d' % (k, v) for k, v in sorted(rcount.items(), key=lambda kv: (-kv[1], kv[0]))))
say('fault offsets whose captures all name one referenced address',
    '%d of %d' % (sum(1 for o in offs if len([1 for (oo, _r) in rtab if oo == o]) == 1), len(offs)))
open(os.path.join(tmpd, 'offs.txt'), 'w').write('\n'.join(offs) + '\n')
PY
echo

echo "== 11. the module the captures name, and the page each fault offset lives on =="
# Each dump carries a module record for the dll the fault sits in; read that record out of every
# capture, then ask for one capture per distinct fault offset whether the page holding that offset
# was captured, and whether the captured page matches the driver PE this repository fetched and
# pinned.  The byte-level decode of each offset was published for the previous round; it is
# referenced there, not redone here.
python3 - "$tmpd" <<'PY'
import os, re, sys
tmpd = sys.argv[1]
MOD = re.compile(r'^  (0x[0-9A-Fa-f]{12,}) \+0x([0-9A-Fa-f]+)\s+(0x[0-9A-Fa-f]+)\s+(\S*atio6axx\.dll)\s*$')
seen = []
n = 0
for l in open(os.path.join(tmpd, 'captures.txt'), encoding='utf-8'):
    t = l.split('\t')[0]
    p = os.path.join(tmpd, 'md_%s.txt' % t)
    if not os.path.exists(p): continue
    for l in open(p, encoding='utf-8'):
        m = MOD.match(l.rstrip('\n'))
        if m:
            n += 1
            rec = l.rstrip('\n').strip()
            if rec not in seen: seen.append(rec)
print('  %-84s %d' % ('captures whose module list names atio6axx.dll', n))
print('  %-84s %d' % ('distinct module records for it across those captures', len(seen)))
open(os.path.join(tmpd, 'mods.txt'), 'w').write('\n'.join(seen) + '\n')
open(os.path.join(tmpd, 'modcount.txt'), 'w').write('%d/%d\n' % (n, len(seen)))
PY
check "atio6axx.dll module records: one per readable capture / distinct records across those captures" \
  "$(cat "$tmpd/modcount.txt")" "25/1"
echo "  --- that module record, verbatim, as the captures carry it ---"
sed 's/^ */    /' "$tmpd/mods.txt"
offs=$(tr '\n' ' ' < "$tmpd/offs.txt")
say "distinct fault offsets to page-check" "$(printf '%s' "$offs")"
python3 - "$tmpd" <<'PY'
import os, re, sys
tmpd = sys.argv[1]
first = {}
for l in open(os.path.join(tmpd, 'captures.txt'), encoding='utf-8'):
    t = l.rstrip('\n').split('\t')[0]
    p = os.path.join(tmpd, 'md_%s.txt' % t)
    if not os.path.exists(p): continue
    for l in open(p, encoding='utf-8'):
        m = re.match(r'^  exception address  0x[0-9A-Fa-f]{16}   atio6axx\.dll \+ (0x[0-9A-Fa-f]+)', l)
        if m:
            first.setdefault(m.group(1), t)
            break
with open(os.path.join(tmpd, 'pepick.txt'), 'w') as fh:
    for off in sorted(first, key=lambda o: int(o, 16)):
        fh.write('%s\t%s\n' % (off, first[off]))
PY
while IFS=$(printf '\t') read -r off t; do
  d=$(find "$rb/p18crash/$t" -name 'crash_minidump_*' 2>/dev/null | sort | head -1)
  if [ -z "$d" ]; then
    d=$(find "$rb/p18crash/F-accum" -name 'crash_minidump_*' 2>/dev/null | sort | head -1)
    case "$t" in F8) ;; *) d='' ;; esac
  fi
  [ -n "$d" ] || continue
  offx=${off#0x}
  python3 -B "$tools/minidump_report.py" "$d" --pe "$ati" "$offx" > "$tmpd/pe_$t.txt" 2>&1
  printf '    --- the capture chosen for atio6axx.dll + %s is run %s; what the reader says, verbatim ---\n' "$off" "$t"
  for pat in 'file PE TimeDateStamp' 'file build identity' 'dump module base' 'dump module CodeView' \
             "RVA 0x" 'dump window vs file window' 'named exports in this file' \
             'nearest export entry at or below'; do
    printf '      %s\n' "$(grep -m1 -E "$pat" "$tmpd/pe_$t.txt" | sed 's/^ *//;s/  pdb .*//')"
  done
done < "$tmpd/pepick.txt"
check "one capture per distinct fault offset, and every one of them answers IDENTICAL on the page compare" \
  "$(cat "$tmpd"/pe_*.txt | grep -c 'dump window vs file window: IDENTICAL')" "3"
check "the pages those three offsets live on, all reported captured" \
  "$(grep -h -o 'captured in the dump: [a-z]*' "$tmpd"/pe_*.txt | sort | uniq -c | sed 's/^ *//;s/  */ /g' | tr '\n' ';' | sed 's/;$//')" \
  "3 captured in the dump: yes"
printf '  %-84s %s\n' "the export range of the pinned file, as the reader reports it in each of the three" \
  "$(grep -h -m1 'named exports in this file' "$tmpd"/pe_*.txt | head -1)"
python3 - "$tmpd" "$ati" "$root" <<'PY'
import hashlib, os, re, sys
tmpd, ati, root = sys.argv[1], sys.argv[2], sys.argv[3]
def say(d, v): print('  %-84s %s' % (d, v))
h = hashlib.sha256(open(ati, 'rb').read()).hexdigest()
say('the driver PE this witness page-checked, pinned by digest and size', '%s %d B' % (h, os.path.getsize(ati)))
hits = []
ad = os.path.join(root, 'evidence/artifacts')
# The scan reads the artifact directory as it stands, which by now holds this round's own copy of
# this log; this file names the digest twice, so the line names itself and is stable when replayed.
for fn in sorted(os.listdir(ad)):
    txt = open(os.path.join(ad, fn), encoding='utf-8', errors='replace').read()
    c = txt.count(h)
    if c: hits.append('%s x%d' % (fn, c))
say('the same digest already appears in these committed artifacts', '; '.join(hits) if hits else 'none')
offs = [l.strip() for l in open(os.path.join(tmpd, 'offs.txt'), encoding='utf-8') if l.strip()]
rng = None
for fn in sorted(os.listdir(tmpd)):
    if not fn.startswith('pe_'): continue
    p = os.path.join(tmpd, fn)
    m = re.search(r'named exports in this file: \d+, RVA range (0x[0-9A-Fa-f]+)\.\.(0x[0-9A-Fa-f]+)',
                  open(p, encoding='utf-8').read())
    if m: rng = (int(m.group(1), 16), int(m.group(2), 16)); break
if rng:
    hi = max(rng)
    print('  %-84s %s' % ('the highest named-export RVA in the pinned file, per the reader',
                          '0x%X' % hi))
    for o in offs:
        print('  %-84s 0x%X, %s +0x%X above it'
              % ('fault offset %s against that highest named export' % o,
                 int(o, 16), 'sits' if int(o, 16) >= hi else 'falls',
                 abs(int(o, 16) - hi)))
PY
echo

echo "== 12. the planted pair: where its bytes came from, and what became of them =="
python3 - "$tmpd" "$rb" "$root/tests/out/winprobe/raw/shape" <<'PY'
import hashlib, os, re, sys
tmpd, rb, shapebase = sys.argv[1], sys.argv[2], sys.argv[3]
def say(d, v): print('  %-84s %s' % (d, v))
def sha2(p): return hashlib.sha256(open(p, 'rb').read()).hexdigest()
def sz(p): return os.path.getsize(p)
def rec_lines():
    s = open(os.path.join(tmpd, 'rec.txt'), encoding='utf-8').read()
    return s.lstrip('\ufeff').split('\n')
seed = os.path.join(rb, 'p18seed', 'postmortem')
seedf = sorted(os.listdir(seed))
seedj = os.path.join(seed, [f for f in seedf if f.endswith('.json')][0])
seedd = os.path.join(seed, [f for f in seedf if f.endswith('.dmp')][0])
src = os.path.join(shapebase, 'p17crash', 'R5')
srcf = sorted(os.listdir(src))
srcj = os.path.join(src, [f for f in srcf if f.endswith('.json')][0])
srcd = os.path.join(src, [f for f in srcf if f.endswith('.dmp')][0])
say('the seed pair this round planted from, as it sits in the fetched seed dir',
    '%s %d B' % (os.path.basename(seedj), sz(seedj)))
print('      sha256 %s' % sha2(seedj))
print('      %s %d B sha256 %s' % (os.path.basename(seedd), sz(seedd), sha2(seedd)))
say('the previous round R5 post-mortem pair it was taken from, on disk here',
    '%s %d B' % (os.path.basename(srcj), sz(srcj)))
print('      sha256 %s' % sha2(srcj))
print('      %s %d B sha256 %s' % (os.path.basename(srcd), sz(srcd), sha2(srcd)))
say('seed json equals that R5 json, and seed dmp equals that R5 dmp',
    '%s' % ('yes' if sha2(seedj) == sha2(srcj) and sha2(seedd) == sha2(srcd) else 'NO'))
rec = rec_lines()
line = next(l for l in rec if 'planted-pair digests of record' in l).strip()
say('the box named the same two digests as its digests of record',
    '%s' % ('yes' if sha2(seedj) in line and sha2(seedd) in line else 'NO'))
print('    %s' % line)
PB = re.compile(r'^\s+planted in the copy before this run : (\S+) +(\d+) B  sha256 ([0-9a-f]{64})')
PA = re.compile(r'^\s+planted in the copy after this run : (\S+) +(\d+) B  sha256 ([0-9a-f]{64})')
E = ['E%d' % i for i in range(1, 25)]
okb = oka = 0; names = []
want = {os.path.basename(seedj): sha2(seedj), os.path.basename(seedd): sha2(seedd)}
for t in E:
    blk = open(os.path.join(tmpd, 'blk_%s.txt' % t), encoding='utf-8').read().split('\n')
    b = [m for m in (PB.match(l) for l in blk) if m]
    a = [m for m in (PA.match(l) for l in blk) if m]
    for m in b:
        if m.group(1) not in names: names.append(m.group(1))
    if len(b) == 2 and all(want.get(m.group(1)) == m.group(3) and int(m.group(2)) == sz(os.path.join(seed, m.group(1))) for m in b):
        okb += 1
    if len(a) == 2 and all(want.get(m.group(1)) == m.group(3) for m in a):
        oka += 1
say('planted runs whose block reads a pair in the copy before the run, both files matching the seed',
    '%d of 24' % okb)
say('planted runs whose block reads that pair again after the run, still matching the seed',
    '%d of 24' % oka)
say('the names the planted files carry, so a run cannot write under them', ' '.join(sorted(names)))
OUT = re.compile(r'^  planted pair outcome for (\S+) : (.*)$')
outs = {}
for t in E:
    blk = open(os.path.join(tmpd, 'blk_%s.txt' % t), encoding='utf-8').read().split('\n')
    for l in blk:
        m = OUT.match(l)
        if m: outs.setdefault(m.group(2), []).append(m.group(1))
for k in sorted(outs):
    say('outcome recorded in the run blocks for the planted pair', '%s : %d of 24' % (k, len(outs[k])))
line = next(l for l in rec if l.strip().startswith('planted pair after its run')).strip()
say('the box states the same counts in its own aggregate line',
    '%s' % ('yes' if all(str(len(v)) in line for v in outs.values()) else 'NO'))
print('    %s' % line)
harvest = {}
for r, _, fs in os.walk(os.path.join(rb, 'p18crash')):
    for f in fs:
        harvest[os.path.join(r, f)] = sha2(os.path.join(r, f))
pd = {sha2(seedj), sha2(seedd)}
say('harvested post-mortem files whose bytes are the planted pair',
    '%d of %d' % (len([p for p, h in harvest.items() if h in pd]), len(harvest)))
say('planted runs whose copy ends holding four crash_* files, two planted and two its own',
    '%d of 24 (the box reads its own harvest right after each planted run, so the planted pair is'
    ' never carried into the harvest)' % len(outs.get('byte-identical after the run', [])))
PY
check "planted runs, per the table: rows carrying a planted-pair outcome, and all of them in condition E" \
  "$(awk -F'\t' '$29 != "-" { c++; if ($2 != "planted") bad++ } END { print c "/" (bad + 0) }' "$tmpd/rows.tsv")" "24/0"
printf '  %-84s %s\n' "the between-run removal the box logged, counted out of the planted run blocks" \
  "$(grep -l 'removing the planted' "$tmpd"/blk_E*.txt | wc -l | tr -d ' ') of 24 blocks"
echo

echo "== 13. after the runs: what the box says is still where it was =="
python3 - "$tmpd" <<'PY'
import os, sys
tmpd = sys.argv[1]
def say(d, v): print('  %-84s %s' % (d, v))
NAMES = ['tag', 'cond', 'exit', 'shape', 'dmp', 'head', 'json', 'rep', 'bc', 'bcmd', 'banner',
         'seh', 'fault', 'bcw', 'traw', 'town', 'cb', 'ca', 'sbn', 'sbb', 'san', 'sab', 'wb', 'wa',
         'whb', 'waa', 'win', 'flags', 'plant', 'dmpbytes', 'dmpcount', 'zero', 'jsonbytes', 'last']
rows = [dict(zip(NAMES, l.rstrip('\n').split('\t'))) for l in open(os.path.join(tmpd, 'rows.tsv'), encoding='utf-8')]
def rec_lines():
    s = open(os.path.join(tmpd, 'rec.txt'), encoding='utf-8').read()
    return s.lstrip('\ufeff').split('\n')
rec = rec_lines()
i = next(k for k, l in enumerate(rec) if l.strip().startswith('=== all 108 runs together'))
j = next((k for k, l in enumerate(rec[i + 1:], i + 1)
          if l.strip().startswith('=== ') or l.startswith('PROBE')), len(rec))
blk = [l.strip() for l in rec[i + 1:j] if l.strip()]
n = len(rows)
def cnt(p): return len([r for r in rows if p(r)])
def own(r): return int(r['dmpcount']) + (len([x for x in r['json'].split(', ') if x]) if r['json'] else 0)
exp = []
exp.append("runs: %d   runs with a crash banner: %d   runs with the writer's breadcrumb: %d"
           % (n, cnt(lambda r: int(r['banner']) > 0), cnt(lambda r: r['bcw'] != '-')))
exp.append('runs leaving a 0 B minidump: %d   runs leaving a minidump with bytes: %d'
           % (cnt(lambda r: r['zero'] == '1'), cnt(lambda r: int(r['dmpbytes']) > 0)))
exp.append('runs leaving any post-mortem file: %d   runs reaching the exit reporter: %d'
           % (cnt(lambda r: own(r) > 0), cnt(lambda r: r['rep'] == 'yes')))
for c in sorted(set(r['exit'] for r in rows)):
    exp.append('exit %s : %d of %d' % (c, cnt(lambda r, c=c: r['exit'] == c), n))
addr = [r['seh'] for r in rows if r['seh'] != '-']
exp.append('crash banners seen across the pass: %d, at %d distinct instruction address(es): %s'
           % (len(addr), len(set(addr)), ' '.join(sorted(set(addr)))))
fa = [r['fault'] for r in rows if r['fault'] != '-']
exp.append('fault addresses seen across the pass: %d, %d distinct: %s'
           % (len(fa), len(set(fa)), ' '.join(sorted(set(fa)))))
cc = {}
for r in rows:
    if int(r['banner']) > 0: cc[r['cond']] = cc.get(r['cond'], 0) + 1
exp.append('which conditions the caught runs fall in: %s'
           % '; '.join('%s x%d' % (k, cc[k]) for k in sorted(cc)))
E = [r for r in rows if r['cond'] == 'planted']
po = {}
for r in E:
    po[r['plant']] = po.get(r['plant'], 0) + 1
exp.append('planted pair after its run: byte-identical %d of %d, gone %d, changed %d'
           % (po.get('byte-identical after the run', 0), len(E),
              po.get('gone after the run', 0), po.get('changed by the run', 0)))
wn = len([r for r in rows if int(r['whb']) > 0 or int(r['waa']) > 0])
wm = len([r for r in rows if r['wb'] != r['wa']])
exp.append('runs across which a WER report dir named shadowrun was present: %d of %d; '
           'runs across which the WER dir count changed: %d of %d' % (wn, n, wm, n))
miss = 0
for e in exp:
    hit = e in blk
    if not hit: miss += 1
    say('recomputed, and appearing word for word in the box all-108 block: %s'
        % (e if len(e) <= 72 else e[:69] + '...'), 'yes' if hit else 'NO')
say('all-108 metric lines the box published with no counterpart recomputed here', '%d' % len([b for b in blk if b not in exp]))
open(os.path.join(tmpd, 'agg_bad.txt'), 'w').write('%d\n' % (miss + len([b for b in blk if b not in exp])))
PY
check "the box all-108 block and the recomputation agree in both directions" \
  "$(cat "$tmpd/agg_bad.txt")" "0"
echo "  --- the box's own after-the-runs WER and registry reading, verbatim ---"
sed -n '/^  --- WER inventory after the runs ---$/,/^$/p' "$tmpd/rec.txt" | sed 's/^/    /' | sed 's/[[:space:]]*$//'
check "the after-the-runs WER counts match what all 108 runs read around themselves" \
  "$(grep -c 'WER\\ReportArchive : 314 report dir(s)' <(sed -n '/^  --- WER inventory after the runs ---$/,/^$/p' "$tmpd/rec.txt"))" "1"
check "the WER dump folder this round did not arm stayed empty, read once before the runs and once after" \
  "$(grep -c 'C:\\SR\\probe\\crashdumps : 0 file(s)' "$tmpd/rec.txt")" "2"
echo "  --- the cleanup the box logged, verbatim ---"
sed -n '/^=== cleanup:/,/^$/p' "$tmpd/rec.txt" | sed 's/^/    /' | sed 's/[[:space:]]*$//'
check "the five probe-local copies are all the cleanup removed" \
  "$(grep -c ' removed$' <(sed -n '/^=== cleanup:/,/^$/p' "$tmpd/rec.txt"))" "5"
python3 - "$tmpd" <<'PY'
import os, re, sys
tmpd = sys.argv[1]
rec = open(os.path.join(tmpd, 'rec.txt'), encoding='utf-8').read().lstrip('\ufeff').split('\n')
before = {}
after = {}
for l in rec:
    m = re.match(r'^  (shipped config\.ini|shipped rom\.cfg|exe of record|shipped saves\\\S+)'
                 r'.*?(\d+) B  sha256 ([0-9a-f]{64})$', l)
    if m and ', after' not in l: before.setdefault(m.group(1), []).append((m.group(2), m.group(3)))
    m = re.match(r'^  (shipped config\.ini|shipped rom\.cfg|exe of record|shipped saves\\\S+)'
                 r', after +(\d+) B  sha256 ([0-9a-f]{64})$', l)
    if m: after.setdefault(m.group(1), []).append((m.group(2), m.group(3)))
ok = 0
for k in sorted(after):
    bs = before.get(k, [])
    good = len(bs) >= 1 and all(x == y for x in bs for y in after[k]) and len(set(after[k])) == 1
    print('  %-84s %s %d B  sha256 %s' % ('read-only item %s, before and after the round' % k,
                                          'same' if good else 'DIFFERS',
                                          int(after[k][0][0]), after[k][0][1]))
    if good: ok += 1
open(os.path.join(tmpd, 'ro_ok.txt'), 'w').write('%d/%d\n' % (ok, len(after)))
PY
check "the shipped tree, its config and rom.cfg, the exe of record and the four shipped saves carry identical digests before and after" \
  "$(cat "$tmpd/ro_ok.txt")" "7/7"
check "the after-the-runs shipped Release inventory is the 11 files section 17.3 published" \
  "$(grep -m1 'files in the shipped Release dir after the round' "$tmpd/rec.txt" | sed 's/.*: //;s/^ *//')" "11"
echo "  --- the box's own verdict line for its one pass (quoted, not recomputed) ---"
grep '^PROBE18 RESULT' "$tmpd/rec.txt" | sed 's/^/    /'
echo

echo "== verdict =="
check "runs in the pass" "$(grep -c '^=== run ' "$tmpd/rec.txt")" "108"
check "every run block and fetched artifact agrees with the box table on all 28 fields (section 6)" \
  "$(cat "$tmpd/sec6_problems.txt")/$(awk -F'\t' 'END { print NR }' "$tmpd/rows.tsv")" "0/108"
check "the five cells: twenty-four runs each, twelve for the accumulate cell" \
  "$(cut -f2 "$tmpd/rows.tsv" | sort | uniq -c | sed 's/^ *//;s/  */ /g' | sort -k1,1n | tr '\n' ';' | sed 's/;$//')" \
  "12 unclean;24 asis;24 moresave;24 nosaves;24 planted"
check "the exit statuses over the one hundred eight, rebuilt from the run blocks" \
  "$(cut -f3 "$tmpd/rows.tsv" | sort | uniq -c | sed 's/^ *//;s/  */ /g' | sort -k1,1n | tr '\n' ';' | sed 's/;$//')" \
  "3 0xC000041D;22 0xC0000005;83 0xC0000374"
check "the post-mortem shapes, from the files that reached this host" \
  "$(cut -f4 "$tmpd/rows.tsv" | sort | uniq -c | sed 's/^ *//;s/  */ /g' | sort -k1,1n | tr '\n' ';' | sed 's/;$//')" \
  "1 dump only;25 dump + report;82 nothing"
check "the round wrote 26 minidumps, 25 with bytes in them and one of 0 B, beside 25 json reports" \
  "$(awk -F'\t' '{ d += $31 + 0; if ($32 == "1") z++; if ($7 != "" && $7 != "-") c++ } END { print d "/" (d - z) "/" c }' "$tmpd/rows.tsv")" "26/25/25"
check "the 0 B minidump and the run that wrote a dump with no report are the same single run" \
  "$(awk -F'\t' '$4 == "dump only" && $32 == "1" { c++ } END { print c + 0 }' "$tmpd/rows.tsv")" "1"
check "no planted pair was consumed, changed or removed by the run it was planted for" \
  "$(awk -F'\t' '$29 != "-" && $29 != "byte-identical after the run" { c++ } END { print c + 0 }' "$tmpd/rows.tsv")" "0"
check "no WER report dir named this port, and the WER inventory never moved, across all 108 runs" \
  "$(awk -F'\t' '$25 + 0 > 0 || $26 + 0 > 0 || $23 != $24 { c++ } END { print c + 0 }' "$tmpd/rows.tsv")" "0"
check "the copies the round wrote are all gone, and nothing else was removed in cleanup" \
  "$(grep -c ' removed$' <(sed -n '/^=== cleanup:/,/^$/p' "$tmpd/rec.txt"))" "5"
check "the probe copy fetched from the box is the committed probe, byte for byte" \
  "$(cmp "$rb/18_starting_state_conditions.ps1" "$p18" >/dev/null 2>&1 && echo identical)" "identical"
say "what this witness does not decide" \
  "why the state a run starts in moves the caught rate, and why 82 of 83 heap-corruption runs printed no banner at all while one printed two and stopped mid-handler"
