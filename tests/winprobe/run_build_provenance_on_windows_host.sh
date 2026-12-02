#!/usr/bin/env bash
# Drive probe 16 on the Windows host: inventory and hash the two source checkouts the shipped build
# could have come from, the build tree's own glue (cache file, project file, object files, MSBuild
# command log, link recipe) and the shipped Release directory, then stage copies under C:\SR\probe\p16
# for the host to fetch.  Nothing here runs the exe of record.  The shipped Release directory, its
# config.ini and rom.cfg, the exe of record and both source trees are read only; the only writes are
# inside C:\SR\probe.  No registry, WER or page-heap setting is touched.
#
#   tests/winprobe/run_build_provenance_on_windows_host.sh
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_build_provenance.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/prov"
out="$root/tests/out/winprobe"

echo "== clearing probe 16's previous fetch, and its scratch on the box =="
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "Remove-Item -LiteralPath C:\SR\probe\p16 -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -Path C:\SR\probe\p16_session.log -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== copying the probe script up and checking it parses on the host =="
scp -q "$root/tests/winprobe/16_build_provenance_inventory.ps1" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\16_build_provenance_inventory.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   parse: $parse"
if [[ "$parse" != *"parse_ok"* ]]; then
  echo "!! the probe does not parse on the host; stopping before it can change anything"
  exit 1
fi

echo
echo "== running probe 16 on the box (its own session log) =="
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\16_build_provenance_inventory.ps1 > C:\SR\probe\p16_session.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-15: the last line of the log is the verdict"

echo
echo "== fetching the session log and the staged set =="
scp -q win:'C:/SR/probe/p16_session.log' \
      'win:C:/SR/probe/16_build_provenance_inventory.ps1' "$raw/"
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p16 -Recurse -File -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output EMPTY_STAGE }"' | grep -q present; then
  scp -q -r win:'C:/SR/probe/p16/' "$raw/p16/"
fi

echo
echo "== what came back =="
find "$raw" -type f | sed "s|$raw/||" | sort | head -80
echo "   file count: $(find "$raw" -type f | wc -l | tr -d ' ')   bytes: $(du -sh "$raw" | awk '{print $1}')"

if [[ -f "$raw/p16_session.log" ]]; then
  echo
  echo "---- last 30 lines of the session log ----"
  iconv -c -f UTF-16LE -t UTF-8 "$raw/p16_session.log" 2>/dev/null | tr -d '\r' | tail -30
else
  echo "!! no session log came back"
fi

echo
echo "== fetching done; the witness needs no further box access =="
echo "   next: tests/winprobe/witness_build_provenance.sh"
