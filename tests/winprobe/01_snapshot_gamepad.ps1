# Probe 1 on the Windows host (run over SSH): snapshot the state as found, then
# the first run with the gamepad plugged in.  Writes everything under
# C:\SR\probe\; it does not rebuild or touch the exe.
$ErrorActionPreference = 'Continue'
$exe = 'C:\SR\shadowrun\build-windows-x64\Release\ShadowrunSNESRecomp.exe'
$rel = 'C:\SR\shadowrun\build-windows-x64\Release'
$probe = 'C:\SR\probe'
$snap = "$probe\snap-before-20261122"

New-Item -ItemType Directory -Force -Path $probe, $snap | Out-Null

"=== snapshot of the tree as found (before anything this session changes) ==="
foreach ($f in @("$rel\rom.cfg", "$rel\config.ini", "$rel\keybinds.ini", "$rel\last_run_report.json", $exe)) {
  if (Test-Path $f) {
    $h = (Get-FileHash $f -Algorithm SHA256).Hash.ToLower()
    $i = Get-Item $f
    "  {0,-40} {1,10} B  {2}  {3}" -f $i.Name, $i.Length, $i.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $f
    "    sha256 $h"
    Copy-Item $f -Destination (Join-Path $snap (Split-Path $f -Leaf)) -Force
  } else { "  MISSING: $f" }
}
"--- saves tree as found ---"
if (Test-Path "$rel\saves") {
  Get-ChildItem "$rel\saves" -Recurse -File | ForEach-Object { "  {0,10} B  {1}  {2}" -f $_.Length, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $_.FullName }
  Copy-Item "$rel\saves" -Destination "$snap\saves" -Recurse -Force
} else { "  no saves dir under Release" }

"`n=== the joypad as Windows sees it ==="
Get-CimInstance Win32_PnPEntity | Where-Object { $_.Name -match 'controller|gamepad|Xbox|Wireless|joystick' } | ForEach-Object { "  PnP: " + $_.Name + "  status=" + $_.Status + "  class=" + $_.PnPClass }

"`n=== probe A: scripted USA self-check, same command as the first logged run, pad plugged in ==="
$env:SDL_VIDEODRIVER = 'dummy'; $env:SDL_AUDIODRIVER = 'dummy'
Set-Location C:\SR\shadowrun
$logA = "$probe\A_gamepad_usa.log"
& $exe --no-launcher --rom 'C:\SR\dumps\Shadowrun (USA).sfc' --script 'C:\SR\shadowrun\tests\scripts\selfcheck.txt' *>&1 | Tee-Object -FilePath $logA | Out-Null
"exit code = $LASTEXITCODE"
Copy-Item "$rel\last_run_report.json" "$probe\A_gamepad_usa.report.json" -Force
"`n--- gamepad + edition + exit lines from $logA ---"
Select-String -Path $logA -Pattern 'Gamepad|edition selection|SnesInit|exit:|script f=|SDL init ok|frame service' | ForEach-Object { "  " + $_.Line }

"`n=== the exe after the run: unchanged, and still the digest they reported ==="
$i = Get-Item $exe
"  {0} B  {1}" -f $i.Length, $i.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
"  sha256 " + (Get-FileHash $exe -Algorithm SHA256).Hash.ToLower()
"  expected from their certutil: 35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9"
