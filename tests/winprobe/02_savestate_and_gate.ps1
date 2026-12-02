# Probe 2 on the Windows host (over SSH): the gamepad lines from probe 1's report,
# the ROM digest gate with an unregistered dump, and a save-state round trip with
# state dumps either side.  Everything it writes is under C:\SR\probe; it copies
# the current last_run_report.json aside before every run, and it restores
# config.ini from the probe-1 snapshot at the end.
$ErrorActionPreference = 'Continue'
$root = 'C:\SR\shadowrun'
$rel = "$root\build-windows-x64\Release"
$exe = "$rel\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$snap = "$probe\snap-before-20261122"
$logs = "$probe\logs"
$dumps = "$probe\dumps"
$roms = "$probe\roms"
New-Item -ItemType Directory -Force -Path $probe, $logs, $dumps, $roms | Out-Null
$us = 'C:\SR\dumps\Shadowrun (USA).sfc'

"=== A. the gamepad evidence from probe 1's run (read back from its report) ==="
$a = Get-Content "$probe\A_gamepad_usa.report.json" -Raw | ConvertFrom-Json
"  frame service: " + $a.frame_service.implementation + "   sdl: " + ($a.sdl | ConvertTo-Json -Compress)
$a.breadcrumbs.events | Where-Object { $_.msg -match 'gamepad|joystick|SDL init' } | ForEach-Object { "  t_ms=" + $_.t_ms + "  " + $_.msg }

"`n=== B. the ROM digest gate: an unregistered dump ==="
# tests/out is gitignored scratch, so this dump is not part of any tree; it is a
# 1 MiB SuperFX image whose SHA-256 is not in rom_identity*.txt.
"  unregistered ROM staged at $roms\unregistered.sfc:"
if (Test-Path "$roms\unregistered.sfc") {
  "    " + (Get-FileHash "$roms\unregistered.sfc" -Algorithm SHA256).Hash.ToLower() + "  " + (Get-Item "$roms\unregistered.sfc").Length + " B"
} else { "    NOT STAGED (scp did not land)" }
Copy-Item "$rel\last_run_report.json" "$probe\before-B.report.json" -Force
$env:SDL_VIDEODRIVER = 'dummy'; $env:SDL_AUDIODRIVER = 'dummy'
& $exe --no-launcher --rom "$roms\unregistered.sfc" --script "$root\tests\scripts\selfcheck.txt" *>&1 | Tee-Object "$logs\B_unregistered_rom.log" | Out-Null
"exit code = $LASTEXITCODE"
Copy-Item "$rel\last_run_report.json" "$probe\B_unregistered.report.json" -Force
Select-String -Path "$logs\B_unregistered_rom.log" -Pattern 'edition selection|not one of the editions|SHA-256|no program module|Use --rom' | ForEach-Object { "  " + $_.Line }
$b = Get-Content "$probe\B_unregistered.report.json" -Raw | ConvertFrom-Json
"  report after the refused run: reason=" + $b.reason + " frame=" + $b.status.frame
$b.breadcrumbs.events | Where-Object { $_.msg -match 'edition selection|rom ' } | ForEach-Object { "  t_ms=" + $_.t_ms + "  " + $_.msg }

"`n=== C. save-state round trip through the quick/numbered slot ==="
# Autosave = 1 makes the host save slot 0 at exit and load it at boot
# (runner/src/desktop/host_main.c:3981 load, :4589 save).
$cfg = "$rel\config.ini"
(Get-Content $cfg) -replace '^Autosave = 0', 'Autosave = 1' | Set-Content $cfg
"  config.ini Autosave line now: " + ((Get-Content $cfg | Select-String -Pattern '^Autosave').Line)
Set-Content -Path "$probe\script_pre.txt" -Value "until16 01c92 != 0000 300`ndump pre`nquit"
Set-Content -Path "$probe\script_post.txt" -Value "dump post`nquit"
$env:SNESRECOMP_DUMP_DIR = $dumps

"--- run 1: plays to the game's tick counter, dumps `pre`, quits (autosave writes slot 0) ---"
Remove-Item "$dumps\pre.*","$dumps\post.*" -ErrorAction SilentlyContinue
& $exe --no-launcher --rom $us --script "$probe\script_pre.txt" *>&1 | Tee-Object "$logs\C1_saveslot.log" | Out-Null
"exit code = $LASTEXITCODE"
Copy-Item "$rel\last_run_report.json" "$probe\C1_saveslot.report.json" -Force
Select-String -Path "$logs\C1_saveslot.log" -Pattern 'Saving|Loading|script f=|exit:|frame service|rom resolved|edition:' | ForEach-Object { "  " + $_.Line }
"--- state files under $rel\saves ---"
Get-ChildItem "$rel\saves" -Recurse -File | ForEach-Object { "  {0,9} B  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $_.Name }

"--- run 2: same ROM, boots into the saved state, dumps `post`, quits ---"
Copy-Item "$rel\last_run_report.json" "$probe\before-C2.report.json" -Force
& $exe --no-launcher --rom $us --script "$probe\script_post.txt" *>&1 | Tee-Object "$logs\C2_loadslot.log" | Out-Null
"exit code = $LASTEXITCODE"
Copy-Item "$rel\last_run_report.json" "$probe\C2_loadslot.report.json" -Force
Select-String -Path "$logs\C2_loadslot.log" -Pattern 'Saving|Loading|script f=|exit:|sdl compiled|frame service|resume state' | ForEach-Object { "  " + $_.Line }
$c2 = Get-Content "$probe\C2_loadslot.report.json" -Raw | ConvertFrom-Json
"  C2 report: reason=" + $c2.reason + " frame=" + $c2.status.frame
$c2.breadcrumbs.events | Where-Object { $_.msg -match 'savestate|resume|autosave' } | ForEach-Object { "  t_ms=" + $_.t_ms + "  " + $_.msg }

"--- the dumps both runs wrote ---"
foreach ($f in @("$dumps\pre.wram.bin", "$dumps\pre.vram.bin", "$dumps\pre.cgram.bin", "$dumps\pre.oam.bin", "$dumps\pre.sram.bin", "$dumps\post.wram.bin", "$dumps\post.vram.bin", "$dumps\post.cgram.bin", "$dumps\post.oam.bin", "$dumps\post.sram.bin")) {
  if (Test-Path $f) { "  {0,9} B  {1}  sha256 {2}" -f (Get-Item $f).Length, (Split-Path $f -Leaf), (Get-FileHash $f -Algorithm SHA256).Hash.ToLower() }
  else { "  MISSING: $f" }
}
foreach ($f in @("$dumps\pre.info.json", "$dumps\post.info.json", "$dumps\pre.regs.json", "$dumps\post.regs.json")) {
  if (Test-Path $f) { "  " + (Split-Path $f -Leaf) + ": " + ((Get-Content $f -Raw) -replace '\s+', ' ') }
}
"`n--- state files after run 2 ---"
Get-ChildItem "$rel\saves" -Recurse -File | ForEach-Object { "  {0,9} B  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $_.Name }

"`n=== D. leave the tree as found: restore config.ini and rom.cfg, re-hash the exe ==="
Copy-Item "$snap\config.ini" $cfg -Force
Copy-Item "$snap\rom.cfg" "$rel\rom.cfg" -Force
"  restored config.ini sha256 " + (Get-FileHash $cfg -Algorithm SHA256).Hash.ToLower() + " (snapshot was c3a51b1e7049b39a463e0b128136b0ec2161faedbbe16cfef96aca7d74e870a1)"
"  restored rom.cfg    sha256 " + (Get-FileHash "$rel\rom.cfg" -Algorithm SHA256).Hash.ToLower() + " (snapshot was 6680f87bf445d6eda9a63c700f27cd2ee3d48c32fbcd1ed4ff79b8cb6fbb7fe3)"
"  exe still: " + (Get-Item $exe).Length + " B  " + (Get-FileHash $exe -Algorithm SHA256).Hash.ToLower()
