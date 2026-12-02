#!/usr/bin/env python3
"""Resolve an RVA inside a PE file to its export, the way dbghelp's
nearest-symbol lookup does when no PDB is present.

Stdlib only, no wall-clock: the same binary and RVA always produce the same
answer, so tests/winprobe/witness_minidump.sh can re-derive the export labels
that the crash report's stack walk printed.

Usage: pe_export.py <file.dll|exe> <rva-hex> [--near N]
"""
import hashlib
import struct
import sys


def parse(data):
    pe_off = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe_off:pe_off + 4] != b"PE\0\0":
        raise SystemExit("not a PE file")
    nsec = struct.unpack_from("<H", data, pe_off + 6)[0]
    stamp = struct.unpack_from("<I", data, pe_off + 8)[0]
    sizeopt = struct.unpack_from("<H", data, pe_off + 20)[0]
    magic = struct.unpack_from("<H", data, pe_off + 24)[0]
    opt = pe_off + 24
    # Data directories: PE32+ starts at opt+112, PE32 at opt+96.
    ddir_off = opt + (112 if magic == 0x20B else 96)
    ddirs = [struct.unpack_from("<II", data, ddir_off + 8 * i)[0:2] for i in range(16)]
    exports_rva, exports_size = ddirs[0]
    debug_rva, debug_size = ddirs[6]
    # In both PE32 and PE32+ the optional header carries SizeOfImage at +0x38 and the
    # image check sum at +0x40.  Only the data-directory table moves: +0x60 in PE32,
    # +0x70 in PE32+ (ImageBase is 4 bytes in PE32 and 8 in PE32+).
    size_of_image = struct.unpack_from("<I", data, opt + 0x38)[0]
    checksum = struct.unpack_from("<I", data, opt + 0x40)[0]
    sections = []
    sec_off = opt + sizeopt
    for i in range(nsec):
        name = data[sec_off + 40 * i:sec_off + 40 * i + 8].split(b"\0")[0]
        vsize, vaddr, rawsize, rawptr = struct.unpack_from("<IIII", data, sec_off + 40 * i + 8)
        sections.append((name.decode("latin-1"), vaddr, vsize, rawptr, rawsize))
    return {"stamp": stamp, "magic": magic, "sections": sections, "ddirs": ddirs,
            "size_of_image": size_of_image, "checksum": checksum, "debug_rva": debug_rva,
            "debug_size": debug_size, "exports_rva": exports_rva,
            "exports_size": exports_size}


def debug_records(data, hdr):
    """IMAGE_DEBUG_DIRECTORY entries, with CodeView (type 0) identity decoded.

    The RSDS record carries the same GUID/age pair that a minidump's module
    record carries, so the two identify the same build of the same file."""
    out = []
    if not hdr["debug_rva"]:
        return out
    off, _ = rva_to_off(data, hdr, hdr["debug_rva"])
    if off is None:
        return out
    count = (hdr["debug_size"] + 27) // 28
    names = {0: "CodeView", 2: "CodeView PDB 7.0", 7: "REPRO", 13: "EXCODE",
             15: "VCFEATURE", 16: "POGO"}
    for i in range(count):
        e = off + 28 * i
        # Characteristics(0) TimeDateStamp(4) MajorVersion(8) MinorVersion(10)
        # Type(12) SizeOfData(16) AddressOfRawData(20) PointerToRawData(24)
        (stamp, vmaj, vmin, dtype, dsize, raw_rva, raw_ptr) = \
            struct.unpack_from("<IHHIIII", data, e + 4)
        entry = {"type": dtype, "name": names.get(dtype, "type%u" % dtype),
                 "size": dsize, "rva": raw_rva}
        if dtype in (0, 2):
            # IMAGE_DEBUG_TYPE_CODEVIEW is 2 (RSDS); 0 is the older CV header.
            # PointerToRawData is a file offset; AddressOfRawData is an RVA.
            if raw_ptr:
                entry["pdb_off"] = raw_ptr
                here = raw_ptr
            else:
                entry["note"] = "no PointerToRawData"
                here = None
            if here is not None and data[here:here + 4] == b"RSDS":
                d1 = struct.unpack_from("<I", data, here + 4)[0]
                d2 = struct.unpack_from("<H", data, here + 8)[0]
                d3 = struct.unpack_from("<H", data, here + 10)[0]
                d4 = data[here + 12:here + 20]
                age = struct.unpack_from("<I", data, here + 20)[0]
                end = data.find(b"\0", here + 24)
                entry["guid"] = "%08X-%04X-%04X-%s-%s" % (
                    d1, d2, d3, d4[:2].hex().upper(), d4[2:].hex().upper())
                entry["age"] = age
                entry["pdb"] = data[here + 24:end].decode("latin-1", "replace")
                entry["signature"] = "RSDS"
        out.append(entry)
    return out


def rva_to_off(data, hdr, rva):
    for name, vaddr, vsize, rawptr, rawsize in hdr["sections"]:
        if vaddr <= rva < vaddr + max(vsize, rawsize):
            return rawptr + (rva - vaddr), name
    return None, None


def exports(data, hdr):
    off, _ = rva_to_off(data, hdr, hdr["exports_rva"])
    if off is None:
        return []
    # IMAGE_EXPORT_DIRECTORY: Characteristics, TimeDateStamp, MajorVersion,
    # MinorVersion, Name, OrdinalBase, NumberOfFunctions, NumberOfNames,
    # AddressOfFunctions, AddressOfNames, AddressOfNameOrdinals
    (flags, stamp, ver, name_rva, ord_base, nf, nfn, addr_rva,
     name_rva_tbl, ord_rva) = struct.unpack_from("<10I", data, off)
    addr_off, _ = rva_to_off(data, hdr, addr_rva)
    ord_off, _ = rva_to_off(data, hdr, ord_rva)
    name_off, _ = rva_to_off(data, hdr, name_rva_tbl)
    if addr_off is None or ord_off is None or name_off is None:
        return []
    funcs = [struct.unpack_from("<I", data, addr_off + 4 * i)[0] for i in range(nf)]
    out = []
    # AddressOfNames and AddressOfNameOrdinals are parallel; the ordinal value
    # is the index into AddressOfFunctions.
    for k in range(nfn):
        idx = struct.unpack_from("<H", data, ord_off + 2 * k)[0]
        if idx >= nf:
            continue
        rva = funcs[idx]
        if not rva:
            continue
        nm_rva = struct.unpack_from("<I", data, name_off + 4 * k)[0]
        nm_file, _ = rva_to_off(data, hdr, nm_rva)
        nm = b""
        if nm_file is not None:
            end = data.find(b"\0", nm_file)
            nm = data[nm_file:end]
        out.append({"rva": rva, "name": nm.decode("latin-1", "replace"),
                    "index": idx, "ordinal": k + ord_base,
                    "forwarded": hdr["exports_rva"] <= rva
                    < hdr["exports_rva"] + hdr["exports_size"]})
    return sorted(out, key=lambda e: (e["rva"], e["name"]))


def main():
    path = sys.argv[1]
    positional = [a for a in sys.argv[2:] if not a.startswith("--")]
    rva_text = positional[0] if positional else None
    near = 3
    if "--near" in sys.argv:
        near = int(sys.argv[sys.argv.index("--near") + 1])
    rva = int(rva_text, 16) if rva_text else None
    data = open(path, "rb").read()
    hdr = parse(data)
    print("# PE export lookup")
    print("file: %s" % path.split("/")[-1].split("\\")[-1])
    print("size: %d" % len(data))
    print("sha256: %s" % hashlib.sha256(data).hexdigest())
    print("PE TimeDateStamp: 0x%08X" % hdr["stamp"])
    print("magic: 0x%03X (%s)" % (hdr["magic"], "PE32+" if hdr["magic"] == 0x20B else "PE32"))
    print("SizeOfImage: 0x%X (%d)" % (hdr["size_of_image"], hdr["size_of_image"]))
    print("CheckSum: 0x%08X" % hdr["checksum"])
    print("sections: %s" % ", ".join("%s@0x%X" % (n, v) for n, v, _, _, _ in hdr["sections"]))
    dbg = debug_records(data, hdr)
    print("debug entries: %d" % len(dbg))
    for r in dbg:
        print("  type %d %-16s size %d rva 0x%X" % (r["type"], r["name"], r["size"], r["rva"]))
        if "guid" in r:
            print("      identity %s age %u" % (r["guid"], r["age"]))
            print("      pdb %s" % r["pdb"])
        if "note" in r:
            print("      %s" % r["note"])
    if rva is None:
        return
    exps = exports(data, hdr)
    named = [e for e in exps if e["rva"]]
    print("exports: %d named entries with an RVA, RVA range 0x%X..0x%X"
          % (len(named), named[0]["rva"], named[-1]["rva"]))
    lower = [e for e in exps if e["rva"] <= rva]
    if not lower:
        print("no export at or below 0x%X" % rva)
        return
    hit = lower[-1]
    nxt = [e for e in exps if e["rva"] > rva]
    print("\nquery RVA 0x%X" % rva)
    print("  nearest export at or below: %s  RVA 0x%X  ordinal %d%s"
          % (hit["name"], hit["rva"], hit["ordinal"],
             "  (forwarded)" if hit["forwarded"] else ""))
    print("  offset of the query above that entry: +0x%X" % (rva - hit["rva"]))
    if nxt:
        print("  next export above: %s  RVA 0x%X  (gap from hit: 0x%X)"
              % (nxt[0]["name"], nxt[0]["rva"], nxt[0]["rva"] - hit["rva"]))
        print("  bracketed: the export table puts 0x%X between 0x%X (%s) and 0x%X (%s)"
              % (rva, hit["rva"], hit["name"], nxt[0]["rva"], nxt[0]["name"]))
    else:
        print("  bracketed: NO - 0x%X is the highest-named export in this module, so a "
              "hit at 0x%X is only bounded below. The table has %d named exports in all."
              % (hit["rva"], rva, len(exps)))
    off, sec = rva_to_off(data, hdr, hit["rva"])
    if off is not None:
        blob = data[off:off + 24]
        print("  bytes at export entry (%s): %s" % (sec, " ".join("%02X" % b for b in blob)))
        # x64 syscall stub: 4C 8B D1 B8 imm32 0F 05 C3
        pos = blob.find(b"\xb8")
        if blob[:3] == b"M\x8b\xd1" and pos == 3:
            print("  syscall number: 0x%X (%d)" % (struct.unpack_from("<I", blob, 4)[0],
                                                   struct.unpack_from("<I", blob, 4)[0]))
    print("\nexports near the query:")
    lo = max(0, len(lower) - near)
    for e in lower[lo:] + nxt[:near]:
        mark = "  <-- nearest at or below" if e is hit else ""
        print("  0x%06X ord %-5d %s%s" % (e["rva"], e["ordinal"], e["name"], mark))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage: pe_export.py <file.dll|exe> [rva-hex] [--near N]")
    main()
