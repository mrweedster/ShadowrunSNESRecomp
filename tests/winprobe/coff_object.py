#!/usr/bin/env python3
"""Read the build identity out of COFF objects and PE images, with no toolchain.

    tests/winprobe/coff_object.py <file> [<file> ...]

A .obj produced by MSVC and a .exe produced by the MSVC linker both begin with a COFF
file header, and that header carries the one timestamp the compiler records for the
translation unit it just compiled: TimeDateStamp, seconds since 1970 as stored on the
build machine.  A COFF object has no MZ header, so the machine field sits at offset 0;
a PE image hides the same structure behind e_lfanew.  Reading both is what lets a
report timestamp be checked against the compiler's own record rather than against a
file system clock.

For a PE image this also prints the section table, the data directories that are
non-empty, and every entry of the debug directory.  The debug directory is where a
linker records the PDB it produced: an IMAGE_DEBUG_TYPE_CODEVIEW (type 2) entry carries
the GUID + age that a minidump module record has to match to resolve symbols.  An image
whose only debug entry is some other type carries no PDB reference at all.  The
exception directory (data directory 3, .pdata) is one 12-byte RUNTIME_FUNCTION per
function; its length divided by 12 is how many functions the image describes for
unwinding, which is the same table tests/winprobe/pe_function.py searches.

    tests/winprobe/coff_object.py --imports <pe-file>

    tests/winprobe/coff_object.py --frame <rva> [--frame <rva> ...] <pe-file>

The --frame form answers "which function is this address in?" for an image whose debug
directory has no CodeView entry, which is exactly the case tests/winprobe/pe_function.py
cannot report: that tool prints the build identity first, and an image built with
/repro (see the REPRO debug entry) has none.  The walk itself is the same one -- sort
the 12-byte RUNTIME_FUNCTION entries of .pdata, find the one whose BeginRva <= rva <
EndRva, and report the nearest edges above and below.  Addresses are given as RVAs.

The --imports form answers "which functions does this image reach, and through which
table?"  It walks the ordinary import directory (data directory 1) and the delay-load
directory (data directory 13) and prints, per module, the symbol names in that module's
thunk table.  A call routed through LoadLibraryExW + GetProcAddress appears in neither
table; a call in the delay-load table is reached through the CRT's delay-load helper,
which is the difference when a stack from this build shows that helper.

Exit status: 0 if every file parsed (and, with --frame, every address is contained by an
entry), 2 on a file that is neither, 4 if any queried address lies in no entry.  Output
is fixed for a given file: no clock is read, no path shorter than the one given is
printed.
"""
import struct
import sys
import uuid

MACHINE = {0x8664: "AMD64"}
DEBUG_TYPE = {
    0: "NONE",
    2: "CODEVIEW",
    7: "VC_FEATURE",
    13: "REPRO",
    19: "EXCLUSION",
}
DATADIR = [
    "export", "import", "resource", "exception", "certificate", "base relocation", "debug",
    "architecture", "global pointer", "tls", "load config", "bound import",
    "import address table", "delay import", "CLR runtime header", "reserved",
]


def read_coff_header(d, off):
    mach, nsec, ts, symtab, nsym, sizopt, chars = struct.unpack_from("<HHIIIHH", d, off)
    return mach, nsec, ts, symtab, nsym, sizopt, chars


def sections(d, sec_off, nsec):
    out = []
    for i in range(nsec):
        o = sec_off + i * 40
        name = d[o:o + 8].rstrip(b"\0").decode("latin-1")
        vsize, vaddr, rsize, raddr = struct.unpack_from("<IIII", d, o + 8)
        out.append((name, vaddr, vsize, raddr, rsize))
    return out


def rva_to_off(rva, secs):
    for _name, vaddr, vsize, raddr, rsize in secs:
        if vaddr <= rva < vaddr + max(vsize, rsize):
            return raddr + (rva - vaddr)
    return None


def report(path):
    d = open(path, "rb").read()
    if d[:2] == b"MZ":
        pe = struct.unpack_from("<I", d, 0x3C)[0]
        if d[pe:pe + 4] != b"PE\0\0":
            print(f"{path}: NOT A PARSEABLE PE IMAGE")
            return 2
        mach, nsec, ts, symtab, nsym, sizopt, chars = read_coff_header(d, pe + 4)
        kind = "PE image"
        hdr = pe + 4
    elif struct.unpack_from("<H", d, 0)[0] in MACHINE:
        mach, nsec, ts, symtab, nsym, sizopt, chars = read_coff_header(d, 0)
        kind = "COFF object"
        hdr = 0
    else:
        print(f"{path}: neither a PE image nor a known COFF object")
        return 2

    magic = struct.unpack_from("<H", d, hdr + 20)[0] if kind == "PE image" else 0
    print(f"file {path}")
    print(f"  {kind} machine {MACHINE.get(mach, hex(mach))} sections {nsec}")
    print(f"  TimeDateStamp {ts:#010x} ({ts})  SizeOfOptionalHeader {sizopt:#x} "
          f"Characteristics {chars:#06x}")
    print(f"  PointerToSymbolTable {symtab} NumberOfSymbols {nsym}")
    secs = sections(d, hdr + 20 + sizopt, nsec)
    if kind == "COFF object":
        named = {}
        for name, _a, _v, _r, rsize in secs:
            named[name] = named.get(name, 0) + 1
        print("  object section names, in first-seen order, with how many of each: "
              + ", ".join(f"{k} {v}" for k, v in named.items()))
    else:
        for name, vaddr, vsize, raddr, rsize in secs:
            print(f"  section {name:<8} VirtualAddress {vaddr:#010x} VirtualSize {vsize:#010x} "
                  f"PointerToRawData {raddr:#010x} SizeOfRawData {rsize:#010x}")
    if kind == "PE image":
        opt = hdr + 20
        sizeimg = struct.unpack_from("<I", d, opt + 0x38)[0]
        sizehdr = struct.unpack_from("<I", d, opt + 0x3C)[0]
        checksum = struct.unpack_from("<I", d, opt + 0x40)[0]
        print(f"  optional header magic {magic:#06x} (PE32+), SizeOfImage {sizeimg:#010x} "
              f"SizeOfHeaders {sizehdr:#x} CheckSum {checksum:#010x}")
        dd = opt + (112 if magic == 0x20B else 96)
        for i, label in enumerate(DATADIR):
            rva, sz = struct.unpack_from("<II", d, dd + 8 * i)
            if rva or sz:
                off = rva_to_off(rva, secs)
                print(f"  data directory {i:<2} {label:<22} rva {rva:#010x} size {sz:#08x} "
                      f"file offset {off:#010x}" if off is not None else
                      f"  data directory {i:<2} {label:<22} rva {rva:#010x} size {sz:#08x} "
                      f"(rva not mapped)")
            if i == 3 and sz:
                print(f"    exception directory: {sz // 12} RUNTIME_FUNCTION entries")
        drva, dsz = struct.unpack_from("<II", d, dd + 8 * 6)
        doff = rva_to_off(drva, secs) if drva else None
        if doff is None:
            print("  debug directory: absent")
            return 0
        print(f"  debug directory rva {drva:#010x} size {dsz:#x} at file offset {doff:#010x}")
        n = dsz // 28
        for i in range(n):
            chars2, sts, maj, minr, typ, dsz2, addr, ptr = struct.unpack_from(
                "<IIHHIIII", d, doff + i * 28)
            print(f"  debug entry {i}: type {typ} ({DEBUG_TYPE.get(typ, 'unknown')}) "
                  f"TimeDateStamp {sts:#010x} SizeOfData {dsz2} "
                  f"AddressOfRawData {addr:#010x} PointerToRawData {ptr:#010x}")
            if typ == 2 and ptr + dsz2 <= len(d):
                blob = d[ptr:ptr + dsz2]
                guid = uuid.UUID(bytes_le=blob[4:20])
                age = struct.unpack_from("<I", blob, 20)[0]
                end = blob.index(b"\0", 24) if b"\0" in blob[24:] else len(blob)
                print(f"    CodeView signature {blob[:4]!r} GUID {guid} age {age}")
                print(f"    PDB path {blob[24:end].decode('latin-1')}")
        print(f"  debug entries total {n}, CODEVIEW entries "
              f"{sum(1 for i in range(n) if struct.unpack_from('<I', d, doff + i * 28 + 12)[0] == 2)}")
    return 0


def imports(path):
    d = open(path, "rb").read()
    if d[:2] != b"MZ":
        print(f"{path}: --imports needs a PE image, this is not one")
        return 2
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    mach, nsec, ts, _symtab, _nsym, sizopt, _chars = read_coff_header(d, pe + 4)
    magic = struct.unpack_from("<H", d, pe + 24)[0]
    if mach != 0x8664 or magic != 0x20B:
        print(f"{path}: --imports needs an AMD64 PE32+ image")
        return 2
    secs = sections(d, pe + 24 + sizopt, nsec)
    dd = pe + 24 + 112
    print(f"file {path}")
    print(f"  PE TimeDateStamp {ts:#010x}  data directories at file offset {dd:#010x}")
    bad = 0
    for idx, label in ((1, "ordinary import"), (13, "delay-load")):
        rva, sz = struct.unpack_from("<II", d, dd + 8 * idx)
        print(f"  {label} directory (data directory {idx}) rva {rva:#010x} size {sz}")
        if not rva or not sz:
            print("    empty")
            continue
        ent = 20 if idx == 1 else 32
        off = rva_to_off(rva, secs)
        if off is None:
            print("    does not map into any section")
            bad = 1
            continue
        count = 0
        mod = 0
        while True:
            fields = struct.unpack_from("<7I", d, off + mod * ent)
            if idx == 1:
                lookup, _t1, _t2, name_rva, _t3 = fields[:5]
                tbl = lookup
            else:
                # IMAGE_DELAYLOAD_DESCRIPTOR: grbit union first, then DLL name,
                # module handle, IAT, name table, bound IAT, unload IAT
                _flags, name_rva, _hmod, _iat, tbl = fields[:5]
                if name_rva == 0 and tbl == 0:
                    break
            if name_rva == 0 and tbl == 0:
                break
            noff = rva_to_off(name_rva, secs)
            nm = ""
            if noff is not None:
                end = d.index(b"\0", noff) if b"\0" in d[noff:noff + 256] else noff + 256
                nm = d[noff:end].decode("latin-1")
            syms = []
            toff = rva_to_off(tbl, secs) if tbl else None
            k = 0
            while toff is not None and k < 4096:
                q = struct.unpack_from("<Q", d, toff + k * 8)[0]
                if q == 0:
                    break
                if q & 0x8000000000000000:
                    syms.append(f"ordinal {q & 0xFFFF}")
                else:
                    so = rva_to_off(q & 0x7FFFFFFF, secs)
                    if so is None:
                        syms.append("(unmapped)")
                    else:
                        end = d.index(b"\0", so + 2) if b"\0" in d[so + 2:so + 258] else so + 258
                        syms.append(d[so + 2:end].decode("latin-1"))
                k += 1
            count += len(syms)
            shown = ", ".join(syms) if len(syms) <= 24 else (
                ", ".join(syms[:24]) + f", ... ({len(syms) - 24} more)")
            print(f"    {nm}: {len(syms)} entries: {shown}")
            mod += 1
            if mod > 200:
                print("    stopped after 200 module descriptors")
                break
        print(f"    {mod} module descriptor(s) read, {count} thunk entries in total")
    return bad


def frames(path, queries):
    d = open(path, "rb").read()
    if d[:2] != b"MZ":
        print(f"{path}: --frame needs a PE image, this is not one")
        return 2
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    mach, nsec, ts, _symtab, _nsym, sizopt, _chars = read_coff_header(d, pe + 4)
    if mach != 0x8664 or struct.unpack_from("<H", d, pe + 24)[0] != 0x20B:
        print(f"{path}: --frame needs an AMD64 PE32+ image")
        return 2
    secs = sections(d, pe + 24 + sizopt, nsec)
    pdata = [s for s in secs if s[0] == ".pdata"]
    if not pdata:
        print(f"{path}: no .pdata section, so the image describes no functions")
        return 2
    name, vaddr, vsize, raddr, rsize = pdata[0]
    n = vsize // 12
    entries = sorted(struct.unpack_from("<III", d, raddr + i * 12) for i in range(n))
    print(f"file {path}")
    print(f"  PE TimeDateStamp {ts:#010x}  .pdata vaddr {vaddr:#x} vsize {vsize:#x} "
          f"rawptr {raddr:#x}: {n} RUNTIME_FUNCTION entries")
    by_func = {}
    bad = 0
    for q in queries:
        hit = next((e for e in entries if e[0] <= q < e[1]), None)
        if hit is None:
            print(f"  rva {q:#x}: not contained by any .pdata entry")
            bad = 4
            continue
        b, end, u = hit
        below = [e for e in entries if e[1] <= q]
        above = [e for e in entries if e[0] > q]
        print(f"  rva {q:#x}: contained by {b:#x} .. {end:#x} ({end - b} bytes, address at "
              f"+{q - b}), unwind info rva {u:#x}"
              + (f", nearest entry ending below {below[-1][0]:#x} .. {below[-1][1]:#x}"
                 if below else "")
              + (f", nearest entry starting above {above[0][0]:#x} .. {above[0][1]:#x}"
                 if above else ""))
        by_func.setdefault((b, end), []).append(q)
    print(f"  the {len(queries)} queried addresses fall in {len(by_func)} distinct functions")
    for (b, end), qs in sorted(by_func.items()):
        print(f"    function {b:#x} .. {end:#x} ({end - b} bytes): "
              + ", ".join(f"{q:#x} (+{q - b})" for q in sorted(qs)))
    return bad


def main(argv):
    args = argv[1:]
    if not args:
        print(__doc__.strip())
        return 2
    if args[0] == "--imports":
        if len(args) != 2:
            print(__doc__.strip())
            return 2
        return imports(args[1])
    if args[0] == "--frame":
        queries, path = [], None
        for a in args[1:]:
            if a == "--frame":
                continue
            if a.startswith("0x") or all(c in "0123456789abcdefABCDEF" for c in a):
                queries.append(int(a, 16))
            else:
                path = a
        if path is None or not queries:
            print(__doc__.strip())
            return 2
        return frames(path, queries)
    rc = 0
    for p in args:
        rc |= report(p)
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv))
