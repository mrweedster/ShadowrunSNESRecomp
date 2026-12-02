#!/usr/bin/env bash
# Re-derive the witness for probe 8: narrowing the section 8.5 SSH-session crash.
#
#   tests/winprobe/witness_heap_crash.sh > tests/out/winprobe/heap_crash_20261124.log
#
# It reads only what run_crash_on_windows_host.sh fetched into
# tests/out/winprobe/raw/crash/: the probe's own log, the six variant logs, the
# seven report copies, the fetched (empty) dumps directory, and the copy of the
# probe that ran there.  Everything is checked here -- the exe digests are read
# out of the log the box wrote, the reports are parsed here, the probe file is
# compared with the committed one -- so nothing below needs that machine.
#
# Two earlier rounds of this probe ran before the probe's own title line was
# made pure ASCII (PowerShell 5.1 reads a BOM-less UTF-8 .ps1 as ANSI, and the
# section-sign in the title printed as mojibake); their outputs are not in this
# tree and are not re-derived here.  What follows is the third round, the one
# whose script bytes match tests/winprobe/08_heap_crash_narrowing.ps1.
#
# No wall-clock output: the log has to reproduce byte-for-byte on a later run.
# A missing input is exit 2; a check that fails prints CHECK BY HAND and the
# script exits 1, so a clean exit means every cross-check held.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/crash"
log="$raw/H_crashnarrow.log"
[ -f "$log" ] || { echo "MISSING RAW: $log" >&2; exit 2; }
for f in 08_heap_crash_narrowing.ps1 H0_before.report.json \
         HA_after.report.json HB_after.report.json HC_after.report.json \
         HD_after.report.json HE_after.report.json HF_after.report.json \
         HA.log HB.log HC.log HD.log HE.log HF.log; do
  [ -f "$raw/$f" ] || { echo "MISSING RAW: $raw/$f" >&2; exit 2; }
done
[ -d "$raw/dumps" ] || { echo "MISSING RAW: $raw/dumps" >&2; exit 2; }

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The PowerShell redirect writes UTF-16LE with a BOM; a grep over those bytes
# finds nothing, so every read goes through here.  -c drops the odd byte that
# PowerShell's stderr re-wrapping leaves behind.
u16() {
  if [ "$(head -c 2 "$1" | od -An -tx1 | tr -d ' ')" = "fffe" ]; then
    iconv -c -f UTF-16LE -t UTF-8 "$1" | tr -d '\r'
  else
    tr -d '\r' < "$1"
  fi
}
show() { u16 "$log"; }

# The matrix check below parses the whole log, so keep one converted copy for it
# (a heredoc already owns stdin, so piping `show` into python would starve it).
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
show > "$tmpd/box-log.txt"

bad=0
check() { # check <description> <got> <want>
  if [ "$2" = "$3" ]; then
    printf '  %-58s %s\n' "$1" "$2"
  else
    printf '  %-58s %s (expected %s)  <-- CHECK BY HAND\n' "$1" "$2" "$3"
    bad=1
  fi
}

echo "Probe 8, 2026-11-24: the video/audio matrix, the page-heap pair, and WER, on the exe of record."
echo "Remote box: DESKTOP-8LGPMEB, Windows 10 Pro 10.0.19045, AMD64, Ryzen 5 3400G (AMD display driver)."
echo "Everything the probe ran against is C:\\SR\\shadowrun\\build-windows-x64\\Release except the"
echo "HKLM keys it wrote and deleted again in the same run; the probe's own files live in C:\\SR\\probe."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$log")" "$(hash "$log")" "H_crashnarrow.log (the box's own log)"
for f in H0_before HA_after HB_after HC_after HD_after HE_after HF_after; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/$f.report.json")" "$(hash "$raw/$f.report.json")" "$f.report.json"
done
for f in HA HB HC HD HE HF; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/$f.log")" "$(hash "$raw/$f.log")" "$f.log (variant log)"
done
printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/08_heap_crash_narrowing.ps1")" "$(hash "$raw/08_heap_crash_narrowing.ps1")" "08_heap_crash_narrowing.ps1 (the copy that ran)"
if cmp -s "$raw/08_heap_crash_narrowing.ps1" "$root/tests/winprobe/08_heap_crash_narrowing.ps1"; then
  echo "    cmp: the probe that ran there == tests/winprobe/08_heap_crash_narrowing.ps1"
else
  echo "    cmp: THE PROBE THAT RAN IS NOT THE COMMITTED ONE  <-- CHECK BY HAND"; bad=1
fi
ascii=$(LC_ALL=C grep -c '[^ -~]' "$raw/08_heap_crash_narrowing.ps1" || true)
check "non-ASCII bytes in the probe that ran (want 0)" "$ascii" "0"
title=$(show | sed -n '1p' | tr -d '\357\273\277')
check "the log's title line" "$title" "=== probe 8: narrowing the section 8.5 SSH-session heap corruption, 2026-11-24 ==="
echo

echo "=== 1. the exe of record and the ROM, hashed by the box ==="
show | grep -E '^  (exe of record|ROM)' | sed 's/^/  /'
ref_before=$(show | awk '/^  exe of record, before/{print $NF}')
ref_after=$(show | awk '/^  exe of record, after/{print $NF}')
check "exe of record: digest before == digest after" "$ref_after" "$ref_before"
check "exe of record is the exe of record" "$ref_before" "35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9"
rom=$(show | awk '/^  ROM \(USA dump\)/{print $NF}')
check "ROM (USA) digest" "$rom" "e6bc0a595d5c7c4bc0bbb61ffe35a70288a77eb78544ed74682d489a9e6f07f4"
echo

echo "=== 2. WER was armed for this exe, and the machine was not blocking it ==="
show | grep -E '^  HKEY_LOCAL_MACHINE.*(LocalDumps|SilentProcessExit)|ReportingMode|DumpType|DumpCount|DumpFolder' | sed 's/^/  /' | sort -u
wervc=$(show | grep -c '^  WerSvc service: Stopped$' || true)
check "the WerSvc line says Stopped" "$wervc" "1"
disabled=$(show | awk '/WER root policy values/,/WerSvc service/' | grep -c 'Disabled    REG' || true)
check "WER root policy has no Disabled value" "$disabled" "0"
echo "  (WerSvc being stopped does not block LocalDumps: the in-proces WER client writes"
echo "   them; what matters below is that nothing appeared in the event log either.)"
echo

echo "=== 3. the matrix, three ways: the run lines, the table, and the probe's verdict ==="
show | grep -E '^=== variant [A-F]:|^  exit code = ' | sed 's/^/  /'
show | awk '/^=== the matrix in one table/,/^PROBE8 RESULT/' | sed 's/^/  /'
python3 - "$tmpd/box-log.txt" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace").lstrip("\ufeff")
runs = {}
for m in re.finditer(r"^=== variant ([A-F]):[^\n]*\n  exit code = -?\d+  \(as status: (0x[0-9A-Fa-f]{8})\)",
                     text, re.M):
    runs[m.group(1)] = m.group(2).upper().replace("0X", "0x")
table = {m.group(1): m.group(2).upper().replace("0X", "0x")
         for m in re.finditer(r"^  ([A-F]) +[^\n]*?exit (0x[0-9A-Fa-f]{8})$", text, re.M)}
verdict = dict(re.findall(r"([A-F])=(0x[0-9A-Fa-f]{8})",
                          re.search(r"^PROBE8 RESULT: complete \(([^)]*)\)", text, re.M).group(1)))
keys = sorted(set(runs) | set(table) | set(verdict))
bad = 0
for k in keys:
    agree = runs.get(k) == table.get(k) == verdict.get(k)
    print("  variant %s: run %s  table %s  verdict %s  %s" % (
        k, runs.get(k), table.get(k), verdict.get(k), "agree" if agree else "<-- CHECK BY HAND"))
    bad += 0 if agree else 1
want = {"A": "0xC0000374", "B": "0xC000041D", "C": "0x00000000",
        "D": "0x00000000", "E": "0xC0000374", "F": "0xC0000421"}
for k in sorted(want):
    if verdict.get(k) != want[k]:
        print("  variant %s exited %s, this witness expects %s  <-- CHECK BY HAND" % (
            k, verdict.get(k), want[k]))
        bad += 1
print("  (codes as MS-ERREF names them: 0xC0000374 STATUS_HEAP_CORRUPTION, 0xC000041D")
print("   STATUS_FATAL_USER_CALLBACK_EXCEPTION, 0xC0000421 STATUS_VERIFIER_STOP)")
sys.exit(1 if bad else 0)
PY
[ $? -eq 0 ] || bad=1
echo

echo "=== 4. what each variant's own log reached ==="
for f in HA HB HC HD HE HF; do
  printf '  --- %s: last three host/script lines\n' "$f"
  u16 "$raw/$f.log" | grep -E '^\[host |^script f=' | tail -3 | sed 's/^/      /'
done
for f in HA HB HE HF; do
  ren=$(u16 "$raw/$f.log" | grep -c 'renderer initialized' || true)
  check "  $f reached the renderer line (want 0)" "$ren" "0"
done
for f in HC HD; do
  ren=$(u16 "$raw/$f.log" | grep -c 'renderer initialized: sdl$' || true)
  check "  $f reached the renderer line (want 1)" "$ren" "1"
  u16 "$raw/$f.log" | grep 'renderer initialized' | sed "s/^/    $f's own renderer line: /"
  quit=$(u16 "$raw/$f.log" | grep -c 'exit: script quit after 0 frames' || true)
  check "  $f exited on its own script quit" "$quit" "1"
done
sehcount=$(u16 "$raw/HB.log" | grep -c '^\*\*\* SEH CRASH code=0xC0000005' || true)
check "variant B's log carries the framework's own SEH line" "$sehcount" "1"
noseh=0
for f in HA HC HD HE HF; do
  c=$(u16 "$raw/$f.log" | grep -c 'SEH CRASH\|Recomp call stack\|minidump' || true)
  noseh=$((noseh + c))
done
check "every other variant log carries no SEH/minidump line (want 0)" "$noseh" "0"
echo "  (B died as an access violation the framework's filter could see; A and E died in"
echo "   ntdll's heap-corruption exit and F in the verifier's stop, both of which end the"
echo "   process without running a vectored handler -- host_main.c installs its filter at"
echo "   :3320 and the handler prints at :2482, and neither ran for those three.)"
echo

echo "=== 5. the reports on disk, as copied right after each run ==="
h0log=$(show | awk '/H0_before.report.json  sha256/{print $NF}')
check "the log's own sha256 for the pre-run report == this host's" "$h0log" "$(hash "$raw/H0_before.report.json")"
h0tslog=$(show | awk '/its timestamp field:/{print $NF}')
h0json=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["timestamp"])' "$raw/H0_before.report.json")
check "the log's own timestamp line for the pre-run report == this host's" "$h0tslog" "$h0json"
python3 - "$raw" <<'PY'
import json, pathlib, sys
raw = pathlib.Path(sys.argv[1])
for name in ("H0_before", "HA_after", "HB_after", "HC_after", "HD_after", "HE_after", "HF_after"):
    d = json.loads((raw / (name + ".report.json")).read_text(encoding="utf-8"))
    seh = d.get("seh")
    print("  %-14s timestamp=%s reason=%-6s frame=%s seh=%s" % (
        name, d.get("timestamp"), d.get("reason"), (d.get("status") or {}).get("frame"),
        "None" if seh is None else "code=0x%X rip=0x%X fault=0x%X access=%s last_recomp=%s" % (
            seh["code"], seh["address"], seh["fault_addr"], seh.get("access"),
            seh.get("last_recomp_func"))))
    if name != "HB_after" and seh is not None:
        print("    %s carries a seh record although its run never printed an SEH line  <-- CHECK BY HAND" % name)
        sys.exit(1)
    if name == "HB_after":
        if seh is None or seh["code"] != 0xC0000005:
            print("    HB_after should carry a 0xC0000005 seh record  <-- CHECK BY HAND"); sys.exit(1)
sys.exit(0)
PY
[ $? -eq 0 ] || bad=1
if cmp -s "$raw/H0_before.report.json" "$raw/HA_after.report.json"; then
  echo "    cmp: H0_before == HA_after byte for byte (A never got to rewrite the report)"
else
  echo "    cmp: H0_before != HA_after  <-- CHECK BY HAND"; bad=1
fi
if cmp -s "$raw/HD_after.report.json" "$raw/HE_after.report.json" \
   && cmp -s "$raw/HD_after.report.json" "$raw/HF_after.report.json"; then
  echo "    cmp: HD_after == HE_after == HF_after (E and F never got to rewrite it either)"
else
  echo "    cmp: the D/E/F report copies are not the same file  <-- CHECK BY HAND"; bad=1
fi
echo "  (A's copy keeps the timestamp the host had written before this probe started:"
echo "   A crashed before the host could rewrite the report, so the copy made after A is"
echo "   the last clean one.  HE/HF_after show D's timestamp for the same reason --"
echo "   neither reached its atexit report.)"
echo

echo "=== 6. where the one caught crash faulted, derived from the report's own module list ==="
python3 - "$raw/HB_after.report.json" <<'PY'
import json, pathlib, sys
d = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
seh, mods = d["seh"], d["modules"]
rip = seh["address"]
hit = [m for m in mods if m["base"] <= rip < m["base"] + m["size"]]
if not hit:
    print("  the faulting address is inside none of the loaded modules  <-- CHECK BY HAND"); sys.exit(1)
m = hit[0]
print("  fault code=0x%X access=%s fault_addr=0x%X" % (seh["code"], seh["access"], seh["fault_addr"]))
print("  rip=0x%X is %s + 0x%X" % (rip, m["path"], rip - m["base"]))
print("  the loaded GL stack named by the same report:")
for mm in mods:
    low = mm["path"].lower()
    if any(k in low for k in ("atio6axx", "opengl32", "glu32", "dxgi", "driverstore")):
        print("    base=0x%X size=0x%X  %s" % (mm["base"], mm["size"], mm["path"]))
import sys as _s
base = m["path"].replace("\\", "/").split("/")[-1]
if base.lower() != "atio6axx.dll" or seh["fault_addr"] != 0xFFFFFFFFFFFFFFFF:
    print("  expected the fault inside atio6axx.dll reading 0xFFFFFFFFFFFFFFFF  <-- CHECK BY HAND"); _s.exit(1)
print("  recomp stack: top=%s last_func=%s" % (d["recomp_stack"]["top"], d["recomp_stack"]["last_func"]))
if d["recomp_stack"]["top"] != 0:
    print("  expected no translated 65816 frame under the fault  <-- CHECK BY HAND"); _s.exit(1)
PY
[ $? -eq 0 ] || bad=1
echo

echo "=== 7. the page-heap pair, as the box wrote and removed it ==="
show | awk '/^=== the page-heap pair/,/^=== variant F/' | grep -E 'GlobalFlag|REG_DWORD' | sed 's/^/  /'
flags=$(show | awk '/^=== the page-heap pair/,/^=== variant F/' | grep -c 'GlobalFlag    REG_DWORD    0x\(70\|2004170\)$' || true)
check "the two IFEO GlobalFlag values, standard then full" "$flags" "2"
echo

echo "=== 8. the event log, in the box's own account ==="
show | awk '/^=== what the Application event log/,/^=== registry cleanup/' | grep -E '^  --- provider:' | sed 's/^/  /'
providers=$(show | awk '/^=== what the Application event log/,/^=== registry cleanup/' | grep -c '^  --- provider:' || true)
check "providers queried" "$providers" "3"
ours=$(show | awk '/^=== what the Application event log/,/^=== registry cleanup/' | grep -c 'ShadowrunSNESRecomp' || true)
check "event-log lines naming our image (want 0)" "$ours" "0"
other=$(show | awk '/^=== what the Application event log/,/^=== registry cleanup/' | grep -c 'Faulting application name: nfs4.exe' || true)
echo "  (the same query fills up with the tester's own nfs4.exe entries: $other of them, so the"
echo "   log and the WER provider both work on this machine -- they are silent about our exe.)"
echo

echo "=== 9. cleanup, and the dumps that never appeared ==="
gone=$(show | awk '/^=== registry cleanup/,/^=== the dumps/' | grep -c 'ERROR: The system was unable to find the specified registry key or value.' || true)
check "registry keys found gone after the deletes (want 3)" "$gone" "3"
shown=$(show | awk '/^=== registry cleanup/,/^=== the dumps/' | grep -c 'HKEY_LOCAL_MACHINE' || true)
check "no IFEO/SilentProcessExit/LocalDumps key re-read as present (want 0)" "$shown" "0"
none=$(show | grep -c '^    (none)$' || true)
check "per-variant dump counts printed (none) six times" "$none" "6"
dfline=$(show | grep -c '^  dump files: 0$' || true)
check "the probe's own final dump count line" "$dfline" "1"
dumps=$(find "$raw/dumps" -type f | wc -l | tr -d ' ')
check "dump files fetched to raw/crash/dumps (want 0)" "$dumps" "0"
dcount=$(show | grep -c 'PROBE8 RESULT: complete .*dumps=0)' || true)
check "the probe's verdict says dumps=0" "$dcount" "1"
echo

echo "=== 10. what this does not say ==="
echo "  It does not attribute the crash to a line of this port's code.  The verifier pair was"
echo "  meant to turn a late heap-corruption report into a fault at the corrupting"
echo "  instruction, and it did not: E kept 0xC0000374 and F's 0xC0000421 never reached the"
echo "  framework's handler or WER, so no dump and no named instruction came from it.  What"
echo "  the round does establish, from B's own report, is a caught access violation inside"
echo "  the AMD display driver's file in the window/presenter setup, with no translated 65816"
echo "  frame under it, which places the death in window/presenter setup rather than in"
echo "  emulation.  Which presenter inside the real windows video driver is the one that"
echo "  faults is not answered here, because the video backend itself changes between the"
echo "  dying pair and the clean pair.  The exit code is not a signature either: the four"
echo "  dying configurations here print three different codes, 0xC0000374, 0xC000041D and"
echo "  0xC0000421, and which configuration crashes, not which code appears, is what"
echo "  reproduces."
echo "  One side effect to name honestly: B's caught crash made the host's own crash handler"
echo "  write crash_minidump_20261124_092124.dmp into its working directory, the shipped"
echo "  Release directory.  The probe never wrote to that tree (the exe and its"
echo "  atexit report writes are the host's own behaviour, recorded above in section 5); the"
echo "  file was left where it landed and is not in this tree."
echo
if [ "$bad" -ne 0 ]; then
  echo "CHECK BY HAND: at least one cross-check did not hold (see the lines marked above)." >&2
  exit 1
fi
echo "every cross-check held."
