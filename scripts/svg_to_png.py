#!/usr/bin/env python3
"""
pixelarticons SVG → PNG 转换器（纯标准库）
pixelarticons 的路径只用 M/h/v/H/V/z 直角线段（24x24 网格），
用 even-odd 多边形填充栅格化，最近邻放大输出 1x/2x/3x。
用法: python3 svg_to_png.py <svg文件> <输出png> <网格> <缩放>
"""
import re
import struct
import sys
import zlib

TOKEN = re.compile(r"([MmLlHhVvZz])|(-?\d+(?:\.\d+)?)")


def parse_path(d):
    tokens = []
    for m in TOKEN.finditer(d):
        if m.group(1):
            tokens.append(m.group(1))
        else:
            tokens.append(float(m.group(2)))
    polys, poly = [], None
    x = y = 0.0
    i = 0
    while i < len(tokens):
        t = tokens[i]
        if not isinstance(t, str):
            i += 1
            continue
        cmd = t
        i += 1
        if cmd in "Zz":
            if poly and len(poly) > 2:
                polys.append(poly)
                # SVG 规范：z 之后当前点回到子路径起点
                x, y = poly[0]
            poly = None
            continue
        nums = []
        while i < len(tokens) and not isinstance(tokens[i], str):
            nums.append(tokens[i])
            i += 1
        if not nums:
            continue
        if cmd in "Mm":
            if poly and len(poly) > 2:
                polys.append(poly)
            poly = []
            ax, ay = nums[0], nums[1]
            if cmd == "m":
                ax += x
                ay += y
            x, y = ax, ay
            poly.append((x, y))
            j = 2
            while j + 1 < len(nums):
                lx, ly = nums[j], nums[j + 1]
                if cmd == "m":
                    lx += x
                    ly += y
                x, y = lx, ly
                poly.append((x, y))
                j += 2
        elif cmd in "Ll":
            j = 0
            while j + 1 < len(nums):
                lx, ly = nums[j], nums[j + 1]
                if cmd == "l":
                    lx += x
                    ly += y
                x, y = lx, ly
                if poly is None:
                    poly = [(x, y)]
                else:
                    poly.append((x, y))
                j += 2
        elif cmd in "HhVv":
            for n in nums:
                if cmd == "H":
                    x = n
                elif cmd == "h":
                    x += n
                elif cmd == "V":
                    y = n
                else:
                    y += n
                if poly is None:
                    poly = [(x, y)]
                else:
                    poly.append((x, y))
    if poly and len(poly) > 2:
        polys.append(poly)
    return polys


def fill_grid(polys, size):
    g = [[False] * size for _ in range(size)]
    for py in range(size):
        cy = py + 0.5
        for px in range(size):
            cx = px + 0.5
            inside = False
            for poly in polys:
                n = len(poly)
                for k in range(n):
                    x1, y1 = poly[k]
                    x2, y2 = poly[(k + 1) % n]
                    if ((y1 > cy) != (y2 > cy)) and (cx < (x2 - x1) * (cy - y1) / (y2 - y1) + x1):
                        inside = not inside
            g[py][px] = inside
    return g


def write_png(path, grid, scale):
    size = len(grid)
    w = h = size * scale

    def chunk(tag, data):
        c = tag + data
        return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)

    raw = b"".join(
        b"\x00" + b"".join(
            struct.pack("BBBB", 255, 255, 255, 255 if grid[y // scale][x // scale] else 0)
            for x in range(w)
        )
        for y in range(h)
    )
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 9))
           + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(png)
    print(f"  {path} ({w}x{h})")


if __name__ == "__main__":
    svg_file, out_path, size, scale = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
    data = open(svg_file).read()
    m = re.search(r'<path d="([^"]+)"', data)
    if not m:
        print("no path found in", svg_file)
        sys.exit(1)
    polys = parse_path(m.group(1))
    g = fill_grid(polys, size)
    write_png(out_path, g, scale)
