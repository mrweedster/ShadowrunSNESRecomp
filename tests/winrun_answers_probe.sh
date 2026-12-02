#!/usr/bin/env bash
# Witness log for the Windows tester's follow-up answers.  Prints every command it
# runs, so the committed artifact can be re-derived.
#
#   bash tests/winrun_answers_probe.sh > tests/out/winrun/answers_20261122.log
#
# Nothing here touches the Windows host: answers 1 and 2 are hashes their machine
# produced, and what this script does is match answer 1 against git and against the
# shipped zip, and show why the run report's sdl block cannot name the drivers that
# were actually in use.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
handoff=/private/var/folders/cc/_czwdt293dg9ty_zgc1b57x00000gn/T/opencode/winhandoff
zip="$handoff/shadowrun-snes-windows-handoff-13842c1.zip"

cd "$root"

echo "# Windows follow-up: the tester's four answers, and what each one pins down (2026-11-22)"
echo
echo "Answers 1 and 2 were produced on the Windows host; this script runs here and only"
echo "matches them against this repository.  Answers 3 and 4 are the tester's statements."
echo
echo "This file is tests/out/winrun/answers_20261122.log, written by"
echo "tests/winrun_answers_probe.sh and committed verbatim; every command whose output"
echo "appears below is printed above it, prefixed with \$."
echo
echo "## The four answers, verbatim"
echo
cat <<'EOF'
  1: SHA256 hash of C:\SR\shadowrun\evidence\cross_platform.md:
  51d68202ba79dbf738eb465308bd5207fba22460f633cb30f70bc5c0ec92a238
  2: SHA256 hash of C:\SR\shadowrun\build-windows-x64\Release\ShadowrunSNESRecomp.exe:
  35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9
  3: Yes Joypad works.
  4: To note: I exchanged rom.cfg to point to the german rom at the second run, maybe
     thats why you got that DE outputs/hints
EOF
echo

echo "## 1. Which tree they compiled: the probe resolves to the shipped package"
echo
echo "\$ for c in 13842c1 fc9693b 62aa100 34a0c8d 979766b; do"
echo "      printf '%-8s ' \"\$c\"; git show \"\${c}:evidence/cross_platform.md\" | shasum -a 256 | cut -d' ' -f1"
echo "    done"
for c in 13842c1 fc9693b 62aa100 34a0c8d 979766b; do
  printf '%-8s ' "$c"
  git show "${c}:evidence/cross_platform.md" | shasum -a 256 | cut -d' ' -f1
done
echo
echo "Their value 51d68202ba79dbf738eb465308bd5207fba22460f633cb30f70bc5c0ec92a238 is the"
echo "blob at 13842c1, which is the tree the shipped package was cut from.  It matches no"
echo "other candidate, and not this branch's HEAD (979766b, ec32efaa8ffbb7cc1ce95ec77c766f1cc1792599cd18223e262e01e68dd6281e)."
echo
echo "\$ cd $handoff"
echo "\$ unzip -p $(basename "$zip") shadowrun/evidence/cross_platform.md | shasum -a 256"
cd "$handoff"
unzip -p "$(basename "$zip")" shadowrun/evidence/cross_platform.md | shasum -a 256
echo "\$ shasum -a 256 $(basename "$zip")"
shasum -a 256 "$(basename "$zip")"
cd "$root"
echo
echo "The zip's own copy of the file carries the same hash they reported, so the match is"
echo "witnessed from both the repository and the package that was sent."
echo

echo "## 2. The exe digest, and the report it came from"
echo
echo "   C:\\SR\\shadowrun\\build-windows-x64\\Release\\ShadowrunSNESRecomp.exe"
echo "   sha256 35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9   (as reported by certutil on their host)"
echo
echo "\$ shasum -a 256 evidence/artifacts/windows_last_run_report_20261122.json evidence/artifacts/windows_package_zip_sha256_20261122.txt"
shasum -a 256 evidence/artifacts/windows_last_run_report_20261122.json evidence/artifacts/windows_package_zip_sha256_20261122.txt
echo
echo "\$ cat evidence/artifacts/windows_package_zip_sha256_20261122.txt"
cat evidence/artifacts/windows_package_zip_sha256_20261122.txt
echo
echo "Their exe digest is a property of their machine.  cross_platform.md's five-digest"
echo "finding says a Windows exe digest names where it was built, so no comparison with"
echo "this host's MinGW images was attempted and none should be inferred."
echo

echo "## 3. Why the run report says video_driver \"(none)\" while its own breadcrumb ring says windows/wasapi"
echo
echo "\$ python3 tests/read_run_report.py evidence/artifacts/windows_last_run_report_20261122.json | grep -E 'sdl|SDL init ok|reason'"
python3 tests/read_run_report.py evidence/artifacts/windows_last_run_report_20261122.json | grep -E 'sdl|SDL init ok|reason'
echo
echo "Same emitter, same tool, a run on this host that really did initialize SDL:"
echo
echo "\$ python3 tests/read_run_report.py build-macos-universal/last_run_report.json | grep -E 'sdl|SDL init ok|frame service|reason'"
python3 tests/read_run_report.py build-macos-universal/last_run_report.json | grep -E 'sdl|SDL init ok|frame service|reason'
echo
echo "So the sdl block reads (none) in both files while the same file's ring records the"
echo "drivers SDL was initialized with.  The emitter and the ordering explain it:"
echo
echo "Line numbers below are the framework at the pin, read from the framework mirror"
echo "(\`git -C /Users/wee/Documents/work/snesrecomp\`), not from the vendored copy in the"
echo "port, whose three applied patches move some of them."
echo
echo "\$ git -C /Users/wee/Documents/work/snesrecomp show 773285b8:runner/src/host_report.c | sed -n '338,342p'"
git -C /Users/wee/Documents/work/snesrecomp show 773285b8:runner/src/host_report.c | sed -n '338,342p'
echo
echo "\$ git -C /Users/wee/Documents/work/snesrecomp show 773285b8:runner/src/desktop/host_main.c | sed -n '3280p;3326p;4632p'"
git -C /Users/wee/Documents/work/snesrecomp show 773285b8:runner/src/desktop/host_main.c | sed -n '3280p;3326p;4632p'
echo
echo "The same three anchors in the framework the package ships (the copy they compiled):"
echo
echo "\$ unzip -p shadowrun-snes-windows-handoff-13842c1.zip shadowrun/snesrecomp/runner/src/desktop/host_main.c | grep -n 'atexit(post_mortem_atexit);\\|^int snesrecomp_desktop_main\\|SDL_Quit();'"
cd "$handoff"
unzip -p "$(basename "$zip")" shadowrun/snesrecomp/runner/src/desktop/host_main.c | grep -n 'atexit(post_mortem_atexit);\|^int snesrecomp_desktop_main\|SDL_Quit();'
echo
echo "\$ unzip -p shadowrun-snes-windows-handoff-13842c1.zip shadowrun/snesrecomp/runner/src/host_report.c | grep -n 'vd ? vd : \\|GetCurrentVideoDriver'"
unzip -p "$(basename "$zip")" shadowrun/snesrecomp/runner/src/host_report.c | grep -n 'vd ? vd : \|GetCurrentVideoDriver'
cd "$root"
echo
echo "SDL_Quit() runs inside snesrecomp_desktop_main before it returns (pin host_main.c:4632,"
echo "inside the function that opens at :3280; shipped copy 4803, function opens at 3443);"
echo "the report is written by post_mortem_atexit, registered with atexit() at pin"
echo "host_main.c:3326 / shipped copy 3489.  By then SDL_GetCurrentVideoDriver and"
echo "SDL_GetCurrentAudioDriver return NULL, and host_report.c:341-342 (at the pin) prints"
echo "the \"(none)\" fallback.  The sdl block is a snapshot of the shutdown path, not a"
echo "statement about the drivers the run used."
echo

echo "## 4. What each answer is worth"
echo
echo "1  a measurement: a hash their machine produced, matched here against five git"
echo "   revisions and against the shipped zip.  It closes the last open item of"
echo "   windows_native_run.md section 6: the tree they compiled is the tree that ships."
echo "2  a measurement of a file that is not here; recorded, not comparable (see above)."
echo "3  user-reported.  Neither run logs a gamepad: the scripted run prints"
echo "   \"[Gamepad] SDL reports 0 joystick(s)\", and the German run's breadcrumb ring has"
echo "   no gamepad entry at all.  Nothing in the returned artifacts contradicts the"
echo "   answer, and nothing in them shows it."
echo "4  user-reported context that the logs already agree with:"
echo "\$ python3 tests/read_run_report.py evidence/artifacts/windows_last_run_report_20261122.json | grep -E 'rom resolved|edition selection'"
python3 tests/read_run_report.py evidence/artifacts/windows_last_run_report_20261122.json | grep -E 'rom resolved|edition selection'
echo "   and from the scripted run's console transcript:"
echo "\$ grep -n 'config parsed\|edition selection' evidence/artifacts/windows_run_20261122.md"
grep -n 'config parsed\|edition selection' evidence/artifacts/windows_run_20261122.md
