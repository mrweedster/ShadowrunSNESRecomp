# Probe 14 on the Windows host (over SSH): how far each run's own breadcrumb trail gets,
# for each presenter, with the same probe revision running each configuration more than once.
#
# What sections 10-14 leave open.  Section 10.1 recorded that the four dying variants of probe 8's
# matrix stop "after window created: 960x720 flags=0x20 and before the renderer line".  Section 11's
# caught run and section 14's caught run stop earlier than that: their trails carry "SnesInit: ok"
# and no window line at all.  Section 14's five passes also contain one run (pass 2, run K1) whose
# printed last line is a "window created" breadcrumb carrying flags=0x22 rather than the 0x20 every
# other window line in that witness carries - but that pass is not one of the blocks section 14's
# witness quotes, so this round does not treat it as settled, it re-measures it.  The five passes
# behind section 14 also ran four different revisions of the probe, and the witness only printed the
# last line of each tee log, so the shape of a dying run's trail has never been printed in full, for
# each presenter, by one probe revision.  That is what this round prints.
#
# Runs, all from a probe-local copy of the Release tree, all on the real "windows" video driver with
# the real WASAPI client, all against the box's own ROM copies:
#   T1 T2 T3   USA dump, selfcheck.txt, [Graphics] Renderer key REMOVED (what section 10 called Auto)
#   U1 U2 U3   USA dump, selfcheck.txt, Renderer = opengl   (section 11's H, section 14's K1)
#   V1         USA dump, selfcheck.txt, Renderer = software (section 11's G, section 14's K2)
#   W1 W2      Sweden dump, selfcheck-intl.txt, Renderer = opengl (section 12's O, section 14's K3)
# Each configuration runs more than once on purpose: the point of the round is how often each shape
# appears, so a single run of each would not be a measurement.
#
# What is printed for every run, in the probe's own log:
#  - the copy's [Graphics] section, line by line with its file line numbers, plus a count of how many
#    Renderer lines it holds (so "the key is absent" is a printed fact, not an assumption);
#  - the console session inventory and whether any process in console session 1 is LogonUI.exe, which
#    is the closest this round can get to section 14.7's unrecorded "was that desktop active or
#    locked" - the probe cannot read lock state, and says so;
#  - the exit status, the run report if there is one (reason, seh code and address), and any
#    crash_* post-mortem the run left in the copy, with digests;
#  - the whole tee log for that run: its line counts and every line the port itself printed, in order.
#    Those trail lines are the measurement, and for a run that dies before its exit reporter they are
#    the only trail there is: last_run_report.json is written by that reporter.
#
# The breadcrumb sites and the window-flag code are also grepped read-only out of the two source files
# in the tester's own tree, with digests, so the ordering a trail shows can be named against the text
# that prints it rather than guessed: runner/src/desktop/host_main.c in the snesrecomp tree on the box,
# and the SDL3 header in the build tree that holds the exe of record.  This round reads those files and
# digests them; it does not establish that they are the bytes the exe of record was compiled from.
#
# Writes: C:\SR\probe only -- rel-trail (the copy, its config.ini, its saves/, its crash artifacts if
# any), p14logs\T1.log..W2.log (the per-run tee logs), p14rep\<tag>.report.json (the report copies),
# art-trail (any post-mortem, moved out of the copy before the copy is removed), and this pass's own
# session log C:\SR\probe\p14_session.log, outside p14logs, so the fetched set is exactly this pass.
# Read-only: the shipped Release tree and the exe of record, the three ROM copies in C:\SR\dumps, the
# WER report directories and the registry, and the two source files named above.
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$rel   = "$root\build-windows-x64"
$exe   = "$rel\Release\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs  = "$probe\p14logs"
$reps  = "$probe\p14rep"
$copy  = "$probe\rel-trail"
$cexe  = "$copy\ShadowrunSNESRecomp.exe"
$ccfg  = "$copy\config.ini"
$hostc = "$root\snesrecomp\runner\src\desktop\host_main.c"
$sdlih = "$rel\_deps\sdl3-src\include\SDL3\SDL_video.h"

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
    "  {0,-40} {1,10} B  sha256 {2}" -f $what, $i.Length, (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  } else {
    "  {0,-40} (not present)" -f $what
  }
}
function HexExit([int64]$code) {
  if ($code -lt 0) { $code += 4294967296 }
  '0x{0:X8}' -f $code
}
# Presenter control, done in the copy only.  Two directions matter here: setting a name, and taking
# the key out again so the run inherits what section 10 called Auto.
function Set-CfgRenderer([string]$id) {
  $text = Get-Content -Raw -LiteralPath $ccfg
  if ($text -match '(?m)^Renderer[ \t]*=') {
    $text = $text -replace '(?m)^([ \t]*)Renderer[ \t]*=.*$', "`$1Renderer = $id"
  } else {
    $text = $text -replace '(?m)^(\[Graphics\][ \t]*\r?\n)', "`$1Renderer = $id`r`n"
  }
  Set-Content -LiteralPath $ccfg -Value $text -NoNewline
}
function Clear-CfgRenderer() {
  $lines = @(Get-Content -LiteralPath $ccfg)
  $kept  = @($lines | Where-Object { $_ -notmatch '^[ \t]*Renderer[ \t]*=' })
  Set-Content -LiteralPath $ccfg -Value ($kept -join "`r`n") -NoNewline -Encoding UTF8
  "  removed $((@($lines | Where-Object { $_ -match '^[ \t]*Renderer[ \t]*=' }).Count)) Renderer line(s) from the copy's config.ini"
}
# Print the whole [Graphics] section with file line numbers, and count the Renderer lines in it.
function Show-CfgSection([string]$tag) {
  "  --- the [Graphics] section of $tag, with file line numbers ---"
  $inSec = $false
  $n = 0
  $i = 0
  foreach ($l in @(Get-Content -LiteralPath $ccfg)) {
    $i++
    if ($l -match '^\[Graphics\]') { $inSec = $true }
    elseif ($inSec -and $l -match '^\s*\[') { $inSec = $false }
    if ($inSec) {
      "    cfg line $i : $l"
      if ($l -match '^[ \t]*Renderer[ \t]*=') { $n++ }
    }
  }
  "  Renderer lines in that section: $n"
}
function Show-CfgSectionFile([string]$p, [string]$tag) {
  "  --- the [Graphics] section of $tag, with file line numbers ---"
  $inSec = $false
  $n = 0
  $i = 0
  foreach ($l in @(Get-Content -LiteralPath $p)) {
    $i++
    if ($l -match '^\[Graphics\]') { $inSec = $true }
    elseif ($inSec -and $l -match '^\s*\[') { $inSec = $false }
    if ($inSec) {
      "    cfg line $i : $l"
      if ($l -match '^[ \t]*Renderer[ \t]*=') { $n++ }
    }
  }
  "  Renderer lines in that section: $n"
}
# The session condition, as probe 13 printed it, plus the closest read this round can get on what
# that console desktop is doing: which processes hold session 1, and whether LogonUI.exe is among
# them.  Neither query reads lock state; the probe prints what it queried and the witness repeats it.
function Show-Session([string]$tag) {
  "  --- session inventory $tag ---"
  "  probe process: pid $PID  session id $((Get-Process -Id $PID).SessionId)  user $env:USERNAME"
  $qs = & query session 2>&1 | Out-String
  ($qs -split "`r?`n") | Where-Object { $_ -match 'SESSIONNAME|console|services|rdp' } | ForEach-Object { "    query session: $($_.TrimEnd())" }
  $qu = & quser 2>&1 | Out-String
  ($qu -split "`r?`n") | Where-Object { $_.Trim().Length -gt 0 } | ForEach-Object { "    quser: $($_.TrimEnd())" }
  $cu = & query user $env:USERNAME 2>&1 | Out-String
  "    query user $env:USERNAME exit as status: $(HexExit ([int64]$LASTEXITCODE))"
  $p = @(Get-Process | Where-Object { $_.SessionId -eq 1 })
  "    distinct process names holding console session 1: $(($p | Select-Object -ExpandProperty ProcessName | Sort-Object -Unique) -join ' ')"
  Show-LogonUI
}
function Show-LogonUI {
  $lu = @(Get-Process | Where-Object { $_.SessionId -eq 1 -and $_.ProcessName -match 'logonui' })
  if ($lu.Count -eq 0) {
    "    LogonUI.exe in console session 1: not running"
  } else {
    "    LogonUI.exe in console session 1: running, pid(s) $(($lu | ForEach-Object { $_.Id }) -join ' ')"
  }
}
# Read-only WER inventory, as in probe 13, so a round that produces post-mortems of its own can show
# whether Windows Error Reporting saw anything at all.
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
  foreach ($d in @("$probe\crashdumps")) {
    if (Test-Path -LiteralPath $d) {
      $f = @(Get-ChildItem -LiteralPath $d -File -ErrorAction SilentlyContinue)
      "    $d : $($f.Count) file(s) (the folder section 10.2 armed WER's DumpFolder to, now un-armed)"
    } else {
      "    $d : (absent)"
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
  if ($j.modules) {
    $am = @($j.modules | Where-Object { $_.name -match 'atio6axx|opengl32|DXGI' })
    foreach ($m in $am) { "    report module: name=$($m.name) base=0x$($m.base.ToString('X'))" }
  }
}
# The two source files, grepped read-only.  Fixed patterns, printed with line numbers, so the print
# sites that make a trail's ordering mean something are in this log rather than in nobody's head.
function Show-Source([string]$p, [string[]]$patterns, [string]$what) {
  "  --- $($what): $p ---"
  Show-Digest $p "$what (read-only)"
  if (-not (Test-Path -LiteralPath $p)) { "    (nothing printed: the file is not there)" ; return }
  foreach ($pat in $patterns) {
    $hits = @(Select-String -LiteralPath $p -Pattern $pat -AllMatches)
    "    pattern: $pat   lines matched: $($hits.Count)"
    foreach ($h in $hits) { "      src line $($h.LineNumber): $($h.Line.TrimEnd())" }
  }
}

$exitCode = @{}
$trailOf  = @{}
function Run-One([string]$tag, [string]$romKey, [string]$script, [string]$renderer) {
  $pres = if ($renderer -eq '') { '(key absent: Auto)' } else { "Renderer=$renderer" }
  "=== run ${tag}: $romKey dump, $script, $pres, video=windows + wasapi ==="
  $env:SDL_VIDEODRIVER = 'windows'
  $env:SDL_AUDIODRIVER = 'wasapi'
  Show-CfgSection 'the copy'
  if ($renderer -eq '') {
    $actual = ''
    "  config Renderer key in force at run time: absent (this run asked for the key to be absent)"
  } else {
    $m = Select-String -LiteralPath $ccfg -Pattern '^\s*Renderer\s*=\s*(\S+)' | Select-Object -Last 1
    if ($m) {
      $actual = $m.Matches[0].Groups[1].Value
      if ($actual -eq $renderer) {
        "  config Renderer key in force at run time: $actual (this run asked for $renderer)"
      } else {
        "  config Renderer key in force at run time: $actual (this run asked for $renderer)  <-- MISMATCH"
      }
    } else {
      "  config Renderer key in force at run time: (no Renderer line in $ccfg)  <-- MISMATCH"
    }
  }
  "  SDL_VIDEODRIVER=$env:SDL_VIDEODRIVER  SDL_AUDIODRIVER=$env:SDL_AUDIODRIVER"
  $cl = @((& query session 2>&1 | Out-String) -split "`r?`n" | Where-Object { $_ -match '^\s*>?\s*(console|SESSIONNAME)' })
  "  console session at run time: $($cl -join '   ')"
  Show-LogonUI
  if (Test-Path -LiteralPath "$copy\last_run_report.json") { Remove-Item -LiteralPath "$copy\last_run_report.json" -Force }
  & $cexe --no-launcher --rom $roms[$romKey] --script "$probe\$script" *>&1 | Tee-Object "$logs\$tag.log" | Out-Null
  $ec = [int64]$LASTEXITCODE
  $exitCode[$tag] = HexExit $ec
  "  exit code = $LASTEXITCODE  (as status: $($exitCode[$tag]))"
  if (Test-Path -LiteralPath "$copy\last_run_report.json") {
    Copy-Item -LiteralPath "$copy\last_run_report.json" -Destination "$reps\$tag.report.json" -Force
    Report-Bc "$reps\$tag.report.json"
  } else {
    "    (no report in the copy dir: this run never reached its exit reporter)"
  }
  $art = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
  if ($art.Count -eq 0) {
    "    post-mortem in the copy: none matching crash_* exists"
  } else {
    foreach ($it in $art) { "    post-mortem in the copy: {0,-34} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower() }
  }
  # The trail.  The raw tee log also holds PowerShell's own rendering of the port's first stderr line
  # (a NativeCommandError block), which is why the counts are printed separately and the port's own
  # lines are printed as a set: those lines are what the port printed before it stopped.
  $raw = @(Get-Content -LiteralPath "$logs\$tag.log")
  $own = @($raw | Where-Object { $_ -match '^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)' })
  "  --- the trail this run left in its tee log: raw lines $($raw.Count), the port's own lines $($own.Count) ---"
  foreach ($l in $own) { "    trail | $($l.TrimEnd())" }
  $trailOf[$tag] = $own.Count
  "  last raw line of the tee log: " + (($raw | Select-Object -Last 1) -replace '^\s+','')
}

"=== probe 14: how far each run's trail gets, per presenter, repeats of each, 2026-11-25 ==="
New-Item -ItemType Directory -Force -Path $logs | Out-Null
New-Item -ItemType Directory -Force -Path $reps | Out-Null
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
"=== the shipped config.ini's [Graphics] section (read-only, before any copy is made) ==="
$ccfgSave = $ccfg
$ccfg = "$rel\Release\config.ini"
Show-CfgSectionFile "$rel\Release\config.ini" 'the shipped Release tree'
$ccfg = $ccfgSave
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

"=== the two source files this round reads read-only, grepped for the print sites and the window flags ==="
Show-Source $hostc @(
  'host_report_breadcrumb\("SDL init ok',
  'host_report_breadcrumb\("SDL_Init FAILED',
  'host_report_breadcrumb\("rom loaded',
  'host_report_breadcrumb\("SnesInit',
  'host_report_breadcrumb\("SDL_CreateWindow FAILED',
  'host_report_breadcrumb\("window created',
  'host_report_breadcrumb\("renderer init FAILED',
  'host_report_breadcrumb\("renderer initialized',
  'host_report_breadcrumb\("entering main loop',
  'host_report_breadcrumb\("first frame simulated',
  'host_report_breadcrumb\("exit: %s after',
  'snesrecomp_sdl_create_window\(',
  'g_renderer_funcs\.Initialize',
  'g_win_flags \|= SDL_WINDOW_OPENGL',
  'static uint32 g_win_flags',
  'SetUnhandledExceptionFilter\(',
  'SetErrorMode\('
) 'host source on the box'
Show-Source $sdlih @(
  '#define SDL_WINDOW_OPENGL',
  '#define SDL_WINDOW_RESIZABLE'
) 'SDL3 header of the build tree that holds the exe of record'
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
Set-Location $copy
""

"=== T1 T2 T3: the [Graphics] Renderer key taken out of the copy (section 10's Auto) ==="
foreach ($t in @('T1','T2','T3')) {
  Clear-CfgRenderer
  Run-One $t 'us' 'selfcheck.txt' ''
  ""
}

"=== U1 U2 U3: Renderer = opengl (section 11's H, section 14's K1) ==="
foreach ($t in @('U1','U2','U3')) {
  Set-CfgRenderer 'opengl'
  Run-One $t 'us' 'selfcheck.txt' 'opengl'
  ""
}

"=== V1: Renderer = software (section 11's G, section 14's K2) ==="
Set-CfgRenderer 'software'
Run-One 'V1' 'us' 'selfcheck.txt' 'software'
""

"=== W1 W2: the Swedish dump on Renderer = opengl (section 12's O, section 14's K3) ==="
foreach ($t in @('W1','W2')) {
  Set-CfgRenderer 'opengl'
  Run-One $t 'sv' 'selfcheck-intl.txt' 'opengl'
  ""
}

"=== what this pass wrote into $logs (the set the fetch step picks up) ==="
foreach ($it in (Get-ChildItem -LiteralPath $logs -File | Sort-Object Name)) {
  "  {0,-14} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower()
}
""
"=== the report copies this pass made ==="
foreach ($it in (Get-ChildItem -LiteralPath $reps -File | Sort-Object Name)) {
  "  {0,-22} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower()
}
""

"=== the session and WER state again, after the runs ==="
Show-Session 'after the runs'
Show-WER 'after the runs'
""

"=== harvesting any post-mortem the runs wrote inside the copy, before it is removed ==="
$harvest = "$probe\art-trail"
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
$dumps = @(Get-ChildItem -LiteralPath $harvest -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_minidump_*' })
$reports = @(Get-ChildItem -LiteralPath $harvest -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_report_*' })
"  post-mortem pairs harvested: minidumps $($dumps.Count), reports $($reports.Count)"
""

"=== cleanup: the copy goes away, shipped tree untouched ==="
Set-Location $probe
Remove-Item -LiteralPath $copy -Recurse -Force
if (Test-Path -LiteralPath $copy) { "  rel-trail still present (cleanup failed)" } else { "  rel-trail removed" }
Show-Digest "$rel\Release\config.ini" 'shipped config.ini, after'
Show-Digest "$rel\Release\rom.cfg" 'shipped rom.cfg, after'
Show-Digest $exe 'exe of record, after'
"  files in the shipped Release dir after the round: {0}" -f (Get-ChildItem -LiteralPath "$rel\Release" -Recurse -File | Measure-Object).Count
""

"=== the nine runs in one table ==="
"  T1  USA     selfcheck.txt       (key absent)  windows video + wasapi  exit $($exitCode['T1'])  trail lines $($trailOf['T1'])"
"  T2  USA     selfcheck.txt       (key absent)  windows video + wasapi  exit $($exitCode['T2'])  trail lines $($trailOf['T2'])"
"  T3  USA     selfcheck.txt       (key absent)  windows video + wasapi  exit $($exitCode['T3'])  trail lines $($trailOf['T3'])"
"  U1  USA     selfcheck.txt       opengl        windows video + wasapi  exit $($exitCode['U1'])  trail lines $($trailOf['U1'])"
"  U2  USA     selfcheck.txt       opengl        windows video + wasapi  exit $($exitCode['U2'])  trail lines $($trailOf['U2'])"
"  U3  USA     selfcheck.txt       opengl        windows video + wasapi  exit $($exitCode['U3'])  trail lines $($trailOf['U3'])"
"  V1  USA     selfcheck.txt       software      windows video + wasapi  exit $($exitCode['V1'])  trail lines $($trailOf['V1'])"
"  W1  Sweden  selfcheck-intl.txt  opengl        windows video + wasapi  exit $($exitCode['W1'])  trail lines $($trailOf['W1'])"
"  W2  Sweden  selfcheck-intl.txt  opengl        windows video + wasapi  exit $($exitCode['W2'])  trail lines $($trailOf['W2'])"
# Same ssh-caller caveat as probes 8-13: PowerShell's own process status is not the verdict, so the
# machine-readable line below is what the driver greps for.
"PROBE14 RESULT: complete (T1=$($exitCode['T1']), T2=$($exitCode['T2']), T3=$($exitCode['T3']), U1=$($exitCode['U1']), U2=$($exitCode['U2']), U3=$($exitCode['U3']), V1=$($exitCode['V1']), W1=$($exitCode['W1']), W2=$($exitCode['W2']), copyexe=$hashOk, roms=$romOk, dumps=$($dumps.Count))"
exit 0
