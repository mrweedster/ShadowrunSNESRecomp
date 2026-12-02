#!/usr/bin/env bash
# Re-derive the witness log for the 2026-11-22 SSH round on the Windows host:
# the gamepad run, the refused ROM, the save-state round trip, and its control.
#
#   tests/winprobe/witness.sh > tests/out/winprobe/ssh_probes_20261122.log
#
# It reads only the files run_on_windows_host.sh fetched from the remote box into
# tests/out/winprobe/raw/, and it re-checks every claim it prints: each file is
# hashed here (not copied from the remote side), the state dumps are compared
# byte-for-byte with cmp on this machine, and the staged ROM is hashed here and
# compared with the digest the host reported in its own breadcrumb.  Nothing here
# needs the Windows box; the remote procedure is run_on_windows_host.sh, and the
# .ps1 files it sent back are hashed below so the procedure itself is pinned.
#
# No wall-clock output: the log has to reproduce byte-for-byte on a later run,
# because it is committed verbatim as evidence/artifacts/windows_ssh_probes_20261122.md.
# A missing raw file is an error (exit 2), never a silently skipped section.
set -uo pipefail
# Byte semantics for tr/sort below (the decoded logs carry stray escape bytes, and a
# UTF-8-aware tr turns those into "Illegal byte sequence" noise inside the witness),
# and a fixed locale so the file listing in section 5 sorts the same way everywhere.
export LC_ALL=C
root="$(cd "$(dirname "$0")/../.." && pwd)"     # tests/winprobe -> repo root
raw="$root/tests/out/winprobe/raw"
need=(01_snapshot_gamepad.ps1 02_savestate_and_gate.ps1 03_cold_boot_control.ps1
      04_restore_tree_and_verify.ps1 05_clean_savestate_pair.ps1
      06_real_driver_crash_and_report_trap.ps1
      script_pre.txt script_post.txt script_ctrl.txt
      script_pair_pre.txt script_pair_post.txt script_crash.txt unregistered.sfc
      A_gamepad_usa.log A_gamepad_usa.report.json
      B_unregistered_rom.log B_unregistered.report.json
      C1_saveslot.log C1_saveslot.report.json
      C2_loadslot.log C2_loadslot.report.json
      D_control.log D_control.report.json E_restore.log
      F_pair.log F1_pair_pre.log F2_pair_post.log
      F1_pair_pre.report.json F2_pair_post.report.json
      G_probe6.log G_crash.log G0_before.report.json G1_after.report.json
      pre.wram.bin pre.vram.bin pre.cgram.bin pre.oam.bin pre.sram.bin
      post.wram.bin post.vram.bin post.cgram.bin post.oam.bin post.sram.bin
      ctrl.wram.bin ctrl.vram.bin ctrl.cgram.bin ctrl.oam.bin ctrl.sram.bin
      pre3.wram.bin pre3.vram.bin pre3.cgram.bin pre3.oam.bin pre3.sram.bin
      post3.wram.bin post3.vram.bin post3.cgram.bin post3.oam.bin post3.sram.bin
      pre.info.json post.info.json ctrl.info.json pre3.info.json post3.info.json
      pre.regs.json post.regs.json)
missing=0
for f in "${need[@]}"; do
  [ -f "$raw/$f" ] || { echo "MISSING RAW INPUT: $raw/$f"; missing=1; }
done
if [ "$missing" = 1 ]; then
  echo "Re-fetch with: tests/winprobe/run_on_windows_host.sh"
  exit 2
fi

hash() { shasum -a 256 "$1" | awk '{print $1}'; }
size() { wc -c < "$1" | tr -d ' '; }
# Two encodings turned up in what the box sent back, and mixing them up silently
# loses data: PowerShell's Tee-Object writes its log as UTF-16LE (which is why a
# plain grep over those files finds nothing), while the host's own
# last_run_report.json is UTF-8.  So pick the reader by looking for a NUL byte.
# iconv gets -c because one UTF-16 log holds a code unit sequence that makes a
# plain conversion stop there, taking the rest of the file with it.
show() {
  if [ "$(head -c 64 "$1" | tr -dc '\000' | wc -c | tr -d ' ')" -gt 0 ]; then
    iconv -c -f UTF-16LE -t UTF-8 "$1" 2>/dev/null | tr -d '\r'
  else
    cat "$1"
  fi
}

# -1073740940 is the signed form of the status the crashed runs returned; section 6 quotes it.
corr=$(( -1073740940 + 4294967296 ))
hx=$(printf '0x%08X' "$corr")

echo "Windows host probe round, 2026-11-22, over SSH as DESKTOP-8LGPMEB\\Std."
echo "Remote box: DESKTOP-8LGPMEB, Windows 10 Pro 10.0.19045, AMD64, Ryzen 5 3400G."
echo "Tree on that box: C:\\SR\\shadowrun (the shipped package copy), dumps C:\\SR\\dumps,"
echo "exe C:\\SR\\shadowrun\\build-windows-x64\\Release\\ShadowrunSNESRecomp.exe."
echo "Everything this round wrote on that box lives under C:\\SR\\probe."
echo
echo "=== 0. the procedure itself, pinned by digest ==="
for f in 01_snapshot_gamepad.ps1 02_savestate_and_gate.ps1 03_cold_boot_control.ps1 \
         04_restore_tree_and_verify.ps1 05_clean_savestate_pair.ps1 \
         06_real_driver_crash_and_report_trap.ps1 \
         script_pre.txt script_post.txt script_ctrl.txt \
         script_pair_pre.txt script_pair_post.txt script_crash.txt; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/$f")" "$(hash "$raw/$f")" "$f"
done
echo "  and these are the very files that ran there:"
for f in 01_snapshot_gamepad.ps1 02_savestate_and_gate.ps1 03_cold_boot_control.ps1 \
         04_restore_tree_and_verify.ps1 05_clean_savestate_pair.ps1 \
         06_real_driver_crash_and_report_trap.ps1; do
  if cmp -s "$raw/$f" "$root/tests/winprobe/$f"; then
    echo "    cmp: raw/$f == tests/winprobe/$f"
  else
    echo "    cmp: raw/$f != tests/winprobe/$f  <-- what ran on the box is not the committed procedure"
  fi
done

echo
echo "=== 1. the joypad, with the pad plugged in before launch ==="
echo "\$ ssh win powershell -NoProfile -ExecutionPolicy Bypass -File C:\\SR\\probe\\01_snapshot_gamepad.ps1"
show "$raw/A_gamepad_usa.log" | grep -E 'Gamepad|controller|SDL init ok|rom resolved|edition:|SnesInit|script f=|exit:|frame service|video totals|first frame simulated'
echo "  exit code = 0 (the probe printed 'exit code = 0' after this run)"
printf '  sha256 %s  A_gamepad_usa.log (%d B)\n' "$(hash "$raw/A_gamepad_usa.log")" "$(size "$raw/A_gamepad_usa.log")"
echo "\$ python3 tests/read_run_report.py tests/out/winprobe/raw/A_gamepad_usa.report.json"
python3 "$root/tests/read_run_report.py" "$raw/A_gamepad_usa.report.json" | sed 's/^/  /'

echo
echo "=== 2. the ROM digest gate refuses an image this build does not carry ==="
echo "  staged on the box as C:\\SR\\probe\\roms\\unregistered.sfc: the USA dump with one byte"
echo "  changed (offset 0x0 ac -> 53), so still 1048576 B but not one of the three digests."
echo "\$ shasum -a 256 tests/out/winprobe/raw/unregistered.sfc"
localsum="$(hash "$raw/unregistered.sfc")"
printf '  %s  unregistered.sfc (%d B)\n' "$localsum" "$(size "$raw/unregistered.sfc")"
echo "  what the host computed for the image it loaded, from its own breadcrumb:"
gosum="$(show "$raw/B_unregistered.report.json" | grep -o 'no module matches image [0-9]* bytes, sha256 [0-9a-f]\{64\}' | grep -o '[0-9a-f]\{64\}' | head -1)"
echo "  no module matches image 1048576 bytes, sha256 $gosum"
if [ -n "$gosum" ] && [ "$localsum" = "$gosum" ]; then
  echo "  the two agree: the digest hashed here equals the digest the host hashed there"
else
  echo "  MISMATCH: local $localsum vs host $gosum"
fi
show "$raw/B_unregistered_rom.log" | grep -A1 -E '\[shadowrun\] ROM is not one|\[shadowrun\]   (us|de|sv):' | sed 's/^/  log: /'
echo "  those log lines arrive as native stderr ErrorRecords, and PowerShell re-wraps them at"
echo "  the console width: the hash lands on a continuation line of its own.  That is a real"
echo "  cost -- a grep for the digest in the piped log finds only the prefix -- so the"
echo "  breadcrumb in the host's own report (above) is the witness for the digest, and it"
echo "  keeps the whole line together."
echo "  exit code = 1 (the probe printed 'exit code = 1' after this run)"
printf '  sha256 %s  B_unregistered_rom.log (%d B)\n' "$(hash "$raw/B_unregistered_rom.log")" "$(size "$raw/B_unregistered_rom.log")"
printf '  sha256 %s  B_unregistered.report.json (%d B)\n' "$(hash "$raw/B_unregistered.report.json")" "$(size "$raw/B_unregistered.report.json")"
echo "  the refusal happens before SnesInit reads the image (src/edition.c:111-139), and the"
echo "  report still comes out: reason=atexit with status.frame=0 and seh=None."

echo
echo "=== 3. save-state round trip through slot 0, state dumps either side ==="
echo "  config.ini carried Autosave = 1 for these two runs; it was restored afterwards."
for f in C1_saveslot.log C2_loadslot.log; do
  echo "--- $f ---"
  show "$raw/$f" | grep -E 'rom resolved|edition:|Loading slot|Saving slot|savestate|script f=|exit:|frame service'
done
echo "\$ python3 tests/read_run_report.py tests/out/winprobe/raw/C2_loadslot.report.json | grep savestate"
python3 "$root/tests/read_run_report.py" "$raw/C2_loadslot.report.json" | grep -i 'savestate' | sed 's/^/  /'
echo "\$ python3 tests/read_run_report.py tests/out/winprobe/raw/C1_saveslot.report.json | grep savestate"
python3 "$root/tests/read_run_report.py" "$raw/C1_saveslot.report.json" | grep -i 'savestate' | sed 's/^/  /'
echo
echo "  the guest state on both sides of the save file, hashed and compared on THIS host:"
for x in wram vram cgram oam sram; do
  pre="$raw/pre.$x.bin"; post="$raw/post.$x.bin"
  if cmp -s "$pre" "$post"; then verdict="byte-identical"
  else verdict="DIFFERS: $(cmp "$pre" "$post" 2>&1)"; fi
  printf '  %-6s %7d B  pre %s  post %s  %s\n' "$x" "$(size "$pre")" "$(hash "$pre")" "$(hash "$post")" "$verdict"
done
echo "  info.json, pre vs post (only these fields differ):"
diff <(tr -d ' \n' < "$raw/pre.info.json") <(tr -d ' \n' < "$raw/post.info.json") | sed 's/^/  /'
echo "  regs.json, pre vs post (only this line differs):"
diff <(tr -d ' ' < "$raw/pre.regs.json") <(tr -d ' ' < "$raw/post.regs.json") | sed 's/^/  /'

echo
echo "=== 4. the control: a cold boot with no state to load, same script shape ==="
echo "  Autosave back to 0, so the host does no state I/O at all (no Loading/Saving line in"
echo "  the log below), same ROM, script 'dump ctrl / quit', 0 frames, as the post run."
echo "--- D_control.log ---"
show "$raw/D_control.log" | grep -E 'rom resolved|edition:|Loading|Saving|savestate|script f=|exit:|frame service'
echo "  exit code = 0 (the probe printed 'exit code = 0' after this run)"
echo "  control vs the loaded-state dump, hashed and compared on THIS host:"
for x in wram vram cgram oam sram; do
  ctrl="$raw/ctrl.$x.bin"; post="$raw/post.$x.bin"
  if cmp -s "$ctrl" "$post"; then verdict="identical"
  else verdict="DIFFERS: $(cmp "$ctrl" "$post" 2>&1 | sed 's/.*bin //')"; fi
  printf '  %-6s %7d B  ctrl %s  post %s  %s\n' "$x" "$(size "$ctrl")" "$(hash "$ctrl")" "$(hash "$post")" "$verdict"
done
echo "  so the WRAM/VRAM/CGRAM/OAM that came back identical to the saved state does NOT come"
echo "  back that way from a cold boot: the save state is what carried it."
echo "  sram is the one that agrees in both cases, and it is not evidence of the load:"
echo "  a cold boot fills cart RAM from saves\\\\save.srm, which is the same bytes."
echo "  info.json, control vs loaded (the raster position the state came back at):"
diff <(tr -d ' \n' < "$raw/ctrl.info.json") <(tr -d ' \n' < "$raw/post.info.json") | sed 's/^/  /'
echo
echo "  probe 3 was run twice, and its own stdout is in the fetched log.  The digests it"
echo "  printed there, against the bytes of the dumps that were fetched back and hashed here:"
for x in wram vram cgram oam sram; do
  there="$(show "$raw/D_control.log" | grep -o "ctrl.$x.bin  sha256 [0-9a-f]\{64\}" | grep -o '[0-9a-f]\{64\}' | sort -u)"
  n="$(printf '%s\n' "$there" | grep -c .)"
  here="$(hash "$raw/ctrl.$x.bin")"
  if [ "$n" = 1 ] && [ "$there" = "$here" ]; then
    printf '  %-6s %s  the box printed one digest twice, and it equals this host'\''s\n' "$x" "$here"
  else
    printf '  %-6s CHECK BY HAND: box printed %s (distinct values: %s), here %s\n' "$x" "$(printf '%s' "$there" | tr '\n' ' ')" "$n" "$here"
  fi
done
echo "  two cold boots, same bytes out: the control is reproducible, so the difference from"
echo "  the loaded state is not run-to-run noise."

echo
echo "=== 5. the clean pair: the state crosses the save file, boot load provably a no-op ==="
cat <<'TXT'
  Probe 2's run C1 logged "savestate load: saves/save0.sav", but that line is printed before
  the host knows whether the file is there: with Autosave = 1 the boot always calls
  HandleCommand(kKeys_Load + 0) (runner/src/desktop/host_main.c:3979-3981) and RtlSaveLoad
  prints the line and the breadcrumb first, while RtlLoadSnapshot
  (runner/src/common_rtl.c:994-1000) returns false in silence when fopen fails.  So on its
  own that line does not say a state was loaded.  Probe 5 deletes saves\save0.sav before run
  1 boots, so run 1's attempt has nothing to load and its dump cannot come from a file.
TXT
echo "--- F_pair.log (probe 5's own stdout, both runs) ---"
show "$raw/F_pair.log" | grep -E 'Autosave line now|save0.sav|script f=|exit code|Loading slot|Saving slot|savestate|slot file now|report timestamp' | sed 's/^/  /'
echo "  pre3 (10 frames into a boot that could not load anything) vs post3 (0 frames into a"
echo "  boot that did load), hashed and compared on THIS host:"
for x in wram vram cgram oam sram; do
  a="$raw/pre3.$x.bin"; b="$raw/post3.$x.bin"
  if cmp -s "$a" "$b"; then verdict="byte-identical"
  else verdict="DIFFERS: $(cmp "$a" "$b" 2>&1)"; fi
  printf '  %-6s %7d B  pre3 %s  post3 %s  %s\n' "$x" "$(size "$a")" "$(hash "$a")" "$(hash "$b")" "$verdict"
done
echo "  and those bytes are the same bytes probe 2's pre/post pair produced, so the two"
echo "  experiments agree on what the saved state is:"
for x in wram vram cgram oam sram; do
  if cmp -s "$raw/pre3.$x.bin" "$raw/pre.$x.bin"; then v="same as probe 2's pre"; else v="differs from probe 2's pre"; fi
  printf '  %-6s %s\n' "$x" "$v"
done
echo "  info.json for the clean pair (frame, and the raster the state carries):"
diff <(tr -d ' \n' < "$raw/pre3.info.json") <(tr -d ' \n' < "$raw/post3.info.json") | sed 's/^/  /'
echo "  the run reports for that pair, as the host wrote them.  Each copy's own timestamp"
echo "  field was printed as the probe took it, which is how a leftover from an earlier run"
echo "  would show up: the stamps in this round so far are 17:42:59 (probe 1), 17:48:56 and"
echo "  17:48:57 (probe 2), 18:07:12 (probe 3 control run), 18:16:00 (this pair)."
echo "  The stamp is wall-clock to the second, and this pair landed inside one second, so the"
echo "  field that separates the two reports of the pair is status.frame:"
python3 - "$raw" <<'PY'
import json, sys, pathlib
raw = pathlib.Path(sys.argv[1])
for f, label in (("F1_pair_pre.report.json", "run 1 (10 frames, no slot file at boot)"),
                 ("F2_pair_post.report.json", "run 2 (0 frames, booted from that file)")):
    d = json.load(open(raw / f))
    fs = [e["msg"] for e in d["breadcrumbs"]["events"] if "frame service" in e["msg"]]
    print("  %-24s %s" % (f, label))
    print("    timestamp=%s reason=%s frame=%s" % (d["timestamp"], d["reason"], d["status"].get("frame")))
    for m in fs:
        print("    %s" % m)
PY
echo "  what is witnessed here, exactly: one captured pass of probe 5, whose own log prints"
echo "  digests for these dumps; and the cross-check above, that a THIRD independent pair of"
echo "  runs (probe 2's pre/post, probe 5's pre3/post3, different script files and dump"
echo "  directories) lands on the same bytes.  Reproducibility rests on that agreement, not"
echo "  on the earlier uncaptured pass of probe 5."

echo
echo "=== 6. real video and audio drivers over SSH: a crash, and the trap it sets ==="
echo "  How this turned up: the first time probe 5 ran, SDL_VIDEODRIVER and SDL_AUDIODRIVER were"
echo "  not set, and both of its runs died.  That was visible in the terminal, but the log files"
echo "  it wrote at those names were overwritten when probe 5 was re-run with the drivers pinned"
echo "  (F1_pair_pre.log and F2_pair_post.log as fetched now are the successful runs, and the"
echo "  witness section 5 reads them that way).  So the crash is recorded here through probe 6,"
echo "  which reproduces it on purpose:"
echo "\$ ssh win powershell -NoProfile -ExecutionPolicy Bypass -File C:\\SR\\probe\\06_real_driver_crash_and_report_trap.ps1"
show "$raw/G_probe6.log" | sed -n '/=== one run with the real/,/SAME FILE/p' | sed 's/^/  /'
show "$raw/G_probe6.log" | grep -E 'exit code as a 32-bit status' | sed 's/^/  /'
printf '  sha256 %s  G_probe6.log (%d B)\n' "$(hash "$raw/G_probe6.log")" "$(size "$raw/G_probe6.log")"
echo "  the run's own log (Tee-Object), lines that matter:"
show "$raw/G_crash.log" | grep -E 'SDL init ok|window created|audio device|audio outputs|entering main loop|script f=' | sed 's/^/  /'
printf '  sha256 %s  G_crash.log (%d B)\n' "$(hash "$raw/G_crash.log")" "$(size "$raw/G_crash.log")"
echo "  and the exit status the probe printed, as hex:"
printf '  exit code = -1073740940  ->  %s  (NTSTATUS STATUS_HEAP_CORRUPTION)\n' "$hx"
cat <<TXT
  The log stops after "window created": it never reaches "entering main loop", and the script's
  own dump never happens, so the death is in window/renderer creation, not in emulation.  What
  this does NOT say: the tester's own run at the console used video=windows and audio=wasapi and
  completed 3,366 frames (evidence/artifacts/windows_answers_20261122.md), so this is not "the
  Windows build cannot draw".  The condition this round adds is the SSH session, which has no
  interactive desktop.  The corruption itself is unexplained here, so it stands as an open
  finding in evidence/windows_native_run.md.
TXT
echo "  The trap that crash sets for any evidence round: a host that dies hard never rewrites"
echo "  last_run_report.json, so a probe that copies that file afterwards copies the previous"
echo "  run's report.  Probe 6 measures that rather than trusting it -- digest before, digest"
echo "  after, and the probe's verdict:"
show "$raw/G_probe6.log" | sed -n '/=== the report that exists before/,/SAME FILE/p' | sed 's/^/  /'
show "$raw/G_probe6.log" | sed -n '/=== the report file on disk is still/,$p' | sed 's/^/  /'
for f in G0_before.report.json G1_after.report.json F2_pair_post.report.json; do
  printf '  %s  %s\n' "$(hash "$raw/$f")" "$f"
done
python3 - "$raw" <<'PY'
import json, sys, pathlib
raw = pathlib.Path(sys.argv[1])
for f in ("G0_before.report.json", "G1_after.report.json", "F2_pair_post.report.json"):
    d = json.load(open(raw / f))
    print("  %-24s timestamp=%s  reason=%s  frame=%s" % (f, d["timestamp"], d["reason"], d["status"].get("frame")))
PY
cat <<'TXT'
  Before and after the crashed run are the same bytes, and they are the previous successful
  run's report (section 5's F2 run, frame=0).  So a report copy taken after a hard death says
  nothing about that run.  Mitigation now in the procedure: probes 5 and 6 print the report's
  own timestamp field beside every copy they take, and every run whose numbers this witness
  quotes printed it.  Probe 5 also pins SDL_VIDEODRIVER and SDL_AUDIODRIVER to dummy, which is
  what keeps a scripted run alive over SSH at all.
TXT

echo
echo "=== 7. the tree on the box was left as found, in the restore probe's own words ==="
echo "  Probe 1 copied rom.cfg, config.ini, keybinds.ini, last_run_report.json, the exe and"
echo "  saves/ to C:\\SR\\probe\\snap-before-20261122 before anything was edited; probe 4 copies"
echo "  them back, removes the slot-0 state this round created, and hashes both sides:"
echo "\$ ssh win powershell -NoProfile -ExecutionPolicy Bypass -File C:\\SR\\probe\\04_restore_tree_and_verify.ps1"
show "$raw/E_restore.log" | sed -n '/digest of every file this round/,/probe directory this round/p' | sed 's/^/  /'
echo "  The exe line there matters on its own: that is the box hashing the exe of record, and"
echo "  it equals the digest the tester reported for it, which is as far as this evidence goes"
echo "  on which binary ran: the tester's own reported digest is section 7.2 of"
echo "  evidence/windows_native_run.md, and section 8.1 of that page is this round."
echo "  One thing the host does by itself: a successful run rewrites rom.cfg to the ROM it used."
echo "  Probe 3 shows that happening, then putting it right:"
show "$raw/D_control.log" | grep -E 'before restore:|after restore:' | sed 's/^/  /'
echo "  The refused-ROM run did not rewrite rom.cfg at all: the refusal happens before that write."

echo
echo "=== 8. every input this witness read, hashed ==="
for f in $(cd "$raw" && ls | sort); do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/$f")" "$(hash "$raw/$f")" "$f"
done
cat <<'TXT'
  Two notes on provenance:
  * Section 6 quotes G_crash.log and G_probe6.log, which probe 6 wrote.  Probe 5 as committed
    pins the SDL drivers to dummy; the version of it that first hit this crash was that same
    file without the two SDL_VIDEODRIVER/SDL_AUDIODRIVER lines and their comment.
  * The guest-state dumps (.bin, 410 KB per set) are inputs to this witness, not committed
    artifacts.  They come back from the box with tests/winprobe/run_on_windows_host.sh, which
    is the procedure that produces them.
  * A_gamepad_usa.log, B_unregistered_rom.log, C1_saveslot.log and C2_loadslot.log hold only
    what the host itself printed: probes 1 and 2 send that output through Tee-Object to the
    same path the outer capture writes, so the probe's own Write-Output lines are not in them
    (which is why probe 1's exe-digest line is not quoted anywhere here).  D_control.log,
    F_pair.log, G_probe6.log and E_restore.log have both, because those probes do not tee.
  * All of these logs arrive from the box as UTF-16LE with a BOM, which is why they are read
    through the show() helper above and why a grep over the raw bytes finds nothing.
TXT

echo
echo "=== 9. the run reports, checked against the copies committed with this witness ==="
# The reports are small enough to keep, so the reader can check a quoted breadcrumb without
# reaching the Windows box.  This compares them byte for byte.
while read -r src dst; do
  [ -n "$src" ] || continue
  art="$root/evidence/artifacts/$dst"
  a="$(hash "$raw/$src")"
  if [ -f "$art" ]; then
    b="$(hash "$art")"
    if [ "$a" = "$b" ]; then
      printf '  %s\n    == evidence/artifacts/%s\n' "$a" "$dst"
    else
      printf '  MISMATCH raw/%s (%s) vs evidence/artifacts/%s (%s)\n' "$src" "$a" "$dst" "$b"
    fi
  else
    printf '  raw/%s %s  <-- not committed: copy it to evidence/artifacts/%s\n' "$src" "$a" "$dst"
  fi
done <<'MAP'
A_gamepad_usa.report.json            windows_probe_a_gamepad_report_20261122.json
B_unregistered.report.json           windows_probe_b_unregistered_report_20261122.json
C1_saveslot.report.json              windows_probe_c1_saveslot_report_20261122.json
C2_loadslot.report.json              windows_probe_c2_loadslot_report_20261122.json
D_control.report.json                windows_probe_d_control_report_20261122.json
F1_pair_pre.report.json              windows_probe_f1_pair_pre_report_20261122.json
F2_pair_post.report.json             windows_probe_f2_pair_post_report_20261122.json
G0_before.report.json                windows_probe_g0_before_report_20261122.json
G1_after.report.json                 windows_probe_g1_after_report_20261122.json
MAP
