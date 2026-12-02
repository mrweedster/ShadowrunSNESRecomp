#!/usr/bin/env bash
# Re-derive section 20: how far one configuration's caught rate moves inside one pass of one probe
# revision (sixty runs of the sections 18/19 control cell in six blocks of ten, twenty-four runs with
# the dummy audio client, twelve runs of the software presenter, twelve runs of that same software
# cell with the port's own crash-test hook in force), and what the twenty-eight post-mortems that
# pass caught say when each is read against its own module records.
#
#   tests/winprobe/witness_rate_and_audio_cell.sh > tests/out/winprobe/rate_and_audio_cell_20261126.log
#
# It reads only what probe 19 fetched read-only from the box (tests/out/winprobe/raw/ratecell/**),
# the probe and driver files committed beside it, the exe of record and the driver file that earlier
# sections already pinned, and files this repository itself holds.  It needs no box, no network and
# no debugger: every read is a digest, a byte compare, a stdlib Python parse, or this host's objdump.
#
#   raw/ratecell/p19_session.log              the probe's own log of its one pass (UTF-16LE)
#   raw/ratecell/19_rate_and_audio_cell.ps1   the copy of the probe that ran, fetched back
#   raw/ratecell/{A1..A60,B1..B24,C1..C12,D1..D12}.log       one tee log per run
#   raw/ratecell/<tag>.report.json            the report copies the probe made (40 of them)
#   raw/ratecell/p19crash/<tag>/crash_*       the post-mortem block each caught run harvested (28)
#   raw/ratecell/pe/ShadowrunSNESRecomp.exe   the copy of the exe of record this pass staged and scanned
#   raw/pe/atio6axx.dll                       the driver file sections 12/14/15/16/18/19 pinned
#
# Exit 0 means every number below was recomputed on this host from the fetched bytes and agreed with
# the box's own words for the same pass.  No CHECK BY HAND finding.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
rb="$root/tests/out/winprobe/raw/ratecell"
pe="$root/tests/out/winprobe/raw/pe"
ati="$pe/atio6axx.dll"
plog="$rb/p19_session.log"
pfetched="$rb/19_rate_and_audio_cell.ps1"
pcommitted="$root/tests/winprobe/19_rate_and_audio_cell.ps1"
drv="$root/tests/winprobe/run_rate_and_audio_cell_on_windows_host.sh"
peexe="$rb/pe/ShadowrunSNESRecomp.exe"
instr="$root/tests/scripts/selfcheck.txt"

for f in "$plog" "$pfetched" "$pcommitted" "$drv" "$peexe" "$ati" "$instr" \
         "$root/tests/winprobe/minidump_report.py" "$root/tests/winprobe/pe_function.py"; do
  [ -f "$f" ] || { echo "MISSING: $f" >&2; exit 2; }
done
command -v objdump >/dev/null || { echo "MISSING TOOL: objdump (section 7)" >&2; exit 2; }

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# PowerShell's redirect and Tee-Object both write UTF-16LE with a BOM, and the probe read its own tee
# logs back with Get-Content, so the same decode has to happen here for line counts to mean the same
# thing across the two readings.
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
    printf '  %-84s %s\n' "$1" "$2"
  else
    printf '  %-84s %s (expected %s)  <-- CHECK BY HAND\n' "$1" "$2" "$3"
    bad=1
  fi
}

tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
u16 "$plog" > "$tmpd/rec.txt"

echo "=== 1. the pass this witness reads, and the bytes it pins that pass to ==="
printf '  session log lines (UTF-16LE decoded)                                %s\n' "$(wc -l < "$tmpd/rec.txt" | tr -d ' ')"
printf '  files in the fetch                                                  %s\n' "$(find "$rb" -type f | wc -l | tr -d ' ')"
printf '  per-run tee logs in the fetch                                       %s\n' "$(find "$rb" -maxdepth 1 -name '[A-D]*.log' | wc -l | tr -d ' ')"
printf '  report copies in the fetch                                          %s\n' "$(find "$rb" -maxdepth 1 -name '[A-D]*.report.json' | wc -l | tr -d ' ')"
printf '  post-mortem directories, and the ones holding a file                %s / %s\n' \
  "$(find "$rb/p19crash" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')" \
  "$(find "$rb/p19crash" -type f -exec dirname {} \; | sort -u | wc -l | tr -d ' ')"
printf '  minidumps and crash_report json files harvested                     %s / %s\n' \
  "$(find "$rb/p19crash" -name 'crash_*.dmp' | wc -l | tr -d ' ')" \
  "$(find "$rb/p19crash" -name 'crash_*.json' | wc -l | tr -d ' ')"
printf '  bytes in the fetch                                                  %s\n' "$(find "$rb" -type f -exec wc -c {} + | tail -1 | tr -s ' ' | cut -d' ' -f2)"
echo
check "the probe the box ran is byte-for-byte the probe committed beside this witness" \
  "$(cmp "$pfetched" "$pcommitted" && echo identical)" "identical"
printf '  %-84s %s\n' "sha256 of that probe file" "$(hash "$pcommitted")"
printf '  %-84s %s\n' "lines / bytes of that probe file" \
  "$(wc -l < "$pcommitted" | tr -d ' ') / $(size "$pcommitted")"
printf '  %-84s %s\n' "sha256 of the driver that staged, ran and fetched this pass" "$(hash "$drv")"
echo
before=$(sed -n 's/^  exe of record, before  *\([0-9]*\) B  sha256 \([0-9a-f]*\).*/\1 \2/p' "$tmpd/rec.txt")
after=$(sed -n 's/^  exe of record, after   *\([0-9]*\) B  sha256 \([0-9a-f]*\).*/\1 \2/p' "$tmpd/rec.txt")
printf '  %-84s %s\n' "the shipped exe of record, as the pass hashed it at its start" "$before"
printf '  %-84s %s\n' "the shipped exe of record, as the pass hashed it at its end" "$after"
check "the exe of record hashed at the start of the pass and at the end of it" "$before" "$after"
check "the exe copy the driver fetched back is that same file, byte for byte" \
  "$(size "$peexe") $(hash "$peexe")" "$before"
printf '  %-84s %s\n' "copies whose staged exe the pass reports as equal to the record" \
  "$(grep -c 'copied exe equals exe of record: True' "$tmpd/rec.txt")"
check "and the pass made one such copy for each of its eleven cell blocks" \
  "$(grep -c '^  --- the copy rel-p19' "$tmpd/rec.txt")" "11"
inst=$(sed -n 's/^  staged selfcheck.txt  *\([0-9]*\) B  sha256 \([0-9a-f]*\).*/\1 \2/p' "$tmpd/rec.txt" | head -1)
printf '  %-84s %s\n' "the scripted-input instrument, as the pass hashed it" "$inst"
check "that instrument is the file this repository holds" "$(size "$instr") $(hash "$instr")" "$inst"
printf '  %-84s %s\n' "ROM identity lines the pass hashed for its own reads" \
  "$(sed -n '/=== the ROM copies this round uses/,/^$/p' "$tmpd/rec.txt" | grep -c 'sha256')"
echo "  The pass read the ROMs by digest only and copied no ROM byte out of C:\\SR\\dumps, so the"
echo "  fetch holds no ROM bytes for this witness to re-hash; the pass's own digest lines are quoted"
echo "  where section 4 needs them."
echo
printf '  %-84s %s\n' "driver file this witness reads for the caught captures (sections 12/14/15/16/18/19)" \
  "$(size "$ati") B $(hash "$ati")"

# ---------------------------------------------------------------------------------------------
# One harvest pass over the pass log and the fetched files.  Everything the later sections assert is
# read here: the box's own table row for each run, the same run's own block inside the log, and the
# fetched bytes for that run (tee log, report copy, harvested post-mortem block).
# ---------------------------------------------------------------------------------------------
python3 -B - "$tmpd/rec.txt" "$rb" "$tmpd" <<'PY'
import hashlib, json, os, re, sys

rec, rb, tmpd = sys.argv[1], sys.argv[2], sys.argv[3]
# Some lines reach the fetched log with a stray carriage return inside them (Tee-Object wrote the
# stream and the probe appended lines from other sources); strip every \r so line-anchored patterns
# mean the same thing here as they do in the shell sections that read the same decoded text.
lines = [l.replace('\r', '') for l in open(rec, encoding='utf-8').read().split('\n')]

ROW = re.compile(
    r'^  (?P<tag>[A-D][0-9]+)\s+(?P<cond>\w+)\s+(?P<block>\w+)\s+(?P<copy>\S+)\s+USA selfcheck\.txt'
    r' Renderer=(?P<rendcfg>\S+) windows video \+ (?P<audio>\S+)\s+crash-test (?P<ct>[-\w]+|\(unset\))'
    r'\s+exit (?P<exit>0x[0-9A-F]+)\s+SHAPE (?P<shape>dump \+ report|dump only|report only|nothing)'
    r'\s+minidumps \[(?P<dmp>[^\]]*)\] B heads \[(?P<head>[^\]]*)\]\s+crash json \[(?P<j>[^\]]*)\] B'
    r'\s+run report (?P<rep>yes|no)\s+breadcrumbs (?P<bc>-?\d+) minidump-written (?P<bcmd>-?\d+)'
    r' CRASH_TEST-named (?P<bcct>-?\d+)\s+banner (?P<banner>\d+) seh (?P<seh>\S+) fault (?P<fault>\S+)'
    r'\s+writer breadcrumb in output (?P<bcw>[-\w:./]+)\s+trail raw/own (?P<traw>\d+)/(?P<town>\d+)'
    r'\s+crash before/after (?P<cb>\d+)/(?P<ca>\d+)'
    r'\s+saves (?P<sb>\d+)/(?P<sbb>\d+) B -> (?P<sa>\d+)/(?P<sba>\d+) B'
    r'\s+wer (?P<wb>\d+)->(?P<wa>\d+) shadowrun-named (?P<whb>\d+)->(?P<wha>\d+)'
    r'\s+window (?P<win>yes|no) (?P<flags>\S+)\s+quit frames (?P<frames>\S+)'
    r'\s+renderer (?P<rend>.*?) sdl (?P<sdl>video=\S+ audio=\S+)\s+loop (?P<loop>\d+) ct-fire (?P<ctf>\d+)\s*$')
SHAPE = re.compile(
    r'^\s+SHAPE of (?P<tag>[A-D][0-9]+) : exit (?P<exit>0x[0-9A-F]+)\s+banner lines (?P<banner>\d+)'
    r'\s+minidump\(s\) \[(?P<dmp>[^\]]*)\] B, heads \[(?P<head>[^\]]*)\]\s+crash_report json \[(?P<j>[^\]]*)\] B'
    r'\s+run report on disk (?P<rep>yes|no)\s+breadcrumbs in report (?P<bc>-?\d+)'
    r'\s+minidump-written breadcrumbs in report (?P<bcmd>-?\d+)'
    r'\s+CRASH_TEST breadcrumbs in report (?P<bcct>-?\d+)'
    r'\s+writer breadcrumb printed in output: (?P<bcw>[-\w:./]+)'
    r'\s+window created line: (?P<win>yes|no) (?P<flags>\S+)\s+quit frames (?P<frames>\S+)'
    r'\s+renderer (?P<rend>.*?)\s+sdlinit (?P<sdl>video=\S+ audio=\S+)'
    r'\s+main-loop lines (?P<loop>\d+)\s+crash-test firing lines (?P<ctf>\d+)\s+SHAPE (?P<shape>.+?)\s*$')

row, blk, blocks = {}, {}, {}
tag_re = re.compile(r'^=== run ([A-D][0-9]+) ')
cur = None
for ln in lines:
    m = ROW.match(ln)
    if m:
        row[m['tag']] = m.groupdict()
        continue
    m = SHAPE.match(ln)
    if m:
        blk[m['tag']] = m.groupdict()
        continue
    m = tag_re.match(ln)
    if m:
        cur = m.group(1)
        blocks[cur] = [ln]
        continue
    if ln.startswith('=== '):
        cur = None
    if cur is not None:
        blocks[cur].append(ln)

ORDER = [ROW.match(l)['tag'] for l in lines if ROW.match(l)]

# Detail lines inside one run's block: what the box held in force and what it counted around the run.
DET = {
    'block_of':   re.compile(r'^=== run ([A-D][0-9]+) \(condition (\w+), block (\w+), copy (\S+)\): (.*)$'),
    'cfgrend':    re.compile(r'^  config Renderer key in force at run time: (\S+) \(this run asked for (\S+)\)'),
    'cfgcount':   re.compile(r'^  Renderer lines in that section: (\d+)$'),
    'envline':    re.compile(r'^  SDL_VIDEODRIVER=(\S+)  SDL_AUDIODRIVER=(\S+)  SNESRECOMP_CRASH_TEST=(\S+)$'),
    'exitline':   re.compile(r'^  exit code = (-?\d+)  \(as status: (0x[0-9A-F]+)\)$'),
    'trail':      re.compile(r"^  --- the trail this run left in its tee log: raw lines (\d+), the port's own lines (\d+)"),
    'last':       re.compile(r'^  last raw line of the tee log: (.*)$'),
    'brought':    re.compile(r'^  what this run reported it brought up: renderer initialized (.*?); SDL init line (.*?);'
                             r' entering main loop lines (\d+); crash-test firing lines (\d+)$'),
    'crashfiles': re.compile(r'^  crash_\* in the copy before this run: (\d+) file\(s\);  after: (\d+) file\(s\)$'),
    'saves':      re.compile(r'^  saves before this run: (\d+) file\(s\) (\d+) B;  after: (\d+) file\(s\) (\d+) B$'),
    'wer':        re.compile(r'^  WER report dirs before/after this run: (\d+) -> (\d+);  named shadowrun: (\d+) -> (\d+)$'),
    'pcount':     re.compile(r'^  post-mortem files harvested for ([A-D][0-9]+) : (\d+)$'),
    'rptreason':  re.compile(r'^    report: reason=(\S+) status\.frame=(\d+)$'),
    'rptseh1':    re.compile(r'^    report seh: code=(0x[0-9A-F]+) address=(0x[0-9A-F]+)$'),
    'rptseh2':    re.compile(r'^    report seh: access=(\w+) fault_addr=(\d+) last_recomp_func=(.*)$'),
    'rptbc':      re.compile(r'^    report breadcrumbs: (\d+) recorded, write_idx (\d+)$'),
    'rptlast':    re.compile(r"^    report's last breadcrumb: t=(\d+) (.*)$"),
    'rptwin':     re.compile(r'^    report breadcrumbs containing window created: (\d+)$'),
    'rptmd':      re.compile(r'^    report breadcrumbs containing minidump written: (\d+)$'),
    'rptct':      re.compile(r'^    report breadcrumbs naming CRASH_TEST: (\d+)$'),
}
detail = {}
# re.M because each pattern is searched inside the whole block of a run (the block header and all
# its detail lines joined with newlines), so ^ and $ have to mean "start/end of a line".
for t, b in blocks.items():
    txt = '\n'.join(b)
    e = {}
    for k, rx in DET.items():
        m = re.compile(rx.pattern, re.M).search(txt)
        if k == 'block_of':
            e['block_of'] = m.groups()
            e['cond'], e['block'], e['copydesc'] = m.group(2), m.group(3), m.group(4)
        elif m:
            e[k] = m.groups()
    e['harvest'] = len(re.findall(r'^  harvested for %s :' % t, txt, re.M))
    e['copyafter'] = len(re.findall(r'^    crash_\* in the copy after this run : \S', txt, re.M))
    e['copynone'] = len(re.findall(r'^    crash_\* in the copy after this run : none$', txt, re.M))
    e['trail_lines'] = [l[11:].rstrip() for l in b if l.startswith('    trail | ')]
    e['banner_lines'] = [l[4:].rstrip() for l in b if l.startswith('    seh banner: ')]
    detail[t] = e

# The fetched bytes: what each run's own files say.
OWN = re.compile(r'^(\[host |\[Launcher\]|\[snes_load\]|\[shadowrun\]|\[Keybinds\]|mods:|Failed to create window)')
def u16lines(path):
    data = open(path, 'rb').read()
    txt = data[2:].decode('utf-16-le', 'replace') if data[:2] == b'\xff\xfe' else data.decode('utf-8', 'replace')
    parts = re.split(r'\r\n|\n|\r', txt)
    if parts and parts[-1] == '':
        parts.pop()
    return [p.replace('\ufeff', '') for p in parts]

files = {}
for t in ORDER:
    f = {}
    raw = u16lines('%s/%s.log' % (rb, t))
    # The probe's Get-Content hands back every line of the tee log, blank ones included, and that
    # is what its "raw lines" count means.  Its "own lines" count runs the [host/.../mods: prefix
    # filter over those same lines; a blank line can never pass that filter, so filtering blanks
    # out first changes nothing there.
    logLines = [l for l in raw if l.strip() != '']
    own = [l for l in logLines if OWN.match(l)]
    f['traw'], f['town'] = str(len(raw)), str(len(own))
    f['own'] = [l.rstrip() for l in own]
    f['last'] = (raw[-1] if raw else '').lstrip()      # the probe trims leading whitespace only
    n, seh, fault, bcw = 0, None, None, None
    for l in raw:
        m = re.search(r'SEH CRASH code=0x([0-9A-Fa-f]+) at ([0-9A-Fa-f]+).*last recomp func: (.*)$', l)
        if m:
            n += 1; seh = m.group(2); f['bcode'] = '0x' + m.group(1); f['bfunc'] = m.group(3).strip()
            continue
        m = re.search(r'access violation: (\w+) at (0x[0-9A-Fa-f]+|([0-9A-Fa-f]+))', l)
        if m:
            n += 1; fault = m.group(2); f['baccess'] = m.group(1); continue
        m = re.search(r'minidump written: (\S+)', l)
        if m:
            n += 1; bcw = m.group(1); continue
        if '[post_mortem]' in l:
            n += 1
    f['banner'] = str(n)
    f['seh'], f['fault'], f['bcw'] = seh or '-', fault or '-', bcw or '-'
    wl = [l for l in raw if 'window created' in l]
    f['win'] = 'yes' if wl else 'no'
    fl = sorted({re.search(r'flags=(0x[0-9A-Fa-f]+)', l).group(1) for l in wl if re.search(r'flags=(0x[0-9A-Fa-f]+)', l)})
    f['flags'] = ' '.join(fl) if fl else '-'
    fq = [l for l in own if re.search(r'script quit after (\d+) frames', l)]
    f['frames'] = re.search(r'script quit after (\d+) frames', fq[-1]).group(1) if fq else '-'
    rdl = [l for l in raw if re.search(r'renderer initialized: (\S+)', l)]
    f['rend'] = re.search(r'renderer initialized: (\S+)', rdl[-1]).group(1) if rdl else '(no such line)'
    sdl = [l for l in raw if re.search(r'SDL init ok: video=(\S+) audio=(\S+)', l)]
    f['sdl'] = ('video=%s audio=%s' % re.search(r'SDL init ok: video=(\S+) audio=(\S+)', sdl[-1]).groups()) if sdl else '(no such line)'
    f['loop'] = str(len([l for l in raw if 'entering main loop' in l]))
    f['ctf'] = str(len([l for l in raw if 'SNESRECOMP_CRASH_TEST firing' in l]))
    d = '%s/p19crash/%s' % (rb, t)
    dm, js = [], []
    if os.path.isdir(d):
        for nm in sorted(os.listdir(d)):
            if nm.startswith('crash_minidump_'):
                dm.append(nm)
            elif nm.startswith('crash_report_'):
                js.append(nm)
    f['dmplens'] = [str(os.path.getsize(os.path.join(d, x))) for x in dm]
    f['jlens'] = [str(os.path.getsize(os.path.join(d, x))) for x in js]
    f['heads'] = ' '.join(open(os.path.join(d, x), 'rb').read(4).hex() for x in dm)
    f['head'] = f['heads']
    f['harvest'] = str(len(dm) + len(js))
    f['shape'] = ('dump + report' if dm and js else 'dump only' if dm else
                  'report only' if js else 'nothing')
    f['dmp'] = ', '.join(f['dmplens'])
    f['j'] = ', '.join(f['jlens'])
    f['artifacts'] = {}
    for x in dm + js:
        f['artifacts'][x] = [os.path.getsize(os.path.join(d, x)),
                             hashlib.sha256(open(os.path.join(d, x), 'rb').read()).hexdigest()]
    rp = '%s/%s.report.json' % (rb, t)
    if os.path.exists(rp):
        f['rep'] = 'yes'
        j = json.load(open(rp))
        ev = j['breadcrumbs']['events']
        f['bc'] = str(len(ev))
        f['widx'] = str(j['breadcrumbs']['write_idx'])
        f['bcmd'] = str(len([e for e in ev if 'minidump written' in e.get('msg', '')]))
        f['bcct'] = str(len([e for e in ev if 'CRASH_TEST' in e.get('msg', '')]))
        f['bcwin'] = str(len([e for e in ev if 'window created' in e.get('msg', '')]))
        f['reason'] = j['reason']
        f['frame'] = str(j['status']['frame'])
        f['lastbc'] = 't=%d %s' % (ev[-1]['t_ms'], ev[-1]['msg']) if ev else None
        f['sehjson'] = j['seh']
        f['rep_sha'] = hashlib.sha256(open(rp, 'rb').read()).hexdigest()
        f['rep_size'] = str(os.path.getsize(rp))
    else:
        f['rep'], f['bc'], f['widx'], f['bcmd'], f['bcct'], f['bcwin'] = 'no', '-1', '-', '-1', '-1', '-'
        f['reason'] = f['frame'] = f['lastbc'] = f['sehjson'] = f['rep_sha'] = f['rep_size'] = None
    files[t] = f

json.dump({'order': ORDER, 'row': row, 'blk': blk, 'detail': detail, 'files': files},
          open(os.path.join(tmpd, 'tables.json'), 'w'), sort_keys=True)

# Three readings of the same run: the table row, the block the run itself printed, and the fetched
# bytes.  Every field each reading can speak for has to agree.
FIELDS = ['cond', 'block', 'copy', 'rendcfg', 'audio', 'ct', 'exit', 'shape', 'dmp', 'head', 'j',
          'rep', 'bc', 'bcmd', 'bcct', 'banner', 'seh', 'fault', 'bcw', 'traw', 'town', 'cb', 'ca',
          'sb', 'sbb', 'sa', 'sba', 'wb', 'wa', 'whb', 'wha', 'win', 'flags', 'frames', 'rend',
          'sdl', 'loop', 'ctf']
FILE_FIELDS = ['shape', 'dmp', 'head', 'j', 'rep', 'bc', 'bcmd', 'bcct', 'banner', 'seh', 'fault',
               'bcw', 'traw', 'town', 'win', 'flags', 'frames', 'rend', 'sdl', 'loop', 'ctf']
mism = []
def searchM(rx, txt):
    # re.M again: these are searched inside a run's whole block (several lines joined).
    return re.compile(rx.pattern, re.M).search(txt)
for t in ORDER:
    r, b, e, f = row[t], blk[t], detail[t], files[t]
    for k in FIELDS:
        # 'bcw' aside: the table row prints the absent value as '-' (the row goes through the
        # probe's Hv helper) while the run's own SHAPE line prints the same absence as 'none'.
        if k == 'bcw':
            continue
        if k in b and r[k] != b[k]:
            mism.append('%s field %s: table row %r, that run\'s block %r' % (t, k, r[k], b[k]))
    for k in FILE_FIELDS:
        if r[k] != f[k]:
            mism.append('%s field %s: table row %r, fetched bytes %r' % (t, k, r[k], f[k]))
    if r['head'] != f['heads']:
        mism.append('%s dump leading bytes: row %r, fetched %r' % (t, r['head'], f['heads']))
    if r['bcw'] != f['bcw']:
        mism.append('%s writer breadcrumb: row %r, fetched %r' % (t, r['bcw'], f['bcw']))
    m = searchM(DET['exitline'], '\n'.join(blocks[t]))
    if m and r['exit'] != m.group(2):
        mism.append('%s exit status: row %r, run block %r' % (t, r['exit'], m.group(2)))
    cf = searchM(DET['crashfiles'], '\n'.join(blocks[t]))
    for k, i in (('cb', 0), ('ca', 1)):
        if cf and r[k] != cf.group(i + 1):
            mism.append('%s crash file count %s: row %r, run block %r' % (t, k, r[k], cf.group(i + 1)))
    ms = searchM(DET['saves'], '\n'.join(blocks[t]))
    if ms and (r['sb'], r['sbb'], r['sa'], r['sba']) != ms.groups():
        mism.append('%s saves state: row %r, run block %r' % (t, (r['sb'], r['sbb'], r['sa'], r['sba']), ms.groups()))
    mw = searchM(DET['wer'], '\n'.join(blocks[t]))
    if mw and (r['wb'], r['wa'], r['whb'], r['wha']) != mw.groups():
        mism.append('%s WER state: row %r, run block %r' % (t, (r['wb'], r['wa'], r['whb'], r['wha']), mw.groups()))
    for k in ('last', 'brought', 'trail', 'pcount'):
        if k not in e:
            mism.append('%s run block holds no %r line at all' % (t, k))
    if 'last' in e and e['last'][0] != f['last']:
        mism.append('%s last tee-log line: run block %r, fetched log %r' % (t, e['last'], f['last']))
    if 'brought' in e and [r['rend'], r['sdl'], r['loop'], r['ctf']] != list(e['brought'][:4]):
        mism.append('%s "what this run reported it brought up": row %r, run block %r' % (t, (r['rend'], r['sdl'], r['loop'], r['ctf']), e['brought'][:4]))
    if 'trail' in e and [r['traw'], r['town']] != list(e['trail']):
        mism.append('%s trail line counts: row %r, run block %r' % (t, (r['traw'], r['town']), e['trail']))
    if 'pcount' in e and int(e['pcount'][1]) != int(f['harvest']):
        mism.append('%s post-mortem file count: run block %r, fetched %r' % (t, e['pcount'][1], f['harvest']))
    if 'pcount' not in e and f['harvest'] != '0':
        mism.append('%s fetched %s post-mortem file(s) but the run block printed no harvest line' % (t, f['harvest']))
    if e['harvest'] != int(f['harvest']):
        mism.append('%s harvested file lines: run block %d, fetched %s' % (t, e['harvest'], f['harvest']))
    if (r['dmp'], r['j']) != (f['dmp'], f['j']):
        mism.append('%s artifact sizes: row %r, fetched %r' % (t, (r['dmp'], r['j']), (f['dmp'], f['j'])))
    if r['rep'] == 'yes':
        # A report json written on the atexit path (a clean software-presenter run) carries no seh
        # block, and the probe prints no "report seh" line for those runs; every other report line
        # appears either way.
        need = ['rptreason', 'rptbc', 'rptwin', 'rptmd', 'rptct', 'rptlast']
        if f['sehjson']:
            need.append('rptseh1')
        for k in need:
            if k not in e:
                mism.append('%s run block holds no %r line, though its report copy is in the fetch' % (t, k))
        if all(k in e for k in need):
            if list(e['rptreason']) != [f['reason'], f['frame']]:
                mism.append('%s report reason/frame: run block %r, fetched report json %r' % (t, e['rptreason'], [f['reason'], f['frame']]))
            if list(e['rptbc']) != [f['bc'], f['widx']]:
                mism.append('%s report breadcrumb count: run block %r, fetched report json %r' % (t, e['rptbc'], [f['bc'], f['widx']]))
            if e['rptwin'][0] != f['bcwin'] or e['rptmd'][0] != f['bcmd'] or e['rptct'][0] != f['bcct']:
                mism.append('%s report breadcrumb classes: run block %r, fetched report json %r' % (t, e['rptwin'] + e['rptmd'] + e['rptct'], [f['bcwin'], f['bcmd'], f['bcct']]))
            if ('t=%s %s' % (e['rptlast'][0], e['rptlast'][1])) != f['lastbc']:
                mism.append('%s report last breadcrumb: run block %r, fetched report json %r' % (t, e['rptlast'], f['lastbc']))
            if f['sehjson'] and int(e['rptseh1'][1], 16) != int(f['sehjson']['address']):
                mism.append('%s report seh address: run block %r, fetched report json %r' % (t, e['rptseh1'][1], f['sehjson']['address']))
    if f['bcw'] != '-':
        nm = f['bcw'].split('/')[-1]
        if nm not in f['artifacts']:
            mism.append('%s writer breadcrumb names %s, no such artifact in the fetched block' % (t, nm))
        elif f['bcw'].split('/')[-1] in f['artifacts'] and f['artifacts'][nm][0] == 0:
            mism.append('%s writer breadcrumb names a 0-byte dump' % t)

open(os.path.join(tmpd, 'agree.txt'), 'w').write(
    '%d %d %d %d %d\n' % (len(ORDER), len(blocks), len(blk), len([t for t in blocks if t in row]), len(mism)))
open(os.path.join(tmpd, 'mismatch.txt'), 'w').write('\n'.join(mism) + ('\n' if mism else ''))
PY

echo
echo "=== 2. the 108 runs: the box's table, the block each run printed, and the fetched bytes ==="
read nrows nblocks nshape ninrow nmis < "$tmpd/agree.txt"
check "summary rows in the pass's own table section" "$nrows" "108"
check "per-run blocks in the pass log" "$nblocks" "108"
check "SHAPE lines printed inside those blocks" "$nshape" "108"
check "rows the table section and the per-run blocks both name" "$ninrow" "108"
grep -n . "$tmpd/mismatch.txt" | sed 's/^/  /'
check "field-by-field disagreements between the three readings of all 108 runs" "$nmis" "0"

# ---------------------------------------------------------------------------------------------
# Section 3 recomputes every aggregate the pass printed, from the fetched bytes for each run plus the
# box's own record of what it held in force (the exit status of a process is not a byte in the fetch;
# a run that left no post-mortem leaves nothing to read it from).  The two texts are compared with
# runs of blanks collapsed to a single space, because the pass aligns its own columns.
# ---------------------------------------------------------------------------------------------
python3 -B - "$tmpd/rec.txt" "$tmpd/tables.json" "$tmpd" <<'PY'
import json, os, re, sys, collections

rec, tj, tmpd = sys.argv[1], sys.argv[2], sys.argv[3]
T = json.load(open(tj))
order, row, detail, files = T['order'], T['row'], T['detail'], T['files']
lines = open(rec, encoding='utf-8').read().split('\n')

def section(title):
    out, on = [], False
    for l in lines:
        if l.startswith('=== ') and title in l:
            on = True
            continue
        if on:
            if l.startswith('=== ') or l.startswith('PROBE19 RESULT'):
                break
            out.append(l)
    while out and out[-1].strip() == '':
        out.pop()
    return out

def norm(s):
    return ' '.join(s.split())

# What each run was, and what its own files say it did.
R = {}
mis0 = []
for t in order:
    r, f, d = row[t], files[t], detail[t]
    bo = d['block_of']
    if (bo[1], bo[2], bo[3]) != (r['cond'], r['block'], r['copy']):
        mis0.append('%s: run-block header %r, table row %r' % (t, bo[:3], (r['cond'], r['block'], r['copy'])))
    exitst = d['exitline'][1]
    if exitst != r['exit']:
        mis0.append('%s: run-block exit %r, table row %r' % (t, exitst, r['exit']))
    cfgrend, asked = d['cfgrend']
    if cfgrend != asked or asked != r['rendcfg']:
        mis0.append('%s: config key in force %r / asked %r / row %r' % (t, cfgrend, asked, r['rendcfg']))
    vid, aud, ct = d['envline']
    if vid != 'windows' or aud != r['audio']:
        mis0.append('%s: SDL env line %r / %r against row %r' % (t, vid, aud, r['audio']))
    if ct != r['ct']:
        mis0.append('%s: crash-test env %r against row %r' % (t, ct, r['ct']))
    shape = 'nothing'
    if f['dmplens'] and f['jlens']:
        shape = 'dump + report'
    elif f['dmplens']:
        shape = 'dump only'
    elif f['jlens']:
        shape = 'report only'
    if shape != f['shape']:
        mis0.append('%s: shape rebuilt from fetched artifacts %r, pass recorded %r' % (t, shape, f['shape']))
    R[t] = dict(tag=t, cond=r['cond'], block=r['block'], copy=r['copy'], rendcfg=asked, audio=aud,
                ct=ct, exit=exitst, shape=shape, banner=int(f['banner']), seh=f['seh'], fault=f['fault'],
                bcw=f['bcw'], reached=f['rep'], bc=f['bc'], bcmd=f['bcmd'], bcct=f['bcct'],
                win=f['win'], flags=f['flags'], frames=f['frames'], rend=f['rend'], sdl=f['sdl'],
                loop=int(f['loop']), ctf=int(f['ctf']), crashfiles=int(d['crashfiles'][1]),
                savesB=d['saves'][0], savesBB=d['saves'][1], crashBefore=d['crashfiles'][0],
                werB=d['wer'][0], werA=d['wer'][1], werHB=d['wer'][2], werHA=d['wer'][3],
                last=f['last'], dmpsizes=[int(x) for x in f['dmplens']], traw=f['traw'], town=f['town'],
                harvest=int(f['harvest']))
condOrder = []
for t in order:
    if R[t]['cond'] not in condOrder:
        condOrder.append(R[t]['cond'])
byCond = collections.OrderedDict((c, [t for t in order if R[t]['cond'] == c]) for c in condOrder)
copiesOf = collections.OrderedDict()
for c in condOrder:
    seen = []
    for t in byCond[c]:
        if R[t]['copy'] not in seen:
            seen.append(R[t]['copy'])
    copiesOf[c] = seen

def hv(key, t):
    v = R[t][key]
    return v if v not in (None,) else '-'

def counts(vals):
    c = collections.OrderedDict()
    for v in vals:
        c[v] = c.get(v, 0) + 1
    return c

def cellstats(label, tags, out):
    n = len(tags)
    out.append('--- %s : %d run(s) ---' % (label, n))
    for c in sorted({R[t]['exit'] for t in tags}):
        out.append('exit %s : %d of %d' % (c, sum(1 for t in tags if R[t]['exit'] == c), n))
    for s in sorted({R[t]['shape'] for t in tags}):
        out.append('shape %s: %d of %d' % (s, sum(1 for t in tags if R[t]['shape'] == s), n))
    wb = [t for t in tags if R[t]['banner'] > 0]
    wp = [t for t in tags if R[t]['bcw'] != '-']
    bnp = [t for t in tags if R[t]['banner'] > 0 and R[t]['bcw'] == '-']
    out.append('runs whose tee log carries a crash banner: %d of %d (%s)' % (len(wb), n, ' '.join(wb)))
    out.append("runs whose tee log carries the writer's own breadcrumb: %d of %d (%s)" % (len(wp), n, ' '.join(wp)))
    out.append('runs with a banner and no writer breadcrumb: %d of %d (%s)' % (len(bnp), n, ' '.join(bnp)))
    z = [t for t in tags if any(x == 0 for x in R[t]['dmpsizes'])]
    fu = [t for t in tags if any(x > 0 for x in R[t]['dmpsizes'])]
    out.append('runs that left a 0 B minidump: %d of %d (%s)' % (len(z), n, ' '.join(z)))
    out.append('runs that left a minidump with bytes in it: %d of %d (%s)' % (len(fu), n, ' '.join(fu)))
    rp = [t for t in tags if R[t]['reached'] == 'yes']
    out.append('runs that reached their exit reporter (last_run_report.json present in the copy): %d of %d' % (len(rp), n))
    cr = [t for t in tags if R[t]['crashfiles'] > 0]
    out.append('runs that left any post-mortem file: %d of %d (%s)' % (len(cr), n, ' '.join(cr)))
    cs = [t for t in tags if R[t]['bcct'] != '-1' and int(R[t]['bcct']) > 0]
    out.append("runs whose run report holds a CRASH_TEST breadcrumb: %d of %d (%s)" % (len(cs), n, ' '.join(cs)))
    ad = sorted({R[t]['seh'] for t in tags if R[t]['seh'] != '-'})
    out.append('distinct instruction addresses in the banners of this cell: %d (%s)' % (len(ad), ' '.join(ad)))
    fl = sorted({R[t]['fault'] for t in tags if R[t]['fault'] != '-'})
    out.append('distinct fault addresses in the banners of this cell: %d (%s)' % (len(fl), ' '.join(fl)))
    wr = [t for t in tags if R[t]['win'] == 'yes']
    fv = sorted({R[t]['flags'] for t in tags if R[t]['flags'] != '-'})
    out.append("runs whose tee log has a window created line: %d of %d; flags values seen: %s" % (len(wr), n, ' '.join(fv)))
    rn = sorted({R[t]['rend'] for t in tags})
    out.append("distinct renderer initialized lines in this cell's tee logs: %d (%s)" % (len(rn), ' '.join(rn)))
    sv = sorted({R[t]['sdl'] for t in tags})
    out.append("distinct SDL init lines in this cell's tee logs: %d (%s)" % (len(sv), '  ;  '.join(sv)))
    lp = [t for t in tags if R[t]['loop'] > 0]
    out.append('runs whose tee log holds an entering main loop line: %d of %d' % (len(lp), n))
    cf = [t for t in tags if R[t]['ctf'] > 0]
    out.append("runs whose tee log holds a crash-test firing line: %d of %d (%s)" % (len(cf), n, ' '.join(cf)))
    for p in sorted({'%s/%s' % (R[t]['rend'], R[t]['exit']) for t in tags}):
        out.append('renderer/exit pair %s : %d of %d' % (p, sum(1 for t in tags if '%s/%s' % (R[t]['rend'], R[t]['exit']) == p), n))
    caught = [R[t]['rend'] for t in tags if R[t]['banner'] > 0]
    if caught:
        for p, k in sorted(counts(caught).items()):
            out.append("caught runs, grouped by that run's renderer initialized line: %s x%d" % (p, k))
    for p in sorted({'%s/%s' % (R[t]['shape'], R[t]['exit']) for t in tags}):
        out.append('shape/exit pair %s : %d of %d' % (p, sum(1 for t in tags if '%s/%s' % (R[t]['shape'], R[t]['exit']) == p), n))
    starts = ['saves %s file(s) %s B, crash %s file(s)' % (R[t]['savesB'], R[t]['savesBB'], R[t]['crashBefore']) for t in tags]
    for q in sorted(set(starts)):
        out.append('starting state as that run read it: %s : %d of %d' % (q, starts.count(q), n))
    for q in sorted({R[t]['last'] for t in tags}):
        out.append('last line of the tee log: %s : %d of %d' % (q, sum(1 for t in tags if R[t]['last'] == q), n))

mine, box, diff = [], [], []

def compare(title, mine_lines, box_lines):
    a = sorted(norm(x) for x in mine_lines if x.strip())
    b = sorted(norm(x) for x in box_lines if x.strip())
    ok = [x for x in a if x in b]
    onlym = [x for x in a if x not in b]
    onlyb = [x for x in b if x not in a]
    diff.extend(['%s | recomputed only: %s' % (s, x) for s, x in (('recomputed only', '') ,)] if False else [])
    diff.extend(['%s: only in the recomputation: %s' % (title, x) for x in onlym])
    diff.extend(['%s: only in the pass log: %s' % (title, x) for x in onlyb])
    mine.append('%s: %d line(s) in the pass log, %d recomputed, %d matched, %d one-sided' %
                (title, len(b), len(a), len(ok), len(onlym) + len(onlyb)))
    return len(a)

A = 'the four conditions, counted'
ml = []
for c in condOrder:
    tg = byCond[c]
    cellstats('%s : %s .. %s' % (c, tg[0], tg[-1]), tg, ml)
compare(A, ml, section(A))

A = 'the control cell, block by block: the rate this round came to measure'
ml = []
for cp in copiesOf['control']:
    tg = [t for t in byCond['control'] if R[t]['copy'] == cp]
    ban = [t for t in tg if R[t]['banner'] > 0]
    mix = ' '.join('%s x%d' % (k, v) for k, v in sorted(counts([R[t]['exit'] for t in tg]).items()))
    shp = ' '.join('%s x%d' % (k, v) for k, v in sorted(counts([R[t]['shape'] for t in tg]).items()))
    ml.append('%s : runs %d  caught %d of %d (%s)  exits: %s  shapes: %s' % (cp, len(tg), len(ban), len(tg), ' '.join(ban), mix, shp))
blkOrder = []
for t in byCond['control']:
    if R[t]['block'] not in blkOrder:
        blkOrder.append(R[t]['block'])
pr = []
for b in blkOrder:
    tg = [t for t in byCond['control'] if R[t]['block'] == b]
    pr.append('%s %d/%d' % (b, sum(1 for t in tg if R[t]['banner'] > 0), len(tg)))
ml.append('per-block caught rates, in pass order: %s   whole cell: %d/%d' % (
    '  '.join(pr), sum(1 for t in byCond['control'] if R[t]['banner'] > 0), len(byCond['control'])))
ar = []
for b in blkOrder:
    tg = [t for t in byCond['control'] if R[t]['block'] == b]
    ar.append('%s audio-wasapi %d/%d window-line %d/%d' % (b, sum(1 for t in tg if R[t]['audio'] == 'wasapi'), len(tg),
                                                           sum(1 for t in tg if R[t]['win'] == 'yes'), len(tg)))
ml.append('per-block audit of what those runs held in force: %s' % '  '.join(ar))
xr = []
for b in blkOrder:
    tg = [t for t in byCond['control'] if R[t]['block'] == b]
    xr.append('%s renderer %s sdl %s loop %d of %d' % (b, ','.join(sorted({R[t]['rend'] for t in tg})),
                                                       ' ; '.join(sorted({R[t]['sdl'] for t in tg})),
                                                       sum(1 for t in tg if R[t]['loop'] > 0), len(tg)))
ml.append('per-block audit of what those runs reported bringing up: %s' % '   '.join(xr))
compare(A, ml, section(A))

A = 'the audio cell, block by block'
ml = []
for cp in copiesOf['audio']:
    tg = [t for t in byCond['audio'] if R[t]['copy'] == cp]
    ban = [t for t in tg if R[t]['banner'] > 0]
    mix = ' '.join('%s x%d' % (k, v) for k, v in sorted(counts([R[t]['exit'] for t in tg]).items()))
    ml.append('%s : runs %d  caught %d of %d (%s)  exits: %s' % (cp, len(tg), len(ban), len(tg), ' '.join(ban), mix))
n = len(byCond['audio'])
tab = counts(['%s exit %s' % (R[t]['seh'], R[t]['exit']) for t in byCond['audio']])
for k in sorted(tab):
    ml.append('audio-cell instruction-address/exit row: %s : %d of %d' % (k, tab[k], n))
tab = counts(['crash-test breadcrumb count %s' % R[t]['bcct'] for t in byCond['audio']])
for k in sorted(tab):
    ml.append('audio-cell run-report breadcrumb row: %s : %d of %d' % (k, tab[k], n))
compare(A, ml, section(A))

A = 'the soft cell and the forced cell, block by block'
ml = []
for cp in copiesOf['soft']:
    cs = [t for t in byCond['soft'] if R[t]['copy'] == cp]
    ds = [t for t in byCond['forced'] if R[t]['copy'] == cp]
    cmix = ' '.join('%s x%d' % (k, v) for k, v in counts([R[t]['exit'] for t in cs]).items())
    dmix = ' '.join('%s x%d' % (k, v) for k, v in counts([R[t]['exit'] for t in ds]).items())
    ml.append('%s : soft runs %d caught %d exits %s   forced runs %d caught %d exits %s  CRASH_TEST breadcrumb in the run report %d of %d' % (
        cp, len(cs), sum(1 for t in cs if R[t]['banner'] > 0), cmix, len(ds),
        sum(1 for t in ds if R[t]['banner'] > 0), dmix, sum(1 for t in ds if R[t]['bcct'] != '-1' and int(R[t]['bcct']) > 0), len(ds)))
compare(A, ml, section(A))

A = 'the four conditions side by side'
ml = []
for c in condOrder:
    tg = byCond[c]
    ml.append('%-9s runs %3d   caught a fault (crash banner) %3d   left any post-mortem %3d   reached the exit reporter %3d   0xC0000374 %3d   0xC0000005 %3d   0xC000041D %3d   0x00000000 %3d   other exit %3d' % (
        c, len(tg), sum(1 for t in tg if R[t]['banner'] > 0), sum(1 for t in tg if R[t]['crashfiles'] > 0),
        sum(1 for t in tg if R[t]['reached'] == 'yes'),
        sum(1 for t in tg if R[t]['exit'] == '0xC0000374'), sum(1 for t in tg if R[t]['exit'] == '0xC0000005'),
        sum(1 for t in tg if R[t]['exit'] == '0xC000041D'), sum(1 for t in tg if R[t]['exit'] == '0x00000000'),
        sum(1 for t in tg if R[t]['exit'] not in ('0xC0000374', '0xC0000005', '0xC000041D', '0x00000000'))))
ml.append('(the control cell restates the sections 18/19 configuration sixty times; sections 18 and 19 measured 6 of 65 and 9 of 24 caught on it)')
compare(A, ml, section(A))

A = "what each run reported bringing up: the audit of this round's own configuration table"
ml = []
n = len(order)
allt = ' '.join(order)
tab = counts(['%s / %s / asked %s' % (R[t]['rend'], R[t]['exit'], R[t]['rendcfg']) for t in order])
for k in sorted(tab):
    ml.append('renderer-initialized / exit / config-key row: %s : %d of %s.Count' % (k, tab[k], allt))
tab = counts(['%s / %s / asked audio %s' % (R[t]['sdl'], R[t]['exit'], R[t]['audio']) for t in order])
for k in sorted(tab):
    ml.append('SDL-init / exit / env-audio row: %s : %d of %s.Count' % (k, tab[k], allt))
tab = counts(['main loop lines %d / %s / %s' % (R[t]['loop'], R[t]['cond'], R[t]['exit']) for t in order])
for k in sorted(tab):
    ml.append('entering-main-loop / condition / exit row: %s : %d of %s.Count' % (k, tab[k], allt))
tab = counts(['crash-test firing lines in output %d / in run report %s / %s / exit %s' % (R[t]['ctf'], R[t]['bcct'], R[t]['cond'], R[t]['exit']) for t in order])
for k in sorted(tab):
    ml.append('crash-test firing row: %s : %d of %s.Count' % (k, tab[k], allt))
compare(A, ml, section(A))

A = 'all 108 runs together'
ml = []
bA = [t for t in order if R[t]['banner'] > 0]
wA = [t for t in order if R[t]['bcw'] != '-']
zA = [t for t in order if any(x == 0 for x in R[t]['dmpsizes'])]
fA = [t for t in order if any(x > 0 for x in R[t]['dmpsizes'])]
cA = [t for t in order if R[t]['crashfiles'] > 0]
rA = [t for t in order if R[t]['reached'] == 'yes']
ml.append('runs: %d   runs with a crash banner: %d   runs with the writer\'s breadcrumb: %d' % (len(order), len(bA), len(wA)))
ml.append('runs leaving a 0 B minidump: %d   runs leaving a minidump with bytes: %d' % (len(zA), len(fA)))
ml.append('runs leaving any post-mortem file: %d   runs reaching the exit reporter: %d' % (len(cA), len(rA)))
for c in sorted({R[t]['exit'] for t in order}):
    ml.append('exit %s : %d of %d' % (c, sum(1 for t in order if R[t]['exit'] == c), n))
ad = [R[t]['seh'] for t in order if R[t]['seh'] != '-']
fl = [R[t]['fault'] for t in order if R[t]['fault'] != '-']
ml.append('crash banners seen across the pass: %d, at %d distinct instruction address(es): %s' % (len(ad), len(sorted(set(ad))), ' '.join(sorted(set(ad)))))
ml.append('fault addresses seen across the pass: %d, %d distinct: %s' % (len(fl), len(sorted(set(fl))), ' '.join(sorted(set(fl)))))
ml.append('which conditions the caught runs fall in: %s' % '; '.join('%s x%d' % (k, v) for k, v in sorted(counts([R[t]['cond'] for t in bA]).items())))
tab = counts(['%s exit %s' % (R[t]['seh'], R[t]['exit']) for t in order if R[t]['seh'] != '-'])
for k in sorted(tab):
    ml.append('instruction-address/exit row across the pass: %s : %d' % (k, tab[k]))
tab = counts(['%s condition %s' % (R[t]['seh'], R[t]['cond']) for t in order if R[t]['seh'] != '-'])
for k in sorted(tab):
    ml.append('instruction-address/condition row across the pass: %s : %d' % (k, tab[k]))
tab = counts(['window line %s %s / exit %s' % (R[t]['win'], R[t]['flags'], R[t]['exit']) for t in order])
for k in sorted(tab):
    ml.append('window-line flags/exit row across the pass: %s : %d' % (k, tab[k]))
tab = counts(['%s / %s' % (R[t]['cond'], R[t]['shape']) for t in order])
for k in sorted(tab):
    ml.append('condition/shape row across the pass: %s : %d' % (k, tab[k]))
wAny = [t for t in order if R[t]['werHA'] != '0' or R[t]['werHB'] != '0']
wMov = [t for t in order if R[t]['werB'] != R[t]['werA']]
ml.append('runs across which a WER report dir named shadowrun was present: %d of %d; runs across which the WER dir count changed: %d of %d' % (len(wAny), n, len(wMov), n))
tab = counts(['quit frames %s' % R[t]['frames'] for t in order])
for k in sorted(tab):
    ml.append('frame-count row across the pass: %s : %d' % (k, tab[k]))
for c in condOrder:
    bans = [R[t]['banner'] for t in byCond[c] if R[t]['banner'] > 0]
    ml.append('crash-banner line counts among caught runs, %s : %s' % (c, ' '.join('%d line(s) x%d' % (k, v) for k, v in sorted(counts(bans).items()))))
sizes = sorted({x for t in order for x in R[t]['dmpsizes']})
ml.append('distinct minidump sizes across the pass: %d  (%s)' % (len(sizes), ' '.join(str(x) for x in sizes)))
for t in zA:
    ml.append('0-byte dump run %s : condition %s exit %s crash_report json %d B banner lines %d run report %s last line: %s' % (
        t, R[t]['cond'], R[t]['exit'], sum(int(x) for x in files[t]['jlens']), R[t]['banner'], R[t]['reached'], R[t]['last']))
compare(A, ml, section(A))

# The machine-readable line the driver greps for, rebuilt from the same recomputed numbers.
dumpsN = sum(1 for t in order for x in files[t]['dmplens'])
repN = sum(1 for t in order for x in files[t]['jlens'])
mineVerdict = 'PROBE19 RESULT: complete (runs=%d, control=%d, audio=%d, soft=%d, forced=%d, control_caught=%d, audio_caught=%d, soft_caught=%d, forced_caught=%d, forced_crashtest_breadcrumb=%d, forced_fired_lines=%d, main_loop_runs=%d, distinct_renderer=%d, distinct_sdlinit=%d, banner_runs=%d, breadcrumb_runs=%d, zero_dump_runs=%d, full_dump_runs=%d, report_runs=%d, artifact_runs=%d, dumps=%d, crashjson=%d, distinctseh=%d, distinctfault=%d, wer_named_runs=%d, wer_moved_runs=%d, copyexe=True, roms=True, mapping=True)' % (
    len(order), len(byCond['control']), len(byCond['audio']), len(byCond['soft']), len(byCond['forced']),
    sum(1 for t in byCond['control'] if R[t]['banner'] > 0), sum(1 for t in byCond['audio'] if R[t]['banner'] > 0),
    sum(1 for t in byCond['soft'] if R[t]['banner'] > 0), sum(1 for t in byCond['forced'] if R[t]['banner'] > 0),
    sum(1 for t in byCond['forced'] if R[t]['bcct'] != '-1' and int(R[t]['bcct']) > 0),
    sum(1 for t in byCond['forced'] if R[t]['ctf'] > 0), sum(1 for t in order if R[t]['loop'] > 0),
    len(sorted({R[t]['rend'] for t in order})), len(sorted({R[t]['sdl'] for t in order})),
    len(bA), len(wA), len(zA), len(fA), len(rA), len(cA), dumpsN, repN,
    len(set(ad)), len(set(fl)), len(wAny), len(wMov))
boxV = [l for l in lines if l.startswith('PROBE19 RESULT')]
diff.extend(['verdict line: recomputed %s' % x for x in ([mineVerdict] if norm(mineVerdict) != norm(boxV[0]) else [])])
mine.append('PROBE19 RESULT line: 1 line in the pass log, 1 recomputed, %d matched, %d one-sided' %
            (1 if norm(mineVerdict) == norm(boxV[0]) else 0, 0 if norm(mineVerdict) == norm(boxV[0]) else 1))

open(os.path.join(tmpd, 'sec3.txt'), 'w').write('\n'.join(mine) + '\n')
open(os.path.join(tmpd, 'sec3diff.txt'), 'w').write('\n'.join(diff) + ('\n' if diff else ''))
open(os.path.join(tmpd, 'sec3mis0.txt'), 'w').write('\n'.join(mis0) + ('\n' if mis0 else ''))
open(os.path.join(tmpd, 'verdict.txt'), 'w').write(mineVerdict + '\n')
json.dump({t: R[t] for t in order}, open(os.path.join(tmpd, 'derived.json'), 'w'), sort_keys=True)
PY
mis0=$(wc -l < "$tmpd/sec3mis0.txt" | tr -d ' '); mis0=${mis0// /}
[ -s "$tmpd/sec3mis0.txt" ] && grep -n . "$tmpd/sec3mis0.txt" | sed 's/^/  /'
grep -n . "$tmpd/sec3diff.txt" | sed 's/^/  /'
echo
echo "=== 3. the pass's own derived sections, rebuilt here from the fetched bytes ==="
echo "  inputs recomputed from fetched bytes: the crash banner and its addresses, the writer's"
echo "  breadcrumb, tee-log line counts and last line, the window line and its flags, the renderer"
echo "  line, the SDL init line, the main-loop and crash-test firing lines, the quit-frame count, the"
echo "  harvested artifact sizes and digest counts, and the report rings."
echo "  inputs taken from the pass's own per-run record: the process exit status, which condition and"
echo "  block a run belonged to, the config key and SDL environment in force, the saves and WER state"
echo "  read around the run, and the shipped-tree digests - none of those leaves a byte in the fetch."
while IFS= read -r line; do printf '  %s\n' "$line"; done < "$tmpd/sec3.txt"
check "recomputed aggregate sections whose line set matches the pass log line for line" \
  "$(awk -F', ' '{ if ($NF ~ /0 one-sided/) c++ } END { print c + 0 }' "$tmpd/sec3.txt")" "8"
check "one-sided lines across all eight recomputed sections" \
  "$(wc -l < "$tmpd/sec3diff.txt" | tr -d ' ' | tr -d '\n' | sed 's/^ *//')" "0"
check "runs whose run-block header disagrees with its table row" "$mis0" "0"
echo
echo "  the machine-readable line, as it is rebuilt here:"
sed 's/^/    /' "$tmpd/verdict.txt"

# ---------------------------------------------------------------------------------------------
# The pass's own per-run detail records, and every derived figure in the pass recomputed from the
# fetched bytes: the rates block by block, the four conditions side by side, and the cross-
# tabulations of what each run reported bringing up against the status it came back with.
# ---------------------------------------------------------------------------------------------
python3 - "$tmpd/tables.json" "$tmpd/sec3.txt" <<'PY'
import collections, json, os, re, sys
T = json.load(open(sys.argv[1]))
order, row, files = T['order'], T['row'], T['files']

def ints(s):
    return [int(x.strip()) for x in s.split(',') if x.strip()]

# one normalized view per run, taken from the fetched bytes (files) and cross-read off the table row
def view(t):
    f, r = files[t], row[t]
    return dict(
        cond=r['cond'], block=r['block'], copy=r['copy'], exit=r['exit'], shape=r['shape'],
        dumps=[int(x) for x in f['dmplens']], jlist=[int(x) for x in f['jlens']],
        banner=int(f['banner']), seh=f['seh'], fault=f['fault'], bcw=f['bcw'],
        rep=f['rep'], bcct=int(f['bcct']), ctf=int(f['ctf']), loop=int(f['loop']), last=f['last'],
        rend=f['rend'], sdl=f['sdl'], postmortem=int(f['harvest']), win=f['win'], flags=f['flags'],
        frames=f['frames'], own=f['own'], wer=(r['wb'], r['whb'], r['wa'], r['wha']))
V = {t: view(t) for t in order}
cond = collections.OrderedDict()
for t in order:
    cond.setdefault(V[t]['cond'], []).append(t)

def mix(vals):
    c = collections.Counter(vals)
    return '  '.join('%s x%d' % (k, c[k]) for k in sorted(c))

def jn(tags):
    return ' '.join(tags) if tags else 'none'

lines = []
A, B, C, D = cond['control'], cond['audio'], cond['soft'], cond['forced']

lines.append('control cell, one entry per probe-local copy and the runs taken from it:')
for block in sorted({V[t]['block'] for t in A}, key=lambda x: int(x[4:])):
    tg = [t for t in A if V[t]['block'] == block]
    caught = [t for t in tg if V[t]['banner'] > 0]
    lines.append('  %s (%s) : %d runs, taken in order %s' % (block, row[tg[0]]['copy'], len(tg), jn(tg)))
    lines.append('      %d of those %d runs print a crash banner: %s' % (len(caught), len(tg), jn(caught)))
    lines.append('      exit statuses of those runs: %s' % mix(V[t]['exit'] for t in tg))
ctrl_caught = [t for t in A if V[t]['banner'] > 0]
lines.append('  control cell as a whole: %d runs, %d print a crash banner (%s)'
             % (len(A), len(ctrl_caught), jn(ctrl_caught)))
lines.append('')

blocks = sorted({V[t]['block'] for t in A}, key=lambda x: int(x[4:]))
lines.append('how far the control cell\'s caught rate moved inside this one pass, block by block:')
lines.append('  caught runs per block, in block order: %s'
             % ' '.join(str(sum(1 for t in A if V[t]['block'] == b and V[t]['banner'] > 0)) for b in blocks))
lines.append('  the whole cell: %d of %d runs printed a crash banner' % (len(ctrl_caught), len(A)))
lines.append('  the six blocks hold the same configuration key and the same SDL environment in force, as'
             ' section 4 reads them back out of each run\'s own record')
lines.append('')

lines.append('the instruction addresses the control cell crash banners name, from those runs\' own output:')
tab = collections.Counter()
for t in ctrl_caught:
    tab[(V[t]['seh'], V[t]['fault'], V[t]['exit'])] += 1
for k, n in sorted(tab.items()):
    lines.append('  instruction %s   referenced %s   exit %s : %d run(s)  %s'
                 % (k[0], k[1], k[2], n, jn([t for t in ctrl_caught
                                            if (V[t]['seh'], V[t]['fault'], V[t]['exit']) == k])))
lines.append('  as the captures read the same instruction (section 5): atio6axx.dll + 0x900D89 in %d run(s),'
             ' atio6axx.dll + 0x174262A in %d run(s)'
             % (sum(1 for t in ctrl_caught if V[t]['seh'].upper().endswith('8710D89')),
                sum(1 for t in ctrl_caught if V[t]['seh'].upper().endswith('955262A'))))
lines.append('')

lines.append('audio cell, one entry per probe-local copy:')
for block in sorted({V[t]['block'] for t in B}, key=lambda x: int(x[3:])):
    tg = [t for t in B if V[t]['block'] == block]
    caught = [t for t in tg if V[t]['banner'] > 0]
    lines.append('  %s (%s) : %d runs, taken in order %s' % (block, row[tg[0]]['copy'], len(tg), jn(tg)))
    lines.append('      %d of those %d runs print a crash banner: %s' % (len(caught), len(tg), jn(caught)))
    lines.append('      exit statuses of those runs: %s' % mix(V[t]['exit'] for t in tg))
aud_caught = [t for t in B if V[t]['banner'] > 0]
lines.append('  audio cell as a whole: %d runs, %d print a crash banner (%s)'
             % (len(B), len(aud_caught), jn(aud_caught)))
lines.append('')

lines.append('soft cell and forced cell, one entry per probe-local copy:')
for block in sorted({V[t]['block'] for t in C}, key=lambda x: int(x[4:])):
    cs = [t for t in C if V[t]['block'] == block]
    # the forced runs taken from the same probe-local copy sit in that copy's "forc<N>" block
    ds = [t for t in D if V[t]['block'] == 'forc' + block[4:]]
    lines.append('  %s (%s)' % (block, row[cs[0]]['copy']))
    lines.append('      soft %d runs, exit statuses %s, runs printing a crash banner: %s'
                 % (len(cs), mix(V[t]['exit'] for t in cs), jn([t for t in cs if V[t]['banner'] > 0])))
    lines.append('      forced %d runs, exit statuses %s, runs printing a crash banner: %s'
                 % (len(ds), mix(V[t]['exit'] for t in ds), jn([t for t in ds if V[t]['banner'] > 0])))
    lines.append('      forced runs whose run report holds a SNESRECOMP_CRASH_TEST breadcrumb: %s'
                 % jn([t for t in ds if V[t]['bcct'] > 0]))
    lines.append('      forced runs whose own output holds the firing line: %s'
                 % jn([t for t in ds if V[t]['ctf'] > 0]))
lines.append('')

lines.append('the four conditions side by side, as recomputed here from the fetched files:')
lines.append('  %-9s %5s %8s %9s %6s %8s %10s %9s %10s %9s' % (
    'condition', 'runs', 'banners', 'dumps', 'dump B', '0 B dmp', 'report B', 'report B(disk)',
    'main loop', 'firing'))
for c, tg in cond.items():
    nd = [x for t in tg for x in V[t]['dumps']]
    nj = [x for t in tg for x in V[t]['jlist']]
    lines.append('  %-9s %5d %8d %9d %6d %8d %10d %9d %10d %9d' % (
        c, len(tg), sum(1 for t in tg if V[t]['banner'] > 0), len(nd), sum(nd),
        sum(1 for x in nd if x == 0), sum(nj), sum(1 for t in tg if V[t]['rep'] == 'yes'),
        sum(1 for t in tg if V[t]['loop'] > 0), sum(1 for t in tg if V[t]['ctf'] > 0)))
lines.append('')
lines.append('what each condition reported bringing up, and what it came back with (each run counted once):')
for c, tg in cond.items():
    lines.append('  %-9s %2d of %2d print a renderer initialized line, %2d of %2d print an SDL init line,'
                 ' %2d of %2d print an entering main loop line, %2d of %2d print a window created line,'
                 ' %2d of %2d print the crash-test firing line'
                 % (c, sum(1 for t in tg if V[t]['rend'] != '(no such line)'), len(tg),
                    sum(1 for t in tg if V[t]['sdl'] != '(no such line)'), len(tg),
                    sum(1 for t in tg if V[t]['loop'] > 0), len(tg),
                    sum(1 for t in tg if V[t]['win'] == 'yes'), len(tg),
                    sum(1 for t in tg if V[t]['ctf'] > 0), len(tg)))
    lines.append('              exit statuses: %s' % mix(V[t]['exit'] for t in tg))
    lines.append('              window created flag values seen: %s'
                 % (mix(V[t]['flags'] for t in tg if V[t]['win'] == 'yes') or 'none'))
lines.append('')

lines.append('renderer initialized line x process exit status, all %d runs:' % len(order))
for k, n in sorted(collections.Counter((V[t]['rend'], V[t]['exit']) for t in order).items()):
    lines.append('  %-28s %s : %d run(s)' % (k[0], k[1], n))
lines.append('SDL init line x renderer initialized line, all %d runs:' % len(order))
for k, n in sorted(collections.Counter((V[t]['sdl'], V[t]['rend']) for t in order).items()):
    lines.append('  %-46s %-22s : %d run(s)' % (k[0], k[1], n))
lines.append('post-mortem shape x process exit status, all %d runs:' % len(order))
for k, n in sorted(collections.Counter((V[t]['shape'], V[t]['exit']) for t in order).items()):
    lines.append('  %-22s %s : %d run(s)' % (k[0], k[1], n))

def lastclass(sv):
    if re.match(r'^\[host \+[\d.]+s\] minidump written: \./crash_minidump_[0-9_]+\.dmp$', sv):
        return 'minidump written: ./crash_minidump_<stamp>.dmp'
    if re.match(r'^\[host \+[\d.]+s\] SnesInit: ok$', sv):
        return 'SnesInit: ok'
    if sv.startswith('[snes_load] name='):
        return '[snes_load] name=... cartType=1'
    if re.match(r'^\[host \+[\d.]+s\] window created: \d+x\d+ flags=0x[0-9A-Fa-f]+$', sv):
        return 'window created: <size> flags=<flags>'
    if sv.startswith('cpu_seconds='):
        return 'cpu_seconds=<n> (the profile tail)'
    return 'UNCLASSIFIED: ' + sv
cls = {t: lastclass(V[t]['last']) for t in order}
order_classes = sorted({cls[t] for t in order},
                       key=lambda k: (-sum(1 for t in order if cls[t] == k), k))
lines.append("the class of the last line in each run's own tee log, counted within each condition")
lines.append('(the varying timestamp, dump name, window size and profile figure are folded together):')
for k in order_classes:
    lines.append('  %-46s %s' % (k, '   '.join('%s %d' % (c, sum(1 for t in cond[c] if cls[t] == k))
                                              for c in cond)))
lines.append('last-line class x process exit status, all %d runs:' % len(order))
for (k, ex), n in sorted(collections.Counter((cls[t], V[t]['exit']) for t in order).items()):
    lines.append('  %-46s %s : %d run(s)' % (k, ex, n))
lines.append('  runs whose tee log holds a SnesInit: ok line anywhere: %d of %d, and for %d of those the'
             ' log ends on some other line'
             % (sum(1 for t in order if any('SnesInit: ok' in l for l in V[t]['own'])), len(order),
                sum(1 for t in order if any('SnesInit: ok' in l for l in V[t]['own'])
                    and not re.match(r'^\[host \+[\d.]+s\] SnesInit: ok$', V[t]['last']))))
lines.append('  runs whose last tee log line carries no [host ...] prefix: %d'
             % sum(1 for t in order if not V[t]['last'].startswith('[host')))
lines.append('')
lines.append('what the whole pass has in common, counted from the fetched bytes:')
lines.append('  runs: %d   printing a crash banner: %d   printing the writer\'s breadcrumb: %d'
             % (len(order), sum(1 for t in order if V[t]['banner'] > 0),
                sum(1 for t in order if V[t]['bcw'] != '-')))
lines.append('  leaving a 0 B minidump: %d   leaving a minidump with bytes in it: %d   leaving any post-mortem file: %d'
             % (sum(1 for t in order for x in V[t]['dumps'] if x == 0),
                sum(1 for t in order for x in V[t]['dumps'] if x > 0),
                sum(1 for t in order if V[t]['postmortem'] > 0)))
lines.append('  reaching the exit reporter: %d' % sum(1 for t in order if V[t]['rep'] == 'yes'))
for c, n in sorted(collections.Counter(V[t]['exit'] for t in order).items()):
    lines.append('  exit %s : %d of %d' % (c, n, len(order)))
addr = sorted({V[t]['seh'] for t in order if V[t]['seh'] != '-'})
fault = sorted({V[t]['fault'] for t in order if V[t]['fault'] != '-'})
lines.append('  crash banner instruction addresses: %d line(s) at %d distinct address(es): %s'
             % (sum(1 for t in order if V[t]['seh'] != '-'), len(addr), ' '.join(addr)))
lines.append('  crash banner referenced addresses: %d line(s) at %d distinct value(s): %s'
             % (sum(1 for t in order if V[t]['fault'] != '-'), len(fault), ' '.join(fault)))
lines.append('  runs printing a window created line: %d   runs leaving no post-mortem file at all: %d'
             % (sum(1 for t in order if V[t]['win'] == 'yes'),
                sum(1 for t in order if V[t]['postmortem'] == 0)))
open(sys.argv[2], 'w').write('\n'.join(lines) + '\n')
json.dump({t: {k: v for k, v in V[t].items() if k != 'own'} for t in order},
          open(os.path.join(os.path.dirname(sys.argv[2]), 'views.json'), 'w'), sort_keys=True)
PY
sed 's/^/  /' "$tmpd/sec3.txt" | sed 's/[[:space:]]*$//'

# ---------------------------------------------------------------------------------------------
# The pass printed its own summaries of all of this.  Each printed claim is pulled out of the
# fetched log and compared against the recomputation from the fetched bytes: the six blocks of ten
# and their caught tags, the three audio blocks, the two shared soft/forced copies, the per-cell
# tallies, the side-by-side table, the configuration audit cross-tabs, and the verdict line.
# ---------------------------------------------------------------------------------------------
echo
echo "=== 3b. the pass's own summary lines, re-derived from the fetched bytes and compared ==="
python3 - "$tmpd/tables.json" "$tmpd/rec.txt" "$tmpd/sec3b.txt" "$tmpd/sec3bmis.txt" <<'PY'
import collections, json, re, sys
T = json.load(open(sys.argv[1]))
order, files, row = T['order'], T['files'], T['row']
rec = open(sys.argv[2], encoding='utf-8').read().split('\n')

# One view per run.  Everything in it comes from the fetched tee logs, report copies and
# post-mortem files (files[t]), except the four things only the box itself could have seen (the
# WER report counts and the saves listing, both read off the pass's own table row for that run).
V = {}
for t in order:
    f, r = files[t], row[t]
    V[t] = dict(cond=r['cond'], block=r['block'], copy=r['copy'], exit=r['exit'], shape=r['shape'],
                dumps=[int(x) for x in f['dmplens']], jl=[int(x) for x in f['jlens']],
                banner=int(f['banner']), seh=f['seh'], fault=f['fault'], bcw=f['bcw'],
                rep=f['rep'], bcct=int(f['bcct']), ctf=int(f['ctf']), loop=int(f['loop']),
                rend=f['rend'], sdl=f['sdl'], pm=int(f['harvest']), win=f['win'], flags=f['flags'],
                frames=f['frames'], last=f['last'], rendcfg=r['rendcfg'], audiorun=r['audio'],
                wb=r['wb'], wa=r['wa'], whb=r['whb'], wha=r['wha'],
                saves='%s file(s) %s B, crash %s file(s)' % (r['sb'], r['sbb'], r['cb']))
cond = collections.OrderedDict()
for t in order:
    cond.setdefault(V[t]['cond'], []).append(t)
def tags_of(pred, seq=None):
    return [t for t in (seq if seq is not None else order) if pred(t)]

out, mis = [], []
CLAIMS = []      # (label, what the pass printed, what this witness recomputes)
def reg(label, want, got):
    w, g = [str(x) for x in want], [str(x) for x in got]
    CLAIMS.append((label, ' ~ '.join(w), ' ~ '.join(g)))

def rows_for(prefix, rx, mine):
    """Compare the pass's own `prefix ... : COUNT` rows against a Counter of recomputed keys."""
    lines = [l for l in rec if l.startswith(prefix)]
    got = []
    for l in lines:
        m = re.match(rx, l)
        if m:
            got.append(' ~ '.join(m.groups()))
    want = sorted('%s ~ %d' % (k, n) for k, n in mine.items())
    got = sorted(got)
    for i in range(max(len(got), len(want))):
        reg('%s | row %d' % (prefix.strip(), i + 1),
            got[i].split(' ~ ') if i < len(got) else ['(missing)'],
            want[i].split(' ~ ') if i < len(want) else ['(missing)'])
    same = got == want
    out.append('%-62s pass %d row(s), recomputed %d row(s), identical: %s'
               % (prefix.strip(), len(lines), len(mine), 'yes' if same else 'NO'))
    if not same:
        mis.append('%s rows: pass %r vs recomputed %r' % (prefix.strip(), got, want))

# Four of the audit tables print their tag list through "$allTags.Count", which PowerShell writes
# out as the whole joined list followed by a literal ".Count" instead of a number.  For those rows
# only the count before "of" carries information; here the witness checks the "of" tail is exactly
# that formatting artifact (all 108 tags, ".Count" appended) and compares key and count.
def rows_for_broken(prefix, mine):
    lines = [l for l in rec if l.startswith(prefix)]
    got, tails = [], set()
    for l in lines:
        m = re.match(re.escape(prefix) + r'(.*?) : (\d+) of (.*)$', l)
        if m:
            got.append('%s ~ %s' % (m.group(1), m.group(2)))
            tails.add(m.group(3))
    want = sorted('%s ~ %d' % (k, n) for k, n in mine.items())
    got = sorted(got)
    for i in range(max(len(got), len(want))):
        reg('%s | row %d' % (prefix.strip(), i + 1),
            got[i].split(' ~ ') if i < len(got) else ['(missing)'],
            want[i].split(' ~ ') if i < len(want) else ['(missing)'])
    same = got == want
    tailok = tails == {' '.join(order) + '.Count'}
    out.append('%-62s pass %d row(s), recomputed %d row(s), identical: %s'
               % (prefix.strip(), len(lines), len(mine), 'yes' if same else 'NO'))
    out.append('%-62s each row\'s "of ..." tail is the probe printing $allTags.Count as text: %s'
               % (prefix.strip(), 'yes' if tailok else 'NO: %r' % sorted(tails)))
    if not same:
        mis.append('%s rows: pass %r vs recomputed %r' % (prefix.strip(), got, want))
    if not tailok:
        mis.append('%s rows: the "of" tails %r are not the all-tags artifact %r'
                   % (prefix.strip(), sorted(tails), ' '.join(order) + '.Count'))

# ---- the "four conditions, counted" block ---------------------------------------------------
HEAD = re.compile(r'^--- (\w+) : ([A-D][0-9]+) \.\. ([A-D][0-9]+) : (\d+) run\(s\) ---$')
CUR = None
KINDS = collections.Counter()

def cell_claim(c, what, g):
    tgx = cond[c]
    n = len(tgx)
    def tl(pred):
        return ' '.join(tags_of(pred, tgx))
    if what == 'exit status':
        return (g[0], sum(1 for t in tgx if V[t]['exit'] == g[0]), n)
    if what == 'shape':
        return (g[0], sum(1 for t in tgx if V[t]['shape'] == g[0]), n)
    if what == 'crash banner runs':
        return (len(tags_of(lambda t: V[t]['banner'] > 0, tgx)), n, tl(lambda t: V[t]['banner'] > 0))
    if what == "writer's breadcrumb runs":
        return (len(tags_of(lambda t: V[t]['bcw'] != '-', tgx)), n, tl(lambda t: V[t]['bcw'] != '-'))
    if what == 'banner with no breadcrumb':
        return (len(tags_of(lambda t: V[t]['banner'] > 0 and V[t]['bcw'] == '-', tgx)), n,
                tl(lambda t: V[t]['banner'] > 0 and V[t]['bcw'] == '-'))
    if what == '0 B minidump runs':
        return (len(tags_of(lambda t: any(x == 0 for x in V[t]['dumps']), tgx)), n,
                tl(lambda t: any(x == 0 for x in V[t]['dumps'])))
    if what == 'minidump with bytes runs':
        return (len(tags_of(lambda t: any(x > 0 for x in V[t]['dumps']), tgx)), n,
                tl(lambda t: any(x > 0 for x in V[t]['dumps'])))
    if what == 'reached exit reporter':
        return (sum(1 for t in tgx if V[t]['rep'] == 'yes'), n)
    if what == 'any post-mortem file':
        return (len(tags_of(lambda t: V[t]['pm'] > 0, tgx)), n, tl(lambda t: V[t]['pm'] > 0))
    if what == 'report holds CRASH_TEST breadcrumb':
        return (len(tags_of(lambda t: V[t]['bcct'] > 0, tgx)), n, tl(lambda t: V[t]['bcct'] > 0))
    if what == 'distinct banner instruction addresses':
        s = sorted({V[t]['seh'] for t in tgx if V[t]['seh'] != '-'})
        return (len(s), ' '.join(s))
    if what == 'distinct banner fault addresses':
        s = sorted({V[t]['fault'] for t in tgx if V[t]['fault'] != '-'})
        return (len(s), ' '.join(s))
    if what == 'window created line':
        s = tags_of(lambda t: V[t]['win'] == 'yes', tgx)
        return (len(s), n, ' '.join(sorted({V[t]['flags'] for t in s})))
    if what == 'distinct renderer initialized lines':
        s = sorted({V[t]['rend'] for t in tgx})
        return (len(s), ' '.join(s))
    if what == 'distinct SDL init lines':
        s = sorted({V[t]['sdl'] for t in tgx})
        return (len(s), ' '.join(s))
    if what == 'entering main loop line':
        return (sum(1 for t in tgx if V[t]['loop'] > 0), n)
    if what == 'crash-test firing line':
        return (len(tags_of(lambda t: V[t]['ctf'] > 0, tgx)), n, tl(lambda t: V[t]['ctf'] > 0))
    if what == 'last tee log line':
        tally = collections.Counter(V[t]['last'] for t in tgx)
        return (g[0], tally.get(g[0], 0), n)
    if what == 'starting state':
        same = [t for t in tgx if V[t]['saves'] == '%s file(s) %s B, crash %s file(s)' % (g[0], g[1], g[2])]
        return (g[0], g[1], g[2], len(same), n)
    return None

PATTERNS = [
    ('exit status', r'^exit (0x[0-9A-F]{8}) : (\d+) of (\d+)$'),
    ('shape', r'^shape (dump \+ report|dump only|report only|nothing): (\d+) of (\d+)$'),
    ('crash banner runs', r"^runs whose tee log carries a crash banner: (\d+) of (\d+) \((.*)\)$"),
    ("writer's breadcrumb runs", r"^runs whose tee log carries the writer's own breadcrumb: (\d+) of (\d+) \((.*)\)$"),
    ('banner with no breadcrumb', r'^runs with a banner and no writer breadcrumb: (\d+) of (\d+) \((.*)\)$'),
    ('0 B minidump runs', r'^runs that left a 0 B minidump: (\d+) of (\d+) \((.*)\)$'),
    ('minidump with bytes runs', r'^runs that left a minidump with bytes in it: (\d+) of (\d+) \((.*)\)$'),
    ('reached exit reporter', r'^runs that reached their exit reporter \(last_run_report\.json present in the copy\): (\d+) of (\d+)$'),
    ('any post-mortem file', r'^runs that left any post-mortem file: (\d+) of (\d+) \((.*)\)$'),
    ('report holds CRASH_TEST breadcrumb', r'^runs whose run report holds a CRASH_TEST breadcrumb: (\d+) of (\d+) \((.*)\)$'),
    ('distinct banner instruction addresses', r'^distinct instruction addresses in the banners of this cell: (\d+) \((.*)\)$'),
    ('distinct banner fault addresses', r'^distinct fault addresses in the banners of this cell: (\d+) \((.*)\)$'),
    ('window created line', r'^runs whose tee log has a window created line: (\d+) of (\d+); flags values seen: (.*)$'),
    ('distinct renderer initialized lines', r"^distinct renderer initialized lines in this cell's tee logs: (\d+) \((.*)\)$"),
    ('distinct SDL init lines', r"^distinct SDL init lines in this cell's tee logs: (\d+) \((.*)\)$"),
    ('entering main loop line', r'^runs whose tee log holds an entering main loop line: (\d+) of (\d+)$'),
    ('crash-test firing line', r'^runs whose tee log holds a crash-test firing line: (\d+) of (\d+) \((.*)\)$'),
    ('last tee log line', r'^last line of the tee log: (.*) : (\d+) of (\d+)$'),
    ('starting state', r'^starting state as that run read it: saves (\d+) file\(s\) (\d+) B, crash (\d+) file\(s\) : (\d+) of (\d+)$'),
]
for ln in rec:
    m = HEAD.match(ln.strip())
    if m:
        CUR = m.group(1)
        tgx = cond[CUR]
        reg('cell header: %s' % CUR,
            (m.group(2), '..', m.group(3), '%s run(s)' % m.group(4)),
            (tgx[0], '..', tgx[-1], '%d run(s)' % len(tgx)))
        continue
    if CUR is None:
        continue
    # The cell's own claim lines are indented four spaces; the two-space lines after the four
    # condition blocks belong to the all-runs summary and are checked separately below.
    if not ln.startswith('    '):
        continue
    s = ln.strip()
    for what, rx in PATTERNS:
        m = re.match(rx, s)
        if not m:
            continue
        KINDS[(CUR, what)] += 1
        got = cell_claim(CUR, what, m.groups())
        if got is not None:
            reg('%s | %s' % (CUR, what), m.groups(), got)
        break

# ---- the cell sections: header lines, per-copy lines, per-block audits, shared-copy lines ----
CELLHDR = re.compile(r'^--- (control|audio|soft|forced) : ([A-D][0-9]+) \.\. ([A-D][0-9]+) : (\d+) run\(s\) ---$')
CTRLCOPY = re.compile(r'^  (rel-p19ctrl\d) : runs (\d+) +caught (\d+) of (\d+) \((.*?)\) +exits: (.*?)'
                      r' +shapes: (.*?)\s*$')
AUDCOPY = re.compile(r'^  (rel-p19aud\d) : runs (\d+) +caught (\d+) of (\d+) \((.*?)\) +exits: (.*?)\s*$')
SOFTCOPY = re.compile(r'^  (rel-p19soft\d) : soft runs (\d+) caught (\d+) exits (.*?)   forced runs (\d+) '
                      r'caught (\d+) exits (.*?)  CRASH_TEST breadcrumb in the run report (\d+) of (\d+)$')
RATELINE = re.compile(r'^  per-block caught rates, in pass order: (.*?)   whole cell: (\d+)/(\d+)$')
FORCESS = re.compile(r'^  per-block audit of what those runs held in force: (.*)$')
RENDSS = re.compile(r'^  per-block audit of what those runs reported bringing up: (.*)$')
AUDADDR = re.compile(r'^  audio-cell instruction-address/exit row: (\S+) exit (0x[0-9A-F]{8}) : (\d+) of (\d+)$')
AUDBC = re.compile(r'^  audio-cell run-report breadcrumb row: crash-test breadcrumb count (-?\d+) : (\d+) of (\d+)$')
def mixex(ts):
    c = collections.Counter(V[t]['exit'] for t in ts)
    return ' '.join('%s x%d' % (k, c[k]) for k in sorted(c))
def mixsh(ts):
    c = collections.Counter(V[t]['shape'] for t in ts)
    return ' '.join('%s x%d' % (k, c[k]) for k in sorted(c))
def ctrlblocks():
    return [b for b in sorted({V[t]['block'] for t in order if V[t]['cond'] == 'control'},
                              key=lambda x: int(x[4:]))]
nhdr = ncopy = nsoft = nrate = 0
for ln in rec:
    m = CELLHDR.match(ln.strip())
    if m:
        nhdr += 1
        c = m.group(1)
        tgx = cond[c]
        reg('cell header line: %s' % c,
            (m.group(2), '..', m.group(3), '%s run(s)' % m.group(4)),
            (tgx[0], '..', tgx[-1], '%d run(s)' % len(tgx)))
        continue
    m = CTRLCOPY.match(ln)
    if m:
        ncopy += 1
        copy = m.group(1)
        tgx = tags_of(lambda t: V[t]['copy'].lower() == copy.lower() and V[t]['cond'] == 'control')
        caught = tags_of(lambda t: V[t]['banner'] > 0, tgx)
        reg('control copy line: %s' % copy,
            (m.group(2), 'caught', m.group(3), 'of', m.group(4), m.group(5), 'exits', m.group(6),
             'shapes', m.group(7)),
            (len(tgx), 'caught', len(caught), 'of', len(tgx), ' '.join(caught), 'exits', mixex(tgx),
             'shapes', mixsh(tgx)))
        continue
    m = AUDCOPY.match(ln)
    if m:
        ncopy += 1
        copy = m.group(1)
        tgx = tags_of(lambda t: V[t]['copy'].lower() == copy.lower() and V[t]['cond'] == 'audio')
        caught = tags_of(lambda t: V[t]['banner'] > 0, tgx)
        reg('audio copy line: %s' % copy,
            (m.group(2), 'caught', m.group(3), 'of', m.group(4), m.group(5), 'exits', m.group(6)),
            (len(tgx), 'caught', len(caught), 'of', len(tgx), ' '.join(caught), 'exits', mixex(tgx)))
        continue
    m = SOFTCOPY.match(ln)
    if m:
        nsoft += 1
        copy = m.group(1)
        cs = tags_of(lambda t: V[t]['copy'].lower() == copy.lower() and V[t]['cond'] == 'soft')
        ds = tags_of(lambda t: V[t]['copy'].lower() == copy.lower() and V[t]['cond'] == 'forced')
        reg('shared copy line: %s' % copy,
            (m.group(2), 'caught', m.group(3), m.group(4), 'forced runs', m.group(5), 'caught', m.group(6),
             m.group(7), 'breadcrumb', m.group(8), 'of', m.group(9)),
            (len(cs), 'caught', sum(1 for t in cs if V[t]['banner'] > 0), mixex(cs), 'forced runs', len(ds),
             'caught', sum(1 for t in ds if V[t]['banner'] > 0), mixex(ds), 'breadcrumb',
             sum(1 for t in ds if V[t]['bcct'] > 0), 'of', len(ds)))
        continue
    m = RATELINE.match(ln)
    if m:
        nrate += 1
        want = []
        for b in ctrlblocks():
            tgx = tags_of(lambda t: V[t]['block'] == b)
            want.append(b)
            want.append('%d/%d' % (sum(1 for t in tgx if V[t]['banner'] > 0), len(tgx)))
        reg('control per-block caught rates', m.group(1).split(), want)
        reg('control whole-cell caught rate',
            ('%s/%s' % (m.group(2), m.group(3)),),
            ('%d/%d' % (sum(1 for t in cond['control'] if V[t]['banner'] > 0), len(cond['control'])),))
        continue
    m = FORCESS.match(ln)
    if m:
        want = []
        for b in ctrlblocks():
            tgx = tags_of(lambda t: V[t]['block'] == b)
            want.append('%s audio-wasapi %d/%d window-line %d/%d'
                        % (b, sum(1 for t in tgx if V[t]['audiorun'] == 'wasapi'), len(tgx),
                           sum(1 for t in tgx if V[t]['win'] == 'yes'), len(tgx)))
        reg('control per-block audit of what was held in force', m.group(1).split('  '), want)
        continue
    m = RENDSS.match(ln)
    if m:
        want = []
        for b in ctrlblocks():
            tgx = tags_of(lambda t: V[t]['block'] == b)
            want.append('%s renderer %s sdl %s loop %d of %d'
                        % (b, ','.join(sorted({V[t]['rend'] for t in tgx})),
                           ' ; '.join(sorted({V[t]['sdl'] for t in tgx})),
                           sum(1 for t in tgx if V[t]['loop'] > 0), len(tgx)))
        reg('control per-block audit of what was brought up', m.group(1).split('   '), want)
        continue
    m = AUDADDR.match(ln)
    if m:
        tgx = cond['audio']
        want = [t for t in tgx if V[t]['seh'] == m.group(1) and V[t]['exit'] == m.group(2)]
        reg('audio instruction-address/exit row: %s %s' % (m.group(1), m.group(2)),
            (m.group(3), m.group(4)), (len(want), len(tgx)))
        continue
    m = AUDBC.match(ln)
    if m:
        tgx = cond['audio']
        want = [t for t in tgx if V[t]['bcct'] == int(m.group(1))]
        reg('audio run-report breadcrumb row: count %s' % m.group(1),
            (m.group(2), m.group(3)), (len(want), len(tgx)))
        continue
out.append('cell header lines: %d   per-copy lines: %d   shared-copy lines: %d   per-block rate lines: %d'
           % (nhdr, ncopy, nsoft, nrate))
for n, lbl, got in ((4, 'cell header lines', nhdr), (9, 'per-copy lines (six control + three audio)', ncopy),
                    (2, 'shared soft/forced copy lines', nsoft), (1, 'per-block caught-rate lines', nrate)):
    if got != n:
        mis.append('expected %d %s in the pass log, found %d' % (n, lbl, got))
for c in cond:
    out.append('  %s cell: %d kinds of claim line checked'
               % (c, len({k for (cc, k) in KINDS if cc == c})))

# ---- the side-by-side table ---------------------------------------------------------------
SBS = re.compile(r'^  (\w+)\s+runs\s+(\d+)\s+caught a fault \(crash banner\)\s+(\d+)\s+left any post-mortem\s+(\d+)'
                 r'\s+reached the exit reporter\s+(\d+)\s+0xC0000374\s+(\d+)\s+0xC0000005\s+(\d+)'
                 r'\s+0xC000041D\s+(\d+)\s+0x00000000\s+(\d+)\s+other exit\s+(\d+)$')
nSBS = 0
for ln in rec:
    m = SBS.match(ln)
    if not m:
        continue
    nSBS += 1
    c = m.group(1)
    tgx = cond[c]
    def cnt(pred):
        return sum(1 for t in tgx if pred(t))
    reg('side by side: %s' % c, m.groups()[1:],
        (len(tgx), cnt(lambda t: V[t]['banner'] > 0), cnt(lambda t: V[t]['pm'] > 0),
         cnt(lambda t: V[t]['rep'] == 'yes'), cnt(lambda t: V[t]['exit'] == '0xC0000374'),
         cnt(lambda t: V[t]['exit'] == '0xC0000005'), cnt(lambda t: V[t]['exit'] == '0xC000041D'),
         cnt(lambda t: V[t]['exit'] == '0x00000000'),
         cnt(lambda t: V[t]['exit'] not in ('0xC0000374', '0xC0000005', '0xC000041D', '0x00000000'))))
if nSBS != 4:
    mis.append('expected 4 side-by-side table rows, got %d' % nSBS)

# ---- the configuration audit cross-tabs ----------------------------------------------------
rows_for_broken('  renderer-initialized / exit / config-key row: ',
                collections.Counter('%s / %s / asked %s' % (V[t]['rend'], V[t]['exit'], V[t]['rendcfg'])
                                    for t in order))
rows_for_broken('  SDL-init / exit / env-audio row: ',
                collections.Counter('%s / %s / asked audio %s' % (V[t]['sdl'], V[t]['exit'], V[t]['audiorun'])
                                    for t in order))
rows_for_broken('  entering-main-loop / condition / exit row: ',
                collections.Counter('main loop lines %d / %s / %s' % (V[t]['loop'], V[t]['cond'], V[t]['exit'])
                                    for t in order))
rows_for_broken('  crash-test firing row: ',
                collections.Counter('crash-test firing lines in output %d / in run report %d / %s / exit %s'
                                    % (V[t]['ctf'], V[t]['bcct'], V[t]['cond'], V[t]['exit']) for t in order))

# ---- the "all 108 runs together" block ------------------------------------------------------
def one(rx, fn, label):
    hits = [l for l in rec if re.match(rx, l)]
    if len(hits) != 1:
        mis.append('expected 1 pass line matching %r, got %d' % (rx, len(hits)))
        return
    reg(label, re.match(rx, hits[0]).groups(), fn())

addr_all = [V[t]['seh'] for t in order if V[t]['seh'] != '-']
fault_all = [V[t]['fault'] for t in order if V[t]['fault'] != '-']
one(r"^  runs: (\d+)   runs with a crash banner: (\d+)   runs with the writer's breadcrumb: (\d+)$",
    lambda: (len(order), sum(1 for t in order if V[t]['banner'] > 0),
             sum(1 for t in order if V[t]['bcw'] != '-')), 'all runs: banners and breadcrumb')
one(r'^  runs leaving a 0 B minidump: (\d+)   runs leaving a minidump with bytes: (\d+)$',
    lambda: (sum(1 for t in order for x in V[t]['dumps'] if x == 0),
             sum(1 for t in order for x in V[t]['dumps'] if x > 0)), 'all runs: dump bytes')
one(r'^  runs leaving any post-mortem file: (\d+)   runs reaching the exit reporter: (\d+)$',
    lambda: (sum(1 for t in order if V[t]['pm'] > 0),
             sum(1 for t in order if V[t]['rep'] == 'yes')), 'all runs: post-mortem and reporter')
if True:
    lines = [l for l in rec if re.match(r'^  exit 0x[0-9A-F]{8} : \d+ of \d+$', l)]
    want = sorted('%s ~ %d ~ %d' % (k, n, len(order))
                  for k, n in collections.Counter(V[t]['exit'] for t in order).items())
    got = sorted(' ~ '.join(m.groups()) for l in lines for m in [re.match(r'^  exit (0x[0-9A-F]{8}) : (\d+) of (\d+)$', l)] if m)
    reg('all runs: exit status rows', sorted(got), want)
    out.append('%-62s pass %d row(s), recomputed %d row(s), identical: %s'
               % ('exit status rows over all runs', len(lines), len(want), 'yes' if got == want else 'NO'))
    if got != want:
        mis.append('exit status rows: pass %r vs recomputed %r' % (got, want))
one(r'^  crash banners seen across the pass: (\d+), at (\d+) distinct instruction address\(es\): (.*)$',
    lambda: (len(addr_all), len(set(addr_all)), ' '.join(sorted(set(addr_all)))),
    'all runs: crash banner addresses')
one(r'^  fault addresses seen across the pass: (\d+), (\d+) distinct: (.*)$',
    lambda: (len(fault_all), len(set(fault_all)), ' '.join(sorted(set(fault_all)))),
    'all runs: referenced addresses')
one(r'^  which conditions the caught runs fall in: (.*)$',
    lambda: ('; '.join('%s x%d' % (c, sum(1 for t in cond[c] if V[t]['banner'] > 0))
                       for c in sorted(cond) if any(V[t]['banner'] > 0 for t in cond[c])),),
    'all runs: caught runs by condition')
rows_for('  instruction-address/exit row across the pass: ',
         r'^  instruction-address/exit row across the pass: (\S+) exit (0x[0-9A-F]{8}) : (\d+)$',
         collections.Counter('%s ~ %s' % (V[t]['seh'], V[t]['exit']) for t in order if V[t]['seh'] != '-'))
rows_for('  instruction-address/condition row across the pass: ',
         r'^  instruction-address/condition row across the pass: (\S+) condition (\w+) : (\d+)$',
         collections.Counter('%s ~ %s' % (V[t]['seh'], V[t]['cond']) for t in order if V[t]['seh'] != '-'))
rows_for('  window-line flags/exit row across the pass: ',
         r'^  window-line flags/exit row across the pass: window line (yes|no) (\S*) / exit (0x[0-9A-F]{8}) : (\d+)$',
         collections.Counter('%s ~ %s ~ %s' % (V[t]['win'], V[t]['flags'], V[t]['exit'])
                             for t in order))
rows_for('  condition/shape row across the pass: ',
         r'^  condition/shape row across the pass: (\w+) / (dump \+ report|dump only|report only|nothing) : (\d+)$',
         collections.Counter('%s ~ %s' % (V[t]['cond'], V[t]['shape']) for t in order))
rows_for('  frame-count row across the pass: ',
         r'^  frame-count row across the pass: quit frames (\S+) : (\d+)$',
         collections.Counter('%s' % V[t]['frames'] for t in order))
one(r'^  runs across which a WER report dir named shadowrun was present: (\d+) of (\d+); runs across which the WER dir count changed: (\d+) of (\d+)$',
    lambda: (sum(1 for t in order if int(V[t]['wha']) > 0 or int(V[t]['whb']) > 0), len(order),
             sum(1 for t in order if V[t]['wb'] != V[t]['wa']), len(order)),
    'all runs: WER observation')
banc = collections.Counter((V[t]['cond'], V[t]['banner']) for t in order if V[t]['banner'] > 0)
got = [l.strip() for l in rec if l.strip().startswith('crash-banner line counts among caught runs')]
# The pass prints one line per condition, in the order it set up the cells, including conditions
# where nothing was caught: those end with just " : " (a soft run never printed a banner line).
want = [('crash-banner line counts among caught runs, %s : %s'
         % (c, ' '.join('%d line(s) x%d' % (b, banc[(c, b)]) for b in sorted(x for (cc, x) in banc if cc == c)))).strip()
        for c in cond]
reg('crash-banner line counts by condition', sorted(got), sorted(want))
sizes = sorted({x for t in order for x in V[t]['dumps']})
one(r'^  distinct minidump sizes across the pass: (\d+)  \((.*)\)$',
    lambda: (len(sizes), ' '.join(str(s) for s in sizes)), 'all runs: distinct minidump sizes')
zero = [t for t in order if any(x == 0 for x in V[t]['dumps'])]
zrows = [l for l in rec if l.strip().startswith('0-byte dump run ')]
if zero or zrows:
    mis.append('0 B minidumps: recomputation finds %d run(s), the pass printed %d line(s)'
               % (len(zero), len(zrows)))
else:
    out.append('0 B minidumps: the pass printed none and the fetched dumps confirm that')

# ---- the machine-readable verdict line ------------------------------------------------------
KEYMAP = {
    'runs': lambda: len(order),
    'control': lambda: len(cond['control']), 'audio': lambda: len(cond['audio']),
    'soft': lambda: len(cond['soft']), 'forced': lambda: len(cond['forced']),
    'control_caught': lambda: sum(1 for t in cond['control'] if V[t]['banner'] > 0),
    'audio_caught': lambda: sum(1 for t in cond['audio'] if V[t]['banner'] > 0),
    'soft_caught': lambda: sum(1 for t in cond['soft'] if V[t]['banner'] > 0),
    'forced_caught': lambda: sum(1 for t in cond['forced'] if V[t]['banner'] > 0),
    'forced_crashtest_breadcrumb': lambda: sum(1 for t in cond['forced'] if V[t]['bcct'] > 0),
    'forced_fired_lines': lambda: sum(1 for t in cond['forced'] if V[t]['ctf'] > 0),
    'main_loop_runs': lambda: sum(1 for t in order if V[t]['loop'] > 0),
    'distinct_renderer': lambda: len({V[t]['rend'] for t in order}),
    'distinct_sdlinit': lambda: len({V[t]['sdl'] for t in order}),
    'banner_runs': lambda: sum(1 for t in order if V[t]['banner'] > 0),
    'breadcrumb_runs': lambda: sum(1 for t in order if V[t]['bcw'] != '-'),
    'zero_dump_runs': lambda: sum(1 for t in order for x in V[t]['dumps'] if x == 0),
    'full_dump_runs': lambda: sum(1 for t in order for x in V[t]['dumps'] if x > 0),
    'report_runs': lambda: sum(1 for t in order if V[t]['rep'] == 'yes'),
    'artifact_runs': lambda: sum(1 for t in order if V[t]['pm'] > 0),
    'dumps': lambda: len([x for t in order for x in V[t]['dumps']]),
    'crashjson': lambda: len([x for t in order for x in V[t]['jl']]),
    'distinctseh': lambda: len(set(addr_all)), 'distinctfault': lambda: len(set(fault_all)),
    'wer_named_runs': lambda: sum(1 for t in order if int(V[t]['wha']) > 0 or int(V[t]['whb']) > 0),
    'wer_moved_runs': lambda: sum(1 for t in order if V[t]['wb'] != V[t]['wa']),
}
vl = [l for l in rec if l.startswith('PROBE19 RESULT')]
if len(vl) != 1:
    mis.append('expected 1 PROBE19 RESULT line, got %d' % len(vl))
else:
    body = vl[0][vl[0].index('(') + 1:].rstrip(')')
    passed = dict(kv.split('=', 1) for kv in body.split(', '))
    missing = sorted(set(passed) - set(KEYMAP) - {'copyexe', 'roms', 'mapping'})
    if missing:
        mis.append('verdict fields this witness does not recompute: %s' % ', '.join(missing))
    for k in sorted(KEYMAP):
        if k not in passed:
            mis.append('the verdict line has no %s field' % k)
            continue
        reg('verdict: %s' % k, (passed[k],), (KEYMAP[k](),))
    # the three flags at the end of the verdict line are the pass's own self-checks; this witness
    # re-derives each of them in its own section and reports them there.
    for k in ('copyexe', 'roms', 'mapping'):
        if k not in passed:
            mis.append('the verdict line has no %s field' % k)
        elif passed[k] != 'True':
            mis.append('the verdict line reports %s=%s; section 1 checks the copy of the exe, '
                       'section 2 the ROM copies and section 1 the self-check digest' % (k, passed[k]))

out.append('')
ndiff = 0
for label, want, gotv in CLAIMS:
    ok = want == gotv
    if not ok:
        ndiff += 1
        mis.append('%s: pass printed [%s], the fetched bytes give [%s]' % (label, want, gotv))
    out.append('%-58s %s' % (label[:58], 'agrees' if ok else 'DIFFERS  pass [%s] vs recomputed [%s]' % (want, gotv)))
out.append('claim values compared against the pass: %d   of those, disagreeing: %d' % (len(CLAIMS), ndiff))
open(sys.argv[3], 'w').write('\n'.join(out) + '\n')
open(sys.argv[4], 'w').write('\n'.join(mis) + ('\n' if mis else ''))
PY
sed 's/^/  /' "$tmpd/sec3b.txt" | sed 's/[[:space:]]*$//'
echo
n3bmis=$( [ -s "$tmpd/sec3bmis.txt" ] && grep -c . "$tmpd/sec3bmis.txt" || printf 0 )
[ -s "$tmpd/sec3bmis.txt" ] && grep -n . "$tmpd/sec3bmis.txt" | sed 's/^/  /'
check "claims the pass printed that this witness cannot confirm from the fetched bytes" "$n3bmis" "0"

# ---------------------------------------------------------------------------------------------
# What each run held in force, and what the box's own read-only surroundings looked like around it.
# ---------------------------------------------------------------------------------------------
echo "=== 4. the configuration in force, read back out of the pass's own per-run records ==="
python3 - "$tmpd/tables.json" "$tmpd/sec4.txt" "$tmpd/sec4mis.txt" <<'PY'
import collections, json, sys
T = json.load(open(sys.argv[1]))
order, row, detail = T['order'], T['row'], T['detail']
out, mis = [], []
byCond = collections.OrderedDict()
for t in order:
    byCond.setdefault(row[t]['cond'], []).append(t)
for c, tg in byCond.items():
    tuples = collections.Counter()
    for t in tg:
        d = detail[t]
        tuples[(d['cfgrend'][0], d['cfgrend'][1], d['envline'][0], d['envline'][1], d['envline'][2], d['cfgcount'][0])] += 1
    for k, n in sorted(tuples.items()):
        out.append('%-8s in force for %2d of %d runs : config Renderer=%s (asked %s), %s Renderer line(s) in that copy\'s'
                   ' [Graphics] section,  SDL_VIDEODRIVER=%s  SDL_AUDIODRIVER=%s  SNESRECOMP_CRASH_TEST=%s'
                   % (c, n, len(tg), k[0], k[1], k[5], k[2], k[3], k[4]))
    if len(tuples) != 1:
        mis.append('condition %s: %d different (config, environment) combinations across its %d runs' % (c, len(tuples), len(tg)))
    copies, blocks = [], []
    for t in tg:
        if row[t]['copy'] not in copies:
            copies.append(row[t]['copy'])
        if row[t]['block'] not in blocks:
            blocks.append(row[t]['block'])
    out.append('%-8s copies used: %d (%s)   blocks: %s' % (c, len(copies), ' '.join(copies), ' '.join(blocks)))
out.append('')
bad = collections.Counter()
what = {
    'saves': '4 save file(s) totalling 32768 B before the run, and the same 4 file(s) / 32768 B after it',
    'crash_before': 'no crash_* file in its copy before the run started',
    'wer': '314 WER ReportArchive dirs before and after, 0 of them named shadowrun before and after',
    'video_driver': 'SDL_VIDEODRIVER=windows',
    'crash_after_vs_harvest': 'the crash_* files its copy held afterwards are exactly what that run harvested',
}
for t in order:
    d = detail[t]
    if d['saves'] != ['4', '32768', '4', '32768']:
        bad['saves'] += 1
    if d['crashfiles'][0] != '0':
        bad['crash_before'] += 1
    if d['wer'] != ['314', '314', '0', '0']:
        bad['wer'] += 1
    if d['envline'][0] != 'windows':
        bad['video_driver'] += 1
    if len(d['crashfiles']) > 1 and d['crashfiles'][1] != d['pcount'][1]:
        bad['crash_after_vs_harvest'] += 1
for k in ('saves', 'crash_before', 'wer', 'video_driver', 'crash_after_vs_harvest'):
    if bad[k]:
        out.append('runs whose %s is not what the other runs of this pass recorded: %d of %d' % (k, bad[k], len(order)))
    else:
        out.append('all %d runs recorded the same %s: %s' % (len(order), k, what[k]))
open(sys.argv[2], 'w').write('\n'.join(out) + '\n')
open(sys.argv[3], 'w').write('\n'.join(mis) + ('\n' if mis else ''))
PY
while IFS= read -r line; do printf '  %s\n' "$line"; done < "$tmpd/sec4.txt"
n4mis=$( [ -s "$tmpd/sec4mis.txt" ] && grep -c . "$tmpd/sec4mis.txt" || printf 0 )
check "conditions whose runs all held one configuration and environment" "$n4mis" "0"
echo
echo "  the shipped tree, hashed by the pass itself before any copy was made and again after the last"
echo "  copy was removed.  Those two readings are what a read-only round has to look like:"
python3 - "$tmpd/rec.txt" "$tmpd/sec4ship.txt" <<'PY'
import re, sys
lines = open(sys.argv[1], encoding='utf-8').read().split('\n')
DIG = re.compile(r'^  (?P<label>[^ ].*?) +(?P<sz>[0-9]+) B  sha256 (?P<h>[0-9a-f]{64})$')
got = {}
for l in lines:
    m = DIG.match(l)
    if m:
        lab = m.group('label').strip().replace(' (read-only)', '')
        if lab.endswith(', before'):      # 'exe of record, before' pairs with '..., after'
            lab = lab[:-len(', before')]
        got.setdefault(lab, []).append('%s %s' % (m.group('sz'), m.group('h')))
out, bad = [], 0
for label in sorted(k for k in got if k.endswith(', after')):
    base = label[:-len(', after')]
    if base not in got:
        continue
    b, a = got[base], got[label]
    same = b == a
    bad += 0 if same else 1
    out.append('%-42s %s' % (base, ' '.join(b)))
    out.append('%-42s %s   %s' % (label, ' '.join(a), 'unchanged' if same else 'CHANGED'))
for l in lines:
    if 'shipped Release dir at probe start' in l or 'shipped Release dir after the round' in l:
        out.append(' '.join(l.split()))
open(sys.argv[2], 'w').write('\n'.join(out) + '\n')
open(sys.argv[2] + '.cnt', 'w').write('%d %d\n' % (len([1 for l in out if l.endswith('unchanged')]), bad))
PY
while IFS= read -r line; do printf '  %s\n' "$line"; done < "$tmpd/sec4ship.txt"
read nship nshipbad < "$tmpd/sec4ship.txt.cnt"
check "shipped files re-hashed at the end of the pass and found unchanged" "$nship" "7"
check "shipped files that changed during the pass" "$nshipbad" "0"

# ---------------------------------------------------------------------------------------------
# The 28 post-mortems this pass caught, read three ways: the dump's own exception stream, the module
# record inside that same dump, the report file the port wrote beside it, and the banner the run
# printed on its own stdout.  All four have to name the same instruction.
# ---------------------------------------------------------------------------------------------
echo
echo "=== 5. the 28 post-mortems, each read against the module records inside its own capture ==="
for t in $(python3 -c '
import json,sys
T=json.load(open(sys.argv[1]))
print(" ".join(t for t in T["order"] if any(x.startswith("crash_minidump_") for x in T["files"][t]["artifacts"])))' "$tmpd/tables.json"); do
  d=$(find "$rb/p19crash/$t" -name 'crash_minidump_*' | sort | head -1)
  python3 -B "$root/tests/winprobe/minidump_report.py" "$d" > "$tmpd/md_$t.txt" 2>&1
done
python3 - "$rb" "$tmpd" <<'PY'
import collections, hashlib, json, os, re, sys
rb, tmpd = sys.argv[1], sys.argv[2]
T = json.load(open(os.path.join(tmpd, 'tables.json')))
order, files, rows = T['order'], T['files'], T['row']
printed, mods, mis, tabs = [], collections.OrderedDict(), [], collections.Counter()
ties = {}
nrep_ident = 0
for t in order:
    f = files[t]
    dm = sorted(x for x in f['artifacts'] if x.startswith('crash_minidump_'))
    js = sorted(x for x in f['artifacts'] if x.startswith('crash_report_'))
    if not dm:
        continue
    ddir = os.path.join(rb, 'p19crash', t)
    jr = os.path.join(ddir, js[0])
    # The report the port wrote beside its own dump, and the copy of it the pass also fetched at the
    # top level of the fetch: the same bytes, so anything read from one holds for the other.
    h1 = hashlib.sha256(open(jr, 'rb').read()).hexdigest()
    if h1 == f['rep_sha']:
        nrep_ident += 1
    else:
        mis.append('%s: the report beside the dump (%s) and the pass report copy (%s) differ'
                   % (t, h1[:16], (f['rep_sha'] or '')[:16]))
    txt = open(os.path.join(tmpd, 'md_%s.txt' % t)).read()
    code = re.search(r'exception code +(0x[0-9A-Fa-f]+)', txt)
    a = re.search(r'exception address +(0x[0-9A-Fa-f]+) +(\S+) \+ (0x[0-9A-Fa-f]+)', txt)
    p0 = re.search(r'\[0\] (0x[0-9A-Fa-f]+)', txt)
    p1 = re.search(r'\[1\] (0x[0-9A-Fa-f]+) +<- address referenced', txt)
    modname, modoff = a.group(2), int(a.group(3), 16)
    # the module record inside this same dump, for the module the exception address names
    ml = re.search(r'\n  (0x[0-9A-F]+) \+0x([0-9A-F]+)  (0x[0-9A-F]+)  (\S*%s)' % re.escape(modname), txt)
    mods.setdefault((modname, modoff), []).append(t)
    ties.setdefault(modname, []).append((int(ml.group(3), 16), int(ml.group(2), 16)))
    acc = 'write' if int(p0.group(1), 16) == 1 else 'read'
    tabs[('%s + 0x%X' % (modname, modoff), rows[t]['cond'], rows[t]['exit'], acc)] += 1
    printed.append('%-4s %-8s dump %s B  %s at %s + 0x%X   %s, referenced %s   module record base %s size %s stamp %s'
                   % (t, rows[t]['cond'], os.path.getsize(os.path.join(ddir, dm[0])), code.group(1),
                      modname, modoff, acc, p1.group(1), ml.group(1), ml.group(2), ml.group(3)))
    want = a.group(1).upper()
    if rows[t]['seh'].upper().replace('0X', '') != '%016X' % int(want, 16):
        mis.append('%s: the banner it printed names %s, its dump names %s' % (t, rows[t]['seh'], want))
    if f['sehjson'] and int(f['sehjson']['address']) != int(want, 16):
        mis.append('%s: its report file names 0x%016X, its dump names %s' % (t, int(f['sehjson']['address']), want))
    if f['sehjson'] and f['sehjson']['code'] != int(code.group(1), 16):
        mis.append('%s: report seh code %08X, dump exception code %s' % (t, f['sehjson']['code'], code.group(1)))
    if f['sehjson'] and f['sehjson']['access'] != acc:
        mis.append('%s: report says access %s, dump parameter[0] says %s' % (t, f['sehjson']['access'], acc))
    if int(code.group(1), 16) != int(rows[t]['exit'], 16):
        mis.append('%s: process exit %s, dump exception code %s' % (t, rows[t]['exit'], code.group(1)))
    if modname == 'ShadowrunSNESRecomp.exe' and rows[t]['copy'] not in ml.group(4):
        mis.append('%s: its port module record is %s, not the probe copy %s' % (t, ml.group(4), rows[t]['copy']))
    if modname == 'atio6axx.dll' and 'ShadowrunSNESRecomp.exe' not in txt:
        mis.append('%s: no port module record in that capture' % t)
open(os.path.join(tmpd, 'sec5.txt'), 'w').write('\n'.join(printed) + '\n')
open(os.path.join(tmpd, 'sec5tab.txt'), 'w').write('\n'.join(
    '%s   %-8s exit %s   %s : %d capture(s)' % (k[0], k[1], k[2], k[3], v)
    for k, v in sorted(tabs.items())) + '\n')
open(os.path.join(tmpd, 'sec5sites.txt'), 'w').write('\n'.join(
    '%s + 0x%-7X : %d capture(s)   %s' % (k[0], k[1], len(v), ' '.join(v))
    for k, v in sorted(mods.items())) + '\n')
open(os.path.join(tmpd, 'sec5cnt.txt'), 'w').write('%d %d %d\n' % (len(printed), nrep_ident, len(mis)))
open(os.path.join(tmpd, 'modties.json'), 'w').write(json.dumps(ties))
open(os.path.join(tmpd, 'sec5mis.txt'), 'w').write('\n'.join(mis) + ('\n' if mis else ''))
PY
read n5 nrep5 n5mis < "$tmpd/sec5cnt.txt"
printf '  %-84s %s\n' "post-mortem blocks read (a minidump plus the report written beside it)" "$n5"
while IFS= read -r line; do printf '  %s\n' "$line"; done < "$tmpd/sec5.txt"
echo "  --- the instruction sites these captures name, grouped ---"
while IFS= read -r line; do printf '  %s\n' "$line"; done < "$tmpd/sec5sites.txt"
echo "  --- module site x condition x exit x access kind ---"
while IFS= read -r line; do printf '  %s\n' "$line"; done < "$tmpd/sec5tab.txt"
check "captures whose report copy matches the report file lying beside its dump, byte for byte" "$nrep5" "$n5"
[ -s "$tmpd/sec5mis.txt" ] && grep -n . "$tmpd/sec5mis.txt" | sed 's/^/  /'
check "disagreements between what a caught run printed, reported and captured" "$n5mis" "0"
echo
echo "  The port module record inside each forced-cell capture is that run's own probe-local copy, so"
echo "  the offset below belongs to the exe of record this witness holds a byte-for-byte copy of."
printf '  %-84s %s\n' "the copy of the exe of record in this fetch" "$(size "$peexe") B $(hash "$peexe")"

# ---------------------------------------------------------------------------------------------
# The forced cell's fault decoded out of the fetched copy of the exe of record: the section table
# entry that covers the address the captures name, the .pdata record that bounds the function holding
# it, the bytes at that address, and what this host's objdump makes of the instructions around it.
# The address itself comes from section 5, not from a guess; everything else is read from the pinned
# file.  The pass also scanned that file for the crash-test literals, and its offsets are recomputed
# here from the fetched bytes.
# ---------------------------------------------------------------------------------------------
echo
echo "=== 6. the instruction the twelve forced-cell captures faulted on, read out of the exe bytes ==="
python3 - "$peexe" "$ati" "$tmpd" "$root/tests/winprobe" <<'PY'
import hashlib, json, os, re, struct, subprocess, sys
peexe, ati, tmpd, tools = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
sys.path.insert(0, tools)
import pe_function

out, mis = [], []

def head(path, label):
    data = open(path, 'rb').read()
    h = pe_function.parse(data)
    e = struct.unpack_from('<I', data, 0x3C)[0]
    opt = e + 24            # PE signature is 4 bytes; the COFF header is 20
    base = struct.unpack_from('<Q', data, opt + 0x18)[0]     # PE32+ ImageBase
    sizeimage = struct.unpack_from('<I', data, opt + 0x38)[0]    # PE32+ SizeOfImage
    out.append('%s' % label)
    out.append('    %d B  sha256 %s' % (len(data), hashlib.sha256(data).hexdigest()))
    out.append('    machine 0x%X  TimeDateStamp 0x%X  preferred ImageBase 0x%X  SizeOfImage 0x%X'
               % (h['machine'], h['stamp'], base, sizeimage))
    for s in h['secs']:
        out.append('    %-8s vaddr 0x%-8X vsize 0x%-8X raw 0x%-8X rawsize 0x%-8X'
                   % (s['name'], s['vaddr'], s['vsize'], s['rawptr'], s['rawsize']))
    return data, h, base

def pdata_entry(data, h, rva):
    for s in h['secs']:
        if s['name'] != '.pdata':
            continue
        n = s['rawsize'] // 12
        for i in range(n):
            b, e, u = struct.unpack_from('<3I', data, s['rawptr'] + i * 12)
            if b <= rva < e:
                return (b, e, u, i, n)
    return None

def objdump_range(path, base, lo, hi):
    r = subprocess.run(['objdump', '-d', '--triple=x86_64',
                        '--start-address=0x%X' % (base + lo), '--stop-address=0x%X' % (base + hi), path],
                       capture_output=True, text=True)
    keep = []
    for l in r.stdout.split('\n'):
        m = re.match(r'^\s*([0-9a-f]+):\s+(.*)$', l)
        if m:
            keep.append('0x%s  %s' % (m.group(1), m.group(2)))
    return keep

exeb, exeh, exebase = head(peexe, 'the copy of the exe of record that this pass staged and fetched:')
atib, atih, atibase = head(ati, 'the driver file this repository pins for the driver-side sites (sections 12/14/15/16/18/19):')

sites = {}
for l in open(os.path.join(tmpd, 'sec5sites.txt')):
    m = re.match(r'(\S+) \+ 0x([0-9A-F]+)\s*: (\d+) capture', l)
    if m:
        sites[(m.group(1), int(m.group(2), 16))] = int(m.group(3))
out.append('')
out.append('  the sites section 5 named: %s'
           % ',  '.join('%s + 0x%X (%d capture(s))' % (k[0], k[1], v) for k, v in sorted(sites.items())))

exe_sites = sorted(k[1] for k in sites if k[0] == 'ShadowrunSNESRecomp.exe')
ati_sites = sorted(k[1] for k in sites if k[0] == 'atio6axx.dll')
if len(exe_sites) != 1:
    mis.append('expected exactly one port-image site among the forced captures, got %r' % exe_sites)
if len(ati_sites) != 2:
    mis.append('expected exactly two driver-image sites among the opengl captures, got %r' % ati_sites)

if len(exe_sites) == 1:
    rva = exe_sites[0]
    sec, fo = pe_function.offset_of(exeh['secs'], rva, 12)
    out.append('')
    out.append('  the port-image site, in that file:')
    out.append('    RVA 0x%-8X falls in %s, which is file offset 0x%X' % (rva, sec, fo))
    out.append('    the twelve bytes there: %s' % ' '.join('%02X' % b for b in exeb[fo:fo + 12]))
    ent = pdata_entry(exeb, exeh, rva)
    if ent:
        out.append('    .pdata RUNTIME_FUNCTION covering it (record %d of %d): BeginAddress 0x%X  EndAddress 0x%X  UnwindInfo 0x%X'
                   % (ent[3], ent[4], ent[0], ent[1], ent[2]))
        body = objdump_range(peexe, exebase, ent[0], ent[1])
        open(os.path.join(tmpd, 'obj_forced.txt'), 'w').write('\n'.join(body) + '\n')
        hit = [l for l in body if l.startswith('0x%X' % (exebase + rva))]
        if hit:
            out.append('    at that address this host\'s objdump reads: %s' % hit[0])
        else:
            mis.append('objdump printed no instruction at 0x%X' % (exebase + rva))
            out.append('    objdump printed %d instruction line(s) for that function, none at the site' % len(body))
    else:
        mis.append('no .pdata record covers 0x%X' % rva)
        open(os.path.join(tmpd, 'obj_forced.txt'), 'w').write('')

out.append('')
out.append('  the crash-test literals in that file, found here as byte offsets, and the pass\'s own scan lines:')
# The pass scanned the same bytes for ten literals.  Take its needle list straight out of the probe
# source, recount every needle in the fetched bytes, and compare each of its printed scan lines
# against the recount.  Its count column is meaningless (Find-All returns a nested array, so
# @($hits).Count is 1 for every needle) and its offset column is what PowerShell's -f operator does
# to that nested array, so the comparison here works on the hex tokens each line mentions.
ps1 = open(os.path.join(tools, '19_rate_and_audio_cell.ps1'), encoding='utf-8').read()
scanline = [l for l in ps1.split('\n') if 'foreach ($needle in @(' in l]
assert len(scanline) == 1, scanline
needles = re.findall(r"'([^']*)'", scanline[0])
assert len(needles) == 11, needles   # two share a length; the by-length pairing below sorts that out

def rvas_of(offs, h, b):
    r = []
    for j in offs:
        for s in h['secs']:
            if s['rawptr'] <= j < s['rawptr'] + s['rawsize']:
                r.append('%s+0x%X' % (s['name'], s['vaddr'] + (j - s['rawptr'])))
                break
    return r

PASSSCAN = re.compile(r'^  occurrences of the name of length +(\d+): +\d+  at (.*)$')
passlines = {}
for l in open(os.path.join(tmpd, 'rec.txt'), encoding='utf-8'):
    m = PASSSCAN.match(l.rstrip())
    if m:
        toks = [t for t in re.split(r'\s+', m.group(2).strip()) if t and t != '0x']
        toks = [t[2:] if t.lower().startswith('0x') else t for t in toks]
        passlines.setdefault(int(m.group(1)), []).append([t.upper() for t in toks])

by_len = {}
for n in needles:
    by_len.setdefault(len(n), []).append(n)
if sorted(by_len) != sorted(passlines):
    mis.append('the pass printed scan lines for lengths %r, the probe searches needles of lengths %r'
               % (sorted(passlines), sorted(by_len)))
for ln in sorted(by_len):
    mine = []
    for n in by_len[ln]:
        offs, i = [], 0
        while True:
            j = exeb.find(n.encode(), i)
            if j < 0:
                break
            offs.append(j)
            i = j + 1
        mine.append((n, offs))
        out.append('    "%s": %d occurrence(s) at %s   as RVAs: %s'
                   % (n, len(offs), ' '.join('0x%X' % j for j in offs) or '(none)',
                      ',  '.join(rvas_of(offs, exeh, exeb)) or '-'))
    plines = passlines.get(ln, [])
    if len(mine) != len(plines):
        # Same length, two needles: pair each printed line with the needle whose offsets it could be.
        for toks in plines:
            who = [n for (n, offs) in mine if set(toks) <= set('%X' % j for j in offs)]
            if not who:
                mis.append('scan line for a needle of length %d lists %r, which no needle of that length'
                           ' has offsets among: %s' % (ln, toks, [' '.join('0x%X' % j for j in o) for _, o in mine]))
            else:
                out.append('    the pass\'s line for length %d listing %s is one of this recount of "%s"'
                           % (ln, ' '.join('0x' + t for t in toks) or '(none)', who[0]))
        continue
    for (n, offs), toks in zip(mine, plines):
        want = ['%X' % j for j in offs]
        if toks == want:
            out.append('    the pass\'s line for length %d matches this recount of "%s" offset for offset' % (ln, n))
        elif set(toks) <= set(want):
            out.append('    the pass\'s line for "%s" lists %s of its %d offset(s) %s - the %s it dropped are'
                       ' a formatting artifact of its nested Find-All result, and the recount above names them'
                       % (n, len(toks), len(offs), ' '.join('0x' + t for t in toks) or '(none)',
                          len(offs) - len(toks)))
        else:
            mis.append('the pass\'s scan line for "%s" lists %r, offsets this reading does not find among %r'
                       % (n, toks, want))
out.append('    (the pass\'s count column reads 1 for every needle: its Find-All returns a nested array, so')
out.append('     @($hits).Count is 1 whatever the needle; only the offsets in those lines carry information)')
out.append('')
out.append('  the format strings the four conditions\' printed lines come from, in the same fetched bytes:')
for lit, wantn in ((b'SDL init ok: video=%s audio=%s', 1), (b'renderer initialized: %s', 1),
                   (b'sdl-software', 1), (b'sdl-opengl', 0), (b'window created: %dx%d flags=0x%x', 1),
                   (b'entering main loop', 1), (b'exit: %s after %u frames', 1), (b'script f=%u quit', 1)):
    offs, i = [], 0
    while True:
        j = exeb.find(lit, i)
        if j < 0:
            break
        offs.append(j)
        i = j + 1
    out.append('    "%s": %d occurrence(s) at %s   as RVAs: %s'
               % (lit.decode(), len(offs), ' '.join('0x%X' % j for j in offs) or '(none)',
                  ',  '.join(rvas_of(offs, exeh, exeb)) or '-'))
    if len(offs) != wantn:
        mis.append('the fetched copy of the exe of record holds %d occurrence(s) of "%s", expected %d'
                   % (len(offs), lit.decode(), wantn))

ties = json.load(open(os.path.join(tmpd, 'modties.json'))) if os.path.exists(os.path.join(tmpd, 'modties.json')) else {}
out.append('')
out.append('  the module identity each capture recorded, against the files pinned here:')
for label, want in (('ShadowrunSNESRecomp.exe', (exeh['stamp'], None)), ('atio6axx.dll', (atih['stamp'], None))):
    seen = sorted(set(tuple(x) for x in ties.get(label, [])))
    if len(seen) == 1:
        st, sz = seen[0]
        out.append('    %s: every capture records TimeDateStamp 0x%X SizeOfImage 0x%X; the file pinned here is'
                   ' 0x%X%s -> %s' % (label, st, sz, want[0], '' if want[1] is None else ' SizeOfImage 0x%X' % want[1],
                                      'agrees' if st == want[0] else 'DISAGREES'))
        if st != want[0]:
            mis.append('%s: captures record stamp 0x%X, pinned file is 0x%X' % (label, st, want[0]))
    else:
        mis.append('%s: %d different module identities recorded across captures: %r' % (label, len(seen), seen))
open(os.path.join(tmpd, 'sec6.txt'), 'w').write('\n'.join(out) + '\n')
open(os.path.join(tmpd, 'sec6mis.txt'), 'w').write('\n'.join(mis) + ('\n' if mis else ''))
PY
sed 's/^/  /' "$tmpd/sec6.txt"
[ -s "$tmpd/sec6mis.txt" ] && grep -n . "$tmpd/sec6mis.txt" | sed 's/^/  /'
check "defects in the byte-level reading of the site and the literals" \
  "$( [ -s "$tmpd/sec6mis.txt" ] && grep -c . "$tmpd/sec6mis.txt" || printf 0 )" "0"
echo
echo "  --- the function that holds the site, disassembled by this host's objdump ---"
printf '  %s\n' "objdump reads a PE at the image base the file itself asks for, so a printed address is that"
printf '  %s\n' "base plus the RVA; the runs that faulted had loaded the file somewhere else, as section 5 shows."
sed 's/^/    /' "$tmpd/obj_forced.txt"

# ---------------------------------------------------------------------------------------------
# The two driver-image sites, tied to the driver file this repository already pins: the .pdata record
# that bounds each function, the bytes at the site, and the instructions this host's objdump reads
# there.  Only the addresses come from this pass; the file is the one sections 12/14/15/16/18/19 pinned.
# ---------------------------------------------------------------------------------------------
echo
echo "=== 7. the two driver-image sites, read out of the pinned driver file ==="
python3 - "$ati" "$tmpd" "$root/tests/winprobe" <<'PY'
import json, os, re, struct, subprocess, sys
ati, tmpd, tools = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, tools)
import pe_function
data = open(ati, 'rb').read()
h = pe_function.parse(data)
e = struct.unpack_from('<I', data, 0x3C)[0]
opt = e + 24   # PE signature is 4 bytes; the COFF header is 20
base = struct.unpack_from('<Q', data, opt + 0x18)[0]     # PE32+ ImageBase
sizeimage = struct.unpack_from('<I', data, opt + 0x38)[0]    # PE32+ SizeOfImage
sites = sorted(int(m.group(1), 16) for l in open(os.path.join(tmpd, 'sec5sites.txt'))
               for m in [re.match(r'atio6axx\.dll \+ 0x([0-9A-F]+)\s*:', l)] if m)
out, win = [], {}
out.append('pinned driver file: TimeDateStamp 0x%X  preferred ImageBase 0x%X  SizeOfImage 0x%X'
           % (h['stamp'], base, sizeimage))
for rva in sites:
    sec, fo = pe_function.offset_of(h['secs'], rva, 12)
    ent = None
    for s in h['secs']:
        if s['name'] != '.pdata':
            continue
        n = s['rawsize'] // 12
        for i in range(n):
            b, en, u = struct.unpack_from('<3I', data, s['rawptr'] + i * 12)
            if b <= rva < en:
                ent = (b, en, u, i, n)
                break
    out.append('')
    out.append('site 0x%-8X  in %s at file offset 0x%X   bytes: %s'
               % (rva, sec, fo, ' '.join('%02X' % b for b in data[fo:fo + 12])))
    if ent:
        out.append('  .pdata record %d of %d: BeginAddress 0x%X  EndAddress 0x%X  UnwindInfo 0x%X'
                   % (ent[3], ent[4], ent[0], ent[1], ent[2]))
    lo = max(0, rva - 9)
    hi = rva + 12
    r = subprocess.run(['objdump', '-d', '--triple=x86_64', '--start-address=0x%X' % (base + lo),
                        '--stop-address=0x%X' % (base + hi + 1), ati], capture_output=True, text=True)
    keep = ['0x%s  %s' % (m.group(1), m.group(2))
            for m in (re.match(r'^\s*([0-9a-f]+):\s+(.*)$', l) for l in r.stdout.split('\n')) if m]
    win[rva] = keep
    out.append('  instructions 0x%X .. 0x%X as this host reads them:' % (lo, hi))
    for l in keep:
        out.append('    %s' % l)
open(os.path.join(tmpd, 'sec7.txt'), 'w').write('\n'.join(out) + '\n')
json.dump({str(k): v for k, v in win.items()}, open(os.path.join(tmpd, 'sec7win.json'), 'w'))
PY
sed 's/^/  /' "$tmpd/sec7.txt"

# ---------------------------------------------------------------------------------------------
# What this witness reads, what it does not, and the line the driver grepped for.
# ---------------------------------------------------------------------------------------------
echo
echo "=== 8. the round as a whole: counts, the pinned reading instruments, and the verdict line ==="
printf '  %-84s %s\n' "files in the fetch / bytes in the fetch" \
  "$(find "$rb" -type f | wc -l | tr -d ' ') / $(find "$rb" -type f -exec wc -c {} + | tail -1 | tr -s ' ' | cut -d' ' -f2)"
printf '  %-84s %s\n' "tee logs / report copies in the fetch" \
  "$(find "$rb" -maxdepth 1 -name '[A-D]*.log' | wc -l | tr -d ' ') / $(find "$rb" -maxdepth 1 -name '[A-D]*.report.json' | wc -l | tr -d ' ')"
printf '  %-84s %s\n' "post-mortem directories left empty by the run they were made for" \
  "$(find "$rb/p19crash" -mindepth 1 -maxdepth 1 -type d -empty | wc -l | tr -d ' ')"
printf '  %-84s %s\n' "post-mortem directories holding a minidump and a report" \
  "$(find "$rb/p19crash" -mindepth 1 -maxdepth 1 -type d ! -empty | wc -l | tr -d ' ')"
printf '  %-84s %s\n' "minidumps in the fetch, and their total bytes" \
  "$(find "$rb/p19crash" -name 'crash_minidump_*' | wc -l | tr -d ' ') / $(find "$rb/p19crash" -name 'crash_minidump_*' -exec wc -c {} + | tail -1 | tr -s ' ' | cut -d' ' -f2)"
printf '  %-84s %s\n' "crash_report json files in the fetch, and their total bytes" \
  "$(find "$rb/p19crash" -name 'crash_report_*' | wc -l | tr -d ' ') / $(find "$rb/p19crash" -name 'crash_report_*' -exec wc -c {} + | tail -1 | tr -s ' ' | cut -d' ' -f2)"
printf '  %-84s %s\n' "distinct minidump sizes in the fetch" \
  "$(find "$rb/p19crash" -name 'crash_minidump_*' -exec stat -f%z {} + | sort -nu | wc -l | tr -d ' ')"
echo
printf '  %-84s %s\n' "this host's objdump" "$(objdump --version | head -1)"
printf '  %-84s %s\n' "this host's python" "$(python3 -V 2>&1)"
for t in minidump_report.py pe_function.py; do
  printf '  %-84s %s\n' "reading instrument $t" "$(size "$root/tests/winprobe/$t") B $(hash "$root/tests/winprobe/$t")"
done
echo
check "the pass's own machine-readable line, rebuilt from the fetched bytes and re-hashed here" \
  "$(printf '%s\n' "$(cat "$tmpd/verdict.txt")" | shasum -a 256 | cut -d' ' -f1)" \
  "$(sed -n 's/^PROBE19 RESULT.*//p' "$tmpd/rec.txt" >/dev/null; printf '%s\n' "$(grep -m1 '^PROBE19 RESULT' "$tmpd/rec.txt")" | shasum -a 256 | cut -d' ' -f1)"
echo "    $(cat "$tmpd/verdict.txt")"
echo
echo "  what this witness reads: the fetched pass log, the 108 tee logs, the 40 report copies, the 28"
echo "  minidumps and their 28 report files, the copy of the exe of record the pass staged, the driver"
echo "  file this repository pins, the committed probe and driver files, and the scripted-input"
echo "  instrument the pass staged from this repository."
echo "  what this witness does not read: the box itself, the shipped Release tree and its saves, the"
echo "  ROMs (the pass hashed them and copied none of their bytes out), the registry, WER directories,"
echo "  and any debugger.  Process exit statuses and the configuration and environment each run held"
echo "  are the pass's own record of them, not bytes this witness can hold back; section 3 marks those"
echo "  inputs where the recomputation leans on them."
echo
if [ "$bad" = 1 ]; then
  echo "SOME CHECK ABOVE DID NOT AGREE WITH THE PASS'S OWN WORDS"
  exit 1
fi
echo "no CHECK BY HAND finding: every number above was recomputed on this host and agreed with the pass."
