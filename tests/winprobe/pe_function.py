#!/usr/bin/env python3
"""Bound an address inside a 64-bit PE image with that image's own exception directory.

    tests/winprobe/pe_function.py <pe-file> <rva> [<rva> ...]

A named export table can only tell you that an address lies at or above some export.  A
x64 Windows image also carries a .pdata exception directory: one RUNTIME_FUNCTION entry
per function, each one BeginRva / EndRva / UnwindInfoRva, and that is the table the OS
walks when it unwinds a fault.  It bounds a faulting address from both sides -- the whole
function that contains it, and the nearest entry edges above and below -- and it says
whether two faults in one image sit in the same function or in two different ones.

Before any address is trusted, the file's own build identity is read from its debug
directory (the IMAGE_DIRECTORY_ENTRY_DEBUG data directory, index 6): the Type 2 CodeView
entry carries the same GUID and age a minidump module record carries.

A virtual address becomes a file offset through the section table:
raw_pointer + (rva - section_virtual_address).  That is not the same number as the
virtual address, because the headers and the section alignment put a gap between them.

Exit status: 0 if every queried RVA lies inside one entry, 4 if any does not.
"""
import struct
import sys

IMAGE_DIRECTORY_ENTRY_DEBUG = 6
DEBUG_TYPE_CODEVIEW = 2


def parse(data):
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    # e_lfanew points at the "PE\0\0" signature; the 20-byte COFF file header follows it,
    # so the optional header starts 24 bytes past the signature, not 20.
    machine, nsec = struct.unpack_from("<HH", data, pe + 4)
    stamp = struct.unpack_from("<I", data, pe + 8)[0]
    sizeofopt = struct.unpack_from("<H", data, pe + 20)[0]
    opt = pe + 24
    magic = struct.unpack_from("<H", data, opt)[0]
    if magic != 0x20B:
        raise SystemExit("not a PE32+ image (optional header magic 0x%X)" % magic)
    sizeofimage = struct.unpack_from("<I", data, opt + 0x38)[0]
    # PE32+ data directories start at optional-header offset 0x70.
    dirs = struct.unpack_from("<16I", data, opt + 0x70)
    dbg_rva, dbg_size = dirs[2 * IMAGE_DIRECTORY_ENTRY_DEBUG], dirs[2 * IMAGE_DIRECTORY_ENTRY_DEBUG + 1]
    secoff = opt + sizeofopt
    secs = []
    for i in range(nsec):
        e = secoff + i * 40
        secs.append({
            "name": data[e:e + 8].rstrip(b"\0").decode("latin1"),
            "vsize": struct.unpack_from("<I", data, e + 8)[0],
            "vaddr": struct.unpack_from("<I", data, e + 12)[0],
            "rawsize": struct.unpack_from("<I", data, e + 16)[0],
            "rawptr": struct.unpack_from("<I", data, e + 20)[0],
        })
    return {"machine": machine, "stamp": stamp, "sizeofimage": sizeofimage,
            "dbg_rva": dbg_rva, "dbg_size": dbg_size, "secs": secs}


def offset_of(secs, rva, size):
    """(section name, file offset) for a virtual address, through the section table."""
    for s in secs:
        span = max(s["vsize"], s["rawsize"])
        if s["vaddr"] <= rva < s["vaddr"] + span:
            off = s["rawptr"] + (rva - s["vaddr"])
            if off + size > 1 << 63:
                raise KeyError("rva 0x%X maps past the end of the file" % rva)
            return s["name"], off
    raise KeyError("rva 0x%X lies in no section" % rva)


def section_of(secs, rva):
    return offset_of(secs, rva, 1)[0]


def main(path, queries):
    data = open(path, "rb").read()
    h = parse(data)
    secs = h["secs"]
    print("file: %s" % path.split("/")[-1])
    print("size: %d  machine 0x%04X  PE TimeDateStamp 0x%08X  SizeOfImage 0x%X"
          % (len(data), h["machine"], h["stamp"], h["sizeofimage"]))
    print("sections (name  vaddr  vsize  rawptr  rawsize):")
    for s in secs:
        print("  %-8s 0x%08X 0x%08X 0x%08X 0x%08X"
              % (s["name"], s["vaddr"], s["vsize"], s["rawptr"], s["rawsize"]))
    print("  a virtual address in a section is at file offset rawptr + (rva - vaddr), so the")
    print("  file offset is not the virtual address: %s"
          % "; ".join("%s rva 0x%X -> offset 0x%X"
                      % (s["name"], s["vaddr"], offset_of(secs, s["vaddr"], 1)[1]) for s in secs[:3]))

    print("\n# debug directory: rva 0x%X, %d bytes, %d entr%s"
          % (h["dbg_rva"], h["dbg_size"], h["dbg_size"] // 28, "y" if h["dbg_size"] == 28 else "ies"))
    _, doff = offset_of(secs, h["dbg_rva"], h["dbg_size"])
    ident = None
    # IMAGE_DEBUG_DIRECTORY is 28 bytes: Characteristics, TimeDateStamp, MajorVersion,
    # MinorVersion, Type, SizeOfData, AddressOfRawData, PointerToRawData.
    for i in range(h["dbg_size"] // 28):
        e = doff + i * 28
        tstamp = struct.unpack_from("<I", data, e + 4)[0]
        typ, sz_data, addr_raw, ptr_raw = struct.unpack_from("<IIII", data, e + 12)
        try:
            _, poff = offset_of(secs, addr_raw, sz_data)
        except KeyError:
            poff = ptr_raw
        blob = data[poff:poff + sz_data]
        print("  %d: type %d  size of data %d  rva 0x%X  file offset 0x%X  stamp 0x%08X"
              % (i, typ, sz_data, addr_raw, poff, tstamp))
        if typ == DEBUG_TYPE_CODEVIEW and blob[:4] in (b"RSDS", b"CVNB"):
            # The CodeView record: signature, a 16-byte GUID (u32, u16, u16, 8 bytes),
            # an age, then the .pdb path.
            d1, d2, d3 = struct.unpack_from("<IHH", blob, 4)
            tail = blob[12:20]
            age = struct.unpack_from("<I", blob, 20)[0]
            guid = "%08X-%04X-%04X-%s-%s" % (
                d1, d2, d3, tail[:2].hex().upper(), tail[2:].hex().upper())
            ident = (guid, age, blob[24:].split(b"\0")[0].decode("latin1"))
            print("    %s age %d" % (blob[:4].decode("latin1"), age))
    print("  build identity %s age %d" % (ident[0], ident[1]))
    print("  pdb %s" % ident[2])

    pdata = next(s for s in secs if s["name"] == ".pdata")
    n = pdata["vsize"] // 12
    entries = sorted(struct.unpack_from("<III", data, pdata["rawptr"] + i * 12) for i in range(n))
    print("\n# .pdata exception directory: vaddr 0x%X vsize 0x%X rawptr 0x%X"
          % (pdata["vaddr"], pdata["vsize"], pdata["rawptr"]))
    print("  %d RUNTIME_FUNCTION entries at 12 bytes each = %d of the %d byte raw size"
          % (n, n * 12, pdata["rawsize"]))
    print("  each entry is BeginRva, EndRva, UnwindInfoRva; a function covers BeginRva .. EndRva")

    bad = 0
    for q in queries:
        hit = next((e for e in entries if e[0] <= q < e[1]), None)
        below = [e for e in entries if e[1] <= q]
        above = [e for e in entries if e[0] > q]
        print("\nRVA 0x%X" % q)
        if hit:
            b, en, u = hit
            _, fo = offset_of(secs, b, 1)
            print("  contained by the function 0x%X .. 0x%X  (%d bytes), the address is at +%d"
                  % (b, en, en - b, q - b))
            print("  first byte of that function: file offset 0x%X, section %s" % (fo, section_of(secs, b)))
            print("  unwind info at rva 0x%X (section %s)" % (u, section_of(secs, u)))
            overlapping = [e for e in entries if e is not hit and e[0] <= q < e[1]]
            print("  entries overlapping this address besides that one: %d" % len(overlapping))
            same = ["0x%X" % x for x in queries if x != q and b <= x < en]
            print("  other queries in this same function: %s" % (", ".join(same) if same else "none"))
        else:
            print("  NOT contained by any .pdata entry")
            bad = 4
        if below:
            print("  nearest entry ending below: 0x%X .. 0x%X, gap %d bytes"
                  % (below[-1][0], below[-1][1], q - below[-1][1]))
        if above:
            print("  nearest entry starting above: 0x%X .. 0x%X, gap %d bytes"
                  % (above[0][0], above[0][1], above[0][0] - q))
    return bad


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) < 2:
        raise SystemExit(__doc__)
    sys.exit(main(a[0], [int(x, 16) for x in a[1:]]))
