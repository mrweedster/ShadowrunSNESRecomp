#!/usr/bin/env bash
# Drive probe 19 on the Windows host: one pass, one hundred eight runs, eleven probe-local COPY of the
# Release directory.  A1-A60 run the configuration sections 18 and 19 used (USA dump, selfcheck.txt,
# [Graphics] Renderer = opengl, SDL_VIDEODRIVER=windows, SDL_AUDIODRIVER=wasapi) ten times in each of six
# copies, so the round can report the caught rate block by block as well as for the whole cell.  B1-B24
# run that same configuration with SDL_AUDIODRIVER=dummy.  C1-C12 run Renderer = software with windows
# video and wasapi.  D1-D12 run that same software cell with SNESRECOMP_CRASH_TEST=av in force, which is
# the port's own deliberate null write in its main loop.
#
#   tests/winprobe/run_rate_and_audio_cell_on_windows_host.sh
#
# The shipped directory, the exe of record, the ROM copies in C:\SR\dumps, the WER directories and the
# registry are only ever read.  As in probes 17 and 18, this round writes no registry key and changes no
# WER or page-heap setting: section 10.2 already armed LocalDumps and SilentProcessExit and printed
# silence, so arming them again would witness nothing new.
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_rate_and_audio_cell.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/ratecell"
out="$root/tests/out/winprobe"

echo "== clearing probe 19's previous fetches, and its scratch on the box (probe 17's and 18's scratch stays)"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "Remove-Item -LiteralPath C:\SR\probe\p19logs,C:\SR\probe\p19rep,C:\SR\probe\p19crash,C:\SR\probe\p19pe -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -Path C:\SR\probe\rel-p19ctrl1,C:\SR\probe\rel-p19ctrl2,C:\SR\probe\rel-p19ctrl3,C:\SR\probe\rel-p19ctrl4,C:\SR\probe\rel-p19ctrl5,C:\SR\probe\rel-p19ctrl6,C:\SR\probe\rel-p19aud1,C:\SR\probe\rel-p19aud2,C:\SR\probe\rel-p19aud3,C:\SR\probe\rel-p19soft1,C:\SR\probe\rel-p19soft2 -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -Path C:\SR\probe\p19_session.log -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== staging probe 19, its script, and a read-only copy of the exe of record on C:\\SR\\probe, parsing the probe before running it"
scp -q "$root/tests/winprobe/19_rate_and_audio_cell.ps1" win:'C:/SR/probe/'
scp -q "$root/tests/scripts/selfcheck.txt" win:'C:/SR/probe/'
# The exe of record is copied (never moved) into the probe scratch so the fetch step can bring back the
# very bytes the probe's byte scan read: the offline witness can then redo that scan against a copy
# whose digest the probe itself printed.
ssh win 'powershell -NoProfile -Command "New-Item -ItemType Directory -Force -Path C:\SR\probe\p19pe | Out-Null; Copy-Item -LiteralPath C:\SR\shadowrun\build-windows-x64\Release\ShadowrunSNESRecomp.exe -Destination C:\SR\probe\p19pe\ -Force; (Get-FileHash -LiteralPath C:\SR\probe\p19pe\ShadowrunSNESRecomp.exe -Algorithm SHA256).Hash.ToLower()"'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\19_rate_and_audio_cell.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 19: 108 runs in one pass (control 60 in six copies of ten, audio 24 in three copies of eight, soft 12, forced 12 in two copies)"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\19_rate_and_audio_cell.ps1 > C:\SR\probe\p19_session.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-18: the last line of the log is the verdict"

echo "== fetching the probe log, the one hundred eight tee logs, the report copies, the per-run post-mortem directories, and the probe copy that ran"
scp -q win:'C:/SR/probe/p19_session.log' \
      'win:C:/SR/probe/p19logs/*.log' \
      win:'C:/SR/probe/19_rate_and_audio_cell.ps1' "$raw/"
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p19rep -File -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  scp -q win:'C:/SR/probe/p19rep/*.report.json' "$raw/"
fi
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p19crash -Directory -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  mkdir -p "$raw/p19crash"
  scp -qr win:'C:/SR/probe/p19crash/*' "$raw/p19crash/"
fi
mkdir -p "$raw/pe"
scp -q win:'C:/SR/probe/p19pe/ShadowrunSNESRecomp.exe' "$raw/pe/"

decode() { iconv -c -f UTF-16LE -t UTF-8 "$1" 2>/dev/null | tr -d '\r'; }
if decode "$raw/p19_session.log" | grep -q '^PROBE19 RESULT: complete'; then
  echo "   probe 19's own verdict:"
  decode "$raw/p19_session.log" | grep '^PROBE19 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 19 DID NOT REPORT COMPLETE" >&2
  decode "$raw/p19_session.log" 2>/dev/null | tail -25 >&2
  exit 1
fi

echo "== what came back (this is the fetched set the witness works from)"
find "$raw" -type f | sort | sed "s|$raw/|   |" | sed 's/^/  /'
echo "   fetched files: $(find "$raw" -type f | wc -l | tr -d ' ')  fetched bytes: $(find "$raw" -type f -exec wc -c {} + | tail -1 | tr -d ' ')"
echo
echo "   now run: tests/winprobe/witness_rate_and_audio_cell.sh   (offline, no box needed)"
