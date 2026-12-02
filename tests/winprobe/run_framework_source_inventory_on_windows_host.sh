#!/usr/bin/env bash
# Drive probe 20 on the Windows host: one read-only pass over the box's two checkouts and two build
# trees, then a fetch of (a) this round's own records, (b) the staged copies of every framework and port
# source file the round digested, and (c) probe 19's post-mortem set, so the offline witness can read
# the same bytes the box's words describe.
#
#   tests/winprobe/run_framework_source_inventory_on_windows_host.sh
#
# The shipped Release tree and its config.ini, keybinds.ini and rom.cfg, the shipped saves, the ROM
# copies in C:\SR\dumps, both checkouts, both build trees, the WER directories and the registry are only
# ever read: this round makes no copy of the Release directory and changes no setting anywhere.  The only
# writes are C:\SR\probe\p20src (the staged source copies) and C:\SR\probe\p20out (unused by the probe
# itself, kept for symmetry with earlier rounds).
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_framework_sources.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/sources"
out="$root/tests/out/winprobe"

echo "== clearing this round's previous fetch and its scratch on the box (probe 19's crash set is fetched here, then stays)"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "Remove-Item -LiteralPath C:\SR\probe\p20src,C:\SR\probe\p20out -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath C:\SR\probe\p20_session.log -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== staging probe 20 on C:\\SR\\probe and parsing it before running it"
scp -q "$root/tests/winprobe/20_framework_source_inventory.ps1" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\20_framework_source_inventory.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 20: the read-only inventory pass"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\20_framework_source_inventory.ps1 > C:\SR\probe\p20_session.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-19: the last line of the log is the verdict"

echo "== fetching the pass log, the copy of the probe that ran, every staged source file, and probe 19's post-mortem set"
scp -q win:'C:/SR/probe/p20_session.log' "$raw"/
scp -q win:'C:/SR/probe/20_framework_source_inventory.ps1' "$raw"/
scp -q -r win:'C:/SR/probe/p20src/' "$raw"/p20src/
scp -q -r win:'C:/SR/probe/p19crash/' "$raw"/p19crash/
scp -q -r win:'C:/SR/probe/p19pe/' "$raw"/p19pe/

echo "== what came back"
find "$raw" -type f | sed "s|$raw/||" | sort | head -60
echo "   fetched files: $(find "$raw" -type f | wc -l | tr -d ' ')  bytes: $(find "$raw" -type f -exec cat {} + | wc -c | tr -d ' ')"
echo
echo "the witness needs no box: tests/winprobe/witness_framework_sources.sh"
