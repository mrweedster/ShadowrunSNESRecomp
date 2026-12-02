#!/usr/bin/env python3
"""What the captured stack region of a minidump names - and what it cannot decide.

    python3 -B tests/winprobe/minidump_stack_scan.py DUMP [DUMP...] --pe FILE [--pe FILE]...
                                            [--cap BYTES] [--show-words N] [--agg-limit N]

This is not a stack walk.  Nothing here claims a call chain.  It reads the bytes a
dump captured between rsp and the end of the captured range that contains rsp, and
reports which of those bytes are addresses falling inside a module the dump's own
module list names.  A return address a caller pushed is one kind of such address; a
pointer to a structure, a jump target a frame saved, or a value the faulting
routine computed are others.  For a module this tool has a file for, that file's
own section table says whether an address lands in executable code or in data, so
the split between "the window names code" and "the window names data" comes out of
module bytes rather than out of a guess.  For a module with no file here, the tool
says so and leaves the word unclassified instead of assuming.

What the output can support is a statement of reach: for a given fault site, does
the captured window name any module's code at all, and how far above rsp the
nearest such word sits.  Where a window names no code at all, nothing beyond the
faulting module can be attributed from that capture, and saying so is the result.

For an x64 image the module also states, in its own exception metadata (.pdata),
the beginning and end of every function in it.  The report names that range for a
code word when it has the file, so "this word lies so many bytes into a function
spanning these two image addresses" is a fact about the image rather than an
inference about the crash.  It is still not a call chain: it does not say the word
was pushed by a call, and nothing here decodes an instruction.

At the end the tool aggregates across the dumps of the run: which module-relative
offsets the captured windows name, and in how many dumps.  An offset named by every
dump in the run is the same address named by every capture, which is a different
kind of fact from a chain and is reported as one.

Streams decoded: ModuleList, Exception (with the CONTEXT it points at), ThreadList
(counted only - its stack fields are never read), Memory64List / MemoryList.  PE
files are parsed once for the whole run, so a batch of dumps costs one parse per
module.  Every digest printed is recomputed from the bytes read.  Stdlib only, no
wall clock, no network: the same inputs always give the same report, which is what
lets tests/winprobe/witness_framework_sources.sh diff this against the copy
committed under evidence/artifacts/.
"""

import bisect
import hashlib
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import pe_export  # noqa: E402

STREAM_MEMORYLIST, STREAM_EXCEPTION, STREAM_MEMORY64LIST = 5, 6, 9
# CONTEXT_AMD64: general registers are 16 qwords from +0x78 in the order
# rax rcx rdx rbx rsp rbp rsi rdi r8..r15, and Rip is the qword at +0xF8.
REG_ORDER = ["rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi",
             "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15"]
REG_RIP = 0xF8


def base_of(path):
    return path.replace("\\", "/").split("/")[-1]


def sections(data):
    """Section headers straight out of the file.  A module's own section table is
    the only thing that can say whether an address found in a stack window lands
    in executable code, so nothing below guesses a range from a file size."""
    pe_off = struct.unpack_from("<I", data, 0x3C)[0]
    nsec = struct.unpack_from("<H", data, pe_off + 6)[0]
    sizeopt = struct.unpack_from("<H", data, pe_off + 20)[0]
    tab = pe_off + 24 + sizeopt
    out = []
    for k in range(nsec):
        off = tab + 40 * k
        name = data[off:off + 8].rstrip(b"\0").decode("ascii", "replace")
        vsize, va, rawsize = struct.unpack_from("<III", data, off + 8)
        chars = struct.unpack_from("<I", data, off + 36)[0]
        out.append({"name": name, "va": va, "size": max(vsize, rawsize),
                    "executable": bool(chars & 0x20000000)})
    return out


def rva_to_offset(hdr, rva):
    """File offset of an RVA, straight from the section headers pe_export parsed."""
    for _name, vaddr, vsize, rawptr, rawsize in hdr["sections"]:
        if vaddr <= rva < vaddr + max(vsize, rawsize):
            off = rawptr + (rva - vaddr)
            return off if rawptr else None
    return None


def functions(data, hdr):
    """Every function code range the module itself states, from its exception
    metadata (.pdata for an x64 image, data directory 3).  Each entry is a
    RUNTIME_FUNCTION: BeginAddress, EndAddress, UnwindInfoAddress.  This is the
    image's own record of where its functions begin and end, so it can say that a
    word found in a stack window falls inside one named range - which is not the
    same as saying the word is that function's caller, let alone a return address,
    and the report below does not say it."""
    erva, esize = hdr["ddirs"][3]
    off = rva_to_offset(hdr, erva) if erva else None
    out = []
    if off is not None:
        for k in range(esize // 12):
            begin, end, _unwind = struct.unpack_from("<III", data, off + 12 * k)
            if end > begin:
                out.append((begin, end))
    out.sort()
    return out


def load_pe(path):
    data = open(path, "rb").read()
    hdr = pe_export.parse(data)
    exps = pe_export.exports(data, hdr)
    exps = [(e["rva"], e["name"]) for e in exps if e["name"]]
    exps.sort()
    funcs = functions(data, hdr)
    return {
        "name": base_of(path).lower(),
        "sha256": hashlib.sha256(data).hexdigest(),
        "size": len(data),
        "size_of_image": hdr["size_of_image"],
        "rvas": [e[0] for e in exps],
        "names": [e[1] for e in exps],
        "count": len(exps),
        "sections": sections(data),
        "funcs": funcs,
        "func_begins": [f[0] for f in funcs],
    }


def function_of(pe, rva):
    """The function range this module states contains rva, or None."""
    i = bisect.bisect_right(pe["func_begins"], rva) - 1
    if i < 0:
        return None
    begin, end = pe["funcs"][i]
    return (begin, end) if rva < end else None


def nearest(pe, rva):
    i = bisect.bisect_right(pe["rvas"], rva) - 1
    if i < 0:
        return None
    return pe["names"][i], pe["rvas"][i]


def stream_directory(data):
    _ver, nstreams, diroff, _c, _s, _t = struct.unpack_from("<6I", data, 4)
    streams = {}
    for i in range(nstreams):
        stype, dsize, rva = struct.unpack_from("<III", data, diroff + 12 * i)
        streams.setdefault(stype, []).append((dsize, rva))
    return streams


def main():
    dumps, pe_files, cap, show, agg_limit = [], [], None, 6, 40
    argv = sys.argv[1:]
    i = 0
    while i < len(argv):
        if argv[i] == "--pe":
            i += 1
            pe_files.append(argv[i])
        elif argv[i] == "--cap":
            i += 1
            cap = int(argv[i], 0)
        elif argv[i] == "--show-words":
            i += 1
            show = int(argv[i])
        elif argv[i] == "--agg-limit":
            i += 1
            agg_limit = int(argv[i])
        else:
            dumps.append(argv[i])
        i += 1
    if not dumps or not pe_files:
        sys.exit("usage: minidump_stack_scan.py DUMP [DUMP...] --pe FILE "
                 "[--pe FILE]... [--cap BYTES] [--show-words N] [--agg-limit N]")
    dumps.sort()
    pes = sorted((load_pe(p) for p in pe_files), key=lambda p: p["name"])
    by_name = {p["name"]: p for p in pes}

    print("# stack window scan of minidumps")
    print("pe_files_supplied: %d" % len(pes))
    for pe in pes:
        print("  %-22s %d B  %s  SizeOfImage 0x%X  exports %d  sections %s"
              % (pe["name"], pe["size"], pe["sha256"], pe["size_of_image"],
                 pe["count"], ",".join(s["name"] for s in pe["sections"])))
        print("  %-22s stated function ranges from its exception metadata: %d"
              % ("", len(pe["funcs"])))
    print("dumps_in_scope: %d" % len(dumps))
    # Cross-dump aggregate: which module-relative offsets a word in the captured
    # window names, and in how many of this run's dumps.  A repeated offset is not
    # a call chain; it is the same address named by several captures, which is what
    # makes it worth naming.
    agg = {}

    for path in dumps:
        data = open(path, "rb").read()
        streams = stream_directory(data)
        tag = base_of(os.path.dirname(path))
        print()
        print("scan_dump: %s" % tag)
        print("scan_file: %s" % base_of(path))
        print("scan_sha256: %s" % hashlib.sha256(data).hexdigest())
        print("scan_size: %d B" % len(data))

        # ---- ModuleList ----
        mods = []
        if 4 in streams:
            _ds, rva = streams[4][0]
            count = struct.unpack_from("<I", data, rva)[0]
            for k in range(count):
                off = rva + 4 + 108 * k
                mb, msz = struct.unpack_from("<QI", data, off)
                nrva = struct.unpack_from("<I", data, off + 20)[0]
                name = ""
                if 0 < nrva < len(data) - 4:
                    slen = struct.unpack_from("<I", data, nrva)[0]
                    if 0 < slen <= 4096 and slen % 2 == 0:
                        name = data[nrva + 4:nrva + 4 + slen].decode(
                            "utf-16-le", "replace")
                mods.append({"base": mb, "size": msz, "name": name})

        def locate(addr):
            for m in mods:
                if m["base"] <= addr < m["base"] + m["size"]:
                    return m
            return None

        def classify(addr):
            """(module, section_name, executable, file_here) for one qword value."""
            m = locate(addr)
            if m is None:
                return None
            key = base_of(m["name"]).lower()
            pe = by_name.get(key)
            rva = addr - m["base"]
            if pe is None:
                return m, None, None, False
            for s in pe["sections"]:
                if s["va"] <= rva < s["va"] + s["size"]:
                    return m, s["name"], s["executable"], True
            return m, "(past every section header)", False, True

        def label(addr):
            c = classify(addr)
            if c is None:
                return None
            m, sect, exe, have = c
            rva = addr - m["base"]
            out = "%s + 0x%X" % (base_of(m["name"]), rva)
            if have:
                out += "  section %s%s" % (sect, "" if exe else " (not executable)")
            else:
                out += "  no file for this module in this run"
            pe = by_name.get(base_of(m["name"]).lower())
            if pe:
                fn = function_of(pe, rva)
                if fn:
                    out += "  in this image's stated function 0x%X-0x%X" % fn
                n = nearest(pe, rva)
                if n:
                    out += "  export %s + 0x%X" % (n[0], rva - n[1])
            return out

        print("scan_modules_in_list: %d" % len(mods))
        named = [m for m in mods if base_of(m["name"]).lower() in by_name]
        for m in sorted(named, key=lambda x: base_of(x["name"]).lower()):
            pe = by_name[base_of(m["name"]).lower()]
            print("  module %s  dump base 0x%012X  size of image 0x%X  file SizeOfImage 0x%X"
                  % (base_of(m["name"]), m["base"], m["size"], pe["size_of_image"]))

        # ---- Exception, and the CONTEXT it names ----
        ctx_rva = None
        if STREAM_EXCEPTION in streams:
            _ds, rva = streams[STREAM_EXCEPTION][0]
            tid = struct.unpack_from("<I", data, rva)[0]
            exc = rva + 8
            code, flags = struct.unpack_from("<II", data, exc)
            chain, xaddr, nparams = struct.unpack_from("<QQI", data, exc + 8)
            ctx_size, ctx_rva = struct.unpack_from("<II", data, rva + 160)
            print("scan_exception_thread: %d" % tid)
            print("scan_exception_code: 0x%08X  flags 0x%08X" % (code, flags))
            print("scan_exception_address: 0x%016X  %s"
                  % (xaddr, label(xaddr) or "(inside no listed module)"))
            print("scan_exception_chained_record: 0x%016X" % chain)
            params = []
            for k in range(min(nparams, 4)):
                params.append("0x%016X" % struct.unpack_from(
                    "<Q", data, exc + 32 + 8 * k)[0])
            print("scan_exception_parameters: %d  %s" % (nparams, " ".join(params)))
            print("scan_context: size %d" % ctx_size)
        if STREAM_MEMORYLIST in streams or STREAM_MEMORY64LIST in streams:
            pass
        if 3 in streams:
            _ds, rva = streams[3][0]
            print("scan_threads_in_list: %d (counted only; its stack fields are not read)"
                  % struct.unpack_from("<I", data, rva)[0])
        if ctx_rva is None:
            print("scan_context: none - this dump carries no thread context")
            continue

        rip = struct.unpack_from("<Q", data, ctx_rva + REG_RIP)[0]
        rsp = struct.unpack_from("<Q", data, ctx_rva + 0x98)[0]
        rip_label = label(rip)
        print("scan_rip: %s" % (rip_label if rip_label
                                else "0x%016X (inside no listed module)" % rip))
        print("scan_rsp: 0x%016X" % rsp)
        named_regs = []
        for k, nm in enumerate(REG_ORDER):
            v = struct.unpack_from("<Q", data, ctx_rva + 0x78 + 8 * k)[0]
            lab = label(v)
            if lab:
                named_regs.append("%s -> %s" % (nm, lab))
        print("scan_registers_naming_a_listed_module: %d of %d" % (len(named_regs), len(REG_ORDER)))
        for line in named_regs:
            print("  %s" % line)

        # ---- the captured range that contains rsp ----
        ranges = []
        if STREAM_MEMORY64LIST in streams:
            _ds, rva = streams[STREAM_MEMORY64LIST][0]
            data_rva, count = struct.unpack_from("<QQ", data, rva)
            cursor = data_rva
            for k in range(count):
                start, msz = struct.unpack_from("<QQ", data, rva + 16 + 24 * k)
                ranges.append((start, msz, cursor))
                cursor += msz
        if STREAM_MEMORYLIST in streams:
            _ds, rva = streams[STREAM_MEMORYLIST][0]
            count = struct.unpack_from("<I", data, rva)[0]
            for k in range(count):
                start, msz, rva2 = struct.unpack_from("<QII", data, rva + 4 + 16 * k)
                ranges.append((start, msz, rva2))
        ranges.sort()
        print("scan_captured_ranges: %d  bytes %d" % (len(ranges), sum(r[1] for r in ranges)))
        containing = [r for r in ranges if r[0] <= rsp < r[0] + r[1]]
        print("scan_ranges_containing_rsp: %d" % len(containing))
        for start, msz, _r in containing:
            print("  base 0x%016X  size 0x%X" % (start, msz))
        if not containing:
            print("scan_window: rsp is inside no captured range - nothing to read")
            continue
        # A dump can capture the same stack twice at different lengths.  Scanning
        # both would count the same bytes twice, so the scan reads the largest
        # capture that contains rsp and says how many it is not reading.
        if len(containing) > 1:
            print("scan_note: reading the largest of %d overlapping captures"
                  % len(containing))
        start, msz, drva = max(containing, key=lambda r: r[1])
        end = min(start + msz, rsp + cap) if cap else start + msz
        blob = data[drva + (rsp - start): drva + (end - start)]
        print("scan_window: rsp 0x%016X to 0x%016X  bytes %d" % (rsp, end, len(blob)))

        code, dataw, outside, nofile = [], [], [], []
        words = 0
        for off in range(0, len(blob) - 7, 8):
            words += 1
            v = struct.unpack_from("<Q", blob, off)[0]
            c = classify(v)
            if c is None:
                continue
            m = c[0]
            pe = by_name.get(base_of(m["name"]).lower())
            rva = v - m["base"]
            fn = function_of(pe, rva) if pe else None
            entry = (rsp + off, v, label(v), base_of(m["name"]), c[1], rva, fn)
            if not c[3]:
                nofile.append(entry)
            elif c[1] == "(past every section header)":
                outside.append(entry)
            elif c[2]:
                code.append(entry)
            else:
                dataw.append(entry)
        print("scan_words: %d" % words)
        print("scan_code_words: %d" % len(code))
        print("scan_data_words: %d" % len(dataw))
        print("scan_words_past_every_section_header: %d" % len(outside))
        print("scan_words_in_modules_with_no_file_here: %d" % len(nofile))
        print("scan_first_code_word_above_rsp: %s"
              % ("(none in this window)" if not code else "rsp+0x%X" % (code[0][0] - rsp)))
        counts = {}
        for e in code:
            key = "%s | %s" % (e[3], e[4])
            counts[key] = counts.get(key, 0) + 1
        print("scan_code_word_sections: %d" % len(counts))
        for k in sorted(counts, key=lambda x: (-counts[x], x)):
            print("  %-64s %d" % (k, counts[k]))
        fcounts = {}
        outside_functions = 0
        for e in code:
            if e[6]:
                key = "%s | function 0x%X-0x%X" % (e[3], e[6][0], e[6][1])
                fcounts[key] = fcounts.get(key, 0) + 1
            else:
                outside_functions += 1
        print("scan_code_word_function_ranges: %d  code words in no stated range: %d"
              % (len(fcounts), outside_functions))
        for k in sorted(fcounts, key=lambda x: (-fcounts[x], x)):
            print("  %-64s %d" % (k, fcounts[k]))
        for e in code:
            key = (e[3].lower(), e[5])
            a = agg.setdefault(key, {"module": e[3], "rva": e[5], "section": e[4],
                                     "func": e[6], "words": 0, "dumps": set()})
            a["words"] += 1
            a["dumps"].add(tag)
        shown = code[:show]
        for e in shown:
            print("  [rsp+0x%03X] 0x%016X  %s" % (e[0] - rsp, e[1], e[2]))
        if not code:
            print("  no word in this window is an address inside any module's "
                  "executable section")

    # ---- the aggregate over this run's dumps ----
    print()
    print("# offsets named by the captured windows of this run's dumps")
    print("aggregate_dumps: %d" % len(dumps))
    print("aggregate_code_words: %d" % sum(a["words"] for a in agg.values()))
    in_all = sorted((k for k, a in agg.items() if len(a["dumps"]) == len(dumps)),
                    key=lambda k: (k[0], k[1]))
    print("aggregate_offsets_named_by_every_dump: %d of %d distinct offsets"
          % (len(in_all), len(agg)))
    for k in in_all:
        a = agg[k]
        fn = ("  function 0x%X-0x%X" % a["func"]) if a["func"] else ""
        print("  %-24s + 0x%-9X  dumps %d  words %d  section %s%s"
              % (a["module"], a["rva"], len(a["dumps"]), a["words"], a["section"], fn))
    multi = sorted((a for a in agg.values() if 1 < len(a["dumps"]) < len(dumps)),
                   key=lambda a: (-len(a["dumps"]), a["module"].lower(), a["rva"]))
    print("aggregate_offsets_named_by_2_to_n-1_dumps: %d  (showing %d)"
          % (len(multi), min(len(multi), agg_limit)))
    for a in multi[:agg_limit]:
        fn = ("  function 0x%X-0x%X" % a["func"]) if a["func"] else ""
        print("  %-24s + 0x%-9X  dumps %d  words %d  section %s%s"
              % (a["module"], a["rva"], len(a["dumps"]), a["words"], a["section"], fn))
    funcs = {}
    for a in agg.values():
        if a["func"]:
            key = "%s | 0x%X-0x%X" % (a["module"], a["func"][0], a["func"][1])
            entry = funcs.setdefault(key, {"words": 0, "dumps": set(), "offsets": set()})
            entry["words"] += a["words"]
            entry["dumps"].update(a["dumps"])
            entry["offsets"].add(a["rva"])
    print("aggregate_function_ranges_named_by_code_words: %d" % len(funcs))
    for k in sorted(funcs, key=lambda x: (-len(funcs[x]["dumps"]), x)):
        e = funcs[k]
        print("  %-52s dumps %d  words %d  distinct offsets %d"
              % (k, len(e["dumps"]), e["words"], len(e["offsets"])))


if __name__ == "__main__":
    main()
