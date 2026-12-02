#!/usr/bin/env bash
# Re-derive section 13: can the exe of record boot the other two editions it carries, and
# does the section 8.5 driver crash care which one booted?
#
#   tests/winprobe/witness_boot_matrix.sh > tests/out/winprobe/boot_matrix_20261124.log
#
# It reads only what probe 12 fetched read-only from the box:
#
#   raw/boot/E_boot.log            the probe's own log (UTF-16LE, PowerShell redirect)
#   raw/boot/E{U,D,S,DU,DD,DS,O}.log   one tee log per run, the run's native stderr
#   raw/boot/E{U,D,S,DU,DD,DS}_after.report.json  the run reports the host wrote for itself
#                                 (there is deliberately no EO_after.report.json)
#   raw/boot/12_edition_boot_matrix.ps1  the copy of the probe that actually ran
#   raw/boot/dumps-{DU,DD,DS}/      the 240-frame scene state dumps, 12 files each
#   raw/boot/dumps-{U,D,S,O}/       empty: those scripts contain no `dump` command
#
# plus the files in this repository that probe 12 staged onto the box:
# tests/scripts/{selfcheck.txt,selfcheck-intl.txt,boot_dump240.txt} and the three
# rom_identity files.  Every digest the box logged is recomputed here, and the WRAM
# counters are read out of the fetched .wram.bin files here, so nothing below needs
# that machine again.
#
# No wall-clock output: the log has to reproduce byte-for-byte on a later run, so no
# report timestamp is printed anywhere.  A missing input is exit 2; a check that fails
# prints CHECK BY HAND and the script exits 1, so a clean exit means every cross-check held.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
rb="$root/tests/out/winprobe/raw/boot"

plog="$rb/E_boot.log"
p12="$rb/12_edition_boot_matrix.ps1"
for tag in U D S DU DD DS O; do
  [ -f "$rb/E$tag.log" ] || { echo "MISSING RAW: $rb/E$tag.log" >&2; exit 2; }
done
for f in "$plog" "$p12" "$rb/EU_after.report.json" "$rb/ED_after.report.json" \
         "$rb/ES_after.report.json" "$rb/EDU_after.report.json" \
         "$rb/EDD_after.report.json" "$rb/EDS_after.report.json" \
         "$rb/dumps-DU/b240.wram.bin" "$rb/dumps-DD/b240.wram.bin" \
         "$rb/dumps-DS/b240.wram.bin"; do
  [ -f "$f" ] || { echo "MISSING RAW: $f" >&2; exit 2; }
done
for f in tests/winprobe/12_edition_boot_matrix.ps1 \
         tests/winprobe/run_boot_matrix_on_windows_host.sh \
         tests/scripts/selfcheck.txt tests/scripts/selfcheck-intl.txt \
         tests/scripts/boot_dump240.txt rom_identity.txt rom_identity.de.txt \
         rom_identity.sv.txt; do
  [ -f "$root/$f" ] || { echo "MISSING COMMITTED: $root/$f" >&2; exit 2; }
done

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The PowerShell redirect writes UTF-16LE with a BOM; a grep over those bytes finds
# nothing, so every read goes through here.  -c drops the odd byte that PowerShell's
# stderr re-wrapping leaves behind.
u16() {
  if [ "$(head -c 2 "$1" | od -An -tx1 | tr -d ' ')" = "fffe" ]; then
    iconv -c -f UTF-16LE -t UTF-8 "$1" | tr -d '\r' | awk 'NR==1{sub(/^\357\273\277/,"")}1'
  else
    tr -d '\r' < "$1"
  fi
}

bad=0
check() { # check <description> <got> <want>
  if [ "$2" = "$3" ]; then
    printf '  %-58s %s\n' "$1" "$2"
  else
    printf '  %-58s %s (expected %s)  <-- CHECK BY HAND\n' "$1" "$2" "$3"
    bad=1
  fi
}

# The probe log and the seven tee logs are all parsed below, and a python heredoc owns
# stdin, so convert each one up front.
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
u16 "$plog" > "$tmpd/p.txt"
for tag in U D S DU DD DS O; do u16 "$rb/E$tag.log" > "$tmpd/$tag.txt"; done

echo "Probe 12, 2026-11-24: the three ROM editions this Windows build carries, booted one at a"
echo "time from a probe-local copy of the Release tree.  Remote box: DESKTOP-8LGPMEB, Windows 10"
echo "Pro 22H2 build 19045.6466, AMD64, Ryzen 5 3400G (AMD display driver)."
echo "The shipped tree, the exe of record and the three ROM copies in C:\\SR\\dumps were read only;"
echo "everything probe 12 wrote went under C:\\SR\\probe."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$plog")" "$(hash "$plog")" "E_boot.log (the box's own probe log)"
for tag in U D S DU DD DS O; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/E$tag.log")" "$(hash "$rb/E$tag.log")" "E$tag.log (run $tag stderr)"
done
for t in U D S DU DD DS; do
  printf '  %10d B  sha256 %s  %s\n' "$(size "$rb/E${t}_after.report.json")" "$(hash "$rb/E${t}_after.report.json")" "E${t}_after.report.json"
done
printf '  %10s   %s\n' "(absent)" "EO_after.report.json -- run O wrote no run report; see section 6"
for t in DU DD DS; do
  n=$(cd "$rb/dumps-$t" && ls | wc -l | tr -d ' ')
  tot=$(cd "$rb/dumps-$t" && du -sk . | cut -f1)
  printf '  %10s   %s  dumps-%s (%s files, %s KiB)\n' "(dir)" "" "$t" "$n" "$tot"
done
for t in U D S O; do
  n=$(cd "$rb/dumps-$t" && ls -A | wc -l | tr -d ' ')
  printf '  %10s   %s  dumps-%s (%s files)\n' "(dir)" "" "$t" "$n"
done
echo
if cmp -s "$root/tests/winprobe/12_edition_boot_matrix.ps1" "$p12"; then
  echo "  byte-for-byte identical: tests/winprobe/12_edition_boot_matrix.ps1 == the copy fetched from the box"
else
  echo "  tests/winprobe/12_edition_boot_matrix.ps1 != the copy fetched from the box  <-- CHECK BY HAND"
  bad=1
fi
for f in tests/winprobe/12_edition_boot_matrix.ps1 \
         tests/winprobe/run_boot_matrix_on_windows_host.sh \
         tests/winprobe/witness_boot_matrix.sh \
         tests/scripts/selfcheck.txt tests/scripts/selfcheck-intl.txt \
         tests/scripts/boot_dump240.txt; do
  printf '  %10d B  sha256 %s  %s  non-ASCII bytes %s\n' "$(size "$root/$f")" \
    "$(hash "$root/$f")" "$f" "$(grep -c '[^ -~]' "$root/$f" || true)"
done
echo

echo "=== 1. the instruments, as staged on the box and as committed here ==="
echo "  --- the box's own lines about what it was given ---"
grep -n 'staged selfcheck\|staged boot_dump240' "$tmpd/p.txt" | sed 's/^/  /'
echo
for s in selfcheck.txt selfcheck-intl.txt boot_dump240.txt; do
  logged=$(grep "staged $s " "$tmpd/p.txt" | sed 's/.*sha256 //')
  check "sha256 the box logged for staged $s" "$logged" "$(hash "$root/tests/scripts/$s")"
done
echo "  So the scripts that ran on the box are the committed scripts, byte for byte."
echo

echo "=== 2. the three ROM copies on the box, against the three identity files ==="
echo "  --- the box's own lines about the dumps it was given ---"
sed -n '/the three ROM copies on the box/,/instruments staged/p' "$tmpd/p.txt" | sed 's/^/  /'
for k in us de sv; do
  case "$k" in
    us) idf=rom_identity.txt ;;
    *)  idf="rom_identity.$k.txt" ;;
  esac
  want=$(grep '^expected_sha256' "$root/$idf" | awk '{print $3}')
  logged=$(grep "^  $k  C:" -A2 "$tmpd/p.txt" | sed -n 's/.*sha256 \([0-9a-f]\{64\}\).*/\1/p')
  check "$k dump: digest the box logged == $idf" "$logged" "$want"
  okline=$(grep -c "vs $idf: MATCHES" "$tmpd/p.txt" || true)
  check "$k dump: the box's own MATCHES line" "$okline" "1"
done
romsflag=$(grep -o 'roms=[A-Za-z]*' "$tmpd/p.txt" | tail -1 | cut -d= -f2)
check "probe 12's own digest flag for the three ROMs" "$romsflag" "True"
echo

echo "=== 3. the seven runs, in the box's own words ==="
for tag in U D S DU DD DS O; do
  awk -v t="$tag" '/^=== run /{p=($0 ~ ("^=== run " t ":"))} p' "$tmpd/p.txt" | sed 's/^/  /'
done
echo

echo "=== 4. what each run's own report says (no timestamps are read) ==="
python3 -B - "$rb" <<'PY'
import json, sys, os
rb = sys.argv[1]
for tag in ['U', 'D', 'S', 'DU', 'DD', 'DS']:
    p = os.path.join(rb, 'E%s_after.report.json' % tag)
    d = json.load(open(p))
    msgs = [e['msg'] for e in d['breadcrumbs']['events']]
    pick = lambda pat: [m for m in msgs if pat in m]
    print('  run %s: reason=%s status.frame=%s sdl=%s/%s' % (
        tag, d['reason'], d['status']['frame'], d['sdl']['video_driver'], d['sdl']['audio_driver']))
    for m in pick('rom resolved') + pick('edition selection') + pick('renderer initialized') + pick('exit:'):
        print('      %s' % m)
    if pick('window created'):
        print('      %s' % pick('window created')[0])
PY
echo
echo "  --- the save roots the editions chose, from the same breadcrumbs ---"
python3 -B - "$rb" <<'PY'
import json, sys, os
rb = sys.argv[1]
seen = []
for tag in ['U', 'D', 'S', 'DU', 'DD', 'DS']:
    d = json.load(open(os.path.join(rb, 'E%s_after.report.json' % tag)))
    for e in d['breadcrumbs']['events']:
        if e['msg'].startswith('edition selection: ') and 'module' in e['msg']:
            seen.append((tag, e['msg'].split(': ', 1)[1]))
for tag, m in seen:
    print('  run %-3s %s' % (tag, m))
PY
echo

echo "=== 5. the instruments' own verdicts, from the native stderr tee logs ==="
echo "  --- the self-check runs: each waits on that edition's own WRAM tick counter ---"
grep -h 'script f=.* until\|script quit after' "$tmpd/U.txt" "$tmpd/D.txt" "$tmpd/S.txt" | sed 's/^/  /'
echo "  (U uses \$7E01C92 from tests/scripts/selfcheck.txt; D and S use \$7E1C76 from"
echo "   tests/scripts/selfcheck-intl.txt, the counter measured for the two translations.)"
echo "  --- the 240-frame runs: the state dump each one wrote ---"
grep -h 'script f=.* dump' "$tmpd/DU.txt" "$tmpd/DD.txt" "$tmpd/DS.txt" | sed 's/^/  /'
echo

echo "=== 6. run O: the Swedish dump on the OpenGL presenter ==="
echo "  --- everything that run left behind ---"
grep -A5 'exit code = .*0xC0000374' "$tmpd/p.txt" | sed 's/^/  /'
echo "  --- the fetched report set (there is no EO_after.report.json among them) ---"
(cd "$rb" && ls E*_after.report.json | sed 's/^/  /')
echo "  --- the last lines of that run's tee log ---"
tail -4 "$tmpd/O.txt" | sed 's/^/  /'
echo "  --- and the exit status, as the probe read it ---"
grep -E '^  O   Sweden' "$tmpd/p.txt" | sed 's/^/  /'
grep -o 'O=0x[0-9A-F]*' "$tmpd/p.txt" | tail -1 | sed 's/^/  verdict line field: /'
echo

echo "=== 7. the state dumps, read offline here ==="
python3 -B - "$rb" <<'PY'
import hashlib, json, os, struct, sys
rb = sys.argv[1]
tags = ['DU', 'DD', 'DS']
cells = {'DU': 0x1C92, 'DD': 0x1C76, 'DS': 0x1C76}
other = {'DU': 0x1C76, 'DD': 0x1C92, 'DS': 0x1C92}
print('  --- what each dump says about its own frame ---')
for t in tags:
    info = json.load(open(os.path.join(rb, 'dumps-%s' % t, 'b240.info.json')))
    regs = json.load(open(os.path.join(rb, 'dumps-%s' % t, 'b240.regs.json')))
    print('  dumps-%s info.json frame=%s fb=%dx%s sram_size=%s | regs.json frame=%s inidisp=%d bgmode=%d' % (
        t, info['frame'], info['fb_width'], info['fb_height'], info['sram_size'],
        regs['frame'], regs['inidisp'], regs['bgmode']))
print('  --- the WRAM tick cells, read out of the fetched b240.wram.bin ---')
for t in tags:
    w = open(os.path.join(rb, 'dumps-%s' % t, 'b240.wram.bin'), 'rb').read()
    a = struct.unpack_from('<H', w, cells[t])[0]
    b = struct.unpack_from('<H', w, other[t])[0]
    print('  dumps-%s  wram[0x%04X] = %3d (that edition\'s counter)   wram[0x%04X] = %3d (the other one)' % (
        t, cells[t], a, other[t], b))
print('  --- per-file digests: which dumps agree across the three editions ---')
names = sorted(os.listdir(os.path.join(rb, 'dumps-DU')))
for name in names:
    h = {}
    for t in tags:
        p = os.path.join(rb, 'dumps-%s' % t, name)
        h[t] = hashlib.sha256(open(p, 'rb').read()).hexdigest()
    if h['DU'] == h['DD'] == h['DS']:
        cls = 'identical in all three'
    elif h['DD'] == h['DS']:
        cls = 'DD == DS, DU differs'
    elif h['DU'] == h['DD'] or h['DU'] == h['DS']:
        cls = 'two of three agree'
    else:
        cls = 'all three differ'
    print('  %-20s %s' % (name, cls))
for t in tags:
    print('  dumps-%s wram[0x%04X]=%d' % (t, cells[t], struct.unpack_from(
        '<H', open(os.path.join(rb, 'dumps-%s' % t, 'b240.wram.bin'), 'rb').read(), cells[t])[0]))
print('  --- the framebuffer dumps: how much of the picture actually varies ---')
for t in tags:
    b = open(os.path.join(rb, 'dumps-%s' % t, 'b240.fb.bgrx'), 'rb').read()
    seen = set(b[i:i + 4] for i in range(0, len(b), 4))
    print('  dumps-%s fb.bgrx %d B, %d distinct pixel values, uniform field: %s' % (
        t, len(b), len(seen), 'yes' if len(seen) == 1 else 'no'))
PY
echo

echo "=== 8. the shipped tree, before and after, as the probe read it ==="
grep -E 'shipped config.ini|shipped rom.cfg|exe of record|files in the shipped Release dir|rel-ed removed|copied exe equals' "$tmpd/p.txt" | sed 's/^/  /'
echo "  --- the before/after pairs, compared here ---"
# The probe labels the same file twice: "X, before"/"X (read-only)" at the top and
# "X, after" at the bottom.  Both lines are pulled out here and compared.
for what in 'exe of record' 'shipped config.ini' 'shipped rom.cfg'; do
  before=$(grep -F "  $what" "$tmpd/p.txt" | grep -m1 -E 'before|\(read-only\)' | sed 's/.*sha256 //')
  after=$(grep -F "$what, after" "$tmpd/p.txt" | sed 's/.*sha256 //')
  check "digest identical before and after: $what" "$before" "$after"
done
check "the copy exe equals the exe of record" "$(grep -o 'copied exe equals exe of record: [A-Za-z]*' "$tmpd/p.txt" | cut -d' ' -f7)" "True"
check "the probe removed its copy" "$(grep -c 'rel-ed removed' "$tmpd/p.txt" || true)" "1"
check "the probe's verdict line appears once" "$(grep -c '^PROBE12 RESULT: complete' "$tmpd/p.txt" || true)" "1"
echo

echo "=== 9. what this round establishes, and what it does not ==="
echo "  It establishes, off one machine and off the shipped tree: the exe of record links three"
echo "  program modules and its digest gate accepts all three box dumps; the Swedish dump selects"
echo "  'sv (Shadowrun (Sweden)), module shadowrun-sv, saves saves/sv', reaches SnesInit ok, runs"
echo "  276 to 278 host frames under the international self-check, and its own WRAM tick counter is"
echo "  already non-zero at f=11 and reads 218 at frame 240 -- so the Swedish image is executing on"
echo "  Windows, which is the first time that has been measured here.  The German dump does the same"
echo "  on the same instrument (f=10, and 219 at frame 240), and the USA dump does it on its own"
echo "  counter at \$7E01C92 (f=10, and 220 at frame 240)."
echo "  It does not show the Swedish build is correct: only two memory cells and the PPU register"
echo "  block were read, the two translations render an identical frame at f240 (their vram, cgram,"
echo "  oam and fb bytes agree, which is consistent with a screen that carries no text yet), and no"
echo "  gameplay route was run, so nothing here compares the Swedish edition against an oracle."
echo "  Run O is not a decoded crash either: it ended at 0xC0000374 with no run report, no crash_*"
echo "  file in the copy and no state dump, which is the same unreachable-post-mortem shape sections"
echo "  10 and 11 recorded for the USA dump.  A tee log's last surviving line is not proof of what the"
echo "  process printed last, so this round says only that the OpenGL presenter fails on the Swedish"
echo "  dump too, and that which edition booted did not change that."
echo "  The counter cells also carry a warning this round measured rather than assumed: reading the"
echo "  USA cell in a German or Swedish dump gives 0, and reading the translation cell in a USA dump"
echo "  gives 0, so an instrument aimed at the wrong edition fails silently as a timeout, and the"
echo "  named wram cells in a run report are USA-anchored for every edition."
echo "  Two measurement costs are recorded because they changed what is quoted here.  The first pass"
echo "  of this probe deleted the dump directory and never made it again, so every dump line read"
echo "'partial' with nothing written; the probe now makes the directory.  And a run that dies without"
echo "  reaching its exit reporter leaves the previous run's report on disk, which was fetched as"
echo "  run O's report on the first pass; the probe now deletes each run's report before the run and"
echo "  clears its own report copies first.  The pass recorded here is the one whose probe copy is"
echo "  byte-identical to tests/winprobe/12_edition_boot_matrix.ps1."
echo
if [ "$bad" -ne 0 ]; then
  echo "CHECK BY HAND: at least one cross-check did not hold (see the lines marked above)." >&2
  exit 1
fi
echo "every cross-check held."
