#!/usr/bin/env python3
"""
随译 · 像素素材生成器
纯标准库：手绘点阵网格 → PNG（nearest-neighbor 放大）→ 写入 Assets.xcassets
用法: python3 gen_pixels.py <工程 Assets.xcassets 路径>
"""
import json
import math
import os
import struct
import sys
import zlib

# 调色板（PICO-8 系，文曲星气质）
P = {
    "N": (0x1D, 0x2B, 0x53),  # 机身深蓝
    "P": (0x29, 0x36, 0x6F),  # 面板
    "E": (0x83, 0x76, 0x9C),  # 描边紫灰
    "W": (0xFF, 0xF1, 0xE8),  # 米白
    "G": (0xC2, 0xC3, 0xC7),  # 次要灰
    "Y": (0xFF, 0xEC, 0x27),  # 黄
    "A": (0xFF, 0xA3, 0x00),  # 琥珀
    "C": (0x29, 0xAD, 0xFF),  # 青
    "K": (0x00, 0xE4, 0x36),  # 绿
    "R": (0xFF, 0x00, 0x4D),  # 红
    "D": (0x10, 0x1C, 0x3E),  # 深描边
}

# 补上 alpha 通道
P = {k: v + (0xFF,) for k, v in P.items()}


def grid(w, h):
    return [[None] * w for _ in range(h)]


def rect(g, x0, y0, x1, y1, c):
    for y in range(max(0, y0), min(len(g), y1 + 1)):
        for x in range(max(0, x0), min(len(g[0]), x1 + 1)):
            g[y][x] = c


def ring(g, cx, cy, r_in, r_out, c):
    for y in range(len(g)):
        for x in range(len(g[0])):
            d = math.hypot(x - cx, y - cy)
            if r_in <= d <= r_out:
                g[y][x] = c


def png_bytes(w, h, g, scale):
    def chunk(tag, data):
        c = tag + data
        return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)

    sig = b"\x89PNG\r\n\x1a\n"
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    raw = b"".join(
        b"\x00" + b"".join(
            struct.pack("BBBB", *(P[g[y // scale][x // scale]] if g[y // scale][x // scale] else (0, 0, 0, 0)))
            for x in range(w)
        )
        for y in range(h)
    )
    return sig + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def save(g, path, scale):
    w, h = len(g[0]) * scale, len(g) * scale
    data = png_bytes(w, h, g, scale)
    with open(path, "wb") as f:
        f.write(data)
    print(f"  {os.path.basename(path)} ({w}x{h})")


# ============================================================ App 图标 32x32

def make_icon():
    g = grid(32, 32)
    rect(g, 0, 0, 31, 31, "N")
    # 底部两角抖动
    for y in range(26, 30):
        for x in list(range(2, 6)) + list(range(26, 30)):
            if (x + y) % 2 == 0:
                g[y][x] = "P"
    # 设备 LED
    rect(g, 26, 2, 27, 3, "K")
    rect(g, 2, 2, 3, 3, "R")
    # 黄色气泡（左）
    rect(g, 1, 5, 17, 25, "D")
    rect(g, 2, 6, 16, 24, "Y")
    for x, y in [(2, 6), (16, 6), (2, 24), (16, 24)]:
        g[y][x] = "D"
    # 白色气泡（右）
    rect(g, 14, 5, 30, 25, "D")
    rect(g, 15, 6, 29, 24, "W")
    for x, y in [(15, 6), (29, 6), (15, 24), (29, 24)]:
        g[y][x] = "D"
    # 「中」9x9 @ (4..12, 11..19)
    rect(g, 4, 11, 12, 11, "D")
    rect(g, 4, 19, 12, 19, "D")
    for y in range(12, 19):
        g[y][4] = g[y][8] = g[y][12] = "D"
    # 「A」9x9 @ (18..26, 11..19)
    rect(g, 20, 11, 24, 11, "D")
    rect(g, 19, 12, 25, 12, "D")
    for y in range(13, 16):
        g[y][18] = g[y][26] = "D"
    rect(g, 18, 15, 26, 15, "D")
    for y in range(16, 20):
        g[y][18] = g[y][26] = "D"
    return g


# ============================================================ Tab 图标 24x24

def make_tab_translate():
    g = grid(24, 24)
    # 上箭头（向右）
    g[4][16] = "W"
    rect(g, 15, 5, 16, 5, "W")
    rect(g, 0, 6, 14, 6, "W")
    g[6][16] = "W"
    rect(g, 15, 7, 16, 7, "W")
    g[8][16] = "W"
    # 下箭头（向左）
    g[15][7] = "W"
    rect(g, 7, 16, 8, 16, "W")
    rect(g, 9, 17, 23, 17, "W")
    g[17][7] = "W"
    rect(g, 7, 18, 8, 18, "W")
    g[19][7] = "W"
    return g


def make_tab_book():
    g = grid(24, 24)
    rect(g, 3, 2, 20, 21, "W")
    rect(g, 4, 3, 19, 20, None)
    rect(g, 11, 3, 12, 20, "W")  # 书脊
    return g


def make_tab_gear():
    g = grid(24, 24)
    ring(g, 11.5, 11.5, 7, 10, "W")
    rect(g, 10, 0, 13, 3, "W")
    rect(g, 10, 20, 13, 23, "W")
    rect(g, 0, 10, 3, 13, "W")
    rect(g, 20, 10, 23, 13, "W")
    rect(g, 4, 4, 6, 6, "W")
    rect(g, 17, 4, 19, 6, "W")
    rect(g, 4, 17, 6, 19, "W")
    rect(g, 17, 17, 19, 19, "W")
    for y in range(24):
        for x in range(24):
            if math.hypot(x - 11.5, y - 11.5) < 4:
                g[y][x] = None
    return g


# ============================================================ 吉祥物机器人 16x16

def make_robot():
    g = grid(16, 16)
    g[0][4] = "Y"          # 天线灯
    g[1][4] = "D"
    rect(g, 3, 2, 6, 2, "D")
    rect(g, 2, 3, 11, 3, "D")
    rect(g, 1, 4, 12, 9, "D")
    rect(g, 2, 4, 11, 9, "W")  # 脸
    rect(g, 4, 5, 9, 6, "C")   # 眼睛
    rect(g, 4, 8, 9, 8, "E")   # 嘴
    rect(g, 3, 10, 6, 10, "D")
    return g


# ============================================================ 工具图标 16x16（模板）

def make_search():
    g = grid(16, 16)
    ring(g, 6, 6, 4, 5, "W")
    for d in range(9, 14):
        g[d][d] = "W"
        g[d][d + 1] = "W"
    return g


def make_close():
    g = grid(16, 16)
    for d in range(3, 13):
        g[d][d] = "W"
        g[d + 1][d] = "W"
    for d in range(0, 10):
        g[12 - d][3 + d] = "W"
        g[12 - d][4 + d] = "W"
    return g


def make_copy():
    g = grid(16, 16)
    rect(g, 4, 2, 13, 11, "W")
    rect(g, 5, 3, 12, 10, None)
    rect(g, 2, 4, 11, 13, "W")
    rect(g, 3, 5, 10, 12, None)
    return g


def make_share():
    g = grid(16, 16)
    rect(g, 6, 2, 9, 3, "W")   # 箭头
    rect(g, 7, 4, 8, 8, "W")
    rect(g, 1, 9, 14, 13, "W")  # 托盘
    rect(g, 5, 9, 9, 10, None)
    return g


def make_check():
    g = grid(16, 16)
    for d in range(0, 4):
        g[8 + d][3 + d] = "W"
        g[8 + d][4 + d] = "W"
    for d in range(0, 6):
        g[10 - d][7 + d] = "W"
        g[10 - d][8 + d] = "W"
    g[4][13] = "W"
    return g


def make_warn():
    g = grid(16, 16)
    for y in range(1, 14):
        half = y - 1
        rect(g, 8 - half, y, 8 + half, y, "W")
    rect(g, 7, 4, 8, 7, None)
    rect(g, 7, 10, 8, 11, None)
    return g


def make_arrows_dark():
    g = grid(16, 16)
    g[3][11] = "D"
    rect(g, 10, 4, 11, 4, "D")
    rect(g, 1, 5, 10, 5, "D")
    g[6][11] = "D"
    rect(g, 10, 6, 11, 6, "D")
    g[7][11] = "D"
    g[11][4] = "D"
    rect(g, 4, 12, 5, 12, "D")
    rect(g, 5, 13, 14, 13, "D")
    rect(g, 4, 14, 5, 14, "D")
    g[15][4] = "D"
    return g


def make_speaker():
    """喇叭图标（24 网格，模板白）"""
    g = grid(24, 24)
    rect(g, 4, 8, 6, 15, "W")    # 喇叭主体
    for y in range(8, 17):        # 锥形
        half = y - 8 if y <= 12 else 16 - y
        rect(g, 7, y, 7 + half, y, "W")
    rect(g, 13, 9, 14, 14, "W")   # 声波一
    rect(g, 16, 7, 17, 16, "W")   # 声波二
    return g


# ============================================================ 输出

ASSETS = {
    # name: (maker, 网格尺寸, [缩放], 模板渲染)
    # 注：App 图标已换成用户提供的像素图（手动转换，见 AppIcon.appiconset），
    #     本脚本不再生成图标
}


def main(root):
    for name, (maker, gsize, scales, template) in ASSETS.items():
        print(f"生成 {name}…")
        g = maker()
        if name == "icon_1024":
            path = os.path.join(root, "AppIcon.appiconset", "icon_1024.png")
            save(g, path, scales[0])
            continue
        d = os.path.join(root, f"{name}.imageset")
        os.makedirs(d, exist_ok=True)
        images = []
        for s in scales:
            fn = f"{name}@{s}x.png"
            save(g, os.path.join(d, fn), s)
            images.append({"filename": fn, "idiom": "universal", "scale": f"{s}x"})
        info = {"images": images, "info": {"author": "xcode", "version": 1}}
        if template:
            info["properties"] = {"template-rendering-intent": "template"}
        with open(os.path.join(d, "Contents.json"), "w") as f:
            json.dump(info, f, ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main(sys.argv[1])
