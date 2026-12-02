#!/usr/bin/env bash
# Drive probe 14 on the Windows host: run the crash configuration once per presenter, more than once
# per presenter, from a probe-local COPY of the Release tree, and keep the whole breadcrumb trail each
# run leaves in its own tee log.  The shipped directory and the exe of record are only ever read; so
# are the three ROM copies in C:\SR\dumps, the WER directories, the registry, and the two source files
# the probe greps for the breadcrumb print sites and the window flags.
#
#   tests/winprobe/run_trail_matrix_on_windows_host.sh
#
# Needs the SSH host alias `win` as usual.  The witness
# (tests/winprobe/witness_trail_matrix.sh) does not need the box.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/trail"
out="$root/tests/out/winprobe"

echo "== clearing probe 14's previous fetches, and its scratch on the box"
rm -rf "$raw"
mkdir -p "$raw"
ssh win 'powershell -NoProfile -Command "Remove-Item -LiteralPath C:\SR\probe\p14logs,C:\SR\probe\p14rep,C:\SR\probe\rel-trail,C:\SR\probe\art-trail -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -Path C:\SR\probe\p14_session.log -Force -ErrorAction SilentlyContinue; Write-Output scratch-cleared"'

echo "== staging probe 14 and its two scripts on C:\\SR\\probe, parsing the probe before running it"
scp -q "$root/tests/winprobe/14_presenter_trail_matrix.ps1" win:'C:/SR/probe/'
scp -q "$root/tests/scripts/selfcheck.txt" "$root/tests/scripts/selfcheck-intl.txt" win:'C:/SR/probe/'
parse=$(ssh win 'powershell -NoProfile -Command "try { [scriptblock]::Create((Get-Content -Raw C:\SR\probe\14_presenter_trail_matrix.ps1)) | Out-Null; Write-Output parse_ok } catch { Write-Output PARSE_FAIL; Write-Output ([string](Get-Variable -Name Error -ValueOnly).Exception) }"')
echo "   $parse"
if ! printf '%s' "$parse" | grep -q parse_ok; then exit 1; fi

echo "== probe 14: nine runs (T1-T3 USA/no Renderer key, U1-U3 USA/opengl, V1 USA/software, W1-W2 Sweden/opengl), all on the windows video driver"
ssh win 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\14_presenter_trail_matrix.ps1 > C:\SR\probe\p14_session.log 2>&1'
ssh_status=$?
echo "   ssh status=$ssh_status -- same caveat as probes 8-13: the last line of the log is the verdict"

echo "== fetching the probe log, the nine tee logs, the report copies, the probe copy that ran, and any post-mortem"
scp -q win:'C:/SR/probe/p14_session.log' \
       'win:C:/SR/probe/p14logs/*.log' \
       win:'C:/SR/probe/14_presenter_trail_matrix.ps1' "$raw/"
if ssh win 'powershell -NoProfile -Command "if (Get-ChildItem C:\SR\probe\p14rep -File -ErrorAction SilentlyContinue) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  scp -q win:'C:/SR/probe/p14rep/*.report.json' "$raw/"
fi
if ssh win 'powershell -NoProfile -Command "if (Test-Path C:\SR\probe\art-trail) { Write-Output present } else { Write-Output absent }"' | grep -q present; then
  scp -qr win:'C:/SR/probe/art-trail' "$raw/"
fi

echo "== re-fetching the two source files this round greps, read-only, for offline use beside the digests the probe printed"
mkdir -p "$raw/src"
scp -q win:'C:/SR/shadowrun/snesrecomp/runner/src/desktop/host_main.c' \
      win:'C:/SR/shadowrun/build-windows-x64/_deps/sdl3-src/include/SDL3/SDL_video.h' "$raw/src/"

decode() { iconv -c -f UTF-16LE -t UTF-8 "$1" 2>/dev/null | tr -d '\r'; }
if decode "$raw/p14_session.log" | grep -q '^PROBE14 RESULT: complete'; then
  echo "   probe 14's own verdict:"
  decode "$raw/p14_session.log" | grep '^PROBE14 RESULT' | sed 's/^/     /'
else
  echo "   PROBE 14 DID NOT REPORT COMPLETE" >&2
  decode "$raw/p14_session.log" 2>/dev/null | tail -25 >&2
  exit 1
fi
