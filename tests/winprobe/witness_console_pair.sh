#!/usr/bin/env bash
# Re-derive section 14: does an interactive console session on the box change the
# section 8.5 driver crash, and what does the crash leave behind when it does leave
# something behind?
#
#   tests/winprobe/witness_console_pair.sh > tests/out/winprobe/console_session_20261124.log
#
# It reads only what probe 13 fetched read-only from the box.  The pass whose fetched
# probe copy is byte-identical to the committed probe is the record pass; the other four
# directories hold the earlier passes, whose probes were earlier revisions of the same
# file, and section 7 says so with their digests rather than pretending they match:
#
#   raw/console/p13_session.log          the probe's own log (UTF-16LE, PowerShell redirect)
#   raw/console/K{1..5}.log              one tee log per run, the run's native stderr
#   raw/console/K{1,2,4,5}_after.report.json   the run reports the host wrote for itself
#                                 (there is deliberately no K3_after.report.json)
#   raw/console/art-con/                 the post-mortem the runs left, moved out of the copy
#   raw/console/13_console_session_pair.ps1   the copy of the probe that ran that pass
#   raw/console-pass{1,2,3,4}/           the same four kinds from the four earlier passes
#   raw/session/*.txt                    `query session` / `quser` taken from outside the probe
#
# plus the files in this repository that probe 13 staged onto the box, the exe-of-record
# digest that sections 7 and 8 pinned, and two things probe 11 fetched in an earlier round:
# the driver PE (raw/pe/atio6axx.dll) that owns the fault offset, and section 12's witness,
# which is where the comparison offsets come from.
#
# No wall-clock output: the log has to reproduce byte-for-byte on a later run, so no
# timestamp this script generates is printed anywhere (timestamps inside the box's own
# lines are quoted as data).  A missing input is exit 2; a check that fails prints
# CHECK BY HAND and the script exits 1, so a clean exit means every cross-check held.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
rb="$root/tests/out/winprobe/raw/console"
pe="$root/tests/out/winprobe/raw/pe"

plog="$rb/p13_session.log"
p13="$rb/13_console_session_pair.ps1"
dump="$rb/art-con/crash_minidump_20261124_185300.dmp"
djson="$rb/art-con/crash_report_20261124_185300.json"
ati="$pe/atio6axx.dll"
sec12="$root/evidence/artifacts/windows_crash_artifacts_20261124.md"

for f in "$plog" "$p13" "$dump" "$djson" "$ati" "$sec12" \
         "$rb/K1.log" "$rb/K2.log" "$rb/K3.log" "$rb/K4.log" "$rb/K5.log" \
         "$rb/K1_after.report.json" "$rb/K2_after.report.json" \
         "$rb/K4_after.report.json" "$rb/K5_after.report.json"; do
  [ -f "$f" ] || { echo "MISSING RAW: $f" >&2; exit 2; }
done
for p in 1 2 3 4; do
  [ -f "$root/tests/out/winprobe/raw/console-pass$p/K_session.log" ] || {
    echo "MISSING RAW: raw/console-pass$p/K_session.log" >&2; exit 2; }
  [ -f "$root/tests/out/winprobe/raw/console-pass$p/13_console_session_pair.ps1" ] || {
    echo "MISSING RAW: raw/console-pass$p/13_console_session_pair.ps1" >&2; exit 2; }
done
for f in tests/winprobe/13_console_session_pair.ps1 \
         tests/winprobe/run_console_pair_on_windows_host.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py \
         tests/scripts/selfcheck.txt tests/scripts/selfcheck-intl.txt \
         rom_identity.txt rom_identity.sv.txt; do
  [ -f "$root/$f" ] || { echo "MISSING COMMITTED: $root/$f" >&2; exit 2; }
done
command -v objdump >/dev/null || { echo "MISSING TOOL: objdump (section 6)" >&2; exit 2; }

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The PowerShell redirect writes UTF-16LE with a BOM; a grep over those bytes finds
# nothing, so every read goes through here.  -c drops the odd byte that PowerShell's
# stderr re-wrapping leaves behind.  quser and query session are plain ASCII with CRLF,
# and iconv would mangle them, so those files are only stripped of CR.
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
    printf '  %-58s %s\n' "$1" "$2"
  else
    printf '  %-58s %s (expected %s)  <-- CHECK BY HAND\n' "$1" "$2" "$3"
    bad=1
  fi
}

tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
u16 "$plog" > "$tmpd/rec.txt"
for p in 1 2 3 4; do
  u16 "$root/tests/out/winprobe/raw/console-pass$p/K_session.log" > "$tmpd/pass$p.txt"
done
for t in 1 2 3 4 5; do u16 "$rb/K$t.log" > "$tmpd/K$t.txt"; done

# One file per run block of the record pass, from the "=== run K1" heading to the blank
# line before the next heading, so a later section can read one run without crossing into
# the next one.
awk '/^=== run K[0-9]:/{n="K" substr($0,9,1)} n{print > ("'"$tmpd"'/blk_" n ".txt")} /^$/{if (n) n=""}' \
  "$tmpd/rec.txt"

echo "Probe 13, 2026-11-24: the section 8.5 crash configuration run again with an interactive"
echo "console session attached to the box, and the {video driver} x {presenter} cells sections 10"
echo "and 11 left half empty.  Remote box: DESKTOP-8LGPMEB, Windows 10 Pro 22H2 build 19045.6466,"
echo "AMD64, Ryzen 5 3400G (AMD display driver)."
echo "The shipped tree, the exe of record, the three ROM copies in C:\\SR\\dumps, the WER report"
echo "directories and the registry were read only; everything probe 13 wrote went under C:\\SR\\probe."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$plog")" "$(hash "$plog")" "p13_session.log (the box's own probe log, record pass)"
for t in 1 2 3 4 5; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/K$t.log")" "$(hash "$rb/K$t.log")" "K$t.log (run K$t stderr)"
done
for t in 1 2 4 5; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/K${t}_after.report.json")" \
    "$(hash "$rb/K${t}_after.report.json")" "K${t}_after.report.json"
done
printf '  %10s   %s\n' "(absent)" "K3_after.report.json -- run K3 wrote no run report; see section 4"
for f in "$dump" "$djson"; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$f")" "$(hash "$f")" "${f##*/} (harvested from the copy)"
done
for p in 1 2 3 4; do
  f="$root/tests/out/winprobe/raw/console-pass$p/K_session.log"
  printf '  %10d B  sha256 %s  %s\n' "$(size "$f")" "$(hash "$f")" \
    "raw/console-pass$p/K_session.log (an earlier pass of this probe)"
done
echo
echo "  --- the probe that ran, pass by pass, against the probe committed here ---"
printf '  %10d B  sha256 %s  %s\n' "$(size "$root/tests/winprobe/13_console_session_pair.ps1")" \
  "$(hash "$root/tests/winprobe/13_console_session_pair.ps1")" "tests/winprobe/13_console_session_pair.ps1 (committed)"
if cmp -s "$root/tests/winprobe/13_console_session_pair.ps1" "$p13"; then
  echo "  byte-for-byte identical: committed probe == the copy fetched from raw/console (the record pass)"
else
  echo "  committed probe != the copy fetched from raw/console  <-- CHECK BY HAND"
  bad=1
fi
for p in 1 2 3 4; do
  f="$root/tests/out/winprobe/raw/console-pass$p/13_console_session_pair.ps1"
  if cmp -s "$root/tests/winprobe/13_console_session_pair.ps1" "$f"; then eq="identical to committed"; else eq="DIFFERS from committed"; fi
  printf '  %10d B  sha256 %s  pass %s probe copy: %s\n' "$(size "$f")" "$(hash "$f")" "$p" "$eq"
done
echo
for f in tests/winprobe/13_console_session_pair.ps1 \
         tests/winprobe/run_console_pair_on_windows_host.sh \
         tests/winprobe/witness_console_pair.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py \
         tests/scripts/selfcheck.txt tests/scripts/selfcheck-intl.txt; do
  printf '  %10d B  sha256 %s  %s  non-ASCII bytes %s\n' "$(size "$root/$f")" \
    "$(hash "$root/$f")" "$f" "$(grep -c '[^ -~]' "$root/$f" || true)"
done
printf '  %10d B  sha256 %s  %s\n' "$(size "$ati")" "$(hash "$ati")" \
  "tests/out/winprobe/raw/pe/atio6axx.dll (fetched by probe 11, read offline here)"
echo

echo "=== 1. the condition under test: a console session present, the probe still in session 0 ==="
echo "  --- the probe's own inventory lines, verbatim, at probe start ---"
sed -n '/--- session inventory at probe start ---/,/--- WER inventory at probe start ---/p' \
  "$tmpd/rec.txt" | sed -n '1,$p' | grep -v 'WER inventory' | sed 's/^/  /'
echo "  --- the same lines again after the runs ---"
sed -n '/--- session inventory after the runs ---/,/--- WER inventory after the runs ---/p' \
  "$tmpd/rec.txt" | grep -v 'WER inventory' | sed 's/^/  /'
echo
echo "  Two different numbers get called a session in this record, so the probe labels both:"
echo "  the probe process's own session id (sshd still spawns it, as in sections 8-12) and the"
echo "  console session inventory, which is what this round changed."
check "probe's own session id, at start == after" \
  "$(grep -m1 'probe process:' "$tmpd/rec.txt" | sed 's/.*session id \([0-9]*\).*/\1/')" \
  "$(grep 'probe process:' "$tmpd/rec.txt" | tail -1 | sed 's/.*session id \([0-9]*\).*/\1/')"
sess_start=$(sed -n '/--- session inventory at probe start ---/,/--- WER inventory/p' "$tmpd/rec.txt" |
  grep 'query session:\|quser:' | sed 's/^    //')
sess_after=$(sed -n '/--- session inventory after the runs ---/,/--- WER inventory/p' "$tmpd/rec.txt" |
  grep 'query session:\|quser:' | sed 's/^    //')
check "the two session inventories, as one digest (start == after)" \
  "$(printf '%s\n' "$sess_start" | shasum -a 256 | cut -d' ' -f1)" \
  "$(printf '%s\n' "$sess_after" | shasum -a 256 | cut -d' ' -f1)"
check "lines in each of those two inventories" \
  "$(printf '%s\n' "$sess_start" | wc -l | tr -d ' ')-$(printf '%s\n' "$sess_after" | wc -l | tr -d ' ')" \
  "6-6"
echo
echo "  --- what each run saw at its own start, and how many runs saw that ---"
grep -c 'console session at run time:' "$tmpd/rec.txt" | sed 's/^/  runs that echoed a console inventory: /'
uniq -c <(grep 'console session at run time:' "$tmpd/rec.txt" | sed 's/.*run time: //') | sed 's/^/  /'
echo
echo "  --- the same two commands taken from outside the probe, in the same window ---"
for f in "$root"/tests/out/winprobe/raw/session/*probe13*.txt "$root"/tests/out/winprobe/raw/session/quser-console-1931.txt; do
  printf '  %10d B  %s\n' "$(size "$f")" "${f#$root/tests/out/winprobe/raw/session/}"
done
grep -h '^ std ' "$root"/tests/out/winprobe/raw/session/quser-console-1931.txt \
                 "$root"/tests/out/winprobe/raw/session/quser-before-probe13-record.txt \
        | sort -u | sed 's/^/    outside capture:/'
grep -m1 'quser:  std' "$tmpd/rec.txt" | sed 's/^/    probe line:   /'
echo
echo "  Nothing in this round records whether that console desktop was active or locked at the"
echo "  time of the runs: the state column says Active and the idle column says none, and that is"
echo "  as far as the fetched evidence goes."
echo

echo "=== 2. the instruments, as staged on the box and as committed here ==="
echo "  --- the box's own lines about what it was given ---"
grep 'staged selfcheck' "$tmpd/rec.txt" | sed 's/^/  /'
for s in selfcheck.txt selfcheck-intl.txt; do
  logged=$(grep "staged $s " "$tmpd/rec.txt" | sed 's/.*sha256 //')
  check "sha256 the box logged for staged $s" "$logged" "$(hash "$root/tests/scripts/$s")"
done
echo
echo "  --- the ROM copies this round uses, against the identity files ---"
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
echo

echo "=== 3. the shipped tree stayed read-only; the copy is where the runs happened ==="
sed -n '/=== the probe-local copy of the Release directory ===/,/=== K1:/p' "$tmpd/rec.txt" |
  grep -v '^=== K1:' | sed 's/^/  /'
echo "  --- before and after, in the probe's own words, recomputed as an equality here ---"
# The box labels the before line 'exe of record, before' but 'shipped config.ini
# (read-only)', and the after line '<name>, after' for all three; the labels are quoted
# as they are, and only the digests are compared here.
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
echo "  the exe of record digest, pinned in section 7.2 and again in section 8.1:"
grep 'exe of record, after' "$tmpd/rec.txt" | sed 's/^/    /'
echo "  and the copied exe the runs actually started from:"
grep 'copied exe (must match record)' "$tmpd/rec.txt" | sed 's/^/    /'
check "copied exe digest == exe of record digest" \
  "$(grep 'copied exe (must match record)' "$tmpd/rec.txt" | sed 's/.*sha256 //')" \
  "$(grep 'exe of record, after' "$tmpd/rec.txt" | sed 's/.*sha256 //')"
echo

echo "=== 4. the five runs of the record pass, in the box's own lines ==="
for t in 1 2 3 4 5; do
  echo "  --- run K$t ---"
  sed -n "/^=== run K$t:/,\$p" "$tmpd/rec.txt" | sed -n '1,/^$/p' | sed 's/^/  /'
done
echo "  --- the probe's own table, and the exit code each run block printed ---"
sed -n '/=== the five runs in one table ===/,/^PROBE13 RESULT/p' "$tmpd/rec.txt" | sed 's/^/  /'
for t in 1 2 3 4 5; do
  tbl=$(sed -n "/=== the five runs in one table ===/,/^PROBE13 RESULT/p" "$tmpd/rec.txt" |
        grep "^  K$t " | awk '{print $NF}')
  blk=$(sed -n "/^=== run K$t:/,\$p" "$tmpd/rec.txt" | grep -m1 'exit code = ' | sed 's/.*status: //;s/)//')
  check "table exit for K$t == the exit code in its own block" "$tbl" "$blk"
done
echo "  --- the tee logs the box hashed at the end of the pass, recomputed here ---"
sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" | grep '\.log ' | sed 's/^/  /'
for t in 1 2 3 4 5; do
  logged=$(sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" |
           grep "K$t.log " | sed 's/.*sha256 //')
  check "sha256 the box logged for K$t.log == sha256 of the fetched K$t.log" \
    "$logged" "$(hash "$rb/K$t.log")"
  loggedn=$(sed -n '/=== what this pass wrote into/,/^$/p' "$tmpd/rec.txt" |
            grep "K$t.log " | awk '{print $2}')
  check "byte count the box logged for K$t.log == the fetched file" "$loggedn" "$(size "$rb/K$t.log")"
done
echo
echo "  --- the two things that distinguish the runs that reported from the run that did not ---"
for t in 1 2 4 5; do
  python3 -B - "$rb/K${t}_after.report.json" "$t" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
bc = d["breadcrumbs"]["events"]
print("  K%s report: reason=%s status.frame=%s breadcrumbs=%d last=%s"
      % (sys.argv[2], d["reason"], d["status"]["frame"], len(bc), bc[-1]["msg"]))
PY
done
echo "  K3 is the run with no report at all; see its block above."
echo

echo "=== 5. what the runs left behind, and what stayed empty across five passes ==="
echo "  --- the post-mortem files, as the box moved them out of the copy ---"
sed -n '/=== harvesting any post-mortem/,/=== cleanup/p' "$tmpd/rec.txt" | grep -v '=== cleanup' | sed 's/^/  /'
echo
echo "  --- the crash_* state inside the copy, run by run, all five passes ---"
# One row per run block, straight out of each pass's own log: the run tag, the status it
# ended on, what the block said about a run report, and what the copy's crash_* inventory
# looked like at the end of that run.
rows() { # rows <converted-pass-log> <pass-name>
  awk -v pass="$2" '
    /^=== run K/ { if (k) printf "  %-7s %-5s %-12s %-15s %s\n", pass, k, ex, rep, crc
                    k = substr($0, 9, 2); ex = "?"; rep = "?"; crc = "no crash_ file"; next }
    k && /as status: 0x/ { m = index($0, "as status: "); ex = substr($0, m + 11, 10) }
    k && /^ *report: reason=/ { m = index($0, "reason="); rep = substr($0, m + 7); sub(/[ ].*/, "", rep) }
    k && /\(no report in the copy dir/ { rep = "no-report" }
    k && /^ *post-mortem in the copy: crash_/ { crc = "crash_ present" }
    END { if (k) printf "  %-7s %-5s %-12s %-15s %s\n", pass, k, ex, rep, crc }
  ' "$1"
}
printf '  %-7s %-5s %-12s %-12s %s\n' pass run exit-status report-state crash-files-in-copy
for p in 1 2 3 4; do rows "$tmpd/pass$p.txt" "pass$p"; done
rows "$tmpd/rec.txt" record
echo
echo "  the same counts, over all five passes at once:"
nruns=$(( $(grep -c '=== run K' "$tmpd/pass1.txt") + $(grep -c '=== run K' "$tmpd/pass2.txt") +
           $(grep -c '=== run K' "$tmpd/pass3.txt") + $(grep -c '=== run K' "$tmpd/pass4.txt") +
           $(grep -c '=== run K' "$tmpd/rec.txt") ))
nnor=$(( $(grep -c 'no report in the copy dir' "$tmpd/pass1.txt") +
          $(grep -c 'no report in the copy dir' "$tmpd/pass2.txt") +
          $(grep -c 'no report in the copy dir' "$tmpd/pass3.txt") +
          $(grep -c 'no report in the copy dir' "$tmpd/pass4.txt") +
          $(grep -c 'no report in the copy dir' "$tmpd/rec.txt") ))
nrep=$(( $(grep -c '^ *report: reason=' "$tmpd/pass1.txt") +
         $(grep -c '^ *report: reason=' "$tmpd/pass2.txt") +
         $(grep -c '^ *report: reason=' "$tmpd/pass3.txt") +
         $(grep -c '^ *report: reason=' "$tmpd/pass4.txt") +
         $(grep -c '^ *report: reason=' "$tmpd/rec.txt") ))
n374=$(( $(grep -c 'status: 0xC0000374' "$tmpd/pass1.txt") + $(grep -c 'status: 0xC0000374' "$tmpd/pass2.txt") +
         $(grep -c 'status: 0xC0000374' "$tmpd/pass3.txt") + $(grep -c 'status: 0xC0000374' "$tmpd/pass4.txt") +
         $(grep -c 'status: 0xC0000374' "$tmpd/rec.txt") ))
ncrash=$(( $(grep -c 'post-mortem in the copy: crash_' "$tmpd/pass1.txt") +
           $(grep -c 'post-mortem in the copy: crash_' "$tmpd/pass2.txt") +
           $(grep -c 'post-mortem in the copy: crash_' "$tmpd/pass3.txt") +
           $(grep -c 'post-mortem in the copy: crash_' "$tmpd/pass4.txt") +
           $(grep -c 'post-mortem in the copy: crash_' "$tmpd/rec.txt") ))
printf '  %-58s %s\n' "run blocks across the five passes" "$nruns"
printf '  %-58s %s\n' "blocks that said this run never reached its exit reporter" "$nnor"
printf '  %-58s %s\n' "blocks that printed a report line" "$nrep"
printf '  %-58s %s\n' "run blocks naming a crash_ file in the copy" "$ncrash"
check "no-report blocks + report blocks == every run block" "$((nnor + nrep))" "$nruns"
check "run blocks ending at 0xC0000374 == blocks with no report" "$n374" "$nnor"
check "crash_ file names == this pass's harvested pair x the record pass's 5 runs" \
  "$ncrash" "$((2 * $(grep -c '=== run K' "$tmpd/rec.txt")))"
echo
echo "  Every block that named a crash_ file names the same two names, stamped 185300, and the"
echo "  K1 block is the first one in the record pass that names them: the fresh copy had the two"
echo "  leftovers it inherited from the shipped tree removed at copy time (section 3), so the pair"
echo "  was written by K1 and the later blocks are the same two files still sitting in the copy."
check "distinct crash_ names across all five passes" \
  "$( { for p in 1 2 3 4; do cat "$tmpd/pass$p.txt"; done; cat "$tmpd/rec.txt"; } |
     grep -o 'post-mortem in the copy: crash_[A-Za-z0-9_.]*' | sed 's/.*copy: //' | sort -u |
     tr '\n' ' ' )" \
  "crash_minidump_20261124_185300.dmp crash_report_20261124_185300.json "
echo "  the same exits as each pass's own summary table stated them (the rows above come from"
echo "  the run blocks, so this is the second source for the same numbers):"
printf '  %-8s %-8s %s\n' pass runs "exit statuses, in table order"
for p in 1 2 3 4; do
  printf '  %-8s %-8s %s\n' "pass$p" "$(grep -c '=== run K' "$tmpd/pass$p.txt") runs" \
    "$(sed -n '/=== the .* runs in one table/,/^PROBE13/p' "$tmpd/pass$p.txt" | grep '^  K' | awk '{print $NF}' | tr '\n' ' ')"
  check "pass $p: table statuses == the statuses in its run blocks" \
    "$(sed -n '/=== the .* runs in one table/,/^PROBE13/p' "$tmpd/pass$p.txt" | grep '^  K' | awk '{print $NF}' | tr '\n' ' ')" \
    "$(awk '/^=== run K/{if (k) printf "%s ", ex; k=1; ex=""} /as status: 0x/{m=index($0,"as status: "); ex=substr($0,m+11,10)} END{if (k) printf "%s ", ex}' "$tmpd/pass$p.txt")"
done
printf '  %-8s %-8s %s\n' record "$(grep -c '=== run K' "$tmpd/rec.txt") runs" \
  "$(sed -n '/=== the five runs in one table/,/^PROBE13/p' "$tmpd/rec.txt" | grep '^  K' | awk '{print $NF}' | tr '\n' ' ')"
check "record pass: table statuses == the statuses in its run blocks" \
  "$(sed -n '/=== the five runs in one table/,/^PROBE13/p' "$tmpd/rec.txt" | grep '^  K' | awk '{print $NF}' | tr '\n' ' ')" \
  "$(awk '/^=== run K/{if (k) printf "%s ", ex; k=1; ex=""} /as status: 0x/{m=index($0,"as status: "); ex=substr($0,m+11,10)} END{if (k) printf "%s ", ex}' "$tmpd/rec.txt")"
echo "  total run blocks: $( (grep -c '=== run K' "$tmpd/pass1.txt"; grep -c '=== run K' "$tmpd/pass2.txt"; grep -c '=== run K' "$tmpd/pass3.txt"; grep -c '=== run K' "$tmpd/pass4.txt"; grep -c '=== run K' "$tmpd/rec.txt") | paste -sd+ - | bc)"
echo

echo "=== 6. the post-mortem K1 left, read offline here ==="
# The fetched K1 run report and the harvested crash report carry the same digest in
# section 0; this compares the bytes directly, which is what makes the two records of
# K1's crash one record rather than two.
if cmp -s "$rb/K1_after.report.json" "$djson"; then
  echo "  byte-for-byte identical: K1_after.report.json == the harvested crash_report json"
else
  echo "  K1_after.report.json != the harvested crash_report json  <-- CHECK BY HAND"
  bad=1
fi
report=$(python3 -B "$root/tests/winprobe/minidump_report.py" "$dump" \
  --pe "$ati" 174262A 2>&1)
printf '%s\n' "$report" > "$tmpd/dump.txt"
sed -n '1,8p' "$tmpd/dump.txt" | sed 's/^/  /'
echo "  --- what the parser says it found ---"
grep '^# ModuleList\|^# UnloadedModuleList\|^# memory captured\|^# ThreadList' "$tmpd/dump.txt" |
  sed 's/^/  /'
printf '  %-56s %s\n' "thread rows under the ThreadList heading" \
  "$(sed -n '/^# ThreadList/,/^$/p' "$tmpd/dump.txt" | grep -c 'tid ')"
check "modules listed in the dump == modules listed in K1's own run report" \
  "$(grep -m1 '^# ModuleList' "$tmpd/dump.txt" | awk '{print $3}')" \
  "$(python3 -B -c 'import json,sys;print(len(json.load(open(sys.argv[1]))["modules"]))' "$djson")"
echo
echo "  --- the exception stream and the CONTEXT it carries ---"
sed -n '/^# Exception stream/,/^# memory captured/p' "$tmpd/dump.txt" | sed 's/^/  /'
echo "  --- the run report the same run wrote, read as JSON ---"
python3 -B - "$djson" "$rb/K1_after.report.json" <<'PY'
import json, sys
post = json.load(open(sys.argv[1]))
run = json.load(open(sys.argv[2]))
ati_post = [m for m in post["modules"] if m["path"].endswith("atio6axx.dll")][0]
ati_run = [m for m in run["modules"] if m["path"].endswith("atio6axx.dll")][0]
def show(what, got, want=None):
    ok = want is None or got == want
    print("  %-56s %s%s" % (what, got, "" if ok else "   <-- CHECK BY HAND (want %s)" % want))
    return 0 if ok else 1
bad = 0
bad |= show("post-mortem report reason", post["reason"])
bad |= show("post-mortem report seh.code", "0x%08X" % post["seh"]["code"])
bad |= show("post-mortem report seh.access", post["seh"]["access"])
bad |= show("post-mortem report seh.fault_addr", "0x%016X" % post["seh"]["fault_addr"])
bad |= show("post-mortem report seh.last_recomp_func", post["seh"]["last_recomp_func"])
bad |= show("post-mortem atio6axx base", "0x%012X" % ati_post["base"])
bad |= show("post-mortem seh.address - atio6axx base",
            "0x%x" % (post["seh"]["address"] - ati_post["base"]))
bad |= show("run report reason", run["reason"])
bad |= show("run report status.frame", run["status"]["frame"])
bad |= show("run report sdl.video_driver", run["sdl"]["video_driver"])
bad |= show("run report sdl.audio_driver", run["sdl"]["audio_driver"])
bad |= show("run report atio6axx base == post-mortem's", "0x%012X" % ati_run["base"],
            "0x%012X" % ati_post["base"])
bad |= show("run report seh.address - atio6axx base",
            "0x%x" % (run["seh"]["address"] - ati_run["base"]),
            "0x%x" % (post["seh"]["address"] - ati_post["base"]))
last = run["breadcrumbs"]["events"][-1]["msg"]
bad |= show("run report last breadcrumb", last)
print("  breadcrumbs this run recorded: %d" % len(run["breadcrumbs"]["events"]))
for e in run["breadcrumbs"]["events"]:
    print("    t=%s %s" % (e["t_ms"], e["msg"]))
sys.exit(bad)
PY
echo

echo "=== 7. the five passes side by side, and the probe revision each pass ran ==="
for p in 1 2 3 4; do
  echo "  --- pass $p, the probe's own table and verdict ---"
  sed -n '/runs in one table/,/^PROBE13 RESULT/p' "$tmpd/pass$p.txt" | sed 's/^/  /'
done
echo "  --- record pass again, for the same reading ---"
sed -n '/=== the five runs in one table/,/^PROBE13 RESULT/p' "$tmpd/rec.txt" | sed 's/^/  /'
echo
echo "  K5 first appears in pass 2, so pass 1 has four runs.  Pass 2's K5 ended at 0x00000001."
echo "  What that pass records about its own config is nothing: the line 'config Renderer in force"
echo "  at run time' appears 0 times in pass 1 and pass 2, and 5 times in pass 3, pass 4 and the"
echo "  record pass (counted below), so the probe that ran pass 2 never said which Renderer value"
echo "  a run started with.  Two other counts tell what that K5 did: pass 2 is the only pass with"
echo "  two SDL_CreateWindow failures, and its K5 ended on the same status as its K4, the run that"
echo "  asks for the OpenGL presenter on a video driver that cannot give it a context.  Pass 3's K5"
echo "  and the record pass's K5, both with 'software' echoed as the value in force, reached 276"
echo "  frames.  So pass 2's K5 is not a measurement of the {software presenter, dummy video} cell."
printf '  %-42s %s\n' "pass" "'config Renderer in force' lines"
for p in 1 2 3 4; do
  printf '  %-42s %s\n' "pass $p" "$(grep -c 'config Renderer in force' "$tmpd/pass$p.txt")"
done
printf '  %-42s %s\n' "record pass" "$(grep -c 'config Renderer in force' "$tmpd/rec.txt")"
printf '  %-42s %s\n' "SDL_CreateWindow failures per pass" ""
for p in 1 2 3 4; do
  printf '  %-42s %s\n' "pass $p" "$(grep -c 'SDL_CreateWindow FAILED' "$tmpd/pass$p.txt")"
done
printf '  %-42s %s\n' "record pass" "$(grep -c 'SDL_CreateWindow FAILED' "$tmpd/rec.txt")"
echo
echo "  --- pass 2's K5 block, and the block of the run before it in the same pass ---"
sed -n '/^=== run K5:/,/^$/p' "$tmpd/pass2.txt" | sed 's/^/  /'
sed -n '/^=== run K4:/,/^$/p' "$tmpd/pass2.txt" | sed 's/^/  /'
echo "  --- pass 3's K5 block, the same cell with the config echo in place ---"
sed -n '/^=== run K5:/,/^$/p' "$tmpd/pass3.txt" | sed 's/^/  /'
echo
echo "  --- the tee-log names each pass's fetch step picked up, as they sit on disk ---"
for p in 1 2 3 4; do
  printf '  pass %s: ' "$p"
  (cd "$root/tests/out/winprobe/raw/console-pass$p" && ls -1 K*.log | tr '\n' ' ')
  echo
done
printf '  record pass: '
(cd "$rb" && ls -1 K*.log | tr '\n' ' '); echo
echo "  The double K in the pass 1/2/3 names is the tee bug this probe was rebuilt to fix: those"
echo "  three fetches carry the previous pass's logs beside their own, and pass 2 and pass 3 also"
echo "  still hold *.utf8 files, conversions made by hand while this round was being read.  The"
echo "  record pass is the only fetch whose log directory held that pass's runs and nothing else,"
echo "  and no section of this witness reads a .utf8 file or a KK-named file."
echo "  --- one pass, pass 4, recorded the cleanup that removes an earlier pass's logs ---"
sed -n '/removing this probe.s log files/,/^host:/p' "$tmpd/pass4.txt" | grep -v '^host:' | sed 's/^/  /'
printf '  "removing this probe%ss log files" lines per pass: %s %s %s %s record=%s\n' "'" \
  "$(grep -c "removing this probe.s log files" "$tmpd/pass1.txt")" \
  "$(grep -c "removing this probe.s log files" "$tmpd/pass2.txt")" \
  "$(grep -c "removing this probe.s log files" "$tmpd/pass3.txt")" \
  "$(grep -c "removing this probe.s log files" "$tmpd/pass4.txt")" \
  "$(grep -c "removing this probe.s log files" "$tmpd/rec.txt")"
echo "  --- what the record pass logged instead, in its own words ---"
grep 'is empty at probe start' "$tmpd/rec.txt" | sed 's/^/  /'
echo

echo "=== 8. the fault site, decoded out of the fetched driver file ==="
echo "  objdump reads this PE as coff-x86-64 at its preferred image base, so a printed address"
echo "  0x180XXXXXX is module offset 0xXXXXXX; the dump's addresses are runtime addresses (module"
echo "  base + the same offset), which is why the two sets of numbers line up below."
objdump --version | sed -n '1,2p' | sed 's/^/    /'
dis="$tmpd/dis.txt"
printf '%s\n' "--- the function holding the fault (atio6axx.dll + 0x17425f0 .. +0x174265a)" > "$dis"
objdump -d --triple=x86_64 --start-address=0x1817425f0 --stop-address=0x18174265a "$ati" |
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
b, mnem, ops = lines[BASE + 0x174262A]
show("bytes at module +0x174262A in the file", " ".join(b))
show("instruction at module +0x174262A", "%s %s" % (mnem, (ops or "").split(" #")[0].strip()))
show("section holding it", secname, ".text")
sys.exit(bad)
PY
echo
echo "  --- the dump's own bytes at that offset, and the captured page ---"
sed -n '/^# captured range holding rip/,/^# captured pages compared/p' "$tmpd/dump.txt" |
  grep -A2 '<-- rip' | grep '<-- rip' | sed 's/^/  /'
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
rip = re.search(r"exception address\s+(0x[0-9A-Fa-f]+)\s+(\S+) \+ (0x[0-9A-Fa-f]+)", exc)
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
show("exception [0] (0 names a read)",
     re.search(r"\[0\] (0x[0-9A-Fa-f]{16})", exc).group(1), "0x0000000000000000")
show("exception [1] as recorded", param.group(1))
show("module owning rip", rip.group(2))
show("rip as module offset", rip.group(3))
show("CONTEXT rbx", reg["rbx"])
show("the address `movq 0x10(%rbx), %rcx` reads", "0x%016X" % operand)
show("that address is not the recorded one",
     "confirmed" if operand != int(param.group(1), 16) else "SAME, CHECK BY HAND", "confirmed")
show("rbx is non-canonical (bits 48-63 neither all 0 nor all 1)",
     "yes" if not canonical(rbx) else "NO")
show("operand is non-canonical too", "yes" if not canonical(operand) else "NO")
sys.exit(bad)
PY
echo "  Section 12.1 measured, by attempting reads at ten addresses, that the OS names the"
echo "  all-ones sentinel exactly when the address is non-canonical.  Here the same rule is read"
echo "  out of a crash that really happened: the CONTEXT's rbx is not canonical, the operand that"
echo "  one instruction later would read is a different value from the one the record names, and"
echo "  the value the record names is the all-ones sentinel."
echo
echo "  --- how this fault site compares with the two offsets section 12 pinned ---"
grep 'exception address  0x' "$sec12" | sort -u | sed 's/^/    section 12 dumps:/'
grep 'RVA 0x174262A' "$sec12" | sort -u | sed 's/^/    section 12 asked for:/'
grep 'probe 9H frame 0 \/ the fault' "$sec12" | sed 's/^/    section 12 named:/'
grep -m1 'RVA 0x174262A' "$tmpd/dump.txt" | sed 's/^/    this dump:/'
echo "  So the offset this dump faulted on is the one section 12 could only read out of the PE"
echo "  file - the dump it parsed had no bytes there - and it is a different instruction from the"
echo "  one that dump faulted on."
check "this dump's fault offset, as module + offset" \
  "$(grep -m1 'exception address' "$tmpd/dump.txt" | awk '{print $4, $5, $NF}')" \
  "atio6axx.dll + 0x174262A"
check "the section 12 dump's fault offset (a different instruction)" \
  "$(grep -m1 'exception address  0x' "$sec12" | awk '{print $4, $5, $NF}')" \
  "atio6axx.dll + 0x874C23"
echo

echo "=== 9. WER and the registry: inventoried read-only, before and after ==="
sed -n '/--- WER inventory at probe start ---/,/exe of record, before/p' "$tmpd/rec.txt" |
  grep -v 'exe of record, before' | sed 's/^/  /'
echo "  --- the same inventory after the runs ---"
sed -n '/--- WER inventory after the runs ---/,/=== harvesting/p' "$tmpd/rec.txt" |
  grep -v '=== harvesting' | sed 's/^/  /'
before=$(sed -n '/--- WER inventory at probe start ---/,/exe of record, before/p' "$tmpd/rec.txt" | grep -v 'exe of record, before' | sed -n '2,$p')
after=$(sed -n '/--- WER inventory after the runs ---/,/=== harvesting/p' "$tmpd/rec.txt" | grep -v '=== harvesting' | sed -n '2,$p')
check "the WER inventory lines, before == after" "$before" "$after"
check "WER report dirs named after 'shadowrun'" \
  "$(grep -m1 "names containing 'shadowrun'" "$tmpd/rec.txt" | awk '{print $NF}')" "0"
echo

echo "=== 10. the verdict the box printed, and the last line of each run ==="
tail -1 "$tmpd/rec.txt" | sed 's/^/  /'
for t in 1 2 3 4 5; do
  printf '  K%s last tee-log line: %s\n' "$t" "$(tail -1 "$tmpd/K$t.txt")"
done
echo
echo "  What this witness read: the record pass's probe log, its five tee logs, the four run"
echo "  reports, the harvested post-mortem pair, the four earlier passes' session logs and probe"
echo "  copies, the outside session captures, the fetched driver PE, and section 12's committed"
echo "  witness for the offsets it compares against.  Nothing here needed the box again."
echo
if [ "$bad" -ne 0 ]; then
  echo "CHECK BY HAND: at least one cross-check above did not hold." >&2
  exit 1
fi
exit 0
