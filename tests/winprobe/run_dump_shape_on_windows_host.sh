#!/usr/bin/env bash
# Drive probe 17 on the Windows host: sixty-five repeats of three cells in one pass from one probe
# revision, from a fresh probe-local COPY of the Release tree, and for each run its own exit status plus
# the shape of the post-mortem that run left - harvested inside its own block, so no file can be read as
# belonging to a run that did not make it.  R1-R40 are the Renderer=opengl cell, N1-N20 the cell with the
# [Graphics] Renderer key removed, S1-S5 the software-renderer control.
#
#   tests/winprobe/run_dump_shape_on_windows_host.sh
#
# The shipped directory, the exe of record, the ROM copies in C:\SR\dumps, the WER directories and the
# registry are only ever read.  This round writes no registry key and changes no WER or page-heap
# setting: section 10.2 already armed LocalDumps and SilentProcessExit and printed silence.
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_dump_shape.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/shape"
out="$root/tests/out/winprobe"

echo "== clearing probe 17's previous fetches, and its scratch on the box"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "Remove-Item -LiteralPath C:\SR\probe\p17logs,C:\SR\probe\p17rep,C:\SR\probe\p17crash,C:\SR\probe\rel-repeat -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -Path C:\SR\probe\p17_session.log -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== staging probe 17 and its script on C:\\SR\\probe, parsing the probe before running it"
scp -q "$root/tests/winprobe/17_dump_shape_repeats.ps1" win:'C:/SR/probe/'
scp -q "$root/tests/scripts/selfcheck.txt" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\17_dump_shape_repeats.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 17: sixty-five runs (R1-R40 USA/opengl, N1-N20 USA/no Renderer key, S1-S5 USA/software), all on the windows video driver + wasapi"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\17_dump_shape_repeats.ps1 > C:\SR\probe\p17_session.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-16: the last line of the log is the verdict"

echo "== fetching the probe log, the sixty-five tee logs, the report copies, the per-run post-mortem directories, and the probe copy that ran"
scp -q win:'C:/SR/probe/p17_session.log' \
      'win:C:/SR/probe/p17logs/*.log' \
      win:'C:/SR/probe/17_dump_shape_repeats.ps1' "$raw/"
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p17rep -File -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  scp -q win:'C:/SR/probe/p17rep/*.report.json' "$raw/"
fi
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p17crash -Directory -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  mkdir -p "$raw/p17crash"
  scp -qr win:'C:/SR/probe/p17crash/*' "$raw/p17crash/"
fi

decode() { iconv -c -f UTF-16LE -t UTF-8 "$1" 2>/dev/null | tr -d '\r'; }
if decode "$raw/p17_session.log" | grep -q '^PROBE17 RESULT: complete'; then
  echo "   probe 17's own verdict:"
  decode "$raw/p17_session.log" | grep '^PROBE17 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 17 DID NOT REPORT COMPLETE" >&2
  decode "$raw/p17_session.log" 2>/dev/null | tail -25 >&2
  exit 1
fi

echo "== what came back (this is the fetched set the witness works from)"
find "$raw" -type f | sort | sed "s|$raw/|   |" | sed 's/^/  /'
echo "   fetched files: $(find "$raw" -type f | wc -l | tr -d ' ')  fetched bytes: $(find "$raw" -type f -exec wc -c {} + | tail -1 | tr -d ' ')"
echo
echo "   now run: tests/winprobe/witness_dump_shape.sh   (offline, no box needed)"
