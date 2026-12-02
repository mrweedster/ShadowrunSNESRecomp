# Probe 16: what the box can say about the tree its shipped build was made from, and about the
# crash-capture code that wrote the post-mortems every earlier round read.
#
# Nothing in this probe runs the exe of record.  It reads and hashes the port checkout, the
# framework checkout inside it, the build tree's own glue (cache file, project file, object
# files, MSBuild command log, link recipe) and the shipped Release directory, then stages copies
# of that set under C:\SR\probe\p16 for the host to fetch.  The only writes are in C:\SR\probe.
# The shipped Release directory, its config.ini and rom.cfg, the exe of record and both source
# trees are read only; nothing here touches the registry, WER or page heap.
#
# The point of the round: sections 8 to 16 have repeatedly said of the two source files they had
# fetched that this evidence "does not establish that they are the bytes the exe of record was
# compiled from" (15.5).  This probe asks what the build tree itself records, and stages the
# crash-capture source (runner/src/desktop/post_mortem.c) so the order of operations behind a
# post-mortem can be read offline.

$ErrorActionPreference = 'Continue'

$box    = 'C:\SR\shadowrun'
$fw     = 'C:\SR\shadowrun\snesrecomp'
$bd     = 'C:\SR\shadowrun\build-windows-x64'
$rel    = 'C:\SR\shadowrun\build-windows-x64\Release'
$objd   = 'C:\SR\shadowrun\build-windows-x64\ShadowrunSNESRecomp.dir\Release'
$tlogd  = 'C:\SR\shadowrun\build-windows-x64\ShadowrunSNESRecomp.dir\Release\Shadowru.40307771.tlog'
$stage  = 'C:\SR\probe\p16'

$exeOfRecord  = '35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9'
$cfgOfRecord  = 'c3a51b1e7049b39a463e0b128136b0ec2161faedbbe16cfef96aca7d74e870a1'
$romcfgOfRec  = 'a02b7bf3fd577d0e7ff5539c265449797df4fa34fdc0edf589378a9d5124111f'
$hostMainOf13 = '252496169c20c1dfb7b75c13b825bd4d14cb255f92064721f359bb42c2115456'

function SizeOf($p) { if (Test-Path -LiteralPath $p -PathType Leaf) { (Get-Item -LiteralPath $p).Length } else { 'absent' } }
function Stamp($p)  { if (Test-Path -LiteralPath $p -PathType Leaf) { (Get-Item -LiteralPath $p).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') } else { 'absent' } }
function Hash($p)   { if (Test-Path -LiteralPath $p -PathType Leaf) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash } else { 'absent' } }
function Row($tag, $p) {
  Write-Output ("{0}|{1}|{2}|{3}|{4}" -f $tag, (SizeOf $p), (Hash $p), (Stamp $p), $p)
}
function DirRows($tag, $d) {
  if (-not (Test-Path -LiteralPath $d)) { Write-Output "$tag|absent|||$d"; return }
  Get-ChildItem -LiteralPath $d -Force | Sort-Object Name | ForEach-Object {
    if ($_.PSIsContainer) {
      Write-Output ("{0}|dir||{1}|{2}" -f $tag, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $_.FullName)
    } else {
      Write-Output ("{0}|{1}|{2}|{3}|{4}" -f $tag, $_.Length, (Hash $_.FullName),
                    $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $_.FullName)
    }
  }
}

Write-Output '=== 0. probe 16: read and hash only; the exe of record is never run here ==='
Write-Output ("now on the box|" + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
Write-Output '=== 1. the two checkouts and whether either carries revision metadata ==='
foreach ($p in @(($box + '\.git'), ($fw + '\.git'), ($fw + '\.gitmodules'), ($box + '\.gitignore'), ($fw + '\.gitignore'))) {
  Write-Output ("exists|" + (Test-Path -LiteralPath $p) + '|' + $p)
}
DirRows 'ROOTPORT' $box
DirRows 'ROOTFW' $fw

Write-Output '=== 2. the shipped Release directory as it stands now ==='
DirRows 'RELEASE' $rel
Write-Output ("release_file_count|" + (Get-ChildItem -LiteralPath $rel -File | Measure-Object).Count)
Write-Output ("release_dir_count|" + (Get-ChildItem -LiteralPath $rel -Directory | Measure-Object).Count)
Write-Output '=== 3. the three files of record, against the digests rounds 8-15 pinned ==='
$exeHash = Hash ($rel + '\ShadowrunSNESRecomp.exe')
$cfgHash = Hash ($rel + '\config.ini')
$romcfgHash = Hash ($rel + '\rom.cfg')
Write-Output ("exe_of_record|" + $exeHash + '|match_previous_rounds|' + ($exeHash -eq $exeOfRecord))
Write-Output ("config_ini|" + $cfgHash + '|match_previous_rounds|' + ($cfgHash -eq $cfgOfRecord))
Write-Output ("rom_cfg|" + $romcfgHash + '|match_previous_rounds|' + ($romcfgHash -eq $romcfgOfRec))
$vi = (Get-Item -LiteralPath ($rel + '\ShadowrunSNESRecomp.exe')).VersionInfo
Write-Output ("versioninfo|FileVersion=" + $vi.FileVersion + "|ProductVersion=" + $vi.ProductVersion +
              "|FileDescription=" + $vi.FileDescription + "|CompanyName=" + $vi.CompanyName +
              "|OriginalFilename=" + $vi.OriginalFilename + "|Language=" + $vi.Language)

Write-Output '=== 4. the port checkout: hand-written sources, this tree only ==='
foreach ($n in @('CMakeLists.txt', 'VERSION', 'framework_pins.txt', 'CMakePresets.json',
                 'rom_identity.txt', 'rom_identity.de.txt', 'rom_identity.sv.txt')) {
  Row 'PORTROOT' ($box + '\' + $n)
}
DirRows 'PORTSRC' ($box + '\src')

Write-Output '=== 5. the framework checkout: the desktop host and the crash pipeline ==='
DirRows 'FWDESKTOP' ($fw + '\runner\src\desktop')
DirRows 'FWRUNNER' ($fw + '\runner')
Write-Output '--- where the crash-capture symbol is defined, as the box finds it ---'
Get-ChildItem -LiteralPath ($fw + '\runner') -Recurse -File -Include *.c, *.h |
  Select-String -Pattern 'recomp_post_mortem_dump' -List |
  ForEach-Object { Write-Output ('DEFINITION|' + $_.Path) }

Write-Output '=== 6. the build tree glue that names its own inputs ==='
Row 'CACHE' ($bd + '\CMakeCache.txt')
Row 'PROJ' ($bd + '\ShadowrunSNESRecomp.vcxproj')
Row 'OBJ_HOSTMAIN' ($objd + '\host_main.obj')
Row 'OBJ_POSTMORTEM' ($objd + '\post_mortem.obj')
Row 'OBJ_MAIN' ($objd + '\main.obj')
Row 'RECIPE' ($objd + '\ShadowrunSNESRecomp.exe.recipe')
DirRows 'TLOGDIR' $tlogd
Write-Output '--- the cache lines that name directories, generator, compiler and build type ---'
Select-String -LiteralPath ($bd + '\CMakeCache.txt') -Pattern '^(CMAKE_HOME_DIRECTORY|CMAKE_PROJECT_NAME|CMAKE_GENERATOR|CMAKE_BUILD_TYPE|CMAKE_SYSTEM_VERSION|CMAKE_SYSTEM_NAME|CMAKE_VS_PLATFORM_TOOLSET|CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION|SNESRECOMP_ROOT|CMAKE_TOOLCHAIN_FILE|CMAKE_C_COMPILER|CMAKE_CXX_COMPILER|CMAKE_RC_COMPILER|CMAKE_LINKER|CMAKE_C_COMPILER_ID|CMAKE_CXX_COMPILER_ID|CMAKE_C_COMPILER_VERSION|CMAKE_CXX_COMPILER_VERSION|FETCHCONTENT_BASE_DIR|FETCHCONTENT_SOURCE_DIR|FETCHCONTENT_FULLY)' |
  ForEach-Object { Write-Output ('CACHE_LINE|' + $_.Line) }
Write-Output '--- the project file entries that name the sources it compiles ---'
$proj = Get-Content -LiteralPath ($bd + '\ShadowrunSNESRecomp.vcxproj')
Write-Output ('PROJ_LINE_COUNT|' + $proj.Count)
Write-Output ('PROJ_CLCOMPILE_TOTAL|' + ($proj | Select-String -Pattern '<ClCompile Include=').Count)
Write-Output ('PROJ_CLCOMPILE_OF_OURS|' + ($proj | Select-String -Pattern '<ClCompile Include="[^"]*(host_main\.c|post_mortem\.c|\\src\\main\.c)"' -AllMatches).Count)
foreach ($m in ($proj | Select-String -Pattern '<ClCompile Include="[^"]*(host_main|post_mortem|src\\main)[^"]*"')) {
  Write-Output ('PROJ_LINE|' + $m.Line.Trim())
}
Write-Output '--- the framework pin the port checkout carries, verbatim, and the same file in this evidence set ---'
Get-Content -LiteralPath ($box + '\framework_pins.txt') | ForEach-Object { Write-Output ('FRAMEWORK_PIN|' + $_) }
Write-Output '--- what the FetchContent dependencies directory looks like, and whether it carries revision metadata ---'
foreach ($p in @(($bd + '\_deps'), ($bd + '\_deps\sdl3-src'), ($bd + '\_deps\sdl3-src\.git'), ($bd + '\_deps\sdl3-build'), ($bd + '\_deps\sdl3-subbuild'))) {
  Write-Output ('exists|' + (Test-Path -LiteralPath $p) + '|' + $p)
}
DirRows 'DEPS' ($bd + '\_deps')
Write-Output '--- every .pdb anywhere under the build tree or the shipped directory ---'
$pdbs = Get-ChildItem -LiteralPath $bd -Recurse -File -Filter *.pdb -ErrorAction SilentlyContinue
foreach ($f in $pdbs) { Write-Output ('PDB|' + $f.Length + '|' + (Hash $f.FullName) + '|' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + '|' + $f.FullName) }
Write-Output ('pdb_count_under_build|' + $pdbs.Count)
$pdbsRel = Get-ChildItem -LiteralPath $rel -Recurse -File -Filter *.pdb -ErrorAction SilentlyContinue
Write-Output ('pdb_count_under_release|' + $pdbsRel.Count)
Write-Output '--- the link recipe, verbatim ---'
Get-Content -LiteralPath ($objd + '\ShadowrunSNESRecomp.exe.recipe') | ForEach-Object { Write-Output ('RECIPE|' + $_) }

Write-Output '=== 7. every build directory in the port root, and what each one contains ==='
Get-ChildItem -LiteralPath $box -Directory -Filter 'build*' | ForEach-Object {
  $d = $_.FullName
  $cc = $d + '\CMakeCache.txt'
  Write-Output ('BUILDROOT|' + $_.Name + '|' + (Test-Path -LiteralPath $cc) + '|' + (Hash $cc) + '|' + $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
  if (Test-Path -LiteralPath $cc) {
    Select-String -LiteralPath $cc -Pattern '^(CMAKE_HOME_DIRECTORY|CMAKE_GENERATOR|CMAKE_BUILD_TYPE):' |
      ForEach-Object { Write-Output ('  CACHE|' + $_.Line) }
  }
  Get-ChildItem -LiteralPath $d -Recurse -File -Filter *.exe -ErrorAction SilentlyContinue | ForEach-Object {
    Write-Output ('  EXE|' + $_.Length + '|' + (Hash $_.FullName) + '|' + $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + '|' + $_.FullName)
  }
}

Write-Output '=== 8. staging the fetched set under C:\SR\probe\p16 ==='
Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path ($stage + '\port\src') | Out-Null
New-Item -ItemType Directory -Path ($stage + '\framework\desktop') | Out-Null
New-Item -ItemType Directory -Path ($stage + '\build\obj') | Out-Null
foreach ($n in @('CMakeLists.txt', 'VERSION', 'framework_pins.txt', 'CMakePresets.json',
                 'rom_identity.txt', 'rom_identity.de.txt', 'rom_identity.sv.txt')) {
  Copy-Item -LiteralPath ($box + '\' + $n) -Destination ($stage + '\port\' + $n) -Force
}
Get-ChildItem -LiteralPath ($box + '\src') -File | ForEach-Object {
  Copy-Item -LiteralPath $_.FullName -Destination ($stage + '\port\src\' + $_.Name) -Force
}
Copy-Item -LiteralPath ($fw + '\runner\runner.cmake') -Destination ($stage + '\framework\runner.cmake') -Force
Copy-Item -LiteralPath ($fw + '\.gitmodules') -Destination ($stage + '\framework\gitmodules.txt') -Force
foreach ($n in @('host_report.c', 'host_report.h')) {
  Copy-Item -LiteralPath ($fw + '\runner\src\' + $n) -Destination ($stage + '\framework\' + $n) -Force
}
Get-ChildItem -LiteralPath ($fw + '\runner\src\desktop') -File | ForEach-Object {
  Copy-Item -LiteralPath $_.FullName -Destination ($stage + '\framework\desktop\' + $_.Name) -Force
}
Copy-Item -LiteralPath ($bd + '\CMakeCache.txt') -Destination ($stage + '\build\CMakeCache.txt') -Force
Copy-Item -LiteralPath ($bd + '\ShadowrunSNESRecomp.vcxproj') -Destination ($stage + '\build\ShadowrunSNESRecomp.vcxproj') -Force
foreach ($n in @('host_main.obj', 'post_mortem.obj', 'main.obj')) {
  Copy-Item -LiteralPath ($objd + '\' + $n) -Destination ($stage + '\build\obj\' + $n) -Force
}
Copy-Item -LiteralPath ($objd + '\ShadowrunSNESRecomp.exe.recipe') -Destination ($stage + '\build\ShadowrunSNESRecomp.exe.recipe') -Force
# MSBuild's own logs: the command line cl.exe and link.exe actually ran, the list of
# translation units it compiled, the custom build step that generated code, and the
# stamp that says when the target was last built.  These are the build tree's record of
# its own inputs, and parsing them is done offline by the witness.
foreach ($n in @('CL.command.1.tlog', 'CL.read.1.tlog', 'link.command.1.tlog', 'Cl.items.tlog',
                 'CustomBuild.command.1.tlog', 'ShadowrunSNESRecomp.lastbuildstate')) {
  Copy-Item -LiteralPath ($tlogd + '\' + $n) -Destination ($stage + '\build\' + $n) -Force
}
Write-Output '--- every staged file: staged digest against the digest of the file it was copied from ---'
$staged = Get-ChildItem -LiteralPath $stage -Recurse -File | Sort-Object FullName
$stagedTotal = 0
$stagedSame = 0
foreach ($f in $staged) {
  $rel2 = $f.FullName.Substring($stage.Length + 1)
  $origin = ''
  if ($rel2 -like 'port\src\*') { $origin = $box + '\src\' + $f.Name }
  elseif ($rel2 -like 'port\*') { $origin = $box + '\' + (Split-Path -Leaf $rel2) }
  elseif ($rel2 -eq 'framework\gitmodules.txt') { $origin = $fw + '\.gitmodules' }
  elseif ($rel2 -like 'framework\host_report.*') { $origin = $fw + '\runner\src\' + $f.Name }
  elseif ($rel2 -like 'framework\desktop\*') { $origin = $fw + '\runner\src\desktop\' + $f.Name }
  elseif ($rel2 -like 'framework\*') { $origin = $fw + '\runner\' + (Split-Path -Leaf $rel2) }
  elseif ($rel2 -like 'build\obj\*') { $origin = $objd + '\' + $f.Name }
  elseif ($rel2 -eq 'build\CMakeCache.txt') { $origin = $bd + '\CMakeCache.txt' }
  elseif ($rel2 -eq 'build\ShadowrunSNESRecomp.vcxproj') { $origin = $bd + '\ShadowrunSNESRecomp.vcxproj' }
  elseif ($rel2 -like 'build\*.tlog') { $origin = $tlogd + '\' + $f.Name }
  elseif ($rel2 -like 'build\*.lastbuildstate') { $origin = $tlogd + '\' + $f.Name }
  elseif ($rel2 -eq 'build\ShadowrunSNESRecomp.exe.recipe') { $origin = $objd + '\ShadowrunSNESRecomp.exe.recipe' }
  $hCopy = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
  $hOrig = Hash $origin
  $same = ($hCopy -eq $hOrig)
  if ($same) { $stagedSame += 1 }
  $stagedTotal += 1
  Write-Output ("STAGED|$rel2|$($f.Length)|$hCopy|$hOrig|$same|$origin")
}
Write-Output ("staged_files|$stagedTotal|digests_matching_origin|$stagedSame")
Write-Output ("staged_bytes|" + ((Get-ChildItem -LiteralPath $stage -Recurse -File | Measure-Object -Sum Length).Sum))
Write-Output ("host_main_c_match_with_probe13_fetch|" + ((Hash ($fw + '\runner\src\desktop\host_main.c')).ToLower() -eq $hostMainOf13))
Write-Output '--- the .gitmodules of the framework checkout, verbatim ---'
Get-Content -LiteralPath ($fw + '\.gitmodules') | ForEach-Object { Write-Output ('GITMODULES|' + $_) }
Write-Output ("PROBE16 RESULT: complete | release files=" + (Get-ChildItem -LiteralPath $rel -File | Measure-Object).Count +
              " | staged=" + $stagedTotal + " | staged matching their origin=" + $stagedSame)
