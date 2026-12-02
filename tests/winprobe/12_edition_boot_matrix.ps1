# Probe 12 on the Windows host (over SSH): has this Windows build ever BOOTED the other
# two editions it carries, and does the section 8.5 driver crash care which one it is?
#
# Where the evidence stands when this runs (evidence/windows_native_run.md sections 8.3,
# 10, 11, 12):
#  - the exe of record carries three program modules ("edition selection: image 1048576
#    bytes, 3 module(s) registered", section 11's run report), so the German and Swedish
#    digests are compiled in and the digest gate accepts them;
#  - section 8.3 refused an unregistered image and printed all three registered digests,
#    and said the Swedish edition "has still never been booted there";
#  - section 7.5 has one German boot, but it is the tester's own earlier session, with the
#    shipped config and a console session of its own -- not this probe area;
#  - sections 10 and 11 narrowed the SSH-session crash to the real AMD driver on a
#    GPU-backed presenter, and showed `Renderer = software` (kOutputMethod_SDLSoftware)
#    walks straight through it.
# So the open question is narrow and testable: does the Swedish image actually run here,
# and is the crash edition-independent?
#
# Instrument, not frame count: the committed self-check scripts wait on each edition's own
# WRAM tick counter and exit 3 if it never moves, so a run that ends 0 has proven the guest
# is executing rather than merely having survived window creation.  The USA counter is at
# $7E1C92 (tests/scripts/selfcheck.txt); the German and Swedish counters are at $7E1C76,
# measured in tests/scripts/selfcheck-intl.txt (DE 12 at frame 20, SV 11 at frame 20).
# Those three scripts are staged read-only from the repository; their digests are printed
# here so the witness can tie them to the committed files without fetching anything.
#
# Seven runs, all from a probe-local COPY of the Release tree (same method as probe 9):
#   U   USA dump      selfcheck.txt        Renderer = software   known-good control
#   D   Germany dump  selfcheck-intl.txt   Renderer = software   the other translation
#   S   Sweden dump   selfcheck-intl.txt   Renderer = software   the round's question
#   DU  USA dump      boot_dump240.txt     Renderer = software   240-frame cold boot, state dump
#   DD  Germany dump  boot_dump240.txt     Renderer = software   same, German
#   DS  Sweden dump   boot_dump240.txt     Renderer = software   same, Swedish
#   O   Sweden dump   selfcheck-intl.txt   Renderer = opengl     does the driver crash care?
# The DU/DD/DS trio dumps the scene state at a fixed frame so the tick claim can be checked
# OFFLINE, from the WRAM bytes, without the box.
#
# One gotcha this script deliberately does not read: the report's named `wram` cells are
# USA-anchored (GameMode_0100, DP_0080, ...).  For a German or Swedish boot they are the
# wrong addresses, so they are printed for U alone and labelled as such.
#
# Each run's report is deleted from the copy before the run starts.  Absence of a report
# afterwards therefore means "this run never reached its exit reporter", which is what the
# 0xC0000374 exits of section 10 do; leaving the file in place would let the previous run's
# report be read as the crashing run's (measured on the first pass of this probe).
#
# Writes: C:\SR\probe only -- rel-ed (the copy, its config.ini, its saves/, its dumps-e*
# dirs, its crash artifacts if O crashes), logs E*.log and E_boot.log, E?_after.report.json,
# dumps-e*/*.  Read-only: the shipped Release tree, the exe of record, and the three ROM
# copies in C:\SR\dumps.  The shipped config.ini and rom.cfg are digested before and after.
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$rel   = "$root\build-windows-x64"
$exe   = "$rel\Release\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs  = "$probe\logs"
$copy  = "$probe\rel-ed"
$cexe  = "$copy\ShadowrunSNESRecomp.exe"
$ccfg  = "$copy\config.ini"

$roms = [ordered]@{
  us = 'C:\SR\dumps\Shadowrun (USA).sfc';
  de = 'C:\SR\dumps\Shadowrun (Germany).sfc';
  sv = 'C:\SR\dumps\Shadowrun (Sweden).sfc'
}
# From rom_identity.txt / rom_identity.de.txt / rom_identity.sv.txt in this repository.
$wantSha = @{
  us = 'e6bc0a595d5c7c4bc0bbb61ffe35a70288a77eb78544ed74682d489a9e6f07f4';
  de = 'fda5d1cc6e5202ee311e4777eaa8614ed7361a8f77661aad52c7a1a8cf86a17f';
  sv = '4fb9eb8fa4d9c3a0b6c24bac5b0a0b0f079f083f5e6dfa937a161c8f4bcde853'
}
# The USA identity file has no suffix: it predates the other two.
$idFile = @{ us = 'rom_identity.txt'; de = 'rom_identity.de.txt'; sv = 'rom_identity.sv.txt' }
$staged = @('selfcheck.txt', 'selfcheck-intl.txt', 'boot_dump240.txt')

function Show-Digest([string]$p, [string]$what) {
  if (Test-Path -LiteralPath $p) {
    $i = Get-Item -LiteralPath $p
    "  {0,-30} {1,10} B  sha256 {2}" -f $what, $i.Length, (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  } else {
    "  {0,-30} (not present)" -f $what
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
# The run report is the witness, not the piped log: native stderr arrives as
# ErrorRecords and PowerShell re-wraps it at the console width (section 8.3), while the
# breadcrumb ring keeps each line whole.  reason/seh ride along for the crashing run.
function Report-Bc([string]$p) {
  if (-not (Test-Path -LiteralPath $p)) { "    (no run report on disk)" ; return }
  $j = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json
  "    report: reason=$($j.reason) status.frame=$($j.status.frame)"
  if ($j.seh) {
    "    report seh: code=0x{0:X8} address=0x{1:X}" -f $j.seh.code, $j.seh.address
  }
  if ($j.breadcrumbs -and $j.breadcrumbs.events) {
    foreach ($e in $j.breadcrumbs.events) {
      if ($e.msg -match 'config dir anchored|rom loaded|rom resolved|edition selection|SnesInit|renderer initialized|window created|exit:|video totals') {
        "    bc t=$($e.t_ms): $($e.msg)"
      }
    }
  }
}

$exitCode = @{}
function Run-Boot([string]$tag, [string]$romKey, [string]$script, [string]$renderer) {
  "=== run ${tag}: $romKey dump, $script, Renderer=$renderer, windows video + wasapi ==="
  $env:SDL_VIDEODRIVER = 'windows'
  $env:SDL_AUDIODRIVER = 'wasapi'
  $env:SNESRECOMP_DUMP_DIR = "$probe\dumps-$tag"
  # snes_state_dump() opens files in that directory; if the directory is missing every
  # fopen fails and the dump line reads `partial` with nothing written (measured on the
  # first pass of this probe), so the probe makes the directory itself.
  if (Test-Path -LiteralPath $env:SNESRECOMP_DUMP_DIR) { Remove-Item -LiteralPath $env:SNESRECOMP_DUMP_DIR -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $env:SNESRECOMP_DUMP_DIR | Out-Null
  # An absent report must mean "this run never reached its exit reporter", so the previous
  # run's report is deleted first -- otherwise a run that dies at 0xC0000374 leaves its
  # predecessor's report behind and reads as if it had reported.
  if (Test-Path -LiteralPath "$copy\last_run_report.json") { Remove-Item -LiteralPath "$copy\last_run_report.json" -Force }
  & $cexe --no-launcher --rom $roms[$romKey] --script "$probe\$script" *>&1 | Tee-Object "$logs\E$tag.log" | Out-Null
  $ec = [int64]$LASTEXITCODE
  $exitCode[$tag] = HexExit $ec
  "  exit code = $LASTEXITCODE  (as status: $($exitCode[$tag]))"
  if (Test-Path -LiteralPath "$copy\last_run_report.json") {
    Copy-Item -LiteralPath "$copy\last_run_report.json" -Destination "$probe\E${tag}_after.report.json" -Force
    Report-Bc "$probe\E${tag}_after.report.json"
  } else {
    "    (no report in the copy dir)"
  }
  if (($tag -eq 'U' -or $tag -eq 'DU') -and (Test-Path -LiteralPath "$probe\E${tag}_after.report.json")) {
    # USA-anchored cells: meaningful for the USA dump only (see the header).
    $j = Get-Content -LiteralPath "$probe\E${tag}_after.report.json" -Raw | ConvertFrom-Json
    "    wram cells (USA-anchored, USA dump only): GameMode_0100 = $($j.wram.GameMode_0100 -join ',')"
  }
  $dumpDir = "$probe\dumps-$tag"
  $dumpFiles = @(Get-ChildItem -LiteralPath $dumpDir -File -ErrorAction SilentlyContinue)
  if ($dumpFiles.Count -eq 0) {
    "  dump dir $dumpDir is empty: this run wrote no state dump"
  } else {
    foreach ($it in $dumpFiles) {
      "  dump {0,-18} {1,9} B  sha256 {2}" -f $it.Name, $it.Length, (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLower()
    }
  }
  "  last line of the tee log: " + ((Get-Content -LiteralPath "$logs\E$tag.log") | Select-Object -Last 1)
}

"=== probe 12: the three editions this Windows build carries, 2026-11-24 ==="
New-Item -ItemType Directory -Force -Path $logs | Out-Null
# The probe clears its own report copies before the runs: then "no E<tag>_after.report.json"
# in the fetched set means that run wrote no report, rather than an earlier pass leaving
# nothing behind (a stale report was fetched this way on the first pass, from a run that
# had exited 0xC0000374 without reaching its exit reporter).
Remove-Item -Path "$probe\E*_after.report.json" -Force -ErrorAction SilentlyContinue
"host: $env:COMPUTERNAME, PowerShell $($PSVersionTable.PSVersion)"
Show-Digest $exe 'exe of record, before'
Show-Digest "$rel\Release\config.ini" 'shipped config.ini (read-only)'
Show-Digest "$rel\Release\rom.cfg" 'shipped rom.cfg (read-only)'
""

"=== the three ROM copies on the box, digested against the identity files ==="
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
"  can be mistaken for this round's (they are copies; the shipped originals are not touched):"
Get-ChildItem -LiteralPath $copy -File | Where-Object { $_.Name -like 'crash_*' -or $_.Name -eq 'last_run_report.json' } | ForEach-Object {
  "    removing $($_.Name) $($_.Length) B"
  Remove-Item -LiteralPath $_.FullName -Force
}
"  copy config lines:"
Show-Cfg 'copy'
"  saves directories in the copy before any run:"
Get-ChildItem -LiteralPath "$copy\saves" -Directory -ErrorAction SilentlyContinue | ForEach-Object { "    $($_.Name)" }
Set-Location $copy
""

"=== the three self-check runs, Renderer = software ==="
Set-CfgRenderer 'software'
Show-Cfg 'copy'
Run-Boot 'U' 'us' 'selfcheck.txt' 'software'
""
Run-Boot 'D' 'de' 'selfcheck-intl.txt' 'software'
""
Run-Boot 'S' 'sv' 'selfcheck-intl.txt' 'software'
""

"=== the three 240-frame cold boots with a state dump, Renderer = software ==="
Run-Boot 'DU' 'us' 'boot_dump240.txt' 'software'
""
Run-Boot 'DD' 'de' 'boot_dump240.txt' 'software'
""
Run-Boot 'DS' 'sv' 'boot_dump240.txt' 'software'
""

"=== the edition-independence control: Swedish dump, Renderer = opengl ==="
Set-CfgRenderer 'opengl'
Show-Cfg 'copy'
Run-Boot 'O' 'sv' 'selfcheck-intl.txt' 'opengl'
"  post-mortem artifacts in the copy that this run could have written:"
$crashArt = @(Get-ChildItem -LiteralPath $copy -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'crash_*' })
if ($crashArt.Count -eq 0) {
  "    none: nothing matching crash_* exists in the copy after this run"
} else {
  foreach ($it in $crashArt) { "    {0,-34} {1,9} B" -f $it.Name, $it.Length }
}
""

"=== cleanup: the copy goes away, shipped tree untouched ==="
Set-Location $probe
Remove-Item -LiteralPath $copy -Recurse -Force
if (Test-Path -LiteralPath $copy) { "  rel-ed still present (cleanup failed)" } else { "  rel-ed removed" }
Show-Digest "$rel\Release\config.ini" 'shipped config.ini, after'
Show-Digest "$rel\Release\rom.cfg" 'shipped rom.cfg, after'
Show-Digest $exe 'exe of record, after'
"  files in the shipped Release dir after the round: {0}" -f (Get-ChildItem -LiteralPath "$rel\Release" -Recurse -File | Measure-Object).Count
""

"=== the seven runs in one table ==="
"  U   USA      selfcheck.txt       software   exit $($exitCode['U'])"
"  D   Germany  selfcheck-intl.txt  software   exit $($exitCode['D'])"
"  S   Sweden   selfcheck-intl.txt  software   exit $($exitCode['S'])"
"  DU  USA      boot_dump240.txt    software   exit $($exitCode['DU'])"
"  DD  Germany  boot_dump240.txt    software   exit $($exitCode['DD'])"
"  DS  Sweden   boot_dump240.txt    software   exit $($exitCode['DS'])"
"  O   Sweden   selfcheck-intl.txt  opengl     exit $($exitCode['O'])"
# Same ssh-caller caveat as probes 8-11: PowerShell's own process status is not the
# verdict, so the machine-readable line below is what the driver greps for.
"PROBE12 RESULT: complete (U=$($exitCode['U']), D=$($exitCode['D']), S=$($exitCode['S']), DU=$($exitCode['DU']), DD=$($exitCode['DD']), DS=$($exitCode['DS']), O=$($exitCode['O']), copyexe=$hashOk, roms=$romOk)"
exit 0
