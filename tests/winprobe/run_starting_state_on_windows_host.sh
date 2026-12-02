#!/usr/bin/env bash
# Drive probe 18 on the Windows host: one configuration (USA dump, selfcheck.txt, [Graphics]
# Renderer = opengl, SDL_VIDEODRIVER=windows, SDL_AUDIODRIVER=wasapi) run in five different starting
# states, in one pass, from five separate probe-local COPY of the Release tree -- one copy per state, so
# no state can inherit another state's files.  A1-A24 start as section 18's runs did (saves tree as
# shipped, no crash_* file present); B1-B24 start with the saves tree taken out; D1-D24 start with that
# tree seeded to eight files; E1-E24 start with a stale post-mortem pair planted in the copy; F1-F12 run
# in one copy with nothing taken out between them, so each run starts in the residue of the runs before it.
#
#   tests/winprobe/run_starting_state_on_windows_host.sh
#
# The shipped directory, the exe of record, the ROM copies in C:\SR\dumps, the WER directories and the
# registry are only ever read.  As in probe 17, this round writes no registry key and changes no WER or
# page-heap setting: section 10.2 already armed LocalDumps and SilentProcessExit and printed silence.
# This driver does not clear probe 17's scratch: probe 18 reads probe 17's own run R5 post-mortem pair,
# read-only, as the material it plants.
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_starting_state.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/conditions"
out="$root/tests/out/winprobe"

echo "== clearing probe 18's previous fetches, and its scratch on the box (probe 17's p17crash stays: probe 18 reads it)"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "Remove-Item -LiteralPath C:\SR\probe\p18logs,C:\SR\probe\p18rep,C:\SR\probe\p18crash,C:\SR\probe\p18seed,C:\SR\probe\rel-casis,C:\SR\probe\rel-cnosaves,C:\SR\probe\rel-cmoresave,C:\SR\probe\rel-cplanted,C:\SR\probe\rel-cunclean -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -Path C:\SR\probe\p18_session.log -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== staging probe 18 and its script on C:\\SR\\probe, parsing the probe before running it"
scp -q "$root/tests/winprobe/18_starting_state_conditions.ps1" win:'C:/SR/probe/'
scp -q "$root/tests/scripts/selfcheck.txt" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\18_starting_state_conditions.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 18: 108 runs of one configuration in five starting states (asis 24, nosaves 24, moresave 24, planted 24, unclean 12)"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\18_starting_state_conditions.ps1 > C:\SR\probe\p18_session.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-17: the last line of the log is the verdict"

echo "== fetching the probe log, the one hundred eight tee logs, the report copies, the per-run post-mortem directories, the seed material, and the probe copy that ran"
scp -q win:'C:/SR/probe/p18_session.log' \
      'win:C:/SR/probe/p18logs/*.log' \
      win:'C:/SR/probe/18_starting_state_conditions.ps1' "$raw/"
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p18rep -File -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  scp -q win:'C:/SR/probe/p18rep/*.report.json' "$raw/"
fi
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p18crash -Directory -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  mkdir -p "$raw/p18crash"
  scp -qr win:'C:/SR/probe/p18crash/*' "$raw/p18crash/"
fi
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p18seed -Recurse -File -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  mkdir -p "$raw/p18seed"
  scp -qr win:'C:/SR/probe/p18seed/*' "$raw/p18seed/"
fi

decode() { iconv -c -f UTF-16LE -t UTF-8 "$1" 2>/dev/null | tr -d '\r'; }
if decode "$raw/p18_session.log" | grep -q '^PROBE18 RESULT: complete'; then
  echo "   probe 18's own verdict:"
  decode "$raw/p18_session.log" | grep '^PROBE18 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 18 DID NOT REPORT COMPLETE" >&2
  decode "$raw/p18_session.log" 2>/dev/null | tail -25 >&2
  exit 1
fi

echo "== what came back (this is the fetched set the witness works from)"
find "$raw" -type f | sort | sed "s|$raw/|   |" | sed 's/^/  /'
echo "   fetched files: $(find "$raw" -type f | wc -l | tr -d ' ')  fetched bytes: $(find "$raw" -type f -exec wc -c {} + | tail -1 | tr -d ' ')"
echo
echo "   now run: tests/winprobe/witness_starting_state.sh   (offline, no box needed)"
