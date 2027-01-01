#!/usr/bin/env python3
"""ViceFix — Procedural 1024x1024 Luxury Art Deco Vice City Casino Texture Suite.

Generates 12 high-craft 1024x1024 PNG textures (marble, royal carpet, VIP emerald/gold
carpet, fluted walnut wainscoting, VIP obsidian/gold walls, gilded coffered ceiling,
vault armored steel, emerald & sovereign poker felts, blackjack/roulette/craps/baccarat
table-felt atlas, roulette rotor/slot cabinet/reel/chips/dice atlas, and all 52 crisp
playing cards + ornate Vice City Casino card back).
"""
from __future__ import annotations

import math
import os
import random
from PIL import Image, ImageDraw, ImageFont

SZ = 1024


def load_font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        r"C:\Windows\Fonts\georgiab.ttf" if bold else r"C:\Windows\Fonts\georgia.ttf",
        r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf",
        r"C:\Windows\Fonts\seguisb.ttf",
    ]
    for p in candidates:
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def add_subtle_grain(img: Image.Image, amp: int = 6, seed: int = 42) -> Image.Image:
    rng = random.Random(seed)
    px = img.load()
    w, h = img.size
    # Fast deterministic tileable 64x64 noise stamped across image
    tile = [[rng.randint(-amp, amp) for _ in range(64)] for _ in range(64)]
    for y in range(h):
        row = tile[y & 63]
        for x in range(w):
            r, g, b = px[x, y]
            d = row[x & 63]
            px[x, y] = (
                max(0, min(255, r + d)),
                max(0, min(255, g + d)),
                max(0, min(255, b + d)),
            )
    return img


# 1. Grand Foyer Floor: Polished Calacatta Cream & Nero Marquina Marble + Double-Beveled Brass & 32-Ray Sunburst
def gen_marble_foyer(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (20, 18, 24))
    dr = ImageDraw.Draw(img)
    gold = (218, 178, 84)
    gold_hi = (248, 220, 134)
    gold_dk = (144, 110, 42)
    cream = (228, 220, 206)
    obsidian = (22, 20, 28)
    slate = (34, 30, 42)

    # Diagonal checkered luxury Italian marble slabs (128px tiles) with layered branching mineral veining
    step = 128
    for gy in range(0, SZ, step):
        for gx in range(0, SZ, step):
            is_light = ((gx // step + gy // step) % 2) == 0
            base = (204, 196, 182) if is_light else obsidian
            inner = (214, 206, 192) if is_light else (28, 26, 36)
            dr.rectangle((gx + 2, gy + 2, gx + step - 3, gy + step - 3), fill=base, outline=gold, width=2)
            dr.rectangle((gx + 7, gy + 7, gx + step - 8, gy + step - 8), fill=inner, outline=gold_dk, width=1)
            # Layered organic primary + feathery secondary Calacatta / Marquina veining
            rng = random.Random(gx * 17 + gy * 31 + 7)
            vein_pri = (164, 154, 138) if is_light else (64, 58, 74)
            vein_sec = (182, 173, 158) if is_light else (46, 42, 54)
            vein_gld = (196, 166, 98) if is_light else (106, 84, 42)
            for vi in range(5):
                x0 = gx + rng.randint(10, step - 10)
                y0 = gy + rng.randint(10, step - 10)
                pts = [(x0, y0)]
                for seg in range(6):
                    x0 = max(gx + 6, min(gx + step - 6, x0 + rng.randint(-24, 24)))
                    y0 = max(gy + 6, min(gy + step - 6, y0 + rng.randint(-24, 24)))
                    pts.append((x0, y0))
                    # Feathery hairline offshoot vein
                    if seg in (2, 4):
                        bx = max(gx + 6, min(gx + step - 6, x0 + rng.randint(-18, 18)))
                        by = max(gy + 6, min(gy + step - 6, y0 + rng.randint(-18, 18)))
                        dr.line([(x0, y0), (bx, by)], fill=vein_sec, width=1)
                dr.line(pts, fill=vein_pri, width=2 if vi < 2 else 1)
                if vi == 0:
                    dr.line([(p[0] + 1, p[1] + 1) for p in pts], fill=vein_gld, width=1)
            # Subtle warm polish diagonal sheen band across slab
            dr.line([(gx + 14, gy + 18), (gx + step - 18, gy + step - 14)],
                    fill=(222, 215, 204) if is_light else (36, 33, 44), width=3)
            # Corner brushed-brass Art Deco diamond inlays
            dr.polygon([(gx, gy - 9), (gx + 9, gy), (gx, gy + 9), (gx - 9, gy)], fill=gold, outline=gold_dk)
            dr.polygon([(gx, gy - 4), (gx + 4, gy), (gx, gy + 4), (gx - 4, gy)], fill=gold_hi)

    # Central Art Deco 32-Ray Sunburst Compass Medallion
    cx, cy = SZ // 2, SZ // 2
    dr.ellipse((cx - 270, cy - 270, cx + 270, cy + 270), fill=obsidian, outline=gold_dk, width=6)
    dr.ellipse((cx - 260, cy - 260, cx + 260, cy + 260), fill=obsidian, outline=gold_hi, width=8)
    dr.ellipse((cx - 240, cy - 240, cx + 240, cy + 240), fill=(92, 16, 28), outline=gold, width=4)
    dr.ellipse((cx - 224, cy - 224, cx + 224, cy + 224), outline=gold_dk, width=2)
    for i in range(32):
        a = i * math.pi / 16.0
        a1 = a - 0.042
        a2 = a + 0.042
        r_out = 228 if (i % 2 == 0) else 188
        p0 = (cx + math.cos(a) * r_out, cy + math.sin(a) * r_out)
        p1 = (cx + math.cos(a1) * 116, cy + math.sin(a1) * 116)
        p2 = (cx + math.cos(a2) * 116, cy + math.sin(a2) * 116)
        dr.polygon([p0, p1, p2], fill=gold_hi if i % 4 == 0 else (gold if i % 2 == 0 else (152, 114, 46)))
    dr.ellipse((cx - 126, cy - 126, cx + 126, cy + 126), fill=slate, outline=gold_hi, width=6)
    dr.ellipse((cx - 114, cy - 114, cx + 114, cy + 114), outline=gold_dk, width=2)
    f1 = load_font(38, True)
    f2 = load_font(32, True)
    dr.text((cx, cy - 24), "VICE CITY", fill=gold_hi, font=f1, anchor="mm")
    dr.text((cx, cy + 24), "CASINO", fill=cream, font=f2, anchor="mm")

    path = os.path.join(out_dir, "vf_cas_tex_marble_foyer.png")
    add_subtle_grain(img, 4, 101).save(path)
    return path


# 2. Main Gaming Hall Carpet: Plush Royal Crimson Velvet Weave & Art Deco Gold Filigree
def gen_carpet_main(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (82, 12, 22))
    dr = ImageDraw.Draw(img)
    deep = (58, 8, 16)
    crimson_hi = (104, 20, 32)
    gold = (206, 164, 72)
    gold_hi = (238, 202, 108)
    gold_dim = (138, 96, 36)
    plum = (50, 12, 30)

    # Fine diagonal velvet pile twill across entire carpet
    for s in range(-SZ, SZ * 2, 8):
        dr.line([(s, 0), (s + SZ, SZ)], fill=(74, 10, 19), width=1)
        dr.line([(s + 4, 0), (s + 4 + SZ, SZ)], fill=(92, 16, 26), width=1)

    # Repeating 128px Bellagio Art Deco fan & beveled diamond motif
    cell = 128
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            mx, my = cx + cell // 2, cy + cell // 2
            dr.rectangle((cx + 2, cy + 2, cx + cell - 2, cy + cell - 2), outline=deep, width=3)
            dr.rectangle((cx + 5, cy + 5, cx + cell - 5, cy + cell - 5), outline=gold_dim, width=1)
            # Layered velvet diamond medallion
            dr.polygon([(mx, cy + 8), (cx + cell - 8, my), (mx, cy + cell - 8), (cx + 8, my)],
                       fill=plum, outline=gold, width=3)
            dr.polygon([(mx, cy + 22), (cx + cell - 22, my), (mx, cy + cell - 22), (cx + 22, my)],
                       fill=crimson_hi, outline=gold_dim, width=2)
            # Internal Art Deco sun-ray cross threads
            for k in range(8):
                a = k * math.pi / 4.0
                r_ray = 34 if (k % 2 == 0) else 22
                dr.line([(mx, my), (mx + math.cos(a) * r_ray, my + math.sin(a) * r_ray)], fill=gold_dim, width=1)
            # Stepped Art Deco corner chevrons
            for dx, dy in [(-1, -1), (1, -1), (-1, 1), (1, 1)]:
                x0 = mx + dx * 50
                y0 = my + dy * 50
                dr.line([(x0, my + dy * 28), (x0, y0), (mx + dx * 28, y0)], fill=gold, width=2)
                dr.line([(x0 - dx * 7, my + dy * 34), (x0 - dx * 7, y0 - dy * 7), (mx + dx * 34, y0 - dy * 7)],
                        fill=gold_dim, width=1)
            # Center gold rosette with bright brass pinpoint
            dr.ellipse((mx - 12, my - 12, mx + 12, my + 12), fill=gold, outline=deep, width=2)
            dr.ellipse((mx - 5, my - 5, mx + 5, my + 5), fill=gold_hi)

    path = os.path.join(out_dir, "vf_cas_tex_carpet_main.png")
    add_subtle_grain(img, 7, 102).save(path)
    return path


# 3. VIP Billionaires' Salon Carpet: Sovereign Obsidian, Deep Emerald Velvet & Champagne Gold Filigree
def gen_carpet_vip(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (12, 30, 24))
    dr = ImageDraw.Draw(img)
    emerald = (18, 54, 42)
    emerald_hi = (26, 72, 56)
    dark = (9, 20, 18)
    gold = (228, 192, 98)
    gold_hi = (250, 224, 142)
    brass = (156, 122, 52)

    # Woven velvet diagonal pile grain
    for s in range(-SZ, SZ * 2, 8):
        dr.line([(s, 0), (s + SZ, SZ)], fill=(10, 24, 20), width=1)
        dr.line([(s + 4, 0), (s + 4 + SZ, SZ)], fill=(16, 38, 30), width=1)

    cell = 128
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            mx, my = cx + cell // 2, cy + cell // 2
            dr.rectangle((cx, cy, cx + cell, cy + cell), outline=brass, width=2)
            dr.rectangle((cx + 5, cy + 5, cx + cell - 5, cy + cell - 5), outline=(42, 34, 20), width=1)
            # Interlocking double-beveled octagons + champagne gold filigree
            r = 54
            oct_pts = [(mx + r * math.cos(i * math.pi / 4 + math.pi / 8),
                        my + r * math.sin(i * math.pi / 4 + math.pi / 8)) for i in range(8)]
            dr.polygon(oct_pts, fill=emerald, outline=gold, width=3)
            r_mid = 43
            oct_m = [(mx + r_mid * math.cos(i * math.pi / 4 + math.pi / 8),
                      my + r_mid * math.sin(i * math.pi / 4 + math.pi / 8)) for i in range(8)]
            dr.polygon(oct_m, fill=emerald_hi, outline=brass, width=1)
            r2 = 28
            oct2 = [(mx + r2 * math.cos(i * math.pi / 4),
                     my + r2 * math.sin(i * math.pi / 4)) for i in range(8)]
            dr.polygon(oct2, fill=dark, outline=gold, width=2)
            # Corner champagne-gold Art Deco stars
            for dx, dy in [(-1, -1), (1, -1), (-1, 1), (1, 1)]:
                sx, sy = mx + dx * 52, my + dy * 52
                dr.polygon([(sx, sy - 6), (sx + 6, sy), (sx, sy + 6), (sx - 6, sy)], fill=brass)
            dr.ellipse((mx - 10, my - 10, mx + 10, my + 10), fill=gold, outline=dark, width=2)
            dr.ellipse((mx - 4, my - 4, mx + 4, my + 4), fill=gold_hi)

    path = os.path.join(out_dir, "vf_cas_tex_carpet_vip.png")
    add_subtle_grain(img, 6, 103).save(path)
    return path


# 4. Main Luxury Wall: Hand-Rubbed Fluted Walnut Wainscoting + Silk Damask Panels + Brushed Brass Trim
def gen_wall_luxury(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (54, 34, 24))
    dr = ImageDraw.Draw(img)
    gold = (220, 180, 82)
    gold_hi = (248, 220, 132)
    gold_dk = (138, 104, 38)
    walnut_a = (66, 38, 22)
    walnut_b = (42, 22, 13)
    walnut_hi = (88, 54, 34)
    plaster = (190, 174, 152)

    # Bottom 35% (y=660..1024): Rich hand-rubbed fluted walnut wainscoting with wood grain streaks
    dr.rectangle((0, 660, SZ, SZ), fill=walnut_a)
    rng_w = random.Random(404)
    for x in range(0, SZ, 16):
        dr.rectangle((x, 680, x + 7, 956), fill=walnut_b)
        dr.line([(x + 8, 680), (x + 8, 956)], fill=walnut_hi, width=1)
        dr.line([(x + 12, 680), (x + 12, 956)], fill=(54, 30, 18), width=1)
        # Subtle vertical organic walnut grain streaks inside each flute
        for _ in range(2):
            gx = x + rng_w.randint(1, 14)
            gy0 = rng_w.randint(686, 860)
            dr.line([(gx, gy0), (gx, min(952, gy0 + rng_w.randint(40, 110)))],
                    fill=(76, 46, 28) if gx % 2 == 0 else (34, 18, 10), width=1)
    # Recessed wainscot frame bands + dark obsidian marble baseboard (y=956..1024)
    dr.rectangle((0, 682, SZ, 690), fill=(32, 16, 10))
    dr.rectangle((0, 956, SZ, SZ), fill=(24, 20, 28))
    dr.rectangle((0, 952, SZ, 962), fill=gold)
    dr.line([(0, 954), (SZ, 954)], fill=gold_hi, width=2)
    # Beveled brass & walnut chair rail (y=646..678)
    dr.rectangle((0, 646, SZ, 678), fill=walnut_b)
    dr.rectangle((0, 648, SZ, 658), fill=gold)
    dr.line([(0, 650), (SZ, 650)], fill=gold_hi, width=2)
    dr.rectangle((0, 670, SZ, 677), fill=gold_dk)

    # Upper 60% (y=80..646): Warm Art Deco plaster wall with framed crimson silk damask recessed bays
    dr.rectangle((0, 80, SZ, 646), fill=plaster)
    for bx in range(0, SZ, 256):
        # Fluted walnut & brushed brass pilaster every 256px
        dr.rectangle((bx, 80, bx + 30, 646), fill=walnut_b, outline=gold, width=2)
        dr.line([(bx + 9, 80), (bx + 9, 646)], fill=gold_dk, width=2)
        dr.line([(bx + 15, 80), (bx + 15, 646)], fill=gold_hi, width=2)
        dr.line([(bx + 21, 80), (bx + 21, 646)], fill=gold_dk, width=2)
        # Double-beveled framed crimson velvet bay
        dr.rectangle((bx + 44, 124, bx + 240, 610), fill=(116, 26, 36), outline=gold, width=4)
        dr.rectangle((bx + 56, 136, bx + 228, 598), fill=(90, 18, 28), outline=gold_dk, width=2)
        # Subtle woven silk damask diamond lattice inside panel
        for dy in range(152, 588, 24):
            for dx in range(bx + 68, bx + 222, 24):
                dr.polygon([(dx, dy - 6), (dx + 6, dy), (dx, dy + 6), (dx - 6, dy)], outline=(108, 28, 38))
        # Art Deco layered gold sunburst fan at top of each bay
        cx = bx + 142
        for k in range(-4, 5):
            ang = -math.pi / 2 + k * 0.21
            dr.line([(cx, 242), (cx + math.cos(ang) * 74, 242 + math.sin(ang) * 74)],
                    fill=gold_hi if k % 2 == 0 else gold, width=3)
        dr.arc((cx - 74, 168, cx + 74, 316), 192, 348, fill=gold_hi, width=3)
        dr.arc((cx - 52, 190, cx + 52, 294), 195, 345, fill=gold_dk, width=2)
        # Warm graduated frosted-alabaster brass sconce glow
        dr.ellipse((cx - 34, 326, cx + 34, 412), fill=(118, 44, 42))
        dr.ellipse((cx - 24, 334, cx + 24, 404), fill=(176, 114, 72))
        dr.ellipse((cx - 17, 342, cx + 17, 396), fill=(252, 232, 162), outline=gold_hi, width=3)
        dr.rectangle((cx - 8, 396, cx + 8, 434), fill=gold, outline=gold_dk, width=1)
        dr.polygon([(cx - 14, 434), (cx + 14, 434), (cx, 450)], fill=gold_dk)

    # Top crown molding (y=0..80) with shadowed dentils
    dr.rectangle((0, 0, SZ, 80), fill=walnut_b)
    dr.rectangle((0, 68, SZ, 82), fill=gold)
    dr.line([(0, 70), (SZ, 70)], fill=gold_hi, width=2)
    dr.rectangle((0, 16, SZ, 26), fill=gold_dk)
    for x in range(8, SZ, 32):
        dr.rectangle((x + 2, 38, x + 18, 62), fill=(26, 12, 8))
        dr.rectangle((x, 36, x + 16, 60), fill=gold, outline=gold_hi, width=1)

    path = os.path.join(out_dir, "vf_cas_tex_wall_luxury.png")
    add_subtle_grain(img, 5, 104).save(path)
    return path


# 5. VIP Salon Wall: Polished Nero Marquina Black Marble + Fluted Gilded Columns & Sovereign Emerald Niches
def gen_wall_vip(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (16, 16, 22))
    dr = ImageDraw.Draw(img)
    gold = (234, 196, 96)
    gold_hi = (252, 228, 146)
    gold_dk = (146, 112, 42)
    rng = random.Random(505)

    # Multi-branch white & champagne-gold diagonal mineral veins on obsidian stone
    for _ in range(44):
        x0 = rng.randint(0, SZ)
        y0 = rng.randint(80, 956)
        pts = [(x0, y0)]
        for _ in range(8):
            x0 += rng.randint(-42, 54)
            y0 += rng.randint(-28, 48)
            pts.append((x0, y0))
        dr.line(pts, fill=(48, 44, 56), width=2)
        if rng.random() < 0.42:
            dr.line([(p[0] + 1, p[1]) for p in pts], fill=(122, 96, 46), width=1)

    # Fluted gilded pilasters + emerald silk inset arches with brass filigree
    for bx in range(0, SZ, 256):
        dr.rectangle((bx, 70, bx + 34, 956), fill=(26, 22, 28), outline=gold, width=3)
        for fx in range(bx + 7, bx + 30, 7):
            dr.line([(fx, 70), (fx, 956)], fill=gold_dk, width=2)
            dr.line([(fx + 2, 70), (fx + 2, 956)], fill=gold_hi, width=1)
        # Double-framed emerald velvet inset bay
        dr.rectangle((bx + 52, 136, bx + 236, 886), fill=(12, 42, 34), outline=gold, width=4)
        dr.rectangle((bx + 62, 146, bx + 226, 876), fill=(16, 52, 42), outline=gold_dk, width=2)
        # Sunray gold filigree inside bay
        cx, cy = bx + 144, 510
        for i in range(20):
            a = i * math.pi / 10.0
            dr.line([(cx, cy), (cx + math.cos(a) * 80, cy + math.sin(a) * 185)],
                    fill=gold if i % 2 == 0 else gold_dk, width=2 if i % 2 == 0 else 1)
        dr.ellipse((cx - 38, cy - 38, cx + 38, cy + 38), fill=(20, 18, 24), outline=gold_hi, width=4)
        dr.ellipse((cx - 24, cy - 24, cx + 24, cy + 24), fill=(14, 44, 36), outline=gold, width=2)

    # Crown & marble baseboard
    dr.rectangle((0, 0, SZ, 76), fill=(22, 18, 24))
    dr.rectangle((0, 62, SZ, 78), fill=gold)
    dr.line([(0, 65), (SZ, 65)], fill=gold_hi, width=2)
    dr.rectangle((0, 954, SZ, SZ), fill=(14, 12, 18))
    dr.rectangle((0, 950, SZ, 960), fill=gold)
    dr.line([(0, 952), (SZ, 952)], fill=gold_hi, width=2)

    path = os.path.join(out_dir, "vf_cas_tex_wall_vip.png")
    add_subtle_grain(img, 4, 105).save(path)
    return path


# 6. Gilded Coffered Casino Ceiling with Multi-Step Warm Champagne Cove Glow
def gen_ceiling_gold(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (44, 34, 30))
    dr = ImageDraw.Draw(img)
    gold = (222, 182, 86)
    gold_hi = (248, 222, 138)
    gold_dk = (142, 108, 42)
    cove = (250, 228, 166)
    cove_mid = (226, 206, 166)
    plaster = (196, 182, 158)
    beam = (50, 30, 20)

    # 4x4 deeply coffered ceiling bays with recessed shadow cornice + warm cove glow gradient
    cell = 256
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            dr.rectangle((cx, cy, cx + cell, cy + cell), fill=beam, outline=gold, width=4)
            dr.rectangle((cx + 12, cy + 12, cx + cell - 12, cy + cell - 12), outline=gold_dk, width=2)
            # Multi-step warm cove light frame
            dr.rectangle((cx + 22, cy + 22, cx + cell - 22, cy + cell - 22), fill=cove, outline=gold_hi, width=3)
            dr.rectangle((cx + 34, cy + 34, cx + cell - 34, cy + cell - 34), fill=cove_mid, outline=gold, width=2)
            dr.rectangle((cx + 46, cy + 46, cx + cell - 46, cy + cell - 46), fill=plaster, outline=gold_dk, width=2)
            # Center gold chandelier rosette with Art Deco petals
            mx, my = cx + cell // 2, cy + cell // 2
            for i in range(12):
                a = i * math.pi / 6.0
                dr.line([(mx, my), (mx + math.cos(a) * 52, my + math.sin(a) * 52)], fill=gold, width=2)
            dr.ellipse((mx - 42, my - 42, mx + 42, my + 42), fill=(108, 22, 32), outline=gold_hi, width=4)
            dr.ellipse((mx - 20, my - 20, mx + 20, my + 20), fill=cove, outline=gold, width=2)

    path = os.path.join(out_dir, "vf_cas_tex_ceiling_gold.png")
    add_subtle_grain(img, 4, 106).save(path)
    return path


# 7. Back-of-House Architectural Slate & Brushed Antique-Brass Paneling (Luxury, ZERO Hazard Stripes!)
def gen_vault_steel(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (40, 44, 52))
    dr = ImageDraw.Draw(img)
    brass = (188, 154, 80)
    brass_hi = (224, 192, 114)
    brass_dk = (116, 92, 44)
    # Brushed executive charcoal architectural slate panels with bevel shadows & warm satin-bronze trim
    for y in range(0, SZ, 256):
        for x in range(0, SZ, 256):
            dr.rectangle((x + 3, y + 3, x + 253, y + 253), fill=(50, 54, 64), outline=(26, 30, 38), width=4)
            dr.rectangle((x + 12, y + 12, x + 244, y + 244), outline=(68, 74, 86), width=2)
            dr.rectangle((x + 18, y + 18, x + 238, y + 238), outline=brass_dk, width=1)
            # Subtle brushed metallic horizontal micro-sheen
            for sy in range(y + 26, y + 232, 12):
                dr.line([(x + 24, sy), (x + 232, sy)], fill=(54, 59, 70), width=1)
    # Refined brushed antique-brass plinth trim along bottom 28px (ZERO yellow/black hazard stripes!)
    dr.rectangle((0, SZ - 28, SZ, SZ), fill=(30, 32, 40))
    dr.rectangle((0, SZ - 32, SZ, SZ - 25), fill=brass)
    dr.line([(0, SZ - 31), (SZ, SZ - 31)], fill=brass_hi, width=1)
    dr.rectangle((0, SZ - 6, SZ, SZ), fill=brass_dk)
    path = os.path.join(out_dir, "vf_cas_tex_vault_steel.png")
    add_subtle_grain(img, 5, 107).save(path)
    return path


# 14..16. Neutral Flat PBR Auxiliary Maps (128x128) — eliminates donor `prop_am_sign_no_smoking_01a`
# SpecularTex / BumpTex / DetailTex ghosting across all 86 custom visual `.zdr` drawables!
def gen_pbr_flat_normal(out_dir: str) -> str:
    img = Image.new("RGB", (128, 128), (128, 128, 255))
    path = os.path.join(out_dir, "vf_cas_pbr_flat_normal.png")
    img.save(path)
    return path


def gen_pbr_satin_spec(out_dir: str) -> str:
    # Neutral matte-satin non-metallic dielectric specular/roughness (zero embossed donor graphics!)
    img = Image.new("RGB", (128, 128), (44, 188, 24))
    path = os.path.join(out_dir, "vf_cas_pbr_satin_spec.png")
    img.save(path)
    return path


def gen_pbr_flat_detail(out_dir: str) -> str:
    img = Image.new("RGB", (128, 128), (128, 128, 128))
    path = os.path.join(out_dir, "vf_cas_pbr_flat_detail.png")
    img.save(path)
    return path


# 8 & 9. Poker Table Felt (Main Floor Emerald & Sovereign Billionaires' Deep Teal-Obsidian/Gold)
def gen_felt_poker(out_dir: str, vip: bool = False) -> str:
    # UV layout:
    #   Top 70% (y=0..720): Table felt surface (oval baize + betting line + 5 community card boxes + crest)
    #   Bottom 30% (y=720..1024): Padded leather rail + rich mahogany base wood!
    bg = (24, 52, 62) if vip else (26, 134, 72)
    felt_in = (30, 68, 76) if vip else (34, 156, 84)
    gold = (250, 214, 108) if vip else (244, 210, 114)
    rail = (112, 30, 42) if vip else (78, 40, 26)
    wood = (86, 48, 28)

    img = Image.new("RGB", (SZ, SZ), bg)
    dr = ImageDraw.Draw(img)

    # Felt surface (y=0..720)
    dr.rectangle((0, 0, SZ, 720), fill=bg)
    dr.rounded_rectangle((44, 44, SZ - 44, 676), radius=240, fill=felt_in, outline=gold, width=8)
    dr.rounded_rectangle((74, 74, SZ - 74, 646), radius=210, outline=(168, 138, 64), width=3)

    # 5 Community Card Boxes right across center
    f_lbl = load_font(34, True)
    f_sub = load_font(22, True)
    title = "THE SOVEREIGN SALON" if vip else "VICE CITY CASINO"
    sub = "BILLIONAIRES' NO-LIMIT HOLD'EM  •  $500K / $1M" if vip else "NO-LIMIT TEXAS HOLD'EM"
    dr.text((SZ // 2, 168), title, fill=gold, font=f_lbl, anchor="mm")
    dr.text((SZ // 2, 212), sub, fill=(224, 212, 176), font=f_sub, anchor="mm")

    card_w, card_h, gap = 74, 104, 18
    total_w = 5 * card_w + 4 * gap
    x_start = (SZ - total_w) // 2
    y_top = 310
    for i in range(5):
        cx0 = x_start + i * (card_w + gap)
        dr.rounded_rectangle((cx0, y_top, cx0 + card_w, y_top + card_h), radius=6,
                             outline=gold, width=3)
    dr.text((SZ // 2, 466), "COMMUNITY BOARD", fill=(180, 162, 110), font=load_font(18, True), anchor="mm")

    # Subtle seat betting circles around perimeter
    seat_pts = [(220, 565), (512, 590), (804, 565), (165, 360), (859, 360), (220, 155), (804, 155)]
    for sx, sy in seat_pts:
        dr.ellipse((sx - 26, sy - 26, sx + 26, sy + 26), outline=gold, width=3)

    # Padded leather rail band (y=720..880) with subtle stitching
    dr.rectangle((0, 720, SZ, 880), fill=rail)
    dr.line([(0, 726), (SZ, 726)], fill=gold, width=4)
    dr.line([(0, 872), (SZ, 872)], fill=(26, 10, 10), width=4)
    for sx in range(0, SZ, 24):
        dr.line([(sx, 750), (sx + 12, 750)], fill=(110, 68, 46), width=2)
        dr.line([(sx, 848), (sx + 12, 848)], fill=(110, 68, 46), width=2)

    # Polished mahogany wood pedestal band (y=880..1024)
    dr.rectangle((0, 880, SZ, SZ), fill=wood)
    for y in range(884, SZ, 10):
        dr.line([(0, y), (SZ, y)], fill=(62, 34, 20), width=2)
    dr.rectangle((0, 998, SZ, 1018), fill=gold)

    fname = "vf_cas_tex_felt_poker_vip.png" if vip else "vf_cas_tex_felt_poker.png"
    path = os.path.join(out_dir, fname)
    add_subtle_grain(img, 5, 109 if vip else 108).save(path)
    return path


# 10. 4-Quadrant Table Games Felt Atlas (Blackjack | Roulette | Craps | Baccarat)
def gen_felt_tables_atlas(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (32, 148, 82))
    dr = ImageDraw.Draw(img)
    gold = (250, 214, 108)
    cream = (252, 246, 224)
    red = (218, 36, 44)
    black = (30, 30, 36)

    # --- Q1 TOP-LEFT (0..512, 0..512): BLACKJACK ---
    dr.rectangle((0, 0, 512, 512), fill=(30, 150, 82))
    dr.arc((36, 36, 476, 476), 0, 180, fill=gold, width=5)
    dr.arc((76, 76, 436, 436), 0, 180, fill=gold, width=3)
    dr.text((256, 130), "BLACKJACK PAYS 3 TO 2", fill=gold, font=load_font(26, True), anchor="mm")
    dr.text((256, 174), "DEALER MUST STAND ON ALL 17s", fill=cream, font=load_font(18, True), anchor="mm")
    dr.text((256, 224), "INSURANCE PAYS 2 TO 1", fill=gold, font=load_font(20, True), anchor="mm")
    # 5 player betting circles along the arc
    for k in range(5):
        ang = math.radians(28 + k * 31)
        bx = 256 + math.cos(ang) * 165
        by = 220 + math.sin(ang) * 165
        dr.ellipse((bx - 24, by - 24, bx + 24, by + 24), fill=(22, 118, 64), outline=gold, width=4)
    # Warm leather rail strip along bottom of Q1 (y=460..512)
    dr.rectangle((0, 464, 512, 512), fill=(84, 42, 28))
    dr.line([(0, 464), (512, 464)], fill=gold, width=3)

    # --- Q2 TOP-RIGHT (512..1024, 0..512): ROULETTE ---
    dr.rectangle((512, 0, 1024, 512), fill=(30, 148, 78))
    # Printed 0 + 3x12 number grid
    gx0, gy0 = 556, 68
    cw, ch = 32, 64
    # Zero box
    dr.rectangle((gx0 - 38, gy0, gx0, gy0 + 3 * ch), fill=(34, 172, 82), outline=gold, width=3)
    dr.text((gx0 - 19, gy0 + 96), "0", fill=cream, font=load_font(28, True), anchor="mm")
    reds = {1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36}
    f_num = load_font(16, True)
    for col in range(12):
        for row in range(3):
            num = col * 3 + (3 - row)
            x0 = gx0 + col * cw
            y0 = gy0 + row * ch
            dr.rectangle((x0, y0, x0 + cw, y0 + ch), outline=gold, width=2)
            bgc = red if num in reds else black
            dr.ellipse((x0 + 3, y0 + 10, x0 + cw - 3, y0 + ch - 10), fill=bgc)
            dr.text((x0 + cw // 2, y0 + ch // 2), str(num), fill=cream, font=f_num, anchor="mm")
    # Outside bets (1st/2nd/3rd 12 + Even/Red/Black/Odd)
    oy = gy0 + 3 * ch
    for i, lbl in enumerate(["1st 12", "2nd 12", "3rd 12"]):
        dr.rectangle((gx0 + i * 128, oy, gx0 + (i + 1) * 128, oy + 46), outline=gold, width=2)
        dr.text((gx0 + i * 128 + 64, oy + 23), lbl, fill=cream, font=load_font(18, True), anchor="mm")
    oy2 = oy + 46
    for i, (lbl, fc) in enumerate([("1-18", None), ("EVEN", None), ("RED", red), ("BLK", black), ("ODD", None), ("19-36", None)]):
        dr.rectangle((gx0 + i * 64, oy2, gx0 + (i + 1) * 64, oy2 + 52), fill=fc, outline=gold, width=2)
        dr.text((gx0 + i * 64 + 32, oy2 + 26), lbl, fill=cream, font=load_font(14, True), anchor="mm")
    dr.rectangle((512, 464, 1024, 512), fill=(58, 30, 18))
    dr.line([(512, 464), (1024, 464)], fill=gold, width=3)

    # --- Q3 BOTTOM-LEFT (0..512, 512..1024): CRAPS ---
    dr.rectangle((0, 512, 512, 1024), fill=(30, 148, 80))
    dr.rounded_rectangle((18, 530, 494, 956), radius=34, outline=gold, width=5)
    # Place numbers row (4, 5, SIX, 8, NINE, 10)
    nums = ["4", "5", "SIX", "8", "NINE", "10"]
    for i, lb in enumerate(nums):
        x0 = 42 + i * 71
        dr.rectangle((x0, 558, x0 + 68, 636), outline=gold, width=3)
        dr.text((x0 + 34, 597), lb, fill=gold, font=load_font(22, True), anchor="mm")
    # COME band
    dr.rectangle((42, 650, 468, 720), outline=gold, width=3)
    dr.text((255, 685), "C O M E", fill=cream, font=load_font(34, True), anchor="mm")
    # FIELD band
    dr.rectangle((42, 734, 468, 804), outline=gold, width=3)
    dr.text((255, 769), "FIELD  •  2  3  4  9  10  11  12", fill=gold, font=load_font(20, True), anchor="mm")
    # DON'T PASS & PASS LINE
    dr.rectangle((42, 818, 468, 868), outline=gold, width=2)
    dr.text((255, 843), "DON'T PASS BAR 12", fill=cream, font=load_font(20, True), anchor="mm")
    dr.rectangle((42, 880, 468, 938), fill=(22, 118, 64), outline=gold, width=4)
    dr.text((255, 909), "P A S S   L I N E", fill=gold, font=load_font(26, True), anchor="mm")
    dr.rectangle((0, 976, 512, 1024), fill=(92, 50, 30))

    # --- Q4 BOTTOM-RIGHT (512..1024, 512..1024): PUNTO BANCO BACCARAT ---
    dr.rectangle((512, 512, 1024, 1024), fill=(142, 28, 42))
    dr.rounded_rectangle((536, 536, 1000, 956), radius=90, fill=(164, 34, 50), outline=gold, width=6)
    dr.text((768, 594), "PUNTO BANCO BACCARAT", fill=gold, font=load_font(26, True), anchor="mm")
    dr.rounded_rectangle((590, 646, 946, 718), radius=24, outline=gold, width=4)
    dr.text((768, 682), "TIE PAYS 8 TO 1", fill=gold, font=load_font(24, True), anchor="mm")
    dr.rounded_rectangle((570, 742, 966, 822), radius=28, outline=gold, width=4)
    dr.text((768, 782), "B A N K E R", fill=cream, font=load_font(30, True), anchor="mm")
    dr.rounded_rectangle((570, 844, 966, 924), radius=28, outline=gold, width=4)
    dr.text((768, 884), "P L A Y E R", fill=cream, font=load_font(30, True), anchor="mm")
    dr.rectangle((512, 976, 1024, 1024), fill=(46, 20, 16))

    path = os.path.join(out_dir, "vf_cas_tex_felt_tables.png")
    add_subtle_grain(img, 5, 110).save(path)
    return path


# 11. Wheel / Slot Cabinet + Reel Strip / Casino Chips / Crimson Dice Atlas
def gen_wheel_slot_chips_atlas(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (36, 30, 42))
    dr = ImageDraw.Draw(img)
    gold = (250, 214, 108)
    cream = (252, 248, 232)
    red = (224, 34, 44)
    black = (30, 30, 36)
    green = (34, 174, 82)

    # --- Q1 TOP-LEFT (0..512, 0..512): EUROPEAN ROULETTE WHEEL ROTOR ---
    cx, cy = 256, 256
    dr.ellipse((12, 12, 500, 500), fill=(126, 68, 34), outline=gold, width=6)
    euro = [0,32,15,19,4,21,2,25,17,34,6,27,13,36,11,30,8,23,10,5,24,16,33,1,20,14,31,9,22,18,29,7,28,12,35,3,26]
    reds = {1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36}
    step = 360.0 / 37.0
    for i, num in enumerate(euro):
        a0 = i * step - 90.0
        a1 = (i + 1) * step - 90.0
        col = green if num == 0 else (red if num in reds else black)
        dr.pieslice((36, 36, 476, 476), a0, a1, fill=col, outline=gold, width=2)
        # Number near outer rim
        am = math.radians(0.5 * (a0 + a1))
        tx = cx + math.cos(am) * 188
        ty = cy + math.sin(am) * 188
        dr.text((tx, ty), str(num), fill=cream, font=load_font(15, True), anchor="mm")
    # Inner brass cone & turret
    dr.ellipse((136, 136, 376, 376), fill=(110, 62, 32), outline=gold, width=5)
    dr.ellipse((196, 196, 316, 316), fill=(228, 186, 82), outline=(255, 240, 178), width=4)
    for k in range(4):
        a = k * math.pi / 2.0
        dr.line([(cx - math.cos(a) * 58, cy - math.sin(a) * 58), (cx + math.cos(a) * 58, cy + math.sin(a) * 58)],
                fill=(252, 232, 150), width=8)
    dr.ellipse((238, 238, 274, 274), fill=(246, 218, 128), outline=(120, 88, 26), width=3)

    # --- Q2 TOP-RIGHT (512..1024, 0..512): SLOT MACHINE CABINET (left half) + 8-SYMBOL REEL STRIP (right half) ---
    # Cabinet trim & backlit marquee (x=512..768, y=0..512)
    dr.rectangle((512, 0, 768, 512), fill=(26, 20, 38))
    # Neon Vice Sunset marquee (y=0..160)
    dr.rectangle((522, 10, 758, 150), fill=(96, 22, 68), outline=gold, width=6)
    dr.text((640, 52), "VICE SUNSET", fill=(255, 220, 96), font=load_font(30, True), anchor="mm")
    dr.text((640, 104), "777  JACKPOT", fill=(255, 118, 198), font=load_font(28, True), anchor="mm")
    # Brushed gold/chrome cabinet side & front lower belly glass (y=165..512)
    dr.rectangle((522, 166, 758, 340), fill=(36, 28, 52), outline=gold, width=4)
    dr.text((640, 214), "TRIPLE 7  •  500x", fill=gold, font=load_font(20, True), anchor="mm")
    dr.text((640, 254), "DIAMOND  •  200x", fill=(140, 230, 255), font=load_font(20, True), anchor="mm")
    dr.text((640, 294), "GOLD BAR  •  50x", fill=cream, font=load_font(20, True), anchor="mm")
    dr.rectangle((522, 352, 758, 504), fill=(48, 20, 32), outline=gold, width=4)
    dr.text((640, 428), "INSERT CHIPS", fill=gold, font=load_font(24, True), anchor="mm")

    # 8-Symbol Vertical Reel Drum Strip (x=768..1024, y=0..512 -> 8 bands of 64px height!)
    # EXACT 1:1 ORDER WITH `SlotsEngine` in `vicefix_casino_games.hpp`:
    #   0=CHERRY, 1=PALM, 2=BAR, 3=BELL, 4=DIAMOND, 5=CROWN, 6=777 (Jackpot), 7=WILD!
    syms = [
        ("CHERRY", (196, 22, 48),  (255, 245, 232)),
        ("PALM",   (24, 152, 74),  (242, 255, 244)),
        ("BAR",    (30, 30, 36),   (242, 208, 92)),
        ("BELL",   (212, 164, 36), (255, 248, 228)),
        ("DIA",    (36, 172, 236), (242, 250, 255)),
        ("CROWN",  (156, 36, 196), (252, 242, 255)),
        ("777",    (220, 24, 34),  (255, 248, 228)),
        ("WILD",   (236, 118, 26), (255, 250, 224)),
    ]
    for i, (txt, fg, bgc) in enumerate(syms):
        y0 = i * 64
        dr.rectangle((772, y0 + 2, 1020, y0 + 62), fill=bgc, outline=(180, 158, 120), width=2)
        dr.text((896, y0 + 32), txt, fill=fg, font=load_font(38 if len(txt) <= 3 else 30, True), anchor="mm")

    # --- Q3 BOTTOM-LEFT (0..512, 512..1024): CASINO CHIPS & PLAQUES + IVORY BALL + DEALER BUTTON ---
    # 8 chip swatches in 4x2 grid (128x128 each)
    chips = [
        ("$5",    (194, 28, 36),   (248, 244, 232)),
        ("$25",   (24, 134, 64),   (248, 244, 232)),
        ("$100",  (24, 24, 30),    (234, 196, 86)),
        ("$500",  (118, 34, 156),  (248, 244, 232)),
        ("$10K",  (218, 174, 58),  (24, 20, 28)),
        ("$1M",   (204, 214, 228), (34, 42, 64)),
        ("$10M",  (32, 26, 46),    (246, 206, 98)),
        ("DEALER",(244, 240, 228), (22, 22, 28)),
    ]
    for idx, (lbl, col, acc) in enumerate(chips):
        gx = (idx % 4) * 128
        gy = 512 + (idx // 4) * 256
        # Top half (128x128): chip face disc
        dr.rectangle((gx, gy, gx + 128, gy + 128), fill=col)
        dr.ellipse((gx + 6, gy + 6, gx + 122, gy + 122), fill=col, outline=acc, width=6)
        for k in range(8):
            a = k * math.pi / 4.0
            dr.line([(gx + 64 + math.cos(a) * 44, gy + 64 + math.sin(a) * 44),
                     (gx + 64 + math.cos(a) * 58, gy + 64 + math.sin(a) * 58)], fill=acc, width=6)
        inner_bg = col if lbl == "DEALER" else acc
        inner_fg = acc if lbl == "DEALER" else col
        dr.ellipse((gx + 26, gy + 26, gx + 102, gy + 102), fill=inner_bg, outline=inner_fg, width=2)
        dr.text((gx + 64, gy + 64), lbl, fill=inner_fg, font=load_font(18 if lbl == "DEALER" else 20, True), anchor="mm")
        # Bottom half (128x128): striped chip stack side wall!
        dr.rectangle((gx, gy + 128, gx + 128, gy + 256), fill=col)
        for sy in range(gy + 128, gy + 256, 16):
            dr.line([(gx, sy), (gx + 128, sy)], fill=(20, 20, 24), width=2)
            for sx in range(gx + 8, gx + 128, 32):
                dr.rectangle((sx, sy + 2, sx + 12, sy + 14), fill=acc)

    # --- Q4 BOTTOM-RIGHT (512..1024, 512..1024): TRANSLUCENT RUBY CASINO DIE (1..6 pips) + IVORY BALL ---
    # 3x2 grid of die faces (1..6) each 168x168
    pip_coords = {
        1: [(0.5, 0.5)],
        2: [(0.25, 0.25), (0.75, 0.75)],
        3: [(0.25, 0.25), (0.5, 0.5), (0.75, 0.75)],
        4: [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)],
        5: [(0.25, 0.25), (0.75, 0.25), (0.5, 0.5), (0.25, 0.75), (0.75, 0.75)],
        6: [(0.25, 0.22), (0.75, 0.22), (0.25, 0.5), (0.75, 0.5), (0.25, 0.78), (0.75, 0.78)],
    }
    for fnum in range(1, 7):
        col_i = (fnum - 1) % 3
        row_i = (fnum - 1) // 3
        x0 = 516 + col_i * 168
        y0 = 516 + row_i * 168
        dr.rectangle((x0, y0, x0 + 164, y0 + 164), fill=(176, 18, 32), outline=(236, 98, 108), width=4)
        for px, py in pip_coords[fnum]:
            cxp = x0 + int(px * 164)
            cyp = y0 + int(py * 164)
            dr.ellipse((cxp - 16, cyp - 16, cxp + 16, cyp + 16), fill=(252, 250, 244))
    # Bottom strip (y=860..1024, x=512..1024): Craps ON/OFF Point Puck faces + Pearl Ivory Roulette Ball!
    # Left (516..676): White "ON" puck disc
    dr.rectangle((512, 860, 680, 1024), fill=(246, 244, 236))
    dr.ellipse((522, 868, 670, 1016), fill=(248, 246, 238), outline=(28, 28, 34), width=6)
    dr.text((596, 942), "ON", fill=(20, 20, 26), font=load_font(46, True), anchor="mm")
    # Middle (680..848): Obsidian "OFF" puck disc
    dr.rectangle((680, 860, 848, 1024), fill=(22, 22, 28))
    dr.ellipse((690, 868, 838, 1016), fill=(24, 24, 30), outline=(238, 234, 224), width=6)
    dr.text((764, 942), "OFF", fill=(248, 246, 238), font=load_font(42, True), anchor="mm")
    # Right (848..1024): Pearl ivory swatch (848..932) + 4 crisp diegetic 3D marker/lever swatches (934..1024)!
    dr.rectangle((848, 860, 932, 1024), fill=(248, 244, 232))  # Pearl Ivory (Roulette Ball)
    dr.rectangle((934, 860, 978, 940), fill=(255, 212, 68), outline=(255, 244, 178), width=4)  # Glowing Gold (Hover Ring / Aim Line)
    dr.rectangle((980, 860, 1024, 940), fill=(224, 28, 44), outline=(255, 140, 118), width=4)  # Glossy Ruby Crimson (Slot Knob / High Power)
    dr.rectangle((934, 942, 978, 1024), fill=(214, 220, 228), outline=(245, 248, 252), width=3) # Polished Chrome (Slot Lever Arm)
    dr.rectangle((980, 942, 1024, 1024), fill=(52, 232, 142), outline=(186, 255, 216), width=4) # Glowing Emerald (Pool Target Path / Soft Power)

    path = os.path.join(out_dir, "vf_cas_tex_wheel_slot_chips.png")
    add_subtle_grain(img, 3, 111).save(path)
    return path


# 12. Complete 52-Card + Ornate Card Back Atlas (8 cols x 7 rows inside 1024x1024!)
def gen_cards_atlas(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (246, 242, 232))
    dr = ImageDraw.Draw(img)
    cw, ch = 128, 146  # 8*128=1024, 7*146=1022
    ranks = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
    # suit 0=Spades, 1=Hearts, 2=Diamonds, 3=Clubs (exact match to vicefix_poker_engine.hpp!)
    suits = [
        ("S", (20, 22, 28)),
        ("H", (196, 22, 34)),
        ("D", (196, 22, 34)),
        ("C", (20, 22, 28)),
    ]
    f_corner = load_font(30, True)
    f_big = load_font(56, True)
    f_court = load_font(32, True)

    def draw_suit_icon(cx: float, cy: float, s_code: str, r: float, col):
        if s_code == "D":
            dr.polygon([(cx, cy - r), (cx + r * 0.78, cy), (cx, cy + r), (cx - r * 0.78, cy)], fill=col)
        elif s_code == "H":
            dr.ellipse((cx - r * 0.85, cy - r * 0.78, cx + r * 0.08, cy + r * 0.12), fill=col)
            dr.ellipse((cx - r * 0.08, cy - r * 0.78, cx + r * 0.85, cy + r * 0.12), fill=col)
            dr.polygon([(cx - r * 0.80, cy - r * 0.10), (cx + r * 0.80, cy - r * 0.10), (cx, cy + r * 0.95)], fill=col)
        elif s_code == "S":
            dr.polygon([(cx, cy - r * 0.95), (cx + r * 0.82, cy + r * 0.18), (cx - r * 0.82, cy + r * 0.18)], fill=col)
            dr.ellipse((cx - r * 0.82, cy - r * 0.08, cx + r * 0.06, cy + r * 0.68), fill=col)
            dr.ellipse((cx - r * 0.06, cy - r * 0.08, cx + r * 0.82, cy + r * 0.68), fill=col)
            dr.polygon([(cx, cy + r * 0.25), (cx + r * 0.36, cy + r * 0.95), (cx - r * 0.36, cy + r * 0.95)], fill=col)
        else:  # Clubs
            dr.ellipse((cx - r * 0.44, cy - r * 0.92, cx + r * 0.44, cy - r * 0.04), fill=col)
            dr.ellipse((cx - r * 0.88, cy - r * 0.20, cx - r * 0.02, cy + r * 0.64), fill=col)
            dr.ellipse((cx + r * 0.02, cy - r * 0.20, cx + r * 0.88, cy + r * 0.64), fill=col)
            dr.polygon([(cx, cy + r * 0.12), (cx + r * 0.36, cy + r * 0.95), (cx - r * 0.36, cy + r * 0.95)], fill=col)

    for idx in range(52):
        s_i = idx // 13
        r_i = idx % 13
        sc, col = suits[s_i]
        rk = ranks[r_i]
        gx = (idx % 8) * cw
        gy = (idx // 8) * ch
        dr.rounded_rectangle((gx + 3, gy + 3, gx + cw - 4, gy + ch - 4), radius=8,
                             fill=(252, 248, 240), outline=(186, 178, 162), width=2)
        # Top-left & bottom-right crisp corner indices (large enough to read clearly in 3D!)
        dr.text((gx + 24, gy + 24), rk, fill=col, font=f_corner, anchor="mm")
        draw_suit_icon(gx + 24, gy + 50, sc, 11, col)
        dr.text((gx + cw - 24, gy + ch - 24), rk, fill=col, font=f_corner, anchor="mm")
        # Big unmistakable center emblem
        if rk in ("J", "Q", "K"):
            dr.rounded_rectangle((gx + 34, gy + 30, gx + cw - 34, gy + ch - 30), radius=4,
                                 fill=(242, 232, 206), outline=(206, 168, 70), width=3)
            dr.text((gx + cw // 2, gy + ch // 2 - 12), rk, fill=col, font=f_court, anchor="mm")
            draw_suit_icon(gx + cw // 2, gy + ch // 2 + 22, sc, 16, col)
        elif rk == "A":
            draw_suit_icon(gx + cw // 2, gy + ch // 2, sc, 28, col)
        else:
            dr.text((gx + cw // 2 + 4, gy + ch // 2 - 14), rk, fill=col, font=f_big, anchor="mm")
            draw_suit_icon(gx + cw // 2 + 4, gy + ch // 2 + 28, sc, 17, col)

    # Cell 52 (col 4, row 6): Ornate Crimson & Gold Vice City Casino Card Back!
    bx = (52 % 8) * cw
    by = (52 // 8) * ch
    dr.rounded_rectangle((bx + 3, by + 3, bx + cw - 4, by + ch - 4), radius=8,
                         fill=(250, 246, 238), outline=(190, 180, 160), width=2)
    dr.rounded_rectangle((bx + 10, by + 10, bx + cw - 11, by + ch - 11), radius=5,
                         fill=(124, 16, 30), outline=(228, 190, 88), width=3)
    dr.rounded_rectangle((bx + 18, by + 18, bx + cw - 19, by + ch - 19), radius=3,
                         outline=(192, 152, 62), width=2)
    # Diamond lattice on card back
    for dy in range(by + 24, by + ch - 24, 16):
        for dx in range(bx + 24, bx + cw - 24, 16):
            dr.polygon([(dx, dy - 5), (dx + 5, dy), (dx, dy + 5), (dx - 5, dy)], fill=(162, 34, 48))
    dr.ellipse((bx + 40, by + 48, bx + 88, by + 98), fill=(28, 18, 34), outline=(238, 202, 98), width=3)
    dr.text((bx + 64, by + 73), "VC", fill=(246, 214, 112), font=load_font(22, True), anchor="mm")

    path = os.path.join(out_dir, "vf_cas_tex_cards_atlas.png")
    img.save(path)
    return path


# 13. American 38-Pocket Roulette (`0`/`00`) Wheel & Felt + Leonida Gold 5-Reel & Billionaire Diamond Vault Slot Skins!
def gen_roulette_us_and_slots(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (28, 24, 36))
    dr = ImageDraw.Draw(img)
    gold = (250, 214, 108)
    cream = (252, 248, 232)
    red = (224, 34, 44)
    black = (30, 30, 36)
    green = (34, 174, 82)

    # --- Q1 TOP-LEFT (0..512, 0..512): AMERICAN 38-POCKET ROULETTE ROTOR (0 & 00!) ---
    cx, cy = 256, 256
    dr.ellipse((12, 12, 500, 500), fill=(126, 68, 34), outline=gold, width=6)
    # Exact Las Vegas American Roulette order matching RouletteEngine::kAmerOrder (37 == "00")!
    amer = [
        0, 28, 9, 26, 30, 11, 7, 20, 32, 17, 5, 22, 34, 15, 3, 24, 36, 13, 1,
        37, 27, 10, 25, 29, 12, 8, 19, 31, 18, 6, 21, 33, 16, 4, 23, 35, 14, 2,
    ]
    reds = {1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36}
    step = 360.0 / 38.0
    for i, num in enumerate(amer):
        a0 = i * step - 90.0
        a1 = (i + 1) * step - 90.0
        col = green if (num == 0 or num == 37) else (red if num in reds else black)
        dr.pieslice((36, 36, 476, 476), a0, a1, fill=col, outline=gold, width=2)
        am = math.radians(0.5 * (a0 + a1))
        tx = cx + math.cos(am) * 188
        ty = cy + math.sin(am) * 188
        lbl = "00" if num == 37 else str(num)
        dr.text((tx, ty), lbl, fill=cream, font=load_font(14, True), anchor="mm")
    dr.ellipse((136, 136, 376, 376), fill=(110, 62, 32), outline=gold, width=5)
    dr.ellipse((196, 196, 316, 316), fill=(228, 186, 82), outline=(255, 240, 178), width=4)
    for k in range(4):
        a = k * math.pi / 2.0
        dr.line([(cx - math.cos(a) * 58, cy - math.sin(a) * 58), (cx + math.cos(a) * 58, cy + math.sin(a) * 58)],
                fill=(252, 232, 150), width=8)
    dr.ellipse((238, 238, 274, 274), fill=(246, 218, 128), outline=(120, 88, 26), width=3)

    # --- Q2 TOP-RIGHT (512..1024, 0..512): AMERICAN ROULETTE FELT (SPLIT 0 & 00!) ---
    dr.rectangle((512, 0, 1024, 512), fill=(28, 144, 76))
    gx0, gy0 = 558, 68
    cw, ch = 32, 64
    # Split 0 (top half) and 00 (bottom half) green boxes!
    dr.rectangle((gx0 - 40, gy0, gx0, gy0 + 96), fill=green, outline=gold, width=3)
    dr.text((gx0 - 20, gy0 + 48), "0", fill=cream, font=load_font(24, True), anchor="mm")
    dr.rectangle((gx0 - 40, gy0 + 96, gx0, gy0 + 192), fill=green, outline=gold, width=3)
    dr.text((gx0 - 20, gy0 + 144), "00", fill=cream, font=load_font(22, True), anchor="mm")
    f_num = load_font(16, True)
    for col in range(12):
        for row in range(3):
            num = col * 3 + (3 - row)
            x0 = gx0 + col * cw
            y0 = gy0 + row * ch
            dr.rectangle((x0, y0, x0 + cw, y0 + ch), outline=gold, width=2)
            bgc = red if num in reds else black
            dr.ellipse((x0 + 3, y0 + 10, x0 + cw - 3, y0 + ch - 10), fill=bgc)
            dr.text((x0 + cw // 2, y0 + ch // 2), str(num), fill=cream, font=f_num, anchor="mm")
    oy = gy0 + 3 * ch
    for i, lbl in enumerate(["1st 12", "2nd 12", "3rd 12"]):
        dr.rectangle((gx0 + i * 128, oy, gx0 + (i + 1) * 128, oy + 46), outline=gold, width=2)
        dr.text((gx0 + i * 128 + 64, oy + 23), lbl, fill=cream, font=load_font(18, True), anchor="mm")
    oy2 = oy + 46
    for i, (lbl, fc) in enumerate([("1-18", None), ("EVEN", None), ("RED", red), ("BLK", black), ("ODD", None), ("19-36", None)]):
        dr.rectangle((gx0 + i * 64, oy2, gx0 + (i + 1) * 64, oy2 + 52), fill=fc, outline=gold, width=2)
        dr.text((gx0 + i * 64 + 32, oy2 + 26), lbl, fill=cream, font=load_font(14, True), anchor="mm")
    dr.rectangle((512, 464, 1024, 512), fill=(58, 30, 18))
    dr.line([(512, 464), (1024, 464)], fill=gold, width=3)

    # --- Q3 BOTTOM-LEFT (0..512, 512..1024): LEONIDA GOLD MEGAWAYS 5-REEL SLOT CABINET SKIN ---
    dr.rectangle((0, 512, 512, 1024), fill=(38, 26, 12))
    dr.rectangle((14, 522, 498, 662), fill=(116, 74, 14), outline=gold, width=6)
    dr.text((256, 566), "LEONIDA GOLD", fill=(255, 236, 132), font=load_font(38, True), anchor="mm")
    dr.text((256, 618), "5-REEL MEGAWAYS", fill=cream, font=load_font(26, True), anchor="mm")
    dr.rectangle((14, 678, 498, 852), fill=(48, 34, 16), outline=gold, width=4)
    dr.text((256, 722), "4x 777  •  MEGA JACKPOT", fill=(255, 224, 96), font=load_font(24, True), anchor="mm")
    dr.text((256, 766), "3x CROWN  •  +3 FREE SPINS", fill=(238, 174, 255), font=load_font(22, True), anchor="mm")
    dr.text((256, 810), "WILD SUBSTITUTES ALL LINES", fill=cream, font=load_font(20, True), anchor="mm")
    dr.rectangle((14, 864, 498, 1014), fill=(66, 44, 14), outline=gold, width=4)
    dr.text((256, 938), "5-REEL PROGRESSIVE", fill=gold, font=load_font(28, True), anchor="mm")

    # --- Q4 BOTTOM-RIGHT (512..1024, 512..1024): BILLIONAIRE DIAMOND VAULT VIP SLOT CABINET SKIN ---
    dr.rectangle((512, 512, 1024, 1024), fill=(12, 22, 42))
    dr.rectangle((526, 522, 1010, 662), fill=(16, 48, 92), outline=(146, 226, 255), width=6)
    dr.text((768, 566), "DIAMOND VAULT", fill=(186, 242, 255), font=load_font(36, True), anchor="mm")
    dr.text((768, 618), "SOVEREIGN HIGH LIMIT", fill=gold, font=load_font(24, True), anchor="mm")
    dr.rectangle((526, 678, 1010, 852), fill=(18, 32, 58), outline=gold, width=4)
    dr.text((768, 722), "TRIPLE 777  •  MEGA JACKPOT", fill=gold, font=load_font(22, True), anchor="mm")
    dr.text((768, 766), "TRIPLE WILD  •  250x", fill=(146, 226, 255), font=load_font(22, True), anchor="mm")
    dr.text((768, 810), "STAKES UP TO $1,000,000", fill=cream, font=load_font(20, True), anchor="mm")
    dr.rectangle((526, 864, 1010, 1014), fill=(22, 40, 74), outline=(146, 226, 255), width=4)
    dr.text((768, 938), "VIP SOVEREIGN CLUB", fill=(186, 242, 255), font=load_font(26, True), anchor="mm")

    path = os.path.join(out_dir, "vf_cas_tex_roulette_us.png")
    add_subtle_grain(img, 3, 113).save(path)
    return path


def generate_all_textures(out_dir: str) -> dict[str, str]:
    os.makedirs(out_dir, exist_ok=True)
    return {
        "vf_cas_tex_marble_foyer":     gen_marble_foyer(out_dir),
        "vf_cas_tex_carpet_main":      gen_carpet_main(out_dir),
        "vf_cas_tex_carpet_vip":       gen_carpet_vip(out_dir),
        "vf_cas_tex_wall_luxury":      gen_wall_luxury(out_dir),
        "vf_cas_tex_wall_vip":         gen_wall_vip(out_dir),
        "vf_cas_tex_ceiling_gold":     gen_ceiling_gold(out_dir),
        "vf_cas_tex_vault_steel":      gen_vault_steel(out_dir),
        "vf_cas_tex_felt_poker":       gen_felt_poker(out_dir, vip=False),
        "vf_cas_tex_felt_poker_vip":   gen_felt_poker(out_dir, vip=True),
        "vf_cas_tex_felt_tables":      gen_felt_tables_atlas(out_dir),
        "vf_cas_tex_wheel_slot_chips": gen_wheel_slot_chips_atlas(out_dir),
        "vf_cas_tex_cards_atlas":      gen_cards_atlas(out_dir),
        "vf_cas_tex_roulette_us":      gen_roulette_us_and_slots(out_dir),
        "vf_cas_pbr_flat_normal":      gen_pbr_flat_normal(out_dir),
        "vf_cas_pbr_satin_spec":       gen_pbr_satin_spec(out_dir),
        "vf_cas_pbr_flat_detail":      gen_pbr_flat_detail(out_dir),
    }


if __name__ == "__main__":
    import sys
    out = sys.argv[1] if len(sys.argv) > 1 else "textures_out"
    res = generate_all_textures(out)
    print(f"Generated {len(res)} 1024x1024 luxury Vice City Casino textures in {out}")
