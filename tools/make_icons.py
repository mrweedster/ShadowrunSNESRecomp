#!/usr/bin/env python3
"""Derive every distribution icon for Shadowrun from one committed master.

The window/icon machinery in this port is framework-owned (SDL creates the
window; SnesDesktopHostGame has no icon field), so an icon is a PACKAGING
concern, not a runtime one. This tool turns the single square master
`assets/shadowrun.jpg` into the three artifacts each package consumes:

  * macOS  -- assets/shadowrun.icns  copied into the .app, named by
              CFBundleIconFile (scripts/package_macos_bundle.sh).
  * Windows-- assets/shadowrun.ico   compiled into the .exe as a resource
              (assets/shadowrun.rc, wired in CMakeLists.txt on WIN32).
  * Linux  -- assets/shadowrun.png   staged beside the executable
              (snesrecomp_target_stage_dir) for a .desktop Icon= entry.

The three committed artifacts are the packaging inputs; a Windows or Linux
build never runs this tool. It is only re-run when the master art changes, and
that step needs macOS `sips` for resampling. The .ico and .icns containers are
then written by hand (stdlib only) from the sips resizes -- no iconutil, no
ImageMagick, no icoutils -- so the byte streams are reproducible.

The .ico pairs classic BMP-DIB entries (16/32/48, the Explorer/taskbar
guarantee) with a 256px PNG entry (Vista+). The .icns carries the modern
icon type set (ic07..ic14) under a 512px ceiling. Self-validation reparses
both containers: every .icns entry must be a real PNG at its type's edge,
every .ico entry must decode and match its planned kind. That is a
structural check, not a rendering claim -- whether macOS paints the icon is
proven by loading the .app.

Usage:
  python3 tools/make_icons.py
"""

from __future__ import annotations

import argparse
import pathlib
import struct
import subprocess
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "assets"
MASTER = ASSETS / "shadowrun.jpg"
REZ = ASSETS / "shadowrun.png"        # Linux runtime icon (staged beside exe)
ICO = ASSETS / "shadowrun.ico"        # Windows resource
ICNS = ASSETS / "shadowrun.icns"      # macOS bundle icon

# Linux runtime icon edge. 256 keeps the tarball lean while a .desktop Icon=
# at any sane size stays crisp; bump if a HiDPI launcher ever wants more.
LINUX_ICON_EDGE = 256

# One resize ladder feeds every format. 48 is the size .ico wants that the
# .icns ladder would otherwise skip. Top edge is 512, which is what the .icns
# ic10 (base) and ic14 (retina) entries need. ic15 (1024) is deliberately left
# out: it roughly triples the .icns for art that never renders larger than a
# Dock tile, and every Dock/Finder/Settings size is still covered at 512.
RESIZES = (16, 32, 48, 64, 128, 256, 512)

# .icns type -> (pixel edge, type name). The modern set macOS indexes, capped at
# the 512 ceiling; ic15 (1024) is intentionally absent (see RESIZES).
ICNS_TYPES = [
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 32),
    ("ic10", 512),
    ("ic11", 16),
    ("ic12", 32),
    ("ic13", 64),
    ("ic14", 512),
]

# .ico entries: size -> stored as PNG (Vista+ large) or classic BMP-DIB.
ICO_SIZES = [(16, False), (32, False), (48, False), (256, True)]


# ── PNG read / write (stdlib) ───────────────────────────────────────────────

def decode_png(data: bytes):
    """Return (width, height, rgba_bytes) for an 8-bit non-interlaced PNG."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit("not a PNG")
    pos = 8
    idat = bytearray()
    width = height = depth = color = None
    while pos < len(data):
        (ln,) = struct.unpack(">I", data[pos:pos + 4])
        ctype = data[pos + 4:pos + 8]
        cdata = data[pos + 8:pos + 8 + ln]
        if ctype == b"IHDR":
            width, height, depth, color, comp, filt, inter = struct.unpack(
                ">IIBBBBB", cdata)
            if depth != 8 or inter != 0 or comp != 0 or filt != 0:
                raise SystemExit("only 8-bit non-interlaced PNG supported "
                                 "(sips output qualifies)")
        elif ctype == b"IDAT":
            idat += cdata
        elif ctype == b"IEND":
            break
        pos += 12 + ln
    channels = {2: 3, 6: 4}[color]
    raw = zlib.decompress(bytes(idat))
    stride = width * channels
    out = bytearray(width * height * 4)
    prev = bytearray(stride)
    p = 0
    for y in range(height):
        f = raw[p]; p += 1
        line = bytearray(raw[p:p + stride]); p += stride
        if f == 0:
            pass
        elif f == 1:                       # Sub
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 0xFF
        elif f == 2:                       # Up
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif f == 3:                       # Average
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((a + prev[i]) >> 1)) & 0xFF
        elif f == 4:                       # Paeth
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b = prev[i]
                c = prev[i - channels] if i >= channels else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 0xFF
        else:
            raise SystemExit(f"bad PNG filter type {f}")
        base = y * width * 4
        if channels == 4:
            out[base:base + stride] = line
        else:                              # RGB -> RGBA
            for x in range(width):
                o = base + x * 4
                out[o:o + 3] = line[x * 3:x * 3 + 3]
                out[o + 3] = 0xFF
        prev = line
    return width, height, bytes(out)


def encode_png(width: int, height: int, rgba: bytes) -> bytes:
    stride = width * 4
    raw = bytearray()
    for y in range(height):
        raw.append(0)                      # filter: None
        raw += rgba[y * stride:(y + 1) * stride]
    comp = zlib.compress(bytes(raw), 9)

    def chunk(tag: bytes, body: bytes) -> bytes:
        return (struct.pack(">I", len(body)) + tag + body
                + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF))

    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", comp)
            + chunk(b"IEND", b""))


# ── .ico (classic BMP-DIB + PNG entries) ────────────────────────────────────

def bmp_dib_entry(rgba: bytes, size: int) -> bytes:
    """32bpp BGRA DIB, bottom-up, plus an all-opaque AND mask; height doubled."""
    rows = bytearray()
    for y in range(size - 1, -1, -1):
        rows += rgba[y * size * 4:(y + 1) * size * 4]
    mask_row = (size + 31) // 32 * 4
    mask = b"\x00" * (mask_row * size)    # 0 bits = use the colour channel
    hdr = struct.pack(
        "<IiiHHIIiiII",
        40, size, size * 2, 1, 32, 0, len(rows) + len(mask), 0, 0, 0, 0)
    return hdr + bytes(rows) + mask


def build_ico(png_by_size: dict[int, bytes]) -> bytes:
    entries = []
    for size, as_png in ICO_SIZES:
        if as_png:
            blob = png_by_size[size]
        else:
            w, h, rgba = decode_png(png_by_size[size])
            assert (w, h) == (size, size), (w, h, size)
            blob = bmp_dib_entry(rgba, size)
        entries.append((size, blob))
    count = len(entries)
    out = struct.pack("<HHH", 0, 1, count)
    offset = 6 + 16 * count
    directory = b""
    body = b""
    for size, blob in entries:
        dim = 0 if size >= 256 else size
        directory += struct.pack(
            "<BBBBHHII", dim, dim, 0, 0, 1, 32, len(blob), offset)
        body += blob
        offset += len(blob)
    return out + directory + body


# ── .icns ───────────────────────────────────────────────────────────────────

def build_icns(png_by_size: dict[int, bytes]) -> bytes:
    parts = []
    for typ, edge in ICNS_TYPES:
        body = png_by_size[edge]
        parts.append(typ.encode("ascii")
                     + struct.pack(">I", 8 + len(body)) + body)
    inner = b"".join(parts)
    return b"icns" + struct.pack(">I", 8 + len(inner)) + inner


def icns_entries(data: bytes) -> dict[str, bytes]:
    """Parse an .icns back into {type: png-body} for validation."""
    if data[:4] != b"icns":
        raise SystemExit("not an icns")
    out = {}
    pos = 8
    while pos + 8 <= len(data):
        typ = data[pos:pos + 4].decode("ascii", "replace")
        (total,) = struct.unpack(">I", data[pos + 4:pos + 8])
        out[typ] = data[pos + 8:pos + total]
        pos += total
    return out


# ── resample via sips ───────────────────────────────────────────────────────

def have(tool: str) -> bool:
    from shutil import which
    return which(tool) is not None


def sips_resize(src: pathlib.Path, size: int) -> bytes:
    """Resample the square master to size x size and return PNG bytes."""
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        dst = pathlib.Path(td) / "r.png"
        # --resampleHeightWidth H W forces an exact square. Two separate
        # --resampleWidth/--resampleHeight flags in one call make sips exit 13.
        subprocess.run(
            ["sips", "-s", "format", "png",
             "--resampleHeightWidth", str(size), str(size),
             str(src), "--out", str(dst)],
            check=True, capture_output=True, text=True)
        return dst.read_bytes()


def generate() -> None:
    if not MASTER.is_file():
        raise SystemExit(f"master not found: {MASTER}")
    if not have("sips"):
        raise SystemExit("regenerating icons needs `sips` (macOS). The "
                         "packaging scripts use the committed artifacts; "
                         "run this tool on a mac when the master art changes.")
    png_by_size = {size: sips_resize(MASTER, size) for size in RESIZES}

    REZ.write_bytes(png_by_size[LINUX_ICON_EDGE])
    ICO.write_bytes(build_ico(png_by_size))
    ICNS.write_bytes(build_icns(png_by_size))


# ── self-validation ─────────────────────────────────────────────────────────

def validate() -> int:
    problems = []

    # .icns: parse back; every entry a real PNG at its type's edge.
    entries = icns_entries(ICNS.read_bytes())
    expected = {typ for typ, _ in ICNS_TYPES}
    if set(entries) != expected:
        problems.append(f"icns types {sorted(entries)} != {sorted(expected)}")
    for typ, edge in ICNS_TYPES:
        body = entries.get(typ, b"")
        if body[:8] != b"\x89PNG\r\n\x1a\n":
            problems.append(f"icns {typ} body is not a PNG")
            continue
        w, h, _ = decode_png(body)
        if (w, h) != (edge, edge):
            problems.append(f"icns {typ} is {w}x{h}, expected {edge}x{edge}")

    # .ico: directory parses, sizes match plan, PNG/BMP kinds as planned.
    ico = ICO.read_bytes()
    r, t, cnt = struct.unpack("<HHH", ico[:6])
    if (r, t) != (0, 1):
        problems.append(f"ico header reserved/type = {r},{t} (want 0,1)")
    seen = []
    for i in range(cnt):
        e = ico[6 + 16 * i:6 + 16 * (i + 1)]
        w, h, _, _, planes, bpp, size, off = struct.unpack("<BBBBHHII", e)
        dim = 256 if w == 0 else w
        seen.append(dim)
        blob = ico[off:off + size]
        is_png = blob[:8] == b"\x89PNG\r\n\x1a\n"
        if dim == 256 and not is_png:
            problems.append("ico 256 entry is not a PNG")
        if dim != 256 and is_png:
            problems.append(f"ico {dim} entry unexpectedly PNG (want BMP-DIB)")
        if dim != 256:
            # BMP-DIB: header must decode to size x (2*size), 32bpp.
            hs, bw, bh, planes2, bpp2 = struct.unpack("<IiiHH", blob[:16])
            if hs != 40 or bw != dim or bh != dim * 2 or bpp2 != 32:
                problems.append(
                    f"ico {dim} DIB header {bw}x{bh} bpp{bpp2} (want "
                    f"{dim}x{dim * 2} bpp32)")
    if seen != [s for s, _ in ICO_SIZES]:
        problems.append(f"ico sizes {seen} != {[s for s, _ in ICO_SIZES]}")

    # Linux runtime png: decodes at its edge.
    w, h, _ = decode_png(REZ.read_bytes())
    if (w, h) != (LINUX_ICON_EDGE, LINUX_ICON_EDGE):
        problems.append(f"runtime png is {w}x{h}, expected "
                        f"{LINUX_ICON_EDGE}x{LINUX_ICON_EDGE}")

    if problems:
        raise SystemExit("ICON VALIDATION FAILED:\n  " + "\n  ".join(problems))
    print(f"validated: icns({len(entries)} types), ico({cnt} entries {seen}), "
          f"runtime png {w}x{h}")
    return cnt


def main(argv=None) -> int:
    argparse.ArgumentParser(description=__doc__.splitlines()[0]).parse_args(argv)
    generate()
    validate()
    for p in (REZ, ICO, ICNS):
        print(f"  {p.relative_to(ROOT)}  {p.stat().st_size} B")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
