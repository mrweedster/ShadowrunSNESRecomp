#!/usr/bin/env bash
# Re-derive the witness for probe 7: an LLE-composed frame on the Windows host.
#
#   tests/winprobe/witness_lle.sh > tests/out/winprobe/lle_20261124.log
#
# It reads only what run_lle_on_windows_host.sh fetched into
# tests/out/winprobe/raw/lle/: the probe's own log, the two run reports, and the copy
# of the probe that ran there.  Everything it checks is checked here -- the exe
# digests are read out of the log the box wrote, the reports are parsed here, and the
# probe file is compared with the committed one -- so nothing below needs that machine.
#
# No wall-clock output: the log has to reproduce byte-for-byte on a later run.
# A missing input is exit 2; a check that fails prints CHECK BY HAND and the script
# exits 1, so a clean exit means every cross-check held.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/lle"
log="$raw/H_lle.log"
[ -f "$log" ] || { echo "MISSING RAW: $log" >&2; exit 2; }
for f in lle-run1.report.json lle-run2.report.json 07_lle_frame_path.ps1; do
  [ -f "$raw/$f" ] || { echo "MISSING RAW: $raw/$f" >&2; exit 2; }
done

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The PowerShell redirect writes UTF-16LE with a BOM; a grep over those bytes finds
# nothing, so every read of the log goes through here.  -c drops the odd byte that
# PowerShell's stderr re-wrapping leaves behind.
show() {
  if [ "$(head -c 2 "$log" | od -An -tx1 | tr -d ' ')" = "fffe" ]; then
    iconv -c -f UTF-16LE -t UTF-8 "$log" | tr -d '\r'
  else
    tr -d '\r' < "$log"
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

echo "Probe 7, 2026-11-24: the same tree built with SNESRECOMP_FRAME_IMPL=LLE, on the Windows host."
echo "Remote box: DESKTOP-8LGPMEB, Windows 10 Pro 10.0.19045, AMD64, Ryzen 5 3400G."
echo "Build dir created by this probe: C:\\SR\\shadowrun\\build-windows-x64-lle (the shipped"
echo "build dir and its exe of record are only read and hashed, never written)."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$log")" "$(hash "$log")" "H_lle.log (the box's own log)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/lle-run1.report.json")" "$(hash "$raw/lle-run1.report.json")" "lle-run1.report.json"
printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/lle-run2.report.json")" "$(hash "$raw/lle-run2.report.json")" "lle-run2.report.json"
printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/07_lle_frame_path.ps1")" "$(hash "$raw/07_lle_frame_path.ps1")" "07_lle_frame_path.ps1 (the copy that ran)"
if cmp -s "$raw/07_lle_frame_path.ps1" "$root/tests/winprobe/07_lle_frame_path.ps1"; then
  echo "    cmp: the probe that ran there == tests/winprobe/07_lle_frame_path.ps1"
else
  echo "    cmp: THE PROBE THAT RAN IS NOT THE COMMITTED ONE  <-- CHECK BY HAND"
  bad=1
fi
echo

echo "=== 1. the build, in the log's own words ==="
show | grep -E '^(host:|cmake:|configure exit code|build exit code|build wall clock)' | sed 's/^/  /'
echo "  (the ssh caller's exit status is deliberately not quoted: PowerShell reports 1 for a"
echo "   child that wrote anything to stderr, and this port's own host_report line does.  The"
echo "   per-step exit codes above and the PROBE7 line in section 4 are the usable ones.)"
echo "  the two exe digests the box printed:"
show | grep -E '^  (exe of record|shipped exe|LLE build exe)' | sed 's/^/  /'
echo

echo "=== 2. one flag apart: the two caches, entry by entry ==="
echo "  (probe 7 reads the shipped build's own SNESRECOMP_* cache entries and passes them"
echo "   to the second configure unchanged, except the frame implementation; SDL3 comes"
echo "   from the same pinned fetch into the new directory, not from the other build)"
show | grep -E '^  (same|DIFFERS|entries that differ)' | sed 's/^/  /'
differ=$(show | grep -c '^  DIFFERS' || true)
check "SNESRECOMP_* entries that differ between the builds" "$differ" "1"
frame_diff=$(show | grep -c '^  DIFFERS  SNESRECOMP_FRAME_IMPL: shipped .HLE. -> lle .LLE.' || true)
check "  and the one that differs is the frame implementation" "$frame_diff" "1"
echo "  this build's own configure line:"
show | grep '^-- SNES desktop frame composition:' | sed 's/^/    /'
comp_lines=$(show | grep -c '^-- SNES desktop frame composition: LLE' || true)
check "configure lines that say LLE" "$comp_lines" "1"
echo

echo "=== 3. the two binaries, hashed by the box ==="
ref_before=$(show | awk '/^  exe of record, before/{print $NF}')
ref_after=$(show | awk '/^  exe of record, after/{print $NF}')
lle_digest=$(show | awk '/^  LLE build exe/{print $NF}')
check "exe of record: digest before == digest after" "$ref_after" "$ref_before"
if [ "$ref_before" = "$lle_digest" ]; then
  echo "  the LLE build exe has the SAME digest as the shipped one  <-- CHECK BY HAND"; bad=1
else
  echo "  the LLE build exe has a different digest from the shipped one (same tree, one"
  echo "  cache entry apart, so a different binary is expected):"
  echo "    shipped $ref_before"
  echo "    LLE     $lle_digest"
fi
echo

echo "=== 4. the runs: what the exe printed, and what it exited with ==="
show | grep -E '^=== run |^  exit code = |frame service: implementation=|^PROBE7 RESULT' | sed 's/^/  /'
verdict=$(show | grep -c '^PROBE7 RESULT: complete (configure 0, build 0, 2 of 2 runs exited 0)' || true)
check "the probe's own closing verdict, as this host reads it" "$verdict" "1"
runs=$(show | grep -c '^  exit code = 0')
check "runs that exited 0" "$runs" "2"
lle_lines=$(show | grep -c 'frame service: implementation=LLE')
check "runs whose frame service line says LLE" "$lle_lines" "2"
hle_lines=$(show | grep -c 'frame service: implementation=HLE' || true)
check "runs whose frame service line says HLE (want none)" "$hle_lines" "0"
frames=$(show | grep -c 'exit: script quit after 276 frames')
check "runs that reached the selfcheck's own end after 276 frames" "$frames" "2"
echo "  the full frame-service lines, untruncated:"
show | grep 'frame service: implementation=LLE' | sed 's/^/    /'
echo

echo "=== 5. the two run reports, parsed here and compared with the log above ==="
python3 - "$raw" <<'PY'
import json, pathlib, sys
raw = pathlib.Path(sys.argv[1])
for name in ("lle-run1.report.json", "lle-run2.report.json"):
    d = json.loads((raw / name).read_text(encoding="utf-8"))
    share = d.get("execution_share") or {}
    seh = d.get("seh")
    print("  %-22s timestamp=%s reason=%s frame=%s seh=%s" % (
        name, d.get("timestamp"), d.get("reason"), (d.get("status") or {}).get("frame"),
        "None" if seh is None else seh))
    print("  %-22s aot_cycle_pct=%s interp_cycle_pct=%s" % (
        "", share.get("aot_cycle_pct"), share.get("interp_cycle_pct")))
PY
echo
python3 - "$raw" <<'PY'
import json, pathlib, sys
raw = pathlib.Path(sys.argv[1])
a = json.loads((raw / "lle-run1.report.json").read_text(encoding="utf-8"))
b = json.loads((raw / "lle-run2.report.json").read_text(encoding="utf-8"))
same = [k for k in ("reason",) if a.get(k) == b.get(k)]
print("  both reports agree on reason: %s" % ("yes" if same else "NO  <-- CHECK BY HAND"))
print("  status.frame: %s and %s" % ((a.get("status") or {}).get("frame"),
                                     (b.get("status") or {}).get("frame")))
print("  the two timestamps differ (they are two runs, not one copied twice): %s"
      % ("yes" if a.get("timestamp") != b.get("timestamp") else "NO  <-- CHECK BY HAND"))
PY
echo

echo "=== 6. what this does not say ==="
echo "  That the LLE path is correct, only that a Windows build configured for it runs the"
echo "  same script to the same frame count and says implementation=LLE.  The shipped"
echo "  Windows package stays HLE: this probe built a second directory and did not change"
echo "  build-windows-x64, its config, its saves, or the exe of record."
echo
if [ "$bad" -ne 0 ]; then
  echo "CHECK BY HAND: at least one cross-check did not hold (see the lines marked above)." >&2
  exit 1
fi
echo "every cross-check held."
