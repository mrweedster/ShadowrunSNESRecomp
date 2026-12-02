# Probe 17 on the Windows host (over SSH): sixty-five repeats of three cells in one pass, and for each
# run its own exit status and the SHAPE of the post-mortem that run left.
#
# What sections 15 and 16 leave open, as numbers rather than as samples.  Section 16's pass repeated the
# Renderer=opengl USA cell twelve times and every one of the twelve ended 0xC0000374, so the fork that
# sections 14 and 15 had seen in that cell was recorded zero times in twelve tries - and section 15 saw
# it in three tries.  Section 16 harvested each run's own post-mortem inside its own block, and out of
# its seventeen runs exactly two left anything: N2 left a 277886 B minidump beginning 4d 44 4d 50 plus a
# JSON run report, and R12 left a crash_minidump_* file of 0 B and nothing else.  One sample each.
# Section 17 then read the staged writer's order offline (its section 17.9): it makes the name from a UTC
# stamp, CreateFileA with CREATE_ALWAYS, resolves MiniDumpWriteDump with LoadLibraryA and GetProcAddress,
# calls it, CloseHandle, and only then tests the result - and on failure it deletes the file and returns,
# while on success it records a breadcrumb that names the file.  That order does not account for a created
# file that stays empty and stays on disk, so the question is a rate: how often does this cell leave a
# 0 B dump, how often a written one, how often nothing at all, and does the run whose dump is empty also
# carry the breadcrumb that only the success branch records?
#
# Runs, all from a fresh probe-local copy of the Release tree, all on the real "windows" video driver
# with the real WASAPI client, all against the box's own ROM copies:
#   R1 .. R40   USA dump, selfcheck.txt, Renderer = opengl   (section 11's H, section 14's K1,
#                                                              section 15's U1-U3, section 16's R1-R12)
#   N1 .. N20   USA dump, selfcheck.txt, Renderer key REMOVED (section 10's Auto, section 15's T1-T3,
#                                                              section 16's N1-N3, where its one caught
#                                                              access violation came from)
#   S1 .. S5    USA dump, selfcheck.txt, Renderer = software (section 11's G, section 14's K2,
#                                                              section 15's V1, section 16's S1-S2)
# Sixty-five runs of three cells, one revision, one pass: 40 of the cell that forks, 20 of the cell whose
# one caught fault section 16 recorded, 5 of the control that walks through.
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
#    post-mortem files, and the whole breadcrumb trail from that run's own tee log;
#  - the leading bytes of every post-mortem file this run left, in hex, so an empty file and a written one
#    are distinguished in the box's own words and not only by size;
#  - from that run's own report JSON, when there is one: its reason, its frame count, its seh record and
#    the bases of the OpenGL modules it names, its breadcrumb count, its last breadcrumb, and whether any
#    breadcrumb of that run says "minidump written" - the writer's own success print.
#
# Writes: C:\SR\probe only -- rel-repeat (the copy, its config.ini, its saves/, its crash artifacts
# until each run's block moves them out), p17logs\<tag>.log (per-run tee logs), p17rep\<tag>.report.json
# (report copies), p17crash\<tag>\ (that run's own post-mortem files, harvested inside its own block),
# and this pass's session log C:\SR\probe\p17_session.log, outside p17logs, so the fetched set is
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
$logs  = "$probe\p17logs"
$reps  = "$probe\p17rep"
$arts  = "$probe\p17crash"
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

# The three cells, as arrays: the run loops and every table at the end are built from these same tags.
$Rtags = 1..40 | ForEach-Object { "R$_" }
$Ntags = 1..20 | ForEach-Object { "N$_" }
$Stags = 1..5  | ForEach-Object { "S$_" }
$allTags = @($Rtags + $Ntags + $Stags)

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
$script:lastSavesFiles = 0
$script:lastSavesBytes = 0
function Show-CrashFiles([string]$when) {
  $art = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
  $script:lastCrash = $art.Count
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

$exitCode  = @{}
$trailOf   = @{}
$crashBefore = @{}
$crashAfter  = @{}
$savesB = @{}
$savesBB = @{}
$savesA = @{}
$savesAB = @{}
$crashOf   = @{}
# Per-run shape of the crash capture, collected as each run's block reads it: what minidump files that run
# left and how big and how they begin, whether a JSON post-mortem and a run report came with them, and
# whether that run's own breadcrumb ring holds the writer's success print.
$dmpLen    = @{}
$dmpHead   = @{}
$dmpSha    = @{}
$jsonLen   = @{}
$repOf     = @{}
$bcOf      = @{}
$bcMdOf    = @{}
$reachedOf = @{}
$trailRaw  = @{}
$bannerOf  = @{}
$shapeOf   = @{}
$sehAddrOf = @{}
$sehCodeOf = @{}
$faultOf   = @{}
$bcPrintOf = @{}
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
  # Harvest this run's own post-mortem into its own directory, so no later block can be read as
  # holding it and no block can be reading a file an earlier run left.
  $here = "$arts\$tag"
  if (Test-Path -LiteralPath $here) { Remove-Item -LiteralPath $here -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $here | Out-Null
  $dmpLen[$tag] = @(); $dmpHead[$tag] = @(); $dmpSha[$tag] = @(); $jsonLen[$tag] = @()
  $moved = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
  foreach ($it in $moved) {
    Move-Item -LiteralPath $it.FullName -Destination $here -Force
    $hp = Join-Path $here $it.Name
    "  harvested for $tag : {0,-34} {1,9} B  sha256 {2}  leading bytes {3}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $hp -Algorithm SHA256).Hash.ToLower(), (Head-Hex $hp 4)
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
  "  last raw line of the tee log: " + (($raw | Select-Object -Last 1) -replace '^\s+','')
  # The port's own crash banner, read out of this run's tee log: what the SEH filter said the fault was,
  # and whether the writer's success line appeared at all in this run's own output.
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
  if ($banner.Count -eq 0) {
    "  --- this run's tee log holds no SEH CRASH banner and no writer breadcrumb ---"
  } else {
    "  --- the crash banner lines in this run's tee log: $($banner.Count) ---"
    foreach ($b in $banner) { "    $b" }
  }
  $bannerOf[$tag] = $banner.Count
  "  crash_* in the copy before this run: $($crashBefore[$tag]) file(s);  after: $($crashAfter[$tag]) file(s)"
  "  saves before this run: $($savesB[$tag]) file(s) $($savesBB[$tag]) B;  after: $($savesA[$tag]) file(s) $($savesAB[$tag]) B"
  $shape = 'nothing'
  if ($dmpLen[$tag].Count -gt 0 -and $jsonLen[$tag].Count -gt 0) { $shape = 'dump + report' }
  elseif ($dmpLen[$tag].Count -gt 0) { $shape = 'dump only' }
  elseif ($jsonLen[$tag].Count -gt 0) { $shape = 'report only' }
  $shapeOf[$tag] = $shape
  $bcPrintTxt = if ($bcPrintOf.ContainsKey($tag)) { $bcPrintOf[$tag] } else { 'none' }
  "  SHAPE of $tag : exit $($exitCode[$tag])  banner lines $($bannerOf[$tag])  minidump(s) [$($dmpLen[$tag] -join ', ')] B, heads [$($dmpHead[$tag] -join ' ')]  crash_report json [$($jsonLen[$tag] -join ', ')] B  run report on disk $($reachedOf[$tag])  breadcrumbs in report $($bcOf[$tag])  minidump-written breadcrumbs in report $($bcMdOf[$tag])  writer breadcrumb printed in output: $bcPrintTxt  SHAPE $shape"
}

"=== probe 17: three cells sixty-five times in one pass, and the shape of each run's own crash capture, 2026-11-25 ==="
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

"=== R1 .. R40: Renderer = opengl, the cell sections 14 and 15 forked in and section 16 repeated twelve times ==="
foreach ($t in $Rtags) {
  Set-CfgRenderer 'opengl'
  Run-One $t 'us' 'selfcheck.txt' 'opengl'
  ""
}

"=== N1 .. N20: the [Graphics] Renderer key taken out of the copy (section 10's Auto, section 16's one caught fault) ==="
foreach ($t in $Ntags) {
  Clear-CfgRenderer
  Run-One $t 'us' 'selfcheck.txt' ''
  ""
}

"=== S1 .. S5: Renderer = software, the control that walks through ==="
foreach ($t in $Stags) {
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
"=== the post-mortem directories this pass made, one per run (a run that left nothing has an empty directory) ==="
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

"=== the sixty-five runs in one table ==="
function Hv($h, $k) { if ($h.ContainsKey($k)) { "$($h[$k])" } else { '-' } }
foreach ($t in $allTags) {
  $cell = 'opengl  '
  if ($Ntags -contains $t) { $cell = '(absent)' } elseif ($Stags -contains $t) { $cell = 'software' }
  "  {0,-4} USA selfcheck.txt {1} windows video + wasapi  exit {2}  SHAPE {3}  minidumps [{4}] B heads [{5}]  crash json [{6}] B  run report {7}  breadcrumbs {8} minidump-written {9}  banner {10} seh {11} fault {12}  writer breadcrumb in output {13}  trail raw/own {14}/{15}  crash files before/after {16}/{17}  saves {18}/{19} B -> {20}/{21} B" -f `
    $t, $cell, $exitCode[$t], $shapeOf[$t], ($dmpLen[$t] -join ', '), ($dmpHead[$t] -join ' '), ($jsonLen[$t] -join ', '), $reachedOf[$t], $bcOf[$t], $bcMdOf[$t], $bannerOf[$t], (Hv $sehAddrOf $t), (Hv $faultOf $t), (Hv $bcPrintOf $t), $trailRaw[$t], $trailOf[$t], $crashBefore[$t], $crashAfter[$t], $savesB[$t], $savesBB[$t], $savesA[$t], $savesAB[$t]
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
  $zeroNoPrint = @($tags | Where-Object { @($dmpLen[$_] | Where-Object { $_ -eq 0 }).Count -gt 0 -and -not $bcPrintOf.ContainsKey($_) })
  $zeroWithPrint = @($tags | Where-Object { @($dmpLen[$_] | Where-Object { $_ -eq 0 }).Count -gt 0 -and $bcPrintOf.ContainsKey($_) })
  "    a 0 B minidump and no writer breadcrumb: $(@($zeroNoPrint).Count) of $n ($($zeroNoPrint -join ' '))"
  "    a 0 B minidump and a writer breadcrumb: $(@($zeroWithPrint).Count) of $n ($($zeroWithPrint -join ' '))"
  $rep = @($tags | Where-Object { $reachedOf[$_] -eq 'yes' })
  "    runs that reached their exit reporter (last_run_report.json present in the copy): $(@($rep).Count) of $n"
  $crashed = @($tags | Where-Object { $crashOf[$_] -gt 0 })
  "    runs that left any post-mortem file: $(@($crashed).Count) of $n ($($crashed -join ' '))"
  $addrs = @($tags | ForEach-Object { Hv $sehAddrOf $_ } | Where-Object { $_ -ne '-' } | Sort-Object -Unique)
  "    distinct instruction addresses in the banners of this cell: $(@($addrs).Count) ($($addrs -join ' '))"
  $fls = @($tags | ForEach-Object { Hv $faultOf $_ } | Where-Object { $_ -ne '-' } | Sort-Object -Unique)
  "    distinct fault addresses in the banners of this cell: $(@($fls).Count) ($($fls -join ' '))"
  $flagVals = @()
  $winRuns = @()
  foreach ($t in $tags) {
    $ln = @(Get-Content -LiteralPath "$logs\$t.log" -ErrorAction SilentlyContinue | Where-Object { $_ -match 'window created' })
    if ($ln.Count -gt 0) {
      $winRuns += $t
      foreach ($l in $ln) { if ($l -match 'flags=(0x[0-9a-fA-F]+)') { $flagVals += $matches[1] } }
    }
  }
  "    runs whose tee log has a window created line: $(@($winRuns).Count) of $n; flags values seen: $((@($flagVals | Sort-Object -Unique)) -join ' ')"
  $shapesExit = @()
  foreach ($t in $tags) { $shapesExit += ('{0}/{1}' -f $shapeOf[$t], $exitCode[$t]) }
  foreach ($p in ($shapesExit | Sort-Object -Unique)) { "    shape/exit pair $p : $(@($shapesExit | Where-Object { $_ -eq $p }).Count) of $n" }
}
""
"=== the three cells, counted ==="
Cell-Stats 'R1 .. R40, Renderer = opengl' $Rtags
Cell-Stats 'N1 .. N20, Renderer key absent' $Ntags
Cell-Stats 'S1 .. S5, Renderer = software' $Stags
""
"=== all sixty-five runs together ==="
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
""

# Same ssh-caller caveat as probes 8-16: PowerShell's own process status is not the verdict, so the
# machine-readable line below is what the driver greps for.
"PROBE17 RESULT: complete (runs=$nAll, opengl=$(@($Rtags).Count), nokey=$(@($Ntags).Count), software=$(@($Stags).Count), banner_runs=$(@($bAll).Count), breadcrumb_runs=$(@($wAll).Count), zero_dump_runs=$(@($zAll).Count), full_dump_runs=$(@($fAll).Count), report_runs=$(@($rAll).Count), artifact_runs=$(@($cAll).Count), dumps=$dumpsN, crashjson=$repN, distinctseh=$(@($uniqAddr).Count), distinctfault=$(@($uniqFault).Count), copyexe=$hashOk, roms=$romOk)"
exit 0
