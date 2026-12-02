# Probe 10 on the Windows host (over SSH): what address does the OS itself
# report for a read fault, for canonical and for NON-canonical addresses?
#
# Evidence windows_native_run.md sections 10 and 11 recorded, for both crashes
# that reached the port's own SEH filter (probe 8 config B, probe 9 config H), a
# read of ExceptionInformation[1] = 0xFFFFFFFFFFFFFFFF.  Section 12 decoded the
# probe-8B minidump (crash_minidump_20261124_092124.dmp) and found the faulting
# instruction: atio6axx.dll + 0x874C23 is "cmpq 0x238(%rdi), %rbp" and the
# captured CONTEXT has rdi = 0x77FC4F005F79AFDF, whose bits 48-63 are 0x77FC
# while bit 47 is 0, i.e. a NON-canonical x64 address, so the effective address
# %rdi+0x238 = 0x77FC4F005F79B217 is NOT 0xFFFFFFFFFFFFFFFF.
#
# So either the -1 in the reports is a literal address that some other path
# touched, or Windows reports 0xFFFFFFFFFFFFFFFF whenever the computed address
# is non-canonical (a #GP, whose faulting address the CPU cannot deliver).  This
# probe decides it on the same machine, without a debugger and without the
# driver: compile tests/winprobe/10_address_canary.cs with the in-box .NET
# Framework C# compiler, then read one byte at each address below, one process
# per address, and print the OS exception record the vectored handler sees.
#
#   canonical addresses   -> expect the address itself in Information[1]
#   NON-canonical ones    -> expect 0xFFFFFFFFFFFFFFFF if the sentinel theory holds
#
# Writes: C:\SR\probe only (canary\canary.cs, canary\canary.exe, logs\P10_canary.log).
# Reads: the staged copy of 10_address_canary.cs, and the .NET Framework
# compiler under %WINDIR%\Microsoft.NET\Framework64.  Nothing else is touched;
# no registry keys, no service, no network.
$ErrorActionPreference = 'Continue'   # child exits are data here: each is checked
$probe = 'C:\SR\probe'
$work  = "$probe\canary"
$logs  = "$probe\logs"
$staged = "$probe\10_address_canary.cs"
$csc   = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

function Show-Digest([string]$p, [string]$what) {
  if (Test-Path -LiteralPath $p) {
    $i = Get-Item -LiteralPath $p
    "  {0,-34} {1,10} B  sha256 {2}" -f $what, $i.Length, (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  } else {
    "  {0,-34} (not present)" -f $what
  }
}
function HexExit([int64]$code) {
  if ($code -lt 0) { $code += 4294967296 }
  '0x{0:X8}' -f $code
}

"=== probe 10: what does the OS report for a read fault at a given address ==="
"started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
"  console session: $((Get-Process -Id $PID).SessionId)   user: $env:USERNAME"
$os = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
"  OS {0} {1} build {2}.{3}" -f $os.ProductName, $os.DisplayVersion, $os.CurrentBuild, $os.UBR
"  64-bit OS: $([System.Environment]::Is64BitOperatingSystem)  64-bit process: $([System.Environment]::Is64BitProcess)"
[void](New-Item -ItemType Directory -Force -Path $work)
[void](New-Item -ItemType Directory -Force -Path $logs)

"`n--- the helper source, as staged by the runner and as copied here ---"
Show-Digest $staged 'staged 10_address_canary.cs'
$cs = Join-Path $work 'canary.cs'
Copy-Item -LiteralPath $staged -Destination $cs -Force
Show-Digest $cs 'copied to work directory'
"`n  compiler:"
Show-Digest $csc 'csc.exe'
"  compiler file version: $((Get-Item -LiteralPath $csc).VersionInfo.FileVersion)"

$exe = Join-Path $work 'canary.exe'
if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force }
"`n--- compiling for x64 ---"
$compile = & $csc /nologo /platform:x64 /optimize- "/out:$exe" $cs 2>&1 | Out-String
$compile.Trim() -split "`r?`n" | ForEach-Object { "  $_" }
"  csc exit: $(HexExit $LASTEXITCODE)"
Show-Digest $exe 'canary.exe'

"`n--- the addresses ---"
#   label / address / why this address
$cases = @(
  @('null',                       '0000000000000000', 'the null page'),
  @('unmapped-low',               '00000000DEADBEEF', 'canonical, far below any mapping'),
  @('crash-rsp',                  '000000AEF1AFD0C0', 'rsp of the probe-8B faulting thread, free in this process'),
  @('canonical-high',             '00007FFD3A3A4C23', 'the probe-8B rip as a data address: canonical, high user half'),
  @('kernel-half',                'FFFF800000000000', 'canonical, kernel half: never mapped in a user process'),
  @('all-ones-minus-16',          'FFFFFFFFFFFFFFF0', 'canonical, top of address space'),
  @('all-ones',                   'FFFFFFFFFFFFFFFF', 'canonical: the literal -1 the two reports show'),
  @('probe8B-rdi',                '77FC4F005F79AFDF', 'rdi in the probe-8B CONTEXT: bits 48-63 0x77FC, bit 47 0'),
  @('probe8B-rdi-plus-238',       '77FC4F005F79B217', 'the exact effective address of the faulting cmpq 0x238(%rdi)'),
  @('high-bits-bit47-clear',      '0000800000000000', 'non-canonical: bit 47 clear but bits 48-63 set')
)
foreach ($c in $cases) {
  $label = $c[0]; $addr = $c[1]; $why = $c[2]
  "`n  case {0}  address 0x{1}  ({2})" -f $label, $addr, $why
  $out = & $exe $addr 2>&1 | Out-String
  $status = HexExit $LASTEXITCODE
  $out.Trim() -split "`r?`n" | ForEach-Object { "  $_" }
  $reported = 'none'
  if ($out -match 'Information\[1\] 0x([0-9A-Fa-f]{16})') { $reported = $matches[1].ToUpper() }
  elseif ($out -match 'read OK') { $reported = 'read-succeeded' }
  "  RESULT label=$label address=$addr exit=$status reported=$reported"
}

"`n=== summary: address as given -> address reported by the OS ==="
foreach ($c in $cases) {
  "  {0,-24} {1}" -f $c[1], $c[2]
}
"`nPROBE10 RESULT: complete ($($cases.Count) cases, helper exit codes and OS records above)"
"finished: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
