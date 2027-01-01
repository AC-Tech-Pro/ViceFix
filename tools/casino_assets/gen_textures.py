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


# 1. Grand Foyer Floor: Polished Obsidian & Cream Italian Marble + Gold Art Deco Sunburst
def gen_marble_foyer(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (22, 20, 26))
    dr = ImageDraw.Draw(img)
    gold = (212, 174, 82)
    gold_hi = (242, 212, 125)
    cream = (224, 216, 202)
    obsidian = (24, 22, 30)
    slate = (38, 34, 46)

    # Diagonal checkered luxury marble slabs (128px tiles)
    step = 128
    for gy in range(0, SZ, step):
        for gx in range(0, SZ, step):
            is_light = ((gx // step + gy // step) % 2) == 0
            base = (196, 188, 174) if is_light else obsidian
            dr.rectangle((gx + 3, gy + 3, gx + step - 4, gy + step - 4), fill=base, outline=gold, width=2)
            # Subtle marble veining
            rng = random.Random(gx * 17 + gy * 31)
            vein_col = (165, 155, 142) if is_light else (58, 52, 66)
            for _ in range(4):
                x0 = gx + rng.randint(8, step - 8)
                y0 = gy + rng.randint(8, step - 8)
                pts = [(x0, y0)]
                for _ in range(5):
                    x0 = max(gx + 5, min(gx + step - 5, x0 + rng.randint(-28, 28)))
                    y0 = max(gy + 5, min(gy + step - 5, y0 + rng.randint(-28, 28)))
                    pts.append((x0, y0))
                dr.line(pts, fill=vein_col, width=2)
            # Corner gold diamond inlays
            dr.polygon([(gx, gy - 8), (gx + 8, gy), (gx, gy + 8), (gx - 8, gy)], fill=gold)

    # Central Art Deco Sunburst Medallion
    cx, cy = SZ // 2, SZ // 2
    dr.ellipse((cx - 260, cy - 260, cx + 260, cy + 260), fill=obsidian, outline=gold_hi, width=10)
    dr.ellipse((cx - 236, cy - 236, cx + 236, cy + 236), fill=(94, 18, 30), outline=gold, width=4)
    # 24 golden sunburst rays
    for i in range(24):
        a = i * math.pi / 12.0
        a1 = a - 0.05
        a2 = a + 0.05
        r_out = 226 if (i % 2 == 0) else 190
        p0 = (cx + math.cos(a) * r_out, cy + math.sin(a) * r_out)
        p1 = (cx + math.cos(a1) * 115, cy + math.sin(a1) * 115)
        p2 = (cx + math.cos(a2) * 115, cy + math.sin(a2) * 115)
        dr.polygon([p0, p1, p2], fill=gold if i % 2 == 0 else (155, 118, 48))
    dr.ellipse((cx - 122, cy - 122, cx + 122, cy + 122), fill=slate, outline=gold_hi, width=6)
    f1 = load_font(38, True)
    f2 = load_font(32, True)
    dr.text((cx, cy - 24), "VICE CITY", fill=gold_hi, font=f1, anchor="mm")
    dr.text((cx, cy + 24), "CASINO", fill=cream, font=f2, anchor="mm")

    path = os.path.join(out_dir, "vf_cas_tex_marble_foyer.png")
    add_subtle_grain(img, 4, 101).save(path)
    return path


# 2. Main Gaming Hall Carpet: Royal Crimson, Burgundy & Antique Gold Art Deco Geometry
def gen_carpet_main(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (86, 14, 24))
    dr = ImageDraw.Draw(img)
    deep = (64, 10, 18)
    gold = (196, 154, 66)
    gold_dim = (138, 96, 36)
    plum = (52, 14, 34)

    # Repeating 128px Art Deco fan & diamond motif
    cell = 128
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            mx, my = cx + cell // 2, cy + cell // 2
            dr.rectangle((cx + 2, cy + 2, cx + cell - 2, cy + cell - 2), fill=(82, 13, 23), outline=deep, width=3)
            # Diamond medallion
            dr.polygon([(mx, cy + 8), (cx + cell - 8, my), (mx, cy + cell - 8), (cx + 8, my)],
                       fill=plum, outline=gold, width=3)
            dr.polygon([(mx, cy + 24), (cx + cell - 24, my), (mx, cy + cell - 24), (cx + 24, my)],
                       fill=(96, 18, 28), outline=gold_dim, width=2)
            # Art Deco corner chevrons
            for dx, dy in [(-1, -1), (1, -1), (-1, 1), (1, 1)]:
                x0 = mx + dx * 48
                y0 = my + dy * 48
                dr.line([(x0, my + dy * 28), (x0, y0), (mx + dx * 28, y0)], fill=gold, width=2)
            # Center gold rosette
            dr.ellipse((mx - 12, my - 12, mx + 12, my + 12), fill=gold, outline=deep, width=2)

    path = os.path.join(out_dir, "vf_cas_tex_carpet_main.png")
    add_subtle_grain(img, 8, 102).save(path)
    return path


# 3. VIP Billionaires' Salon Carpet: Sovereign Obsidian, Deep Emerald & Champagne Gold
def gen_carpet_vip(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (14, 34, 28))
    dr = ImageDraw.Draw(img)
    emerald = (18, 52, 40)
    dark = (10, 22, 20)
    gold = (222, 186, 92)
    brass = (158, 124, 54)

    cell = 128
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            mx, my = cx + cell // 2, cy + cell // 2
            dr.rectangle((cx, cy, cx + cell, cy + cell), fill=dark, outline=brass, width=2)
            # Interlocking octagons + gold filigree
            r = 54
            oct_pts = [(mx + r * math.cos(i * math.pi / 4 + math.pi / 8),
                        my + r * math.sin(i * math.pi / 4 + math.pi / 8)) for i in range(8)]
            dr.polygon(oct_pts, fill=emerald, outline=gold, width=3)
            r2 = 30
            oct2 = [(mx + r2 * math.cos(i * math.pi / 4),
                     my + r2 * math.sin(i * math.pi / 4)) for i in range(8)]
            dr.polygon(oct2, fill=dark, outline=brass, width=2)
            dr.ellipse((mx - 10, my - 10, mx + 10, my + 10), fill=gold)

    path = os.path.join(out_dir, "vf_cas_tex_carpet_vip.png")
    add_subtle_grain(img, 7, 103).save(path)
    return path


# 4. Main Luxury Wall: Fluted Walnut Wainscoting + Warm Cream/Taupe Art Deco Panels + Brass Trim
def gen_wall_luxury(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (54, 34, 24))
    dr = ImageDraw.Draw(img)
    gold = (214, 174, 78)
    gold_dk = (140, 106, 40)
    walnut_a = (62, 36, 22)
    walnut_b = (44, 24, 14)
    plaster = (186, 170, 148)
    plaster_sh = (158, 142, 120)

    # Bottom 35% (y=660..1024): Dark fluted walnut wainscoting + marble baseboard
    dr.rectangle((0, 660, SZ, SZ), fill=walnut_a)
    for x in range(0, SZ, 16):
        dr.rectangle((x, 680, x + 7, 960), fill=walnut_b)
        dr.line([(x + 8, 680), (x + 8, 960)], fill=(78, 48, 30), width=1)
    # Dark obsidian baseboard (y=960..1024)
    dr.rectangle((0, 960, SZ, SZ), fill=(26, 22, 28))
    dr.rectangle((0, 956, SZ, 966), fill=gold)
    # Chair rail brass band (y=648..676)
    dr.rectangle((0, 648, SZ, 676), fill=walnut_b)
    dr.rectangle((0, 650, SZ, 658), fill=gold)
    dr.rectangle((0, 670, SZ, 676), fill=gold_dk)

    # Upper 60% (y=80..648): Warm Art Deco plaster wall with framed velvet/gold recessed bays
    dr.rectangle((0, 80, SZ, 648), fill=plaster)
    for bx in range(0, SZ, 256):
        # Vertical brass fluted pilaster every 256px
        dr.rectangle((bx, 80, bx + 28, 648), fill=walnut_b, outline=gold, width=2)
        dr.line([(bx + 14, 80), (bx + 14, 648)], fill=gold, width=3)
        # Framed decorative panel
        dr.rectangle((bx + 46, 128, bx + 238, 608), fill=(110, 26, 36), outline=gold, width=4)
        dr.rectangle((bx + 58, 140, bx + 226, 596), fill=(92, 20, 30), outline=gold_dk, width=2)
        # Art Deco gold fan at top of each panel
        cx = bx + 142
        for k in range(-3, 4):
            ang = -math.pi / 2 + k * 0.24
            dr.line([(cx, 240), (cx + math.cos(ang) * 72, 240 + math.sin(ang) * 72)], fill=gold, width=3)
        dr.arc((cx - 72, 168, cx + 72, 312), 195, 345, fill=gold, width=3)
        # Warm brass sconce glow in center
        dr.ellipse((cx - 18, 340, cx + 18, 396), fill=(248, 226, 152), outline=gold, width=3)
        dr.rectangle((cx - 8, 396, cx + 8, 430), fill=gold)

    # Top crown molding (y=0..80)
    dr.rectangle((0, 0, SZ, 80), fill=walnut_b)
    dr.rectangle((0, 68, SZ, 82), fill=gold)
    dr.rectangle((0, 18, SZ, 28), fill=gold_dk)
    # Repeating gold dentils along crown
    for x in range(8, SZ, 32):
        dr.rectangle((x, 36, x + 16, 60), fill=gold)

    path = os.path.join(out_dir, "vf_cas_tex_wall_luxury.png")
    add_subtle_grain(img, 5, 104).save(path)
    return path


# 5. VIP Salon Wall: Nero Marquina Black Marble + Gilded Art Deco Columns & Sovereign Crest
def gen_wall_vip(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (18, 18, 24))
    dr = ImageDraw.Draw(img)
    gold = (232, 194, 94)
    gold_dk = (148, 114, 44)
    rng = random.Random(505)

    # White/gold diagonal marble veins on obsidian stone
    for _ in range(38):
        x0 = rng.randint(0, SZ)
        y0 = rng.randint(80, 960)
        pts = [(x0, y0)]
        for _ in range(8):
            x0 += rng.randint(-45, 55)
            y0 += rng.randint(-30, 50)
            pts.append((x0, y0))
        dr.line(pts, fill=(46, 42, 52), width=2)
        if rng.random() < 0.35:
            dr.line(pts, fill=(108, 86, 42), width=1)

    # Fluted gold pilasters + emerald silk inset arches
    for bx in range(0, SZ, 256):
        dr.rectangle((bx, 70, bx + 32, 960), fill=(28, 24, 30), outline=gold, width=3)
        for fx in range(bx + 8, bx + 28, 8):
            dr.line([(fx, 70), (fx, 960)], fill=gold_dk, width=2)
        # Emerald silk inset bay
        dr.rectangle((bx + 54, 140, bx + 234, 880), fill=(14, 42, 34), outline=gold, width=4)
        # Sunray gold lines inside bay
        cx, cy = bx + 144, 510
        for i in range(16):
            a = i * math.pi / 8.0
            dr.line([(cx, cy), (cx + math.cos(a) * 80, cy + math.sin(a) * 180)], fill=gold_dk, width=2)
        dr.ellipse((cx - 34, cy - 34, cx + 34, cy + 34), fill=(22, 20, 26), outline=gold, width=4)

    # Crown & baseboard
    dr.rectangle((0, 0, SZ, 76), fill=(24, 20, 26))
    dr.rectangle((0, 64, SZ, 78), fill=gold)
    dr.rectangle((0, 956, SZ, SZ), fill=(16, 14, 20))
    dr.rectangle((0, 952, SZ, 962), fill=gold)

    path = os.path.join(out_dir, "vf_cas_tex_wall_vip.png")
    add_subtle_grain(img, 4, 105).save(path)
    return path


# 6. Gilded Coffered Casino Ceiling with Warm Champagne Cove Glow
def gen_ceiling_gold(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (44, 34, 30))
    dr = ImageDraw.Draw(img)
    gold = (218, 178, 84)
    cove = (248, 224, 158)
    plaster = (196, 182, 158)
    beam = (54, 34, 24)

    # 4x4 coffered ceiling bays
    cell = 256
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            dr.rectangle((cx, cy, cx + cell, cy + cell), fill=beam, outline=gold, width=4)
            # Warm recessed cove glow frame
            dr.rectangle((cx + 22, cy + 22, cx + cell - 22, cy + cell - 22), fill=cove, outline=gold, width=3)
            dr.rectangle((cx + 36, cy + 36, cx + cell - 36, cy + cell - 36), fill=plaster, outline=gold, width=3)
            # Center gold medallion rosette (chandelier mount!)
            mx, my = cx + cell // 2, cy + cell // 2
            dr.ellipse((mx - 42, my - 42, mx + 42, my + 42), fill=(110, 24, 34), outline=gold, width=4)
            dr.ellipse((mx - 18, my - 18, mx + 18, my + 18), fill=cove, outline=gold, width=2)

    path = os.path.join(out_dir, "vf_cas_tex_ceiling_gold.png")
    add_subtle_grain(img, 4, 106).save(path)
    return path


# 7. Back-of-House Architectural Slate & Brushed Antique-Brass Paneling (Luxury, ZERO Hazard Stripes!)
def gen_vault_steel(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (44, 48, 56))
    dr = ImageDraw.Draw(img)
    brass = (182, 148, 76)
    brass_dk = (118, 94, 46)
    # Sleek charcoal architectural slate & satin bronze-framed panels
    for y in range(0, SZ, 256):
        for x in range(0, SZ, 256):
            dr.rectangle((x + 3, y + 3, x + 253, y + 253), fill=(52, 56, 66), outline=(30, 34, 42), width=4)
            dr.rectangle((x + 12, y + 12, x + 244, y + 244), outline=(70, 76, 88), width=2)
            dr.rectangle((x + 18, y + 18, x + 238, y + 238), outline=brass_dk, width=1)
    # Subtle brushed antique-brass plinth trim along bottom 28px (no yellow/black caution stripes!)
    dr.rectangle((0, SZ - 28, SZ, SZ), fill=(34, 36, 44))
    dr.rectangle((0, SZ - 32, SZ, SZ - 26), fill=brass)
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
    # Right (848..1024): Pure pearl ivory swatch for Roulette Ball
    dr.rectangle((848, 860, 1024, 1024), fill=(248, 244, 232))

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
