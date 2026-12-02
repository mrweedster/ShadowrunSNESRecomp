#!/usr/bin/env bash
# Re-derive the post-mortem half of the section 8.5 crash: the minidump the host
# wrote for itself, the two files on disk that own the faulting offsets, and the
# address canary that decides what the reports' fault address actually means.
#
#   tests/winprobe/witness_crash_artifacts.sh > tests/out/winprobe/crash_artifacts_20261124.log
#
# It reads only what was fetched read-only from the box:
#
#   raw/dumps/  the minidump B's caught crash made the host write for itself
#   raw/pe/     atio6axx.dll and win32u.dll, the files that own the two rip values
#               and the syscall stub, copied so the offsets resolve offline
#   raw/canary/ probe 10's log, its staged helper source, the probe that ran
#   raw/art/    probe 11's read-only inventory log and the probe that ran
#
# plus the two SEH reports committed in evidence/artifacts/ from probe 8B and 9H.
# Everything is checked here: the digests the box logged are re-computed against
# the fetched copies, the dump is parsed here, and the offsets are decoded here,
# so nothing below needs that machine again.
#
# No wall-clock output: the log has to reproduce byte-for-byte on a later run.
# A missing input is exit 2; a check that fails prints CHECK BY HAND and the
# script exits 1, so a clean exit means every cross-check held.
set -uo pipefail
export LC_ALL=C

root="$(cd "$(dirname "$0")/../.." && pwd)"
dumps="$root/tests/out/winprobe/raw/dumps"
pe="$root/tests/out/winprobe/raw/pe"
can="$root/tests/out/winprobe/raw/canary"
art="$root/tests/out/winprobe/raw/art"

dump="$dumps/crash_minidump_20261124_092124.dmp"
ati="$pe/atio6axx.dll"
w32u="$pe/win32u.dll"
p10log="$can/P10_canary.log"
p10cs="$can/10_address_canary.cs"
p10ps="$can/10_address_canary.ps1"
p11log="$art/P11_inventory.log"
p11ps="$art/11_crash_artifact_inventory.ps1"
j8b="$root/evidence/artifacts/windows_probe_8b_fault_report_20261124.json"
j9h="$root/evidence/artifacts/windows_probe_9h_fault_report_20261124.json"

for f in "$dump" "$ati" "$w32u" "$p10log" "$p10cs" "$p10ps" "$p11log" "$p11ps" \
         "$j8b" "$j9h"; do
  [ -f "$f" ] || { echo "MISSING RAW: $f" >&2; exit 2; }
done
for f in tests/winprobe/10_address_canary.cs tests/winprobe/10_address_canary.ps1 \
         tests/winprobe/11_crash_artifact_inventory.ps1 \
         tests/winprobe/run_canary_on_windows_host.sh \
         tests/winprobe/run_crash_artifacts_on_windows_host.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py; do
  [ -f "$root/$f" ] || { echo "MISSING COMMITTED: $root/$f" >&2; exit 2; }
done

# Section 5 decodes the instructions with the disassembler that ships with the
# host's own toolchain; without it that section has no witness, so say so plainly
# instead of skipping the checks it is supposed to make.
command -v objdump >/dev/null || { echo "MISSING TOOL: objdump (section 5)" >&2; exit 2; }

size() { wc -c < "$1" | tr -d ' '; }
hash() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The PowerShell redirect writes UTF-16LE with a BOM; a grep over those bytes
# finds nothing, so every read goes through here.  -c drops the odd byte that
# PowerShell's stderr re-wrapping leaves behind.
u16() {
  if [ "$(head -c 2 "$1" | od -An -tx1 | tr -d ' ')" = "fffe" ]; then
    iconv -c -f UTF-16LE -t UTF-8 "$1" | tr -d '\r' | awk 'NR==1{sub(/^\357\273\277/,"")}1'
  else
    tr -d '\r' < "$1"
  fi
}

# Both box logs are parsed below, and a heredoc owns stdin, so convert each once.
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT
u16 "$p10log" > "$tmpd/p10.txt"
u16 "$p11log" > "$tmpd/p11.txt"

bad=0
check() { # check <description> <got> <want>
  if [ "$2" = "$3" ]; then
    printf '  %-58s %s\n' "$1" "$2"
  else
    printf '  %-58s %s (expected %s)  <-- CHECK BY HAND\n' "$1" "$2" "$3"
    bad=1
  fi
}

echo "Probe 10 and 11, 2026-11-24: what the OS reports for a read fault at a given address, and"
echo "the crash post-mortem files read off the box.  Remote box: DESKTOP-8LGPMEB, Windows 10 Pro"
echo "22H2 build 19045.6466, AMD64, Ryzen 5 3400G (AMD display driver)."
echo "Both probes read the shipped tree and the driver store without writing to them; probe 10"
echo "built and ran its own helper under C:\\SR\\probe."
echo

echo "=== 0. the procedures and inputs, pinned by digest on this host ==="
printf '  %10d B  sha256 %s  %s\n' "$(size "$p10log")" "$(hash "$p10log")" "P10_canary.log (the box's own log)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$p11log")" "$(hash "$p11log")" "P11_inventory.log (the box's own log)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$dump")" "$(hash "$dump")" "the host's own minidump"
printf '  %10d B  sha256 %s  %s\n' "$(size "$ati")" "$(hash "$ati")" "atio6axx.dll (fetched read-only)"
printf '  %10d B  sha256 %s  %s\n' "$(size "$w32u")" "$(hash "$w32u")" "win32u.dll (fetched read-only)"
fetched=$(cd "$pe" && ls | tr '\n' ' ')
check "the fetched PE set is just those two files (no PDB)" "$fetched" "atio6axx.dll win32u.dll "
echo
for pair in "tests/winprobe/10_address_canary.cs:$p10cs" \
            "tests/winprobe/10_address_canary.ps1:$p10ps" \
            "tests/winprobe/11_crash_artifact_inventory.ps1:$p11ps"; do
  committed="${pair%%:*}"; ran="${pair##*:}"
  if cmp -s "$root/$committed" "$ran"; then
    echo "  byte-for-byte identical: $committed == the copy fetched from the box"
  else
    echo "  $committed != the copy fetched from the box  <-- CHECK BY HAND"
    bad=1
  fi
done
for f in tests/winprobe/10_address_canary.cs tests/winprobe/10_address_canary.ps1 \
         tests/winprobe/11_crash_artifact_inventory.ps1 \
         tests/winprobe/run_canary_on_windows_host.sh \
         tests/winprobe/run_crash_artifacts_on_windows_host.sh \
         tests/winprobe/minidump_report.py tests/winprobe/pe_export.py \
         tests/winprobe/witness_crash_artifacts.sh; do
  printf '  %10d B  sha256 %s  %s  non-ASCII bytes %s\n' "$(size "$root/$f")" \
    "$(hash "$root/$f")" "$f" "$(grep -c '[^ -~]' "$root/$f" || true)"
done
echo

echo "=== 1. probe 10: the helper, as staged, as hashed by the box, as compiled ==="
echo "  --- the box's own lines about the helper source ---"
grep -n "10_address_canary.cs\|csc.exe\|compiler file version\|canary.exe  \|csc exit" "$tmpd/p10.txt" | sed 's/^/  /'
echo
staged=$(grep 'staged 10_address_canary.cs' "$tmpd/p10.txt" | sed 's/.*sha256 //')
check "sha256 the box logged for the staged helper" "$staged" "$(hash "$root/tests/winprobe/10_address_canary.cs")"
copied=$(grep 'copied to work directory' "$tmpd/p10.txt" | sed 's/.*sha256 //')
check "and the copy in the work directory" "$copied" "$staged"
exe=$(grep -E '^  canary\.exe +[0-9]+ B' "$tmpd/p10.txt" | sed 's/.*sha256 //')
check "the compiled helper the box ran" "$exe" "f5927b1b4ccc2567dae309d3d38350802b843419fabedb6b17ee9d27965c489b"
cscount=$(grep -c 'PROBE10 RESULT: complete' "$tmpd/p10.txt" || true)
check "the probe's verdict line" "$cscount" "1"
echo

echo "=== 2. probe 10: the ten cases, in the box's own words ==="
grep -E '^  case |^  read attempt|^      OS record|^  RESULT label' "$tmpd/p10.txt" | sed 's/^/  /'
echo
echo "  --- the summary the probe itself printed ---"
sed -n '/^=== summary: address as given/,/^$/p' "$tmpd/p10.txt" | sed 's/^/  /'
echo
python3 -B - "$tmpd/p10.txt" <<'PY' || bad=1
import re, sys
rows = []
for line in open(sys.argv[1], encoding="utf-8"):
    m = re.match(r"\s*RESULT label=(\S+) address=([0-9A-F]+) exit=(\S+) reported=([0-9A-F]+)", line)
    if m:
        rows.append(m.groups())
SENT = "FFFFFFFFFFFFFFFF"
def canonical(h):
    v = int(h, 16)
    bit47 = (v >> 47) & 1
    return (v >> 48) == ((1 << 16) - 1 if bit47 else 0)
noncan = []
bad = 0
for label, given, exitc, reported in rows:
    c = canonical(given)
    want = SENT if not c else given
    if not c:
        noncan.append(label)
    tag = "canonical" if c else "NON-canonical"
    ok = "as the rule says" if reported == want else "CHECK BY HAND"
    if reported != want:
        bad = 1
    print("  %-28s %-18s %-9s %s -> reported %s  %s" % (label, given, tag, exitc, reported, ok))
print("  cases: %d, non-canonical cases: %d (%s)" % (len(rows), len(noncan), ", ".join(noncan)))
if len(rows) != 10 or len(noncan) != 3:
    bad = 1
    print("  CHECK BY HAND: expected 10 cases and 3 non-canonical ones")

# The helper prints the exception record the OS handed it before the process
# dies.  The first record in a case block is the fault the read itself caused;
# the probe's RESULT line only carries the process exit status, so this is the
# part that shows what the OS actually said - which operation, which address.
label = None
recs = {}
order = []
for line in open(sys.argv[1], encoding="utf-8"):
    m = re.match(r"\s*case (\S+)\s", line)
    if m:
        label = m.group(1)
        recs[label] = []
        order.append(label)
        continue
    m = re.match(r"\s*OS record: code (\S+)  ExceptionAddress \S+  number of parameters \d+", line)
    if m and label:
        recs[label].append([m.group(1), None])
        continue
    m = re.match(r"\s*OS record: Information\[0\] (\S+)  Information\[1\] (\S+)", line)
    if m and label and recs[label]:
        recs[label][-1][1] = (m.group(1), m.group(2))

print()
print("  --- the OS's own record for that read, as the helper printed it ---")
for label2, given, exitc, reported in rows:
    v = int(given, 16)
    want = "0x%016X" % (int(SENT, 16) if not canonical(given) else v)
    rs = recs.get(label2, [])
    if not rs or rs[0][1] is None:
        print("  %-22s no complete first OS record in the log  CHECK BY HAND" % label2)
        bad = 1
        continue
    code, (i0, i1) = rs[0]
    extra = ", ".join(c for c, _ in rs[1:]) or "none"
    ok = code == "0xC0000005" and i0 == "0" and i1 == want
    if not ok:
        bad = 1
    print("  %-22s code %s  Information[0] %s (0 means the read)  Information[1] %s  %s"
          % (label2, code, i0, i1, "as the rule says" if ok else "CHECK BY HAND"))
    print("  %-22s further records that case logged: %s" % (label2, extra))
if len(order) != 10:
    bad = 1
    print("  CHECK BY HAND: expected 10 case blocks in the log, found %d" % len(order))
if bad:
    sys.exit(1)
print("  rule holds: every non-canonical address came back as the all-ones sentinel,")
print("  every canonical address (including the literal -1) came back unchanged.")
PY
echo

echo "=== 3. probe 11: the same files, read off the box, in its own words ==="
cat "$tmpd/p11.txt"
echo

echo "  --- the digests the box logged, re-computed against the fetched copies ---"
for pair in "minidump:$dump" "atio6axx.dll:$ati" "win32u.dll:$w32u"; do
  name="${pair%%:*}"; file="${pair##*:}"
  logged=$(grep "^  $name " "$tmpd/p11.txt" | sed 's/.*sha256 //')
  check "box sha256 for $name == this host's sha256 of the fetched copy" "$logged" "$(hash "$file")"
done
pinexe=$(grep '^  exe of record ' "$tmpd/p11.txt" | sed 's/.*sha256 //')
pinini=$(grep '^  shipped config.ini ' "$tmpd/p11.txt" | sed 's/.*sha256 //')
check "the exe of record, unchanged by this round" "$pinexe" "35a37af6e965f78fa5bcf24017f9a1c23bfd9666b39a52f7760aa00b194300d9"
check "the shipped config.ini, unchanged by this round" "$pinini" "c3a51b1e7049b39a463e0b128136b0ec2161faedbbe16cfef96aca7d74e870a1"
noprobes=$(grep -c 'PROBE11 RESULT: complete' "$tmpd/p11.txt" || true)
check "the probe's verdict line" "$noprobes" "1"
nonascii=$(cat "$tmpd/p11.txt" | grep -c '[^ -~]' || true)
check "non-ASCII lines in the inventory log (want 0)" "$nonascii" "0"
echo

echo "=== 4. the dump, parsed offline (tests/winprobe/minidump_report.py) ==="
report="$tmpd/report.txt"
python3 -B "$root/tests/winprobe/minidump_report.py" "$dump" \
  --pe "$ati" 874C23 87ED26 174262A \
  --pe "$w32u" 2384 \
  --qword 0x27d63027ca0 --qword 0x77fc4f005f79b217 > "$report"
check "the report reproduces byte-for-byte on a second run" \
  "$(python3 -B "$root/tests/winprobe/minidump_report.py" "$dump" \
       --pe "$ati" 874C23 87ED26 174262A --pe "$w32u" 2384 \
       --qword 0x27d63027ca0 --qword 0x77fc4f005f79b217 | shasum -a 256 | cut -d' ' -f1)" \
  "$(shasum -a 256 "$report" | cut -d' ' -f1)"
rsha=$(sed -n 's/^sha256: //p' "$report" | head -1)
check "the dump digest the report read == the digest the box logged" "$rsha" "$(grep '^  minidump ' "$tmpd/p11.txt" | sed 's/.*sha256 //')"
yes=$(grep -c 'captured in the dump: yes' "$report" || true)
no=$(grep -c 'captured in the dump: no' "$report" || true)
check "offsets whose bytes are in the dump (want 1)" "$yes" "1"
check "offsets whose bytes are not in the dump (want 3)" "$no" "3"
ident=$(grep -c 'dump window vs file window: IDENTICAL' "$report" || true)
check "file-vs-dump byte windows that match (want 1)" "$ident" "1"
diffwin=$(grep -c 'dump window vs file window: DIFFERS' "$report" || true)
check "file-vs-dump byte windows that differ (want 0)" "$diffwin" "0"
pgdiff=$(grep '^  totals:' "$report" | head -1)
check "every captured page of atio6axx matches the file on disk" \
  "$(grep -c 'DIFFERS' "$report" || true)" "0"
echo "  $pgdiff"
echo

echo "  --- the exception record and the faulting thread's context ---"
sed -n '/^# Exception stream/,/^# memory captured/p' "$report" | sed 's/^/  /'
echo

echo "  --- the two atio6axx.dll offsets the two SEH reports name ---"
sed -n '/^# requested offsets in the file atio6axx.dll/,/^# requested offsets in the file win32u.dll/p' \
  "$report" | sed 's/^/  /'
echo

echo "  --- the win32u.dll frame ---"
sed -n '/^# requested offsets in the file win32u.dll/,/^# qwords read out/p' \
  "$report" | sed 's/^/  /'
echo

echo "  --- qwords read out of the dump's captured memory ---"
sed -n '/^# qwords read out of the dump/,/^# ThreadList/p' "$report" | sed 's/^/  /'
echo

echo "  --- the modules that were loaded, and the ones that were gone ---"
grep -E 'atio6axx|opengl32|glu32|win32u|ntdll|user32|d3d11|dxgi|ShadowrunSNESRecomp\.exe' "$report" |
  grep '^  0x' | sed 's/^/  /'
echo "  unloaded-module list:"
sed -n '/^# UnloadedModuleList/,/^# MiscInfo/p' "$report" | sed 's/^/  /'
echo

echo "=== 5. the instruction at each offset, decoded out of the fetched files ==="
echo "  objdump reads these PE files as coff-x86-64 and prints them at their preferred"
echo "  image base, so a printed address 0x180XXXXXX is module offset 0xXXXXXX; the"
echo "  addresses this port's filter reported were runtime addresses (module base +"
echo "  the same offset), which is why the two sets of numbers line up below."
objdump --version | sed -n '1,2p' | sed 's/^/    /'
dis="$tmpd/dis.txt"
: > "$dis"
while read -r fl st en label; do
  [ -n "$fl" ] || continue
  case "$fl" in atio6axx) f="$ati";; win32u) f="$w32u";; *) echo "bad file $fl" >&2; exit 2;; esac
  printf '%s\n' "--- $label  ($fl.dll + 0x$st .. +0x$en)" >> "$dis"
  objdump -d --triple=x86_64 \
    --start-address="$(printf 0x%X $((0x180000000 + 0x$st)))" \
    --stop-address="$(printf 0x%X $((0x180000000 + 0x$en)))" "$f" |
    sed -n '4,$p' >> "$dis"
done <<'LIST'
atio6axx 874bc0 874c53 probe 8B frame 0: the function that faults, from its own entry
atio6axx 87ed06 87ed56 probe 8B frame 1: the caller, whose call returns at +0x87ED26
atio6axx 17425f0 174265a probe 9H frame 0: the loop that faults on a record pointer
atio6axx 824ee0 824f48 probe 9H frame 14: 0x3D8 above the DrvDeleteContext export entry, a call return point
win32u 2344 2394 probe 8B frame 6: the NtUserDestroyWindow stub, whose syscall returns at +0x2384
LIST
sed 's/^/  /' "$dis"
echo
python3 -B - "$ati" "$w32u" "$dis" "$root/tests/winprobe" <<'PY' || bad=1
import re, sys
sys.path.insert(0, sys.argv[4])
import pe_export
FILES = {"atio6axx": sys.argv[1], "win32u": sys.argv[2]}
DATA = {k: open(v, "rb").read() for k, v in FILES.items()}
BASE = 0x180000000
INSN = re.compile(r"^([0-9a-f]{6,16}): ((?:[0-9a-f]{2} )+)\s*\t([^\t]+)(?:\t(.*))?$")
lines = {}
# splitlines(), not the file's own lines: the mnemonic group in INSN spans any
# character but a tab, so an end-of-line newline would end up inside the mnemonic.
for ln in open(sys.argv[3], encoding="utf-8").read().splitlines():
    m = INSN.match(ln)
    if m:
        lines[int(m.group(1), 16)] = (m.group(2).split(), m.group(3), m.group(4))
bad = 0

def show(what, got, want):
    global bad
    ok = got == want
    if not ok:
        bad = 1
    print("  %-56s %s%s" % (what, got, "" if ok else "   <-- CHECK BY HAND (want %s)" % want))

def at(mod, off):
    """(raw bytes as printed, mnemonic, operands) for module offset `off`."""
    return lines[BASE + off]

def insn(mod, off):
    """'mnemonic operands' with objdump's own '# 0x..' target comment taken out."""
    b, mnem, ops = at(mod, off)
    return (mnem + " " + (ops or "").split("#")[0]).strip()

# The bytes the disassembler decoded have to be the bytes of the fetched file, whose
# digest is pinned at the top of this log; otherwise the decode decodes nothing.
def bytes_agree(mod, off):
    raw = " ".join(x.upper() for x in at(mod, off)[0])
    fileoff, sec = pe_export.rva_to_off(DATA[mod], pe_export.parse(DATA[mod]), off)
    want = " ".join("%02X" % c for c in DATA[mod][fileoff:fileoff + len(raw.split())])
    show("%s +0x%X decoded bytes are the file's own bytes in %s" % (mod, off, sec),
         raw, want)

# probe 8B: the fault, and the search loop it sits in.  Every offset here is one the
# port's own walker reported (frame 0 = 0x874C23, frame 1 = 0x87ED26).
for off in (0x874BF1, 0x874C00, 0x874C10, 0x874C18, 0x874C1F, 0x874C23, 0x87ED21):
    bytes_agree("atio6axx", off)
show("probe 8B: the loop bound is read from a global", insn("atio6axx", 0x874BF1),
     "movq 0x2273140(%rip), %rax")
def rawspan(mod, rva):
    """(section name, is the RVA inside that section's bytes in the file).

    A .data global can live past the file's raw bytes for its section: the section's
    VirtualSize is larger than its SizeOfRawData, and the difference is zero-filled
    at load time, so the file holds nothing there to read."""
    data = DATA[mod]
    for name, vaddr, vsize, rawptr, rawsize in pe_export.parse(data)["sections"]:
        if vaddr <= rva < vaddr + max(vsize, rawsize):
            return name, rawptr + (rva - vaddr) < rawptr + rawsize
    return None, None


show("probe 8B: the loop-bound global is in section", rawspan("atio6axx", 0x2AE7D38)[0], ".data")
show("probe 8B: is that global stored in the file's own bytes?",
     str(rawspan("atio6axx", 0x2AE7D38)[1]), "False")
show("probe 8B: the array-base global is in section", rawspan("atio6axx", 0x2AE7D30)[0], ".data")
show("probe 8B: is that global stored in the file's own bytes?",
     str(rawspan("atio6axx", 0x2AE7D30)[1]), "False")
show("probe 8B: the loop index", insn("atio6axx", 0x874C00), "movl %r14d, %eax")
show("probe 8B: scaled by 8 (an array of 8-byte entries)", insn("atio6axx", 0x874C10),
     "leaq (,%rax,8), %rsi")
show("probe 8B: the array base is read from a global", insn("atio6axx", 0x874C18),
     "movq 0x2273111(%rip), %rax")
show("probe 8B: that global's module offset",
     hex(int(at("atio6axx", 0x874C18)[2].split("#")[-1].strip(), 16) - BASE), "0x2ae7d30")
show("probe 8B: rdi is loaded from the array entry", insn("atio6axx", 0x874C1F),
     "movq (%rsi,%rax), %rdi")
show("probe 8B frame 0 / the fault: instruction at +0x874C23", insn("atio6axx", 0x874C23),
     "cmpq 0x238(%rdi), %rbp")
calltgt = at("atio6axx", 0x87ED21)[2].split()[0]
show("probe 8B frame 1: the call at +0x87ED21 targets", calltgt, "0x180874bc0")
show("that target is the function holding the fault (entry <= +0x874C23)",
     hex(int(calltgt, 16) - BASE), "0x874bc0")
# probe 9H: the second caught fault, frame 0 = 0x174262A, frame 14 = 0x824F18.
for off in (0x1742602, 0x1742609, 0x1742615, 0x1742620, 0x1742627, 0x174262A, 0x824F13, 0x824F18):
    bytes_agree("atio6axx", off)
show("probe 9H: a record index is scaled by 0x148", insn("atio6axx", 0x1742602),
     "imulq $0x148, %rdi, %rbx")
show("probe 9H: plus a field offset 0x98", insn("atio6axx", 0x1742609), "addq $0x98, %rbx")
show("probe 9H: plus a base pointer in rax", insn("atio6axx", 0x1742615), "addq %rax, %rbx")
show("probe 9H: rbx walks back one 0x148-byte record per step", insn("atio6axx", 0x1742620),
     "leaq -0x148(%rbx), %rbx")
show("probe 9H: rdi is the countdown", insn("atio6axx", 0x1742627), "decq %rdi")
show("probe 9H frame 0 / the fault: instruction at +0x174262A", insn("atio6axx", 0x174262A),
     "movq 0x10(%rbx), %rcx")
show("probe 9H frame 14: +0x824F18 follows a call at +0x824F13, so it is a return point",
     at("atio6axx", 0x824F13)[2].split()[0], "0x181583750")
# win32u: the syscall the deepest witnessed frames sit on.
for off in (0x2370, 0x2373, 0x2378, 0x2380, 0x2382, 0x2384, 0x2385, 0x2387):
    bytes_agree("win32u", off)
show("win32u: the stub's first instruction at +0x2370", insn("win32u", 0x2370),
     "movq %rcx, %r10")
show("win32u: the service number for this stub", insn("win32u", 0x2373), "movl $0x109a, %eax")
show("win32u: the shared-data fast-path test", insn("win32u", 0x2378),
     "testb $0x1, 0x7ffe0308")
show("win32u: the fast-path branch at +0x2380 jumps over the syscall",
     at("win32u", 0x2380)[2].split()[0], "0x180002385")
show("win32u: the syscall instruction is at +0x2382", insn("win32u", 0x2382), "syscall")
show("win32u +0x2384, one past the syscall, is a return", insn("win32u", 0x2384), "retq")
show("win32u +0x2385, the branch target, is int 0x2E", insn("win32u", 0x2385), "int $0x2e")
show("win32u +0x2387, the return after that int", insn("win32u", 0x2387), "retq")
show("objdump names the stub holding these offsets",
     str(any("<NtUserDestroyWindow>:" in l
             for l in open(sys.argv[3], encoding="utf-8").read().splitlines())), "True")
# What the read at the fault actually addressed, given the CONTEXT.
rdi = 0x77FC4F005F79AFDF
def canonical(v):
    return (v >> 48) in (0, (1 << 16) - 1)
show("CONTEXT rdi as a virtual address is canonical", str(canonical(rdi)), "False")
show("rdi + 0x238 (the cmpq's operand)", "0x%X" % (rdi + 0x238), "0x77FC4F005F79B217")
show("that operand, as a virtual address, is canonical", str(canonical(rdi + 0x238)), "False")
if bad:
    sys.exit(1)
PY
echo

echo "=== 6. the dump against the two SEH reports committed from probes 8B and 9H ==="
python3 -B - "$j8b" "$j9h" "$report" <<'PY' || bad=1
import json, re, sys

rep = open(sys.argv[3], encoding="utf-8").read()
mrep = re.search(r"exception address  (0x[0-9A-F]+)   (\S+) \+ (0x[0-9A-F]+)", rep)
dump_addr, dump_mod, dump_off = mrep.group(1), mrep.group(2), int(mrep.group(3), 16)
ctx = {k: v for k, v in re.findall(r"\n  (rip|rsp|rbp|rsi|rdi|rax|rbx)\s+(0x[0-9A-F]+)", rep)}
qwords = {k.lower(): v for k, v in
          re.findall(r"address (0x[0-9A-Fa-f]{16})\n    little-endian qword (0x[0-9A-F]+)", rep)}
bad = 0

def line(what, got, want):
    global bad
    ok = got == want
    if not ok:
        bad = 1
    print("  %-58s %s%s" % (what, got, "" if ok else "   <-- CHECK BY HAND (want %s)" % want))

def modbase(d, needle):
    for m in d["modules"]:
        if m["path"].split("\\")[-1].lower() == needle:
            return int(m["base"])
    raise SystemExit("no %s in the report's module list" % needle)

resolved = {int(x, 16) for x in re.findall(r"RVA (0x[0-9A-F]+)", rep)}

for path, tag, want_off in ((sys.argv[1], "probe 8B", 0x874C23),
                            (sys.argv[2], "probe 9H", 0x174262A)):
    d = json.load(open(path, encoding="utf-8"))
    seh = d["seh"]
    ati = modbase(d, "atio6axx.dll")
    f0 = d["threads"][0]["frames"][0]
    print("  (%s: atio6axx.dll base in its own module list 0x%X, size 0x%X)"
          % (tag, ati, [m["size"] for m in d["modules"]
                        if m["path"].endswith("atio6axx.dll")][0]))
    line("%s: seh.address - atio6axx base" % tag, hex(seh["address"] - ati), hex(want_off))
    line("%s: frame 0 pc - atio6axx base" % tag, hex(f0["pc"] - ati), hex(want_off))
    line("%s: seh.fault_addr" % tag, hex(seh["fault_addr"]), "0xffffffffffffffff")

d8 = json.load(open(sys.argv[1], encoding="utf-8"))
ati8 = modbase(d8, "atio6axx.dll")
for i, fr in enumerate(d8["threads"][0]["frames"][:2]):
    off = fr["pc"] - ati8
    line("probe 8B frame %d offset is one the report resolves" % i,
         "yes" if off in resolved else "no (0x%X)" % off, "yes")
    line("probe 8B frame %d label in the report is DrvPresentBuffers" % i,
         fr["name"], "DrvPresentBuffers")
line("dump exception address == probe 8B seh.address",
     hex(int(dump_addr, 16)), hex(int(d8["seh"]["address"])))
line("dump module of that address", dump_mod, "atio6axx.dll")
line("dump exception offset (want 0x874C23)", hex(dump_off), hex(0x874C23))
# The deepest non-driver frames of the same walk, resolved by the report's own module
# list: a win32u syscall stub that returned into a kernel-mode callback dispatcher.
mods8 = sorted(((int(m["base"]), int(m["size"]), m["path"].split("\\")[-1])
                for m in d8["modules"]))


def where8(pc):
    for b, s, n in mods8:
        if b <= pc < b + s:
            return n, pc - b
    return "?", -1


for i, want_mod, want_off in ((5, "ntdll.dll", 0xA1424), (6, "win32u.dll", 0x2384)):
    fr = d8["threads"][0]["frames"][i]
    got_mod, got_off = where8(fr["pc"])
    line("probe 8B frame %d module in the report's own module list" % i, got_mod, want_mod)
    line("probe 8B frame %d offset in that module" % i, hex(got_off), hex(want_off))
    line("probe 8B frame %d label in the report" % i, fr["name"],
         "KiUserCallbackDispatcher" if i == 5 else "NtUserDestroyWindow")
line("CONTEXT rdi", ctx["rdi"], "0x77FC4F005F79AFDF")
line("CONTEXT rax", ctx["rax"], "0x0000027D63027CA0")
line("qword at CONTEXT rax, from the dump's own memory",
     qwords.get("0x0000027d63027ca0", "absent"), "0x77FC4F005F79AFDF")
line("and that qword is CONTEXT rdi itself",
     str(qwords.get("0x0000027d63027ca0", "absent").lower() == ctx["rdi"].lower()), "True")
line("CONTEXT rdi + 0x238 in the captured memory",
     qwords.get("0x77fc4f005f79b217", "not captured"), "not captured")
d9 = json.load(open(sys.argv[2], encoding="utf-8"))
ati9 = modbase(d9, "atio6axx.dll")
# How much of each walk carries a driver label at all: the labels are what section 8
# shows the export table cannot support.
for tag, d in (("8B", d8), ("9H", d9)):
    names = [f["name"] for t in d["threads"] for f in t.get("frames", [])]
    line("probe %s: frames labelled DrvPresentBuffers" % tag,
         str(names.count("DrvPresentBuffers")),
         "2" if tag == "8B" else "14")
f14 = d9["threads"][0]["frames"][14]
line("probe 9H frame 14 pc - atio6axx base (want 0x824f18)", hex(f14["pc"] - ati9), "0x824f18")
line("probe 9H frame 14 label in the report", f14["name"], "DrvDeleteContext")
# The frames under the driver in that walk: the GL entry point a context teardown calls,
# and this port's own exe behind it.  Both come from the report's own module list.
mods9 = sorted(((int(m["base"]), int(m["size"]), m["path"].split("\\")[-1])
                for m in d9["modules"]))


def where9(pc):
    for b, s, n in mods9:
        if b <= pc < b + s:
            return n, pc - b
    return "?", -1


for i, want_mod, want_off, want_name in ((15, "OPENGL32.DLL", "0x22594", "wglDeleteContext"),
                                         (16, "ShadowrunSNESRecomp.exe", "0x59901e", "?")):
    fr = d9["threads"][0]["frames"][i]
    got_mod, got_off = where9(fr["pc"])
    line("probe 9H frame %d module in the report's own module list" % i, got_mod, want_mod)
    line("probe 9H frame %d offset in that module" % i, hex(got_off), want_off)
    line("probe 9H frame %d label in the report" % i, fr["name"], want_name)
if bad:
    sys.exit(1)
PY
echo

echo "=== 7. the driver file's own build identity, from both sources ==="
grep -E 'file build identity|dump module CodeView' "$report" | awk '!seen[$0]++' | sed 's/^/  /'
cvline=$(grep 'dump module CodeView' "$report" | head -1)
pdbline=$(grep 'file build identity' "$report" | head -1)
guidcv=$(printf '%s' "$cvline" | sed -n 's/.*RSDS \([0-9A-F-]*\).*/\1/p')
guidpdb=$(printf '%s' "$pdbline" | sed -n 's/.*identity \([0-9A-F-]*\).*/\1/p')
check "the dump's CodeView GUID == the file's debug-directory GUID" "$guidcv" "$guidpdb"
stampfile=$(grep 'file size 46179952' "$report" | sed -n 's/.*TimeDateStamp 0x\([0-9A-F]*\).*/\1/p' | head -1)
stampdump=$(grep 'dump module base 0x7FFD39B30000' "$report" | sed -n 's/.*TimeDateStamp 0x\([0-9A-F]*\).*/\1/p' | head -1)
check "atio6axx PE TimeDateStamp: file == dump module" "$stampfile" "$stampdump"
echo "  file stamp $stampfile  dump module stamp $stampdump"
echo

echo "=== 8. the exported-name question, answered by the export table ==="
python3 -B - "$ati" "$w32u" "$root/tests/winprobe" <<'PY' || bad=1
import sys
sys.path.insert(0, sys.argv[3])
import pe_export
bad = 0
# What the export table is expected to say about each queried offset: only 0x824F18
# lies between two named exports, the rest lie past the highest one.
EXPECT_BOUNDED = {("atio6axx.dll", 0x874C23): False, ("atio6axx.dll", 0x87ED26): False,
                  ("atio6axx.dll", 0x174262A): False, ("atio6axx.dll", 0x824F18): True,
                  ("win32u.dll", 0x2384): True}
for path, queries in ((sys.argv[1], (0x874C23, 0x87ED26, 0x174262A, 0x824F18)),
                      (sys.argv[2], (0x2384,))):
    data = open(path, "rb").read()
    hdr = pe_export.parse(data)
    exps = [e for e in pe_export.exports(data, hdr) if e["rva"]]
    name = path.split("/")[-1]
    print("  %s: %d named exports, RVA range 0x%X..0x%X"
          % (name, len(exps), exps[0]["rva"], exps[-1]["rva"]))
    for rva in queries:
        below = [e for e in exps if e["rva"] <= rva]
        above = [e for e in exps if e["rva"] > rva]
        lo = max(below, key=lambda e: e["rva"]) if below else None
        hi = min(above, key=lambda e: e["rva"]) if above else None
        want_bounded = EXPECT_BOUNDED[(name, rva)]
        got_bounded = hi is not None
        flag = "" if got_bounded == want_bounded else "   <-- CHECK BY HAND (want bounded=%s)" % want_bounded
        if got_bounded != want_bounded:
            bad = 1
        if lo and hi:
            print("    0x%-9X  bounded: %s (0x%X) .. %s (0x%X)%s"
                  % (rva, lo["name"], lo["rva"], hi["name"], hi["rva"], flag))
        elif lo:
            print("    0x%-9X  NOT bounded above: %s (0x%X) is the highest-named export,"
                  " the query is +0x%X past it%s"
                  % (rva, lo["name"], lo["rva"], rva - lo["rva"], flag))
        else:
            print("    0x%-9X  below the lowest named export%s" % (rva, flag))
            bad = 1
        off, sec = pe_export.rva_to_off(data, hdr, rva)
        b = data[off:off + 1] if off is not None else b""
        print("                -> %s file offset 0x%X, first byte %s"
              % (sec, off, " ".join("%02X" % c for c in b)))
if bad:
    sys.exit(1)
PY
# The syscall-stub claim is checked against the report's own byte window, not asserted.
# The hex rows are joined into one byte stream first: 0F 05 and CD 2E sit on adjacent rows.
w32sec=$(sed -n '/^# requested offsets in the file win32u.dll/,/^# qwords read out/p' "$report")
w32hex=$(printf '%s\n' "$w32sec" | sed -n 's/^ *+0x[0-9A-F]*  *//p' | tr 'A-F' 'a-f' | tr '\n' ' ')
for pat in '4c 8b d1 b8' 'f6 04 25' '0f 05 c3 cd 2e c3'; do
  if printf '%s\n' "$w32hex" | grep -q "$pat"; then
    printf '  win32u window bytes  %-22s present\n' "'$pat'"
  else
    printf '  win32u window bytes  %-22s MISSING  <-- CHECK BY HAND\n' "'$pat'"
    bad=1
  fi
done
if printf '%s\n' "$w32sec" | grep -Eq '\+0x2384 +C3 '; then
  echo "  the row starting AT 0x2384 begins with C3 (ret): probe 8B frame 6's reported address"
  echo "  is the return point right after the two-byte 0F 05 syscall at +0x2382, inside the"
  echo "  NtUserDestroyWindow stub (the branch-not-taken path's int 0x2E returns at +0x2387)."
else
  echo "  the row at 0x2384 does not begin with C3  <-- CHECK BY HAND"
  bad=1
fi
stublo=$(printf '%s\n' "$w32sec" | sed -n 's/.*at or below: \([^ ]*\)  RVA 0x\([0-9A-F]*\)  ordinal \([0-9]*\).*/\2/p' | head -1)
check "gap from NtUserDestroyWindow's RVA to the queried 0x2384" "$(printf 0x%X $((0x2384 - 0x$stublo)))" "0x14"
echo

echo "=== 9. what this does not say ==="
echo "  It names the instruction that faults, and it names the file and the offset, but it does"
echo "  not name a function: atio6axx.dll carries 65 named exports and the highest of them is"
echo "  DrvPresentBuffers at 0x856C70, so the sixteen driver offsets this port's stack walker"
echo "  labelled DrvPresentBuffers (two in probe 8B's walk, fourteen in probe 9H's) are only"
echo "  bounded below, and the label is a symbol-table artefact rather than an attribution."
echo "  Only probe 9H frame 14, 0x824F18, sits between two named exports (DrvDeleteContext .."
echo "  DrvSetContext).  The build identity in both the file and the dump names atio6axx.pdb, and"
echo "  no PDB was fetched, so nothing in this evidence set can name those offsets as functions."
echo "  It does not say why the driver faults.  The fault is inside the AMD OpenGL driver's own"
echo "  code, reached through a user32 window callback over a win32u NtUserDestroyWindow syscall"
echo "  (probe 8B), or through wglDeleteContext into DrvDeleteContext (probe 9H), and the pointer"
echo "  it reads through is a non-canonical value the driver itself loaded out of its own"
echo "  writable data; nothing here shows who wrote that value or when."
echo "  It does not show the 0xFFFFFFFFFFFFFFFF in the two SEH reports is a literal read of -1:"
echo "  probe 10's canary on the same build reports the all-ones sentinel for a read fault at any"
echo "  non-canonical address and reports canonical addresses unchanged, which is what licenses"
echo "  reading the reports' fault address as 'a general-protection fault', not as an address."
echo "  The dump is not complete evidence: only 160 ranges totalling 219394 B were captured, so"
echo "  of the four offsets resolved above, only the 0x874C23 window has bytes in the dump.  The"
echo "  other three windows come from the file fetched from the driver store, whose build identity"
echo "  the dump's own CodeView record names."
echo "  The decode says what the code does, not what the values mean: the array whose entry"
echo "  probe 8B's faulting cmpq reads through hangs off a global in the driver's writable .data"
echo "  section, and neither that global (module +0x2AE7D30) nor the count beside it (+0x2AE7D38)"
echo "  falls inside a captured range, so the array and its contents at fault time are not in"
echo "  evidence.  What is in evidence is the entry the load read: the qword sitting at the address"
echo "  CONTEXT rax held reproduces CONTEXT rdi byte for byte, which is the value the fault reads"
echo "  through.  The decode does not say who wrote it."
echo "  Nothing in this round touched the shipped tree: probe 11 wrote nothing, probe 10 built and"
echo "  ran its helper under C:\\SR\\probe, and the exe and config.ini digests re-read here are the"
echo "  same ones as in the earlier rounds."
echo
if [ "$bad" -ne 0 ]; then
  echo "CHECK BY HAND: at least one cross-check did not hold (see the lines marked above)." >&2
  exit 1
fi
echo "every cross-check held."
