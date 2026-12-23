#!/usr/bin/env python3
"""Inspect a TrueType font's coverage and glyph outlines, without fontTools.

Written for the user's HuruPixel pixel face, whose build script needs
`uv run --with fonttools` while a font edit still has to be checked for coverage,
for outline regressions, and for what a glyph actually draws.

  inspect-ttf.py FONT.ttf                          summary: tables, upem, glyph/codepoint counts
  inspect-ttf.py FONT.ttf --chars "A°%—…"          per char: glyph id, contours, bbox
  inspect-ttf.py FONT.ttf --list                   every mapped codepoint, as hex ranges
  inspect-ttf.py --diff OLD.ttf NEW.ttf            added / lost / changed outlines
  inspect-ttf.py FONT.ttf --png OUT.png "HURU—WX" 24 6     render (needs PIL)

--diff exits 1 when codepoints were LOST or an existing outline CHANGED, so it can
gate an install: a glyph addition must report only `added` and change nothing else.
Handles cmap format 4 (BMP) and format 12 (full repertoire).
"""
from __future__ import annotations

import struct
import sys


def _u16(d, o):
    return struct.unpack_from(">H", d, o)[0]


def _s16(d, o):
    return struct.unpack_from(">h", d, o)[0]


def _u32(d, o):
    return struct.unpack_from(">I", d, o)[0]


class TTF:
    def __init__(self, path):
        d = open(path, "rb").read()
        self.path, self.data = path, d
        self.tables = {}
        for i in range(_u16(d, 4)):
            o = 12 + i * 16
            self.tables[d[o:o + 4].decode("latin1")] = (_u32(d, o + 8), _u32(d, o + 12))
        ho = self.tables["head"][0]
        self.upem = _u16(d, ho + 18)
        self.ilf = _s16(d, ho + 50)
        self.nglyphs = _u16(d, self.tables["maxp"][0] + 4)
        lo = self.tables["loca"][0]
        if self.ilf == 0:
            self.loca = [2 * x for x in struct.unpack_from(f">{self.nglyphs + 1}H", d, lo)]
        else:
            self.loca = list(struct.unpack_from(f">{self.nglyphs + 1}I", d, lo))
        self.cmap = self._read_cmap()

    def _read_cmap(self):
        d = self.data
        co = self.tables["cmap"][0]
        best = None
        for i in range(_u16(d, co + 2)):
            pid, eid, off = struct.unpack_from(">HHI", d, co + 4 + i * 8)
            if (pid, eid) not in ((3, 1), (0, 3), (3, 10), (0, 4)):
                continue
            fmt = _u16(d, co + off)
            if best is None or fmt == 12:      # prefer the full-repertoire table
                best, best_fmt = co + off, fmt
                if fmt == 12:
                    break
        if best is None:
            return {}
        out = {}
        if best_fmt == 4:
            segX2 = _u16(d, best + 6)
            seg = segX2 // 2
            e0 = best + 14
            s0 = e0 + segX2 + 2
            d0 = s0 + segX2
            r0 = d0 + segX2
            ends = struct.unpack_from(f">{seg}H", d, e0)
            starts = struct.unpack_from(f">{seg}H", d, s0)
            deltas = struct.unpack_from(f">{seg}h", d, d0)
            ranges = struct.unpack_from(f">{seg}H", d, r0)
            for i in range(seg):
                for c in range(starts[i], min(ends[i], 0xFFFF) + 1):
                    if ranges[i] == 0:
                        g = (c + deltas[i]) & 0xFFFF
                    else:
                        p = r0 + 2 * i + ranges[i] + 2 * (c - starts[i])
                        if p + 2 > len(d):
                            continue
                        g = _u16(d, p)
                        if g:
                            g = (g + deltas[i]) & 0xFFFF
                    if g:
                        out[c] = g
        elif best_fmt == 12:
            for i in range(_u32(d, best + 12)):
                s, e, g0 = struct.unpack_from(">III", d, best + 16 + i * 12)
                for k, c in enumerate(range(s, e + 1)):
                    out[c] = g0 + k
        return out

    def outline(self, cp):
        """(contours, xmin, ymin, xmax, ymax), or None when unmapped; an empty
        glyph answers (0,0,0,0,0) — `.notdef` and `space` are empty in this face."""
        g = self.cmap.get(cp)
        if g is None or g >= self.nglyphs:
            return None
        a, b = self.loca[g], self.loca[g + 1]
        if a == b:
            return (0, 0, 0, 0, 0)
        return struct.unpack_from(">hhhhh", self.data, self.tables["glyf"][0] + a)


def hex_ranges(cps):
    out, s, p = [], None, None
    for c in sorted(cps):
        if s is None:
            s = p = c
        elif c == p + 1:
            p = c
        else:
            out.append((s, p))
            s = p = c
    if s is not None:
        out.append((s, p))
    return " ".join(f"{a:x}" if a == b else f"{a:x}-{b:x}" for a, b in out)


def describe(f, cp):
    o = f.outline(cp)
    if o is None:
        return f"U+{cp:04X} {chr(cp)!r} ABSENT"
    nc, x0, y0, x1, y1 = o
    return (f"U+{cp:04X} {chr(cp)!r} gid={f.cmap[cp]} contours={nc} "
            f"bbox=({x0},{y0},{x1},{y1}) w={x1 - x0} h={y1 - y0}")


def render(f, text, size, scale, out):
    from PIL import Image, ImageDraw, ImageFont          # lazy: only --png needs PIL
    font = ImageFont.truetype(f.path, size)
    img = Image.new("L", (max(400, size * len(text) + 40), size * 2), 0)
    ImageDraw.Draw(img).text((10, 10), text, font=font, fill=255)
    box = img.getbbox()
    if not box:
        print(f"{text!r} draws NOTHING in this face", file=sys.stderr)
        return 1
    img = img.crop(box)
    img.resize((img.width * scale, img.height * scale), Image.NEAREST).save(out)
    print(f"wrote {out}  ({img.width * scale}x{img.height * scale}, {scale}x nearest)")
    return 0


def main(argv):
    if not argv:
        print(__doc__)
        return 2

    if argv[0] == "--diff":
        old, new = TTF(argv[1]), TTF(argv[2])
        added = sorted(set(new.cmap) - set(old.cmap))
        lost = sorted(set(old.cmap) - set(new.cmap))
        changed = [c for c in sorted(set(old.cmap) & set(new.cmap))
                   if old.outline(c) != new.outline(c)]
        print(f"{old.path}: {len(old.cmap)} codepoints, {old.nglyphs} glyphs")
        print(f"{new.path}: {len(new.cmap)} codepoints, {new.nglyphs} glyphs")
        print("added:  ", " ".join(f"U+{c:04X}" for c in added) or "none")
        print("lost:   ", " ".join(f"U+{c:04X}" for c in lost) or "none")
        print("changed:", " ".join(f"U+{c:04X}" for c in changed) or "none")
        for c in added:
            print(f"  + {describe(new, c)}")
        bad = bool(lost or changed)
        print("RESULT:", "REGRESSION - lost codepoints or altered outlines"
              if bad else "clean addition")
        return 1 if bad else 0

    f = TTF(argv[0])
    args = argv[1:]
    if "--list" in args:
        print(f"{len(f.cmap)} codepoints  ({f.nglyphs} glyphs, upem {f.upem})")
        print(hex_ranges(f.cmap))
    if "--chars" in args:
        print(f"{f.path}: upem={f.upem} glyphs={f.nglyphs} codepoints={len(f.cmap)}")
        for ch in args[args.index("--chars") + 1]:
            print("  " + describe(f, ord(ch)))
    if "--png" in args:
        i = args.index("--png")
        out, text = args[i + 1], args[i + 2]
        size = int(args[i + 3]) if len(args) > i + 3 else 24
        scale = int(args[i + 4]) if len(args) > i + 4 else 1
        return render(f, text, size, scale, out)
    if not any(a in ("--list", "--chars", "--png") for a in args):
        print(f"{f.path}: upem={f.upem} glyphs={f.nglyphs} codepoints={len(f.cmap)}")
        print("tables:", " ".join(sorted(f.tables)))
        print("charset:", hex_ranges(f.cmap))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
