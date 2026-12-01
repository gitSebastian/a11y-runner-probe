"""analyze.py <png> ... -- settings-blue: does .tint / SwitchToggleStyle(tint:) colour a .switch's ON track?

Standard library only (a small PNG reader below), so it runs on any python3 without Pillow.
Each PNG is one capture named <arm>-<phase>-<method>.png. The probe window's content is 700 x 120
points, seven 100-point cells (Probe.swift); the scale is the picture's width / 700 and anything
above the bottom 120 points is title bar (none in a cacheDisplay capture).

Per element it prints the commonest non-grey colour in the cell (for a switch: its ON track; the
knob and the background are grey) and a 3x3 average at a quarter of the way across the coloured
area's bounding box (the track's filled part, away from the knob on the right). Patches: their
centre. Verdicts use the commonest colour. Distances are Euclidean in the PNG's own RGB values;
all elements in one picture went through the same colour conversion, so comparisons within a
picture hold even when the capture is in the display's colour space rather than sRGB.
"""
import os
import struct
import sys
import zlib

CLOSE = 30.0  # at most this far: "the same colour"
FAR = 60.0    # at least this far: "a different colour"
CELLS = [("a", "switch default"), ("b", "switch .tint(brand)"), ("c", "SwitchToggleStyle(tint:)"),
         ("d", "patch #0071EB"), ("e", "patch Color.accentColor"), ("f", "patch controlAccentColor"),
         ("g", "switch OFF default")]
SWITCHES = {"a", "b", "c", "g"}


def read_png(path):
    """Returns (width, height, rows) with rows[y][x] = (r, g, b) in 0..255."""
    with open(path, "rb") as fh:
        data = fh.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    pos, idat, ihdr = 8, [], None
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            ihdr = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat.append(body)
        elif kind == b"IEND":
            break
    width, height, depth, ctype, _, _, interlace = ihdr
    channels = {0: 1, 2: 3, 4: 2, 6: 4}.get(ctype)
    if channels is None or depth not in (8, 16) or interlace:
        raise ValueError("unsupported PNG: colour type %d depth %d interlace %d" % (ctype, depth, interlace))
    bpp = channels * depth // 8
    stride = width * bpp
    raw = zlib.decompress(b"".join(idat))
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(height):
        ftype = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        if ftype == 1:
            for x in range(bpp, stride):
                line[x] = (line[x] + line[x - bpp]) & 255
        elif ftype == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 255
        elif ftype == 3:
            for x in range(stride):
                left = line[x - bpp] if x >= bpp else 0
                line[x] = (line[x] + ((left + prev[x]) >> 1)) & 255
        elif ftype == 4:
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pred) & 255
        prev = line
        step = depth // 8  # 16-bit: keep the high byte
        px = []
        for x in range(width):
            o = x * bpp
            if channels >= 3:
                px.append((line[o], line[o + step], line[o + 2 * step]))
            else:
                px.append((line[o], line[o], line[o]))
        rows.append(px)
    return width, height, rows


def is_grey(p, tol=12):
    return max(p) - min(p) <= tol


def hexc(p):
    return "#%02X%02X%02X" % p if p else "none"


def dist(p, q):
    if p is None or q is None:
        return None
    return sum((x - y) ** 2 for x, y in zip(p, q)) ** 0.5


def fmt(d):
    return "n/a" if d is None else "%.0f" % d


def measure(width, height, rows):
    s = width / 700.0
    bar = height - 120 * s
    out = {}
    for i, (key, _) in enumerate(CELLS):
        x0, x1 = int((i * 100 + 4) * s), int((i * 100 + 96) * s)
        y0, y1 = int(bar + 32 * s), int(bar + 118 * s)
        counts, xs, ys = {}, [], []
        for y in range(max(y0, 0), min(y1, height)):
            for x in range(max(x0, 0), min(x1, width)):
                p = rows[y][x]
                if not is_grey(p):
                    counts[p] = counts.get(p, 0) + 1
                    xs.append(x)
                    ys.append(y)
        mode = max(counts, key=counts.get) if counts else None
        share = counts[mode] / float(len(xs)) if counts else 0.0
        if key in SWITCHES:
            if xs:
                sx = min(xs) + (max(xs) - min(xs)) // 4
                sy = (min(ys) + max(ys)) // 2
            else:
                sx, sy = None, None
        else:
            sx, sy = int((i * 100 + 50) * s), int(bar + 75 * s)
        sample = None
        if sx is not None:
            pts = [rows[y][x] for y in range(sy - 1, sy + 2) for x in range(sx - 1, sx + 2)
                   if 0 <= y < height and 0 <= x < width]
            sample = tuple(int(round(sum(p[c] for p in pts) / len(pts))) for c in range(3))
        main = mode if key in SWITCHES else sample
        out[key] = {"main": main, "mode": mode, "share": share, "sample": sample, "n": len(xs)}
    return s, bar, out


def verdict(name, x, m):
    a, d = m["a"]["main"], m["d"]["main"]
    dxd, dxa, dad = dist(x, d), dist(x, a), dist(a, d)
    nums = "%s-d=%s %s-a=%s a-d=%s" % (name, fmt(dxd), name, fmt(dxa), fmt(dad))
    if x is None and a is None:
        return "NO-COLOUR (switches drawn grey, as in a non-key window) " + nums
    if x is None or a is None or d is None:
        return "UNCLEAR (an element has no colour) " + nums
    if dad < FAR:
        nearer = "d" if dxd < dxa else "a"
        return ("UNDECIDABLE (default switch is within %d of #0071EB under this accent; use the other arm;"
                " nearer %s) %s" % (FAR, nearer, nums))
    if dxd <= CLOSE and dxa >= FAR:
        return "TINT-APPLIES " + nums
    if dxa <= CLOSE:
        return "TINT-IGNORED " + nums
    return "UNCLEAR " + nums


def main():
    for path in sys.argv[1:]:
        name = os.path.basename(path)
        try:
            width, height, rows = read_png(path)
        except Exception as exc:  # report and go on
            print("== %s  UNREADABLE %s" % (name, exc))
            continue
        s, bar, m = measure(width, height, rows)
        print("== %s  %dx%d scale %.2f titlebar %.0f px" % (name, width, height, s, bar))
        for key, label in CELLS:
            e = m[key]
            print("  %s %-26s main %s  mode %s (%.0f%% of %d coloured px)  sample %s" % (
                key, label, hexc(e["main"]), hexc(e["mode"]), 100 * e["share"], e["n"], hexc(e["sample"])))
        d = m["d"]["main"]
        if d is None or is_grey(d) or d[2] < d[0] + 60:
            print("  CAPTURE-BLANK-OR-WRONG patch d is %s, not blue: no verdict from this picture" % hexc(d))
            continue
        for x in ("b", "c"):
            v = m[x]["main"]
            print("  delta %s: vs d %s, vs a %s, vs e %s, vs f %s" % (
                x, fmt(dist(v, d)), fmt(dist(v, m["a"]["main"])),
                fmt(dist(v, m["e"]["main"])), fmt(dist(v, m["f"]["main"]))))
        a = m["a"]["main"]
        de, df = dist(a, m["e"]["main"]), dist(a, m["f"]["main"])
        print("  a vs flat accent: vs e %s (%s), vs f %s (%s)" % (
            fmt(de), "MATCH" if de is not None and de <= CLOSE else "differs",
            fmt(df), "MATCH" if df is not None and df <= CLOSE else "differs"))
        stem = name[:-4]
        print("VERDICT %s b(.tint): %s" % (stem, verdict("b", m["b"]["main"], m)))
        print("VERDICT %s c(SwitchToggleStyle(tint:)): %s" % (stem, verdict("c", m["c"]["main"], m)))


if __name__ == "__main__":
    main()
