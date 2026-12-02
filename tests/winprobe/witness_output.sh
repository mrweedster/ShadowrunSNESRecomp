#!/usr/bin/env bash
# Re-derive the witness for probe 9: which presenter the section 8.5 crash needs.
#
#   tests/winprobe/witness_output.sh > tests/out/winprobe/output_20261124.log
#
# It reads only what run_output_on_windows_host.sh fetched into
# tests/out/winprobe/raw/output/: the probe's own log, the two variant logs, the
# three report copies, and the copy of the probe that ran there.  It also reads
# raw/crash/HD_after.report.json, because probe 9's pre-run report copy is that
# same file and the chain between the two probes should close here.
#
# No wall-clock output of its own: the log has to reproduce byte-for-byte on a
# later run.  A missing input is exit 2; a check that fails prints CHECK BY HAND
# and the script exits 1, so a clean exit means every cross-check held.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
raw="$root/tests/out/winprobe/raw/output"
crash="$root/tests/out/winprobe/raw/crash"
log="$raw/O_output.log"
[ -f "$log" ] || { echo "MISSING RAW: $log" >&2; exit 2; }
for f in 09_output_method_bisection.ps1 O0_before.report.json OH_after.report.json \
         OG_after.report.json OH.log OG.log; do
  [ -f "$raw/$f" ] || { echo "MISSING RAW: $raw/$f" >&2; exit 2; }
done
[ -f "$crash/HD_after.report.json" ] || { echo "MISSING RAW: $crash/HD_after.report.json" >&2; exit 2; }

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }
u16() {
  if [ "$(head -c 2 "$1" | od -An -tx1 | tr -d ' ')" = "fffe" ]; then
    iconv -c -f UTF-16LE -t UTF-8 "$1" | tr -d '\r'
  else
    tr -d '\r' < "$1"
  fi
}
show() { u16 "$log"; }

# The pair check below parses the whole log, so keep one converted copy for it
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

echo "Probe 9, 2026-11-24: one config line apart on a probe-local copy of the Release tree."
echo "Remote box: DESKTOP-8LGPMEB, Windows 10 Pro 10.0.19045, AMD64, Ryzen 5 3400G (AMD display driver)."
echo "The shipped Release directory, its config.ini and the exe of record are only read and hashed;"
echo "the runs happen in C:\\SR\\probe\\rel-soft, a copy the probe removes again."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$log")" "$(hash "$log")" "O_output.log (the box's own log)"
for f in O0_before OH_after OG_after; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/$f.report.json")" "$(hash "$raw/$f.report.json")" "$f.report.json"
done
for f in OH OG; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/$f.log")" "$(hash "$raw/$f.log")" "$f.log (variant log)"
done
printf '  %10d B  sha256 %s  %s\n' "$(size "$raw/09_output_method_bisection.ps1")" "$(hash "$raw/09_output_method_bisection.ps1")" "09_output_method_bisection.ps1 (the copy that ran)"
if cmp -s "$raw/09_output_method_bisection.ps1" "$root/tests/winprobe/09_output_method_bisection.ps1"; then
  echo "    cmp: the probe that ran there == tests/winprobe/09_output_method_bisection.ps1"
else
  echo "    cmp: THE PROBE THAT RAN IS NOT THE COMMITTED ONE  <-- CHECK BY HAND"; bad=1
fi
ascii=$(LC_ALL=C grep -c '[^ -~]' "$raw/09_output_method_bisection.ps1" || true)
check "non-ASCII bytes in the probe that ran (want 0)" "$ascii" "0"
title=$(show | sed -n '1p' | tr -d '\357\273\277')
check "the log's title line" "$title" "=== probe 9: OpenGL vs software output for the section 8.5 crash, 2026-11-24 ==="
echo

echo "=== 1. the shipped tree is the same tree before and after ==="
show | grep -E '^  (exe of record|shipped config\.ini)' | sed 's/^/  /'
exe_before=$(show | awk '/^  exe of record, before/{print $NF}')
exe_after=$(show | awk '/^  exe of record, after/{print $NF}')
cfg_before=$(show | awk '/^  shipped config\.ini \(read-only\)/{print $NF}')
cfg_after=$(show | awk '/^  shipped config\.ini, after/{print $NF}')
check "exe of record: digest before == digest after" "$exe_after" "$exe_before"
check "exe of record is the exe of record" "$exe_before" "35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9"
check "shipped config.ini: digest before == digest after" "$cfg_after" "$cfg_before"
check "shipped config.ini digest" "$cfg_before" "c3a51b1e7049b39a463e0b128136b0ec2161faedbbe16cfef96aca7d74e870a1"
copyexe=$(show | awk '/copied exe \(must match record\)/{print $NF}')
check "the copied exe carries the record digest" "$copyexe" "$exe_before"
eq=$(show | grep -c '^  copied exe equals exe of record: True$' || true)
check "the box's own equality line" "$eq" "1"
echo "  what the shipped [Graphics] section holds around the knob (Renderer absent -> Auto):"
show | awk '/shipped config \[Graphics\]\/Renderer lines/,/the shipped report timestamp now/' | sed 's/^/  /'
echo

echo "=== 2. the pair: the run lines, the table, and the probe's verdict ==="
show | grep -E '^=== variant [GH]|^  exit code = |renderer initialized|Renderer =' | sed 's/^/  /'
show | awk '/^=== the pair in one table/,/^PROBE9 RESULT/' | sed 's/^/  /'
python3 - "$tmpd/box-log.txt" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace").lstrip("\ufeff")
runs = {m.group(1): m.group(2).upper().replace("0X", "0x")
        for m in re.finditer(r"^=== variant ([GH]):[^\n]*\n  exit code = -?\d+  \(as status: (0x[0-9A-Fa-f]{8})\)", text, re.M)}
table = {m.group(1): m.group(2).upper().replace("0X", "0x")
         for m in re.finditer(r"^  ([GH])  copy, [^\n]*?exit (0x[0-9A-Fa-f]{8})$", text, re.M)}
verdict = dict(re.findall(r"([GH])=(0x[0-9A-Fa-f]{8})",
                          re.search(r"^PROBE9 RESULT: complete \(([^)]*)\)", text, re.M).group(1)))
bad = 0
for k in sorted(set(runs) | set(table) | set(verdict)):
    agree = runs.get(k) == table.get(k) == verdict.get(k)
    print("  variant %s: run %s  table %s  verdict %s  %s" % (
        k, runs.get(k), table.get(k), verdict.get(k), "agree" if agree else "<-- CHECK BY HAND"))
    bad += 0 if agree else 1
want = {"H": "0xC0000005", "G": "0x00000000"}
for k in sorted(want):
    if verdict.get(k) != want[k]:
        print("  variant %s exited %s, this witness expects %s  <-- CHECK BY HAND" % (k, verdict.get(k), want[k]))
        bad += 1
sys.exit(1 if bad else 0)
PY
[ $? -eq 0 ] || bad=1
echo

echo "=== 3. what each variant's own log reached ==="
for f in OH OG; do
  printf '  --- %s: host and script lines, in order\n' "$f"
  u16 "$raw/$f.log" | grep -E '^\[host |^script f=|^\*\*\* |^Recomp call stack' | sed 's/^/      /'
done
gsoft=$(u16 "$raw/OG.log" | grep -c '^\[host .*renderer initialized: sdl-software$' || true)
check "G's log says the software presenter came up" "$gsoft" "1"
gquit=$(u16 "$raw/OG.log" | grep -c 'exit: script quit after 0 frames' || true)
check "G exited on its own script quit" "$gquit" "1"
hren=$(u16 "$raw/OH.log" | grep -c 'renderer initialized' || true)
check "H never reached the renderer line (want 0)" "$hren" "0"
hseh=$(u16 "$raw/OH.log" | grep -c '^\*\*\* SEH CRASH code=0xC0000005' || true)
check "H's log carries the framework's own SEH line" "$hseh" "1"
nav=$(u16 "$raw/OH.log" | grep -c "not available in this build" || true)
check "the host did not reject the Renderer=opengl value (want 0)" "$nav" "0"
echo "  (Renderer=opengl is a real choice in this build: host_main.c puts it in the"
echo "   renderer list at :632 and maps it to the framework's GL presenter at :673.)"
echo "  (H died before the window-created breadcrumb (:3883) while A/B/E/F in evidence section 10"
echo "   died after it and before the renderer line (:3891): the window/presenter setup is"
echo "   the region, and the exact instruction inside it moves from run to run.)"
echo

echo "=== 4. the reports: the chain from probe 8, and the crash report's own record ==="
python3 - "$raw" "$crash" <<'PY'
import json, pathlib, sys
raw, crash = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
o0 = (raw / "O0_before.report.json").read_bytes()
hd = (crash / "HD_after.report.json").read_bytes()
print("  probe 9's pre-run report copy == probe 8's last clean (variant D) report copy: %s"
      % ("yes" if o0 == hd else "NO  <-- CHECK BY HAND"))
d0 = json.loads(o0)
print("  its timestamp: %s (reason=%s)" % (d0.get("timestamp"), d0.get("reason")))
for name in ("OH_after", "OG_after"):
    d = json.loads((raw / (name + ".report.json")).read_text(encoding="utf-8"))
    seh = d.get("seh")
    print("  %-10s timestamp=%s reason=%-6s frame=%s seh=%s" % (
        name, d.get("timestamp"), d.get("reason"), (d.get("status") or {}).get("frame"),
        "None" if seh is None else "code=0x%X rip=0x%X fault=0x%X access=%s last_recomp=%s" % (
            seh["code"], seh["address"], seh["fault_addr"], seh.get("access"),
            seh.get("last_recomp_func"))))
    exe = d["modules"][0]["path"]
    print("  %-10s module[0] (where the run started from): %s" % ("", exe))
    bad = 0
    if "rel-soft" not in exe.lower():
        print("    %s was reported by a run outside the probe-local copy  <-- CHECK BY HAND" % name); bad = 1
    if name == "OH_after" and (seh is None or seh["code"] != 0xC0000005
                               or seh["fault_addr"] != 0xFFFFFFFFFFFFFFFF
                               or seh.get("last_recomp_func") != "(none)"):
        print("    OH_after should carry a read-at-(-1) AV with no 65816 frame  <-- CHECK BY HAND"); bad = 1
    if name == "OG_after" and seh is not None:
        print("    OG_after carries an seh record although G exited 0  <-- CHECK BY HAND"); bad = 1
    sys.exit(1 if bad else 0)
PY
[ $? -eq 0 ] || bad=1
echo
python3 - "$raw/OH_after.report.json" <<'PY'
import json, pathlib, sys
d = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
seh, mods = d["seh"], d["modules"]
rip = seh["address"]
hit = [m for m in mods if m["base"] <= rip < m["base"] + m["size"]]
if not hit:
    print("  the faulting address is inside none of the loaded modules  <-- CHECK BY HAND"); sys.exit(1)
m = hit[0]
print("  H's caught fault: rip=0x%X is %s + 0x%X" % (rip, m["path"], rip - m["base"]))
print("  (the probe 8 witness derives the same module for its variant B, at another")
print("   offset, reading the same -1)")
base = m["path"].replace("\\", "/").split("/")[-1]
if base.lower() != "atio6axx.dll":
    print("  expected the fault inside atio6axx.dll  <-- CHECK BY HAND"); sys.exit(1)
print("  recomp stack: top=%s last_func=%s" % (d["recomp_stack"]["top"], d["recomp_stack"]["last_func"]))
bc = d["breadcrumbs"]["events"]
print("  the host's last breadcrumbs before the crash:")
for b in bc[-4:]:
    print("    t=%4dms  %s" % (b["t_ms"], b["msg"]))
PY
[ $? -eq 0 ] || bad=1
echo

echo "=== 5. the minidump H wrote, and where it went ==="
show | grep -E 'minidump' | sed 's/^/  /'
u16 "$raw/OH.log" | grep -E 'minidump' | sed 's/^/    log: /'
local_dumps=$(find "$raw" -name '*.dmp' | wc -l | tr -d ' ')
check "no .dmp file came back with this fetch (want 0)" "$local_dumps" "0"
echo "  (the host wrote the minidump to the run's working directory, the probe-local copy;"
echo "   the probe removes that copy, so that minidump is gone -- the report above is what"
echo "   survived.  Evidence section 10's variant B wrote one into the shipped Release"
echo "   directory, which the probe 8 fetch did not copy; it is still on the box, named"
echo "   in that witness.  Nothing in this tree needs them.)"
echo

echo "=== 6. cleanup, in the box's own words ==="
show | awk '/^=== cleanup/,/^=== the pair/' | sed 's/^/  /'
rm_line=$(show | grep -c '^  rel-soft removed$' || true)
check "the probe-local copy is gone again" "$rm_line" "1"
echo

echo "=== 7. the two labels this pair prints, and the codes on the table ==="
u16 "$raw/OG.log" | grep 'renderer initialized' | sed 's/^/    G: /'
g_soft=$(u16 "$raw/OG.log" | grep -c 'renderer initialized: sdl-software' || true)
check "G's presenter label is sdl-software" "$g_soft" "1"
h_rend=$(u16 "$raw/OH.log" | grep -c 'renderer initialized' || true)
check "H prints no renderer line at all (want 0)" "$h_rend" "0"
no_key=$(show | awk '/shipped config/,/probe-local copy/' | grep -c 'Renderer = ' || true )
check "the shipped config.ini carries no plain Renderer key (want 0)" "$no_key" "0"
echo "  (what the box prints when no Renderer key is set at all is the label sdl: the probe 8"
echo "   witness gives that line for its two clean runs on the dummy driver, HC and HD.  This"
echo "   pair moves only the presenter: both sides run the windows video driver and the"
echo "   wasapi audio client, as the run lines in section 2 show.)"
echo "  exit codes printed here: H 0xC0000005, G 0x00000000.  Evidence section 10 printed"
echo "  0xC0000374, 0xC000041D and 0xC0000421 for the same real-driver condition, so the code"
echo "  is not what identifies the failure; the configuration is."
echo

echo "=== 8. what this does not say ==="
echo "  One caught crash is one caught crash: the fault inside atio6axx.dll is witnessed once"
echo "  here and once in evidence section 10 (variant B), and only for the configurations that"
echo "  let the framework's filter run at all.  The 0xC0000374 exits (A/E, and evidence"
echo "  section 8.5 before them) carry no fault record anywhere, and the claim that they are"
echo "  the same driver failure surfacing through ntdll's corruption-exit path is an inference"
echo "  from the configuration matrix, not a witnessed instruction address.  And nothing here"
echo "  says why the driver faults: the SSH/console-session state of the display device is the"
echo "  consistent condition (the tester's own console session ran video=windows audio=wasapi"
echo "  for 3,366 frames, evidence section 2), and that remains the open half."
echo
if [ "$bad" -ne 0 ]; then
  echo "CHECK BY HAND: at least one cross-check did not hold (see the lines marked above)." >&2
  exit 1
fi
echo "every cross-check held."
