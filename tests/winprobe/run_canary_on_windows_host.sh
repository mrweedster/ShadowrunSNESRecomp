#!/usr/bin/env bash
# Drive probe 10 on the Windows host: compile the address-canary helper with the
# in-box C# compiler and read one byte at each of a fixed list of addresses, so
# the OS exception record shows what Windows reports for canonical versus
# non-canonical read faults.  Nothing outside C:\SR\probe is written.
#
#   tests/winprobe/run_canary_on_windows_host.sh
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_canary.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/canary"

echo "== clearing probe 10's previous fetches, and its work directory on the box"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "if (Test-Path C:\SR\probe\canary) { Remove-Item -LiteralPath C:\SR\probe\canary -Recurse -Force; Write-Output removed } else { Write-Output absent }"'

echo "== staging probe 10 (ps1 + cs) on C:\\SR\\probe and parsing the script there before running it"
scp -q "$root/tests/winprobe/10_address_canary.ps1" "$root/tests/winprobe/10_address_canary.cs" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\10_address_canary.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 10: compile for x64, then one process per address"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\10_address_canary.ps1 > C:\SR\probe\logs\P10_canary.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8 and 9: the last line of the log is the verdict"

echo "== fetching the log and the copies of the probe that ran"
scp -q win:'C:/SR/probe/logs/P10_canary.log' \
       win:'C:/SR/probe/10_address_canary.ps1' \
       win:'C:/SR/probe/10_address_canary.cs' "$raw/"

if iconv -c -f UTF-16LE -t UTF-8 "$raw/P10_canary.log" | tr -d '\r' | grep -q '^PROBE10 RESULT: complete'; then
  echo "   probe 10's own verdict:"
  iconv -c -f UTF-16LE -t UTF-8 "$raw/P10_canary.log" | tr -d '\r' | grep '^PROBE10 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 10 DID NOT REPORT COMPLETE" >&2
  iconv -c -f UTF-16LE -t UTF-8 "$raw/P10_canary.log" | tr -d '\r' | tail -25 >&2
  exit 1
fi
