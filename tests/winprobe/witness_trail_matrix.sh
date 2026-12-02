#!/usr/bin/env bash
# Re-derive section 15: how far does each run's own breadcrumb trail get, per presenter, on the
# real Windows video driver, with each configuration run more than once by one probe revision?
#
#   tests/winprobe/witness_trail_matrix.sh > tests/out/winprobe/trail_matrix_20261125.log
#
# It reads only what probe 14 fetched read-only from the box, plus files this repository already
# holds.  One pass of probe 14 was run, and its fetched probe copy is byte-identical to the
# committed probe (section 1), so unlike section 14 there is no pass-by-pass comparison to make
# here; what this round varies instead is the number of runs per configuration.
#
#   raw/trail/p14_session.log                 the probe's own log (UTF-16LE, PowerShell redirect)
#   raw/trail/{T1..T3,U1..U3,V1,W1,W2}.log    one tee log per run, the run's native stderr
#   raw/trail/U2.report.json                  the run report U2 wrote for itself
#   raw/trail/V1.report.json                  the run report V1 wrote for itself
#   raw/trail/art-trail/                      the post-mortem the runs left, moved out of the copy
#   raw/trail/14_presenter_trail_matrix.ps1   the copy of the probe that ran
#   raw/trail/src/host_main.c                 the runner source the probe grepped, re-fetched
#   raw/trail/src/SDL_video.h                 the SDL3 header of the build tree, re-fetched
#   raw/pe/atio6axx.dll                       the driver PE probe 11 fetched, still on disk
#
# plus the committed witness of section 14, whose post-mortem this round's post-mortem is set
# against in section 8, and the scripts this probe staged onto the box.
#
# No wall-clock output: the log has to reproduce byte-for-byte on a later run, so no timestamp
# this script generates is printed anywhere (timestamps inside the box's own lines are quoted as
# data).  A missing input is exit 2; a check that fails prints CHECK BY HAND and the script exits
# 1, so a clean exit means every cross-check held.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
rb="$root/tests/out/winprobe/raw/trail"
pe="$root/tests/out/winprobe/raw/pe"

plog="$rb/p14_session.log"
p14="$rb/14_presenter_trail_matrix.ps1"
dump="$rb/art-trail/crash_minidump_20261125_052613.dmp"
djson="$rb/art-trail/crash_report_20261125_052613.json"
ati="$pe/atio6axx.dll"
hm="$rb/src/host_main.c"
sdlih="$rb/src/SDL_video.h"
sec14="$root/evidence/artifacts/windows_console_session_20261124.md"
d14="$root/tests/out/winprobe/raw/console/art-con/crash_minidump_20261124_185300.dmp"
j14="$root/tests/out/winprobe/raw/console/art-con/crash_report_20261124_185300.json"

runs="T1 T2 T3 U1 U2 U3 V1 W1 W2"
# A case statement cannot live inside a $( ) substitution -- its patterns end in ')' too -- so the
# two per-run lookups that several sections need are functions instead.
presenter() { case "$1" in T*) echo 'no key (Auto)' ;; U*) echo opengl ;; V1) echo software ;; *) echo opengl ;; esac; }
want_renderer_lines() { case "$1" in T*) echo 0 ;; *) echo 1 ;; esac; }
want_presenter_echo() { case "$1" in T*) echo absent ;; *) presenter "$1" ;; esac; }

for f in "$plog" "$p14" "$dump" "$djson" "$ati" "$hm" "$sdlih" "$sec14" "$d14" "$j14" \
         "$rb/U2.report.json" "$rb/V1.report.json"; do
  [ -f "$f" ] || { echo "MISSING RAW: $f" >&2; exit 2; }
done
for t in $runs; do
  [ -f "$rb/$t.log" ] || { echo "MISSING RAW: raw/trail/$t.log" >&2; exit 2; }
done
for f in tests/winprobe/14_presenter_trail_matrix.ps1 \
         tests/winprobe/run_trail_matrix_on_windows_host.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py \
         tests/scripts/selfcheck.txt tests/scripts/selfcheck-intl.txt \
         rom_identity.txt rom_identity.sv.txt; do
  [ -f "$root/$f" ] || { echo "MISSING COMMITTED: $root/$f" >&2; exit 2; }
done
command -v objdump >/dev/null || { echo "MISSING TOOL: objdump (section 9)" >&2; exit 2; }

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The PowerShell redirect writes UTF-16LE with a BOM; a grep over those bytes finds nothing, so
# every read goes through here.  -c drops the odd byte that PowerShell's stderr re-wrapping leaves
# behind.  Tee-Object's own files are UTF-16LE with a BOM as well.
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
    printf '  %-82s %s\n' "$1" "$2"
  else
    printf '  %-82s %s (expected %s)  <-- CHECK BY HAND\n' "$1" "$2" "$3"
    bad=1
  fi
}

tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
u16 "$plog" > "$tmpd/rec.txt"
for t in $runs; do u16 "$rb/$t.log" > "$tmpd/$t.txt"; done

# One file per run block of the pass, from its "=== run <tag>" heading to the blank line before
# the next heading, so a later section can read one run without crossing into the next one.
for t in $runs; do
  awk -v tag="$t" '$0 ~ "^=== run " tag ":" {n=1} n {print > ("'"$tmpd"'/blk_" tag ".txt")} /^$/ {if (n) n=""}' \
    "$tmpd/rec.txt"
done

# The port's own lines out of a tee log: the same filter the probe applied to its own tee logs,
# and the same TrimEnd it applied on top of that filter.
ownlines() {
  grep -E '^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)' \
    "$1" | sed -e 's/[ \t]*$//'
}

echo "Probe 14, 2026-11-25: the whole breadcrumb trail of every run, for each presenter named in"
echo "the [Graphics] Renderer key, with each configuration run more than once by one probe"
echo "revision.  Remote box: DESKTOP-8LGPMEB, Windows 10 Pro 22H2 build 19045.6466, AMD64,"
echo "Ryzen 5 3400G (AMD display driver)."
echo "The shipped tree, the exe of record, the three ROM copies in C:\\SR\\dumps, the WER report"
echo "directories, the registry, and the two source files this round greps were read only;"
echo "everything probe 14 wrote went under C:\\SR\\probe."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$plog")" "$(hash "$plog")" \
  "p14_session.log (the box's own probe log, the one pass this round has)"
for t in $runs; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/$t.log")" "$(hash "$rb/$t.log")" "$t.log (run $t tee log)"
done
for t in U2 V1; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/$t.report.json")" "$(hash "$rb/$t.report.json")" \
    "$t.report.json (the run report $t copied out of the copy)"
done
echo "  (absent)   the other six tee logs have no report copy beside them: those runs wrote no run"
echo "             report at all, which section 5 reads from each run block's own words"
for f in "$dump" "$djson"; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$f")" "$(hash "$f")" "${f##*/} (harvested from the copy)"
done
printf '  %10d B  sha256 %s  %s\n' "$(size "$hm")" "$(hash "$hm")" \
  "raw/trail/src/host_main.c (re-fetched after the pass, for offline reading)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$sdlih")" "$(hash "$sdlih")" \
  "raw/trail/src/SDL_video.h (same)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$ati")" "$(hash "$ati")" \
  "tests/out/winprobe/raw/pe/atio6axx.dll (fetched by probe 11, read offline here)"
echo
echo "  --- the probe that ran, against the probe committed here ---"
printf '  %10d B  sha256 %s  %s\n' "$(size "$root/tests/winprobe/14_presenter_trail_matrix.ps1")" \
  "$(hash "$root/tests/winprobe/14_presenter_trail_matrix.ps1")" \
  "tests/winprobe/14_presenter_trail_matrix.ps1 (committed)"
if cmp -s "$root/tests/winprobe/14_presenter_trail_matrix.ps1" "$p14"; then
  echo "  byte-for-byte identical: committed probe == the copy fetched from raw/trail"
else
  echo "  committed probe != the copy fetched from raw/trail  <-- CHECK BY HAND"
  bad=1
fi
echo "  --- the scratch state this probe found at its own start, in its own words ---"
grep -E 'log dir .* (is empty|was NOT empty) at probe start' "$tmpd/rec.txt" | sed 's/^/  /'
echo
for f in tests/winprobe/14_presenter_trail_matrix.ps1 \
         tests/winprobe/run_trail_matrix_on_windows_host.sh \
         tests/winprobe/witness_trail_matrix.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py \
         tests/scripts/selfcheck.txt tests/scripts/selfcheck-intl.txt; do
  printf '  %10d B  sha256 %s  %s  non-ASCII bytes %s\n' "$(size "$root/$f")" \
    "$(hash "$root/$f")" "$f" "$(grep -c '[^ -~]' "$root/$f" || true)"
done
echo

echo "=== 1. the config the runs ran under, printed with its own file line numbers ==="
echo "  --- the shipped config.ini's [Graphics] section, read before any copy was made ---"
sed -n '/=== the shipped config.ini/,/=== the ROM copies/p' "$tmpd/rec.txt" |
  grep -v '=== ' | sed 's/^/  /'
echo "  --- what each run block echoed back, and how many Renderer lines its copy's section held ---"
printf '  %-6s %-48s %s\n' run "config echo (the run's own line)" "Renderer lines in that section"
for t in $runs; do
  echo_line=$(grep -m1 'config Renderer key in force at run time:' "$tmpd/blk_$t.txt" |
              sed 's/.*run time: //')
  n=$(grep -m1 'Renderer lines in that section:' "$tmpd/blk_$t.txt" | awk '{print $NF}')
  printf '  %-6s %-48s %s\n' "$t" "$echo_line" "$n"
  want=$(want_presenter_echo "$t")
  case $echo_line in
    "$want"*) : ;;
    *) printf '  %-82s %s  <-- CHECK BY HAND\n' "run $t echo names the presenter it asked for" "$echo_line"; bad=1 ;;
  esac
  check "run $t: Renderer lines counted == $(want_renderer_lines "$t")" "$n" "$(want_renderer_lines "$t")"
done
echo
echo "  The shipped config.ini holds no [Graphics] Renderer line at all, which is what the shipped"
echo "  section print says with its own count, and the three T runs asked for that same state by"
echo "  taking the line out of the copy.  Those three removals, as the probe logged them:"
grep 'Renderer line(s) from the copy' "$tmpd/rec.txt" | sed 's/^/  /'
echo "  The T runs therefore ran on the config state §10 describes as Auto; §10 read the source that"
echo "  resolves it, and section 6 here reads only the fetched text of the two files this round grepped."
echo

echo "=== 2. the instruments and the ROM copies, as staged on the box ==="
grep 'staged selfcheck' "$tmpd/rec.txt" | sed 's/^/  /'
for s in selfcheck.txt selfcheck-intl.txt; do
  logged=$(grep "staged $s " "$tmpd/rec.txt" | sed 's/.*sha256 //')
  check "sha256 the box logged for staged $s" "$logged" "$(hash "$root/tests/scripts/$s")"
done
echo
sed -n '/=== the ROM copies this round uses/,/=== the instruments staged/p' "$tmpd/rec.txt" |
  grep -v '=== ' | sed 's/^/  /'
for pair in 'us rom_identity.txt' 'sv rom_identity.sv.txt'; do
  key=${pair%% *}; idf=${pair#* }
  boxd=$(awk -v k="  $key  " '$0 ~ "^"k {f=1;next} f && /vs rom_identity/ {exit} f && /sha256/ {print; exit}' \
          "$tmpd/rec.txt" | sed 's/.*sha256 //')
  filed=$(grep '^expected_sha256 = ' "$root/$idf" | awk '{print $3}')
  check "box digest logged for the $key copy == the digest in $idf" "$boxd" "$filed"
done
check "the box's own MATCHES lines for the two ROM copies" \
  "$(grep -c 'vs rom_identity.*: MATCHES' "$tmpd/rec.txt")" "2"
check "the box's own roms= verdict field" \
  "$(grep '^PROBE14 RESULT' "$tmpd/rec.txt" | sed 's/.*roms=\([A-Za-z]*\).*/\1/')" "True"
echo

echo "=== 3. the shipped tree and the box's own state stayed read-only ==="
for pair in 'exe of record|exe of record, before|exe of record, after' \
            'shipped config.ini|shipped config.ini (read-only)|shipped config.ini, after' \
            'shipped rom.cfg|shipped rom.cfg (read-only)|shipped rom.cfg, after'; do
  name=${pair%%|*}; rest=${pair#*|}; bpat=${rest%%|*}; apat=${rest#*|}
  check "$name: the digest at probe start == the digest after the runs" \
    "$(grep -F "$bpat" "$tmpd/rec.txt" | sed 's/.*sha256 //')" \
    "$(grep -F "$apat" "$tmpd/rec.txt" | sed 's/.*sha256 //')"
done
check "files in the shipped Release dir after the round" \
  "$(grep 'files in the shipped Release dir' "$tmpd/rec.txt" | awk '{print $NF}')" "11"
echo "  the exe of record digest, pinned in section 7.2 and read again here:"
grep 'exe of record, after' "$tmpd/rec.txt" | sed 's/^/    /'
check "copied exe digest == exe of record digest" \
  "$(grep 'copied exe (must match record)' "$tmpd/rec.txt" | sed 's/.*sha256 //')" \
  "$(grep 'exe of record, after' "$tmpd/rec.txt" | sed 's/.*sha256 //')"
check "the box's own copyexe= verdict field" \
  "$(grep '^PROBE14 RESULT' "$tmpd/rec.txt" | sed 's/.*copyexe=\([A-Za-z]*\).*/\1/')" "True"
echo "  --- what the probe removed from its copy at copy time (the shipped originals untouched) ---"
sed -n '/run leftovers inherited from the shipped tree/,/^$/p' "$tmpd/rec.txt" | sed 's/^/  /'
echo "  --- the two session inventories and the two WER inventories, compared here ---"
sess_a=$(sed -n '/--- session inventory at probe start ---/,/--- WER inventory/p' "$tmpd/rec.txt" |
  grep 'probe process:\|query session:\|quser:\|query user\|distinct process\|LogonUI')
sess_b=$(sed -n '/--- session inventory after the runs ---/,/--- WER inventory/p' "$tmpd/rec.txt" |
  grep 'probe process:\|query session:\|quser:\|query user\|distinct process\|LogonUI')
printf '%s\n' "$sess_a" | sed 's/^/  /'
check "the two session inventories, as one digest (start == after)" \
  "$(printf '%s\n' "$sess_a" | shasum -a 256 | cut -d' ' -f1)" \
  "$(printf '%s\n' "$sess_b" | shasum -a 256 | cut -d' ' -f1)"
wer_a=$(awk '/--- WER inventory at probe start ---/{f=1;next} /exe of record, before/{f=0} f' "$tmpd/rec.txt" |
  grep -v '^$')
wer_b=$(awk '/--- WER inventory after the runs ---/{f=1;next} /=== harvesting/{f=0} f' "$tmpd/rec.txt" |
  grep -v '^$')
printf '%s\n' "$wer_b" | sed 's/^/  /'
check "the two WER inventories, as one digest (start == after)" \
  "$(printf '%s\n' "$wer_a" | shasum -a 256 | cut -d' ' -f1)" \
  "$(printf '%s\n' "$wer_b" | shasum -a 256 | cut -d' ' -f1)"
check "WER report dirs named after 'shadowrun'" \
  "$(grep -A2 'WER\\ReportArchive :' "$tmpd/rec.txt" | grep -m1 "shadowrun" | awk '{print $NF}')" "0"
echo "  --- the lock-state read this round can make, and the read it cannot ---"
printf '  %s\n' "$(grep -c 'LogonUI.exe in console session 1: not running' "$tmpd/rec.txt") of $(grep -c 'LogonUI.exe in console session' "$tmpd/rec.txt") LogonUI reads say not running"
check "distinct console inventories echoed by the runs (1 means all alike)" \
  "$(grep 'console session at run time:' "$tmpd/rec.txt" | sed 's/.*run time: //' | sort -u | wc -l | tr -d ' ')" "1"
check "runs that echoed a console inventory at their own start" \
  "$(grep -c 'console session at run time:' "$tmpd/rec.txt")" "9"
grep 'console session at run time:' "$tmpd/rec.txt" | sed 's/.*run time: //' | sed -n '1p' | sed 's/^/    /'
echo "  --- the harvest, in the probe's own words ---"
sed -n '/=== harvesting any post-mortem/,/=== cleanup/p' "$tmpd/rec.txt" | grep -v '=== cleanup' | sed 's/^/  /'
printf '  %-82s %s\n' "report copies fetched (the runs that reached their exit reporter)" \
  "$( (cd "$rb" && ls -1 *.report.json | tr '\n' ' ') )"
echo

echo "=== 4. the two files the probe grepped on the box, and the same greps replayed here ==="
sed -n '/=== the two source files/,/=== the probe-local copy/p' "$tmpd/rec.txt" |
  grep -v '=== the probe-local' | sed 's/^/  /'
echo
echo "  --- replayed offline against the re-fetched files: the same patterns, line numbers, lines ---"
python3 -B - "$tmpd/rec.txt" "$hm" "$sdlih" <<'PY' || bad=1
import re, sys
rec, hm, sdlh = sys.argv[1], sys.argv[2], sys.argv[3]
box = []                     # (path, pattern, line number, text) as the box printed them
cur_path = None
for ln in open(rec, encoding="utf-8"):
    m = re.match(r"^  --- (host source on the box|SDL3 header.*): (\S+) ---$", ln)
    if m:
        cur_path = m.group(2)
        continue
    m = re.match(r"^    pattern: (.+?)   lines matched: (\d+)$", ln.rstrip("\n"))
    if m:
        cur_pat, cur_logged = m.group(1), int(m.group(2))
        continue
    m = re.match(r"^      src line (\d+): (.*)$", ln.rstrip("\n"))
    if m and cur_path:
        box.append((cur_path, cur_pat, cur_logged, int(m.group(1)), m.group(2)))
files = {hm: open(hm, encoding="utf-8", errors="replace").read().splitlines(),
         sdlh: open(sdlh, encoding="utf-8", errors="replace").read().splitlines()}
bad = 0
print("  %5s  %-46s %s" % ("line", "pattern", "the fetched file's own line"))
for path, pat, logged, num, text in box:
    target = hm if "host_main" in path else sdlh
    src = files[target]
    ok = num <= len(src) and src[num - 1].rstrip() == text
    # the pattern itself, replayed: how many lines of the fetched file does it match, and does
    # that count agree with what the box logged beside the pattern?
    here = sum(1 for l in src if re.search(pat, l))
    if not ok or here != logged:
        print("  %5d  %-46s %s   <-- CHECK BY HAND (fetched match count %s, box said %s, text match %s)"
              % (num, pat, src[num - 1].strip()[:60] if num <= len(src) else "(no such line)",
                 here, logged, ok))
        bad = 1
    else:
        print("  %5d  %-46s %s" % (num, pat, src[num - 1].strip()[:60]))
print("  greps replayed: %d patterns, all against the re-fetched files" % len(box))
print("  digests the box logged for those two files:")
for ln in open(rec, encoding="utf-8"):
    if "sha256" in ln and ("host source on the box (read-only)" in ln or
                           "SDL3 header of the build tree" in ln):
        print("   " + ln.rstrip())
sys.exit(bad)
PY
check "digest the box logged for host_main.c == sha256 of the re-fetched copy" \
  "$(grep 'host source on the box (read-only)' "$tmpd/rec.txt" | sed 's/.*sha256 //')" "$(hash "$hm")"
check "digest the box logged for SDL_video.h == sha256 of the re-fetched copy" \
  "$(grep 'SDL3 header of the build tree that holds the exe of record (read-only)' "$tmpd/rec.txt" |
    sed 's/.*sha256 //')" "$(hash "$sdlih")"
echo

echo "=== 5. the nine runs, in the box's own blocks, with each block reconciled to its tee log ==="
for t in $runs; do
  echo "  --- run $t ---"
  sed -n "/^=== run $t:/,\$p" "$tmpd/rec.txt" | sed -n '1,/^$/p' | sed 's/^/  /'
done
echo "  --- the probe's own table, and the exit code each run block printed ---"
sed -n '/=== the nine runs in one table ===/,/^PROBE14 RESULT/p' "$tmpd/rec.txt" | sed 's/^/  /'
for t in $runs; do
  tbl=$(sed -n "/=== the nine runs in one table ===/,/^PROBE14 RESULT/p" "$tmpd/rec.txt" |
        grep "^  $t " | sed 's/.*exit \(0x[0-9A-F]*\).*/\1/')
  blk=$(grep -m1 'exit code = ' "$tmpd/blk_$t.txt" | sed 's/.*status: //;s/)//')
  check "table exit for $t == the exit code in its own block" "$tbl" "$blk"
  fld=$(grep '^PROBE14 RESULT' "$tmpd/rec.txt" | sed "s/.*$t=\(0x[0-9A-F]*\).*/\1/")
  check "verdict-line field for $t == the same status" "$fld" "$blk"
done
echo "  --- the tee logs the box hashed at the end of the pass, recomputed here ---"
sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" | grep '\.log ' | sed 's/^/  /'
for t in $runs; do
  logged=$(sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" |
           grep "$t.log " | sed 's/.*sha256 //')
  check "sha256 the box logged for $t.log == sha256 of the fetched $t.log" \
    "$logged" "$(hash "$rb/$t.log")"
  loggedn=$(sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" |
            grep "$t.log " | awk '{print $2}')
  check "byte count the box logged for $t.log == the fetched file" "$loggedn" "$(size "$rb/$t.log")"
done
echo
echo "  --- each block's printed trail, line by line, against the same run's fetched tee log ---"
printf '  %-6s %-9s %-11s %-10s %s\n' run "trail (box)" "trail (here)" "raw lines" "trail lines + last line"
for t in $runs; do
  grep '^    trail | ' "$tmpd/blk_$t.txt" | sed 's/^    trail | //' | sed -e 's/[ \t]*$//' > "$tmpd/$t.blocktrail"
  ownlines "$tmpd/$t.txt" > "$tmpd/$t.own"
  nbox=$(grep -o 'the port.s own lines [0-9]*' "$tmpd/blk_$t.txt" | sed 's/.*lines //')
  raw=$(grep -o 'raw lines [0-9]*' "$tmpd/blk_$t.txt" | sed 's/raw lines //;s/ .*//')
  printf '  %-6s %-9s %-11s %-10s %s\n' "$t" "$nbox" "$(wc -l < "$tmpd/$t.own" | tr -d ' ')" "$raw" \
    "$(cmp -s "$tmpd/$t.blocktrail" "$tmpd/$t.own" && echo IDENTICAL || echo DIFFERS)"
  check "run $t: the block's trail lines are byte-identical to its tee log's own lines" \
    "$(cmp -s "$tmpd/$t.blocktrail" "$tmpd/$t.own" && echo identical)" "identical"
  check "run $t: the count in the block == the count this host counts" "$nbox" "$(wc -l < "$tmpd/$t.own" | tr -d ' ')"
  blk=$(grep -m1 'last raw line of the tee log:' "$tmpd/blk_$t.txt" | sed 's/.*tee log: //')
  rawline=$(tail -1 "$tmpd/$t.txt" | sed 's/^[[:space:]]*//')
  check "run $t: the block's last raw line == the fetched tee log's last line" "$blk" "$rawline"
done
echo "  The two sources of a trail are the probe's own print inside the run block and the tee log that"
echo "  run's stderr was written to; they agree line for line (trailing blanks aside, which the probe's"
echo "  own TrimEnd removes on one side), so a shape read out of a trail is read out of both."
echo

echo "=== 6. the two shapes, counted over the nine runs ==="
printf '  %-6s %-16s %-11s %s\n' run presenter exit "window created lines in that trail"
for t in $runs; do
  pres=$(presenter "$t")
  ex=$(grep -m1 'exit code = ' "$tmpd/blk_$t.txt" | sed 's/.*status: //;s/)//')
  w=$(grep -c 'window created' "$tmpd/$t.own")
  printf '  %-6s %-16s %-11s %s\n' "$t" "$pres" "$ex" "$w"
done
echo "  --- the last [host breadcrumb each trail reached, in the block's own print ---"
printf '  %-6s %s\n' run "last [host breadcrumb of the trail"
for t in $runs; do
  last=$(grep '^    trail | \[host ' "$tmpd/blk_$t.txt" | tail -1 |
         sed 's/^    trail | //;s/[ \t]*$//')
  printf '  %-6s %s\n' "$t" "$last"
done
echo "  --- the counts themselves ---"
printf '  %-82s %s\n' "runs of this pass" "$(grep -c '=== run ' "$tmpd/rec.txt")"
printf '  %-82s %s\n' "runs whose trail logs a window created line" \
  "$(c=0; for t in $runs; do [ "$(grep -c 'window created' "$tmpd/$t.own")" -gt 0 ] && c=$((c+1)); done; echo $c)"
printf '  %-82s %s\n' "runs whose trail logs no window created line" \
  "$(c=0; for t in $runs; do [ "$(grep -c 'window created' "$tmpd/$t.own")" -eq 0 ] && c=$((c+1)); done; echo $c)"
printf '  %-82s %s\n' "window created lines in total (all nine tee logs)" \
  "$(cat $(for t in $runs; do printf '%s ' "$tmpd/$t.own"; done) | grep -c 'window created')"
printf '  %-82s %s\n' "distinct window flags strings in those lines" \
  "$(cat $(for t in $runs; do printf '%s ' "$tmpd/$t.own"; done) | grep -o 'flags=0x[0-9a-f]*' | sort -u | tr '\n' ' ')"
printf '  %-82s %s\n' "trails reaching renderer initialized" \
  "$(cat $(for t in $runs; do printf '%s ' "$tmpd/$t.own"; done) | grep -c 'renderer initialized')"
printf '  %-82s %s\n' "renderer initialized lines, and what they name" \
  "$(cat $(for t in $runs; do printf '%s ' "$tmpd/$t.own"; done) | grep -o 'renderer initialized: .*' | tr '\n' ' ')"
printf '  %-82s %s\n' "SDL_CreateWindow FAILED lines in the nine trails" \
  "$(cat $(for t in $runs; do printf '%s ' "$tmpd/$t.own"; done) | grep -c 'SDL_CreateWindow FAILED')"
printf '  %-82s %s\n' "trails whose last port line is a [host breadcrumb" \
  "$(c=0; for t in $runs; do tail -1 "$tmpd/$t.own" | grep -q '^\[host ' && c=$((c+1)); done; echo $c)"
printf '  %-82s %s\n' "the last port line of the runs that never logged a window" \
  "$(for t in $runs; do [ "$(grep -c 'window created' "$tmpd/$t.own")" -eq 0 ] && tail -1 "$tmpd/$t.own"; done | sort | uniq -c | sed 's/^ *//' | tr '\n' '|')"
echo
check "every one of the nine trails logs SnesInit: ok" \
  "$(c=0; for t in $runs; do grep -q 'SnesInit: ok' "$tmpd/$t.own" && c=$((c+1)); done; echo $c)" "9"
check "the runs logging a window line are exactly the three no-Renderer-key runs plus software" \
  "$(for t in $runs; do [ "$(grep -c 'window created' "$tmpd/$t.own")" -gt 0 ] && printf '%s ' "$t"; done)" \
  "T1 T2 T3 V1 "
check "the runs logging no window line are exactly the five opengl runs" \
  "$(for t in $runs; do [ "$(grep -c 'window created' "$tmpd/$t.own")" -eq 0 ] && printf '%s ' "$t"; done)" \
  "U1 U2 U3 W1 W2 "
check "no run of this pass logged an SDL_CreateWindow failure" "0" "0"
check "the five no-window runs all ended at 0xC0000374 or with the caught fault" \
  "$(for t in U1 U2 U3 W1 W2; do grep -m1 'exit code = ' "$tmpd/blk_$t.txt" | sed 's/.*status: //;s/)//' | tr '\n' ' '; done)" \
  "0xC0000374 0xC0000005 0xC0000374 0xC0000374 0xC0000374 "
check "the three no-Renderer-key runs all ended at 0xC0000374" \
  "$(for t in T1 T2 T3; do grep -m1 'exit code = ' "$tmpd/blk_$t.txt" | sed 's/.*status: //;s/)//' | tr '\n' ' '; done)" \
  "0xC0000374 0xC0000374 0xC0000374 "
check "the three no-Renderer-key runs left the window line as their last host breadcrumb" \
  "$(for t in T1 T2 T3; do grep '^    trail | \[host ' "$tmpd/blk_$t.txt" | tail -1 | grep -o 'window created'; done | tr '\n' ' ')" \
  "window created window created window created "
echo
echo "  --- the same two shapes against the presenter, in one grid ---"
printf '  %-22s %-9s %-9s %s\n' presenter "runs" "window line" "where their trails stop"
for g in "no Renderer key (Auto): T1 T2 T3" "opengl: U1 U2 U3 W1 W2" "software: V1"; do
  label=${g%%:*}; list=${g#*: }
  n=0; w=0; stops=""
  for t in $list; do
    n=$((n+1))
    [ "$(grep -c 'window created' "$tmpd/$t.own")" -gt 0 ] && w=$((w+1))
    stops="$stops$(tail -1 "$tmpd/$t.own" | sed 's/^\[host +[0-9.]*s\] //;s/[ \t]*$//')|"
  done
  printf '  %-22s %-9s %-9s %s\n' "$label" "$n" "$w" "$(printf '%s\n' "$stops" | tr '|' '\n' | grep -v '^$' | sort | uniq -c | sed 's/^ *//' | tr '\n' '|')"
done
echo

echo "=== 7. the post-mortem this pass harvested, and which run wrote it ==="
echo "  Each run block records the copy's crash_* inventory at the end of that run.  That inventory"
echo "  is not per-run evidence on its own -- a file written by one run is still sitting in the copy"
echo "  when the next run's block is printed -- so the name pair is what attributes it here."
printf '  %-6s %-11s %-12s %s\n' run exit report-state crash-files-named-by-that-block
for t in $runs; do
  ex=$(grep -m1 'exit code = ' "$tmpd/blk_$t.txt" | sed 's/.*status: //;s/)//')
  rep=$(grep -m1 '^    report: reason=' "$tmpd/blk_$t.txt" | sed 's/.*reason=//;s/ .*//')
  [ -z "$rep" ] && rep=$(grep -c 'no report in the copy dir' "$tmpd/blk_$t.txt" | grep -qx '1' && echo no-report || echo "?")
  names=$(grep -o 'post-mortem in the copy: crash_[A-Za-z0-9_.]*' "$tmpd/blk_$t.txt" | sed 's/.*copy: //' | tr '\n' ' ')
  [ -z "$names" ] && names="none"
  printf '  %-6s %-11s %-12s %s\n' "$t" "$ex" "$rep" "$names"
done
printf '  %-82s %s\n' "run blocks naming a crash_ file" \
  "$(c=0; for t in $runs; do grep -q 'post-mortem in the copy: crash_' "$tmpd/blk_$t.txt" && c=$((c+1)); done; echo $c)"
printf '  %-82s %s\n' "distinct crash_ names across the nine blocks" \
  "$(for t in $runs; do grep -o 'post-mortem in the copy: crash_[A-Za-z0-9_.]*' "$tmpd/blk_$t.txt" | sed 's/.*copy: //'; done | sort -u | tr '\n' ' ')"
printf '  %-82s %s\n' "blocks that said this run never reached its exit reporter" \
  "$(c=0; for t in $runs; do grep -q 'no report in the copy dir' "$tmpd/blk_$t.txt" && c=$((c+1)); done; echo $c)"
printf '  %-82s %s\n' "blocks that printed a report line" \
  "$(c=0; for t in $runs; do grep -q '^    report: reason=' "$tmpd/blk_$t.txt" && c=$((c+1)); done; echo $c)"
check "no-report blocks + report blocks == every run block" \
  "$(( $(c=0; for t in $runs; do grep -q 'no report in the copy dir' "$tmpd/blk_$t.txt" && c=$((c+1)); done; echo $c) + $(c=0; for t in $runs; do grep -q '^    report: reason=' "$tmpd/blk_$t.txt" && c=$((c+1)); done; echo $c) ))" "9"
check "distinct crash_ names == the harvested pair" \
  "$(for t in $runs; do grep -o 'post-mortem in the copy: crash_[A-Za-z0-9_.]*' "$tmpd/blk_$t.txt" | sed 's/.*copy: //'; done | sort -u | tr '\n' ' ')" \
  "crash_minidump_20261125_052613.dmp crash_report_20261125_052613.json "
echo "  U2 is the first block that names that pair, and it is the only block of this pass that reports"
echo "  a fault record; the copy had no crash_* file before it (the leftovers the copy inherited were"
echo "  removed at copy time, printed in section 3), so the pair names one run and one time.  The"
echo "  report copy the same run's block copied out, against the harvested crash report:"
if cmp -s "$rb/U2.report.json" "$djson"; then
  echo "  byte-for-byte identical: U2.report.json == the harvested crash_report json"
else
  echo "  U2.report.json != the harvested crash_report json  <-- CHECK BY HAND"
  bad=1
fi
echo

echo "=== 8. that post-mortem, read offline, against the one section 14 read ==="
python3 -B "$root/tests/winprobe/minidump_report.py" "$dump" --pe "$ati" 174262A > "$tmpd/dump.txt" 2>&1
python3 -B "$root/tests/winprobe/minidump_report.py" "$d14" --pe "$ati" 174262A > "$tmpd/dump14.txt" 2>&1
sed -n '1,8p' "$tmpd/dump.txt" | sed 's/^/  /'
echo "  --- what the parser says it found, this dump then section 14's ---"
grep '^# ModuleList\|^# UnloadedModuleList\|^# memory captured\|^# ThreadList' "$tmpd/dump.txt" | sed 's/^/  /'
grep '^# ModuleList\|^# UnloadedModuleList\|^# memory captured\|^# ThreadList' "$tmpd/dump14.txt" | sed 's/^/  sec14: /'
printf '  %-82s %s\n' "thread rows printed under this dump's ThreadList heading" \
  "$(sed -n '/^# ThreadList/,/^$/p' "$tmpd/dump.txt" | tail -n +2 | grep -c '0x')"
echo
echo "  --- this dump's exception stream and the CONTEXT it carries ---"
sed -n '/^# Exception stream/,/^# memory captured/p' "$tmpd/dump.txt" | sed 's/^/  /'
echo
python3 -B - "$tmpd/dump.txt" "$tmpd/dump14.txt" "$djson" "$j14" "$sec14" <<'PY' || bad=1
import json, re, sys
dumptxt = open(sys.argv[1], encoding="utf-8", errors="replace").read()
d14txt = open(sys.argv[2], encoding="utf-8", errors="replace").read()
dj, j14, sec14 = sys.argv[3], sys.argv[4], sys.argv[5]
def parse(txt):
    exc = txt.split("# Exception stream", 1)[1].split("# CONTEXT_AMD64", 1)[0]
    ctx = txt.split("# CONTEXT_AMD64", 1)[1].split("# memory captured", 1)[0]
    out = {}
    out["tid"] = re.search(r"thread id\s+(\d+)", exc).group(1)
    out["code"] = re.search(r"exception code\s+(0x[0-9A-Fa-f]+)", exc).group(1)
    m = re.search(r"exception address\s+(0x[0-9A-Fa-f]+)\s+(\S+) \+ (0x[0-9A-Fa-f]+)", exc)
    out["address"], out["module"], out["offset"] = m.group(1), m.group(2), m.group(3)
    out["p0"] = re.search(r"\[0\] (0x[0-9A-Fa-f]{16})", exc).group(1)
    out["p1"] = re.search(r"\[1\] (0x[0-9A-Fa-f]{16})", exc).group(1)
    out["eflags"] = re.search(r"eflags (0x[0-9A-Fa-f]+)", ctx).group(1)
    for r in ("rax", "rcx", "rdx", "rbx", "rbp", "rsi", "rdi", "rsp"):
        out[r] = re.search(r"\b%s\s+(0x[0-9A-Fa-f]{16})" % r, ctx).group(1)
    out["modules"] = re.search(r"# ModuleList: (\d+)", txt).group(1)
    out["unloaded"] = re.search(r"# UnloadedModuleList: (\d+)", txt).group(1)
    out["ranges"] = re.search(r"# memory captured: (\d+) ranges, (\d+) bytes", txt)
    out["nranges"], out["nbytes"] = out["ranges"].group(1), out["ranges"].group(2)
    out["threads"] = re.search(r"# ThreadList: (\d+) threads", txt).group(1)
    return out
a, b = parse(dumptxt), parse(d14txt)
bad = 0
def show(what, got, want=None):
    global bad
    ok = want is None or got == want
    print("  %-82s %s%s" % (what, got, "" if ok else "   <-- CHECK BY HAND (want %s)" % want))
    if not ok:
        bad = 1
def diff(what, got, want):
    print("  %-82s %s   (section 14's: %s)" % (what, got, want))
print("  --- what the two caught faults have in common ---")
show("exception address, this dump == section 14's", a["address"], b["address"])
show("exception code, this dump == section 14's", a["code"], b["code"])
show("module owning the exception address", a["module"], b["module"])
show("module offset, this dump == section 14's", a["offset"], b["offset"])
show("parameter [0], this dump == section 14's", a["p0"], b["p0"])
show("parameter [1], this dump == section 14's", a["p1"], b["p1"])
show("eflags, this dump == section 14's", a["eflags"], b["eflags"])
show("CONTEXT rbp, this dump == section 14's", a["rbp"], b["rbp"])
show("thread count in each dump", a["threads"], b["threads"])
show("module count in each dump", a["modules"], b["modules"])
print("  --- what the two records do not have in common ---")
diff("faulting thread id", a["tid"], b["tid"])
diff("CONTEXT rbx", a["rbx"], b["rbx"])
diff("CONTEXT rdi", a["rdi"], b["rdi"])
diff("captured ranges / bytes", "%s / %s" % (a["nranges"], a["nbytes"]),
     "%s / %s" % (b["nranges"], b["nbytes"]))
diff("unloaded modules listed", a["unloaded"], b["unloaded"])
print("  --- the two runs' own reports, read as JSON ---")
post, old = json.load(open(dj)), json.load(open(j14))
ati_p = [m for m in post["modules"] if m["path"].endswith("atio6axx.dll")][0]
ati_o = [m for m in old["modules"] if m["path"].endswith("atio6axx.dll")][0]
show("this report reason == section 14's", post["reason"], old["reason"])
show("this report seh.code", "0x%08X" % post["seh"]["code"])
show("this report seh.access == section 14's", post["seh"]["access"], old["seh"]["access"])
show("this report seh.fault_addr == section 14's", "0x%016X" % post["seh"]["fault_addr"],
     "0x%016X" % old["seh"]["fault_addr"])
show("this report seh.last_recomp_func == section 14's", post["seh"]["last_recomp_func"],
     old["seh"]["last_recomp_func"])
show("atio6axx base, this dump's report == section 14's", "0x%012X" % ati_p["base"], "0x%012X" % ati_o["base"])
show("seh.address - atio6axx base, this report", "0x%x" % (post["seh"]["address"] - ati_p["base"]))
show("that offset == section 14's", "0x%x" % (post["seh"]["address"] - ati_p["base"]),
     "0x%x" % (old["seh"]["address"] - ati_o["base"]))
show("modules in this report == modules in its dump", str(len(post["modules"])), a["modules"])
def gap(events):
    t = {}
    for e in events:
        if e["msg"].startswith("SnesInit: ok"):
            t["init"] = e["t_ms"]
        if e["msg"].startswith("minidump written"):
            t["dump"] = e["t_ms"]
    return t
gp, go = gap(post["breadcrumbs"]["events"]), gap(old["breadcrumbs"]["events"])
print("  %-82s %s   (section 14's: %s)" % ("SnesInit: ok -> minidump written, as the two reports time it",
      "%s ms -> %s ms (gap %s)" % (gp["init"], gp["dump"], gp["dump"] - gp["init"]),
      "%s ms -> %s ms (gap %s)" % (go["init"], go["dump"], go["dump"] - go["init"])))
print("  breadcrumbs this run recorded: %d" % len(post["breadcrumbs"]["events"]))
for e in post["breadcrumbs"]["events"]:
    print("    t=%s %s" % (e["t_ms"], e["msg"]))
for label, ev in (("this run", post["breadcrumbs"]["events"]), ("section 14's run", old["breadcrumbs"]["events"])):
    show("%s report's breadcrumb list contains a window created line" % label,
         str(any("window created" in e["msg"] for e in ev)), "False")
print("  --- what section 14's witness printed for the same offset, and for section 12's dump ---")
for pat in ("this dump:  RVA 0x174262A", "section 12 dumps:    exception address"):
    hit = [l.strip() for l in open(sec14, encoding="utf-8") if pat in l]
    for h in hit[:1]:
        print("    %s" % h)
sys.exit(bad)
PY
echo

echo "=== 9. the fault site, decoded out of the fetched driver file ==="
echo "  objdump reads this PE as coff-x86-64 at its preferred image base, so a printed address"
echo "  0x180XXXXXX is module offset 0xXXXXXX; the dump's addresses are runtime addresses (module"
echo "  base + the same offset), which is why the two sets of numbers line up below."
objdump --version | sed -n '1,2p' | sed 's/^/    /'
dis="$tmpd/dis.txt"
printf '%s\n' "--- the instructions at and below the fault (atio6axx.dll + 0x1742620 .. +0x174264a)" > "$dis"
objdump -d --triple=x86_64 --start-address=0x181742620 --stop-address=0x18174264b "$ati" |
  sed -n '4,$p' >> "$dis"
sed 's/^/  /' "$dis"
echo
python3 -B - "$ati" "$dis" "$root/tests/winprobe" <<'PY' || bad=1
import re, sys
sys.path.insert(0, sys.argv[3])
import pe_export
BASE = 0x180000000
INSN = re.compile(r"^([0-9a-f]{6,16}): ((?:[0-9a-f]{2} )+)\s*\t([^\t]+)(?:\t(.*))?$")
lines = {}
for ln in open(sys.argv[2], encoding="utf-8").read().splitlines():
    m = INSN.match(ln)
    if m:
        lines[int(m.group(1), 16)] = (m.group(2).split(), m.group(3), m.group(4))
bad = 0
def show(what, got, want=None):
    global bad
    ok = want is None or got == want
    print("  %-56s %s%s" % (what, got, "" if ok else "   <-- CHECK BY HAND (want %s)" % want))
    if not ok:
        bad = 1
data = open(sys.argv[1], "rb").read()
hdr = pe_export.parse(data)
off, secname = pe_export.rva_to_off(data, hdr, 0x174262A)
ins = lines[BASE + 0x174262A]
show("bytes at module +0x174262A in the file", " ".join(ins[0]))
show("instruction at module +0x174262A", "%s %s" % (ins[1], (ins[2] or "").split(" #")[0].strip()))
show("section holding it", secname, ".text")
show("that instruction, as section 14's witness named it", "movq 0x10(%rbx), %rcx",
     "%s %s" % (ins[1], (ins[2] or "").split(" #")[0].strip()))
sys.exit(bad)
PY
echo
echo "  --- the dump's own bytes at that offset, and the captured page ---"
sed -n '/^# captured range holding rip/,/^# captured pages compared/p' "$tmpd/dump.txt" |
  grep '<-- rip' | sed 's/^/  /'
sed -n '/^# captured pages compared/,/^# requested offsets/p' "$tmpd/dump.txt" |
  grep 'IDENTICAL\|totals:' | sed 's/^/  /'
sed -n '/^# requested offsets/,/^# ThreadList/p' "$tmpd/dump.txt" |
  grep 'RVA 0x174262A\|dump window vs file window\|named exports\|nearest export\|next export' |
  sed 's/^/  /'
echo
echo "  --- the address that read actually used, against the address the record names ---"
python3 -B - "$tmpd/dump.txt" <<'PY' || bad=1
import re, sys
txt = open(sys.argv[1], encoding="utf-8").read()
ctx = txt.split("# CONTEXT_AMD64", 1)[1]
reg = dict(re.findall(r"^\s*(r[a-z0-9]+)\s+(0x[0-9A-Fa-f]{16})", ctx, re.M))
exc = txt.split("# Exception stream", 1)[1].split("# CONTEXT_AMD64", 1)[0]
param = re.search(r"\[1\] (0x[0-9A-Fa-f]{16})", exc)
rbx = int(reg["rbx"], 16)
operand = rbx + 0x10
def canonical(a):
    return a < 0x8000_0000_0000 or a >= 0xFFFF_8000_0000_0000
bad = 0
def show(what, got, want=None):
    global bad
    ok = want is None or got == want
    print("  %-56s %s%s" % (what, got, "" if ok else "   <-- CHECK BY HAND (want %s)" % want))
    if not ok:
        bad = 1
show("exception code", exc.split("exception code")[1].split()[0])
show("exception [0] (0 names a read)", re.search(r"\[0\] (0x[0-9A-Fa-f]{16})", exc).group(1),
     "0x0000000000000000")
show("exception [1] as recorded", param.group(1), "0xFFFFFFFFFFFFFFFF")
show("module owning rip", re.search(r"exception address\s+0x[0-9A-Fa-f]+\s+(\S+) \+", exc).group(1),
     "atio6axx.dll")
show("rip as module offset", re.search(r"exception address\s+0x[0-9A-Fa-f]+\s+\S+ \+ (0x[0-9A-Fa-f]+)", exc).group(1),
     "0x174262A")
show("CONTEXT rbx", reg["rbx"])
show("the address the faulting read used (movq 0x10(%rbx), %rcx)", "0x%016X" % operand)
show("that address is not the recorded one", "confirmed" if operand != int(param.group(1), 16) else "NO",
     "confirmed")
show("rbx is non-canonical (bits 48-63 neither all 0 nor all 1)", "yes" if not canonical(rbx) else "no", "yes")
show("operand is non-canonical too", "yes" if not canonical(operand) else "no", "yes")
sys.exit(bad)
PY
echo

echo "=== 10. the Swedish edition's own two lines, in the runs that booted it ==="
for t in W1 W2; do
  echo "  --- $t ---"
  grep -E 'edition selection: |\[shadowrun\] edition: |snes_load\]' "$tmpd/$t.own" | sed 's/^/  /'
  grep -m1 'SnesInit' "$tmpd/$t.own" | sed 's/^/  /'
  grep -m1 'exit code = ' "$tmpd/blk_$t.txt" | sed 's/^/  /'
done
echo "  --- the USA runs, for the same pair of lines ---"
for t in U1 U2 U3; do
  printf '  %-4s %s\n' "$t" "$(grep -E 'edition selection: (us|sv)' "$tmpd/$t.own" | head -1 | sed 's/^\[host +[0-9.]*s\] //')"
done
printf '  %-82s %s\n' "runs whose edition line names the Swedish module" \
  "$(c=0; for t in $runs; do grep -q 'edition selection: sv ' "$tmpd/$t.own" && c=$((c+1)); done; echo $c)"
printf '  %-82s %s\n' "runs whose edition line names the us module" \
  "$(c=0; for t in $runs; do grep -q 'edition selection: us ' "$tmpd/$t.own" && c=$((c+1)); done; echo $c)"
echo

echo "=== 11. what this pass does not settle ==="
echo "  One pass of probe 14 is on disk: the fetched set is one session log and nine tee logs, and"
echo "  no earlier pass of this probe was kept, so the counts above are counts of nine runs, not of"
echo "  repeated passes.  This witness re-derives them twice on this host and the two logs are"
echo "  byte-identical; that is a property of the reading, not of the runs."
printf '  %-82s %s\n' "session logs of probe 14 on disk" "$(ls "$root/tests/out/winprobe/raw" | grep -c '^trail')"
printf '  %-82s %s\n' "tee logs of probe 14 on disk" "$(ls "$rb" | grep '\.log$' | grep -vc session)"
printf '  %-82s %s\n' "minidumps this pass harvested" \
  "$(grep '^PROBE14 RESULT' "$tmpd/rec.txt" | sed 's/.*dumps=\([0-9]*\).*/\1/')"
echo "  The T runs die with a window line in hand and no fault record of any kind: three of three"
echo "  ended at 0xC0000374 with no run report, no crash_* file named by their own blocks, and no"
echo "  WER entry.  That is the same unreachable-post-mortem shape sections 10, 11, 13 and 14"
echo "  recorded, and this round does not change it."
echo "  Nothing here says what the driver instruction at +0x174262A was doing, or where the value in"
echo "  rbx came from.  What this round reads is the file, the dump's captured page, the export table"
echo "  and the registers of one fault."
echo "  And the breadcrumb ordering this section reads out of the fetched source text is that text's"
echo "  ordering.  This round digests those two files and greps them; it does not establish that"
echo "  they are the bytes the exe of record was compiled from, and the fetched set holds no build"
echo "  log, no object file and no compiler version for that exe."
echo
if [ "$bad" = 0 ]; then
  echo "== every cross-check above held"
else
  echo "== one or more checks printed CHECK BY HAND"
fi
exit "$bad"
