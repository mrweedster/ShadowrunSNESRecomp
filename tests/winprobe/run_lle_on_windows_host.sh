#!/usr/bin/env bash
# Drive probe 7 on the Windows host: build this port a second time with
# SNESRECOMP_FRAME_IMPL=LLE and run that exe, then bring the log and the run
# reports home.
#
#   tests/winprobe/run_lle_on_windows_host.sh
#
# It needs the SSH host alias `win` (password-less, admin) and it COMPILES on that
# box: a full MSVC Release build of the port into C:\SR\shadowrun\build-windows-x64-lle,
# which did not exist before.  The shipped build directory, its config, its saves and
# the exe of record are not written to -- probe 7 hashes the exe of record before and
# after to say so.
#
# The witness (tests/winprobe/witness_lle.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/lle"
out="$root/tests/out/winprobe"
mkdir -p "$raw"

echo "== staging probe 7 on C:\\SR\\probe"
ssh win 'powershell -NoProfile -Command "New-Item -ItemType Directory -Force -Path C:\SR\probe\logs | Out-Null; Write-Output dirs_ok"'
echo "== clearing probe 7's own previous build directory, so this configure starts from nothing"
echo "   (C:\\SR\\shadowrun\\build-windows-x64-lle only; the shipped build-windows-x64 is never touched)"
ssh win 'powershell -NoProfile -Command "if (Test-Path C:\SR\shadowrun\build-windows-x64-lle) { Remove-Item -LiteralPath C:\SR\shadowrun\build-windows-x64-lle -Recurse -Force; Write-Output removed } else { Write-Output absent }"'
scp -q "$root/tests/winprobe/07_lle_frame_path.ps1" win:'C:/SR/probe/'

echo "== probe 7: configure, build, run twice (this is the slow step: a full MSVC build)"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\07_lle_frame_path.ps1 > C:\SR\probe\logs\H_lle.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- PowerShell reports 1 for a child that wrote to stderr, and"
echo "   this port's own host_report line does, so the status is not the verdict; the last"
echo "   line of the log is, and it is checked after the fetch below"

echo "== fetching the log, both reports and the copy of the probe that ran"
scp -q win:'C:/SR/probe/logs/H_lle.log' win:'C:/SR/probe/lle-run1.report.json' \
       win:'C:/SR/probe/lle-run2.report.json' win:'C:/SR/probe/07_lle_frame_path.ps1' "$raw/"

if iconv -c -f UTF-16LE -t UTF-8 "$raw/H_lle.log" | tr -d '\r' | grep -q '^PROBE7 RESULT: complete'; then
  echo "   probe 7's own verdict: complete"
else
  echo "   PROBE 7 DID NOT REPORT COMPLETE" >&2
  iconv -c -f UTF-16LE -t UTF-8 "$raw/H_lle.log" | tr -d '\r' | grep '^PROBE7 RESULT' >&2 || true
  exit 1
fi

echo "== the witness, from the fetched files only"
bash "$root/tests/winprobe/witness_lle.sh" > "$out/lle_20261124.log" 2>&1
echo "   witness exit=$?"
echo "== wrote $out/lle_20261124.log"
