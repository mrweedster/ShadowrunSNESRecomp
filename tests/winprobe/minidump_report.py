#!/usr/bin/env python3
"""Deterministic MINIDUMP reader for the crash-drill dumps (little-endian, x64).

Stdlib only, no wall clock, no network: the same dump always produces the same
report, so tests/winprobe/witness_minidump.sh can diff this output against the
copy committed in evidence/artifacts/.

Decoded streams: SystemInfo, ModuleList, UnloadedModuleList, Exception,
CONTEXT_AMD64, ThreadList, MemoryList / Memory64List (code bytes around rip),
MemoryInfoList, MiscInfo, ThreadInfo (counted only).

Usage:
  minidump_report.py <crash_minidump_*.dmp> [--module SUBSTR]...
                     [--pe FILE [RVA-HEX ...]]...

With --pe, the dump's captured pages are compared byte-for-byte with that file
on disk (same-name module in the dump's module list supplies the base), and each
RVA given after it is reported with its file offset, the bytes around it from
both sources, and the nearest export at or below it.  The build identity in the
file's CodeView debug entry is printed next to the dump module's CodeView record
so the two can be shown to name the same build.
"""
import hashlib
import os
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pe_export                                   # noqa: E402

STREAM_NAMES = {
    0: "Unused", 3: "ThreadList", 4: "ModuleList", 5: "MemoryList",
    6: "Exception", 7: "SystemInfo", 8: "ThreadExList", 9: "Memory64List",
    10: "CommentA", 11: "CommentW", 12: "HandleData", 13: "FunctionTable",
    14: "UnloadedModuleList", 15: "MiscInfo", 16: "MemoryInfoList",
    17: "ThreadInfo", 18: "HandleOperationList", 19: "Token", 20: "JSData",
    21: "MemoryInfoMapList", 22: "ModuleListMdptr", 23: "MemoryListMdptr",
    24: "SystemInfoMap", 25: "ModuleCrashInfo",
}
ARCH = {0: "x86", 5: "arm", 6: "arm64", 9: "x64", 12: "arm64 (EC)"}
PROTECTION = {
    0x00: "NOACCESS", 0x01: "PAGE_EXECUTE", 0x02: "PAGE_READWRITE",
    0x04: "PAGE_READWRITE", 0x08: "PAGE_EXECUTE_READ",
    0x10: "PAGE_EXECUTE_WRITECOPY", 0x20: "PAGE_EXECUTE_READ",
    0x40: "PAGE_EXECUTE_READ", 0x80: "PAGE_WRITECOMBINE",
    0x100: "PAGE_WRITECOMBINE", 0x200: "PAGE_NOACCESS",
    0x400: "PAGE_WRITECOMBINE",
}
MEM_STATE = {0x1000: "MEM_COMMIT", 0x2000: "MEM_FREE", 0x10000: "MEM_RESERVE"}
MEM_TYPE = {0x20000: "MEM_PRIVATE", 0x40000: "MEM_MAPPED", 0x1000000: "MEM_IMAGE"}


def txt(raw, limit=200):
    try:
        s = raw.decode("utf-16-le", "replace")
    except UnicodeError:
        s = ""
    return re.sub(r"[^ -~]", "?", s)[:limit]


def cv_string(data, off):
    """CodeView record at data[off:] in a MINIDUMP_MODULE.CvRecord.

    The first four bytes are the CV signature as stored -- "RSDS" for a PDB70
    record (0x53445352 read little-endian), not the IMAGE_DEBUG_DIRECTORY type
    number.  After the signature: Data1 (u32 LE), Data2/Data3 (u16 LE), Data4
    (8 bytes), Age (u32), then the NUL-terminated PDB path.  Same rendering as
    pe_export.debug_records, so the dump side and the file side read alike."""
    signature = data[off:off + 4]
    if signature == b"RSDS":
        guid = data[off + 4:off + 20]
        age = struct.unpack_from("<I", data, off + 20)[0]
        end = data.find(b"\0", off + 24)
        tag = re.sub(r"[^ -~]", "?", data[off + 24:end].decode("latin-1", "replace"))
        d1, d2, d3 = struct.unpack_from("<IHH", guid, 0)
        return "RSDS %08X-%04X-%04X-%s-%s age %u %s" % (
            d1, d2, d3, guid[8:10].hex().upper(), guid[10:16].hex().upper(),
            age, tag)
    if signature == b"NB10":
        module, age = struct.unpack_from("<II", data, off + 4)
        return "NB10 debug module 0x%08X age %u" % (module, age)
    return "signature %s" % re.sub(r"[^ -~]", "?", signature.decode("latin-1", "replace"))


def main(path, want, pe_files, qwords):
    data = open(path, "rb").read()
    print("# minidump report")
    print("file: %s" % path.replace("\\", "/").split("/")[-1])
    print("size: %d" % len(data))
    print("sha256: %s" % hashlib.sha256(data).hexdigest())

    ver, nstreams, diroff, csum, res, ts = struct.unpack_from("<6I", data, 4)
    print("signature: %s  version: 0x%08X  streams: %d  directory_rva: %d"
          % (data[0:4].decode("latin-1"), ver, nstreams, diroff))
    print("checksum: 0x%08X  time_date_stamp: %d" % (csum, ts))

    streams = {}
    for i in range(nstreams):
        stype, dsize, rva = struct.unpack_from("<III", data, diroff + 12 * i)
        streams.setdefault(stype, []).append((dsize, rva))
    print("\n# stream directory")
    for stype in sorted(streams):
        for dsize, rva in streams[stype]:
            print("  %-2d %-20s size %7d  rva %8d"
                  % (stype, STREAM_NAMES.get(stype, "Unknown%d" % stype), dsize, rva))

    def u32(off):
        return struct.unpack_from("<I", data, off)[0]

    def u64(off):
        return struct.unpack_from("<Q", data, off)[0]

    # ---- SystemInfo (MINIDUMP_SYSTEM_INFO) --------------------------------
    if 7 in streams:
        dsize, rva = streams[7][0]
        arch, level, revision = struct.unpack_from("<HHH", data, rva)
        nproc, prodtype = struct.unpack_from("<BB", data, rva + 6)
        major, minor, build, plat = struct.unpack_from("<4I", data, rva + 8)
        csd = u32(rva + 24)
        print("\n# SystemInfo (%d bytes)" % dsize)
        print("  processor arch %d (%s)  level %d  revision %d"
              % (arch, ARCH.get(arch, "?"), level, revision))
        print("  number of processors %d  product type %d" % (nproc, prodtype))
        print("  version %d.%d build %d  platform id %d" % (major, minor, build, plat))
        if 0 < csd < len(data) - 4:
            slen = u32(csd)
            if 0 < slen <= 4096 and slen % 2 == 0:
                print("  CSD version string: %s"
                      % txt(data[csd + 4:csd + 4 + slen], 80))
        print("  CPU feature bits (u64 at +32) 0x%016X" % u64(rva + 32))

    # ---- ModuleList -------------------------------------------------------
    mods = []
    if 4 in streams:
        dsize, rva = streams[4][0]
        count = u32(rva)
        for i in range(count):
            off = rva + 4 + 108 * i
            base, size, csum_, stamp = struct.unpack_from("<QIII", data, off)
            name_rva = u32(off + 20)
            name = ""
            if 0 < name_rva < len(data) - 4:
                slen = u32(name_rva)
                if 0 < slen <= 4096 and slen % 2 == 0:
                    name = txt(data[name_rva + 4:name_rva + 4 + slen])
            # MINIDUMP_MODULE: base(0) size(8) checksum(12) stamp(16)
            # ModuleNameRva(20) VS_FIXEDFILEINFO(24..75) CvRecord(76)
            # MiscRecord(84) Reserved0(92) Reserved1(100) -> 108-byte records
            cv_size, cv_rva = struct.unpack_from("<II", data, off + 76)
            cv = ""
            if cv_size and 0 < cv_rva < len(data) - 28:
                cv = cv_string(data, cv_rva)
            misc_size, misc_rva = struct.unpack_from("<II", data, off + 84)
            misc = ""
            if misc_size and 0 < misc_rva < len(data) - 4:
                mlen = u32(misc_rva)
                if 0 < mlen <= 4096 and mlen % 2 == 0:
                    misc = txt(data[misc_rva + 4:misc_rva + 4 + mlen], 120)
            mods.append({"base": base, "size": size, "stamp": stamp, "name": name,
                         "cv": cv, "cvsize": cv_size, "misc": misc,
                         "miscsize": misc_size})

    def locate(addr):
        for m in mods:
            if m["base"] <= addr < m["base"] + m["size"]:
                return "%s + 0x%X" % (m["name"].replace("\\", "/").split("/")[-1],
                                      addr - m["base"])
        return None

    print("\n# ModuleList: %d modules (base  size  TimeDateStamp  path)" % len(mods))
    for m in sorted(mods, key=lambda x: x["base"]):
        print("  0x%012X +0x%-8X 0x%08X  %s" % (m["base"], m["size"], m["stamp"],
                                                m["name"]))
    if want:
        print("\n# module records requested on the command line")
        for m in mods:
            if any(w.lower() in m["name"].lower() for w in want):
                print("  %s" % m["name"].replace("\\", "/").split("/")[-1])
                print("    base            0x%012X" % m["base"])
                print("    size of image   0x%X (%d)" % (m["size"], m["size"]))
                print("    TimeDateStamp   0x%08X" % m["stamp"])
                print("    CodeView (%d B) %s" % (m["cvsize"], m["cv"]))
                print("    MiscRecord (%d B) %s" % (m["miscsize"], m["misc"]))

    # ---- UnloadedModuleList ----------------------------------------------
    if 14 in streams:
        dsize, rva = streams[14][0]
        hsize, esize, count = struct.unpack_from("<III", data, rva)
        print("\n# UnloadedModuleList: %d modules (entry size %d)" % (count, esize))
        for i in range(count):
            off = rva + hsize + esize * i
            base, size, csum_, stamp = struct.unpack_from("<QIII", data, off)
            name_rva = u32(off + 20)
            name = ""
            if 0 < name_rva < len(data) - 4:
                slen = u32(name_rva)
                if 0 < slen <= 4096 and slen % 2 == 0:
                    name = txt(data[name_rva + 4:name_rva + 4 + slen])
            print("  0x%012X +0x%-8X 0x%08X  %s" % (base, size, stamp, name))

    # ---- Exception --------------------------------------------------------
    ctx_rva = fault_tid = rip = rsp = None
    if 6 in streams:
        dsize, rva = streams[6][0]
        fault_tid = u32(rva)
        exc = rva + 8                       # MINIDUMP_EXCEPTION
        code, flags = struct.unpack_from("<II", data, exc)
        chain, addr, nparams = struct.unpack_from("<QQI", data, exc + 8)
        ctx_size, ctx_rva = struct.unpack_from("<II", data, rva + 160)
        print("\n# Exception stream (%d bytes)" % dsize)
        print("  thread id          %d" % fault_tid)
        print("  exception code     0x%08X" % code)
        print("  flags              0x%08X" % flags)
        print("  exception record   0x%016X (chained exception record)" % chain)
        print("  exception address  0x%016X   %s" % (addr, locate(addr) or "(no module)"))
        print("  number of parameters %d" % nparams)
        for i in range(nparams):
            v = u64(exc + 32 + 8 * i)
            kind = "  <- address referenced by the fault" if i == 1 else ""
            print("    [%d] 0x%016X%s" % (i, v, kind))
        print("  thread context     size %d  rva %d" % (ctx_size, ctx_rva))
        rip = u64(ctx_rva + 0xF8)
        rsp = u64(ctx_rva + 0x98)
        print("\n# CONTEXT_AMD64 of thread %d" % fault_tid)
        print("  rip 0x%016X   %s" % (rip, locate(rip) or "(no module)"))
        print("  rsp 0x%016X   eflags 0x%08X" % (rsp, u32(ctx_rva + 0x44)))
        seg = ["SegCs", "SegDs", "SegEs", "SegFs", "SegGs", "SegSs"]
        print("  segments %s" % " ".join(
            "%s 0x%04X" % (n, struct.unpack_from("<H", data, ctx_rva + 0x38 + 2 * i)[0])
            for i, n in enumerate(seg)))
        names = ["rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi", "r8",
                 "r9", "r10", "r11", "r12", "r13", "r14", "r15"]
        for i, n in enumerate(names):
            v = u64(ctx_rva + 0x78 + 8 * i)
            print("  %-4s 0x%016X  %s" % (n, v, locate(v) or ""))
        for i in range(6):
            v = u64(ctx_rva + 0x48 + 8 * i)
            if v:
                print("  dr%d  0x%016X" % (i, v))

    # ---- memory ranges ----------------------------------------------------
    ranges = []
    if 9 in streams:
        dsize, rva = streams[9][0]
        data_rva, count = struct.unpack_from("<QQ", data, rva)
        cursor = data_rva
        for i in range(count):
            start, msize = struct.unpack_from("<QQ", data, rva + 16 + 24 * i)
            ranges.append((start, msize, cursor))
            cursor += msize
    if 5 in streams:
        dsize, rva = streams[5][0]
        count = u32(rva)
        for i in range(count):
            # MINIDUMP_MEMORY_DESCRIPTOR: StartOfMemoryRange(8) then
            # MINIDUMP_LOCATION_DESCRIPTOR { DataSize(4), Rva(4) }.
            start, msize, rva2 = struct.unpack_from("<QII", data, rva + 4 + 16 * i)
            ranges.append((start, msize, rva2))
    ranges.sort()
    print("\n# memory captured: %d ranges, %d bytes"
          % (len(ranges), sum(r[1] for r in ranges)))
    for start, msize, _ in ranges:
        print("  range 0x%016X +0x%-6X" % (start, msize))

    def read_at(addr, length):
        for start, msize, rva2 in ranges:
            if start <= addr and addr + length <= start + msize:
                return data[rva2 + (addr - start):rva2 + (addr - start) + length]
        return None

    # ---- code bytes around rip -------------------------------------------
    if rip is not None:
        hit = [r for r in ranges if r[0] <= rip < r[0] + r[1]]
        if hit:
            start, msize, _ = hit[0]
            lo = max(0, rip - start - 0x100)
            hi = min(msize, rip - start + 0x100)
            print("\n# captured range holding rip: 0x%016X +0x%X (rip at +0x%X)"
                  % (start, msize, rip - start))
            print("# bytes 0x%X..0x%X of that range, rip marked" % (lo, hi))
            for off in range(lo, hi, 16):
                row = read_at(start + off, min(16, hi - off))
                mark = ""
                if off <= rip - start < off + 16:
                    mark = "   <-- rip"
                print("  0x%016X  %s%s" % (start + off,
                                           " ".join("%02X" % b for b in row), mark))
        else:
            print("\n# code bytes at rip: the page holding rip was not captured")

    # ---- captured pages compared with the same module on disk --------------
    for pepath, _rvas in pe_files:
        pdata = open(pepath, "rb").read()
        phdr = pe_export.parse(pdata)
        pname = pepath.replace("\\", "/").split("/")[-1]
        print("\n# captured pages compared with the file %s" % pname)
        print("  file size %d  sha256 %s" % (len(pdata), hashlib.sha256(pdata).hexdigest()))
        print("  file PE TimeDateStamp 0x%08X  SizeOfImage 0x%X  CheckSum 0x%08X"
              % (phdr["stamp"], phdr["size_of_image"], phdr["checksum"]))
        for r in pe_export.debug_records(pdata, phdr):
            if "guid" in r:
                print("  file build identity %s age %u  pdb %s" % (r["guid"], r["age"], r["pdb"]))
        match = [m for m in mods
                 if m["name"].replace("\\", "/").split("/")[-1].lower() == pname.lower()]
        if not match:
            print("  (no module named %s in the dump's module list)" % pname)
            continue
        m = match[0]
        print("  dump module base 0x%012X  size of image 0x%X  TimeDateStamp 0x%08X"
              % (m["base"], m["size"], m["stamp"]))
        print("  dump module CodeView (%d B) %s" % (m["cvsize"], m["cv"]))
        same = differ = missing = 0
        for start, msize, _ in ranges:
            if not (m["base"] <= start and start + msize <= m["base"] + m["size"]):
                continue
            rva = start - m["base"]
            foff, sec = pe_export.rva_to_off(pdata, phdr, rva)
            if foff is None or foff + msize > len(pdata):
                print("  page 0x%016X +0x%-6X rva 0x%-8X no file bytes behind it" % (start, msize, rva))
                missing += 1
                continue
            a = read_at(start, msize)
            b = pdata[foff:foff + msize]
            if a == b:
                same += 1
                tag = "IDENTICAL"
                at = ""
            else:
                differ += 1
                at = 0
                while at < msize and a[at] == b[at]:
                    at += 1
                tag = "DIFFERS"
                at = "  first difference at +%d" % at
            star = "   <-- holds rip" if m["base"] <= rip < start + msize else ""
            print("  page 0x%016X +0x%-6X rva 0x%-8X %-7s file offset 0x%-8X section %-8s%s%s"
                  % (start, msize, rva, tag, foff, sec, at, star))
        print("  totals: %d identical, %d differ, %d without file bytes"
              % (same, differ, missing))

    # ---- requested offsets: dump bytes vs the same file on disk -----------
    for pname, rvas in pe_files:
        pepath = pname
        pdata = open(pepath, "rb").read()
        phdr = pe_export.parse(pdata)
        base_name = pepath.replace("\\", "/").split("/")[-1]
        print("\n# requested offsets in the file %s" % base_name)
        print("  file size %d  sha256 %s  PE TimeDateStamp 0x%08X  SizeOfImage 0x%X  CheckSum 0x%08X"
              % (len(pdata), hashlib.sha256(pdata).hexdigest(), phdr["stamp"],
                 phdr["size_of_image"], phdr["checksum"]))
        for r in pe_export.debug_records(pdata, phdr):
            if "guid" in r:
                print("  file build identity %s age %u  pdb %s"
                      % (r["guid"], r["age"], r["pdb"]))
        match = [m for m in mods
                 if m["name"].replace("\\", "/").split("/")[-1].lower() == base_name.lower()]
        m = match[0] if match else None
        if m:
            print("  dump module base 0x%012X  SizeOfImage 0x%X  TimeDateStamp 0x%08X"
                  % (m["base"], m["size"], m["stamp"]))
            print("  dump module CodeView (%d B) %s" % (m["cvsize"], m["cv"]))
        else:
            print("  (the module is not in the dump's loaded-module list)")
        exps = pe_export.exports(pdata, phdr)
        span_lo, span_hi = 0x20, 0x30
        for rva in rvas:
            foff, sec = pe_export.rva_to_off(pdata, phdr, rva)
            lo, hi = rva - span_lo, rva + span_hi
            fb = None
            if foff is not None and (foff - span_lo) >= 0 and (foff + span_hi) <= len(pdata):
                fb = pdata[foff - span_lo:foff + span_hi]
            db = read_at(m["base"] + lo, span_lo + span_hi) if m else None
            print("  RVA 0x%X  file offset %s  section %s  captured in the dump: %s"
                  % (rva, ("0x%X" % foff) if foff is not None else "unmapped",
                     sec or "-", "yes" if db else "no"))
            if fb:
                print("    bytes from the file, module +0x%X .. +0x%X" % (lo, hi))
                for q in range(0, len(fb), 16):
                    at = lo + q
                    mark = "   <-- the offset asked for" if at <= rva < at + 16 else ""
                    print("      +0x%-8X %s%s" % (at, " ".join("%02X" % b for b in fb[q:q + 16]), mark))
            else:
                print("    (the section holding it has no bytes in the file at that RVA)")
            if db:
                print("    bytes from the dump, module +0x%X .. +0x%X" % (lo, hi))
                for q in range(0, len(db), 16):
                    at = lo + q
                    mark = "   <-- the offset asked for" if at <= rva < at + 16 else ""
                    print("      +0x%-8X %s%s" % (at, " ".join("%02X" % b for b in db[q:q + 16]), mark))
            if fb and db:
                print("    dump window vs file window: %s"
                      % ("IDENTICAL" if fb == db else "DIFFERS"))
            if exps:
                named = [e for e in exps if e["rva"]]
                below = [e for e in named if e["rva"] <= rva]
                above = [e for e in named if e["rva"] > rva]
                print("    named exports in this file: %d, RVA range 0x%X..0x%X"
                      % (len(named), named[0]["rva"], named[-1]["rva"]))
                if below:
                    e = max(below, key=lambda x: x["rva"])
                    tag = e["name"] or ("ordinal %u (forwarded)" % e["ordinal"])
                    print("    nearest export entry at or below: %s  RVA 0x%X  ordinal %u"
                          "  (the query sits +0x%X above that entry)"
                          % (tag, e["rva"], e["ordinal"], rva - e["rva"]))
                if above:
                    n = min(above, key=lambda x: x["rva"])
                    print("    next export entry above: %s  RVA 0x%X  ordinal %u  -> 0x%X "
                          "is bounded by two named entries"
                          % (n["name"], n["rva"], n["ordinal"], rva))
                else:
                    print("    next export entry above: none. 0x%X is the highest-named "
                          "export in the file, so the entry named above does not bound "
                          "the query - the label is not an attribution."
                          % named[-1]["rva"])

    # ---- qwords read out of the captured memory ---------------------------
    if qwords:
        print("\n# qwords read out of the dump's captured memory")
        for addr in qwords:
            print("  address 0x%016X" % addr)
            blob = read_at(addr, 8)
            if blob is None:
                print("    not captured: no MemoryList range covers it")
                continue
            print("    little-endian qword 0x%016X"
                  % struct.unpack_from("<Q", blob, 0)[0])
            where = locate(addr)
            if where:
                print("    inside the mapping of %s" % where)
            for start, msize, _ in ranges:
                if start <= addr < start + msize:
                    print("    held by range 0x%016X +0x%X" % (start, msize))
                    lo = addr - (addr % 16)
                    window = read_at(lo, 32)
                    if window:
                        for q in range(0, len(window), 16):
                            mark = ("   <-- the address asked for"
                                    if lo + q <= addr < lo + q + 16 else "")
                            print("      0x%016X %s%s"
                                  % (lo + q, " ".join("%02X" % b for b in window[q:q + 16]), mark))
                    break

    # ---- MemoryInfoList ---------------------------------------------------
    if 16 in streams:
        dsize, rva = streams[16][0]
        hsize, entry = struct.unpack_from("<II", data, rva)
        count = u64(rva + 8)
        print("\n# MemoryInfoList: %d entries" % count)
        if rip is not None:
            for i in range(count):
                off = rva + hsize + entry * i
                base, alloc, msize = struct.unpack_from("<QQQ", data, off)
                state, protect, mtype = struct.unpack_from("<III", data, off + 32)
                if base <= rip < base + msize:
                    print("  rip page: base 0x%016X +0x%X  state %s  protect %s  type %s"
                          % (base, msize, MEM_STATE.get(state, hex(state)),
                             PROTECTION.get(protect, hex(protect)),
                             MEM_TYPE.get(mtype, hex(mtype))))

    # ---- thread list ------------------------------------------------------
    if 3 in streams:
        dsize, rva = streams[3][0]
        count = u32(rva)
        print("\n# ThreadList: %d threads (teb  stack  rip  rsp)" % count)
        for i in range(count):
            off = rva + 4 + 48 * i
            tid, susp = struct.unpack_from("<II", data, off)
            teb = u64(off + 16)
            st_base = u64(off + 24)
            # MINIDUMP_THREAD: ThreadId(0) SuspendCount(4) PreviousMode(8)
            # Teb(16) Stack.StartOfMemoryRange(24) Stack.Memory {Size,Rva}(32)
            # Thread.Context {Size,Rva}(40) -> 48-byte entries
            st_size, st_crva = struct.unpack_from("<II", data, off + 32)
            c_size, c_rva = struct.unpack_from("<II", data, off + 40)
            t_rip = u64(c_rva + 0xF8) if c_size else 0
            t_rsp = u64(c_rva + 0x98) if c_size else 0
            star = "  <-- faulting thread" if tid == fault_tid else ""
            print("  tid %-6d susp %d teb 0x%016X stack 0x%016X +0x%-7X rip 0x%016X (%s) rsp 0x%016X%s"
                  % (tid, susp, teb, st_base, st_size, t_rip,
                     locate(t_rip) or "?", t_rsp, star))

    # ---- stack scan of the faulting thread --------------------------------
    if rsp is not None:
        print("\n# stack scan from rsp of thread %d, qwords that land in a module"
              % fault_tid)
        addr, hits = rsp, 0
        while hits < 40 and addr < rsp + 0x2000:
            raw = read_at(addr, 8)
            if raw is None:
                print("  (captured stack window ends at 0x%016X)" % addr)
                break
            v = struct.unpack("<Q", raw)[0]
            tag = locate(v)
            if tag:
                print("  [rsp+0x%03X] 0x%016X  %s" % (addr - rsp, v, tag))
                hits += 1
            addr += 8
        if not hits:
            print("  (none)")


if __name__ == "__main__":
    argv, want, path, pe_files = sys.argv[1:], [], None, []
    qwords = []
    i = 0
    while i < len(argv):
        if argv[i] == "--module":
            i += 1
            while i < len(argv) and not argv[i].startswith("--"):
                want.append(argv[i])
                i += 1
            continue
        if argv[i] == "--pe":
            i += 1
            pe_files.append([argv[i], []])
            i += 1
            while i < len(argv) and not argv[i].startswith("--"):
                pe_files[-1][1].append(int(argv[i], 16))
                i += 1
            continue
        if argv[i] == "--qword":
            i += 1
            while i < len(argv) and not argv[i].startswith("--"):
                qwords.append(int(argv[i], 16))
                i += 1
            continue
        path = argv[i]
        i += 1
    if not path:
        sys.exit("usage: minidump_report.py <dump> [--module SUBSTR]... "
                 "[--pe FILE [RVA-HEX ...]]... [--qword ADDR ...]")
    main(path, want, [(p[0], sorted(p[1])) for p in pe_files], qwords)
