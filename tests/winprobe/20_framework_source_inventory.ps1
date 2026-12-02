# Probe 20 - what the box's own framework checkout and build trees hold, read-only, and the exact
# bytes this document reads when it names a framework source file.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File C:\SR\probe\20_framework_source_inventory.ps1
#
# Sections 10 through 19 read framework source lines out of copies that probe 16 fetched, and said so.
# This round puts those copies on a footing the document can stand on: it prints the size, the line
# count and the SHA-256 of every source file the round reads, then writes a copy of each under
# C:\SR\probe\p20src so the driver can fetch back the very bytes whose digest was printed.  That makes
# one claim testable offline: a source line quoted in this document came from a file whose digest is
# in this log, and the file the witness reads is those bytes.
#
# The round also answers four questions that were only ever open because nothing had asked them in a
# witnessed way:
#   - the shipped config.ini has no plain Renderer key (section 12 printed that fact); what is the
#     default that key-less state selects, and does the framework checkout on this box still carry the
#     code that decides it?  (staged here, read offline)
#   - what are the two build trees on the box, what was each configured with, and did either ever
#     produce a .pdb, which is what sections 5 and 15 kept looking for and never found?  This round
#     enumerates .pdb, .ilk and .exp files under both trees and prints each tree's linker settings out
#     of its own project files, so the absence is an inventory result and not a search that gave up.
#   - what did build-windows-x64-lle produce, and is its executable the same bytes as the shipped one?
#   - what does the port's checkout hold for the mods question (every trail in sections 6 through 20
#     printed mods: unavailable: and nothing since has said why)?
#
# Read-only everywhere it should be: the shipped Release tree, its config.ini, keybinds.ini and
# rom.cfg, the shipped saves, the ROM copies in C:\SR\dumps, the two build trees, both checkouts, the
# WER directories and the registry are only ever opened for reading, hashing and Select-String.
# Writes go under C:\SR\probe only: p20src (the staged source copies), p20out (this round's records).
# Nothing here compiles anything - a build under C:\SR\probe is section 9's precedent, and this round
# has no need of one.
#
# No debugger, no third-party tool: Get-ChildItem, Get-FileHash, Get-Content, Select-String and
# Measure-Object.

$ErrorActionPreference = 'Continue'
$probe = 'C:\SR\probe'
$src   = "$probe\p20src"
$out   = "$probe\p20out"
$port  = 'C:\SR\shadowrun'
$fw    = 'C:\SR\shadowrun\snesrecomp'
$rel   = "$port\build-windows-x64\Release"
$relExe = "$rel\ShadowrunSNESRecomp.exe"
$trees = @('C:\SR\shadowrun\build-windows-x64', 'C:\SR\shadowrun\build-windows-x64-lle')
$p19   = "$probe\p19crash"
$p19pe = "$probe\p19pe"

# Everything this round stages, as a closed set of directories and file names decided before the run:
# the framework checkout's whole runner/src tree (the code that decides what a presenter is, what the
# mods message means, and what the shipped config defaults to when a key is absent), the build glue at
# runner/, and five named files from the port checkout.  A file on the named list that is not there is
# reported as absent, so "the framework on this box does not have that path" is a witnessed result too.
$recurDirs = @(
  @{ root = $fw;   label = 'framework'; rel = 'runner\src'; recurse = $true  },
  @{ root = $fw;   label = 'framework'; rel = 'runner';     recurse = $false },
  @{ root = $port; label = 'port';      rel = '';           recurse = $false },
  @{ root = $port; label = 'port';      rel = 'src';        recurse = $false }
)
$namedFiles = @(
  @{ root = $port; label = 'port'; rel = 'CMakeLists.txt' },
  @{ root = $port; label = 'port'; rel = 'CMakePresets.json' },
  @{ root = $port; label = 'port'; rel = 'framework_pins.txt' },
  @{ root = $port; label = 'port'; rel = 'BUILDING.md' },
  @{ root = $port; label = 'port'; rel = 'VERSION' }
)
# Every file this branch's five framework patch files names as a target, taken from their +++ lines.  The
# set is written out here rather than derived on the box, so the round states in advance what it will
# stage, and a target that is not on the box is reported as absent instead of quietly skipped.  Staging
# them under the same framework label means a file the recursive set already staged lands at the same
# path, and the coverage line says which set covers it.
$patchTargets = @(
  'recompiler/snes65816.py',
  'recompiler/v2/decoder.py',
  'recompiler/v2/emit_function.py',
  'recompiler/v2/program_emit.py',
  'runner/runner.cmake',
  'runner/src/cpu_plain_rom_read.h',
  'runner/src/cpu_state.c',
  'runner/src/desktop/host_main.c',
  'runner/src/desktop/host_main.h',
  'runner/src/desktop/sdl_compat.h',
  'runner/src/keybinds.c',
  'runner/src/program_module.h',
  'runner/src/snes/interp_bridge.c',
  'runner/src/snes/joypad.c',
  'tests/test_program_module_emit.py',
  'tests/v2/test_folded_branch_cycles.py'
)

function ShaOfFile($p) {
  if (-not (Test-Path -LiteralPath $p)) { return '(no such file)' }
  (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
}
function LineCount($p) {
  if (-not (Test-Path -LiteralPath $p)) { return -1 }
  @(Get-Content -LiteralPath $p).Count
}
function BytesOf($p) {
  if (-not (Test-Path -LiteralPath $p)) { return -1 }
  (Get-Item -LiteralPath $p).Length
}
# Stage a copy of one file under $src, keeping its path below the checkout it came from, and hand back
# one line naming both sides of the copy.  It returns nothing at all when the file is not there, so the
# caller can say so.
function StageFile($rootDir, $label, $relPath) {
  $from = Join-Path $rootDir $relPath
  if (-not (Test-Path -LiteralPath $from)) { return $null }
  $to = Join-Path (Join-Path $src $label) $relPath
  $toDir = Split-Path -Parent $to
  if (-not (Test-Path -LiteralPath $toDir)) { New-Item -ItemType Directory -Force -Path $toDir | Out-Null }
  Copy-Item -LiteralPath $from -Destination $to -Force
  $srcSha = ShaOfFile $from
  $dstSha = ShaOfFile $to
  $agree = if ($srcSha -eq $dstSha) { 'staged-copy agrees' } else { 'STAGED COPY DIFFERS' }
  return ("  {0,-56} {1,9} B  lines {2,6}  {3}  {4}" -f $relPath, (BytesOf $from), (LineCount $from), $srcSha, $agree)
}

"=== 0. the box, and what this round does not touch ==="
"computer name            : $env:COMPUTERNAME"
"OS build                 : $((Get-CimInstance Win32_OperatingSystem).Version)  service pack $((Get-CimInstance Win32_OperatingSystem).ServicePackMajorVersion)"
"PowerShell               : $($PSVersionTable.PSVersion.ToString())"
"this probe script        : $((Get-Item -LiteralPath $PSCommandPath).Length) B  sha256 $(ShaOfFile $PSCommandPath)"
"shipped exe of record    : $(BytesOf $relExe) B  sha256 $(ShaOfFile $relExe)"
"written by this round    : $src, $out"
"read-only                : $port, $fw, $rel, the two build trees, $p19, $p19pe, C:\SR\dumps, the WER directories, the registry"
''

New-Item -ItemType Directory -Force -Path $out | Out-Null
New-Item -ItemType Directory -Force -Path $src | Out-Null

"=== 1. the two checkouts on the box: what they hold, and whether either carries version control ==="
# framework_pins.txt in the port checkout names a commit for the framework; if the framework checkout
# has no .git directory, no command run on this box can say the tree is that commit.  That is what this
# block settles, and it is why every source claim in this document is carried by a digest instead.
foreach ($d in @($port, $fw)) {
  "  --- $d ---"
  "  .git present                     : $(Test-Path -LiteralPath (Join-Path $d '.git'))"
  $all = @(Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue |
           Where-Object { $_.FullName -notmatch '\\build-windows-x64' })
  $sum = (@($all) | Measure-Object -Property Length -Sum).Sum
  "  files outside the build trees    : $($all.Count)  bytes $sum"
  $all | Group-Object Extension | Sort-Object { -((@($_.Group) | Measure-Object -Property Length -Sum).Sum) } |
    Select-Object -First 12 | ForEach-Object {
      '  {0,-10} n={1,-6} bytes={2}' -f $_.Name, @($_.Group).Count, ((@($_.Group) | Measure-Object -Property Length -Sum).Sum)
    }
  '  --- top-level entries ---'
  Get-ChildItem -LiteralPath $d -Force | ForEach-Object {
    '  {0,-10} {1,10} {2}' -f $_.Mode, $_.Length, $_.Name
  }
  ''
}
# Sections 5 and 15 looked for a .pdb beside the shipped executable and never found one, and the
# extension tally above counts eight .pdb files in each checkout somewhere else.  This block names
# where they are, with the digest of each one, and does the same for every executable outside the
# build trees: if any of those executables is the shipped bytes, that is the fact to know, and if
# none of them is, then the only copy of the exe of record on this box is the one in the shipped
# Release tree.  The two build trees are excluded here because section 3 enumerates those.
'  --- every .pdb / .ilk / .exp / .lib / .exe outside the build trees, in either checkout ---'
foreach ($d in @($port, $fw)) {
  $hits = @(Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '\\build-windows-x64' -and
                           $_.Extension -in @('.pdb', '.ilk', '.exp', '.lib', '.exe') })
  "  --- $d : files $($hits.Count)  bytes $([int]((@($hits) | Measure-Object -Property Length -Sum).Sum)) ---"
  $hits | Sort-Object FullName | ForEach-Object {
    '  {0,10} B  {1,-6}  {2}  {3}' -f $_.Length, $_.Extension, (ShaOfFile $_.FullName).Substring(0,16),
      $_.FullName.Substring($d.Length + 1)
  }
}
$shippedSha = ShaOfFile $relExe
'  --- is any executable outside the build trees the shipped bytes? ---'
$otherExes = @(Get-ChildItem -LiteralPath $port -Recurse -File -ErrorAction SilentlyContinue |
               Where-Object { $_.FullName -notmatch '\\build-windows-x64' -and $_.Extension -eq '.exe' })
foreach ($e in ($otherExes | Sort-Object FullName)) {
  $same = if ((ShaOfFile $e.FullName) -eq $shippedSha) { 'IS the shipped bytes' } else { 'not the shipped bytes' }
  '  {0,10} B  {1,-16}  {2}  {3}' -f $e.Length, (ShaOfFile $e.FullName).Substring(0,16), $same,
    $e.FullName.Substring($port.Length + 1)
}
"  shipped exe of record sha256 : $shippedSha"
''

"=== 2. the framework checkout's runner/src tree: the file list the document quotes from ==="
$rs = Join-Path $fw 'runner\src'
$rsFiles = @(Get-ChildItem -LiteralPath $rs -Recurse -File -ErrorAction SilentlyContinue)
"  runner/src files: $($rsFiles.Count)  bytes: $((@($rsFiles) | Measure-Object -Property Length -Sum).Sum)"
$rsFiles | Sort-Object FullName | ForEach-Object {
  '  {0,7} {1}' -f $_.Length, $_.FullName.Substring($rs.Length + 1)
}
''
"  --- runner/src/desktop and runner/src/renderer, which is where the renderer switch lives ---"
foreach ($sub in @('desktop', 'renderer')) {
  $p = Join-Path $rs $sub
  "  --- $sub ---"
  if (Test-Path -LiteralPath $p) {
    Get-ChildItem -LiteralPath $p -Recurse -File | Sort-Object FullName | ForEach-Object {
      '  {0,7} {1}  {2}' -f $_.Length, (ShaOfFile $_.FullName).Substring(0,16), $_.FullName.Substring($rs.Length + 1)
    }
  } else { '  (no such directory)' }
}
''

"=== 3. the two build trees: configuration, linker settings, and the .pdb inventory ==="
foreach ($t in $trees) {
  "=== $t ==="
  $cache = Join-Path $t 'CMakeCache.txt'
  "  CMakeCache.txt : $(BytesOf $cache) B  sha256 $(ShaOfFile $cache)"
  '  --- every cache line naming a build or port setting ---'
  if (Test-Path -LiteralPath $cache) {
    Select-String -LiteralPath $cache -Pattern '^(SHADOWRUN|SNESRECOMP|CMAKE_BUILD_TYPE|CMAKE_C_COMPILER:|CMAKE_CXX_COMPILER:|CMAKE_GENERATOR|CMAKE_GENERATOR_PLATFORM|CMAKE_TOOLSET|CMAKE_VS_PLATFORM_TOOLSET|CMAKE_EXE_LINKER_FLAGS|CMAKE_MODULE_LINKER_FLAGS|CMAKE_STATIC_LINKER_FLAGS|CMAKE_C_FLAGS_|CMAKE_CXX_FLAGS_|CMAKE_RUNTIME_OUTPUT_DIRECTORY|CMAKE_DISABLE_FIND_PACKAGE|FETCHCONTENT)' |
      ForEach-Object { '  ' + $_.Line }
  } else { '  (no CMakeCache.txt)' }
  '  --- .pdb / .ilk / .exp / .lib anywhere under this tree ---'
  $artifacts = @(Get-ChildItem -LiteralPath $t -Recurse -File -ErrorAction SilentlyContinue |
                 Where-Object { '.pdb','.ilk','.exp','.lib' -contains $_.Extension.ToLower() })
  "  count: $($artifacts.Count)  bytes: $((@($artifacts) | Measure-Object -Property Length -Sum).Sum)"
  $artifacts | Sort-Object FullName | Select-Object -First 40 | ForEach-Object {
    '  {0,10} {1}  {2}' -f $_.Length, $_.Extension, $_.FullName.Substring($t.Length + 1)
  }
  $pdb = @($artifacts | Where-Object { $_.Extension -eq '.pdb' })
  "  .pdb files under this tree: $($pdb.Count)"
  ''
  '  --- what the project files say about the linker for the executable target ---'
  $projs = @(Get-ChildItem -LiteralPath $t -Recurse -File -ErrorAction SilentlyContinue |
             Where-Object { $_.Name -like 'ShadowrunSNESRecomp*' -and $_.Extension -eq '.vcxproj' })
  "  project files matched: $($projs.Count)"
  foreach ($pj in $projs) {
    "  --- $($pj.FullName.Substring($t.Length + 1)) ---"
    Select-String -LiteralPath $pj.FullName -Pattern 'ProgramDatabaseFile|AdditionalLinkerOptions|LinkIncremental|GenerateDebugInformation|AdditionalOptions|SubSystem|EntryPoint|FullProgramDatabaseFile' |
      ForEach-Object { '    {0,5} {1}' -f $_.LineNumber, $_.Line.Trim() }
  }
  ''
  '  --- object files this tree built (what it actually compiled) ---'
  $objs = @(Get-ChildItem -LiteralPath $t -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -eq '.obj' })
  "  .obj count: $($objs.Count)  bytes: $((@($objs) | Measure-Object -Property Length -Sum).Sum)"
  $objs | Sort-Object Name | Select-Object -First 60 | ForEach-Object { '    {0,9} {1}' -f $_.Length, $_.Name }
  ''
  '  --- the Release (or sub-directory) outputs of this tree, with digests ---'
  foreach ($rd in @((Join-Path $t 'Release'), (Join-Path $t 'Debug'), (Join-Path $t 'RelWithDebInfo'))) {
    if (-not (Test-Path -LiteralPath $rd)) { continue }
    $rf = @(Get-ChildItem -LiteralPath $rd -Recurse -File)
    "  --- $rd : files $($rf.Count) bytes $((@($rf) | Measure-Object -Property Length -Sum).Sum) ---"
    $rf | Sort-Object FullName | Select-Object -First 40 | ForEach-Object {
      '  {0,10} {1}  {2}' -f $_.Length, (ShaOfFile $_.FullName).Substring(0,16), $_.FullName.Substring($rd.Length + 1)
    }
    ''
  }
}

"=== 4. the source files this round stages for offline reading, with digests ==="
# One line per staged file: path below the checkout it came from, size, line count, SHA-256 of the
# original, and whether the staged copy that the driver fetches back has the same digest.
foreach ($d in $recurDirs) {
  $base = Join-Path $d.root $d.rel
  if (-not (Test-Path -LiteralPath $base)) {
    "  {0,-56} DIRECTORY ABSENT under {1}" -f $d.rel, $d.root
    continue
  }
  "--- {0} (files under {1}\{2}) ---" -f $d.label, $d.root, $d.rel
  if ($d.recurse) {
    $files = @(Get-ChildItem -LiteralPath $base -Recurse -File -ErrorAction SilentlyContinue)
  } else {
    $files = @(Get-ChildItem -LiteralPath $base -File -ErrorAction SilentlyContinue)
  }
  "  file count in this set: $($files.Count)  bytes: $((@($files) | Measure-Object -Property Length -Sum).Sum)"
  foreach ($fi in ($files | Sort-Object FullName)) {
    $relPath = $fi.FullName.Substring($d.root.Length + 1)
    $line = StageFile $d.root $d.label $relPath
    if ($line) { $line } else { "  $relPath  ABSENT (listed then missing)" }
  }
  ''
}
"--- the named files of the port checkout: does the set above cover each one? ---"
# These five are the files this document quotes by name (the preset table, the port's CMakeLists, the
# framework pin, the Windows build instructions, the version string).  The set above already stages the
# port checkout's whole top level, so this checks coverage rather than copying twice: a name this
# document relies on that the set does not cover is reported here.
foreach ($n in $namedFiles) {
  $covered = Test-Path -LiteralPath (Join-Path (Join-Path $src $n.label) $n.rel)
  $exists   = Test-Path -LiteralPath (Join-Path $n.root $n.rel)
  $say = if ($covered) { 'covered by the set above' } elseif ($exists) { 'PRESENT but NOT staged' } else { 'ABSENT from this box' }
  "  {0,-56} {1}" -f $n.rel, $say
}
''
"--- every file this branch's five framework patch files names as a target ---"
foreach ($t in $patchTargets) {
  $from = Join-Path $fw $t
  $already = Test-Path -LiteralPath (Join-Path (Join-Path $src 'framework') $t)
  if (-not (Test-Path -LiteralPath $from)) {
    "  {0,-56} ABSENT from {1}" -f $t, $fw
    continue
  }
  $line = StageFile $fw 'framework' $t
  if ($line) { "$line  $(if ($already) { 'same path as the set above' } else { 'staged by this list' })" }
}
''
"--- the generated ROM identity headers: where game_id and the expected digest come from ---"
# The host's mods target check and its ROM digest check both read the SnesDesktopHostGame fields the
# port supplies, and those fields come from a header the build generates from rom_identity*.txt.  The
# header is not a source file: it is build output, so it is found by search rather than by name, and
# each one is staged under its path below the port checkout so the two trees can be told apart.
$identity = @(Get-ChildItem -LiteralPath $port -Recurse -File -ErrorAction SilentlyContinue |
              Where-Object { $_.Name -eq 'snesrecomp_rom_identity.h' })
"  files named snesrecomp_rom_identity.h under $port : $($identity.Count)"
foreach ($h in ($identity | Sort-Object FullName)) {
  $line = StageFile $port 'port' $h.FullName.Substring($port.Length + 1)
  if ($line) { $line }
}
"  files named rom_identity*.txt at the top level of $port :"
@(Get-ChildItem -LiteralPath $port -File -ErrorAction SilentlyContinue |
   Where-Object { $_.Name -like 'rom_identity*.txt' }) | Sort-Object Name | ForEach-Object {
  "  {0,-56} {1,9} B  {2}" -f $_.Name, $_.Length, (ShaOfFile $_.FullName).Substring(0,16)
}
''
"--- the settings files the shipped tree carries beside the exe (read here, not staged) ---"
foreach ($f in @('config.ini','keybinds.ini','rom.cfg')) {
  $p = Join-Path $rel $f
  "  {0,-56} {1,9} B  lines {2,6}  {3}" -f $f, (BytesOf $p), (LineCount $p), (ShaOfFile $p)
}
''
"=== 5. the shipped tree's own [Graphics] section, printed as bytes it holds ==="
# Section 12 printed that the shipped config.ini has no plain Renderer line.  This prints the whole
# section, so the default path (no key at all) is the state every later section ran under unless a copy
# of the tree was made and the key written into it.
$cfg = Join-Path $rel 'config.ini'
$cfgRaw = @(Get-Content -LiteralPath $cfg)
"  shipped config.ini: $($cfgRaw.Count) lines, $((BytesOf $cfg)) B, sha256 $(ShaOfFile $cfg)"
$gi = 0; $gl = -1
for ($k = 0; $k -lt $cfgRaw.Count; $k++) { if ($cfgRaw[$k] -match '^\s*\[Graphics\]\s*$') { $gi = $k; $gl = $k } }
"in-file line index of [Graphics] : $gi"
if ($gl -ge 0) {
  for ($k = $gl; $k -lt $cfgRaw.Count; $k++) {
    if ($k -gt $gl -and $cfgRaw[$k] -match '^\s*\[') { break }
    "  {0,4} |{1}" -f ($k + 1), $cfgRaw[$k]
  }
}
$plainRenderer = @($cfgRaw | Where-Object { $_ -match '^\s*Renderer\s*=' })
"in-file lines holding a plain Renderer key (any section)  : $($plainRenderer.Count)"
"in-file lines matching '^\s*Renderer\s*=' anywhere   : $(@(Select-String -LiteralPath $cfg -Pattern '^\s*Renderer\s*=').Count)"
"in-file lines matching 'NewRenderer' anywhere         : $(@(Select-String -LiteralPath $cfg -Pattern 'NewRenderer').Count)"
''
'--- the shipped keybinds.ini, first 40 lines and the count of mapping lines ---'
$kb = Join-Path $rel 'keybinds.ini'
$kbRaw = @(Get-Content -LiteralPath $kb -ErrorAction SilentlyContinue)
"  keybinds.ini: $($kbRaw.Count) lines  $((BytesOf $kb)) B  sha256 $(ShaOfFile $kb)"
$kbRaw | Select-Object -First 40 | ForEach-Object { '  |' + $_ }
"  lines matching '^\s*\w+\s*=' in keybinds.ini: $(@(Select-String -LiteralPath $kb -Pattern '^\s*\w+\s*=' -ErrorAction SilentlyContinue).Count)"
''

"=== 6. the mods question, as far as an inventory on this box can take it ==="
# Every run in sections 6 through 20 printed mods: unavailable: and nothing has said which branch of
# the code prints it or what condition it reports.  The framework source that prints it is staged above,
# so the condition can be read offline; what this block adds is what the box actually has for mods.
foreach ($d in @((Join-Path $port 'mods'), (Join-Path $rel 'mods'), (Join-Path $fw 'mods'))) {
  if (Test-Path -LiteralPath $d) {
    $mf = @(Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue)
    "  $d : present, files $($mf.Count) bytes $((@($mf) | Measure-Object -Property Length -Sum).Sum)"
    $mf | Sort-Object FullName | Select-Object -First 20 | ForEach-Object { '      {0,9} {1}' -f $_.Length, $_.Name }
  } else { "  $d : not present" }
}
$dp = @(Get-ChildItem -LiteralPath $rel -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match 'pack|mod|content' })
"  shipped-tree files named like a pack or content set: $($dp.Count)"
$dp | ForEach-Object { '      {0,10} {1}  {2}' -f $_.Length, (ShaOfFile $_.FullName).Substring(0,16), $_.Name }
''

"=== 7. probe 19's post-mortem set, re-digested so the offline round can name its inputs ==="
# The dumps themselves are read on the other host, offline.  This block prints what the box holds for
# each tag this round can still see, so the witness can show that the dumps it read are the dumps the
# pass wrote, by digest.
if (Test-Path -LiteralPath $p19) {
  $dirs = @(Get-ChildItem -LiteralPath $p19 -Directory | Sort-Object Name)
  "  post-mortem directories under $p19 : $($dirs.Count)"
  $allArt = @()
  foreach ($d in $dirs) {
    $fs = @(Get-ChildItem -LiteralPath $d.FullName -File)
    $allArt += $fs
    $dmp = @($fs | Where-Object { $_.Extension -eq '.dmp' })
    "  --- $($d.Name) : files $($fs.Count)  minidumps $($dmp.Count)  bytes $([int]((@($fs) | Measure-Object -Property Length -Sum).Sum))"
    $fs | Sort-Object Name | ForEach-Object { '      {0,9} {1}  {2}' -f $_.Length, (ShaOfFile $_.FullName).Substring(0,16), $_.Name }
  }
  "  total files: $($allArt.Count)  bytes: $((@($allArt) | Measure-Object -Property Length -Sum).Sum)"
  "  total minidumps: $(@($allArt | Where-Object { $_.Extension -eq '.dmp' }).Count)"
  "  minidump bytes: $((@($allArt | Where-Object { $_.Extension -eq '.dmp' }) | Measure-Object -Property Length -Sum).Sum)"
} else {
  "  $p19 : not present - probe 19's scratch was cleared"
}
if (Test-Path -LiteralPath $p19pe) {
  '--- the exe copy probe 19 staged, digested again here ---'
  Get-ChildItem -LiteralPath $p19pe -Recurse -File | ForEach-Object {
    '  {0,10} {1}  {2}' -f $_.Length, (ShaOfFile $_.FullName), $_.FullName.Substring($p19pe.Length + 1)
  }
}
''

"=== 8. the framework source lines this round finds by search, on the box, read-only ==="
# Printed here as well as offline: the box-side line numbers are the ones the box's own copy has, and the
# witness recomputes them from the staged bytes, so the two agree or the round says which differs.
foreach ($t in $trees) {
  $cache = Join-Path $t 'CMakeCache.txt'
  '--- {0} : lines naming an ENABLE_ option ---' -f $cache
  Select-String -LiteralPath $cache -Pattern 'ENABLE_' -ErrorAction SilentlyContinue |
    ForEach-Object { '  ' + $_.Line }
}
foreach ($pair in @(('mods: unavailable', 'SimpleMatch'), ('unavailable', 'SimpleMatch'))) {
  foreach ($f in @((Join-Path $rs 'desktop\host_main.c'), (Join-Path $rs 'content_pack.c'), (Join-Path $rs 'content_patch.c'), (Join-Path $rs 'content_variant.c'))) {
    if (-not (Test-Path -LiteralPath $f)) { continue }
    $hits = @(Select-String -LiteralPath $f -Pattern $pair[0] -SimpleMatch)
    if ($hits.Count) {
      "--- {0} in {1}: {2} line(s)" -f $pair[0], $f.Substring($rs.Length + 1), $hits.Count
      $hits | ForEach-Object { '  {0,5} {1}' -f $_.LineNumber, $_.Line.Trim() }
    }
  }
}
''

"=== 9. verdict ==="
$stagedFiles = @(Get-ChildItem -LiteralPath $src -Recurse -File -ErrorAction SilentlyContinue)
# One line per staged file: path below p20src with forward slashes, its length, its SHA-256.  The sort is
# ordinal so the same set produces the same manifest on any host, and the witness recomputes this exact
# digest from the fetched copy - so a staged file the log never named, or a byte that changed in transit,
# shows up as two different digests.
$manifestLines = @($stagedFiles | ForEach-Object {
  $relPath = $_.FullName.Substring($src.Length + 1).Replace('\', '/')
  '{0}|{1}|{2}' -f $relPath, $_.Length, (ShaOfFile $_.FullName)
})
[System.Array]::Sort($manifestLines, [System.StringComparer]::Ordinal)
$manifest = ($manifestLines -join "`n")
$manifestHash = (Get-FileHash -InputStream ([System.IO.MemoryStream]::new([System.Text.Encoding]::UTF8.GetBytes($manifest))) -Algorithm SHA256).Hash.ToLower()
"staged files              : $($stagedFiles.Count)"
"staged bytes              : $([int]((@($stagedFiles) | Measure-Object -Property Length -Sum).Sum))"
"staged manifest sha256    : $manifestHash"
"manifest first line       : $($manifestLines[0])"
"manifest last line        : $($manifestLines[-1])"
''
$verdict = '{"probe":"20","staged_files":STAGED_N,"staged_bytes":STAGED_B,"staged_manifest_sha256":"MANIFEST","shipped_exe_sha256":"SHIPPED","p19_artifacts":P19N,"p19_minidumps":P19D,"lle_tree_exists":LLE,"trees":TREES,"pdb_total":PDBTOTAL}'
$verdict = $verdict -creplace 'STAGED_N', $stagedFiles.Count
$verdict = $verdict -creplace 'STAGED_B', ((@($stagedFiles) | Measure-Object -Property Length -Sum).Sum)
$verdict = $verdict -creplace 'MANIFEST', $manifestHash
$verdict = $verdict -creplace 'SHIPPED', (ShaOfFile $relExe)
$verdict = $verdict -creplace 'P19N', $(if (Test-Path -LiteralPath $p19) { @(Get-ChildItem -LiteralPath $p19 -Recurse -File -ErrorAction SilentlyContinue).Count } else { -1 })
$verdict = $verdict -creplace 'P19D', $(if (Test-Path -LiteralPath $p19) { @(Get-ChildItem -LiteralPath $p19 -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq '.dmp' }).Count } else { -1 })
$verdict = $verdict -creplace 'LLE', (Test-Path -LiteralPath $trees[1])
$verdict = $verdict -creplace 'TREES', (@($trees | ForEach-Object { if (Test-Path -LiteralPath $_) { 1 } else { 0 } }) -join ',')
$verdict = $verdict -creplace 'PDBTOTAL', $(@($trees | ForEach-Object { Get-ChildItem -LiteralPath $_ -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq '.pdb' } }).Count)
$verdict
''
"probe 20 complete"
