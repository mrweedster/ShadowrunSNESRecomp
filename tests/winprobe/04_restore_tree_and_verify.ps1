# Probe 4 on the Windows host (over SSH): put the tree back exactly as probe 1 found it,
# and prove it by hashing everything the probes were able to touch.  The probes edit
# config.ini (Autosave) and rom.cfg, and the host itself writes saves/*.srm and, for the
# save-state round trip, saves/save0.sav.  This restores all of it from
# C:\SR\probe\snap-before-20261122 and then prints the digest of each file side by side,
# so "left as found" is a measured statement rather than an intention.
$ErrorActionPreference = 'Continue'
$root = 'C:\SR\shadowrun'
$rel = "$root\build-windows-x64\Release"
$exe = "$rel\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$snap = "$probe\snap-before-20261122"

"=== saves tree before restore ==="
cmd /c "dir /s /b $rel\saves"

"=== what the snapshot holds ==="
cmd /c "dir /s /b $snap\saves"

"=== restoring ==="
# The slot-0 state file is this round's artifact and was not there before it.
if (Test-Path "$rel\saves\save0.sav") { Remove-Item "$rel\saves\save0.sav" -Force; "  removed saves\save0.sav" }
Copy-Item "$snap\saves\save.srm" "$rel\saves\save.srm" -Force
Copy-Item "$snap\saves\save.srm.bak" "$rel\saves\save.srm.bak" -Force
Copy-Item "$snap\saves\de\save.srm" "$rel\saves\de\save.srm" -Force
Copy-Item "$snap\saves\de\save.srm.bak" "$rel\saves\de\save.srm.bak" -Force
Copy-Item "$snap\config.ini" "$rel\config.ini" -Force
Copy-Item "$snap\rom.cfg" "$rel\rom.cfg" -Force
Copy-Item "$snap\keybinds.ini" "$rel\keybinds.ini" -Force
Copy-Item "$snap\last_run_report.json" "$rel\last_run_report.json" -Force

"=== saves tree after restore ==="
cmd /c "dir /s /b $rel\saves"

"=== digest of every file this round could have moved: snapshot vs now ==="
foreach ($p in @("config.ini", "rom.cfg", "keybinds.ini", "last_run_report.json", "saves\save.srm", "saves\save.srm.bak", "saves\de\save.srm", "saves\de\save.srm.bak")) {
  $a = (Get-FileHash "$snap\$p" -Algorithm SHA256).Hash.ToLower()
  $b = (Get-FileHash "$rel\$p" -Algorithm SHA256).Hash.ToLower()
  $verdict = if ($a -eq $b) { "match" } else { "DIFFERS" }
  "  {0,-24} snapshot {1}" -f $p, $a
  "  {0,-24} now      {1}  {2}" -f "", $b, $verdict
}

"=== the exe of record, unchanged throughout ==="
"  {0} B  sha256 {1}" -f (Get-Item $exe).Length, (Get-FileHash $exe -Algorithm SHA256).Hash.ToLower()

"=== the probe directory this round left behind (nothing else was written) ==="
cmd /c "dir /b $probe"
