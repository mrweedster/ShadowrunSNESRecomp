#!/usr/bin/env bash
# Drive probe 12 on the Windows host: boot each of the three editions the exe of record
# carries (USA, Germany, Sweden) on the software presenter, then the Swedish one again on
# the OpenGL presenter, from a probe-local COPY of the Release tree so the shipped
# directory and the exe of record are only ever read.  The instruments are the committed
# scripts tests/scripts/{selfcheck.txt,selfcheck-intl.txt,boot_dump240.txt}, staged
# read-only; the three ROM copies in C:\SR\dumps are opened read-only.
#
#   tests/winprobe/run_boot_matrix_on_windows_host.sh
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_boot_matrix.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/boot"
out="$root/tests/out/winprobe"

echo "== clearing probe 12's previous fetches, and its scratch on the box"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "New-Item -ItemType Directory -Force C:\SR\probe\logs | Out-Null; Remove-Item -LiteralPath C:\SR\probe\rel-ed -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath C:\SR\probe\dumps-U,C:\SR\probe\dumps-D,C:\SR\probe\dumps-S,C:\SR\probe\dumps-DU,C:\SR\probe\dumps-DD,C:\SR\probe\dumps-DS,C:\SR\probe\dumps-O -Recurse -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== staging probe 12 and its three scripts on C:\\SR\\probe, parsing the probe before running it"
scp -q "$root/tests/winprobe/12_edition_boot_matrix.ps1" win:'C:/SR/probe/'
scp -q "$root/tests/scripts/selfcheck.txt" "$root/tests/scripts/selfcheck-intl.txt" \
       "$root/tests/scripts/boot_dump240.txt" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\12_edition_boot_matrix.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 12: seven runs (U D S self-checks, DU DD DS 240-frame boots, O Swedish on OpenGL)"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\12_edition_boot_matrix.ps1 > C:\SR\probe\logs\E_boot.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-11: the last line of the log is the verdict"

echo "== fetching the logs, the report copies, the probe copy that ran, and the state dumps"
scp -q win:'C:/SR/probe/logs/E_boot.log' \
       'win:C:/SR/probe/logs/E?.log' 'win:C:/SR/probe/logs/E??.log' \
       win:'C:/SR/probe/E?_after.report.json' win:'C:/SR/probe/E??_after.report.json' \
       win:'C:/SR/probe/12_edition_boot_matrix.ps1' "$raw/"
for d in U D S DU DD DS O; do
  if ssh win "powershell -NoProfile -Command \"if (Test-Path C:\\SR\\probe\\dumps-$d) { Write-Output present } else { Write-Output absent }\"" | grep -q present; then
    scp -qr "win:C:/SR/probe/dumps-$d" "$raw/"
  fi
done

if iconv -c -f UTF-16LE -t UTF-8 "$raw/E_boot.log" | tr -d '\r' | grep -q '^PROBE12 RESULT: complete'; then
  echo "   probe 12's own verdict:"
  iconv -c -f UTF-16LE -t UTF-8 "$raw/E_boot.log" | tr -d '\r' | grep '^PROBE12 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 12 DID NOT REPORT COMPLETE" >&2
  iconv -c -f UTF-16LE -t UTF-8 "$raw/E_boot.log" 2>/dev/null | tr -d '\r' | tail -25 >&2
  exit 1
fi
