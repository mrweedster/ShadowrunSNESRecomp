# Probe 9 on the Windows host (over SSH): does the SSH-session crash belong to the
# OpenGL output path, measured WITHOUT touching the exe of record.
#
# Probe 8 (same day, evidence/windows_native_run.md section 10) established two things:
#  - the crash needs the SDL windows VIDEO driver: windows-video variants die with
#    0xC0000374 after "window created", dummy-video variants boot clean, audio driver
#    irrelevant;
#  - no post-mortem is reachable from outside the process: heap failures never pass
#    through SEH (so the framework's own seh_handler, framework host_main.c:2482,
#    pinned 773285b8, never runs for them), and the framework's
#    SetUnhandledExceptionFilter/SetErrorMode(SEM_NOGPFAULTERRORBOX) at host_main.c
#    3320/3324 suppress WER for the process -- no event, no LocalDumps, no
#    SilentProcessExit dump -- so WER plumbing is a dead end for this binary.
#
# The framework's config knows a different output presenter: [Graphics] Renderer =
# software selects kOutputMethod_SDLSoftware (host_main.c RendererApply, ~673), which
# skips the OpenGL window context entirely.  Probe 9 therefore copies the whole
# Release directory into the probe area, edits ONE line of the copy's config.ini
# (insert Renderer = ... under [Graphics]), and runs the COPIED executable -- whose
# sha256 must equal the exe of record, checked both directions -- in two variants:
#   H  Renderer = opengl     control: the copy must crash like probe 8's variant A;
#   G  Renderer = software   the test: if the crash belongs to the GL presenter, the
#                            software presenter boots.
# If G still crashes too, the fault is somewhere else in the windows-video path after
# window creation, and the GL presenter is only a bystander.
#
# Writes: C:\SR\probe only (probe\rel-soft, its config.ini, logs O{H,G}.log, reports
# O?_after.report.json, script_oi??.txt, dumps-oi?? dirs).  The shipped Release
# directory is read but never written; its config.ini is digested but not modified.
# No registry keys this time -- probe 8 showed WER would not help.
$ErrorActionPreference = 'Continue'   # native stderr is data here: exits are checked
$root  = 'C:\SR\shadowrun'
$rel   = "$root\build-windows-x64"
$exe   = "$rel\Release\ShadowrunSNESRecomp.exe"
$probe = 'C:\SR\probe'
$logs  = "$probe\logs"
$us    = 'C:\SR\dumps\Shadowrun (USA).sfc'
$copy  = "$probe\rel-soft"
$cexe  = "$copy\ShadowrunSNESRecomp.exe"
$ccfg  = "$copy\config.ini"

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
# One line under [Graphics] in the copy's config.ini: insert, or rewrite if present.
function Set-CfgRenderer([string]$id) {
  $text = Get-Content -Raw -LiteralPath $ccfg
  if ($text -match '(?m)^Renderer[ \t]*=') {
    $text = $text -replace '(?m)^([ \t]*)Renderer[ \t]*=.*$', "`$1Renderer = $id"
  } else {
    $text = $text -replace '(?m)^(\[Graphics\][ \t]*\r?\n)', "`$1Renderer = $id`r`n"
  }
  Set-Content -LiteralPath $ccfg -Value $text -NoNewline
}
function Show-CfgRenderer() {
  Select-String -LiteralPath $ccfg -Pattern '^\[Graphics\]|^\s*Renderer\s*=' | ForEach-Object { "    line $($_.LineNumber): $($_.Line)" }
}

$exitCode = @{}
function Run-Variant([string]$tag, [string]$video, [string]$audio) {
  "=== variant ${tag}: $cexe, SDL_VIDEODRIVER=$video SDL_AUDIODRIVER=$audio ==="
  $env:SDL_VIDEODRIVER = $video
  $env:SDL_AUDIODRIVER = $audio
  $env:SNESRECOMP_DUMP_DIR = "$probe\dumps-oi$tag"
  Set-Content -LiteralPath "$probe\script_oi$tag.txt" -Value "dump oi$tag`nquit"
  & $cexe --no-launcher --rom $us --script "$probe\script_oi$tag.txt" *>&1 | Tee-Object "$logs\O$tag.log" | Out-Null
  $ec = [int64]$LASTEXITCODE
  $exitCode[$tag] = HexExit $ec
  "  exit code = $LASTEXITCODE  (as status: $($exitCode[$tag]))"
  Select-String -LiteralPath "$logs\O$tag.log" -Pattern 'renderer|SDL init ok|window created|audio device|script f=|exit:|entering main loop' | ForEach-Object { "    log: " + $_.Line }
  "  shipped report timestamp (the copy anchors its own reports): " + (Report-Stamp)
  if (Test-Path -LiteralPath "$copy\last_run_report.json") {
    Copy-Item -LiteralPath "$copy\last_run_report.json" -Destination "$probe\O${tag}_after.report.json" -Force
    "  copy report timestamp: " + ((Get-Content -LiteralPath "$probe\O${tag}_after.report.json" -Raw | ConvertFrom-Json).timestamp)
  } else {
    "  (no report in the copy dir -- the run did not reach its exit reporter)"
  }
}

"=== probe 9: OpenGL vs software output for the section 8.5 crash, 2026-11-24 ==="
"host: $env:COMPUTERNAME, PowerShell $($PSVersionTable.PSVersion)"
Show-Digest $exe 'exe of record, before'
Show-Digest "$rel\Release\config.ini" 'shipped config.ini (read-only)'
"  shipped config [Graphics]/Renderer lines:"
Select-String -LiteralPath "$rel\Release\config.ini" -Pattern '^\[Graphics\]|^\s*Renderer\s*=' | ForEach-Object { "    line $($_.LineNumber): $($_.Line)" }
"  the shipped report timestamp now: " + (Report-Stamp)
""

"=== the probe-local copy of the Release directory (config edited, bytes identical) ==="
if (Test-Path -LiteralPath $copy) { Remove-Item -LiteralPath $copy -Recurse -Force }
Copy-Item -LiteralPath "$rel\Release" -Destination $copy -Recurse -Force
Show-Digest $cexe 'copied exe (must match record)'
$hashOk = (Get-FileHash -LiteralPath $cexe -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
"  copied exe equals exe of record: $hashOk"
if (Test-Path -LiteralPath "$copy\last_run_report.json") {
  Copy-Item -LiteralPath "$copy\last_run_report.json" -Destination "$probe\O0_before.report.json" -Force
}
""

"=== variant H first: Renderer = opengl (control; expect A's 0xC0000374) ==="
Set-CfgRenderer 'opengl'
"  config lines now:"
Show-CfgRenderer
Run-Variant 'H' 'windows' 'wasapi'
""

"=== variant G then: Renderer = software (kOutputMethod_SDLSoftware) ==="
Set-CfgRenderer 'software'
"  config lines now:"
Show-CfgRenderer
Run-Variant 'G' 'windows' 'wasapi'
""

"=== cleanup: the copy goes away, shipped tree untouched ==="
Remove-Item -LiteralPath $copy -Recurse -Force
if (Test-Path -LiteralPath $copy) { "  rel-soft still present (cleanup failed)" } else { "  rel-soft removed" }
Show-Digest "$rel\Release\config.ini" 'shipped config.ini, after'
Show-Digest $exe 'exe of record, after'
""

"=== the pair in one table ==="
"  H  copy, Renderer=opengl,   windows video + wasapi   exit $($exitCode['H'])"
"  G  copy, Renderer=software, windows video + wasapi   exit $($exitCode['G'])"
# Same ssh-caller caveat as probe 8: PowerShell's process status is not the verdict
# (a child writing stderr makes it 1), so the machine-readable verdict is the last
# line; the copied-exe-equals-record flag rides along in it.
"PROBE9 RESULT: complete (H=$($exitCode['H']), G=$($exitCode['G']), copyexe=$hashOk)"
exit 0
