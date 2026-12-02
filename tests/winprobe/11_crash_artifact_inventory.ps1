# Probe 11 on the Windows host (over SSH): inventory the post-mortem artifacts the
# crash left on disk, so they can be fetched read-only and decoded offline.
#
# Evidence windows_native_run.md sections 8.5, 10 and 11 narrowed the crash to the
# real AMD OpenGL driver on a GPU-backed presenter, and two of its offsets are in
# the committed SEH reports (probe 8 config B: atio6axx.dll + 0x874C23, probe 9
# config H: atio6axx.dll + 0x174262A).  Reading those offsets needs the file the
# driver loaded, not a guess at it, and probe 8 config B also wrote a minidump from
# inside the process (the framework's own MiniDumpWriteDump path, see section 10.2).
# This script only inventories: size, LastWriteTime, SHA-256, and the identity of
# the module as Windows sees it (FileVersion/FileDescription/Company).
#
# It writes NOTHING.  Everything it touches is opened read-only:
#   C:\SR\shadowrun\build-windows-x64\Release\crash_minidump_20261124_092124.dmp
#   the atio6axx.dll of record under C:\Windows\System32\DriverStore\...
#   C:\Windows\System32\win32u.dll
# It also re-hashes the shipped exe and config.ini, because a round that reads the
# shipped tree has to show the tree is what it was before the round.
# No registry keys, no services, no network.
$ErrorActionPreference = 'Continue'

function Show-Item([string]$p, [string]$what) {
  if (-not (Test-Path -LiteralPath $p)) {
    "  {0,-22} (not present)  {1}" -f $what, $p
    return
  }
  $i = Get-Item -LiteralPath $p
  $h = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  "  {0,-22} {1,10} B  {2}  sha256 {3}" -f $what, $i.Length, $i.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $h
  $v = $i.VersionInfo
  if ($v -and $v.FileVersion) {
    "  {0,-22} file version {1}  product {2}" -f '', $v.FileVersion, $v.ProductVersion
    "  {0,-22} description {1}  company {2}" -f '', $v.FileDescription, $v.CompanyName
  }
  "  {0,-22} path {1}" -f '', $p
}

"=== probe 11: inventory of the crash post-mortem artifacts, read-only ==="
"started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
"  computer: $env:COMPUTERNAME   console session: $((Get-Process -Id $PID).SessionId)   user: $env:USERNAME"
$q = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
"  OS $($q.ProductName) $($q.DisplayVersion) build $($q.CurrentBuild).$($q.UBR)"

"`n--- the minidump the process wrote itself ---"
Show-Item 'C:\SR\shadowrun\build-windows-x64\Release\crash_minidump_20261124_092124.dmp' 'minidump'

"`n--- the driver that owns both fault rip values ---"
$dll = 'C:\Windows\System32\DriverStore\FileRepository\c0360470.inf_amd64_b06c374aee20d185\B360357\atio6axx.dll'
Show-Item $dll 'atio6axx.dll'
"  every atio6axx.dll on the box, so the one above is not cherry-picked:"
Get-ChildItem -Path 'C:\Windows\System32\DriverStore\FileRepository' -Filter atio6axx.dll -Recurse -ErrorAction SilentlyContinue |
  ForEach-Object { "    {0,10} B  {1}" -f $_.Length, $_.FullName }

"`n--- the module the syscall stub frame sits in ---"
Show-Item 'C:\Windows\System32\win32u.dll' 'win32u.dll'

"`n--- the shipped tree, re-hashed to show this round only read it ---"
Show-Item 'C:\SR\shadowrun\build-windows-x64\Release\ShadowrunSNESRecomp.exe' 'exe of record'
Show-Item 'C:\SR\shadowrun\build-windows-x64\Release\config.ini' 'shipped config.ini'

"`n--- the shipped Release directory, listed so the minidump's place in it is visible ---"
Get-ChildItem -LiteralPath 'C:\SR\shadowrun\build-windows-x64\Release' |
  ForEach-Object { "  {0,10} N  {1}" -f $_.Length, $_.Name }

"`nPROBE11 RESULT: complete (inventory only, nothing written)"
"finished: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
