# Probe 8 on the Windows host (over SSH): narrowing the section 8.5 heap corruption.
#
# section 8.5 established: in an SSH session (no interactive desktop), the exe of record with
# the real video and audio drivers prints "window created: 960x720 flags=0x20" and
# dies with 0xC0000374 (STATUS_HEAP_CORRUPTION) before "entering main loop".  The
# corruption itself was unexplained, and section 8.7 left it open.
#
# This probe narrows it in three ways and leaves the scene of the crime behind:
#  (a) a 2x2 matrix of SDL_VIDEODRIVER x SDL_AUDIODRIVER (windows|dummy x wasapi|dummy),
#      the same exe, the same script, so the combination the finding needs is measured;
#  (b) crash-dump plumbing, learned the hard way: an earlier run of this probe the
#      same morning set WER LocalDumps (DumpType=2) and got zero dumps for three
#      crashes.  The reason is visible in the framework source: the heap failure is
#      reported by ntdll through its silent-process-exit path, which bypasses SEH --
#      the framework's own SetUnhandledExceptionFilter(seh_handler) (framework
#      host_main.c:3320, pinned 773285b8) never printed its "SEH CRASH" line, no
#      post-mortem report was written, and the exit code was just the exception code.
#      So the probe ALSO writes the documented SilentProcessExit settings (HKLM WER
#      under the image name: ReportingMode=1, DumpType=2 full dump, written into the
#      LocalDumps DumpFolder) and dumps the Application event log, where heap
#      failures record their failure code.  The box has no debugger and the Release
#      build carries no .pdb, so a dump here is read as raw streams
#      (tests/winprobe/dump_read.py), not as symbols;
#  (c) a page-heap pair on the crashing combination, standard then full:
#      IFEO GlobalFlag=0x70 (loader heap flags TAIL|FREE|VALIDATE_PARAMETERS, i.e.
#      standard page heap) and GlobalFlag=0x02004170 (gflags /p /full: those bits
#      plus PAGE_ALLOCS guard pages, VALIDATE_ALL and the user stack-trace
#      database).  If the corruption is a bad write, the guard pages should turn the
#      deferred metadata check into an access violation AT the corrupting
#      instruction -- which the framework's seh_handler (host_main.c:2482) does
#      catch, naming the last recompiled function on stderr and writing its
#      post-mortem into the report file.
#
# Writes: C:\SR\probe only, plus two registry keys (HKLM LocalDumps, HKLM IFEO) that
# this probe deletes again and verifies gone.  The shipped build directory, its
# config and the exe of record are not written; runs rewrite last_run_report.json in
# the Release dir, exactly as section 8.6 measured, so the report copies below carry their
# own timestamp fields.
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$rel   = "$root\build-windows-x64"
$exe   = "$rel\Release\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs  = "$probe\logs"
$us    = 'C:\SR\dumps\Shadowrun (USA).sfc'
$dumps = "$probe\crashdumps"
$werRoot = 'HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting'
$werKey  = "$werRoot\LocalDumps\ShadowrunSNESRecomp.exe"
$sepKey  = "$werRoot\ShadowrunSNESRecomp.exe\SilentProcessExit"
$ifeoKey = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\ShadowrunSNESRecomp.exe'

function Show-Digest([string]$p, [string]$what) {
  if (Test-Path -LiteralPath $p) {
    $i = Get-Item -LiteralPath $p
    "  {0,-28} {1,10} B  sha256 {2}" -f $what, $i.Length, (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  } else {
    "  {0,-28} (not present)" -f $what
  }
}
function Report-Stamp() {
  if (Test-Path -LiteralPath "$rel\Release\last_run_report.json") {
    (Get-Content -LiteralPath "$rel\Release\last_run_report.json" -Raw | ConvertFrom-Json).timestamp
  } else { 'NO REPORT ON DISK' }
}
function HexExit([int64]$code) {
  if ($code -lt 0) { $code += 4294967296 }
  '0x{0:X8}' -f $code
}

"=== probe 8: narrowing the section 8.5 SSH-session heap corruption, 2026-11-24 ==="
"host: $env:COMPUTERNAME, PowerShell $($PSVersionTable.PSVersion)"
Show-Digest $exe 'exe of record, before'
Show-Digest $us  'ROM (USA dump)'
"  the dump files on disk in $dumps before this probe:"
if (Test-Path -LiteralPath $dumps) {
  Get-ChildItem -LiteralPath $dumps -File | ForEach-Object { "    $($_.Name)  $($_.Length) B" }
} else { "    (the directory does not exist yet)" }
if (Test-Path -LiteralPath "$rel\Release\last_run_report.json") {
  Copy-Item -LiteralPath "$rel\Release\last_run_report.json" -Destination "$probe\H0_before.report.json" -Force
  "  H0_before.report.json  sha256 " + (Get-FileHash "$probe\H0_before.report.json" -Algorithm SHA256).Hash.ToLower()
} else {
  "  H0_before: no report on disk to snapshot"
}
"  its timestamp field: " + (Report-Stamp)
""

"=== WER LocalDumps for this exe (HKLM; deleted again at the end of this probe) ==="
reg add $werKey /v DumpFolder /t REG_EXPAND_SZ /d $dumps /f 2>&1 | ForEach-Object { "  $_" }
reg add $werKey /v DumpType   /t REG_DWORD /d 2 /f 2>&1 | ForEach-Object { "  $_" }
reg add $werKey /v DumpCount  /t REG_DWORD /d 10 /f 2>&1 | ForEach-Object { "  $_" }
"  the key as written:"
reg query $werKey 2>&1 | ForEach-Object { "  $_" }
New-Item -ItemType Directory -Force -Path $dumps | Out-Null
""

"=== WER SilentProcessExit for this image (HKLM; deleted again at the end) ==="
"  the heap-failure path terminates the process without passing SEH, which is why"
"  the LocalDumps key alone stayed silent in the earlier run of this probe; the"
"  SilentProcessExit settings are the documented way to make that path write a dump:"
reg add $sepKey /v ReportingMode /t REG_DWORD /d 1 /f 2>&1 | ForEach-Object { "  $_" }
reg add $sepKey /v DumpType      /t REG_DWORD /d 2 /f 2>&1 | ForEach-Object { "  $_" }
"  the key as written:"
reg query $sepKey 2>&1 | ForEach-Object { "  $_" }
"  WER root policy values, if the machine has any (Disabled would block both):"
reg query $werRoot 2>&1 | ForEach-Object { "  $_" }
Get-Service WerSvc | ForEach-Object { "  WerSvc service: $($_.Status)" }
""

# Everything the variant run prints goes to the log (the function's output stream);
# the exit code travels in $exitCode, a script-scoped map, because a PowerShell
# function's return value is its whole output stream and cannot also be a status.
$exitCode = @{}
function Run-Variant([string]$tag, [string]$video, [string]$audio) {
  "=== variant ${tag}: SDL_VIDEODRIVER=$video SDL_AUDIODRIVER=$audio ==="
  $env:SDL_VIDEODRIVER = $video
  $env:SDL_AUDIODRIVER = $audio
  $env:SNESRECOMP_DUMP_DIR = "$probe\dumps-h$tag"
  Set-Content -LiteralPath "$probe\script_h$tag.txt" -Value "dump h$tag`nquit"
  & $exe --no-launcher --rom $us --script "$probe\script_h$tag.txt" *>&1 | Tee-Object "$logs\H$tag.log" | Out-Null
  $ec = [int64]$LASTEXITCODE
  $exitCode[$tag] = HexExit $ec
  "  exit code = $LASTEXITCODE  (as status: $($exitCode[$tag]))"
  Select-String -LiteralPath "$logs\H$tag.log" -Pattern 'SDL init ok|window created|audio device|script f=|exit:|entering main loop' | ForEach-Object { "    log: " + $_.Line }
  "  report timestamp on disk now: " + (Report-Stamp)
  if (Test-Path -LiteralPath "$rel\Release\last_run_report.json") {
    Copy-Item -LiteralPath "$rel\Release\last_run_report.json" -Destination "$probe\H${tag}_after.report.json" -Force
  } else {
    "  (no report on disk to copy)"
  }
  Start-Sleep -Seconds 2   # the silent-exit monitor may still be writing the dump; round one listed too eagerly
  "  dumps in ${dumps} now:"
  $files = @(Get-ChildItem -LiteralPath $dumps -File)
  if ($files.Count -eq 0) { "    (none)" } else { $files | ForEach-Object { "    $($_.Name)  $($_.Length) B  mtime $($_.LastWriteTime.ToString('s'))" } }
}

Run-Variant 'A' 'windows' 'wasapi'   # section 8.5's pair, pinned explicitly
Run-Variant 'B' 'windows' 'dummy'
Run-Variant 'C' 'dummy'    'wasapi'
Run-Variant 'D' 'dummy'    'dummy'   # the same-session control
""

"=== the page-heap pair on the crashing combination ==="
"  IFEO for ${exe}:"
"  standard first: GlobalFlag 112 = 0x70 = TAIL|FREE|VALIDATE_PARAMETERS (the"
"  deferred-metadata checks stay deferred, so this one is expected to crash with"
"  the same 0xC0000374 as A/B -- its job is to show the heap flags, not to move"
"  the fault; then full: 33571184 = 0x02004170 adds PAGE_ALLOCS guard pages,"
"  VALIDATE_ALL and the user stack-trace database (gflags /p /full), so a bad"
"  write should fault AT the corrupting instruction instead, as an access"
"  violation the framework's own seh_handler reports by name."
reg add $ifeoKey /v GlobalFlag /t REG_DWORD /d 112 /f 2>&1 | ForEach-Object { "  $_" }
"  the key as written:"
reg query $ifeoKey 2>&1 | ForEach-Object { "  $_" }
Run-Variant 'E' 'windows' 'wasapi'
reg add $ifeoKey /v GlobalFlag /t REG_DWORD /d 33571184 /f 2>&1 | ForEach-Object { "  $_" }
"  the key as written now:"
reg query $ifeoKey 2>&1 | ForEach-Object { "  $_" }
Run-Variant 'F' 'windows' 'wasapi'
""

"=== what the Application event log recorded, this machine's own account ==="
"  (last 8 events per provider; round one of this probe and section 8.5 crashed the same"
"  image on the same day, so earlier entries here belong to those runs too)"
foreach ($prov in 'Application Error', 'Windows Error Reporting', 'Application Popup') {
  "  --- provider: $prov"
  try {
    Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = $prov } -MaxEvents 8 -ErrorAction Stop | ForEach-Object {
      "    [$($_.TimeCreated.ToString('s'))] id=$($_.Id)"
      ($_.Message -split "`r?`n") | ForEach-Object { "        $_" }
    }
  } catch {
    "    (query found nothing: $($_.Exception.Message.Trim()))"
  }
}
""

"=== registry cleanup: the probe removes every key it wrote ==="
reg delete $ifeoKey /f 2>&1 | ForEach-Object { "  $_" }
"  IFEO key after delete:"
reg query $ifeoKey 2>&1 | ForEach-Object { "    $_" }
reg delete "$werRoot\ShadowrunSNESRecomp.exe" /f 2>&1 | ForEach-Object { "  $_" }
"  SilentProcessExit key after delete:"
reg query $sepKey 2>&1 | ForEach-Object { "    $_" }
reg delete $werKey /f 2>&1 | ForEach-Object { "  $_" }
"  LocalDumps key after delete:"
reg query $werKey 2>&1 | ForEach-Object { "    $_" }
""

"=== the dumps this probe left behind, hashed ==="
$n = 0
foreach ($f in (Get-ChildItem -LiteralPath $dumps -File | Sort-Object Name)) {
  "  {0,-48} {1,10} B  sha256 {2}" -f $f.Name, $f.Length, (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLower()
  $n = $n + 1
}
"  dump files: $n"
""

"=== the exe of record, after ==="
Show-Digest $exe 'exe of record, after'
""

"=== the matrix in one table ==="
"  A  video=windows audio=wasapi   exit $($exitCode['A'])"
"  B  video=windows audio=dummy    exit $($exitCode['B'])"
"  C  video=dummy    audio=wasapi  exit $($exitCode['C'])"
"  D  video=dummy    audio=dummy   exit $($exitCode['D'])"
"  E  = A, standard page heap (IFEO GlobalFlag 0x70)          exit $($exitCode['E'])"
"  F  = A, full page heap (IFEO GlobalFlag 0x02004170)        exit $($exitCode['F'])"
# The ssh caller cannot use this process's exit status: PowerShell reports 1 for a
# successful child that wrote anything to stderr (the port's own host_report line does,
# and the caller's wrapper re-wraps that as a NativeCommandError), so the variants'
# exit codes are recorded above and the last line is the machine-readable verdict the
# driver and the witness read.
"PROBE8 RESULT: complete (A=$($exitCode['A']), B=$($exitCode['B']), C=$($exitCode['C']), D=$($exitCode['D']), E=$($exitCode['E']), F=$($exitCode['F']), dumps=$n)"
exit 0
