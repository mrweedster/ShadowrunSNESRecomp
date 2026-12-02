# Probe 13 on the Windows host (over SSH): the one condition every earlier round shared,
# now varied.  Sections 8.5, 10, 11 and 12 all recorded the same shape -- the real AMD
# driver on a GPU-backed presenter, reached from an SSH-spawned process, ending at
# 0xC0000374 with no run report and no post-mortem of any kind.  Every one of those runs was
# spawned by sshd, which puts the process in session 0; none of those rounds recorded
# whether anyone was sitting at the console, and probe 11's header line `console session: 0`
# was in fact `(Get-Process -Id $PID).SessionId` -- the probe's own session id, not an
# inventory of the console session.  At 19:31 local on 2026-11-24 the tester logged in at
# the console (witnessed by the fetched `query session` and `quser` captures under
# tests/out/winprobe/raw/session/), so the same configuration can be run again with a
# desktop session attached and everything else held still.
#
# What is held still, and what is not:
#  - the probe process still runs in session 0, spawned by sshd, exactly as in sections
#    8-12: this is NOT the tester's own interactive run, it is the SSH run with a console
#    session also present.  Both facts are queried inside this probe and printed, so the
#    condition under test is the condition the witness pins;
#  - the same exe of record, the same three box ROM copies, the same committed script
#    instruments, the same probe-local COPY method (shipped tree read-only, digested
#    before and after);
#  - the only difference is that a console session exists and is Active.
#
# Four runs became five once the matrix was written out; all five come from the copy:
#   K1  USA dump      selfcheck.txt        Renderer = opengl   windows video + wasapi
#   K2  USA dump      selfcheck.txt        Renderer = software  windows video + wasapi
#   K3  Sweden dump   selfcheck-intl.txt   Renderer = opengl   (probe 12's run O config)
#   K4  USA dump      selfcheck.txt        Renderer = opengl   SDL_VIDEODRIVER=dummy
#   K5  USA dump      selfcheck.txt        Renderer = software SDL_VIDEODRIVER=dummy
# K1/K3 are the configurations that died; K2 is the §11 software control.  K4 and K5 are the
# two cells of the {video driver} x {presenter} matrix that sections 10 and 11 left half
# empty, so a changed outcome can be pinned to a cell rather than to a session.
#
# The post-mortem question rides along.  Section 8/9 (probe 8) established that heap
# failures never pass through the process's own SEH filter and that the framework's
# SetUnhandledExceptionFilter/SetErrorMode pair suppresses WER for the process, which is
# why the 0xC0000374 runs left nothing behind.  WER's report directories and the
# LocalDumps registry keys are therefore inventoried read-only before and after the runs:
# if an interactive session reopens any of those paths, that is visible here rather than
# assumed.
#
# Every session inventory line is queried inside the probe, before and after the runs,
# because the condition being tested is the condition the witness has to pin: the probe's
# own session id and the console session inventory are reported separately and labelled.
#
# Writes: C:\SR\probe only -- rel-con (the copy, its config.ini, its saves/, its crash
# artifacts if any), p13logs\K1.log..K5.log (the per-run tee logs), art-con (any post-mortem
# a run produced, moved out of the copy before it is removed), K?_after.report.json when a run
# writes a report.  The driver's own redirect for this probe's session log goes to
# C:\SR\probe\p13_session.log, outside p13logs, so that directory holds only this pass's runs.  Read-only: the shipped Release tree, the exe of record, the three ROM copies
# in C:\SR\dumps, the WER report directories and the registry (queried, never written).
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$rel   = "$root\build-windows-x64"
$exe   = "$rel\Release\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
# A directory of this probe's own: the shared C:\SR\probe\logs has held the tee logs of
# probes 8-12, and on an earlier pass of this probe that meant a fetch picked up files from a
# previous pass.  Nothing in here can be, so the set that is fetched is exactly this pass.
$logs  = "$probe\p13logs"
$copy  = "$probe\rel-con"
$cexe  = "$copy\ShadowrunSNESRecomp.exe"
$ccfg  = "$copy\config.ini"

$roms = [ordered]@{
  us = 'C:\SR\dumps\Shadowrun (USA).sfc';
  sv = 'C:\SR\dumps\Shadowrun (Sweden).sfc'
}
$wantSha = @{
  us = 'e6bc0a595d5c7c4bc0bbb61ffe35a70288a77eb78544ed74682d489a9e6f07f4';
  sv = '4fb9eb8fa4d9c3a0b6c24bac5b0a0b0f079f083f5e6dfa937a161c8f4bcde853'
}
$idFile = @{ us = 'rom_identity.txt'; sv = 'rom_identity.sv.txt' }
$staged = @('selfcheck.txt', 'selfcheck-intl.txt')

function Show-Digest([string]$p, [string]$what) {
  if (Test-Path -LiteralPath $p) {
    $i = Get-Item -LiteralPath $p
    "  {0,-32} {1,10} B  sha256 {2}" -f $what, $i.Length, (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  } else {
    "  {0,-32} (not present)" -f $what
  }
}
function HexExit([int64]$code) {
  if ($code -lt 0) { $code += 4294967296 }
  '0x{0:X8}' -f $code
}
function Set-CfgRenderer([string]$id) {
  $text = Get-Content -Raw -LiteralPath $ccfg
  if ($text -match '(?m)^Renderer[ \t]*=') {
    $text = $text -replace '(?m)^([ \t]*)Renderer[ \t]*=.*$', "`$1Renderer = $id"
  } else {
    $text = $text -replace '(?m)^(\[Graphics\][ \t]*\r?\n)', "`$1Renderer = $id`r`n"
  }
  Set-Content -LiteralPath $ccfg -Value $text -NoNewline
}
function Show-Cfg([string]$tag) {
  Select-String -LiteralPath $ccfg -Pattern '^\[Graphics\]|^\s*Renderer\s*=|^\s*Autosave\s*=' | ForEach-Object { "    $tag line $($_.LineNumber): $($_.Line)" }
}
# The session condition, queried rather than assumed.  `query session` and `quser` are the
# in-box tools for this; the probe's own session id comes from its process.
function Show-Session([string]$tag) {
  "  --- session inventory $tag ---"
  "  probe process: pid $PID  session id $((Get-Process -Id $PID).SessionId)  user $env:USERNAME"
  $qs = & query session 2>&1 | Out-String
  ($qs -split "`r?`n") | Where-Object { $_ -match 'SESSIONNAME|console|services|rdp' } | ForEach-Object { "    query session: $($_.TrimEnd())" }
  $qu = & quser 2>&1 | Out-String
  ($qu -split "`r?`n") | Where-Object { $_.Trim().Length -gt 0 } | ForEach-Object { "    quser: $($_.TrimEnd())" }
}
# Read-only WER inventory: the two report directories and the LocalDumps keys.  The report
# directories are also counted by the name they carry, because probe 10's helper (canary.exe)
# is a .NET process whose exceptions WER does capture, while the port itself is the case the
# sections 8/9 finding says WER never reaches.  Both counts are printed so that contrast is
# visible rather than assumed.
function Show-WER([string]$tag) {
  "  --- WER inventory $tag ---"
  foreach ($d in @('C:\ProgramData\Microsoft\Windows\WER\ReportArchive',
                   'C:\ProgramData\Microsoft\Windows\WER\ReportQueue')) {
    if (Test-Path -LiteralPath $d) {
      $all = @(Get-ChildItem -LiteralPath $d -Directory -ErrorAction SilentlyContinue)
      "    $d : $($all.Count) report dir(s)"
      foreach ($pat in @('shadowrun', 'canary')) {
        $hit = @($all | Where-Object { $_.Name -match $pat })
        "      names containing '$pat': $($hit.Count)"
        foreach ($x in ($hit | Sort-Object LastWriteTime -Descending | Select-Object -First 3)) {
          "        $($x.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))  $($x.Name)"
        }
      }
      foreach ($x in ($all | Sort-Object LastWriteTime -Descending | Select-Object -First 2)) {
        "      newest overall: $($x.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))  $($x.Name)"
      }
    } else {
      "    $d : (absent)"
    }
  }
  foreach ($k in @('HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps',
                   'HKCU:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps')) {
    if (Test-Path -LiteralPath $k) {
      $p = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
      $vals = @($p.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS_' } | ForEach-Object { "$($_.Name)=$($_.Value)" })
      $subs = @(Get-ChildItem -LiteralPath $k -ErrorAction SilentlyContinue).Count
      if ($vals.Count -eq 0) {
        "    $k : present, no values, $subs subkey(s)"
      } else {
        "    $k : present, $subs subkey(s), values: $($vals -join '  ')"
      }
    } else {
      "    $k : (absent)"
    }
  }
}
function Report-Bc([string]$p) {
  if (-not (Test-Path -LiteralPath $p)) { "    (no run report on disk)" ; return }
  $j = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
  "    report: reason=$($j.reason) status.frame=$($j.status.frame)"
  if ($j.seh) {
    "    report seh: code=0x{0:X8} address=0x{1:X}" -f $j.seh.code, $j.seh.address
  }
  if ($j.breadcrumbs -and $j.breadcrumbs.events) {
    foreach ($e in $j.breadcrumbs.events) {
      if ($e.msg -match 'config dir anchored|rom loaded|rom resolved|edition selection|SnesInit|renderer initialized|window created|GL |opengl|exit:|video totals') {
        "    bc t=$($e.t_ms): $($e.msg)"
      }
    }
  }
}

$exitCode = @{}
function Run-One([string]$tag, [string]$romKey, [string]$script, [string]$renderer, [string]$video) {
  "=== run ${tag}: $romKey dump, $script, Renderer=$renderer, video=$video + wasapi ==="
  $env:SDL_VIDEODRIVER = $video
  $env:SDL_AUDIODRIVER = 'wasapi'
  # Assert the presenter actually in force at run time, rather than trusting that the config
  # edit above took: on an earlier pass of this probe one run inherited the previous run's
  # Renderer and silently duplicated its cell, so the mismatch is now printed where it shows.
  $m = Select-String -LiteralPath $ccfg -Pattern '^\s*Renderer\s*=\s*(\S+)' | Select-Object -Last 1
  if ($m) {
    $actual = $m.Matches[0].Groups[1].Value
    if ($actual -eq $renderer) {
      "  config Renderer in force at run time: $actual (this run asked for $renderer)"
    } else {
      "  config Renderer in force at run time: $actual (this run asked for $renderer)  <-- MISMATCH"
    }
  } else {
    "  config Renderer in force at run time: (no Renderer line in $ccfg)"
  }
  "  SDL_VIDEODRIVER=$env:SDL_VIDEODRIVER  SDL_AUDIODRIVER=$env:SDL_AUDIODRIVER"
  # Re-query the console session for each run, so the log bounds when the condition under
  # test held rather than only when the probe started and ended.
  $cl = @((& query session 2>&1 | Out-String) -split "`r?`n" | Where-Object { $_ -match '^\s*>?\s*(console|SESSIONNAME)' })
  "  console session at run time: $($cl -join '   ')"
  # Same two guards probe 12 learned: no stale report to be mistaken for this run's, and
  # no inherited crash artifact in the copy that could be read as this run's post-mortem.
  if (Test-Path -LiteralPath "$copy\last_run_report.json") { Remove-Item -LiteralPath "$copy\last_run_report.json" -Force }
  & $cexe --no-launcher --rom $roms[$romKey] --script "$probe\$script" *>&1 | Tee-Object "$logs\$tag.log" | Out-Null
  $ec = [int64]$LASTEXITCODE
  $exitCode[$tag] = HexExit $ec
  "  exit code = $LASTEXITCODE  (as status: $($exitCode[$tag]))"
  if (Test-Path -LiteralPath "$copy\last_run_report.json") {
    Copy-Item -LiteralPath "$copy\last_run_report.json" -Destination "$probe\${tag}_after.report.json" -Force
    Report-Bc "$probe\${tag}_after.report.json"
  } else {
    "    (no report in the copy dir: this run never reached its exit reporter)"
  }
  $art = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
  if ($art.Count -eq 0) {
    "    post-mortem in the copy: none matching crash_* exists"
  } else {
    foreach ($it in $art) { "    post-mortem in the copy: {0,-34} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower() }
  }
  "  last line of the tee log: " + ((Get-Content -LiteralPath "$logs\$tag.log") | Select-Object -Last 1)
}

"=== probe 13: the section 8.5 crash configuration, with an interactive console session present, 2026-11-24 ==="
New-Item -ItemType Directory -Force -Path $logs | Out-Null
Remove-Item -Path "$probe\K*_after.report.json" -Force -ErrorAction SilentlyContinue
# The driver removes this directory before the pass, so the tee logs in it cannot be an
# earlier pass's, and the emptiness is printed rather than assumed.
$here = @(Get-ChildItem -LiteralPath $logs -File -ErrorAction SilentlyContinue)
if ($here.Count -eq 0) {
  "  log dir $logs is empty at probe start, as the driver's clear step intends"
} else {
  "  log dir $logs was NOT empty at probe start:"
  foreach ($it in $here) { "    $($it.Name) $($_.Length) B  modified $($it.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))" }
}
"host: $env:COMPUTERNAME, PowerShell $($PSVersionTable.PSVersion)"
Show-Session 'at probe start'
Show-WER 'at probe start'
Show-Digest $exe 'exe of record, before'
Show-Digest "$rel\Release\config.ini" 'shipped config.ini (read-only)'
Show-Digest "$rel\Release\rom.cfg" 'shipped rom.cfg (read-only)'
""

"=== the ROM copies this round uses, digested against the identity files ==="
foreach ($k in $roms.Keys) {
  $h = (Get-FileHash -LiteralPath $roms[$k] -Algorithm SHA256).Hash.ToLower()
  $ok = if ($h -eq $wantSha[$k]) { 'MATCHES' } else { 'DOES NOT MATCH' }
  "  {0}  {1}" -f $k, $roms[$k]
  "      {0,10} B  sha256 {1}" -f (Get-Item -LiteralPath $roms[$k]).Length, $h
  "      vs $($idFile[$k]): $ok"
}
$romOk = $true
foreach ($k in $roms.Keys) {
  if ((Get-FileHash -LiteralPath $roms[$k] -Algorithm SHA256).Hash.ToLower() -ne $wantSha[$k]) { $romOk = $false }
}
""

"=== the instruments staged read-only from the repository (digests pin them to the repo) ==="
foreach ($s in $staged) {
  Show-Digest "$probe\$s" "staged $s"
}
""

"=== the probe-local copy of the Release directory ==="
if (Test-Path -LiteralPath $copy) { Remove-Item -LiteralPath $copy -Recurse -Force }
Copy-Item -LiteralPath "$rel\Release" -Destination $copy -Recurse -Force
Show-Digest $cexe 'copied exe (must match record)'
$hashOk = (Get-FileHash -LiteralPath $cexe -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
"  copied exe equals exe of record: $hashOk"
"  run leftovers inherited from the shipped tree, removed from the copy so nothing stale"
"  can be read as this round's (the shipped originals are not touched):"
Get-ChildItem -LiteralPath $copy -File | Where-Object { $_.Name -like 'crash_*' -or $_.Name -eq 'last_run_report.json' } | ForEach-Object {
  "    removing $($_.Name) $($_.Length) B"
  Remove-Item -LiteralPath $_.FullName -Force
}
"  copy config lines:"
Show-Cfg 'copy'
Set-Location $copy
""

"=== K1: the configuration that died at 0xC0000374, USA dump, OpenGL presenter ==="
Set-CfgRenderer 'opengl'
Show-Cfg 'copy'
Run-One 'K1' 'us' 'selfcheck.txt' 'opengl' 'windows'
""

"=== K2: same dump and script, software presenter (the section 11 control) ==="
Set-CfgRenderer 'software'
Show-Cfg 'copy'
Run-One 'K2' 'us' 'selfcheck.txt' 'software' 'windows'
""

"=== K3: the Swedish dump on the OpenGL presenter (probe 12's run O) ==="
Set-CfgRenderer 'opengl'
Show-Cfg 'copy'
Run-One 'K3' 'sv' 'selfcheck-intl.txt' 'opengl' 'windows'
""

"=== K4: USA dump, OpenGL presenter, dummy video driver ==="
Set-CfgRenderer 'opengl'
Show-Cfg 'copy'
Run-One 'K4' 'us' 'selfcheck.txt' 'opengl' 'dummy'
""

"=== K5: the missing cell of that pair -- software presenter, dummy video driver ==="
"  The cell above is the reason this cell exists: with a video driver that cannot give the"
"  process a GL context, the window itself is never created, so a presenter that needs one"
"  cannot be tested there at all."
Set-CfgRenderer 'software'
Show-Cfg 'copy'
Run-One 'K5' 'us' 'selfcheck.txt' 'software' 'dummy'
""

"=== what this pass wrote into $logs (the set the fetch step picks up) ==="
foreach ($it in (Get-ChildItem -LiteralPath $logs -File | Sort-Object Name)) {
  "  {0,-14} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower()
}
""

"=== the session and WER state again, after the runs ==="
Show-Session 'after the runs'
Show-WER 'after the runs'
""

"=== harvesting any post-mortem the runs wrote inside the copy, before it is removed ==="
# The copy goes away at the end of the round, so a crash artifact a run produced has to be
# moved out of it into the kept probe area, or the round would report a file it cannot show.
$harvest = "$probe\art-con"
if (Test-Path -LiteralPath $harvest) { Remove-Item -LiteralPath $harvest -Recurse -Force }
New-Item -ItemType Directory -Force -Path $harvest | Out-Null
$found = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
if ($found.Count -eq 0) {
  "  no crash_* file exists in the copy: no run produced a post-mortem"
} else {
  foreach ($it in $found) {
    Move-Item -LiteralPath $it.FullName -Destination $harvest -Force
    "  moved out of the copy: {0,-34} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath "$harvest\$($it.Name)" -Algorithm SHA256).Hash.ToLower()
  }
}
""

"=== cleanup: the copy goes away, shipped tree untouched ==="
Set-Location $probe
Remove-Item -LiteralPath $copy -Recurse -Force
if (Test-Path -LiteralPath $copy) { "  rel-con still present (cleanup failed)" } else { "  rel-con removed" }
Show-Digest "$rel\Release\config.ini" 'shipped config.ini, after'
Show-Digest "$rel\Release\rom.cfg" 'shipped rom.cfg, after'
Show-Digest $exe 'exe of record, after'
"  files in the shipped Release dir after the round: {0}" -f (Get-ChildItem -LiteralPath "$rel\Release" -Recurse -File | Measure-Object).Count
""

"=== the five runs in one table ==="
"  K1  USA      selfcheck.txt       opengl   windows video   exit $($exitCode['K1'])"
"  K2  USA      selfcheck.txt       software windows video   exit $($exitCode['K2'])"
"  K3  Sweden   selfcheck-intl.txt  opengl   windows video   exit $($exitCode['K3'])"
"  K4  USA      selfcheck.txt       opengl   dummy video     exit $($exitCode['K4'])"
"  K5  USA      selfcheck.txt       software dummy video     exit $($exitCode['K5'])"
# Same ssh-caller caveat as probes 8-12: PowerShell's own process status is not the
# verdict, so the machine-readable line below is what the driver greps for.
"PROBE13 RESULT: complete (K1=$($exitCode['K1']), K2=$($exitCode['K2']), K3=$($exitCode['K3']), K4=$($exitCode['K4']), K5=$($exitCode['K5']), copyexe=$hashOk, roms=$romOk)"
exit 0
