# Probe 5 on the Windows host (over SSH): the same save-state round trip as probe 2, but
# with the slot-0 file removed first, so the first run's boot load is a known no-op.
#
# Why this probe exists: with Autosave = 1 the host always attempts HandleCommand(kKeys_Load
# + 0) at boot (runner/src/desktop/host_main.c:3979-3981) and RtlSaveLoad prints the
# "Loading slot 0" line and the "savestate load" breadcrumb BEFORE it knows whether the file
# is there -- RtlLoadSnapshot (runner/src/common_rtl.c:994-1012) returns false silently when
# fopen fails.  So in probe 2's run C1 the log cannot tell us whether a slot-0 file was
# already sitting there from an earlier run.  Deleting the file first removes the question:
# if `pre3` (10 frames into a run that could not have loaded anything) equals `post3` (0
# frames into a run that did load it), the state crossed the file.
$ErrorActionPreference = 'Continue'
$root = 'C:\SR\shadowrun'
$rel = "$root\build-windows-x64\Release"
$exe = "$rel\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs = "$probe\logs"
$dumps = "$probe\dumps-pair"
$us = 'C:\SR\dumps\Shadowrun (USA).sfc'
New-Item -ItemType Directory -Force -Path $logs, $dumps | Out-Null

$cfg = "$rel\config.ini"
"=== Autosave on for this pair ==="
(Get-Content $cfg) -replace '^Autosave = 0', 'Autosave = 1' | Set-Content $cfg
"  Autosave line now: " + ((Get-Content $cfg | Select-String -Pattern '^Autosave').Line)

"=== the slot file is gone before run 1 boots ==="
if (Test-Path "$rel\saves\save0.sav") { Remove-Item "$rel\saves\save0.sav" -Force; "  removed saves\save0.sav" }
else { "  no saves\save0.sav to remove" }
Get-ChildItem "$rel\saves" -Recurse -File | ForEach-Object { "  {0,9} B  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $_.FullName.Replace("$rel\", '') }

$env:SNESRECOMP_DUMP_DIR = $dumps
# The drivers are forced to dummy here like everywhere else in this round, and that is not
# cosmetic: the first time this probe ran without these two lines, the host opened the real
# drivers (SDL init ok: video=windows audio=wasapi), printed "window created: 960x720
# flags=0x20", and died there with exit status 0xC0000374 (heap corruption) twice in a row,
# without writing a run report at all.  Over SSH there is no interactive desktop session,
# which is a condition the tester's own console run (video=windows audio=wasapi, 3366
# frames) never hits.  It is recorded in evidence/windows_native_run.md as an open finding.
$env:SDL_VIDEODRIVER = 'dummy'; $env:SDL_AUDIODRIVER = 'dummy'
Set-Content -Path "$probe\script_pair_pre.txt" -Value "until16 01c92 != 0000 300`ndump pre3`nquit"
Set-Content -Path "$probe\script_pair_post.txt" -Value "dump post3`nquit"

"--- run 1: 10 frames of boot-into-nothing, dump `pre3`, quit (autosave writes slot 0) ---"
Remove-Item "$dumps\pre3.*", "$dumps\post3.*" -ErrorAction SilentlyContinue
& $exe --no-launcher --rom $us --script "$probe\script_pair_pre.txt" *>&1 | Tee-Object "$logs\F1_pair_pre.log" | Out-Null
"exit code = $LASTEXITCODE"
Copy-Item "$rel\last_run_report.json" "$probe\F1_pair_pre.report.json" -Force
# Print which report this actually is: a run that dies hard never rewrites the file, so a
# blind copy here would pass off the previous run's report as this one's.
"  report timestamp: " + ((Get-Content "$rel\last_run_report.json" -Raw | ConvertFrom-Json).timestamp)
Select-String -Path "$logs\F1_pair_pre.log" -Pattern 'Loading|Saving|savestate|script f=|exit:|frame service' | ForEach-Object { "  " + $_.Line }
"  slot file now: " + (Test-Path "$rel\saves\save0.sav") + "  " + (Get-Item "$rel\saves\save0.sav" -ErrorAction SilentlyContinue).Length + " B"

"--- run 2: same ROM, boots into that state, 0 frames, dump `post3`, quit ---"
& $exe --no-launcher --rom $us --script "$probe\script_pair_post.txt" *>&1 | Tee-Object "$logs\F2_pair_post.log" | Out-Null
"exit code = $LASTEXITCODE"
Copy-Item "$rel\last_run_report.json" "$probe\F2_pair_post.report.json" -Force
"  report timestamp: " + ((Get-Content "$rel\last_run_report.json" -Raw | ConvertFrom-Json).timestamp)
Select-String -Path "$logs\F2_pair_post.log" -Pattern 'Loading|Saving|savestate|script f=|exit:|frame service' | ForEach-Object { "  " + $_.Line }

"=== the dumps this pair wrote ==="
foreach ($f in @("$dumps\pre3.wram.bin", "$dumps\pre3.vram.bin", "$dumps\pre3.cgram.bin", "$dumps\pre3.oam.bin", "$dumps\pre3.sram.bin", "$dumps\post3.wram.bin", "$dumps\post3.vram.bin", "$dumps\post3.cgram.bin", "$dumps\post3.oam.bin", "$dumps\post3.sram.bin")) {
  if (Test-Path $f) { "  {0,9} B  {1}  sha256 {2}" -f (Get-Item $f).Length, (Split-Path $f -Leaf), (Get-FileHash $f -Algorithm SHA256).Hash.ToLower() }
  else { "  MISSING: $f" }
}
foreach ($f in @("$dumps\pre3.info.json", "$dumps\post3.info.json")) {
  if (Test-Path $f) { "  " + (Split-Path $f -Leaf) + ": " + ((Get-Content $f -Raw) -replace '\s+', ' ') }
}
