# Probe 19: the same crash configuration at rate scale, the same configuration with the dummy audio
# client, and the same configuration with a deliberate fault the port raises in itself.
#
# Section 18 measured the fork as a rate: in the Renderer=opengl cell, 36 of 40 runs ended 0xC0000374
# and left no post-mortem, 4 of 40 caught an access violation.  Section 19 re-ran that cell twenty-four
# times in one pass and counted 9 of 24 caught -- while its own control cell, the state every section
# 18 run started in, counted 9 of 24 where section 18 had measured 6 of 65 on the same configuration.
# Its verdict was that the rate moves on its own, pass to pass, and that the round could not say which
# way.  Section 19 also tabulated the pass's twenty-six captures by fault offset and exit status and
# found the pass's only three 0xC000041D runs all sat at atio6axx.dll + 0x874C23, one of three offsets,
# 15 runs at that offset in all.  Three of fifteen is an attachment this document states and does not
# explain.
#
# This round holds the configuration still and moves two things that only more runs can move: the
# number of runs per configuration, and the audio client in the row that dies.  One pass, one hundred
# eight runs, eleven probe-local copies of the Release directory.  Every run is the USA dump, the staged
# selfcheck.txt script, SDL_VIDEODRIVER=windows, and a [Graphics] Renderer key set in that copy's
# own config.ini:
#
#   A1 .. A60  control  Renderer = opengl, windows video + wasapi -- the configuration sections 18 and
#                       19 ran.  Sixty runs, over six probe-local copies, ten runs per copy, so the
#                       round reports a rate for each block of ten as well as for the whole cell.  This
#                       is the rate measurement: sections 18 and 19 measured 6 of 65 and 9 of 24 on this
#                       configuration, and nothing between those two numbers has ever been witnessed.
#   B1 .. B24  audio    the same, with SDL_AUDIODRIVER=dummy instead of wasapi.  Section 10 ran this
#                       combination once and it exited 0xC000041D; that single run is the only time this
#                       status has been seen with the dummy audio client.  Section 19's three 0xC000041D
#                       runs were all at +0x874C23 and all ran wasapi.  Twenty-four runs ask whether the
#                       status belongs to the offset, to the audio client, or to neither.
#   C1 .. C12  soft     Renderer = software, windows video + wasapi, no crash-test hook.  Section 11 ran
#                       this pair once and it walked through to exit 0.  Twelve runs restate that at rate
#                       scale and give the pair below a same-shape control.
#   D1 .. D12  forced   the same twelve with SNESRECOMP_CRASH_TEST set.  host_report.c reads that
#                       variable, and host_main.c calls its tick function once per main-loop pass: at the
#                       120th pass it prints one breadcrumb and writes through a null pointer on purpose,
#                       so the SEH pipeline faces an access violation this port raised at a known place
#                       in its own code, after a window and a presenter it did bring up.  The fault site
#                       is in this exe, not in the driver.  Twelve runs ask what the capture path emits
#                       when the fault is the port's own.
#
# Per run the block prints the same instruments probes 17 and 18 used, so their tables and this one line
# up: the config key in force at run time, the SDL driver variables and the crash-test variable in force
# at run time, the console session and lock state, the WER inventory immediately before and after the
# run, the crash_* inventory and saves tree immediately before and after, the exit status, whether the
# run reached its exit reporter and what its own run report says (reason, frame count, its seh record,
# its modules of interest, its breadcrumb ring and whether that ring holds the writer's success print or
# the crash-test firing line), that run's post-mortem files with their sizes, digests and leading bytes,
# the shape derived from them, the crash banner lines in that run's own tee log, that log's raw line
# count and last line, and whether it holds a window created line and with which flags value.
#
# This round adds the instruments that make its own configuration table checkable: per run, the
# renderer-initialized line that run printed, the SDL init line naming the video and audio clients it
# opened, whether it printed an entering-main-loop line, and whether it printed the crash-test firing
# line.  Before the runs, the exe of record is scanned in bytes for the crash-test variable name and for
# the message strings the round reads as evidence, with their offsets, so the forced cell rests on this
# binary rather than on a source copy read offline.
#
# Writes: C:\SR\probe only -- rel-p19ctrl1 .. rel-p19ctrl6, rel-p19aud1 .. rel-p19aud3, rel-p19soft1,
# rel-p19soft2 (the eleven copies; the two soft copies serve both the soft and the forced cells),
# p19logs\<tag>.log (per-run tee logs), p19rep\<tag>.report.json (report
# copies), p19crash\<tag>\ (that run's own post-mortem files, harvested inside its own block), and this
# pass's session log C:\SR\probe\p19_session.log, outside p19logs, so the fetched set is exactly this
# pass.  The driver also copies the exe of record into C:\SR\probe\p19pe before the run (a copy, never a
# move: the shipped tree keeps its file) and fetches that copy, so the byte scan below can be redone
# offline against the bytes the scan read, pinned by the digests this probe prints for both files.
# Read-only: the shipped Release tree and the exe of record, the ROM copies in C:\SR\dumps, the WER
# report directories and the registry.  As in probes 17 and 18, this round touches no registry key and
# changes no WER or page-heap setting: section 10.2 already armed LocalDumps and SilentProcessExit and
# printed silence, so arming them again would witness nothing new.  The driver PE and the port's own
# sources are read offline, from the copies earlier probes fetched and pinned by digest.
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$rel   = "$root\build-windows-x64"
$exe   = "$rel\Release\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs  = "$probe\p19logs"
$reps  = "$probe\p19rep"
$arts  = "$probe\p19crash"
$srcsave  = "$rel\Release\saves"

# One or more copies per condition.  $copy/$cexe/$ccfg are the working copy the helpers below read by
# name at call time; each loop reassigns them at script level before its runs.
$ctrlCopies = 1..6 | ForEach-Object { "$probe\rel-p19ctrl$_" }
$audCopies  = 1..3 | ForEach-Object { "$probe\rel-p19aud$_" }
$softCopies = @("$probe\rel-p19soft1", "$probe\rel-p19soft2")
$allCopies  = @($ctrlCopies + $audCopies + $softCopies)
$copy = ''
$cexe = ''
$ccfg = ''

$roms = [ordered]@{
  us = 'C:\SR\dumps\Shadowrun (USA).sfc'
}
$wantSha = @{
  us = 'e6bc0a595d5c7c4bc0bbb61ffe35a70288a77eb78544ed74682d489a9e6f07f4'
}
$idFile = @{ us = 'rom_identity.txt' }
$staged = @('selfcheck.txt')

# The four conditions, as arrays.  The run loops and every table at the end are built from these tags.
$Atags = 1..60 | ForEach-Object { "A$_" }
$Btags = 1..24 | ForEach-Object { "B$_" }
$Ctags = 1..12 | ForEach-Object { "C$_" }
$Dtags = 1..12 | ForEach-Object { "D$_" }
$allTags = @($Atags + $Btags + $Ctags + $Dtags)
$condOrder = @('control', 'audio', 'soft', 'forced')
$tagsOfCond = @{
  control = $Atags
  audio   = $Btags
  soft    = $Ctags
  forced  = $Dtags
}
$condOf = @{}
foreach ($c in $condOrder) { foreach ($t in $tagsOfCond[$c]) { $condOf[$t] = $c } }

# The copy each run works in, and the block each run belongs to.  Ten control runs per copy; eight audio
# runs per copy; six soft and six forced runs per copy.  The division is floored, not cast: PowerShell's
# [int] cast rounds to even, so a cast here would send every run whose index lands on a half (the tenth
# run of a block, and everything after it) to the next copy -- and the last fifth of the control cell to a
# copy that does not exist, which would leave those runs outside every block of the rate table.
$copyOf    = @{}
$blockOf   = @{}
for ($i = 0; $i -lt $Atags.Count; $i++) { $copyOf[$Atags[$i]] = $ctrlCopies[[math]::Floor($i / 10)]; $blockOf[$Atags[$i]] = 'ctrl' + ([math]::Floor($i / 10) + 1) }
for ($i = 0; $i -lt $Btags.Count; $i++) { $copyOf[$Btags[$i]] = $audCopies[[math]::Floor($i / 8)];  $blockOf[$Btags[$i]]  = 'aud'  + ([math]::Floor($i / 8)  + 1) }
for ($i = 0; $i -lt $Ctags.Count; $i++) { $copyOf[$Ctags[$i]] = $softCopies[[math]::Floor($i / 6)]; $blockOf[$Ctags[$i]]  = 'soft' + ([math]::Floor($i / 6)  + 1) }
for ($i = 0; $i -lt $Dtags.Count; $i++) { $copyOf[$Dtags[$i]] = $softCopies[[math]::Floor($i / 6)]; $blockOf[$Dtags[$i]]  = 'forc' + ([math]::Floor($i / 6)  + 1) }

# The mapping is printed before any run, and checked: every tag must name one of the eleven copies, and
# each copy must hold the number of runs its block says it holds.  A run that fell outside every block
# would not be visible in the rate table at the end, so this is the place to find out.
"=== the mapping of runs to copies and blocks, checked before any run ==="
$mapOk = $true
$mapLines = @()
$expectPerCopy = @{}
foreach ($d in $ctrlCopies) { $expectPerCopy[$d] = 10 }
foreach ($d in $audCopies)  { $expectPerCopy[$d] = 8 }
# The two soft copies each hold six soft runs and six forced runs: the forced cell is the same copies
# with the crash-test variable in force, so twelve tags per soft copy is the design, not a fault.
foreach ($d in $softCopies) { $expectPerCopy[$d] = 12 }
foreach ($dir in $allCopies) {
  $ts = @($allTags | Where-Object { $copyOf[$_] -eq $dir })
  $bs = @($ts | ForEach-Object { $blockOf[$_] } | Sort-Object -Unique)
  $nc = @($ts | Where-Object { $condOf[$_] -eq 'soft' }).Count
  $nd = @($ts | Where-Object { $condOf[$_] -eq 'forced' }).Count
  $mapLines += "{0} : {1} run(s) expected {2}, blocks {3}, soft/forced split {4}/{5}, tags {6}" -f (Split-Path -Leaf $dir), @($ts).Count, $expectPerCopy[$dir], ($bs -join ' '), $nc, $nd, ($ts -join ' ')
  if (@($ts).Count -ne $expectPerCopy[$dir]) { "  MAPPING FAULT: $((Split-Path -Leaf $dir)) holds $(@($ts).Count) run(s), expected $($expectPerCopy[$dir])"; $mapOk = $false }
}
foreach ($l in $mapLines) { "  $l" }
foreach ($t in $allTags) {
  if (-not $copyOf[$t]) { "  MAPPING FAULT: $t names no copy"; $mapOk = $false }
  if (-not $blockOf[$t]) { "  MAPPING FAULT: $t names no block"; $mapOk = $false }
}
$sumRuns = 0
foreach ($dir in $allCopies) { $sumRuns += @($allTags | Where-Object { $copyOf[$_] -eq $dir }).Count }
"  tags: $(@($allTags).Count)  tags landing on one of the eleven copies: $sumRuns  blocks: $(@($allTags | ForEach-Object { $blockOf[$_] } | Sort-Object -Unique).Count)  mapping complete: $mapOk"
$blockOrder = @($Atags | ForEach-Object { $blockOf[$_] }) + @($Btags | ForEach-Object { $blockOf[$_] }) + @($Ctags | ForEach-Object { $blockOf[$_] }) + @($Dtags | ForEach-Object { $blockOf[$_] })
"  the blocks in pass order: $(($blockOrder | Sort-Object -Unique) -join ' ')   runs per block: $(((@($blockOrder) | Group-Object | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Count)" })) -join ' ')"
""

# What each run puts in force: the presenter key, the audio client, the crash-test hook.
$rendererOf = @{}
foreach ($t in $Atags) { $rendererOf[$t] = 'opengl' }
foreach ($t in $Btags) { $rendererOf[$t] = 'opengl' }
foreach ($t in $Ctags) { $rendererOf[$t] = 'software' }
foreach ($t in $Dtags) { $rendererOf[$t] = 'software' }
$audioOf = @{}
foreach ($t in $Atags) { $audioOf[$t] = 'wasapi' }
foreach ($t in $Btags) { $audioOf[$t] = 'dummy' }
foreach ($t in $Ctags) { $audioOf[$t] = 'wasapi' }
foreach ($t in $Dtags) { $audioOf[$t] = 'wasapi' }
$crashTestOf = @{}
foreach ($t in $Dtags) { $crashTestOf[$t] = 'av' }

function Show-Digest([string]$p, [string]$what) {
  if (Test-Path -LiteralPath $p) {
    $i = Get-Item -LiteralPath $p
    "  {0,-40} {1,10} B  sha256 {2}" -f $what, $i.Length, (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  } else {
    "  {0,-40} (not present)" -f $what
  }
}
function Head-Hex([string]$p, [int]$n) {
  if (-not (Test-Path -LiteralPath $p)) { return '(absent)' }
  $b = @(Get-Content -LiteralPath $p -Encoding Byte -TotalCount $n)
  if ($b.Count -eq 0) { return '(no bytes)' }
  $hx = ($b | ForEach-Object { '{0:x2}' -f $_ }) -join ' '
  "$hx ($($b.Count) leading byte(s))"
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
# Reads one run's own report JSON and prints what it says about the run: its reason, its frame count, its
# seh record (when the run was the one that caught a fault), and its breadcrumb ring.  The breadcrumb ring
# is where the minidump writer's own success print would appear, and where the crash-test hook's own
# firing line would appear, so their absence beside a file they should accompany is something this log
# can state rather than infer.
$script:lastBcCount = -1
$script:lastBcMinidump = -1
$script:lastBcCrashTest = -1
function Report-Bc([string]$p) {
  $script:lastBcCount = -1
  $script:lastBcMinidump = -1
  $script:lastBcCrashTest = -1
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
    $md = @($ev | Where-Object { $_.msg -match 'minidump written' })
    "    report breadcrumbs containing minidump written: $($md.Count)"
    foreach ($e in $md) { "      minidump breadcrumb: t=$($e.t_ms) $($e.msg)" }
    $ct = @($ev | Where-Object { $_.msg -match 'CRASH_TEST' })
    "    report breadcrumbs naming CRASH_TEST: $($ct.Count)"
    foreach ($e in $ct) { "      crash-test breadcrumb: t=$($e.t_ms) $($e.msg)" }
    $script:lastBcCount = $ev.Count
    $script:lastBcMinidump = $md.Count
    $script:lastBcCrashTest = $ct.Count
  } else {
    "    report breadcrumbs: (this report has no breadcrumbs.events array)"
  }
}
# The two state reads probes 17 and 18 kept as instruments: what post-mortem files the copy holds, and
# what the port has written into its own saves/ tree.  Neither is varied this round -- every run starts
# from the state section 18's runs and section 19's asis cell started in -- but both are read per run so
# the table can show the state stayed still while the rate moved.
$script:lastCrash = 0
$script:lastCrashDigests = @()
$script:lastSavesFiles = 0
$script:lastSavesBytes = 0
function Show-CrashFiles([string]$when) {
  $art = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
  $script:lastCrash = $art.Count
  $script:lastCrashDigests = @($art | ForEach-Object { (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower() })
  if ($art.Count -eq 0) {
    "    crash_* in the copy $when : none"
  } else {
    foreach ($it in $art) { "    crash_* in the copy $when : {0,-34} {1,9} B  sha256 {2}  leading bytes {3}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower(), (Head-Hex $it.FullName 4) }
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

# ---------- the state instruments this round reads ----------
# WER, read immediately before and after each run: the pass-level inventory of probes 15-17 showed 314
# report directories and no name containing shadowrun, before and after their runs, and probe 18 read it
# per run and saw it never move.  Reading it per run again asks the same question of this round's forced
# faults: a fault this port raises in itself has a deliberate handler path, so it is the one crash in
# this round whose OS-side reporting could reasonably differ.
$script:werTot = -1
$script:werHit = -1
function Show-WERBrief([string]$when) {
  $tot = 0
  $hit = 0
  $bits = @()
  foreach ($d in @('C:\ProgramData\Microsoft\Windows\WER\ReportArchive',
                   'C:\ProgramData\Microsoft\Windows\WER\ReportQueue')) {
    $leaf = Split-Path -Leaf $d
    if (Test-Path -LiteralPath $d) {
      $all = @(Get-ChildItem -LiteralPath $d -Directory -ErrorAction SilentlyContinue)
      $h = @($all | Where-Object { $_.Name -match 'shadowrun' })
      $tot += $all.Count
      $hit += @($h).Count
      $bits += "$leaf $(@($all).Count) dir(s), $(@($h).Count) named shadowrun"
    } else {
      $bits += "$leaf (absent)"
    }
  }
  $script:werTot = $tot
  $script:werHit = $hit
  "  WER inventory $when : $($bits -join '; ')"
}

# ---------- per-run records ----------
$exitCode  = @{}
$trailOf   = @{}
$trailRaw  = @{}
$crashBefore = @{}
$crashAfter  = @{}
$savesB = @{}
$savesBB = @{}
$savesA = @{}
$savesAB = @{}
$crashOf   = @{}
$dmpLen    = @{}
$dmpHead   = @{}
$dmpSha    = @{}
$jsonLen   = @{}
$repOf     = @{}
$bcOf      = @{}
$bcMdOf    = @{}
$bcCtOf    = @{}
$reachedOf = @{}
$bannerOf  = @{}
$shapeOf   = @{}
$sehAddrOf = @{}
$sehCodeOf = @{}
$faultOf   = @{}
$bcPrintOf = @{}
$lastLineOf = @{}
$winOf     = @{}
$winFlagsOf = @{}
$werBOf    = @{}
$werAOf    = @{}
$werHitBOf = @{}
$werHitAOf = @{}
$audioRunOf = @{}
$ctRunOf    = @{}
$frameOf    = @{}
$rendOf     = @{}
$sdlInitOf  = @{}
$loopOf     = @{}
$ctFireOf   = @{}
$ctSeenOf   = @{}

function Hv($h, $k) { if ($h.ContainsKey($k)) { "$($h[$k])" } else { '-' } }
function Run-One([string]$tag, [string]$romKey, [string]$scriptName) {
  $cond = $condOf[$tag]
  $renderer = $rendererOf[$tag]
  $audio = $audioOf[$tag]
  $ct = Hv $crashTestOf $tag
  $pres = if ($renderer -eq '') { '(key absent: Auto)' } else { "Renderer=$renderer" }
  "=== run ${tag} (condition ${cond}, block $($blockOf[$tag]), copy $(Split-Path -Leaf $copyOf[$tag])): $romKey dump, $scriptName, $pres, video=windows + audio=$audio, crash-test=$ct ==="
  $env:SDL_VIDEODRIVER = 'windows'
  $env:SDL_AUDIODRIVER = $audio
  if ($crashTestOf.ContainsKey($tag)) { $env:SNESRECOMP_CRASH_TEST = $crashTestOf[$tag] } else { Remove-Item -LiteralPath 'Env:\SNESRECOMP_CRASH_TEST' -ErrorAction SilentlyContinue }
  $audioRunOf[$tag] = $audio
  $ctRunOf[$tag] = if ($env:SNESRECOMP_CRASH_TEST) { "$env:SNESRECOMP_CRASH_TEST" } else { '(unset)' }
  Show-CfgSectionFile $ccfg 'the copy'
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
  "  SDL_VIDEODRIVER=$env:SDL_VIDEODRIVER  SDL_AUDIODRIVER=$env:SDL_AUDIODRIVER  SNESRECOMP_CRASH_TEST=$($ctRunOf[$tag])"
  $cl = @((& query session 2>&1 | Out-String) -split "`r?`n" | Where-Object { $_ -match '^\s*>?\s*(console|SESSIONNAME)' })
  "  console session at run time: $($cl -join '   ')"
  Show-LogonUI
  Show-WERBrief 'before this run'
  $werBOf[$tag] = $script:werTot
  $werHitBOf[$tag] = $script:werHit
  Show-CrashFiles 'before this run'
  $crashBefore[$tag] = $script:lastCrash
  Show-Saves 'before this run'
  $savesB[$tag] = $script:lastSavesFiles
  $savesBB[$tag] = $script:lastSavesBytes
  if (Test-Path -LiteralPath "$copy\last_run_report.json") { Remove-Item -LiteralPath "$copy\last_run_report.json" -Force }
  & $cexe --no-launcher --rom $roms[$romKey] --script "$probe\$scriptName" *>&1 | Tee-Object "$logs\$tag.log" | Out-Null
  $ec = [int64]$LASTEXITCODE
  $exitCode[$tag] = HexExit $ec
  "  exit code = $LASTEXITCODE  (as status: $($exitCode[$tag]))"
  if (Test-Path -LiteralPath "$copy\last_run_report.json") {
    Copy-Item -LiteralPath "$copy\last_run_report.json" -Destination "$reps\$tag.report.json" -Force
    Report-Bc "$reps\$tag.report.json"
    $reachedOf[$tag] = 'yes'
    $repOf[$tag] = (Get-Item -LiteralPath "$reps\$tag.report.json").Length
    $bcOf[$tag] = $script:lastBcCount
    $bcMdOf[$tag] = $script:lastBcMinidump
    $bcCtOf[$tag] = $script:lastBcCrashTest
  } else {
    "    (no report in the copy dir: this run never reached its exit reporter)"
    $reachedOf[$tag] = 'no'
    $repOf[$tag] = -1
    $bcOf[$tag] = -1
    $bcMdOf[$tag] = -1
    $bcCtOf[$tag] = -1
  }
  Show-CrashFiles 'after this run'
  $crashAfter[$tag] = $script:lastCrash
  Show-Saves 'after this run'
  $savesA[$tag] = $script:lastSavesFiles
  $savesAB[$tag] = $script:lastSavesBytes
  # This run's own post-mortem files: moved into a directory of that run's own, so no later block can be
  # read as holding them, and hashed as they move.
  $dmpLen[$tag] = @(); $dmpHead[$tag] = @(); $dmpSha[$tag] = @(); $jsonLen[$tag] = @()
  $here = "$arts\$tag"
  if (Test-Path -LiteralPath $here) { Remove-Item -LiteralPath $here -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $here | Out-Null
  $moved = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
  foreach ($it in $moved) {
    Move-Item -LiteralPath $it.FullName -Destination $here -Force
    $hp = Join-Path $here $it.Name
    "  harvested for $tag : {0,-38} {1,9} B  sha256 {2}  leading bytes {3}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $hp -Algorithm SHA256).Hash.ToLower(), (Head-Hex $hp 4)
    if ($it.Name -like 'crash_minidump_*') {
      $dmpLen[$tag] += $it.Length
      $dmpSha[$tag] += (Get-FileHash -LiteralPath $hp -Algorithm SHA256).Hash.ToLower()
      $hb = @(Get-Content -LiteralPath $hp -Encoding Byte -TotalCount 4)
      $headTxt = if ($hb.Count -eq 0) { '(no bytes)' } else { ($hb | ForEach-Object { '{0:x2}' -f $_ }) -join '' }
      $dmpHead[$tag] += $headTxt
    } elseif ($it.Name -like 'crash_report_*') {
      $jsonLen[$tag] += $it.Length
    }
  }
  $crashOf[$tag] = @(Get-ChildItem -LiteralPath $here -File -ErrorAction SilentlyContinue).Count
  "  post-mortem files harvested for $tag : $($crashOf[$tag])"
  $raw = @(Get-Content -LiteralPath "$logs\$tag.log")
  $trailRaw[$tag] = $raw.Count
  $own = @($raw | Where-Object { $_ -match '^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)' })
  "  --- the trail this run left in its tee log: raw lines $($raw.Count), the port's own lines $($own.Count) ---"
  foreach ($l in $own) { "    trail | $($l.TrimEnd())" }
  $trailOf[$tag] = $own.Count
  $lastLineOf[$tag] = (($raw | Select-Object -Last 1) -replace '^\s+','')
  "  last raw line of the tee log: $($lastLineOf[$tag])"
  $fq = @($own | Where-Object { $_ -match 'script quit after (\d+) frames' } | Select-Object -Last 1)
  if (@($fq).Count -gt 0 -and $fq[0] -match 'script quit after (\d+) frames') { $frameOf[$tag] = $matches[1] } else { $frameOf[$tag] = '-' }
  $wln = @($raw | Where-Object { $_ -match 'window created' })
  if (@($wln).Count -gt 0) {
    $winOf[$tag] = 'yes'
    $fl = @()
    foreach ($l in $wln) { if ($l -match 'flags=(0x[0-9a-fA-F]+)') { $fl += $matches[1] } }
    $winFlagsOf[$tag] = (@($fl | Sort-Object -Unique) -join ' ')
  } else {
    $winOf[$tag] = 'no'
    $winFlagsOf[$tag] = '-'
  }
  # What the run itself reported about what it brought up: the presenter it initialized, the SDL drivers it
  # opened, whether it reached the main loop, and whether the crash-test hook announced itself.  These are
  # the audit column of this round: the rate claim only means anything if the runs were in the state the
  # configuration table says they were, and the forced cell only works if the hook says it fired.
  $rdl = @($raw | Where-Object { $_ -match 'renderer initialized: (\S+)' } | Select-Object -Last 1)
  if (@($rdl).Count -gt 0) { $rendOf[$tag] = (($rdl[0] -replace '.*renderer initialized: ','').Trim()) } else { $rendOf[$tag] = '(no such line)' }
  $sdl = @($raw | Where-Object { $_ -match 'SDL init ok: video=(\S+) audio=(\S+)' } | Select-Object -Last 1)
  if (@($sdl).Count -gt 0 -and $sdl[0] -match 'SDL init ok: video=(\S+) audio=(\S+)') { $sdlInitOf[$tag] = "video=$($matches[1]) audio=$($matches[2])" } else { $sdlInitOf[$tag] = '(no such line)' }
  $loopOf[$tag] = @(@($raw | Where-Object { $_ -match 'entering main loop' })).Count
  $ctFireOf[$tag] = @(@($raw | Where-Object { $_ -match 'SNESRECOMP_CRASH_TEST firing' })).Count
  "  what this run reported it brought up: renderer initialized $(Hv $rendOf $tag); SDL init line $(Hv $sdlInitOf $tag); entering main loop lines $($loopOf[$tag]); crash-test firing lines $($ctFireOf[$tag])"
  $banner = @()
  foreach ($l in $raw) {
    if ($l -match 'SEH CRASH code=0x([0-9A-Fa-f]+) at ([0-9A-Fa-f]+).*last recomp func: (.*)$') {
      $banner += "seh banner: code=$($matches[1]) instruction_addr=$($matches[2]) last_recomp_func=$($matches[3].Trim())"
      $sehAddrOf[$tag] = $matches[2]
      $sehCodeOf[$tag] = '0x' + $matches[1]
    } elseif ($l -match 'access violation: (\w+) at (0x[0-9A-Fa-f]+|([0-9A-Fa-f]+))') {
      $banner += "seh banner: access=$($matches[1]) fault_addr=$($matches[2])"
      $faultOf[$tag] = $matches[2]
    } elseif ($l -match 'minidump written: (\S+)') {
      $banner += "writer breadcrumb in this run's own output: $($matches[1])"
      $bcPrintOf[$tag] = $matches[1]
    } elseif ($l -match '\[post_mortem\]') {
      $banner += "post_mortem line: $($l.Trim())"
    }
  }
  if (@($banner).Count -eq 0) {
    "  --- this run's tee log holds no SEH CRASH banner and no writer breadcrumb ---"
  } else {
    "  --- the crash banner lines in this run's tee log: $(@($banner).Count) ---"
    foreach ($b in $banner) { "    $b" }
  }
  $bannerOf[$tag] = @($banner).Count
  Show-WERBrief 'after this run'
  $werAOf[$tag] = $script:werTot
  $werHitAOf[$tag] = $script:werHit
  "  crash_* in the copy before this run: $($crashBefore[$tag]) file(s);  after: $($crashAfter[$tag]) file(s)"
  "  saves before this run: $($savesB[$tag]) file(s) $($savesBB[$tag]) B;  after: $($savesA[$tag]) file(s) $($savesAB[$tag]) B"
  "  WER report dirs before/after this run: $($werBOf[$tag]) -> $($werAOf[$tag]);  named shadowrun: $($werHitBOf[$tag]) -> $($werHitAOf[$tag])"
  $shape = 'nothing'
  if ($dmpLen[$tag].Count -gt 0 -and $jsonLen[$tag].Count -gt 0) { $shape = 'dump + report' }
  elseif ($dmpLen[$tag].Count -gt 0) { $shape = 'dump only' }
  elseif ($jsonLen[$tag].Count -gt 0) { $shape = 'report only' }
  $shapeOf[$tag] = $shape
  $bcPrintTxt = if ($bcPrintOf.ContainsKey($tag)) { $bcPrintOf[$tag] } else { 'none' }
  "  SHAPE of $tag : exit $($exitCode[$tag])  banner lines $($bannerOf[$tag])  minidump(s) [$($dmpLen[$tag] -join ', ')] B, heads [$($dmpHead[$tag] -join ' ')]  crash_report json [$($jsonLen[$tag] -join ', ')] B  run report on disk $($reachedOf[$tag])  breadcrumbs in report $($bcOf[$tag])  minidump-written breadcrumbs in report $($bcMdOf[$tag])  CRASH_TEST breadcrumbs in report $($bcCtOf[$tag])  writer breadcrumb printed in output: $bcPrintTxt  window created line: $($winOf[$tag]) $($winFlagsOf[$tag])  quit frames $($frameOf[$tag])  renderer $(Hv $rendOf $tag)  sdlinit $(Hv $sdlInitOf $tag)  main-loop lines $($loopOf[$tag])  crash-test firing lines $($ctFireOf[$tag])  SHAPE $shape"
}

"=== probe 19: one configuration at rate scale, the dummy-audio row, and the port's own deliberate fault, $($allTags.Count) runs in one pass, 2026-11-25 ==="
New-Item -ItemType Directory -Force -Path $logs | Out-Null
New-Item -ItemType Directory -Force -Path $reps | Out-Null
New-Item -ItemType Directory -Force -Path $arts | Out-Null
$here0 = @(Get-ChildItem -LiteralPath $logs -File -ErrorAction SilentlyContinue)
if (@($here0).Count -eq 0) {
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
"=== the shipped saves tree, read-only: this is the state every run of this round starts in ==="
foreach ($s in @('save.srm', 'save.srm.bak', 'de\save.srm', 'de\save.srm.bak')) {
  Show-Digest (Join-Path $srcsave $s) "shipped saves\$s"
}
"  files in the shipped Release dir at probe start: {0}" -f (Get-ChildItem -LiteralPath "$rel\Release" -Recurse -File | Measure-Object).Count
""

"=== the four conditions this round defines ==="
"  control : sixty runs of the sections 18/19 configuration (opengl, windows video + wasapi), ten runs in"
"          : each of six probe-local copies.  The state is the state section 18's runs and section 19's"
"          : asis cell started in: saves tree as shipped, no crash_* file in the copy before the run."
"  audio   : twenty-four runs of the same, SDL_AUDIODRIVER=dummy.  Section 10 ran this once (exit 0xC000041D)."
"  soft    : twelve runs of Renderer=software, windows video + wasapi.  Section 11 ran this once (exit 0)."
"  forced  : the same twelve with SNESRECOMP_CRASH_TEST=av: the port writes through a null pointer itself"
"          : at its 120th main-loop pass, after a window and a presenter it brought up."
"  every run: USA dump, selfcheck.txt, SDL_VIDEODRIVER=windows, its own copy's config.ini Renderer key"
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

# The port's own sources are read offline by this document, from copies earlier probes fetched.  This
# section asks the same question of the exe of record itself, in bytes: does this binary name the
# crash-test environment variable at all, and does it hold the message lines the cells below read as
# evidence?  A byte scan of the binary is what makes the forced cell's positive control this round's own
# witness rather than a claim about a source tree.
"=== the exe of record, scanned in bytes for the strings this round reads as evidence ==="
$exeBytes = [System.IO.File]::ReadAllBytes($exe)
$exeAscii = [System.Text.Encoding]::ASCII.GetString($exeBytes)
"  exe of record read as bytes: $($exeBytes.Length) byte(s)"
function Find-All([string]$needle) {
  $res = @()
  $nx = 0
  while ($true) {
    $o = $exeAscii.IndexOf($needle, $nx, [System.StringComparison]::Ordinal)
    if ($o -lt 0) { break }
    $res += $o
    $nx = $o + 1
  }
  return ,@($res)
}
foreach ($needle in @('SNESRECOMP_CRASH_TEST', 'SNESRECOMP_CRASH_TEST firing (mode=%s)', 'SNESRECOMP_CRASH_TEST=die drill', 'crash_report_%s.json', 'window created: ', 'renderer initialized: ', 'sdl-software', 'sdl-opengl', 'entering main loop', 'script quit after', 'minidump written: ')) {
  $hits = @(Find-All $needle)
  "  occurrences of the name of length {0,3}: {1,2}  at {2}" -f $needle.Length, @($hits).Count, ((@($hits) | ForEach-Object { '0x{0:X}' -f $_ }) -join ' ')
}
$ctName = @(Find-All 'SNESRECOMP_CRASH_TEST')
foreach ($o in $ctName) {
  $s = $exeAscii.Substring([Math]::Max(0, $o - 24), 104) -replace '[^\x20-\x7e]', '.'
  "  bytes around that name at 0x{0:X}: {1}" -f $o, $s
}
""

"=== the eleven probe-local copies of the Release directory ==="
$hashOk = $true
$allCopies = @($ctrlCopies + $audCopies + $softCopies)
$condOfCopy = @{}
foreach ($d in $ctrlCopies) { $condOfCopy[$d] = 'control' }
foreach ($d in $audCopies)  { $condOfCopy[$d] = 'audio' }
foreach ($d in $softCopies) { $condOfCopy[$d] = 'soft and forced' }
foreach ($dir in $allCopies) {
  "  --- the copy $((Split-Path -Leaf $dir)) for condition $($condOfCopy[$dir]) : $dir ---"
  if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
  Copy-Item -LiteralPath "$rel\Release" -Destination $dir -Recurse -Force
  $copy = $dir
  $cexe = "$copy\ShadowrunSNESRecomp.exe"
  $ccfg = "$copy\config.ini"
  Show-Digest $cexe 'copied exe (must match record)'
  $same = (Get-FileHash -LiteralPath $cexe -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
  if (-not $same) { $hashOk = $false }
  "    copied exe equals exe of record: $same"
  "    run leftovers inherited from the shipped tree, removed from every copy so nothing stale"
  "    can be read as this round's (the shipped originals are not touched):"
  Get-ChildItem -LiteralPath $copy -File | Where-Object { $_.Name -like 'crash_*' -or $_.Name -eq 'last_run_report.json' } | ForEach-Object {
    "      removing $($_.Name) $($_.Length) B"
    Remove-Item -LiteralPath $_.FullName -Force
  }
  Show-CrashFiles 'in the fresh copy, after that removal'
  Show-Saves 'in the fresh copy'
  Show-Digest $ccfg "the copy's config.ini"
  Show-Digest "$copy\rom.cfg" "the copy's rom.cfg"
}
$copy = ''
$cexe = ''
$ccfg = ''
""

"=== A1 .. A60: condition control -- the sections 18/19 configuration, ten runs in each of six copies ==="
Set-Location $probe
foreach ($dir in $ctrlCopies) {
  $copy = $dir; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
  Set-Location $copy
  foreach ($t in ($Atags | Where-Object { $copyOf[$_] -eq $dir })) {
    Set-CfgRenderer $rendererOf[$t]
    Run-One $t 'us' 'selfcheck.txt'
    ""
  }
  "  --- end of the block in $((Split-Path -Leaf $dir)): what that copy holds after its ten runs ---"
  Show-CrashFiles 'in this control copy at the end of its block'
  Show-Saves 'in this control copy at the end of its block'
  ""
}

"=== B1 .. B24: condition audio -- the same configuration with SDL_AUDIODRIVER=dummy, eight runs in each of three copies ==="
foreach ($dir in $audCopies) {
  $copy = $dir; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
  Set-Location $copy
  foreach ($t in ($Btags | Where-Object { $copyOf[$_] -eq $dir })) {
    Set-CfgRenderer $rendererOf[$t]
    Run-One $t 'us' 'selfcheck.txt'
    ""
  }
  "  --- end of the block in $((Split-Path -Leaf $dir)): what that copy holds after its eight runs ---"
  Show-CrashFiles 'in this audio copy at the end of its block'
  Show-Saves 'in this audio copy at the end of its block'
  ""
}

"=== C1 .. C12: condition soft -- Renderer=software, six runs in each of two copies, no crash-test hook ==="
foreach ($dir in $softCopies) {
  $copy = $dir; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
  Set-Location $copy
  foreach ($t in ($Ctags | Where-Object { $copyOf[$_] -eq $dir })) {
    Set-CfgRenderer $rendererOf[$t]
    Run-One $t 'us' 'selfcheck.txt'
    ""
  }
  "  --- end of the block in $((Split-Path -Leaf $dir)): what that copy holds after its six runs ---"
  Show-CrashFiles 'in this soft copy at the end of its block'
  Show-Saves 'in this soft copy at the end of its block'
  ""
}

"=== D1 .. D12: condition forced -- the same two copies, SNESRECOMP_CRASH_TEST=av in force per run ==="
foreach ($dir in $softCopies) {
  $copy = $dir; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
  Set-Location $copy
  foreach ($t in ($Dtags | Where-Object { $copyOf[$_] -eq $dir })) {
    Set-CfgRenderer $rendererOf[$t]
    "  --- this run sets SNESRECOMP_CRASH_TEST=$($crashTestOf[$t]) in its own environment; the runs above used the same copy with that variable removed ---"
    Run-One $t 'us' 'selfcheck.txt'
    ""
  }
  "  --- end of the block in $((Split-Path -Leaf $dir)): what that copy holds after its six runs ---"
  Show-CrashFiles 'in this forced copy at the end of its block'
  Show-Saves 'in this forced copy at the end of its block'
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
"=== the post-mortem directories this pass made (a run that left nothing has an empty directory) ==="
foreach ($it in (Get-ChildItem -LiteralPath $arts -Directory | Sort-Object Name)) {
  $f = @(Get-ChildItem -LiteralPath $it.FullName -File)
  "  $it : $($f.Count) file(s)"
  foreach ($g in ($f | Sort-Object Name)) { "    {0,-38} {1,9} B  sha256 {2}" -f $g.Name, $g.Length, (Get-FileHash -LiteralPath $g.FullName -Algorithm SHA256).Hash.ToLower() }
}
$allArt = @(Get-ChildItem -LiteralPath $arts -Recurse -File -ErrorAction SilentlyContinue)
$dumpsN = @($allArt | Where-Object { $_.Name -like 'crash_minidump_*' }).Count
$repN   = @($allArt | Where-Object { $_.Name -like 'crash_report_*' }).Count
"  post-mortem files across those directories: minidumps $dumpsN, reports $repN"
""

"=== the session and WER state again, after the runs ==="
Show-Session 'after the runs'
Show-WER 'after the runs'
""

"=== cleanup: the eleven copies go away, shipped tree untouched ==="
Set-Location $probe
foreach ($dir in $allCopies) {
  Remove-Item -LiteralPath $dir -Recurse -Force
  if (Test-Path -LiteralPath $dir) { "  $dir still present (cleanup failed)" } else { "  $dir removed" }
}
Show-Digest "$rel\Release\config.ini" 'shipped config.ini, after'
Show-Digest "$rel\Release\rom.cfg" 'shipped rom.cfg, after'
Show-Digest $exe 'exe of record, after'
foreach ($s in @('save.srm', 'save.srm.bak', 'de\save.srm', 'de\save.srm.bak')) {
  Show-Digest (Join-Path $srcsave $s) "shipped saves\$s, after"
}
"  files in the shipped Release dir after the round: {0}" -f (Get-ChildItem -LiteralPath "$rel\Release" -Recurse -File | Measure-Object).Count
""

"=== the $($allTags.Count) runs in one table ==="
foreach ($t in $allTags) {
  "  {0,-4} {1,-8} {2,-5} {3,-14} USA selfcheck.txt Renderer={4} windows video + {5}  crash-test {6}  exit {7}  SHAPE {8}  minidumps [{9}] B heads [{10}]  crash json [{11}] B  run report {12}  breadcrumbs {13} minidump-written {14} CRASH_TEST-named {15}  banner {16} seh {17} fault {18}  writer breadcrumb in output {19}  trail raw/own {20}/{21}  crash before/after {22}/{23}  saves {24}/{25} B -> {26}/{27} B  wer {28}->{29} shadowrun-named {30}->{31}  window {32} {33}  quit frames {34}  renderer {35} sdl {36} loop {37} ct-fire {38}" -f `
    $t, $condOf[$t], $blockOf[$t], (Split-Path -Leaf $copyOf[$t]), $rendererOf[$t], $audioRunOf[$t], $ctRunOf[$t], $exitCode[$t], $shapeOf[$t], ($dmpLen[$t] -join ', '), ($dmpHead[$t] -join ' '), ($jsonLen[$t] -join ', '), $reachedOf[$t], $bcOf[$t], $bcMdOf[$t], $bcCtOf[$t], $bannerOf[$t], (Hv $sehAddrOf $t), (Hv $faultOf $t), (Hv $bcPrintOf $t), $trailRaw[$t], $trailOf[$t], $crashBefore[$t], $crashAfter[$t], $savesB[$t], $savesBB[$t], $savesA[$t], $savesAB[$t], $werBOf[$t], $werAOf[$t], $werHitBOf[$t], $werHitAOf[$t], $winOf[$t], $winFlagsOf[$t], $frameOf[$t], (Hv $rendOf $t), (Hv $sdlInitOf $t), $loopOf[$t], $ctFireOf[$t]
}
""

function Cell-Stats([string]$label, $tags) {
  $n = @($tags).Count
  "  --- $label : $n run(s) ---"
  $codes = @($tags | ForEach-Object { $exitCode[$_] })
  foreach ($c in ($codes | Sort-Object -Unique)) { "    exit $c : $(@($codes | Where-Object { $_ -eq $c }).Count) of $n" }
  foreach ($s in (@($tags | ForEach-Object { $shapeOf[$_] }) | Sort-Object -Unique)) {
    "    shape ${s}: $(@($tags | Where-Object { $shapeOf[$_] -eq $s }).Count) of $n"
  }
  $withBanner = @($tags | Where-Object { $bannerOf[$_] -gt 0 })
  $withPrint  = @($tags | Where-Object { $bcPrintOf.ContainsKey($_) })
  $bannerNoPrint = @($tags | Where-Object { $bannerOf[$_] -gt 0 -and -not $bcPrintOf.ContainsKey($_) })
  "    runs whose tee log carries a crash banner: $(@($withBanner).Count) of $n ($($withBanner -join ' '))"
  "    runs whose tee log carries the writer's own breadcrumb: $(@($withPrint).Count) of $n ($($withPrint -join ' '))"
  "    runs with a banner and no writer breadcrumb: $(@($bannerNoPrint).Count) of $n ($($bannerNoPrint -join ' '))"
  $zero = @($tags | Where-Object { @($dmpLen[$_] | Where-Object { $_ -eq 0 }).Count -gt 0 })
  $full = @($tags | Where-Object { @($dmpLen[$_] | Where-Object { $_ -gt 0 }).Count -gt 0 })
  "    runs that left a 0 B minidump: $(@($zero).Count) of $n ($($zero -join ' '))"
  "    runs that left a minidump with bytes in it: $(@($full).Count) of $n ($($full -join ' '))"
  $rep = @($tags | Where-Object { $reachedOf[$_] -eq 'yes' })
  "    runs that reached their exit reporter (last_run_report.json present in the copy): $(@($rep).Count) of $n"
  $crashed = @($tags | Where-Object { $crashOf[$_] -gt 0 })
  "    runs that left any post-mortem file: $(@($crashed).Count) of $n ($($crashed -join ' '))"
  $ctSeen = @($tags | Where-Object { $bcCtOf[$_] -gt 0 })
  "    runs whose run report holds a CRASH_TEST breadcrumb: $(@($ctSeen).Count) of $n ($($ctSeen -join ' '))"
  $addrs = @($tags | ForEach-Object { Hv $sehAddrOf $_ } | Where-Object { $_ -ne '-' } | Sort-Object -Unique)
  "    distinct instruction addresses in the banners of this cell: $(@($addrs).Count) ($($addrs -join ' '))"
  $fls = @($tags | ForEach-Object { Hv $faultOf $_ } | Where-Object { $_ -ne '-' } | Sort-Object -Unique)
  "    distinct fault addresses in the banners of this cell: $(@($fls).Count) ($($fls -join ' '))"
  $winRuns = @($tags | Where-Object { $winOf[$_] -eq 'yes' })
  $flagVals = @($tags | ForEach-Object { Hv $winFlagsOf $_ } | Where-Object { $_ -ne '-' } | Sort-Object -Unique)
  "    runs whose tee log has a window created line: $(@($winRuns).Count) of $n; flags values seen: $($flagVals -join ' ')"
  $rends = @($tags | ForEach-Object { Hv $rendOf $_ } | Sort-Object -Unique)
  "    distinct renderer initialized lines in this cell's tee logs: $(@($rends).Count) ($($rends -join ' '))"
  $sdlv = @($tags | ForEach-Object { Hv $sdlInitOf $_ } | Sort-Object -Unique)
  "    distinct SDL init lines in this cell's tee logs: $(@($sdlv).Count) ($($sdlv -join '  ;  '))"
  $lpRuns = @($tags | Where-Object { $loopOf[$_] -gt 0 })
  "    runs whose tee log holds an entering main loop line: $(@($lpRuns).Count) of $n"
  $cfRuns = @($tags | Where-Object { $ctFireOf[$_] -gt 0 })
  "    runs whose tee log holds a crash-test firing line: $(@($cfRuns).Count) of $n ($($cfRuns -join ' '))"
  $rendExit = @()
  foreach ($t in $tags) { $rendExit += '{0}/{1}' -f (Hv $rendOf $t), $exitCode[$t] }
  foreach ($p in ($rendExit | Sort-Object -Unique)) { "    renderer/exit pair $p : $(@($rendExit | Where-Object { $_ -eq $p }).Count) of $n" }
  $rendCaught = @()
  foreach ($t in $tags) { if ($bannerOf[$t] -gt 0) { $rendCaught += (Hv $rendOf $t) } }
  if (@($rendCaught).Count -gt 0) {
    foreach ($p in (@($rendCaught | Sort-Object | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" }))) { "    caught runs, grouped by that run's renderer initialized line: $p" }
  }
  $shapesExit = @()
  foreach ($t in $tags) { $shapesExit += ('{0}/{1}' -f $shapeOf[$t], $exitCode[$t]) }
  foreach ($p in ($shapesExit | Sort-Object -Unique)) { "    shape/exit pair $p : $(@($shapesExit | Where-Object { $_ -eq $p }).Count) of $n" }
  $starts = @($tags | ForEach-Object { 'saves {0} file(s) {1} B, crash {2} file(s)' -f $savesB[$_], $savesBB[$_], $crashBefore[$_] })
  foreach ($q in ($starts | Sort-Object -Unique)) { "    starting state as that run read it: $q : $(@($starts | Where-Object { $_ -eq $q }).Count) of $n" }
  $lastLines = @($tags | ForEach-Object { $lastLineOf[$_] })
  foreach ($q in ($lastLines | Sort-Object -Unique)) { "    last line of the tee log: $q : $(@($lastLines | Where-Object { $_ -eq $q }).Count) of $n" }
}
""
"=== the four conditions, counted ==="
foreach ($c in $condOrder) {
  $lab = '{0} : {1} .. {2}' -f $c, $tagsOfCond[$c][0], $tagsOfCond[$c][-1]
  Cell-Stats $lab $tagsOfCond[$c]
}
""
"=== the control cell, block by block: the rate this round came to measure ==="
foreach ($dir in $ctrlCopies) {
  $ts = @($Atags | Where-Object { $copyOf[$_] -eq $dir })
  $ban = @($ts | Where-Object { $bannerOf[$_] -gt 0 })
  $codes = @($ts | ForEach-Object { $exitCode[$_] })
  $mix = (@($codes | Group-Object | Sort-Object Name | ForEach-Object { "$($_.Name) x$($_.Count)" })) -join ' '
  $shapes = (@($ts | ForEach-Object { $shapeOf[$_] } | Group-Object | Sort-Object Name | ForEach-Object { "$($_.Name) x$($_.Count)" })) -join ' '
  "  $((Split-Path -Leaf $dir)) : runs $(@($ts).Count)  caught $(@($ban).Count) of $(@($ts).Count) ($($ban -join ' '))  exits: $mix  shapes: $shapes"
}
$ctrlBlocks = @($Atags | ForEach-Object { $blockOf[$_] } | Sort-Object -Unique)
$blockRates = @()
foreach ($b in $ctrlBlocks) {
  $ts = @($Atags | Where-Object { $blockOf[$_] -eq $b })
  $ban = @($ts | Where-Object { $bannerOf[$_] -gt 0 })
  $blockRates += "$b $(@($ban).Count)/$(@($ts).Count)"
}
"  per-block caught rates, in pass order: $($blockRates -join '  ')   whole cell: $(@($Atags | Where-Object { $bannerOf[$_] -gt 0 }).Count)/$(@($Atags).Count)"
$auditRates = @()
foreach ($b in $ctrlBlocks) {
  $ts = @($Atags | Where-Object { $blockOf[$_] -eq $b })
  $aud = @($ts | Where-Object { $audioRunOf[$_] -eq 'wasapi' })
  $win = @($ts | Where-Object { $winOf[$_] -eq 'yes' })
  $auditRates += "$b audio-wasapi $(@($aud).Count)/$(@($ts).Count) window-line $(@($win).Count)/$(@($ts).Count)"
}
"  per-block audit of what those runs held in force: $($auditRates -join '  ')"
$auditRend = @()
foreach ($b in $ctrlBlocks) {
  $ts = @($Atags | Where-Object { $blockOf[$_] -eq $b })
  $rs = @($ts | ForEach-Object { Hv $rendOf $_ } | Sort-Object -Unique)
  $sd = @($ts | ForEach-Object { Hv $sdlInitOf $_ } | Sort-Object -Unique)
  $lpN = @($ts | Where-Object { $loopOf[$_] -gt 0 }).Count
  $auditRend += "$b renderer $(($rs -join ',')) sdl $(($sd -join ' ; ')) loop $lpN of $(@($ts).Count)"
}
"  per-block audit of what those runs reported bringing up: $($auditRend -join '   ')"
""
"=== the audio cell, block by block ==="
foreach ($dir in $audCopies) {
  $ts = @($Btags | Where-Object { $copyOf[$_] -eq $dir })
  $ban = @($ts | Where-Object { $bannerOf[$_] -gt 0 })
  $codes = @($ts | ForEach-Object { $exitCode[$_] })
  $mix = (@($codes | Group-Object | Sort-Object Name | ForEach-Object { "$($_.Name) x$($_.Count)" })) -join ' '
  "  $((Split-Path -Leaf $dir)) : runs $(@($ts).Count)  caught $(@($ban).Count) of $(@($ts).Count) ($($ban -join ' '))  exits: $mix"
}
$audAddrTab = @{}
foreach ($t in $Btags) {
  $k = '{0} exit {1}' -f (Hv $sehAddrOf $t), $exitCode[$t]
  if (-not $audAddrTab.ContainsKey($k)) { $audAddrTab[$k] = 0 }
  $audAddrTab[$k] += 1
}
foreach ($k in ($audAddrTab.Keys | Sort-Object)) { "  audio-cell instruction-address/exit row: $k : $($audAddrTab[$k]) of $(@($Btags).Count)" }
$audBcTab = @{}
foreach ($t in $Btags) {
  $k = 'crash-test breadcrumb count {0}' -f $bcCtOf[$t]
  if (-not $audBcTab.ContainsKey($k)) { $audBcTab[$k] = 0 }
  $audBcTab[$k] += 1
}
foreach ($k in ($audBcTab.Keys | Sort-Object)) { "  audio-cell run-report breadcrumb row: $k : $($audBcTab[$k]) of $(@($Btags).Count)" }
""
"=== the soft cell and the forced cell, block by block ==="
foreach ($dir in $softCopies) {
  $cs = @($Ctags | Where-Object { $copyOf[$_] -eq $dir })
  $ds = @($Dtags | Where-Object { $copyOf[$_] -eq $dir })
  $cban = @($cs | Where-Object { $bannerOf[$_] -gt 0 })
  $dban = @($ds | Where-Object { $bannerOf[$_] -gt 0 })
  $dct  = @($ds | Where-Object { $bcCtOf[$_] -gt 0 })
  $cmix = (@($cs | ForEach-Object { $exitCode[$_] } | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" })) -join ' '
  $dmix = (@($ds | ForEach-Object { $exitCode[$_] } | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" })) -join ' '
  "  $((Split-Path -Leaf $dir)) : soft runs $(@($cs).Count) caught $(@($cban).Count) exits $cmix   forced runs $(@($ds).Count) caught $(@($dban).Count) exits $dmix  CRASH_TEST breadcrumb in the run report $(@($dct).Count) of $(@($ds).Count)"
}
""
"=== the four conditions side by side ==="
foreach ($c in $condOrder) {
  $ts = $tagsOfCond[$c]
  $ban = @($ts | Where-Object { $bannerOf[$_] -gt 0 })
  $pm  = @($ts | Where-Object { $crashOf[$_] -gt 0 })
  $rpt = @($ts | Where-Object { $reachedOf[$_] -eq 'yes' })
  $c374 = @($ts | Where-Object { $exitCode[$_] -eq '0xC0000374' })
  $c005 = @($ts | Where-Object { $exitCode[$_] -eq '0xC0000005' })
  $c41d = @($ts | Where-Object { $exitCode[$_] -eq '0xC000041D' })
  $c000 = @($ts | Where-Object { $exitCode[$_] -eq '0x00000000' })
  $oth  = @($ts | Where-Object { @('0xC0000374','0xC0000005','0xC000041D','0x00000000') -notcontains $exitCode[$_] })
  "  {0,-9} runs {1,3}   caught a fault (crash banner) {2,3}   left any post-mortem {3,3}   reached the exit reporter {4,3}   0xC0000374 {5,3}   0xC0000005 {6,3}   0xC000041D {7,3}   0x00000000 {8,3}   other exit {9,3}" -f `
    $c, $ts.Count, @($ban).Count, @($pm).Count, @($rpt).Count, @($c374).Count, @($c005).Count, @($c41d).Count, @($c000).Count, @($oth).Count
}
"  (the control cell restates the sections 18/19 configuration sixty times; sections 18 and 19 measured 6 of 65 and 9 of 24 caught on it)"
""
"=== what each run reported bringing up: the audit of this round's own configuration table ==="
$rendTab = @{}
foreach ($t in $allTags) {
  $k = '{0} / {1} / asked {2}' -f (Hv $rendOf $t), $exitCode[$t], $rendererOf[$t]
  if (-not $rendTab.ContainsKey($k)) { $rendTab[$k] = 0 }
  $rendTab[$k] += 1
}
foreach ($k in ($rendTab.Keys | Sort-Object)) { "  renderer-initialized / exit / config-key row: $k : $($rendTab[$k]) of $allTags.Count" }
$sdlTab = @{}
foreach ($t in $allTags) {
  $k = '{0} / {1} / asked audio {2}' -f (Hv $sdlInitOf $t), $exitCode[$t], $audioOf[$t]
  if (-not $sdlTab.ContainsKey($k)) { $sdlTab[$k] = 0 }
  $sdlTab[$k] += 1
}
foreach ($k in ($sdlTab.Keys | Sort-Object)) { "  SDL-init / exit / env-audio row: $k : $($sdlTab[$k]) of $allTags.Count" }
$loopTab = @{}
foreach ($t in $allTags) {
  $k = 'main loop lines {0} / {1} / {2}' -f $loopOf[$t], $condOf[$t], $exitCode[$t]
  if (-not $loopTab.ContainsKey($k)) { $loopTab[$k] = 0 }
  $loopTab[$k] += 1
}
foreach ($k in ($loopTab.Keys | Sort-Object)) { "  entering-main-loop / condition / exit row: $k : $($loopTab[$k]) of $allTags.Count" }
$fireTab = @{}
foreach ($t in $allTags) {
  $k = 'crash-test firing lines in output {0} / in run report {1} / {2} / exit {3}' -f $ctFireOf[$t], $bcCtOf[$t], $condOf[$t], $exitCode[$t]
  if (-not $fireTab.ContainsKey($k)) { $fireTab[$k] = 0 }
  $fireTab[$k] += 1
}
foreach ($k in ($fireTab.Keys | Sort-Object)) { "  crash-test firing row: $k : $($fireTab[$k]) of $allTags.Count" }
""
"=== all $($allTags.Count) runs together ==="
$nAll = $allTags.Count
$bAll = @($allTags | Where-Object { $bannerOf[$_] -gt 0 })
$wAll = @($allTags | Where-Object { $bcPrintOf.ContainsKey($_) })
$zAll = @($allTags | Where-Object { @($dmpLen[$_] | Where-Object { $_ -eq 0 }).Count -gt 0 })
$fAll = @($allTags | Where-Object { @($dmpLen[$_] | Where-Object { $_ -gt 0 }).Count -gt 0 })
$cAll = @($allTags | Where-Object { $crashOf[$_] -gt 0 })
$rAll = @($allTags | Where-Object { $reachedOf[$_] -eq 'yes' })
"  runs: $nAll   runs with a crash banner: $(@($bAll).Count)   runs with the writer's breadcrumb: $(@($wAll).Count)"
"  runs leaving a 0 B minidump: $(@($zAll).Count)   runs leaving a minidump with bytes: $(@($fAll).Count)"
"  runs leaving any post-mortem file: $(@($cAll).Count)   runs reaching the exit reporter: $(@($rAll).Count)"
$allCodes = @($allTags | ForEach-Object { $exitCode[$_] })
foreach ($c in ($allCodes | Sort-Object -Unique)) { "  exit $c : $(@($allCodes | Where-Object { $_ -eq $c }).Count) of $nAll" }
$allAddr = @($allTags | ForEach-Object { Hv $sehAddrOf $_ } | Where-Object { $_ -ne '-' })
$uniqAddr = @($allAddr | Sort-Object -Unique)
"  crash banners seen across the pass: $(@($allAddr).Count), at $(@($uniqAddr).Count) distinct instruction address(es): $($uniqAddr -join ' ')"
$allFault = @($allTags | ForEach-Object { Hv $faultOf $_ } | Where-Object { $_ -ne '-' })
$uniqFault = @($allFault | Sort-Object -Unique)
"  fault addresses seen across the pass: $(@($allFault).Count), $(@($uniqFault).Count) distinct: $($uniqFault -join ' ')"
$caughtTxt = (@($bAll | ForEach-Object { $condOf[$_] } | Sort-Object | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" })) -join '; '
"  which conditions the caught runs fall in: $caughtTxt"
$addrExitTab = @{}
foreach ($t in $allTags) {
  $a = Hv $sehAddrOf $t
  if ($a -eq '-') { continue }
  $k = "$a exit $($exitCode[$t])"
  if (-not $addrExitTab.ContainsKey($k)) { $addrExitTab[$k] = 0 }
  $addrExitTab[$k] += 1
}
foreach ($k in ($addrExitTab.Keys | Sort-Object)) { "  instruction-address/exit row across the pass: $k : $($addrExitTab[$k])" }
$addrCondTab = @{}
foreach ($t in $allTags) {
  $a = Hv $sehAddrOf $t
  if ($a -eq '-') { continue }
  $k = "$a condition $($condOf[$t])"
  if (-not $addrCondTab.ContainsKey($k)) { $addrCondTab[$k] = 0 }
  $addrCondTab[$k] += 1
}
foreach ($k in ($addrCondTab.Keys | Sort-Object)) { "  instruction-address/condition row across the pass: $k : $($addrCondTab[$k])" }
$winTab = @{}
foreach ($t in $allTags) {
  $k = 'window line {0} {1} / exit {2}' -f $winOf[$t], $winFlagsOf[$t], $exitCode[$t]
  if (-not $winTab.ContainsKey($k)) { $winTab[$k] = 0 }
  $winTab[$k] += 1
}
foreach ($k in ($winTab.Keys | Sort-Object)) { "  window-line flags/exit row across the pass: $k : $($winTab[$k])" }
$shapeTab = @{}
foreach ($t in $allTags) {
  $k = '{0} / {1}' -f $condOf[$t], $shapeOf[$t]
  if (-not $shapeTab.ContainsKey($k)) { $shapeTab[$k] = 0 }
  $shapeTab[$k] += 1
}
foreach ($k in ($shapeTab.Keys | Sort-Object)) { "  condition/shape row across the pass: $k : $($shapeTab[$k])" }
$werAny = @($allTags | Where-Object { $werHitAOf[$_] -gt 0 -or $werHitBOf[$_] -gt 0 })
$werMoved = @($allTags | Where-Object { $werBOf[$_] -ne $werAOf[$_] })
"  runs across which a WER report dir named shadowrun was present: $(@($werAny).Count) of $nAll; runs across which the WER dir count changed: $(@($werMoved).Count) of $nAll"
$quitTab = @{}
foreach ($t in $allTags) {
  $k = 'quit frames {0}' -f $frameOf[$t]
  if (-not $quitTab.ContainsKey($k)) { $quitTab[$k] = 0 }
  $quitTab[$k] += 1
}
foreach ($k in ($quitTab.Keys | Sort-Object)) { "  frame-count row across the pass: $k : $($quitTab[$k])" }
$bannersByCond = @{}
foreach ($c in $condOrder) {
  $ts = $tagsOfCond[$c]
  $bans = @($ts | ForEach-Object { $bannerOf[$_] } | Where-Object { $_ -gt 0 })
  $bannersByCond[$c] = (@($bans | Sort-Object | Group-Object | ForEach-Object { "$($_.Name) line(s) x$($_.Count)" }) -join ' ')
}
foreach ($c in $condOrder) { "  crash-banner line counts among caught runs, $c : $($bannersByCond[$c])" }
$minDumpSizes = @($allArt | Where-Object { $_.Name -like 'crash_minidump_*' } | ForEach-Object { $_.Length } | Sort-Object -Unique)
"  distinct minidump sizes across the pass: $(@($minDumpSizes).Count)  ($($minDumpSizes -join ' '))"
$zeroRuns = @($allTags | Where-Object { @($dmpLen[$_] | Where-Object { $_ -eq 0 }).Count -gt 0 })
foreach ($t in $zeroRuns) {
  $w = Get-ChildItem -LiteralPath "$arts\$t" -File | Where-Object { $_.Name -like 'crash_minidump_*' }
  "  0-byte dump run $t : condition $($condOf[$t]) exit $($exitCode[$t]) crash_report json $(@($jsonLen[$t])) B banner lines $($bannerOf[$t]) run report $($reachedOf[$t]) last line: $($lastLineOf[$t])"
}
""

# Same ssh-caller caveat as probes 8-18: PowerShell's own process status is not the verdict, so the
# machine-readable line below is what the driver greps for.
$ctrlCaught = @($Atags | Where-Object { $bannerOf[$_] -gt 0 }).Count
$audCaught  = @($Btags | Where-Object { $bannerOf[$_] -gt 0 }).Count
$softCaught = @($Ctags | Where-Object { $bannerOf[$_] -gt 0 }).Count
$fcCaught   = @($Dtags | Where-Object { $bannerOf[$_] -gt 0 }).Count
$ctBc       = @($Dtags | Where-Object { $bcCtOf[$_] -gt 0 }).Count
$ctFired    = @($Dtags | Where-Object { $ctFireOf[$_] -gt 0 }).Count
$rendUniq   = @($allTags | ForEach-Object { Hv $rendOf $_ } | Sort-Object -Unique)
$sdlUniq    = @($allTags | ForEach-Object { Hv $sdlInitOf $_ } | Sort-Object -Unique)
$loopRuns   = @($allTags | Where-Object { $loopOf[$_] -gt 0 }).Count
"PROBE19 RESULT: complete (runs=$nAll, control=$(@($Atags).Count), audio=$(@($Btags).Count), soft=$(@($Ctags).Count), forced=$(@($Dtags).Count), control_caught=$ctrlCaught, audio_caught=$audCaught, soft_caught=$softCaught, forced_caught=$fcCaught, forced_crashtest_breadcrumb=$ctBc, forced_fired_lines=$ctFired, main_loop_runs=$loopRuns, distinct_renderer=$(@($rendUniq).Count), distinct_sdlinit=$(@($sdlUniq).Count), banner_runs=$(@($bAll).Count), breadcrumb_runs=$(@($wAll).Count), zero_dump_runs=$(@($zAll).Count), full_dump_runs=$(@($fAll).Count), report_runs=$(@($rAll).Count), artifact_runs=$(@($cAll).Count), dumps=$dumpsN, crashjson=$repN, distinctseh=$(@($uniqAddr).Count), distinctfault=$(@($uniqFault).Count), wer_named_runs=$(@($werAny).Count), wer_moved_runs=$(@($werMoved).Count), copyexe=$hashOk, roms=$romOk, mapping=$mapOk)"
exit 0
