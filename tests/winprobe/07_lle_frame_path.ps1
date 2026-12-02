# Probe 7: the LLE-composed frame path on Windows.
#
# Every Windows run in this repository says "frame service: implementation=HLE",
# which is the pin's Windows-x64 default (runner/runner.cmake).  This probe builds
# the same tree a second time with SNESRECOMP_FRAME_IMPL=LLE and runs that exe on
# the same dump with the same script, so the difference is a measured one.
#
# It does NOT touch build-windows-x64\Release, its config, its saves, or the exe of
# record: the second build goes to C:\SR\shadowrun\build-windows-x64-lle, which did
# not exist before this probe.  The two build directories are compared cache entry
# by cache entry, and the only intended difference is the frame implementation.
#
# Run from an elevated session to read the build dirs; writes only under
# C:\SR\shadowrun\build-windows-x64-lle and C:\SR\probe.
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$ref   = "$root\build-windows-x64"
$bin   = "$root\build-windows-x64-lle"
$cmake = 'C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
$refExe = "$ref\Release\ShadowrunSNESRecomp.exe"
$lleExe = "$bin\Release\ShadowrunSNESRecomp.exe"
$rom   = 'C:\SR\dumps\Shadowrun (USA).sfc'
$script = "$root\tests\scripts\selfcheck.txt"
$probe = 'C:\SR\probe'

function Show-Digest([string]$p, [string]$what) {
  if (Test-Path -LiteralPath $p) {
    $i = Get-Item -LiteralPath $p
    "  {0,-28} {1,10} B  sha256 {2}" -f $what, $i.Length, (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  } else {
    "  {0,-28} (not present)" -f $what
  }
}

"=== probe 7: an LLE-composed frame on Windows, 2026-11-24 ==="
"host: $env:COMPUTERNAME, PowerShell $($PSVersionTable.PSVersion)"
"cmake: $((& $cmake --version)[0])"
"the shipped build dir and the exe of record are read only; nothing below writes to them"
Show-Digest $refExe 'exe of record, before'
Show-Digest $rom 'ROM (USA dump)'
""

if (-not (Test-Path -LiteralPath $bin)) {
  "  (this is a fresh build directory; SDL3 is fetched into it exactly as the shipped"
  "   build fetched it -- same SNESRECOMP_SDL3_FETCH_VERSION and _SHA256 -- so the"
  "   configure option lists are identical but for the frame implementation)"
}
"=== configure: every SNESRECOMP_* cache entry of the shipped build, except the frame impl ==="
"  (read out of $ref\CMakeCache.txt, so this is the shipped build's own option set, not a guess)"
$opts = New-Object System.Collections.Generic.List[string]
foreach ($line in Get-Content -LiteralPath "$ref\CMakeCache.txt") {
  if ($line -match '^(SNESRECOMP_[A-Z0-9_]+):(STRING|BOOL|PATH)=(.*)$') {
    $name = $Matches[1]; $val = $Matches[3]
    if ($name -eq 'SNESRECOMP_FRAME_IMPL') { continue }
    $opts.Add("-D$name=$val")
  }
}
$opts.Add('-DSNESRECOMP_FRAME_IMPL=LLE')
foreach ($o in $opts) { "  $o" }
""
& $cmake -S $root -B $bin -G 'Visual Studio 17 2022' -A x64 @opts
"configure exit code = $LASTEXITCODE"
if ($LASTEXITCODE -ne 0) { "PROBE7 RESULT: configure failed"; exit 1 }
""

"=== build: Release ==="
$t0 = Get-Date
& $cmake --build $bin --config Release --parallel 8
$buildExit = $LASTEXITCODE
$t1 = Get-Date
"build exit code = $buildExit"
"build wall clock = {0:N1} s" -f ($t1 - $t0).TotalSeconds
if ($buildExit -ne 0) { "PROBE7 RESULT: build failed"; exit 1 }
""

"=== what was built ==="
Show-Digest $refExe 'shipped exe (untouched)'
Show-Digest $lleExe 'LLE build exe'
""

"=== the two caches, SNESRECOMP_* entry by entry ==="
function Cache-Of([string]$p) {
  $h = @{}
  foreach ($line in Get-Content -LiteralPath $p) {
    if ($line -match '^(SNESRECOMP_[A-Z0-9_]+):(STRING|BOOL|PATH)=(.*)$') { $h[$Matches[1]] = $Matches[3] }
  }
  return $h
}
$cacheRef = Cache-Of "$ref\CMakeCache.txt"
$cacheLle = Cache-Of "$bin\CMakeCache.txt"
$names = @($cacheRef.Keys) + @($cacheLle.Keys) | Sort-Object -Unique
$differ = 0
foreach ($n in $names) {
  $a = $cacheRef[$n]; $b = $cacheLle[$n]
  if ("$a" -eq "$b") {
    "  same     {0} = {1}" -f $n, $a
  } else {
    "  DIFFERS  {0}: shipped '{1}' -> lle '{2}'" -f $n, $a, $b
    $differ = $differ + 1
  }
}
"  entries that differ: $differ"
""

"=== the configure log's own frame line, both builds ==="
"  shipped build, from the package's own win_configure log and this cache: SNESRECOMP_FRAME_IMPL=$($cacheRef['SNESRECOMP_FRAME_IMPL'])"
"  LLE build,     from this run's cache:                            SNESRECOMP_FRAME_IMPL=$($cacheLle['SNESRECOMP_FRAME_IMPL'])"
""

$env:SDL_VIDEODRIVER = 'dummy'
$env:SDL_AUDIODRIVER = 'dummy'
Set-Location -LiteralPath "$bin\Release"

$runFails = 0
foreach ($pass in 1, 2) {
  "=== run $pass of 2: LLE build, selfcheck, dummy drivers ==="
  "  $lleExe --no-launcher --rom `"$rom`" --script `"$script`""
  $s0 = Get-Date
  & $lleExe --no-launcher --rom $rom --script $script
  $runExit = $LASTEXITCODE
  if ($runExit -ne 0) { $runFails = $runFails + 1 }
  $s1 = Get-Date
  "  exit code = $runExit"
  "  wall clock = {0:N2} s" -f ($s1 - $s0).TotalSeconds
  if (Test-Path -LiteralPath "$bin\Release\last_run_report.json") {
    $rep = Get-Content -LiteralPath "$bin\Release\last_run_report.json" -Raw | ConvertFrom-Json
    $sehText = if ($null -eq $rep.seh) { 'None' } else { $rep.seh | ConvertTo-Json -Compress }
    "  report timestamp: $($rep.timestamp)"
    "  report: reason=$($rep.reason) status.frame=$($rep.status.frame) seh=$sehText"
    "  report: aot_cycle_pct=$($rep.execution_share.aot_cycle_pct) interp_cycle_pct=$($rep.execution_share.interp_cycle_pct)"
    $dst = "$probe\lle-run$pass.report.json"
    Copy-Item -LiteralPath "$bin\Release\last_run_report.json" -Destination $dst -Force
    "  copied to $dst (its own timestamp is above, so a leftover cannot pass as this run's)"
  } else {
    "  NO REPORT WRITTEN - the run did not reach its atexit report"
  }
  ""
}

"=== the exe of record, after: the second build must not have moved it ==="
Show-Digest $refExe 'exe of record, after'
""
"=== what this probe left behind ==="
$sz = (Get-ChildItem -LiteralPath $bin -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
"  $($bin)  {0:N1} MB, created by this probe (delete it to reclaim; it is not used by the shipped exe)" -f ($sz / 1MB)
# The ssh caller cannot use this process's exit status: PowerShell reports 1 for a
# successful child that wrote anything to stderr (the port's own host_report line does,
# and the caller's wrapper re-wraps that as a NativeCommandError), so a per-step exit
# code is recorded above and the last line is the machine-readable verdict the driver
# and the witness read.  Each failure path exits at the point it happens, without it.
"PROBE7 RESULT: complete (configure 0, build 0, {0} of 2 runs exited 0)" -f (2 - $runFails)
if ($runFails -ne 0) { exit 1 }
exit 0
