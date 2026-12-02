#!/usr/bin/env bash
# Drive probe 15 on the Windows host: run one configuration twelve times in one pass, from a fresh
# probe-local COPY of the Release tree, and harvest each run's own post-mortem inside its own block so
# no file can be read as belonging to a run that did not make it.  Also runs the no-Renderer-key
# control three times and the software control twice.  The shipped directory and the exe of record are
# only ever read; so are the ROM copies in C:\SR\dumps, the WER directories and the registry.  This
# round writes no registry key and changes no WER or page-heap setting: section 10.2 already armed
# LocalDumps and SilentProcessExit and printed silence.
#
#   tests/winprobe/run_fork_rate_on_windows_host.sh
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_fork_rate.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/fork"
out="$root/tests/out/winprobe"

echo "== clearing probe 15's previous fetches, and its scratch on the box"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "Remove-Item -LiteralPath C:\SR\probe\p15logs,C:\SR\probe\p15rep,C:\SR\probe\p15crash,C:\SR\probe\rel-repeat -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -Path C:\SR\probe\p15_session.log -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== staging probe 15 and its script on C:\\SR\\probe, parsing the probe before running it"
scp -q "$root/tests/winprobe/15_fork_rate_repeats.ps1" win:'C:/SR/probe/'
scp -q "$root/tests/scripts/selfcheck.txt" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\15_fork_rate_repeats.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 15: seventeen runs (R1-R12 USA/opengl, N1-N3 USA/no Renderer key, S1-S2 USA/software), all on the windows video driver + wasapi"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\15_fork_rate_repeats.ps1 > C:\SR\probe\p15_session.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-14: the last line of the log is the verdict"

echo "== fetching the probe log, the seventeen tee logs, the report copies, the per-run post-mortem directories, and the probe copy that ran"
scp -q win:'C:/SR/probe/p15_session.log' \
      'win:C:/SR/probe/p15logs/*.log' \
      win:'C:/SR/probe/15_fork_rate_repeats.ps1' "$raw/"
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p15rep -File -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  scp -q win:'C:/SR/probe/p15rep/*.report.json' "$raw/"
fi
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p15crash -Directory -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  mkdir -p "$raw/p15crash"
  scp -qr win:'C:/SR/probe/p15crash/*' "$raw/p15crash/"
fi

decode() { iconv -c -f UTF-16LE -t UTF-8 "$1" 2>/dev/null | tr -d '\r'; }
if decode "$raw/p15_session.log" | grep -q '^PROBE15 RESULT: complete'; then
  echo "   probe 15's own verdict:"
  decode "$raw/p15_session.log" | grep '^PROBE15 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 15 DID NOT REPORT COMPLETE" >&2
  decode "$raw/p15_session.log" 2>/dev/null | tail -25 >&2
  exit 1
fi

echo "== what came back (this is the fetched set the witness works from)"
find "$raw" -type f | sort | sed "s|$raw/|   |" | sed 's/^/  /' | head -80
echo "   fetched files: $(find "$raw" -type f | wc -l | tr -d ' ')"
echo
echo "   now run: tests/winprobe/witness_fork_rate.sh   (offline, no box needed)"
