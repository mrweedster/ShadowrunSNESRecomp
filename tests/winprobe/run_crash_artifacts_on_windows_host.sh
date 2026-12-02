#!/usr/bin/env bash
# Drive probe 11 on the Windows host: inventory the post-mortem artifacts the
# section 8.5 crash left on disk (the minidump the process wrote itself, the driver file
# that owns both fault offsets, and win32u.dll), then fetch them read-only so the
# decode can be done offline.  Nothing on the box is written by probe 11 itself:
# the only writes are C:\SR\probe\<the staged ps1> and its log.
#
#   tests/winprobe/run_crash_artifacts_on_windows_host.sh
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_crash_artifacts.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw"
out="$root/tests/out/winprobe"

echo "== clearing probe 11's own log copy (the fetched artifacts are overwritten in place)"
rm -rf "$raw/art"
mkdir -p "$raw/dumps" "$raw/pe" "$raw/art"

echo "== staging probe 11 on C:\\SR\\probe and parsing it there before running it"
scp -q "$root/tests/winprobe/11_crash_artifact_inventory.ps1" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\11_crash_artifact_inventory.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 11: inventory only, every file opened read-only"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\11_crash_artifact_inventory.ps1 > C:\SR\probe\logs\P11_inventory.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8, 9 and 10: the last line of the log is the verdict"

echo "== fetching the log and the copy of the probe that ran"
scp -q win:'C:/SR/probe/logs/P11_inventory.log' \
       win:'C:/SR/probe/11_crash_artifact_inventory.ps1' "$raw/art/"

echo "== fetching the artifacts themselves, read-only (scp never writes a source)"
scp -q win:'C:/SR/shadowrun/build-windows-x64/Release/crash_minidump_20261124_092124.dmp' "$raw/dumps/"
scp -q win:'C:/Windows/System32/DriverStore/FileRepository/c0360470.inf_amd64_b06c374aee20d185/B360357/atio6axx.dll' "$raw/pe/"
scp -q win:'C:/Windows/System32/win32u.dll' "$raw/pe/"

echo "== what landed here"
ls -l "$raw/dumps" "$raw/pe" | sed 's/^/   /'
echo "   sha256 of what landed here:"
shasum -a 256 "$raw/dumps/"* "$raw/pe/"* | sed 's/^/     /'

if iconv -c -f UTF-16LE -t UTF-8 "$raw/art/P11_inventory.log" | tr -d '\r' | grep -q '^PROBE11 RESULT: complete'; then
  echo "   probe 11's own verdict:"
  iconv -c -f UTF-16LE -t UTF-8 "$raw/art/P11_inventory.log" | tr -d '\r' | grep '^PROBE11 RESULT' | sed 's/^/     /'
  echo "   the digests the box reported for the same files (the witness compares them):"
  iconv -c -f UTF-16LE -t UTF-8 "$raw/art/P11_inventory.log" | tr -d '\r' | grep -E 'sha256' | sed 's/^/     /'
else
  echo "   PROBE 11 DID NOT REPORT COMPLETE" >&2
  iconv -c -f UTF-16LE -t UTF-8 "$raw/art/P11_inventory.log" | tr -d '\r' | tail -25 >&2
  exit 1
fi
