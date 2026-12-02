# Probe 3 on the Windows host (over SSH): the cold-boot control for the save-state
# round trip.  Autosave is back to 0 (the value found on the box), so the host does
# not load slot 0 at boot; the run reaches 0 frames and dumps the state a cold boot
# produces.  If that dump differs from the `post` dump that came out of the loaded
# state, the match between `pre` and `post` was the save state doing its job rather
# than two cold boots happening to agree.
$ErrorActionPreference = 'Continue'
$root = 'C:\SR\shadowrun'
$rel = "$root\build-windows-x64\Release"
$exe = "$rel\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$ctrl = "$probe\dumps-ctrl"
$us = 'C:\SR\dumps\Shadowrun (USA).sfc'
New-Item -ItemType Directory -Force -Path $ctrl | Out-Null

"=== config.ini as restored (Autosave must be 0) ==="
(Get-Content "$rel\config.ini" | Select-String -Pattern '^Autosave').Line
"  config.ini sha256 " + (Get-FileHash "$rel\config.ini" -Algorithm SHA256).Hash.ToLower()

"=== control run: cold boot, 0 frames, dump `ctrl` ==="
Set-Content -Path "$probe\script_ctrl.txt" -Value "dump ctrl`nquit"
$env:SNESRECOMP_DUMP_DIR = $ctrl
$env:SDL_VIDEODRIVER = 'dummy'; $env:SDL_AUDIODRIVER = 'dummy'
Copy-Item "$rel\last_run_report.json" "$probe\before-ctrl.report.json" -Force
Set-Location $root
& $exe --no-launcher --rom $us --script "$probe\script_ctrl.txt" *>&1 | Tee-Object "$probe\logs\D_control.log" | Out-Null
"exit code = $LASTEXITCODE"
Copy-Item "$rel\last_run_report.json" "$probe\D_control.report.json" -Force
Select-String -Path "$probe\logs\D_control.log" -Pattern 'Loading|Saving|savestate|script f=|exit:|frame service|rom resolved|edition:' | ForEach-Object { "  " + $_.Line }

"=== the control dumps ==="
foreach ($f in @("$ctrl\ctrl.wram.bin", "$ctrl\ctrl.vram.bin", "$ctrl\ctrl.cgram.bin", "$ctrl\ctrl.oam.bin", "$ctrl\ctrl.sram.bin")) {
  if (Test-Path $f) { "  {0,9} B  {1}  sha256 {2}" -f (Get-Item $f).Length, (Split-Path $f -Leaf), (Get-FileHash $f -Algorithm SHA256).Hash.ToLower() }
  else { "  MISSING: $f" }
}
"  ctrl.info.json: " + ((Get-Content "$ctrl\ctrl.info.json" -Raw) -replace '\s+', ' ')

"=== the save file is still the one probe 2 wrote, untouched by this run ==="
Get-ChildItem "$rel\saves" -Recurse -File | ForEach-Object { "  {0,9} B  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $_.Name }

"=== leaving rom.cfg as found (a successful run rewrites it to the ROM it used) ==="
"  before restore: " + (Get-FileHash "$rel\rom.cfg" -Algorithm SHA256).Hash.ToLower()
Copy-Item "$probe\snap-before-20261122\rom.cfg" "$rel\rom.cfg" -Force
"  after restore:  " + (Get-FileHash "$rel\rom.cfg" -Algorithm SHA256).Hash.ToLower()

"=== nothing else about the tree moved ==="
foreach ($p in @("$rel\config.ini", "$rel\rom.cfg", $exe)) {
  "  " + (Get-FileHash $p -Algorithm SHA256).Hash.ToLower() + "  " + $p
}
