#!/usr/bin/env python3
"""Render every raster app icon from docs/logo.svg (stdlib only).

No args: Windows PNG/ICO icons + docs/logo.png (committed).
With a directory argument: only the macOS .iconset (used by build_app.sh).
"""
import math
import pathlib
import re
import struct
import sys
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
MARK_SCALE, STROKE, SUB = 0.90, 3.0, 4
BG, CYAN, WHITE = (0, 0, 0), (34, 211, 238), (255, 255, 255)
BORDER_ALPHA = 0.14


def flatten(d, steps=48):
    """Absolute M/L/Q/C/A(circular)/Z path -> list of closed polygons."""
    tok = re.findall(r"[MLQCAZ]|-?\d*\.?\d+", d)
    polys, poly, i, cmd = [], [], 0, None

    def take(n):
        nonlocal i
        v = [float(t) for t in tok[i:i + n]]
        i += n
        return v

    while i < len(tok):
        if tok[i] in "MLQCAZ":
            cmd = tok[i]
            i += 1
        if cmd == "Z":
            polys.append(poly)
            poly = []
            continue
        if cmd in "ML":
            poly.append(tuple(take(2)))
            continue
        p0 = poly[-1]
        ts = [k / steps for k in range(1, steps + 1)]
        if cmd == "Q":
            a, b, x, y = take(4)
            poly += [tuple((1 - t) ** 2 * p0[j] + 2 * (1 - t) * t * (a, b)[j] + t * t * (x, y)[j]
                           for j in (0, 1)) for t in ts]
        elif cmd == "C":
            a, b, c, e, x, y = take(6)
            poly += [tuple((1 - t) ** 3 * p0[j] + 3 * (1 - t) ** 2 * t * (a, b)[j]
                           + 3 * (1 - t) * t * t * (c, e)[j] + t ** 3 * (x, y)[j]
                           for j in (0, 1)) for t in ts]
        else:  # A
            r, _, _, large, sweep, x, y = take(7)
            dx, dy = (p0[0] - x) / 2, (p0[1] - y) / 2
            h = dx * dx + dy * dy
            r = max(r, math.sqrt(h))
            k = math.sqrt(max(0.0, r * r / h - 1)) * (1 if large != sweep else -1)
            cx, cy = (p0[0] + x) / 2 + k * dy, (p0[1] + y) / 2 - k * dx
            a0 = math.atan2(p0[1] - cy, p0[0] - cx)
            da = (math.atan2(y - cy, x - cx) - a0) % (2 * math.pi)
            if not sweep:
                da -= 2 * math.pi
            poly += [(cx + r * math.cos(a0 + da * t), cy + r * math.sin(a0 + da * t)) for t in ts]
    if poly:
        polys.append(poly)
    return polys


def fill_spans(polys, y):
    """Even-odd horizontal intervals of the polygons at height y."""
    xs = []
    for p in polys:
        for (x0, y0), (x1, y1) in zip(p, p[1:] + p[:1]):
            if (y0 <= y < y1) or (y1 <= y < y0):
                xs.append(x0 + (y - y0) * (x1 - x0) / (y1 - y0))
    xs.sort()
    return list(zip(xs[::2], xs[1::2]))


def stroke_spans(polys, y, hw):
    """Intervals covered by a round-joined stroke of half width hw at height y."""
    out = []
    for p in polys:
        for (x0, y0), (x1, y1) in zip(p, p[1:] + p[:1]):
            if y < min(y0, y1) - hw or y > max(y0, y1) + hw:
                continue
            ends = []
            for cx, cy in ((x0, y0), (x1, y1)):
                q = hw * hw - (y - cy) ** 2
                if q >= 0:
                    ends += [cx - math.sqrt(q), cx + math.sqrt(q)]
            dx, dy = x1 - x0, y1 - y0
            ln = math.hypot(dx, dy)
            if ln:
                nx, ny = -dy / ln * hw, dx / ln * hw
                quad = [(x0 + nx, y0 + ny), (x1 + nx, y1 + ny), (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)]
                for a, b in fill_spans([quad], y):
                    ends += [a, b]
            if ends:
                out.append((min(ends), max(ends)))
    return out


def coverage(size, spans_at):
    cov = [[0.0] * size for _ in range(size)]
    for row in range(size):
        line = cov[row]
        for s in range(SUB):
            merged = []
            for a, b in sorted(spans_at(row + (s + 0.5) / SUB)):
                if merged and a <= merged[-1][1]:
                    merged[-1][1] = max(merged[-1][1], b)
                else:
                    merged.append([a, b])
            for a, b in merged:
                a, b = max(a, 0.0), min(b, float(size))
                for x in range(int(a), math.ceil(b)):
                    line[x] += (min(b, x + 1) - max(a, x)) / SUB
    return cov


def rounded_rect(lo, hi, r):
    a, b = lo + r, hi - r
    return flatten(f"M{a} {lo} L{b} {lo} A{r} {r} 0 0 1 {hi} {a} L{hi} {b} A{r} {r} 0 0 1 {b} {hi} "
                   f"L{a} {hi} A{r} {r} 0 0 1 {lo} {b} L{lo} {a} A{r} {r} 0 0 1 {a} {lo} Z")


def render(size, margin):
    """RGBA PNG bytes; margin = transparent border as a fraction of the canvas."""
    svg = (ROOT / "docs" / "logo.svg").read_text(encoding="utf-8")
    paths = [flatten(d) for d in re.findall(r'\sd="([^"]+)"', svg)]
    tile = size * (1 - 2 * margin)
    off = size * margin

    def place(polys, scale=1.0):
        return [[tuple(off + (50 + (v - 50) * scale) * tile / 100 for v in pt) for pt in p] for p in polys]

    edge = max(1.0, tile * 0.012)
    outer = place(rounded_rect(0, 100, 22.5))
    w = edge * 100 / tile
    inner = place(rounded_rect(w, 100 - w, 22.5 - w))
    body, stars = place(paths[0], MARK_SCALE), place([p for s in paths[1:] for p in s], MARK_SCALE)
    hw = STROKE / 2 * MARK_SCALE * tile / 100

    bg = coverage(size, lambda y: fill_spans(outer, y))
    core = coverage(size, lambda y: fill_spans(inner, y))
    mark = coverage(size, lambda y: fill_spans(body, y) + fill_spans(stars, y) + stroke_spans(body, y, hw))

    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for x in range(size):
            alpha = min(1.0, bg[y][x])
            ring = max(0.0, alpha - core[y][x]) * BORDER_ALPHA
            m = min(1.0, mark[y][x])
            for j in range(3):
                c = BG[j] + (WHITE[j] - BG[j]) * ring
                raw.append(round(c + (CYAN[j] - c) * m))
            raw.append(round(alpha * 255))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))


def build_ico(sizes, out_path):
    blobs = [(s, render(s, 0.02)) for s in sizes]
    offset = 6 + 16 * len(blobs)
    head = struct.pack("<HHH", 0, 1, len(blobs))
    for size, blob in blobs:
        head += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(blob), offset)
        offset += len(blob)
    out_path.write_bytes(head + b"".join(b for _, b in blobs))


def main():
    if len(sys.argv) > 1:  # macOS iconset
        out = pathlib.Path(sys.argv[1])
        out.mkdir(parents=True, exist_ok=True)
        for pt in (16, 32, 128, 256, 512):
            (out / f"icon_{pt}x{pt}.png").write_bytes(render(pt, 0.08))
            (out / f"icon_{pt}x{pt}@2x.png").write_bytes(render(pt * 2, 0.08))
        return
    icons = ROOT / "windows" / "src-tauri" / "icons"
    for name, size in (("32x32.png", 32), ("128x128.png", 128), ("128x128@2x.png", 256), ("icon.png", 512)):
        (icons / name).write_bytes(render(size, 0.02))
    # Tauri takes the first ICO entry as the window/tray icon, so 32px goes first.
    build_ico((32, 16, 24, 48, 64, 256), icons / "icon.ico")
    (ROOT / "docs" / "logo.png").write_bytes(render(512, 0.02))


if __name__ == "__main__":
    main()
