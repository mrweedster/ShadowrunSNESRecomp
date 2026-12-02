#!/usr/bin/env bash
# Drive the 2026-11-22 Windows-host probes over SSH and bring the evidence home.
#
#   tests/winprobe/run_on_windows_host.sh
#
# This is the procedure that produced evidence/artifacts/windows_ssh_probes_20261122.md.
# It needs the SSH host alias `win` (password-less, admin) and it RUNS THINGS ON THAT
# BOX: scripted runs of the shipped exe, one run with a ROM this build must refuse, one
# save-state round trip, and two cold-boot control runs.  It writes only under
# C:\SR\probe there, snapshotting what it edits (probe 1) and putting the tree back by
# digest (probe 4) -- read the four .ps1 files in this directory before running it.
#
# The witness itself (tests/winprobe/witness.sh) does not need the box: it re-hashes and
# re-compares what this script fetched.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw"
out="$root/tests/out/winprobe"
mkdir -p "$raw"

echo "== staging the procedure on C:\\SR\\probe"
ssh win 'powershell -NoProfile -Command "New-Item -ItemType Directory -Force -Path C:\SR\probe\roms,C:\SR\probe\logs,C:\SR\probe\dumps,C:\SR\probe\dumps-ctrl,C:\SR\probe\dumps-pair | Out-Null; Write-Output dirs_ok"'
scp -q "$root"/tests/winprobe/01_snapshot_gamepad.ps1 \
      "$root"/tests/winprobe/02_savestate_and_gate.ps1 \
      "$root"/tests/winprobe/03_cold_boot_control.ps1 \
      "$root"/tests/winprobe/04_restore_tree_and_verify.ps1 \
      "$root"/tests/winprobe/05_clean_savestate_pair.ps1 \
      win:'C:/SR/probe/'

echo "== the unregistered image: built here, so its digest is known before it travels"
python3 - "$root" "$raw" <<'PY'
import hashlib, pathlib, sys
root, raw = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
src = pathlib.Path('/Users/wee/Documents/work/ports/ShadowrunSNESRecomp/Shadowrun (USA).sfc')
b = bytearray(src.read_bytes())
print('  USA dump  sha256', hashlib.sha256(b).hexdigest(), len(b), 'B')
orig = b[0]
b[0] ^= 0xFF
dst = raw / 'unregistered.sfc'
dst.write_bytes(bytes(b))
print('  mutated byte 0x0 %02x -> %02x, sha256 %s, %d B' % (orig, b[0], hashlib.sha256(bytes(b)).hexdigest(), dst.stat().st_size))
PY
scp -q "$raw/unregistered.sfc" win:'C:/SR/probe/roms/unregistered.sfc'
ssh win 'powershell -NoProfile -Command "(Get-FileHash C:\SR\probe\roms\unregistered.sfc -Algorithm SHA256).Hash.ToLower(); (Get-Item C:\SR\probe\roms\unregistered.sfc).Length"'

echo "== probe 1: snapshot the tree as found, then one scripted run with the pad plugged in"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\01_snapshot_gamepad.ps1'

echo "== probe 2: the refused ROM, then the save-state round trip, then restore"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\02_savestate_and_gate.ps1'

echo "== probe 3: the cold-boot control for the save-state result (run twice: the witness"
echo "   compares the digests the box printed with the bytes of the dumps fetched back)"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\03_cold_boot_control.ps1 > C:\SR\probe\logs\D_control.log 2>&1'
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\03_cold_boot_control.ps1 >> C:\SR\probe\logs\D_control.log 2>&1'

echo "== probe 5: the clean save-state pair -- slot file deleted before run 1 boots, so the"
echo "   boot load in run 1 is provably a no-op"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\05_clean_savestate_pair.ps1 > C:\SR\probe\logs\F_pair.log 2>&1'

echo "== probe 6: real video and audio drivers (this dies, on purpose) and the report-copy trap"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\06_real_driver_crash_and_report_trap.ps1 > C:\SR\probe\logs\G_probe6.log 2>&1'

echo "== probe 4: put the box back as probe 1 found it, and prove it by digest"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\04_restore_tree_and_verify.ps1 > C:\SR\probe\logs\E_restore.log 2>&1'

echo "== fetching everything back"
scp -q win:'C:/SR/probe/A_gamepad_usa.log' \
      win:'C:/SR/probe/logs/B_unregistered_rom.log' \
      win:'C:/SR/probe/logs/C1_saveslot.log' \
      win:'C:/SR/probe/logs/C2_loadslot.log' \
      win:'C:/SR/probe/logs/D_control.log' \
      win:'C:/SR/probe/logs/E_restore.log' \
      win:'C:/SR/probe/logs/F_pair.log' \
      win:'C:/SR/probe/*.report.json' "$raw/"
scp -q win:'C:/SR/probe/dumps/pre.wram.bin' win:'C:/SR/probe/dumps/pre.vram.bin' \
      win:'C:/SR/probe/dumps/pre.cgram.bin' win:'C:/SR/probe/dumps/pre.oam.bin' \
      win:'C:/SR/probe/dumps/pre.sram.bin' win:'C:/SR/probe/dumps/post.wram.bin' \
      win:'C:/SR/probe/dumps/post.vram.bin' win:'C:/SR/probe/dumps/post.cgram.bin' \
      win:'C:/SR/probe/dumps/post.oam.bin' win:'C:/SR/probe/dumps/post.sram.bin' \
      win:'C:/SR/probe/dumps/pre.info.json' win:'C:/SR/probe/dumps/post.info.json' \
      win:'C:/SR/probe/dumps/pre.regs.json' win:'C:/SR/probe/dumps/post.regs.json' "$raw/"
scp -q win:'C:/SR/probe/dumps-ctrl/ctrl.wram.bin' win:'C:/SR/probe/dumps-ctrl/ctrl.vram.bin' \
      win:'C:/SR/probe/dumps-ctrl/ctrl.cgram.bin' win:'C:/SR/probe/dumps-ctrl/ctrl.oam.bin' \
      win:'C:/SR/probe/dumps-ctrl/ctrl.sram.bin' win:'C:/SR/probe/dumps-ctrl/ctrl.info.json' "$raw/"
scp -q win:'C:/SR/probe/dumps-pair/pre3.wram.bin' win:'C:/SR/probe/dumps-pair/pre3.vram.bin' \
      win:'C:/SR/probe/dumps-pair/pre3.cgram.bin' win:'C:/SR/probe/dumps-pair/pre3.oam.bin' \
      win:'C:/SR/probe/dumps-pair/pre3.sram.bin' win:'C:/SR/probe/dumps-pair/pre3.info.json' \
      win:'C:/SR/probe/dumps-pair/pre3.regs.json' \
      win:'C:/SR/probe/dumps-pair/post3.wram.bin' win:'C:/SR/probe/dumps-pair/post3.vram.bin' \
      win:'C:/SR/probe/dumps-pair/post3.cgram.bin' win:'C:/SR/probe/dumps-pair/post3.oam.bin' \
      win:'C:/SR/probe/dumps-pair/post3.sram.bin' win:'C:/SR/probe/dumps-pair/post3.info.json' \
      win:'C:/SR/probe/dumps-pair/post3.regs.json' "$raw/"
scp -q win:'C:/SR/probe/01_snapshot_gamepad.ps1' win:'C:/SR/probe/02_savestate_and_gate.ps1' \
      win:'C:/SR/probe/03_cold_boot_control.ps1' win:'C:/SR/probe/04_restore_tree_and_verify.ps1' \
      win:'C:/SR/probe/05_clean_savestate_pair.ps1' \
      win:'C:/SR/probe/script_pre.txt' win:'C:/SR/probe/script_post.txt' \
      win:'C:/SR/probe/script_ctrl.txt' win:'C:/SR/probe/script_pair_pre.txt' \
      win:'C:/SR/probe/script_pair_post.txt' "$raw/"

echo "== the witness, from the fetched files only"
bash "$root/tests/winprobe/witness.sh" > "$out/ssh_probes_20261122.log"
echo "== wrote $out/ssh_probes_20261122.log"
