#!/usr/bin/env bash
# Drive probe 8 on the Windows host: narrow the §8.5 SSH-session heap corruption
# with a driver matrix and a page-heap attempt, and bring the crash dumps home.
#
#   tests/winprobe/run_crash_on_windows_host.sh
#
# It needs the SSH host alias `win` (password-less, admin): the probe writes three
# HKLM keys (WER LocalDumps, WER SilentProcessExit, IFEO) and deletes them again
# inside the same run, printing the reg query after each delete so the log shows
# the cleanup.  No compiling -- six short runs of the exe of record -- but it
# fetches the full .dmp files the silent-exit monitor writes, which can be
# hundreds of MB each, plus each variant's own host log (the framework's
# seh_handler names the last recompiled function there when it catches an AV).
#
# The witness (tests/winprobe/witness_heap_crash.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/crash"
dumps="$raw/dumps"
out="$root/tests/out/winprobe"

echo "== clearing probe 8's previous fetches, and its dump directory on the box"
rm -rf "$raw"
mkdir -p "$dumps"
ssh win 'powershell -NoProfile -Command "if (Test-Path C:\SR\probe\crashdumps) { Remove-Item -LiteralPath C:\SR\probe\crashdumps -Recurse -Force; Write-Output removed } else { Write-Output absent }"'

echo "== staging probe 8 on C:\\SR\\probe and parsing it there before running it"
echo "   (the box's default SSH shell is PowerShell, so this inner command is written"
echo "    with no dollar signs at all: the outer PowerShell would interpolate them)"
scp -q "$root/tests/winprobe/08_heap_crash_narrowing.ps1" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\08_heap_crash_narrowing.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 8: variants A-D, standard page heap E, full page heap F, the event-log excerpt, cleanup (six short runs)"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\08_heap_crash_narrowing.ps1 > C:\SR\probe\logs\H_crashnarrow.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- PowerShell reports 1 for a child that wrote to stderr, and"
echo "   this port's own host_report line does, so the status is not the verdict; the last"
echo "   line of the log is, and it is checked after the fetch below"

echo "== fetching the log, the variant logs, the report copies, every dump, and the copy of the probe that ran"
# (the first run of probe 8 fetched logs/H_?.log here -- wrong: Run-Variant tees to
#  logs/H<letter>.log -- and those six logs were fetched by hand with explicit names;
#  the pattern below is what the probe writes)
scp -q win:'C:/SR/probe/logs/H_crashnarrow.log' \
       'win:C:/SR/probe/logs/H[A-F].log' \
       win:'C:/SR/probe/H0_before.report.json' \
       'win:C:/SR/probe/H?_after.report.json' \
       win:'C:/SR/probe/08_heap_crash_narrowing.ps1' "$raw/"
scp -q 'win:C:/SR/probe/crashdumps/*' "$dumps/" || echo "   (no dump files on the box)"
echo "   dumps fetched:"
ls -lh "$dumps" | tail -n +2 | sed 's/^/     /'

if iconv -c -f UTF-16LE -t UTF-8 "$raw/H_crashnarrow.log" | tr -d '\r' | grep -q '^PROBE8 RESULT: complete'; then
  echo "   probe 8's own verdict: complete"
else
  echo "   PROBE 8 DID NOT REPORT COMPLETE" >&2
  iconv -c -f UTF-16LE -t UTF-8 "$raw/H_crashnarrow.log" | tr -d '\r' | tail -20 >&2
  exit 1
fi
