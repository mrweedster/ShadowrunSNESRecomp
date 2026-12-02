# Probe 15 on the Windows host (over SSH): how often does one configuration fork, and does each
# run's own post-mortem point at the same instruction?
#
# What sections 10-15 leave open.  Section 15 ran the Renderer=opengl USA cell three times under one
# probe revision and got 0xC0000374, 0xC0000005, 0xC0000374: one configuration, two outcomes, three
# runs.  That is a measurement of one cell in one pass, not a rate.  Section 15 also had one
# post-mortem for the whole pass, so the one caught fault it could compare (section 14's) was a single
# sample: same module, same offset, and nothing to say about whether a caught fault of this
# configuration is always at the same place.  Section 12.1's sentinel rule - the address a caught
# fault records is not the address its instruction read - was read out of two caught faults in the
# same driver file at two different offsets, +0x874C23 and +0x174262A, and the export table could only
# bound those from below because the highest named export in that file sits at RVA 0x856C70.
#
# Runs, all from a fresh probe-local copy of the Release tree, all on the real "windows" video driver
# with the real WASAPI client, all against the box's own ROM copies:
#   R1 .. R12   USA dump, selfcheck.txt, Renderer = opengl   (section 11's H, section 14's K1,
#                                                              section 15's U1-U3)  -- the cell measured
#   N1 .. N3    USA dump, selfcheck.txt, Renderer key REMOVED (section 10's Auto, section 15's T1-T3)
#   S1, S2      USA dump, selfcheck.txt, Renderer = software (section 11's G, section 14's K2,
#                                                              section 15's V1)     -- the control that walks through
# Twelve runs of one cell, three of another, two of the clean one, in one revision and one pass.
#
# What is printed for every run, in the probe's own log:
#  - the copy's [Graphics] section with file line numbers and a Renderer line count, and the key read
#    back out of the file at run time, so the configuration in force is echoed rather than assumed;
#  - the copy's crash_* inventory BEFORE the run (it must be empty, because every run's post-mortem is
#    moved out at the end of its own block) and after it - which is what makes a post-mortem
#    attributable to one run instead of to "whatever was lying in the copy";
#  - the copy's saves/ tree before and after the run: file count and total bytes, the only state the
#    port itself writes between runs, so a correlate of the fork that lives in run order or in leftover
#    save state is at least visible to this log;
#  - the console session inventory and the LogonUI read, as in probes 13 and 14;
#  - the exit status, the run report if the run reached its exit reporter, the digests of that run's
#    post-mortem pair, and the whole breadcrumb trail from that run's own tee log.
#
# Writes: C:\SR\probe only -- rel-repeat (the copy, its config.ini, its saves/, its crash artifacts
# until each run's block moves them out), p15logs\<tag>.log (per-run tee logs), p15rep\<tag>.report.json
# (report copies), p15crash\<tag>\ (that run's own post-mortem pair, harvested inside its own block),
# and this pass's session log C:\SR\probe\p15_session.log, outside p15logs, so the fetched set is
# exactly this pass.
# Read-only: the shipped Release tree and the exe of record, the ROM copies in C:\SR\dumps, the WER
# report directories and the registry.  This round does not touch the registry, the page heap, or any
# WER setting: section 10.2 already armed LocalDumps and SilentProcessExit and printed silence, so
# arming them again would not witness anything new.  The driver PE and the two source files are read
# offline, from the copies earlier probes fetched and pinned by digest.
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$rel   = "$root\build-windows-x64"
$exe   = "$rel\Release\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs  = "$probe\p15logs"
$reps  = "$probe\p15rep"
$arts  = "$probe\p15crash"
$copy  = "$probe\rel-repeat"
$cexe  = "$copy\ShadowrunSNESRecomp.exe"
$ccfg  = "$copy\config.ini"

$roms = [ordered]@{
  us = 'C:\SR\dumps\Shadowrun (USA).sfc'
}
$wantSha = @{
  us = 'e6bc0a595d5c7c4bc0bbb61ffe35a70288a77eb78544ed74682d489a9e6f07f4'
}
$idFile = @{ us = 'rom_identity.txt' }
$staged = @('selfcheck.txt')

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
    "    report seh: access=$($j.seh.access) fault_addr=$($j.seh.fault_addr) last_recomp_func=$($j.seh.last_recomp_func)"
  }
  if ($j.modules) {
    $am = @($j.modules | Where-Object { $_.name -match 'atio6axx|opengl32|DXGI' })
    foreach ($m in $am) { "    report module: name=$($m.name) base=0x$($m.base.ToString('X'))" }
  }
  if ($j.breadcrumbs -and $j.breadcrumbs.events) {
    $ev = @($j.breadcrumbs.events)
    "    report breadcrumbs: $($ev.Count) recorded, write_idx $($j.breadcrumbs.write_idx)"
    $last = $ev[-1]
    "    report's last breadcrumb: t=$($last.t_ms) $($last.msg)"
    $win = @($ev | Where-Object { $_.msg -match 'window created' })
    "    report breadcrumbs containing window created: $($win.Count)"
  }
}
# The two state reads that could be correlates of the fork and are cheap to take: what post-mortem
# files the copy holds, and what the port has written into its own saves/ tree.
$script:lastCrash = 0
$script:lastSavesFiles = 0
$script:lastSavesBytes = 0
function Show-CrashFiles([string]$when) {
  $art = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
  $script:lastCrash = $art.Count
  if ($art.Count -eq 0) {
    "    crash_* in the copy $when : none"
  } else {
    foreach ($it in $art) { "    crash_* in the copy $when : {0,-34} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower() }
  }
}
function Show-Saves([string]$when) {
  $d = "$copy\saves"
  $script:lastSavesFiles = 0
  $script:lastSavesBytes = 0
  if (-not (Test-Path -LiteralPath $d)) {
    "    saves tree $when : (no saves directory in the copy)"
    return
  }
  $f = @(Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue)
  $bytes = 0
  foreach ($it in $f) { $bytes += $it.Length }
  $script:lastSavesFiles = $f.Count
  $script:lastSavesBytes = $bytes
  "    saves tree $when : $($f.Count) file(s), $bytes byte(s) under $d"
  foreach ($it in ($f | Sort-Object FullName)) { "      {0,-44} {1,9} B" -f $it.FullName.Substring($copy.Length + 1), $it.Length }
}

$exitCode  = @{}
$trailOf   = @{}
$crashBefore = @{}
$crashAfter  = @{}
$savesB = @{}
$savesBB = @{}
$savesA = @{}
$savesAB = @{}
$crashOf   = @{}
function Run-One([string]$tag, [string]$romKey, [string]$script, [string]$renderer) {
  $pres = if ($renderer -eq '') { '(key absent: Auto)' } else { "Renderer=$renderer" }
  "=== run ${tag}: $romKey dump, $script, $pres, video=windows + wasapi ==="
  $env:SDL_VIDEODRIVER = 'windows'
  $env:SDL_AUDIODRIVER = 'wasapi'
  Show-CfgSectionFile $ccfg 'the copy'
  if ($renderer -eq '') {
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
  Show-CrashFiles 'before this run'
  $crashBefore[$tag] = $script:lastCrash
  Show-Saves 'before this run'
  $savesB[$tag] = $script:lastSavesFiles
  $savesBB[$tag] = $script:lastSavesBytes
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
  Show-CrashFiles 'after this run'
  $crashAfter[$tag] = $script:lastCrash
  Show-Saves 'after this run'
  $savesA[$tag] = $script:lastSavesFiles
  $savesAB[$tag] = $script:lastSavesBytes
  # Harvest this run's own post-mortem into its own directory, so no later block can be read as
  # holding it and no block can be reading a file an earlier run left.
  $here = "$arts\$tag"
  if (Test-Path -LiteralPath $here) { Remove-Item -LiteralPath $here -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $here | Out-Null
  $moved = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
  foreach ($it in $moved) {
    Move-Item -LiteralPath $it.FullName -Destination $here -Force
    "  harvested for $tag : {0,-34} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath "$here\$($it.Name)" -Algorithm SHA256).Hash.ToLower()
  }
  $crashOf[$tag] = @(Get-ChildItem -LiteralPath $here -File -ErrorAction SilentlyContinue).Count
  "  post-mortem files harvested for $tag : $($crashOf[$tag])"
  $raw = @(Get-Content -LiteralPath "$logs\$tag.log")
  $own = @($raw | Where-Object { $_ -match '^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)' })
  "  --- the trail this run left in its tee log: raw lines $($raw.Count), the port's own lines $($own.Count) ---"
  foreach ($l in $own) { "    trail | $($l.TrimEnd())" }
  $trailOf[$tag] = $own.Count
  "  last raw line of the tee log: " + (($raw | Select-Object -Last 1) -replace '^\s+','')
  "  crash_* in the copy before this run: $($crashBefore[$tag]) file(s);  after: $($crashAfter[$tag]) file(s)"
  "  saves before this run: $($savesB[$tag]) file(s) $($savesBB[$tag]) B;  after: $($savesA[$tag]) file(s) $($savesAB[$tag]) B"
}

"=== probe 15: one cell twelve times, and each run's own post-mortem, 2026-11-25 ==="
New-Item -ItemType Directory -Force -Path $logs | Out-Null
New-Item -ItemType Directory -Force -Path $reps | Out-Null
New-Item -ItemType Directory -Force -Path $arts | Out-Null
$here0 = @(Get-ChildItem -LiteralPath $logs -File -ErrorAction SilentlyContinue)
if ($here0.Count -eq 0) {
  "  log dir $logs is empty at probe start, as the driver's clear step intends"
} else {
  "  log dir $logs was NOT empty at probe start:"
  foreach ($it in $here0) { "    $($it.Name) $($_.Length) B  modified $($it.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))" }
}
"host: $env:COMPUTERNAME, PowerShell $($PSVersionTable.PSVersion)"
Show-Session 'at probe start'
Show-WER 'at probe start'
Show-Digest $exe 'exe of record, before'
Show-Digest "$rel\Release\config.ini" 'shipped config.ini (read-only)'
Show-Digest "$rel\Release\rom.cfg" 'shipped rom.cfg (read-only)'
""
"=== the shipped config.ini's [Graphics] section (read-only, before any copy is made) ==="
Show-CfgSectionFile "$rel\Release\config.ini" 'the shipped Release tree'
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
Show-CrashFiles 'in the fresh copy, after that removal'
Set-Location $copy
""

"=== R1 .. R12: Renderer = opengl, the cell section 15 forked in ==="
foreach ($t in @('R1','R2','R3','R4','R5','R6','R7','R8','R9','R10','R11','R12')) {
  Set-CfgRenderer 'opengl'
  Run-One $t 'us' 'selfcheck.txt' 'opengl'
  ""
}

"=== N1 N2 N3: the [Graphics] Renderer key taken out of the copy (section 10's Auto) ==="
foreach ($t in @('N1','N2','N3')) {
  Clear-CfgRenderer
  Run-One $t 'us' 'selfcheck.txt' ''
  ""
}

"=== S1 S2: Renderer = software, the control that walks through ==="
foreach ($t in @('S1','S2')) {
  Set-CfgRenderer 'software'
  Run-One $t 'us' 'selfcheck.txt' 'software'
  ""
}

"=== what this pass wrote into $logs (the set the fetch step picks up) ==="
foreach ($it in (Get-ChildItem -LiteralPath $logs -File | Sort-Object Name)) {
  "  {0,-14} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower()
}
""
"=== the report copies this pass made ==="
foreach ($it in (Get-ChildItem -LiteralPath $reps -File | Sort-Object Name)) {
  "  {0,-24} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower()
}
""
"=== the post-mortem directories this pass made, one per run that left a pair ==="
foreach ($it in (Get-ChildItem -LiteralPath $arts -Directory | Sort-Object Name)) {
  $f = @(Get-ChildItem -LiteralPath $it.FullName -File)
  "  $it : $($f.Count) file(s)"
  foreach ($g in ($f | Sort-Object Name)) { "    {0,-34} {1,9} B  sha256 {2}" -f $g.Name, $g.Length, (Get-FileHash -LiteralPath $g.FullName -Algorithm SHA256).Hash.ToLower() }
}
$allArt = @(Get-ChildItem -LiteralPath $arts -Recurse -File -ErrorAction SilentlyContinue)
$dumpsN = @($allArt | Where-Object { $_.Name -like 'crash_minidump_*' }).Count
$repN   = @($allArt | Where-Object { $_.Name -like 'crash_report_*' }).Count
"  post-mortem files across the per-run directories: minidumps $dumpsN, reports $repN"
""

"=== the session and WER state again, after the runs ==="
Show-Session 'after the runs'
Show-WER 'after the runs'
""

"=== cleanup: the copy goes away, shipped tree untouched ==="
Set-Location $probe
Remove-Item -LiteralPath $copy -Recurse -Force
if (Test-Path -LiteralPath $copy) { "  rel-repeat still present (cleanup failed)" } else { "  rel-repeat removed" }
Show-Digest "$rel\Release\config.ini" 'shipped config.ini, after'
Show-Digest "$rel\Release\rom.cfg" 'shipped rom.cfg, after'
Show-Digest $exe 'exe of record, after'
"  files in the shipped Release dir after the round: {0}" -f (Get-ChildItem -LiteralPath "$rel\Release" -Recurse -File | Measure-Object).Count
""

"=== the seventeen runs in one table ==="
foreach ($t in @('R1','R2','R3','R4','R5','R6','R7','R8','R9','R10','R11','R12')) {
  "  {0,-4} USA  selfcheck.txt  opengl    windows video + wasapi  exit {1}  trail lines {2}  post-mortem files {3}  crash files in copy before/after {4}/{5}  saves before/after {6} file(s) {7} B -> {8} file(s) {9} B" -f $t, $exitCode[$t], $trailOf[$t], $crashOf[$t], $crashBefore[$t], $crashAfter[$t], $savesB[$t], $savesBB[$t], $savesA[$t], $savesAB[$t]
}
foreach ($t in @('N1','N2','N3')) {
  "  {0,-4} USA  selfcheck.txt  (absent)  windows video + wasapi  exit {1}  trail lines {2}  post-mortem files {3}  crash files in copy before/after {4}/{5}  saves before/after {6} file(s) {7} B -> {8} file(s) {9} B" -f $t, $exitCode[$t], $trailOf[$t], $crashOf[$t], $crashBefore[$t], $crashAfter[$t], $savesB[$t], $savesBB[$t], $savesA[$t], $savesAB[$t]
}
foreach ($t in @('S1','S2')) {
  "  {0,-4} USA  selfcheck.txt  software  windows video + wasapi  exit {1}  trail lines {2}  post-mortem files {3}  crash files in copy before/after {4}/{5}  saves before/after {6} file(s) {7} B -> {8} file(s) {9} B" -f $t, $exitCode[$t], $trailOf[$t], $crashOf[$t], $crashBefore[$t], $crashAfter[$t], $savesB[$t], $savesBB[$t], $savesA[$t], $savesAB[$t]
}
$Rtags = @('R1','R2','R3','R4','R5','R6','R7','R8','R9','R10','R11','R12')
$Rcodes = @($Rtags | ForEach-Object { $exitCode[$_] })
$heapN = @($Rcodes | Where-Object { $_ -eq '0xC0000374' }).Count
$avN   = @($Rcodes | Where-Object { $_ -eq '0xC0000005' }).Count
$okN   = @($Rcodes | Where-Object { $_ -eq '0x00000000' }).Count
$otherN = $Rcodes.Count - $heapN - $avN - $okN
"  the twelve opengl runs, counted: 0xC0000374 $heapN of 12, 0xC0000005 $avN of 12, 0x00000000 $okN of 12, other $otherN of 12"
$Ncodes = @('N1','N2','N3' | ForEach-Object { $exitCode[$_] })
$Nparts = @()
foreach ($c in ($Ncodes | Sort-Object -Unique)) { $Nparts += ('{0} x {1}' -f $c, @($Ncodes | Where-Object { $_ -eq $c }).Count) }
"  the three no-key runs, counted: $($Nparts -join ', ')"
$Scodes = @('S1','S2' | ForEach-Object { $exitCode[$_] })
$Sparts = @()
foreach ($c in ($Scodes | Sort-Object -Unique)) { $Sparts += ('{0} x {1}' -f $c, @($Scodes | Where-Object { $_ -eq $c }).Count) }
"  the two software runs, counted: $($Sparts -join ', ')"
$caught = @($Rtags | Where-Object { $crashOf[$_] -gt 0 })
"  opengl runs that left their own post-mortem pair: $(@($caught).Count) of 12 ($($caught -join ' '))"
$codes = @($exitCode.Values | Sort-Object -Unique)
"  distinct exit codes across the twelve opengl runs: $((@($exitCode['R1'],$exitCode['R2'],$exitCode['R3'],$exitCode['R4'],$exitCode['R5'],$exitCode['R6'],$exitCode['R7'],$exitCode['R8'],$exitCode['R9'],$exitCode['R10'],$exitCode['R11'],$exitCode['R12']) | Sort-Object -Unique) -join ' ')"
"  all exit codes this pass saw: $($codes -join ' ')"
# Same ssh-caller caveat as probes 8-14: PowerShell's own process status is not the verdict, so the
# machine-readable line below is what the driver greps for.
"PROBE15 RESULT: complete (R1=$($exitCode['R1']), R2=$($exitCode['R2']), R3=$($exitCode['R3']), R4=$($exitCode['R4']), R5=$($exitCode['R5']), R6=$($exitCode['R6']), R7=$($exitCode['R7']), R8=$($exitCode['R8']), R9=$($exitCode['R9']), R10=$($exitCode['R10']), R11=$($exitCode['R11']), R12=$($exitCode['R12']), N1=$($exitCode['N1']), N2=$($exitCode['N2']), N3=$($exitCode['N3']), S1=$($exitCode['S1']), S2=$($exitCode['S2']), copyexe=$hashOk, roms=$romOk, dumps=$dumpsN)"
exit 0
