# Probe 6 on the Windows host (over SSH): two things at once, both about what happened when
# probe 5 was first run WITHOUT pinning the SDL drivers.
#
#  (a) the failure itself.  Over SSH there is no interactive desktop session, and the host
#      opened the real drivers (video=windows, audio=wasapi), printed "window created:
#      960x720 flags=0x20", and died with 0xC0000374 (STATUS_HEAP_CORRUPTION).  The tester's
#      own run at the console used those same drivers and completed 3,366 frames, so this is
#      about the session, not about the build drawing.
#  (b) the trap that failure sets for the evidence.  A host that dies hard never rewrites
#      last_run_report.json, so a probe that copies that file after the run is copying the
#      PREVIOUS run's report, quietly and with a plausible name.
#
# This probe reproduces (a) on purpose and measures (b): hash the report before the run, run
# with the real drivers, hash the copy taken after, and show the two are the same file.
$ErrorActionPreference = 'Continue'
$root = 'C:\SR\shadowrun'
$rel = "$root\build-windows-x64\Release"
$exe = "$rel\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs = "$probe\logs"
$us = 'C:\SR\dumps\Shadowrun (USA).sfc'

function Digest($p) { if (Test-Path $p) { (Get-FileHash $p -Algorithm SHA256).Hash.ToLower() } else { 'ABSENT' } }

"=== the report that exists before this run, and its digest ==="
Copy-Item "$rel\last_run_report.json" "$probe\G0_before.report.json" -Force
"  G0_before.report.json  sha256 " + (Digest "$probe\G0_before.report.json")
"  its timestamp field: " + ((Get-Content "$rel\last_run_report.json" -Raw | ConvertFrom-Json).timestamp)

"=== one run with the real video and audio drivers ==="
Remove-Item Env:SDL_VIDEODRIVER -ErrorAction SilentlyContinue
Remove-Item Env:SDL_AUDIODRIVER -ErrorAction SilentlyContinue
$env:SNESRECOMP_DUMP_DIR = "$probe\dumps-crash"
Set-Content -Path "$probe\script_crash.txt" -Value "dump crash`nquit"
& $exe --no-launcher --rom $us --script "$probe\script_crash.txt" *>&1 | Tee-Object "$logs\G_crash.log" | Out-Null
"exit code = $LASTEXITCODE"
Select-String -Path "$logs\G_crash.log" -Pattern 'SDL init ok|window created|audio device|script f=|exit:|entering main loop' | ForEach-Object { "  " + $_.Line }

"=== the copy taken after that run, and its digest ==="
Copy-Item "$rel\last_run_report.json" "$probe\G1_after.report.json" -Force
"  G1_after.report.json   sha256 " + (Digest "$probe\G1_after.report.json")
"  its timestamp field: " + ((Get-Content "$rel\last_run_report.json" -Raw | ConvertFrom-Json).timestamp)
if ((Digest "$probe\G0_before.report.json") -eq (Digest "$probe\G1_after.report.json")) {
  "  SAME FILE: the crashed run did not write a report, so this copy is the previous run's."
} else {
  "  differs: this run did write its own report."
}

"=== what the exit code means, read from the log the probe wrote ==="
$sc = [int64]$LASTEXITCODE; if ($sc -lt 0) { $sc += 4294967296 }
"  exit code as a 32-bit status: 0x" + ('{0:X8}' -f $sc)

"=== the script did not reach its dump, so no crash.* dumps were written ==="
if (Test-Path "$probe\dumps-crash") { cmd /c "dir /b $probe\dumps-crash" } else { "  C:\SR\probe\dumps-crash does not exist" }

"=== the report file on disk is still the previous run's ==="
"  last_run_report.json  sha256 " + (Digest "$rel\last_run_report.json")
"  snapshot copy taken before this round, sha256 " + (Digest "$probe\snap-before-20261122\last_run_report.json")
