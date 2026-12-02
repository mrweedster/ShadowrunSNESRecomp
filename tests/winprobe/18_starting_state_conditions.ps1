# Probe 18: one cell, five starting states, and the fork read as a rate per state.
#
# Section 18 published the fork as a rate: in the Renderer=opengl cell, 36 of 40 runs ended 0xC0000374
# and left no post-mortem of any kind, while 4 of 40 caught an access violation, wrote a minidump and a
# JSON post-mortem, and printed the writer's own success line.  Section 18.12 recorded what that pass
# could not say about the two state reads that might be correlates of the fork: every one of its sixty-five
# run blocks started from the same state -- four files and 32,768 B in the copy's saves/ tree, and no
# crash_* file present before the run -- so the pass "offered no variation to test against the fork".
# This round varies that state and holds everything else still.
#
# One configuration, five conditions, one pass, five separate probe-local copies of the Release directory
# (one per condition, so no condition can inherit another condition's files).  Every run of every condition
# is the USA dump, the staged selfcheck.txt script, [Graphics] Renderer = opengl, SDL_VIDEODRIVER=windows
# and SDL_AUDIODRIVER=wasapi -- the configuration section 18's R cell ran forty times:
#
#   A1 .. A24  asis      the copy's saves tree exactly as shipped (4 files, 32,768 B) and no crash_* file
#                        in the copy before the run.  This is the control: it is the state every one of
#                        section 18's runs started in, restated rather than assumed.
#   B1 .. B24  nosaves   the saves tree taken out of the copy before each run (the port reads that tree
#                        during edition selection, at [host +0.046s] in these logs, before the fork point).
#   D1 .. D24  moresave  the saves tree rebuilt before each run from the shipped saves bytes at eight
#                        names -- the four shipped names plus four slot2 names -- so the port sees
#                        8 files / 65,536 B with the same .srm/.srm.bak extensions in both directories.
#   E1 .. E24  planted   a stale post-mortem pair already sitting in the copy before each run: one
#                        crash_report_*.json and one crash_minidump_*.dmp, byte copies of what probe 17's
#                        own run R5 left, renamed with a 20991231_000000 timestamp so a run's own output
#                        stays distinguishable by name.  Each block also says whether that pair survived the
#                        run byte-for-byte, which is what tells whether the port touches crash_* files it
#                        did not write.
#   F1 .. F12  unclean   twelve runs in one copy with nothing taken out between them: each run's own
#                        post-mortem stays where it fell, so run N starts with the residue of runs 1..N-1.
#                        This run's own files are attributed by digest-set difference against the files the
#                        copy held before it, printed inside the block.
#
# Per run the block prints the same instruments probe 17 used, so probe 17's table and this one line up:
# the config key in force at run time, the console session and lock state, the WER inventory immediately
# before and after the run, the crash_* inventory and saves tree immediately before and after, the exit
# status, whether the run reached its exit reporter and what its own run report says (reason, frame count,
# its seh record, its breadcrumb ring and whether that ring holds the writer's success print), that run's
# post-mortem files with their sizes, digests and leading bytes, the shape derived from them, the crash
# banner lines in that run's own tee log, that log's raw line count and last line, whether it holds a
# window created line and with which flags value -- and for condition E, the planted pair's digest before
# and after.
#
# Writes: C:\SR\probe only -- rel-casis, rel-cnosaves, rel-cmoresave, rel-cplanted, rel-cunclean (the five
# copies), p18seed (the seed material: copies of the shipped saves and of probe 17's own R5 post-mortem,
# digested before use), p18logs\<tag>.log (per-run tee logs), p18rep\<tag>.report.json (report copies),
# p18crash\<tag>\ (that run's own post-mortem files, harvested inside its own block; p18crash\F-accum for
# the accumulate condition, harvested once at the end of its loop), and this pass's session log
# C:\SR\probe\p18_session.log, outside p18logs, so the fetched set is exactly this pass.
# Read-only: the shipped Release tree and the exe of record, the ROM copies in C:\SR\dumps, the WER report
# directories and the registry.  As in probe 17, this round touches no registry key and changes no WER or
# page-heap setting: section 10.2 already armed LocalDumps and SilentProcessExit and printed silence, so
# arming them again would witness nothing new.  The driver PE and the port's own sources are read offline,
# from the copies earlier probes fetched and pinned by digest.
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$rel   = "$root\build-windows-x64"
$exe   = "$rel\Release\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs  = "$probe\p18logs"
$reps  = "$probe\p18rep"
$arts  = "$probe\p18crash"
$seed    = "$probe\p18seed"
$seedsave = "$seed\saves"
$seedpm   = "$seed\postmortem"
$srcsave  = "$rel\Release\saves"
$srcPm    = "$probe\p17crash\R5"

# One copy per condition.  $copy/$cexe/$ccfg are the working copy the helpers below read by name at call
# time; each condition's loop reassigns them at script level before its runs.
$copyA = "$probe\rel-casis"
$copyB = "$probe\rel-cnosaves"
$copyD = "$probe\rel-cmoresave"
$copyE = "$probe\rel-cplanted"
$copyF = "$probe\rel-cunclean"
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

# The five conditions, as arrays: the run loops and every table at the end are built from these same tags.
$Atags = 1..24 | ForEach-Object { "A$_" }
$Btags = 1..24 | ForEach-Object { "B$_" }
$Dtags = 1..24 | ForEach-Object { "D$_" }
$Etags = 1..24 | ForEach-Object { "E$_" }
$Ftags = 1..12 | ForEach-Object { "F$_" }
$allTags = @($Atags + $Btags + $Dtags + $Etags + $Ftags)
$condOrder = @('asis', 'nosaves', 'moresave', 'planted', 'unclean')
$tagsOfCond = @{
  asis     = $Atags
  nosaves  = $Btags
  moresave = $Dtags
  planted  = $Etags
  unclean  = $Ftags
}
$condOf = @{}
foreach ($c in $condOrder) { foreach ($t in $tagsOfCond[$c]) { $condOf[$t] = $c } }

# The planted pair's names: a 20991231_000000 timestamp, so the port's own crash_* pattern still matches
# and a run's own files never collide with the planted ones.
$plantNames = @('crash_report_20991231_000000.json', 'crash_minidump_20991231_000000.dmp')
$plantPattern = '*20991231_000000*'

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
# Reads one run's own report JSON and prints what it says about the run: its reason, its frame count, its
# seh record (when the run was the one that caught a fault), and its breadcrumb ring.  The breadcrumb ring
# is where the minidump writer's own success print would appear, so its absence next to a 0 B dump file is
# something this log can state rather than infer.
$script:lastBcCount = -1
$script:lastBcMinidump = -1
function Report-Bc([string]$p) {
  $script:lastBcCount = -1
  $script:lastBcMinidump = -1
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
    $script:lastBcCount = $ev.Count
    $script:lastBcMinidump = $md.Count
  } else {
    "    report breadcrumbs: (this report has no breadcrumbs.events array)"
  }
}
# The two state reads that could be correlates of the fork and are cheap to take: what post-mortem
# files the copy holds, and what the port has written into its own saves/ tree.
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


# ---------- the state instruments this round reads or controls ----------
# WER, read immediately before and after each run: the pass-level inventory of probes 15-17 showed 314
# report directories and no name containing shadowrun, before and after their runs.  Reading it per run asks
# whether the runs that leave no post-mortem of their own leave an OS-side report at all, and whether any
# report directory comes and goes across a single run.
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
# The planted pair of condition E, read out of the copy before and after the run.
$script:plantPresent = 'no'
$script:plantJsonSha = '(absent)'
$script:plantDmpSha  = '(absent)'
function Show-Planted([string]$when) {
  $script:plantPresent = 'no'
  $script:plantJsonSha = '(absent)'
  $script:plantDmpSha  = '(absent)'
  foreach ($n in $plantNames) {
    $p = Join-Path $copy $n
    if (Test-Path -LiteralPath $p) {
      $script:plantPresent = 'yes'
      $h = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
      if ($n -like 'crash_report_*') { $script:plantJsonSha = $h } else { $script:plantDmpSha = $h }
      "    planted $when : {0,-38} {1,9} B  sha256 {2}" -f $n, (Get-Item -LiteralPath $p).Length, $h
    } else {
      "    planted $when : $n (absent)"
    }
  }
}
# The saves tree of the copy: taken out (condition B), seeded with copies of the shipped saves
# (condition D), or left as the copy holds it (conditions A and E).
function Clear-SavesTree() {
  $d = "$copy\saves"
  if (-not (Test-Path -LiteralPath $d)) {
    "    re-arm: the copy holds no saves tree (nothing to take out)"
    return
  }
  $f = @(Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue)
  "    re-arm: taking the saves tree out of the copy: $($f.Count) file(s) under $d"
  Remove-Item -LiteralPath $d -Recurse -Force
  if (Test-Path -LiteralPath $d) { "      re-arm FAILED: $d still present" } else { "      $d is gone" }
}
$seedPairs = @(
  @('save.srm',        'saves\save.srm'),
  @('save.srm.bak',    'saves\save.srm.bak'),
  @('de\save.srm',     'saves\de\save.srm'),
  @('de\save.srm.bak', 'saves\de\save.srm.bak'),
  @('save.srm',        'saves\slot2.srm'),
  @('save.srm.bak',    'saves\slot2.srm.bak'),
  @('de\save.srm',     'saves\de\slot2.srm'),
  @('de\save.srm.bak', 'saves\de\slot2.srm.bak')
)
function Seed-SavesTree() {
  foreach ($rel3 in @('saves', 'saves\de')) {
    New-Item -ItemType Directory -Force -Path (Join-Path $copy $rel3) | Out-Null
  }
  foreach ($pr in $seedPairs) {
    $src = Join-Path $seedsave $pr[0]
    $dst = Join-Path $copy $pr[1]
    if (-not (Test-Path -LiteralPath $src)) {
      "      re-arm: seed file $src (absent)  <-- the seed dir is not what the staging step built"
      continue
    }
    Copy-Item -LiteralPath $src -Destination $dst -Force
    "    re-arm: seeded {0,-46} {1,9} B  sha256 {2}" -f $pr[1], (Get-Item -LiteralPath $dst).Length, (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToLower()
  }
}
function Plant-PostMortem() {
  foreach ($n in $plantNames) {
    $src = Join-Path $seedpm $n
    if (-not (Test-Path -LiteralPath $src)) {
      "      re-arm: seed post-mortem $src (absent)  <-- the seed dir is not what the staging step built"
      continue
    }
    $dst = Join-Path $copy $n
    Copy-Item -LiteralPath $src -Destination $dst -Force
    "    re-arm: planted in the copy {0,-42} {1,9} B  sha256 {2}" -f $n, (Get-Item -LiteralPath $dst).Length, (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToLower()
  }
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
$accumOf   = @{}
$dmpLen    = @{}
$dmpHead   = @{}
$dmpSha    = @{}
$jsonLen   = @{}
$repOf     = @{}
$bcOf      = @{}
$bcMdOf    = @{}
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
$plantOutcomeOf = @{}
$seedJsonSha = ''
$seedDmpSha  = ''
$script:knownF = @{}
function Run-One([string]$tag, [string]$romKey, [string]$scriptName, [string]$renderer, [bool]$planted, [bool]$harvest) {
  $cond = $condOf[$tag]
  $pres = if ($renderer -eq '') { '(key absent: Auto)' } else { "Renderer=$renderer" }
  "=== run ${tag} (condition ${cond}): $romKey dump, $scriptName, $pres, video=windows + wasapi ==="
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
  Show-WERBrief 'before this run'
  $werBOf[$tag] = $script:werTot
  $werHitBOf[$tag] = $script:werHit
  Show-CrashFiles 'before this run'
  $crashBefore[$tag] = $script:lastCrash
  Show-Saves 'before this run'
  $savesB[$tag] = $script:lastSavesFiles
  $savesBB[$tag] = $script:lastSavesBytes
  if ($planted) {
    Show-Planted 'in the copy before this run'
    $pb = $script:plantPresent
    $pjb = $script:plantJsonSha
    $pdb = $script:plantDmpSha
  }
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
  } else {
    "    (no report in the copy dir: this run never reached its exit reporter)"
    $reachedOf[$tag] = 'no'
    $repOf[$tag] = -1
    $bcOf[$tag] = -1
    $bcMdOf[$tag] = -1
  }
  Show-CrashFiles 'after this run'
  $crashAfter[$tag] = $script:lastCrash
  Show-Saves 'after this run'
  $savesA[$tag] = $script:lastSavesFiles
  $savesAB[$tag] = $script:lastSavesBytes
  if ($planted) {
    Show-Planted 'in the copy after this run'
    $pa = $script:plantPresent
    $pja = $script:plantJsonSha
    $pda = $script:plantDmpSha
    if ($pb -ne 'yes') { $out = 'was not present before the run' }
    elseif ($pa -eq 'no') { $out = 'gone after the run' }
    elseif ($pja -eq $seedJsonSha -and $pda -eq $seedDmpSha) { $out = 'byte-identical after the run' }
    else { $out = 'changed by the run' }
    $plantOutcomeOf[$tag] = $out
    "  the planted pair this run started with: before=$pb after=$pa  json before/after $pjb / $pja  dmp before/after $pdb / $pda"
    "  planted pair outcome for $tag : $out"
  }
  # This run's own post-mortem files.  For the four re-armed conditions the block moves them into a
  # directory of that run's own, so no later block can be read as holding them.  For the accumulate
  # condition nothing is moved: the run's own files are the ones whose digest was not in the copy before
  # it ran, and the copy's whole set is harvested once, after its loop.
  $dmpLen[$tag] = @(); $dmpHead[$tag] = @(); $dmpSha[$tag] = @(); $jsonLen[$tag] = @()
  if ($harvest) {
    $here = "$arts\$tag"
    if (Test-Path -LiteralPath $here) { Remove-Item -LiteralPath $here -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $here | Out-Null
    $moved = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' -and $_.Name -notlike $plantPattern })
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
  } else {
    $now = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
    foreach ($it in $now) {
      $h = (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower()
      if (-not $script:knownF.ContainsKey($h)) {
        $script:knownF[$h] = $it.Name
        "  new in this copy since the previous run of this condition : {0,-38} {1,9} B  sha256 {2}  leading bytes {3}" -f $it.Name, $it.Length, $h, (Head-Hex $it.FullName 4)
        if ($it.Name -like 'crash_minidump_*') {
          $dmpLen[$tag] += $it.Length
          $dmpSha[$tag] += $h
          $hb = @(Get-Content -LiteralPath $it.FullName -Encoding Byte -TotalCount 4)
          $headTxt = if ($hb.Count -eq 0) { '(no bytes)' } else { ($hb | ForEach-Object { '{0:x2}' -f $_ }) -join '' }
          $dmpHead[$tag] += $headTxt
        } elseif ($it.Name -like 'crash_report_*') {
          $jsonLen[$tag] += $it.Length
        }
      }
    }
    $crashOf[$tag] = @($dmpLen[$tag]).Count + @($jsonLen[$tag]).Count
    $accumOf[$tag] = $now.Count
    "  this run's own post-mortem files (by digest): $($crashOf[$tag]);  crash_* files now in the copy (accumulated): $($now.Count)"
  }
  $raw = @(Get-Content -LiteralPath "$logs\$tag.log")
  $trailRaw[$tag] = $raw.Count
  $own = @($raw | Where-Object { $_ -match '^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)' })
  "  --- the trail this run left in its tee log: raw lines $($raw.Count), the port's own lines $($own.Count) ---"
  foreach ($l in $own) { "    trail | $($l.TrimEnd())" }
  $trailOf[$tag] = $own.Count
  $lastLineOf[$tag] = (($raw | Select-Object -Last 1) -replace '^\s+','')
  "  last raw line of the tee log: $($lastLineOf[$tag])"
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
  $plantTxt = if ($plantOutcomeOf.ContainsKey($tag)) { $plantOutcomeOf[$tag] } else { '-' }
  "  SHAPE of $tag : exit $($exitCode[$tag])  banner lines $($bannerOf[$tag])  minidump(s) [$($dmpLen[$tag] -join ', ')] B, heads [$($dmpHead[$tag] -join ' ')]  crash_report json [$($jsonLen[$tag] -join ', ')] B  run report on disk $($reachedOf[$tag])  breadcrumbs in report $($bcOf[$tag])  minidump-written breadcrumbs in report $($bcMdOf[$tag])  writer breadcrumb printed in output: $bcPrintTxt  window created line: $($winOf[$tag]) $($winFlagsOf[$tag])  planted: $plantTxt  SHAPE $shape"
}

"=== probe 18: one configuration in five starting states, $($allTags.Count) runs in one pass, 2026-11-25 ==="
New-Item -ItemType Directory -Force -Path $logs | Out-Null
New-Item -ItemType Directory -Force -Path $reps | Out-Null
New-Item -ItemType Directory -Force -Path $arts | Out-Null
New-Item -ItemType Directory -Force -Path $seedsave | Out-Null
New-Item -ItemType Directory -Force -Path "$seedsave\de" | Out-Null
New-Item -ItemType Directory -Force -Path $seedpm | Out-Null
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
"=== the shipped saves tree, read-only: this is the state condition A restates ==="
foreach ($s in @('save.srm', 'save.srm.bak', 'de\save.srm', 'de\save.srm.bak')) {
  Show-Digest (Join-Path $srcsave $s) "shipped saves\$s"
}
"  files in the shipped Release dir at probe start: {0}" -f (Get-ChildItem -LiteralPath "$rel\Release" -Recurse -File | Measure-Object).Count
""

"=== the five conditions this round defines ==="
"  asis     : saves tree as shipped (4 files, 32768 B), no crash_* file in the copy before the run (control)"
"  nosaves  : the saves tree taken out of the copy before each run"
"  moresave : the saves tree seeded before each run with copies of the shipped saves (8 files, 65536 B)"
"  planted  : a stale post-mortem pair planted in the copy before each run, from the seed dir below"
"  unclean  : twelve runs in one copy with nothing taken out between them; per-run files attributed by digest"
"  every run of every condition: USA dump, selfcheck.txt, Renderer = opengl, windows video + wasapi"
""

"=== the seed material this round builds inside $seed (built from read-only sources, digested before use) ==="
foreach ($s in @('save.srm', 'save.srm.bak', 'de\save.srm', 'de\save.srm.bak')) {
  $src = Join-Path $srcsave $s
  $dst = Join-Path $seedsave $s
  Copy-Item -LiteralPath $src -Destination $dst -Force
  Show-Digest $dst "seed saves\$s"
  "      vs shipped saves\$s : $(if ((Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash) { 'same bytes' } else { 'DIFFERENT BYTES' })"
}
$pmSrcJson = @(Get-ChildItem -LiteralPath $srcPm -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_report_*' } | Sort-Object Name | Select-Object -First 1)
$pmSrcDmp  = @(Get-ChildItem -LiteralPath $srcPm -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_minidump_*' } | Sort-Object Name | Select-Object -First 1)
if (@($pmSrcJson).Count -eq 0 -or @($pmSrcDmp).Count -eq 0) {
  "  (no post-mortem pair to read from ${srcPm}: the planted condition cannot be armed)"
} else {
  "  read from probe 17's own harvest of its run R5 ($srcPm):"
  foreach ($it in @($pmSrcJson + $pmSrcDmp)) { "    {0,-38} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower() }
  $j = Join-Path $seedpm $plantNames[0]
  $d = Join-Path $seedpm $plantNames[1]
  Copy-Item -LiteralPath $pmSrcJson[0].FullName -Destination $j -Force
  Copy-Item -LiteralPath $pmSrcDmp[0].FullName -Destination $d -Force
  Show-Digest $j "planted name $($plantNames[0]) (bytes of $($pmSrcJson[0].Name))"
  Show-Digest $d "planted name $($plantNames[1]) (bytes of $($pmSrcDmp[0].Name))"
  $seedJsonSha = (Get-FileHash -LiteralPath $j -Algorithm SHA256).Hash.ToLower()
  $seedDmpSha  = (Get-FileHash -LiteralPath $d -Algorithm SHA256).Hash.ToLower()
  "  planted-pair digests of record: json $seedJsonSha  dmp $seedDmpSha"
}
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

"=== the five probe-local copies of the Release directory, one per condition ==="
$hashOk = $true
$copyForCond = @{ asis = $copyA; nosaves = $copyB; moresave = $copyD; planted = $copyE; unclean = $copyF }
foreach ($c in $condOrder) {
  $dir = $copyForCond[$c]
  "  --- the copy for condition $c : $dir ---"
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

"=== A1 .. A24: condition asis -- saves tree as shipped, no crash_* file before the run (the control) ==="
$copy = $copyA; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
Set-Location $copy
foreach ($t in $Atags) {
  Set-CfgRenderer 'opengl'
  "  --- starting state for ${t}: the copy as it stands, its saves tree untouched and its own post-mortem taken out by the previous run's block ---"
  Run-One $t 'us' 'selfcheck.txt' 'opengl' $false $true
  ""
}
"  --- end of condition asis: what its copy holds at the end of its loop ---"
Show-CrashFiles 'in the asis copy at the end of the condition'
Show-Saves 'in the asis copy at the end of the condition'
""

"=== B1 .. B24: condition nosaves -- the saves tree taken out of the copy before each run ==="
$copy = $copyB; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
Set-Location $copy
foreach ($t in $Btags) {
  Set-CfgRenderer 'opengl'
  Clear-SavesTree
  Run-One $t 'us' 'selfcheck.txt' 'opengl' $false $true
  ""
}
"  --- end of condition nosaves: what its copy holds at the end of its loop ---"
Show-CrashFiles 'in the nosaves copy at the end of the condition'
Show-Saves 'in the nosaves copy at the end of the condition'
""

"=== D1 .. D24: condition moresave -- the saves tree seeded to 8 files / 65536 B before each run ==="
$copy = $copyD; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
Set-Location $copy
foreach ($t in $Dtags) {
  Set-CfgRenderer 'opengl'
  Clear-SavesTree
  Seed-SavesTree
  Run-One $t 'us' 'selfcheck.txt' 'opengl' $false $true
  ""
}
"  --- end of condition moresave: what its copy holds at the end of its loop ---"
Show-CrashFiles 'in the moresave copy at the end of the condition'
Show-Saves 'in the moresave copy at the end of the condition'
""

"=== E1 .. E24: condition planted -- a stale post-mortem pair already in the copy before each run ==="
$copy = $copyE; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
Set-Location $copy
foreach ($t in $Etags) {
  Set-CfgRenderer 'opengl'
  "  --- starting state for ${t}: the copy's saves tree as shipped, plus the planted pair below re-read from the seed dir ---"
  Plant-PostMortem
  Run-One $t 'us' 'selfcheck.txt' 'opengl' $true $true
  foreach ($n in $plantNames) {
    $p = Join-Path $copy $n
    if (Test-Path -LiteralPath $p) {
      "  removing the planted $n after this run's block, so the next run re-plants from the seed dir"
      Remove-Item -LiteralPath $p -Force
    }
  }
  ""
}
"  --- end of condition planted: what its copy holds at the end of its loop ---"
Show-CrashFiles 'in the planted copy at the end of the condition'
Show-Saves 'in the planted copy at the end of the condition'
""

"=== F1 .. F12: condition unclean -- twelve runs in one copy, nothing taken out between them ==="
$copy = $copyF; $cexe = "$copy\ShadowrunSNESRecomp.exe"; $ccfg = "$copy\config.ini"
Set-Location $copy
foreach ($t in $Ftags) {
  Set-CfgRenderer 'opengl'
  "  --- starting state for ${t}: nothing in this copy has been removed since the previous run of this condition (only last_run_report.json, which is each run's own exit record) ---"
  Run-One $t 'us' 'selfcheck.txt' 'opengl' $false $false
  ""
}
"  --- end of condition unclean: the accumulated set its copy holds, moved out as one harvest now ---"
Show-CrashFiles 'in the unclean copy at the end of the condition'
Show-Saves 'in the unclean copy at the end of the condition'
$hereF = "$arts\F-accum"
if (Test-Path -LiteralPath $hereF) { Remove-Item -LiteralPath $hereF -Recurse -Force }
New-Item -ItemType Directory -Force -Path $hereF | Out-Null
foreach ($it in @(Get-ChildItem -LiteralPath $copy -File | Where-Object { $_.Name -like 'crash_*' })) {
  Move-Item -LiteralPath $it.FullName -Destination $hereF -Force
  $hp = Join-Path $hereF $it.Name
  "  moved out of the unclean copy : {0,-38} {1,9} B  sha256 {2}  leading bytes {3}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $hp -Algorithm SHA256).Hash.ToLower(), (Head-Hex $hp 4)
}
"  post-mortem files in $hereF : $(@(Get-ChildItem -LiteralPath $hereF -File).Count)"
Show-CrashFiles 'in the unclean copy after that harvest'
""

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
$seedAll = @(Get-ChildItem -LiteralPath $seed -Recurse -File -ErrorAction SilentlyContinue)
"  files under the seed dir $seed : $(@($seedAll).Count), $(@($seedAll | Measure-Object -Property Length -Sum).Sum) B"
""

"=== the session and WER state again, after the runs ==="
Show-Session 'after the runs'
Show-WER 'after the runs'
""

"=== cleanup: the five copies go away, shipped tree untouched ==="
Set-Location $probe
foreach ($c in $condOrder) {
  $dir = $copyForCond[$c]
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
function Hv($h, $k) { if ($h.ContainsKey($k)) { "$($h[$k])" } else { '-' } }
foreach ($t in $allTags) {
  "  {0,-4} {1,-9} USA selfcheck.txt opengl windows video + wasapi  exit {2}  SHAPE {3}  minidumps [{4}] B heads [{5}]  crash json [{6}] B  run report {7}  breadcrumbs {8} minidump-written {9}  banner {10} seh {11} fault {12}  writer breadcrumb in output {13}  trail raw/own {14}/{15}  crash files before/after {16}/{17}  saves {18}/{19} B -> {20}/{21} B  wer dirs {22}->{23} shadowrun-named {24}->{25}  window {26} {27}  planted {28}" -f `
    $t, $condOf[$t], $exitCode[$t], $shapeOf[$t], ($dmpLen[$t] -join ', '), ($dmpHead[$t] -join ' '), ($jsonLen[$t] -join ', '), $reachedOf[$t], $bcOf[$t], $bcMdOf[$t], $bannerOf[$t], (Hv $sehAddrOf $t), (Hv $faultOf $t), (Hv $bcPrintOf $t), $trailRaw[$t], $trailOf[$t], $crashBefore[$t], $crashAfter[$t], $savesB[$t], $savesBB[$t], $savesA[$t], $savesAB[$t], $werBOf[$t], $werAOf[$t], $werHitBOf[$t], $werHitAOf[$t], $winOf[$t], $winFlagsOf[$t], (Hv $plantOutcomeOf $t)
}
""

function Cell-Stats([string]$label, [string[]]$tags) {
  $n = $tags.Count
  "  --- $label : $n run(s) ---"
  $codes = @($tags | ForEach-Object { $exitCode[$_] })
  foreach ($c in ($codes | Sort-Object -Unique)) { "    exit $c : $(@($codes | Where-Object { $_ -eq $c }).Count) of $n" }
  foreach ($s in ($tags | ForEach-Object { $shapeOf[$_] } | Sort-Object -Unique)) {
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
  $addrs = @($tags | ForEach-Object { Hv $sehAddrOf $_ } | Where-Object { $_ -ne '-' } | Sort-Object -Unique)
  "    distinct instruction addresses in the banners of this cell: $(@($addrs).Count) ($($addrs -join ' '))"
  $fls = @($tags | ForEach-Object { Hv $faultOf $_ } | Where-Object { $_ -ne '-' } | Sort-Object -Unique)
  "    distinct fault addresses in the banners of this cell: $(@($fls).Count) ($($fls -join ' '))"
  $winRuns = @($tags | Where-Object { $winOf[$_] -eq 'yes' })
  $flagVals = @($tags | ForEach-Object { Hv $winFlagsOf $_ } | Where-Object { $_ -ne '-' } | Sort-Object -Unique)
  "    runs whose tee log has a window created line: $(@($winRuns).Count) of $n ($($winRuns -join ' ')); flags values seen: $($flagVals -join ' ')"
  $werMove = @($tags | Where-Object { $werBOf[$_] -ne $werAOf[$_] })
  $werHitAny = @($tags | Where-Object { $werHitAOf[$_] -gt 0 -or $werHitBOf[$_] -gt 0 })
  "    runs across which the WER report-dir count changed: $(@($werMove).Count) of $n; runs seeing any shadowrun-named report dir: $(@($werHitAny).Count) of $n"
  $pl = @($tags | Where-Object { $plantOutcomeOf.ContainsKey($_) })
  if (@($pl).Count -gt 0) {
    foreach ($o in ($pl | ForEach-Object { $plantOutcomeOf[$_] } | Sort-Object -Unique)) {
      "    planted-pair outcome: $o : $(@($pl | Where-Object { $plantOutcomeOf[$_] -eq $o }).Count) of $n"
    }
  }
  $shapesExit = @()
  foreach ($t in $tags) { $shapesExit += ('{0}/{1}' -f $shapeOf[$t], $exitCode[$t]) }
  foreach ($p in ($shapesExit | Sort-Object -Unique)) { "    shape/exit pair $p : $(@($shapesExit | Where-Object { $_ -eq $p }).Count) of $n" }
  $starts = @($tags | ForEach-Object { 'saves {0} file(s) {1} B, crash {2} file(s)' -f $savesB[$_], $savesBB[$_], $crashBefore[$_] })
  foreach ($q in ($starts | Sort-Object -Unique)) { "    starting state as that run read it: $q : $(@($starts | Where-Object { $_ -eq $q }).Count) of $n" }
}
""
"=== the five conditions, counted ==="
foreach ($c in $condOrder) {
  $lab = '{0} : {1} .. {2}' -f $c, $tagsOfCond[$c][0], $tagsOfCond[$c][-1]
  Cell-Stats $lab $tagsOfCond[$c]
}
""
"=== the five conditions side by side ==="
foreach ($c in $condOrder) {
  $ts = $tagsOfCond[$c]
  $ban = @($ts | Where-Object { $bannerOf[$_] -gt 0 })
  $pm  = @($ts | Where-Object { $crashOf[$_] -gt 0 })
  $rpt = @($ts | Where-Object { $reachedOf[$_] -eq 'yes' })
  $c374 = @($ts | Where-Object { $exitCode[$_] -eq '0xC0000374' })
  $c005 = @($ts | Where-Object { $exitCode[$_] -eq '0xC0000005' })
  $c000 = @($ts | Where-Object { $exitCode[$_] -eq '0x00000000' })
  $oth  = @($ts | Where-Object { @('0xC0000374','0xC0000005','0x00000000') -notcontains $exitCode[$_] })
  "  {0,-9} runs {1,3}   caught a fault (crash banner) {2,3}   left any post-mortem {3,3}   reached the exit reporter {4,3}   0xC0000374 {5,3}   0xC0000005 {6,3}   0x00000000 {7,3}   other {8,3}" -f `
    $c, $ts.Count, @($ban).Count, @($pm).Count, @($rpt).Count, @($c374).Count, @($c005).Count, @($c000).Count, @($oth).Count
}
"  (the control is asis: this round's restatement of the state every run of section 18's forty-run opengl cell started in)"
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
$caughtTxt = @($bAll | ForEach-Object { $condOf[$_] } | Sort-Object | Group-Object | ForEach-Object { "$($_.Name) x$($_.Count)" })
"  which conditions the caught runs fall in: $($caughtTxt -join '; ')"
$plantSame = @($Etags | Where-Object { $plantOutcomeOf[$_] -eq 'byte-identical after the run' })
$plantGone = @($Etags | Where-Object { $plantOutcomeOf[$_] -eq 'gone after the run' })
$plantChg  = @($Etags | Where-Object { $plantOutcomeOf[$_] -eq 'changed by the run' })
"  planted pair after its run: byte-identical $(@($plantSame).Count) of $(@($Etags).Count), gone $(@($plantGone).Count), changed $(@($plantChg).Count)"
$werAny = @($allTags | Where-Object { $werHitAOf[$_] -gt 0 -or $werHitBOf[$_] -gt 0 })
$werMoved = @($allTags | Where-Object { $werBOf[$_] -ne $werAOf[$_] })
"  runs across which a WER report dir named shadowrun was present: $(@($werAny).Count) of $nAll; runs across which the WER dir count changed: $(@($werMoved).Count) of $nAll"
""

# Same ssh-caller caveat as probes 8-17: PowerShell's own process status is not the verdict, so the
# machine-readable line below is what the driver greps for.
"PROBE18 RESULT: complete (runs=$nAll, asis=$(@($Atags).Count), nosaves=$(@($Btags).Count), moresave=$(@($Dtags).Count), planted=$(@($Etags).Count), unclean=$(@($Ftags).Count), banner_runs=$(@($bAll).Count), breadcrumb_runs=$(@($wAll).Count), zero_dump_runs=$(@($zAll).Count), full_dump_runs=$(@($fAll).Count), report_runs=$(@($rAll).Count), artifact_runs=$(@($cAll).Count), dumps=$dumpsN, crashjson=$repN, distinctseh=$(@($uniqAddr).Count), distinctfault=$(@($uniqFault).Count), planted_same=$(@($plantSame).Count), wer_named_runs=$(@($werAny).Count), wer_moved_runs=$(@($werMoved).Count), copyexe=$hashOk, roms=$romOk)"
exit 0
