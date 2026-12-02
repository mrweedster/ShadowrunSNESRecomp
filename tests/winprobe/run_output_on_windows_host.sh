#!/usr/bin/env bash
# Drive probe 9 on the Windows host: OpenGL vs software output for the §8.5 crash,
# run from a probe-local COPY of the Release tree so the shipped directory and the
# exe of record are only ever read.  No registry keys.
#
#   tests/winprobe/run_output_on_windows_host.sh
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_output.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/output"
out="$root/tests/out/winprobe"

echo "== clearing probe 9's previous fetches, and its copy directory on the box"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "if (Test-Path C:\SR\probe\rel-soft) { Remove-Item -LiteralPath C:\SR\probe\rel-soft -Recurse -Force; Write-Output removed } else { Write-Output absent }"'

echo "== staging probe 9 on C:\\SR\\probe and parsing it there before running it"
scp -q "$root/tests/winprobe/09_output_method_bisection.ps1" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\09_output_method_bisection.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 9: copy the Release tree, edit one config line, run H (opengl) and G (software)"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\09_output_method_bisection.ps1 > C:\SR\probe\logs\O_output.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probe 8: the last line of the log is the verdict"

echo "== fetching the logs, the report copies, and the copy of the probe that ran"
scp -q win:'C:/SR/probe/logs/O_output.log' \
       'win:C:/SR/probe/logs/O[GH].log' \
       win:'C:/SR/probe/O0_before.report.json' \
       'win:C:/SR/probe/O?_after.report.json' \
       win:'C:/SR/probe/09_output_method_bisection.ps1' "$raw/"

if iconv -c -f UTF-16LE -t UTF-8 "$raw/O_output.log" | tr -d '\r' | grep -q '^PROBE9 RESULT: complete'; then
  echo "   probe 9's own verdict:"
  iconv -c -f UTF-16LE -t UTF-8 "$raw/O_output.log" | tr -d '\r' | grep '^PROBE9 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 9 DID NOT REPORT COMPLETE" >&2
  iconv -c -f UTF-16LE -t UTF-8 "$raw/O_output.log" | tr -d '\r' | tail -20 >&2
  exit 1
fi
