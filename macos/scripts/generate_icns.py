#!/usr/bin/env python3
"""Generate macOS Zquick.icns and 32x32 menu_icon.png from the same Z-badge design."""

import math
import os
import shutil
import struct
import subprocess
import sys
import zlib
from pathlib import Path


def sdf_rounded_rect(x: float, y: float, cx: float, cy: float, hw: float, hh: float, r: float) -> float:
    dx = abs(x - cx) - (hw - r)
    dy = abs(y - cy) - (hh - r)
    outside = math.hypot(max(dx, 0.0), max(dy, 0.0))
    inside = min(max(dx, dy), 0.0)
    return outside + inside - r


def sdf_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    seg_len_sq = vx * vx + vy * vy
    t = 0.0 if seg_len_sq == 0 else max(0.0, min(1.0, (wx * vx + wy * vy) / seg_len_sq))
    cx, cy = ax + t * vx, ay + t * vy
    return math.hypot(px - cx, py - cy)


def sample_pixel(u: float, v: float):
    # macOS Big Sur / Sequoia squircle-like padding inside icon canvas (approx 82% fill)
    d_bg = sdf_rounded_rect(u, v, 0.5, 0.5, 0.41, 0.41, 0.185)
    if d_bg > 0.015:
        return (0.0, 0.0, 0.0, 0.0)

    bg_alpha = max(0.0, min(1.0, (0.012 - d_bg) / 0.024))

    g = max(0.0, min(1.0, u * 0.45 + v * 0.55))
    r = 35 * (1 - g) + 10 * g
    gr = 123 * (1 - g) + 54 * g
    b = 255 * (1 - g) + 157 * g

    if d_bg > -0.04 and v < 0.35:
        glow = max(0.0, (0.35 - v) / 0.35) * 0.14
        r = r + (255 - r) * glow
        gr = gr + (255 - gr) * glow
        b = b + (255 - b) * glow

    stroke = 0.068
    d1 = sdf_segment(u, v, 0.28, 0.30, 0.72, 0.30) - stroke
    d2 = sdf_segment(u, v, 0.72, 0.30, 0.28, 0.70) - stroke
    d3 = sdf_segment(u, v, 0.28, 0.70, 0.72, 0.70) - stroke
    d_z = min(d1, d2, d3)

    if d_z < 0.015:
        z_cov = max(0.0, min(1.0, (0.012 - d_z) / 0.024))
        r = r * (1 - z_cov) + 255.0 * z_cov
        gr = gr * (1 - z_cov) + 255.0 * z_cov
        b = b * (1 - z_cov) + 255.0 * z_cov

    return (r, gr, b, bg_alpha * 255.0)


def render_png(size: int) -> bytes:
    ss = 4 if size <= 64 else (2 if size <= 256 else 1)
    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for x in range(size):
            sr = sg = sb = sa = 0.0
            for sy in range(ss):
                for sx in range(ss):
                    u = (x + (sx + 0.5) / ss) / size
                    v = (y + (sy + 0.5) / ss) / size
                    pr, pg, pb, pa = sample_pixel(u, v)
                    a_norm = pa / 255.0
                    sr += pr * a_norm
                    sg += pg * a_norm
                    sb += pb * a_norm
                    sa += pa
            cnt = ss * ss
            pa = sa / cnt
            if pa > 0.5:
                a_norm = pa / 255.0
                r = min(255, max(0, round((sr / cnt) / a_norm)))
                g = min(255, max(0, round((sg / cnt) / a_norm)))
                b = min(255, max(0, round((sb / cnt) / a_norm)))
                a = min(255, max(0, round(pa)))
                raw.extend((r, g, b, a))
            else:
                raw.extend((0, 0, 0, 0))

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def main():
    if len(sys.argv) < 3:
        print("Usage: generate_icns.py <out_icns_path> <out_menu_png_path>")
        sys.exit(1)

    icns_path = Path(sys.argv[1])
    menu_png_path = Path(sys.argv[2])
    icns_path.parent.mkdir(parents=True, exist_ok=True)
    menu_png_path.parent.mkdir(parents=True, exist_ok=True)

    # 32x32 menu icon (Retina crisp for 16pt Finder contextual menu)
    menu_png_path.write_bytes(render_png(32))

    iconset_dir = icns_path.parent / "Zquick.iconset"
    if iconset_dir.exists():
        shutil.rmtree(iconset_dir)
    iconset_dir.mkdir(parents=True, exist_ok=True)

    base_png = render_png(1024)
    master_path = iconset_dir / "icon_512x512@2x.png"
    master_path.write_bytes(base_png)

    targets = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
    ]
    for filename, sz in targets:
        out_file = iconset_dir / filename
        subprocess.run(
            ["sips", "-z", str(sz), str(sz), str(master_path), "--out", str(out_file)],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    subprocess.run(["iconutil", "-c", "icns", str(iconset_dir), "-o", str(icns_path)], check=True)
    shutil.rmtree(iconset_dir)
    print(f"[OK] Generated {icns_path} and {menu_png_path}")


if __name__ == "__main__":
    main()
