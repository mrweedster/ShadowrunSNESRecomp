#!/usr/bin/env bash
# Drive probe 13 on the Windows host: run the section 8.5 crash configuration again with an
# interactive console session present, from a probe-local COPY of the Release tree so the
# shipped directory and the exe of record are only ever read.  The instruments are the
# committed scripts tests/scripts/{selfcheck.txt,selfcheck-intl.txt}, staged read-only; the
# ROM copies in C:\SR\dumps, the WER report directories and the registry are read-only.
#
#   tests/winprobe/run_console_pair_on_windows_host.sh
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_console_pair.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/console"
out="$root/tests/out/winprobe"

echo "== clearing probe 13's previous fetches, and its scratch on the box"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "Remove-Item -LiteralPath C:\SR\probe\p13logs,C:\SR\probe\rel-con,C:\SR\probe\art-con -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -Path C:\SR\probe\p13_session.log,C:\SR\probe\K*_after.report.json -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== staging probe 13 and its two scripts on C:\\SR\\probe, parsing the probe before running it"
scp -q "$root/tests/winprobe/13_console_session_pair.ps1" win:'C:/SR/probe/'
scp -q "$root/tests/scripts/selfcheck.txt" "$root/tests/scripts/selfcheck-intl.txt" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\13_console_session_pair.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 13: five runs (K1 USA/OpenGL, K2 USA/software+windows video, K3 Sweden/OpenGL, K4 USA/OpenGL+dummy video, K5 USA/software+dummy video)"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\13_console_session_pair.ps1 > C:\SR\probe\p13_session.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-12: the last line of the log is the verdict"

echo "== fetching the probe log, the per-run tee logs, the report copies, the probe copy that ran, and any post-mortem"
scp -q win:'C:/SR/probe/p13_session.log' \
       'win:C:/SR/probe/p13logs/K*.log' \
       win:'C:/SR/probe/K?_after.report.json' \
       win:'C:/SR/probe/13_console_session_pair.ps1' "$raw/"
if ssh win 'powershell -NoProfile -Command "if (Test-Path C:\SR\probe\art-con) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  scp -qr win:'C:/SR/probe/art-con' "$raw/"
fi

if iconv -c -f UTF-16LE -t UTF-8 "$raw/p13_session.log" | tr -d '\r' | grep -q '^PROBE13 RESULT: complete'; then
  echo "   probe 13's own verdict:"
  iconv -c -f UTF-16LE -t UTF-8 "$raw/p13_session.log" | tr -d '\r' | grep '^PROBE13 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 13 DID NOT REPORT COMPLETE" >&2
  iconv -c -f UTF-16LE -t UTF-8 "$raw/p13_session.log" 2>/dev/null | tr -d '\r' | tail -25 >&2
  exit 1
fi
