#!/usr/bin/env python3
"""VicePlus — Photorealistic 2048x2048 Luxury Art Deco Vice City Casino PBR Texture Suite.

Generates high-craft procedural 2048x2048 diffuse albedo textures (using organic multi-octave
NumPy fBm veining, woven velvet/baize micro-grain, real fluted walnut grain, supersampled
cards & chips, and dedicated non-repeating Grand Foyer compass medallion) PLUS paired
1024x1024 tangent-space normal maps (`BumpTex`) and PBR roughness/metallic maps (`SpecularTex`)
for every major architectural & gaming surface!

All normalized (0..1, 0..1) UV atlas regions remain 100.0% identical to `gen_meshes.py`.
"""
from __future__ import annotations

import math
import os
import random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SZ = 2048
PBR_SZ = 1024

# Slot 37 is double zero. The mesh labels and the painted pockets must
# use the same clockwise ordering as RouletteEngine::pocket_world_angle.
EURO_ORDER = [0,32,15,19,4,21,2,25,17,34,6,27,13,36,11,30,8,23,10,5,24,16,33,1,20,14,31,9,22,18,29,7,28,12,35,3,26]
AMER_ORDER = [
    0, 28, 9, 26, 30, 11, 7, 20, 32, 17, 5, 22, 34, 15, 3, 24, 36, 13, 1,
    37, 27, 10, 25, 29, 12, 8, 19, 31, 18, 6, 21, 33, 16, 4, 23, 35, 14, 2,
]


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


# ---------------------------------------------------------------------------
# Fast Vectorized Tileable fBm / Marble / Normal-Map Helpers (NumPy)
# ---------------------------------------------------------------------------
def _tileable_value_noise(size: int, grid: int, rng: np.random.Generator) -> np.ndarray:
    """Smooth bilinear/cubic-interpolated tileable 2D value noise in [0, 1]."""
    g = rng.random((grid, grid), dtype=np.float32)
    coords = np.linspace(0.0, grid, size, endpoint=False, dtype=np.float32)
    x0 = np.floor(coords).astype(np.int32)
    x1 = (x0 + 1) % grid
    fx = coords - x0
    # Quintic smoothstep for zero grid creases
    sx = fx * fx * fx * (fx * (fx * 6.0 - 15.0) + 10.0)
    sy = sx[:, None]
    sx = sx[None, :]
    c00 = g[x0[:, None], x0[None, :]]
    c10 = g[x0[:, None], x1[None, :]]
    c01 = g[x1[:, None], x0[None, :]]
    c11 = g[x1[:, None], x1[None, :]]
    top = c00 + (c10 - c00) * sx
    bot = c01 + (c11 - c01) * sx
    return top + (bot - top) * sy


def tileable_fbm(size: int, base_grid: int = 8, octaves: int = 5, seed: int = 1) -> np.ndarray:
    """Tileable multi-octave fBm normalized to [0, 1]."""
    rng = np.random.default_rng(seed)
    acc = np.zeros((size, size), dtype=np.float32)
    amp = 0.5
    tot = 0.0
    g = base_grid
    for _ in range(octaves):
        if g > size:
            break
        acc += _tileable_value_noise(size, g, rng) * amp
        tot += amp
        amp *= 0.5
        g *= 2
    return acc / max(tot, 1e-6)


def add_subtle_grain(img: Image.Image, amp: float = 3.5, seed: int = 42) -> Image.Image:
    """Fast NumPy tileable fine photographic grain."""
    rng = np.random.default_rng(seed)
    arr = np.asarray(img, dtype=np.float32)
    h, w = arr.shape[:2]
    # 128x128 tileable Gaussian noise
    tile = rng.normal(0.0, amp, (128, 128, 1)).astype(np.float32)
    noise = np.tile(tile, ((h + 127) // 128, (w + 127) // 128, 1))[:h, :w, :]
    out = np.clip(arr + noise, 0.0, 255.0).astype(np.uint8)
    return Image.fromarray(out, "RGB")


def height_to_normal(height: np.ndarray, strength: float = 2.5) -> Image.Image:
    """Convert a tileable float32 heightmap [0..1] into a DirectX tangent-space normal map RGB."""
    h = height.astype(np.float32)
    # Periodic Sobel derivatives so normals tile seamlessly across edges!
    dx = (
        np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)
        + 0.5 * (np.roll(np.roll(h, -1, axis=1), -1, axis=0) - np.roll(np.roll(h, 1, axis=1), -1, axis=0))
        + 0.5 * (np.roll(np.roll(h, -1, axis=1),  1, axis=0) - np.roll(np.roll(h, 1, axis=1),  1, axis=0))
    ) * (0.25 * strength)
    dy = (
        np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)
        + 0.5 * (np.roll(np.roll(h, -1, axis=0), -1, axis=1) - np.roll(np.roll(h, 1, axis=0), -1, axis=1))
        + 0.5 * (np.roll(np.roll(h, -1, axis=0),  1, axis=1) - np.roll(np.roll(h, 1, axis=0),  1, axis=1))
    ) * (0.25 * strength)
    nx = -dx
    ny = -dy
    nz = np.ones_like(h, dtype=np.float32)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([(nx * inv) * 0.5 + 0.5, (ny * inv) * 0.5 + 0.5, (nz * inv) * 0.5 + 0.5], axis=-1)
    return Image.fromarray(np.clip(rgb * 255.0, 0.0, 255.0).astype(np.uint8), "RGB")


def save_normal_and_spec(out_dir: str, stem: str, height: np.ndarray, spec_rgb: np.ndarray, strength: float = 2.6) -> tuple[str, str]:
    n_img = height_to_normal(height, strength=strength)
    if n_img.size != (PBR_SZ, PBR_SZ):
        n_img = n_img.resize((PBR_SZ, PBR_SZ), Image.Resampling.LANCZOS)
    s_img = Image.fromarray(np.clip(spec_rgb, 0, 255).astype(np.uint8), "RGB")
    if s_img.size != (PBR_SZ, PBR_SZ):
        s_img = s_img.resize((PBR_SZ, PBR_SZ), Image.Resampling.LANCZOS)
    np_path = os.path.join(out_dir, f"vf_cas_norm_{stem}.png")
    sp_path = os.path.join(out_dir, f"vf_cas_spec_{stem}.png")
    n_img.save(np_path)
    s_img.save(sp_path)
    return np_path, sp_path


def _marble_vein_field(size: int, seed: int, freq: float = 6.0, warp: float = 3.2) -> tuple[np.ndarray, np.ndarray]:
    """Domain-warped organic Calacatta/Nero Marquina primary & secondary mineral veins in [0, 1]."""
    f1 = tileable_fbm(size, base_grid=6, octaves=5, seed=seed)
    f2 = tileable_fbm(size, base_grid=12, octaves=4, seed=seed + 37)
    y, x = np.mgrid[0:size, 0:size].astype(np.float32) / float(size)
    phase = (x * 1.0 + y * 0.72) * (math.tau * freq) + f1 * (math.tau * warp) + f2 * 2.2
    # Sharp natural ridge cracks via abs(sin) raised to a crisp power
    ridge_pri = np.power(1.0 - np.abs(np.sin(phase)), 10.0)
    phase2 = (x * 0.65 - y * 1.15) * (math.tau * (freq * 1.4)) + f2 * (math.tau * (warp * 0.9))
    ridge_sec = np.power(1.0 - np.abs(np.sin(phase2)), 14.0) * 0.65
    cloud = np.clip((f1 - 0.35) * 1.5, 0.0, 1.0)
    return np.clip(ridge_pri + ridge_sec * 0.6, 0.0, 1.0), cloud


# ---------------------------------------------------------------------------
# 1. Grand Foyer Floor: PURE Seamless Calacatta Gold & Nero Marquina Marble
#    (ZERO repeating medallion — medallion is now its own non-repeating centerpiece!)
# ---------------------------------------------------------------------------
def gen_marble_foyer(out_dir: str) -> tuple[str, str, str]:
    veins_w, cloud_w = _marble_vein_field(SZ, seed=101, freq=4.0, warp=2.4)
    veins_b, cloud_b = _marble_vein_field(SZ, seed=202, freq=4.5, warp=2.6)

    # 8x8 luxury stone slabs (256px per tile at 2048px -> 35cm real slabs at u_tile=2.8m!)
    step = SZ // 8
    yy, xx = np.mgrid[0:SZ, 0:SZ]
    tx = (xx // step)
    ty = (yy // step)
    lx = xx % step
    ly = yy % step
    is_light = ((tx + ty) % 2) == 0

    # Subtle per-slab organic color tone variation so slabs look cut from real quarry blocks
    rng_slab = np.random.default_rng(109)
    slab_tint = rng_slab.uniform(-6.0, 6.0, (8, 8, 3)).astype(np.float32)
    tint_px = slab_tint[ty, tx]

    # Calacatta Cream-Gold marble base with soft mineral clouds & warm gold-taupe organic veins
    cal = np.zeros((SZ, SZ, 3), dtype=np.float32)
    cal[..., 0] = 224.0 - cloud_w * 18.0 - veins_w * 64.0
    cal[..., 1] = 216.0 - cloud_w * 20.0 - veins_w * 68.0
    cal[..., 2] = 202.0 - cloud_w * 24.0 - veins_w * 74.0
    # Warm champagne-gold mineral shimmer inside deepest veins
    gold_v = np.power(veins_w, 2.5)
    cal[..., 0] += gold_v * 32.0
    cal[..., 1] += gold_v * 18.0
    cal[..., 2] -= gold_v * 12.0

    # Nero Marquina Obsidian marble with crisp pearl & antique-gold calcite veins
    nero = np.zeros((SZ, SZ, 3), dtype=np.float32)
    nero[..., 0] = 22.0 + cloud_b * 10.0 + veins_b * 96.0
    nero[..., 1] = 21.0 + cloud_b * 9.0  + veins_b * 88.0
    nero[..., 2] = 27.0 + cloud_b * 12.0 + veins_b * 80.0
    gold_vb = np.power(veins_b, 2.8)
    nero[..., 0] += gold_vb * 54.0
    nero[..., 1] += gold_vb * 36.0
    nero[..., 2] -= gold_vb * 10.0

    col = np.where(is_light[..., None], cal, nero) + tint_px

    # Heightmap & PBR Specular/Roughness map (R=Spec/Metal, G=Roughness, B=Fresnel/Metal)
    # Mirror-polished marble: low roughness (~36), dielectric (R=56, B=24)
    height = np.full((SZ, SZ), 0.72, dtype=np.float32) + (cloud_w * 0.03 - veins_w * 0.04)
    spec = np.zeros((SZ, SZ, 3), dtype=np.float32)
    spec[..., 0] = np.where(is_light, 56.0, 64.0)
    spec[..., 1] = np.where(is_light, 38.0 + veins_w * 28.0, 32.0 + veins_b * 26.0)
    spec[..., 2] = 26.0

    # Precision tile grout & double brushed-brass inlay strips
    edge_d = np.minimum(np.minimum(lx, step - 1 - lx), np.minimum(ly, step - 1 - ly))
    grout = edge_d <= 2
    brass_outer = (edge_d >= 3) & (edge_d <= 6)
    bevel_in = (edge_d >= 7) & (edge_d <= 10)
    brass_inner = (edge_d == 15) | (edge_d == 16)

    col[grout] = (18.0, 16.0, 22.0)
    height[grout] = 0.20
    spec[grout] = (24.0, 220.0, 14.0)

    col[brass_outer] = (214.0, 174.0, 82.0)
    height[brass_outer] = 0.78
    spec[brass_outer] = (224.0, 48.0, 200.0)

    height[bevel_in] = 0.68
    col[brass_inner] = (158.0, 124.0, 52.0)
    height[brass_inner] = 0.75
    spec[brass_inner] = (206.0, 58.0, 180.0)

    # Corner Art Deco inlaid brushed-brass diamonds at tile intersections
    dx_c = np.minimum(lx, step - lx)
    dy_c = np.minimum(ly, step - ly)
    manh = dx_c + dy_c
    dia_out = manh <= 22
    dia_mid = manh <= 18
    dia_hi = manh <= 9
    col[dia_out] = (132.0, 98.0, 36.0)
    col[dia_mid] = (222.0, 182.0, 86.0)
    col[dia_hi] = (248.0, 220.0, 134.0)
    height[dia_out] = 0.80
    height[dia_hi] = 0.86
    spec[dia_out] = (232.0, 44.0, 210.0)

    img = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB")
    diff_path = os.path.join(out_dir, "vf_cas_tex_marble_foyer.png")
    add_subtle_grain(img, 2.5, 101).save(diff_path)
    n_path, s_path = save_normal_and_spec(out_dir, "marble_foyer", height[::2, ::2], spec[::2, ::2], strength=3.2)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 1b. NEW Dedicated Non-Repeating Grand Foyer "VICE CITY CASINO" Medallion!
# ---------------------------------------------------------------------------
def gen_foyer_medallion(out_dir: str) -> tuple[str, str, str]:
    veins, cloud = _marble_vein_field(SZ, seed=117, freq=3.0, warp=2.1)
    bg = np.zeros((SZ, SZ, 3), dtype=np.float32)
    bg[..., 0] = 20.0 + cloud * 10.0 + veins * 68.0
    bg[..., 1] = 19.0 + cloud * 9.0 + veins * 62.0
    bg[..., 2] = 26.0 + cloud * 12.0 + veins * 58.0
    img = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8), "RGB")
    dr = ImageDraw.Draw(img)

    # Height & metallic mask overlays
    h_img = Image.new("L", (SZ, SZ), 178)
    hdr = ImageDraw.Draw(h_img)
    m_img = Image.new("L", (SZ, SZ), 0)  # 255 = bare brass metal, 0 = polished stone
    mdr = ImageDraw.Draw(m_img)

    cx, cy = SZ // 2, SZ // 2
    gold = (218, 178, 84)
    gold_hi = (250, 224, 140)
    gold_dk = (140, 104, 38)
    cream = (238, 230, 214)
    obsidian = (20, 18, 26)
    crimson = (98, 16, 28)

    # Concentric inlaid marble & beveled brass outer border rings
    for r, fill_c, out_c, w, hv, mv in [
        (1008, obsidian, gold_dk, 20, 205, 255),
        (986,  obsidian, gold_hi, 24, 230, 255),
        (938,  crimson,  gold,    14, 185, 0),
        (892,  crimson,  gold_dk, 8,  175, 0),
    ]:
        dr.ellipse((cx - r, cy - r, cx + r, cy + r), fill=fill_c, outline=out_c, width=w)
        hdr.ellipse((cx - r, cy - r, cx + r, cy + r), fill=hv, outline=245, width=w)
        if mv:
            mdr.ellipse((cx - r, cy - r, cx + r, cy + r), outline=255, width=w)

    # Decorative Greek-key / Art Deco brass ring ticks around outer band
    for i in range(64):
        a = i * math.tau / 64.0
        p0 = (cx + math.cos(a) * 902, cy + math.sin(a) * 902)
        p1 = (cx + math.cos(a) * 930, cy + math.sin(a) * 930)
        dr.line([p0, p1], fill=gold if i % 2 == 0 else gold_dk, width=5)
        hdr.line([p0, p1], fill=232, width=5)
        mdr.line([p0, p1], fill=255, width=5)

    # 32-Ray Sculpted Sunburst Compass Rays
    for i in range(32):
        a = i * math.pi / 16.0
        a1 = a - 0.044
        a2 = a + 0.044
        r_out = 880 if (i % 2 == 0) else 720
        r_in = 448
        p0 = (cx + math.cos(a) * r_out, cy + math.sin(a) * r_out)
        p1 = (cx + math.cos(a1) * r_in, cy + math.sin(a1) * r_in)
        p2 = (cx + math.cos(a2) * r_in, cy + math.sin(a2) * r_in)
        pm = (cx + math.cos(a) * r_in, cy + math.sin(a) * r_in)
        # Two-facet sculpted bevel ray (bright half + warm shaded half!)
        dr.polygon([p0, p1, pm], fill=gold_hi if i % 4 == 0 else gold)
        dr.polygon([p0, pm, p2], fill=gold if i % 4 == 0 else gold_dk)
        hdr.polygon([p0, p1, p2], fill=232 if i % 2 == 0 else 210)
        mdr.polygon([p0, p1, p2], fill=255)

    # Center obsidian & brushed-brass typography disc
    dr.ellipse((cx - 472, cy - 472, cx + 472, cy + 472), fill=(26, 24, 34), outline=gold_hi, width=20)
    dr.ellipse((cx - 434, cy - 434, cx + 434, cy + 434), outline=gold_dk, width=8)
    hdr.ellipse((cx - 472, cy - 472, cx + 472, cy + 472), fill=185, outline=242, width=20)
    mdr.ellipse((cx - 472, cy - 472, cx + 472, cy + 472), fill=0, outline=255, width=20)

    f1 = load_font(128, True)
    f2 = load_font(104, True)
    f3 = load_font(44, True)
    dr.text((cx, cy - 86), "VICE CITY", fill=gold_hi, font=f1, anchor="mm")
    dr.text((cx, cy + 68), "CASINO", fill=cream, font=f2, anchor="mm")
    dr.text((cx, cy + 196), "EST. LEONIDA", fill=gold, font=f3, anchor="mm")
    hdr.text((cx, cy - 86), "VICE CITY", fill=245, font=f1, anchor="mm")
    hdr.text((cx, cy + 68), "CASINO", fill=235, font=f2, anchor="mm")
    mdr.text((cx, cy - 86), "VICE CITY", fill=255, font=f1, anchor="mm")
    mdr.text((cx, cy + 68), "CASINO", fill=220, font=f2, anchor="mm")
    # Art Deco diamond rule between lines
    dr.line([(cx - 260, cy - 4), (cx + 260, cy - 4)], fill=gold, width=6)
    dr.polygon([(cx, cy - 20), (cx + 18, cy - 4), (cx, cy + 12), (cx - 18, cy - 4)], fill=gold_hi)
    mdr.line([(cx - 260, cy - 4), (cx + 260, cy - 4)], fill=255, width=6)

    diff_path = os.path.join(out_dir, "vf_cas_tex_foyer_medallion.png")
    add_subtle_grain(img, 2.5, 118).save(diff_path)

    h_arr = np.asarray(h_img, dtype=np.float32) / 255.0
    m_arr = np.asarray(m_img, dtype=np.float32) / 255.0
    spec = np.zeros((SZ, SZ, 3), dtype=np.float32)
    spec[..., 0] = 58.0 * (1.0 - m_arr) + 232.0 * m_arr
    spec[..., 1] = 36.0 * (1.0 - m_arr) + 46.0 * m_arr
    spec[..., 2] = 24.0 * (1.0 - m_arr) + 210.0 * m_arr
    n_path, s_path = save_normal_and_spec(out_dir, "foyer_medallion", h_arr[::2, ::2], spec[::2, ::2], strength=3.4)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 2. Main Gaming Hall Carpet: Plush Royal Crimson Woven Axminster Velvet + Gold Filigree
# ---------------------------------------------------------------------------
def gen_carpet_main(out_dir: str) -> tuple[str, str, str]:
    img = Image.new("RGB", (SZ, SZ), (82, 12, 22))
    dr = ImageDraw.Draw(img)
    h_img = Image.new("L", (SZ, SZ), 124)
    hdr = ImageDraw.Draw(h_img)
    g_mask = Image.new("L", (SZ, SZ), 0)
    gdr = ImageDraw.Draw(g_mask)

    deep = (54, 7, 15)
    crimson_hi = (108, 20, 32)
    gold = (208, 166, 74)
    gold_hi = (240, 206, 112)
    gold_dim = (138, 96, 36)
    plum = (48, 11, 28)

    # Fine diagonal Axminster velvet twill across full 2048px canvas
    for s in range(-SZ, SZ * 2, 10):
        dr.line([(s, 0), (s + SZ, SZ)], fill=(72, 10, 19), width=2)
        dr.line([(s + 5, 0), (s + 5 + SZ, SZ)], fill=(92, 16, 26), width=2)

    cell = 256
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            mx, my = cx + cell // 2, cy + cell // 2
            dr.rectangle((cx + 4, cy + 4, cx + cell - 4, cy + cell - 4), outline=deep, width=6)
            dr.rectangle((cx + 10, cy + 10, cx + cell - 10, cy + cell - 10), outline=gold_dim, width=2)
            hdr.rectangle((cx + 4, cy + 4, cx + cell - 4, cy + cell - 4), outline=88, width=6)

            # Layered velvet diamond medallion
            poly1 = [(mx, cy + 16), (cx + cell - 16, my), (mx, cy + cell - 16), (cx + 16, my)]
            poly2 = [(mx, cy + 44), (cx + cell - 44, my), (mx, cy + cell - 44), (cx + 44, my)]
            dr.polygon(poly1, fill=plum, outline=gold, width=6)
            dr.polygon(poly2, fill=crimson_hi, outline=gold_dim, width=3)
            hdr.polygon(poly1, fill=146, outline=192, width=6)
            hdr.polygon(poly2, fill=160, outline=178, width=3)
            gdr.polygon(poly1, outline=220, width=6)

            for k in range(8):
                a = k * math.pi / 4.0
                r_ray = 68 if (k % 2 == 0) else 44
                p_end = (mx + math.cos(a) * r_ray, my + math.sin(a) * r_ray)
                dr.line([(mx, my), p_end], fill=gold_dim, width=2)
                gdr.line([(mx, my), p_end], fill=140, width=2)

            for dx, dy in [(-1, -1), (1, -1), (-1, 1), (1, 1)]:
                x0 = mx + dx * 100
                y0 = my + dy * 100
                dr.line([(x0, my + dy * 56), (x0, y0), (mx + dx * 56, y0)], fill=gold, width=4)
                dr.line([(x0 - dx * 14, my + dy * 68), (x0 - dx * 14, y0 - dy * 14), (mx + dx * 68, y0 - dy * 14)],
                        fill=gold_dim, width=2)
                hdr.line([(x0, my + dy * 56), (x0, y0), (mx + dx * 56, y0)], fill=190, width=4)
                gdr.line([(x0, my + dy * 56), (x0, y0), (mx + dx * 56, y0)], fill=220, width=4)

            dr.ellipse((mx - 24, my - 24, mx + 24, my + 24), fill=gold, outline=deep, width=4)
            dr.ellipse((mx - 10, my - 10, mx + 10, my + 10), fill=gold_hi)
            hdr.ellipse((mx - 24, my - 24, mx + 24, my + 24), fill=208)
            gdr.ellipse((mx - 24, my - 24, mx + 24, my + 24), fill=255)

    # Woven wool pile micro-texture (adds plush photorealistic depth!)
    rng = np.random.default_rng(202)
    weave = rng.normal(0.0, 1.0, (256, 256)).astype(np.float32)
    weave_full = np.tile(weave, (SZ // 256, SZ // 256))
    arr = np.asarray(img, dtype=np.float32)
    arr = np.clip(arr + weave_full[..., None] * 6.5, 0, 255).astype(np.uint8)
    diff_path = os.path.join(out_dir, "vf_cas_tex_carpet_main.png")
    Image.fromarray(arr, "RGB").save(diff_path)

    h_arr = (np.asarray(h_img, dtype=np.float32) / 255.0)[::2, ::2] + weave_full[::2, ::2] * 0.08
    gm = (np.asarray(g_mask, dtype=np.float32) / 255.0)[::2, ::2]
    # Matte plush wool pile (G=236) with slightly satin gold silk thread (G=168)
    spec = np.zeros((PBR_SZ, PBR_SZ, 3), dtype=np.float32)
    spec[..., 0] = 28.0 + gm * 34.0
    spec[..., 1] = 238.0 - gm * 68.0
    spec[..., 2] = 16.0 + gm * 18.0
    n_path, s_path = save_normal_and_spec(out_dir, "carpet_main", h_arr, spec, strength=3.0)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 3. VIP Salon Carpet: Sovereign Obsidian, Emerald Velvet & Champagne Gold Octagons
# ---------------------------------------------------------------------------
def gen_carpet_vip(out_dir: str) -> tuple[str, str, str]:
    img = Image.new("RGB", (SZ, SZ), (12, 30, 24))
    dr = ImageDraw.Draw(img)
    h_img = Image.new("L", (SZ, SZ), 124)
    hdr = ImageDraw.Draw(h_img)
    g_mask = Image.new("L", (SZ, SZ), 0)
    gdr = ImageDraw.Draw(g_mask)

    emerald = (18, 54, 42)
    emerald_hi = (26, 74, 56)
    dark = (9, 20, 18)
    gold = (230, 194, 98)
    gold_hi = (250, 224, 142)
    brass = (156, 122, 52)

    for s in range(-SZ, SZ * 2, 10):
        dr.line([(s, 0), (s + SZ, SZ)], fill=(10, 24, 20), width=2)
        dr.line([(s + 5, 0), (s + 5 + SZ, SZ)], fill=(16, 38, 30), width=2)

    cell = 256
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            mx, my = cx + cell // 2, cy + cell // 2
            dr.rectangle((cx, cy, cx + cell, cy + cell), outline=brass, width=4)
            dr.rectangle((cx + 10, cy + 10, cx + cell - 10, cy + cell - 10), outline=(42, 34, 20), width=2)
            hdr.rectangle((cx, cy, cx + cell, cy + cell), outline=180, width=4)
            gdr.rectangle((cx, cy, cx + cell, cy + cell), outline=180, width=4)

            r = 108
            oct_pts = [(mx + r * math.cos(i * math.pi / 4 + math.pi / 8),
                        my + r * math.sin(i * math.pi / 4 + math.pi / 8)) for i in range(8)]
            dr.polygon(oct_pts, fill=emerald, outline=gold, width=6)
            hdr.polygon(oct_pts, fill=148, outline=196, width=6)
            gdr.polygon(oct_pts, outline=235, width=6)

            r_mid = 86
            oct_m = [(mx + r_mid * math.cos(i * math.pi / 4 + math.pi / 8),
                      my + r_mid * math.sin(i * math.pi / 4 + math.pi / 8)) for i in range(8)]
            dr.polygon(oct_m, fill=emerald_hi, outline=brass, width=2)

            r2 = 56
            oct2 = [(mx + r2 * math.cos(i * math.pi / 4),
                     my + r2 * math.sin(i * math.pi / 4)) for i in range(8)]
            dr.polygon(oct2, fill=dark, outline=gold, width=4)
            hdr.polygon(oct2, fill=112, outline=192, width=4)
            gdr.polygon(oct2, outline=230, width=4)

            for dx, dy in [(-1, -1), (1, -1), (-1, 1), (1, 1)]:
                sx, sy = mx + dx * 104, my + dy * 104
                star = [(sx, sy - 12), (sx + 12, sy), (sx, sy + 12), (sx - 12, sy)]
                dr.polygon(star, fill=brass)
                gdr.polygon(star, fill=210)
            dr.ellipse((mx - 20, my - 20, mx + 20, my + 20), fill=gold, outline=dark, width=4)
            dr.ellipse((mx - 8, my - 8, mx + 8, my + 8), fill=gold_hi)
            hdr.ellipse((mx - 20, my - 20, mx + 20, my + 20), fill=208)
            gdr.ellipse((mx - 20, my - 20, mx + 20, my + 20), fill=255)

    rng = np.random.default_rng(203)
    weave = rng.normal(0.0, 1.0, (256, 256)).astype(np.float32)
    weave_full = np.tile(weave, (SZ // 256, SZ // 256))
    arr = np.asarray(img, dtype=np.float32)
    arr = np.clip(arr + weave_full[..., None] * 5.8, 0, 255).astype(np.uint8)
    diff_path = os.path.join(out_dir, "vf_cas_tex_carpet_vip.png")
    Image.fromarray(arr, "RGB").save(diff_path)

    h_arr = (np.asarray(h_img, dtype=np.float32) / 255.0)[::2, ::2] + weave_full[::2, ::2] * 0.08
    gm = (np.asarray(g_mask, dtype=np.float32) / 255.0)[::2, ::2]
    spec = np.zeros((PBR_SZ, PBR_SZ, 3), dtype=np.float32)
    spec[..., 0] = 28.0 + gm * 36.0
    spec[..., 1] = 236.0 - gm * 72.0
    spec[..., 2] = 16.0 + gm * 20.0
    n_path, s_path = save_normal_and_spec(out_dir, "carpet_vip", h_arr, spec, strength=3.0)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 4. Main Luxury Wall: Fluted Hand-Rubbed Walnut + Crimson Silk Damask + Gleaming Brass
# ---------------------------------------------------------------------------
def gen_wall_luxury(out_dir: str) -> tuple[str, str, str]:
    img = Image.new("RGB", (SZ, SZ), (54, 34, 24))
    dr = ImageDraw.Draw(img)
    h_img = Image.new("L", (SZ, SZ), 128)
    hdr = ImageDraw.Draw(h_img)
    # Material ID mask: 0=plaster, 1=walnut, 2=velvet, 3=brass, 4=marble_base
    mat_img = Image.new("L", (SZ, SZ), 0)
    mdr = ImageDraw.Draw(mat_img)

    gold = (220, 180, 82)
    gold_hi = (248, 220, 132)
    gold_dk = (138, 104, 38)
    walnut_a = (66, 38, 22)
    walnut_b = (40, 21, 12)
    walnut_hi = (90, 56, 35)
    plaster = (190, 174, 152)

    # Bottom 35% (y=1320..2048): Deeply fluted hand-rubbed walnut wainscoting
    dr.rectangle((0, 1320, SZ, SZ), fill=walnut_a)
    mdr.rectangle((0, 1320, SZ, SZ), fill=1)
    rng_w = random.Random(404)
    for x in range(0, SZ, 32):
        # Smooth rounded cylindrical flute shading across 32px!
        for dx in range(32):
            ang = math.pi * dx / 31.0
            s = math.sin(ang)
            c_r = int(walnut_b[0] + (walnut_hi[0] - walnut_b[0]) * (s ** 0.7))
            c_g = int(walnut_b[1] + (walnut_hi[1] - walnut_b[1]) * (s ** 0.7))
            c_b = int(walnut_b[2] + (walnut_hi[2] - walnut_b[2]) * (s ** 0.7))
            dr.line([(x + dx, 1360), (x + dx, 1912)], fill=(c_r, c_g, c_b), width=1)
            hv = int(85 + 125 * s)
            hdr.line([(x + dx, 1360), (x + dx, 1912)], fill=hv, width=1)
        for _ in range(3):
            gx = x + rng_w.randint(2, 29)
            gy0 = rng_w.randint(1372, 1720)
            dr.line([(gx, gy0), (gx, min(1904, gy0 + rng_w.randint(80, 220)))],
                    fill=(78, 48, 29) if gx % 2 == 0 else (30, 16, 9), width=1)

    # Recessed wainscot shadow & Nero Marquina marble baseboard (y=1912..2048)
    dr.rectangle((0, 1364, SZ, 1380), fill=(30, 15, 9))
    hdr.rectangle((0, 1364, SZ, 1380), fill=72)
    dr.rectangle((0, 1912, SZ, SZ), fill=(24, 20, 28))
    mdr.rectangle((0, 1912, SZ, SZ), fill=4)
    hdr.rectangle((0, 1912, SZ, SZ), fill=190)
    dr.rectangle((0, 1904, SZ, 1924), fill=gold)
    dr.line([(0, 1908), (SZ, 1908)], fill=gold_hi, width=4)
    mdr.rectangle((0, 1904, SZ, 1924), fill=3)
    hdr.rectangle((0, 1904, SZ, 1924), fill=236)

    # Beveled brass & walnut chair rail (y=1292..1356)
    dr.rectangle((0, 1292, SZ, 1356), fill=walnut_b)
    mdr.rectangle((0, 1292, SZ, 1356), fill=1)
    hdr.rectangle((0, 1292, SZ, 1356), fill=215)
    dr.rectangle((0, 1296, SZ, 1316), fill=gold)
    dr.line([(0, 1300), (SZ, 1300)], fill=gold_hi, width=4)
    dr.rectangle((0, 1340, SZ, 1354), fill=gold_dk)
    mdr.rectangle((0, 1296, SZ, 1316), fill=3)
    mdr.rectangle((0, 1340, SZ, 1354), fill=3)
    hdr.rectangle((0, 1296, SZ, 1316), fill=244)

    # Upper 60% (y=160..1292): Warm Venetian plaster + framed crimson silk damask recessed bays
    dr.rectangle((0, 160, SZ, 1292), fill=plaster)
    mdr.rectangle((0, 160, SZ, 1292), fill=0)
    hdr.rectangle((0, 160, SZ, 1292), fill=140)
    for bx in range(0, SZ, 512):
        # Fluted walnut & brushed brass pilaster
        dr.rectangle((bx, 160, bx + 60, 1292), fill=walnut_b, outline=gold, width=4)
        mdr.rectangle((bx, 160, bx + 60, 1292), fill=3)
        hdr.rectangle((bx, 160, bx + 60, 1292), fill=222)
        dr.line([(bx + 18, 160), (bx + 18, 1292)], fill=gold_dk, width=4)
        dr.line([(bx + 30, 160), (bx + 30, 1292)], fill=gold_hi, width=4)
        dr.line([(bx + 42, 160), (bx + 42, 1292)], fill=gold_dk, width=4)

        # Double-beveled framed crimson velvet bay
        dr.rectangle((bx + 88, 248, bx + 480, 1220), fill=(116, 26, 36), outline=gold, width=8)
        dr.rectangle((bx + 112, 272, bx + 456, 1196), fill=(90, 18, 28), outline=gold_dk, width=4)
        mdr.rectangle((bx + 88, 248, bx + 480, 1220), fill=2, outline=3, width=10)
        hdr.rectangle((bx + 88, 248, bx + 480, 1220), fill=104, outline=228, width=10)
        hdr.rectangle((bx + 112, 272, bx + 456, 1196), fill=96, outline=186, width=4)

        for dy in range(304, 1176, 48):
            for dx in range(bx + 136, bx + 444, 48):
                dr.polygon([(dx, dy - 12), (dx + 12, dy), (dx, dy + 12), (dx - 12, dy)], outline=(110, 28, 38), width=2)
                hdr.polygon([(dx, dy - 12), (dx + 12, dy), (dx, dy + 12), (dx - 12, dy)], outline=114, width=2)

        cx = bx + 284
        for k in range(-4, 5):
            ang = -math.pi / 2 + k * 0.21
            p_end = (cx + math.cos(ang) * 148, 484 + math.sin(ang) * 148)
            dr.line([(cx, 484), p_end], fill=gold_hi if k % 2 == 0 else gold, width=6)
            hdr.line([(cx, 484), p_end], fill=210, width=6)
            mdr.line([(cx, 484), p_end], fill=3, width=6)
        dr.arc((cx - 148, 336, cx + 148, 632), 192, 348, fill=gold_hi, width=6)
        dr.arc((cx - 104, 380, cx + 104, 588), 195, 345, fill=gold_dk, width=4)
        mdr.arc((cx - 148, 336, cx + 148, 632), 192, 348, fill=3, width=6)

        # Frosted alabaster & brushed brass sconce relief
        dr.ellipse((cx - 68, 652, cx + 68, 824), fill=(118, 44, 42))
        dr.ellipse((cx - 48, 668, cx + 48, 808), fill=(176, 114, 72))
        dr.ellipse((cx - 34, 684, cx + 34, 792), fill=(252, 232, 162), outline=gold_hi, width=6)
        dr.rectangle((cx - 16, 792, cx + 16, 868), fill=gold, outline=gold_dk, width=2)
        dr.polygon([(cx - 28, 868), (cx + 28, 868), (cx, 900)], fill=gold_dk)
        hdr.ellipse((cx - 34, 684, cx + 34, 792), fill=236)
        hdr.rectangle((cx - 16, 792, cx + 16, 868), fill=224)
        mdr.rectangle((cx - 16, 792, cx + 16, 868), fill=3)

    # Top crown molding (y=0..160) with sculpted dentils
    dr.rectangle((0, 0, SZ, 160), fill=walnut_b)
    mdr.rectangle((0, 0, SZ, 160), fill=1)
    hdr.rectangle((0, 0, SZ, 160), fill=208)
    dr.rectangle((0, 136, SZ, 164), fill=gold)
    dr.line([(0, 140), (SZ, 140)], fill=gold_hi, width=4)
    dr.rectangle((0, 32, SZ, 52), fill=gold_dk)
    mdr.rectangle((0, 136, SZ, 164), fill=3)
    mdr.rectangle((0, 32, SZ, 52), fill=3)
    hdr.rectangle((0, 136, SZ, 164), fill=244)
    for x in range(16, SZ, 64):
        dr.rectangle((x + 4, 76, x + 36, 124), fill=(24, 11, 7))
        dr.rectangle((x, 72, x + 32, 120), fill=gold, outline=gold_hi, width=2)
        hdr.rectangle((x, 72, x + 32, 120), fill=246)
        mdr.rectangle((x, 72, x + 32, 120), fill=3)

    # Add subtle organic wood/plaster surface micro-grain
    fbm_m = tileable_fbm(SZ, base_grid=16, octaves=4, seed=408)
    arr = np.asarray(img, dtype=np.float32) + (fbm_m[..., None] - 0.5) * 14.0
    diff_path = os.path.join(out_dir, "vf_cas_tex_wall_luxury.png")
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").save(diff_path)

    h_arr = (np.asarray(h_img, dtype=np.float32) / 255.0)[::2, ::2] + (fbm_m[::2, ::2] - 0.5) * 0.04
    mat = np.asarray(mat_img, dtype=np.uint8)[::2, ::2]
    # Per-material PBR table: 0=plaster, 1=satin walnut, 2=matte crimson damask, 3=glossy brass, 4=polished marble
    lut = np.array([
        [36, 196, 18],  # Venetian plaster
        [52, 108, 26],  # Hand-rubbed satin walnut
        [24, 232, 14],  # Matte silk velvet damask
        [232, 46, 208], # Brushed gleaming brass!
        [62,  36, 26],  # Polished marble baseboard
    ], dtype=np.float32)
    spec = lut[np.clip(mat, 0, 4)]
    n_path, s_path = save_normal_and_spec(out_dir, "wall_luxury", h_arr, spec, strength=3.4)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 5. VIP Salon Wall: Organic fBm Nero Marquina Marble + Fluted Gold Pilasters + Emerald Niches
# ---------------------------------------------------------------------------
def gen_wall_vip(out_dir: str) -> tuple[str, str, str]:
    veins, cloud = _marble_vein_field(SZ, seed=505, freq=3.8, warp=2.5)
    base = np.zeros((SZ, SZ, 3), dtype=np.float32)
    base[..., 0] = 15.0 + cloud * 10.0 + veins * 82.0
    base[..., 1] = 15.0 + cloud * 9.0 + veins * 74.0
    base[..., 2] = 22.0 + cloud * 12.0 + veins * 72.0
    g_vein = np.power(veins, 2.6)
    base[..., 0] += g_vein * 76.0
    base[..., 1] += g_vein * 52.0
    base[..., 2] -= g_vein * 8.0

    img = Image.fromarray(np.clip(base, 0, 255).astype(np.uint8), "RGB")
    dr = ImageDraw.Draw(img)
    h_img = Image.new("L", (SZ, SZ), 140)
    hdr = ImageDraw.Draw(h_img)
    # 0=polished nero marble, 1=matte emerald velvet, 2=gleaming brushed gold
    mat_img = Image.new("L", (SZ, SZ), 0)
    mdr = ImageDraw.Draw(mat_img)

    gold = (234, 196, 96)
    gold_hi = (252, 228, 146)
    gold_dk = (146, 112, 42)

    for bx in range(0, SZ, 512):
        # Fluted gilded pilasters with rounded normal flutes
        dr.rectangle((bx, 140, bx + 68, 1912), fill=(26, 22, 28), outline=gold, width=6)
        mdr.rectangle((bx, 140, bx + 68, 1912), fill=2)
        hdr.rectangle((bx, 140, bx + 68, 1912), fill=210)
        for fx in range(bx + 14, bx + 60, 14):
            dr.line([(fx, 140), (fx, 1912)], fill=gold_dk, width=4)
            dr.line([(fx + 4, 140), (fx + 4, 1912)], fill=gold_hi, width=2)
            hdr.line([(fx, 140), (fx, 1912)], fill=165, width=4)
            hdr.line([(fx + 5, 140), (fx + 5, 1912)], fill=244, width=4)

        # Recessed emerald velvet inset bay
        dr.rectangle((bx + 104, 272, bx + 472, 1772), fill=(12, 42, 34), outline=gold, width=8)
        dr.rectangle((bx + 124, 292, bx + 452, 1752), fill=(16, 52, 42), outline=gold_dk, width=4)
        mdr.rectangle((bx + 104, 272, bx + 472, 1772), fill=1, outline=2, width=10)
        hdr.rectangle((bx + 104, 272, bx + 472, 1772), fill=98, outline=232, width=10)

        cx, cy = bx + 288, 1020
        for i in range(20):
            a = i * math.pi / 10.0
            p_end = (cx + math.cos(a) * 160, cy + math.sin(a) * 370)
            dr.line([(cx, cy), p_end], fill=gold if i % 2 == 0 else gold_dk, width=4 if i % 2 == 0 else 2)
            hdr.line([(cx, cy), p_end], fill=208, width=4 if i % 2 == 0 else 2)
            mdr.line([(cx, cy), p_end], fill=2, width=4 if i % 2 == 0 else 2)
        dr.ellipse((cx - 76, cy - 76, cx + 76, cy + 76), fill=(20, 18, 24), outline=gold_hi, width=8)
        dr.ellipse((cx - 48, cy - 48, cx + 48, cy + 48), fill=(14, 44, 36), outline=gold, width=4)
        hdr.ellipse((cx - 76, cy - 76, cx + 76, cy + 76), fill=225)
        mdr.ellipse((cx - 76, cy - 76, cx + 76, cy + 76), fill=0, outline=2, width=10)

    # Crown & marble baseboard
    dr.rectangle((0, 0, SZ, 152), fill=(22, 18, 24))
    dr.rectangle((0, 124, SZ, 156), fill=gold)
    dr.line([(0, 130), (SZ, 130)], fill=gold_hi, width=4)
    dr.rectangle((0, 1908, SZ, SZ), fill=(14, 12, 18))
    dr.rectangle((0, 1900, SZ, 1920), fill=gold)
    dr.line([(0, 1904), (SZ, 1904)], fill=gold_hi, width=4)
    hdr.rectangle((0, 0, SZ, 156), fill=220)
    hdr.rectangle((0, 1900, SZ, SZ), fill=220)
    mdr.rectangle((0, 124, SZ, 156), fill=2)
    mdr.rectangle((0, 1900, SZ, 1920), fill=2)

    diff_path = os.path.join(out_dir, "vf_cas_tex_wall_vip.png")
    add_subtle_grain(img, 2.5, 105).save(diff_path)

    h_arr = (np.asarray(h_img, dtype=np.float32) / 255.0)[::2, ::2]
    mat = np.asarray(mat_img, dtype=np.uint8)[::2, ::2]
    lut = np.array([
        [62,  42, 26],   # Polished Nero Marquina marble
        [24, 228, 14],   # Matte emerald velvet
        [238, 42, 218],  # Gleaming gilded gold trim!
    ], dtype=np.float32)
    spec = lut[np.clip(mat, 0, 2)]
    n_path, s_path = save_normal_and_spec(out_dir, "wall_vip", h_arr, spec, strength=3.4)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 6. Gilded Coffered Ceiling + Architectural Brass / Ebony / Frosted Opal Glass / Jade Strip
# ---------------------------------------------------------------------------
def gen_ceiling_gold(out_dir: str) -> tuple[str, str, str]:
    # Build coffered bays cleanly into top 3/4 (2048 x 1536), trim swatches in bottom 1/4 (1536..2048)!
    cof = Image.new("RGB", (SZ, SZ), (44, 34, 30))
    cdr = ImageDraw.Draw(cof)
    ch_img = Image.new("L", (SZ, SZ), 210)
    chdr = ImageDraw.Draw(ch_img)
    cm_img = Image.new("L", (SZ, SZ), 0)  # 0=plaster, 1=walnut/ebony, 2=brass, 3=glass, 4=jade
    cmdr = ImageDraw.Draw(cm_img)

    gold = (224, 184, 86)
    gold_hi = (250, 224, 140)
    gold_dk = (142, 108, 42)
    cove = (252, 230, 168)
    cove_mid = (226, 206, 166)
    plaster = (196, 182, 158)
    beam = (48, 28, 19)

    cell = 512
    for cy in range(0, SZ, cell):
        for cx in range(0, SZ, cell):
            cdr.rectangle((cx, cy, cx + cell, cy + cell), fill=beam, outline=gold, width=8)
            cdr.rectangle((cx + 24, cy + 24, cx + cell - 24, cy + cell - 24), outline=gold_dk, width=4)
            chdr.rectangle((cx, cy, cx + cell, cy + cell), fill=228, outline=248, width=8)
            cmdr.rectangle((cx, cy, cx + cell, cy + cell), fill=1, outline=2, width=10)

            cdr.rectangle((cx + 44, cy + 44, cx + cell - 44, cy + cell - 44), fill=cove, outline=gold_hi, width=6)
            cdr.rectangle((cx + 68, cy + 68, cx + cell - 68, cy + cell - 68), fill=cove_mid, outline=gold, width=4)
            cdr.rectangle((cx + 92, cy + 92, cx + cell - 92, cy + cell - 92), fill=plaster, outline=gold_dk, width=4)
            chdr.rectangle((cx + 44, cy + 44, cx + cell - 44, cy + cell - 44), fill=152, outline=235, width=6)
            chdr.rectangle((cx + 92, cy + 92, cx + cell - 92, cy + cell - 92), fill=96, outline=186, width=4)
            cmdr.rectangle((cx + 44, cy + 44, cx + cell - 44, cy + cell - 44), fill=0, outline=2, width=8)

            mx, my = cx + cell // 2, cy + cell // 2
            for i in range(12):
                a = i * math.pi / 6.0
                cdr.line([(mx, my), (mx + math.cos(a) * 104, my + math.sin(a) * 104)], fill=gold, width=4)
                cmdr.line([(mx, my), (mx + math.cos(a) * 104, my + math.sin(a) * 104)], fill=2, width=4)
            cdr.ellipse((mx - 84, my - 84, mx + 84, my + 84), fill=(108, 22, 32), outline=gold_hi, width=8)
            cdr.ellipse((mx - 40, my - 40, mx + 40, my + 40), fill=cove, outline=gold, width=4)
            chdr.ellipse((mx - 84, my - 84, mx + 84, my + 84), fill=180, outline=242, width=8)
            cmdr.ellipse((mx - 84, my - 84, mx + 84, my + 84), fill=0, outline=2, width=10)

    img = Image.new("RGB", (SZ, SZ), (44, 34, 30))
    img.paste(cof.resize((SZ, 1536), Image.Resampling.LANCZOS), (0, 0))
    h_img = Image.new("L", (SZ, SZ), 160)
    h_img.paste(ch_img.resize((SZ, 1536), Image.Resampling.LANCZOS), (0, 0))
    mat_img = Image.new("L", (SZ, SZ), 0)
    mat_img.paste(cm_img.resize((SZ, 1536), Image.Resampling.NEAREST), (0, 0))

    dr = ImageDraw.Draw(img)
    hdr = ImageDraw.Draw(h_img)
    mdr = ImageDraw.Draw(mat_img)

    # Bottom 1/4 (y=1536..2048): 4 architectural material swatches (width=128px each -> 0..512)
    #   slot 0: Brushed Gilded Brass    (mat=2)
    #   slot 1: Satin Ebony Lacquer     (mat=1)
    #   slot 2: Warm Frosted Opal Glass (mat=3)
    #   slot 3: Glossy Emerald Jade     (mat=4)
    swatch_defs = [
        ((118, 66, 20),  (255, 232, 144), 2),
        ((14, 17, 23),   (58, 50, 46),    1),
        ((232, 162, 82), (255, 250, 224), 3),
        ((12, 56, 60),   (28, 114, 118),  4),
    ]
    for j, (dark, light, mid) in enumerate(swatch_defs):
        x_base = 128 * j
        for i in range(128):
            t = math.sin(math.pi * i / 127.0) ** 0.6
            color = tuple(round(a + (b - a) * t) for a, b in zip(dark, light))
            dr.line((x_base + i, 1536, x_base + i, SZ - 1), fill=color)
        mdr.rectangle((x_base, 1536, x_base + 127, SZ - 1), fill=mid)
        hdr.rectangle((x_base, 1536, x_base + 127, SZ - 1), fill=180)

    # Permanent architectural signage fascia backdrops (x=512..2047, y=1536..2047)
    for i, ink in enumerate([(9, 48, 48), (55, 12, 27)]):
        top = 1536 + 256 * i
        dr.rectangle((512, top, SZ - 1, top + 255), fill=ink)
        mdr.rectangle((512, top, SZ - 1, top + 255), fill=4)
        for d, w in [(12, 6), (26, 2)]:
            dr.rectangle((512 + d, top + d, SZ - 1 - d, top + 255 - d), outline=gold, width=w)
            mdr.rectangle((512 + d, top + d, SZ - 1 - d, top + 255 - d), outline=2, width=w)
            hdr.rectangle((512 + d, top + d, SZ - 1 - d, top + 255 - d), outline=235, width=w)
        for x in [614, 1946]:
            y = top + 128
            dr.polygon([(x - 26, y), (x, y - 60), (x + 26, y), (x, y + 60)], fill=gold)
            dr.line((x, y - 46, x, y + 46), fill=ink, width=6)
            mdr.polygon([(x - 26, y), (x, y - 60), (x + 26, y), (x, y + 60)], fill=2)

    diff_path = os.path.join(out_dir, "vf_cas_tex_ceiling_gold.png")
    add_subtle_grain(img, 2.5, 106).save(diff_path)

    h_arr = (np.asarray(h_img, dtype=np.float32) / 255.0)[::2, ::2]
    mat = np.asarray(mat_img, dtype=np.uint8)[::2, ::2]
    lut = np.array([
        [32, 206, 16],  # 0: Ceiling plaster
        [58,  72, 28],  # 1: Satin ebony lacquer
        [242, 40, 222], # 2: Gleaming gilded brass!
        [84,  48, 42],  # 3: Smooth frosted opal glass
        [68,  44, 30],  # 4: Glossy emerald jade lacquer
    ], dtype=np.float32)
    spec = lut[np.clip(mat, 0, 4)]
    n_path, s_path = save_normal_and_spec(out_dir, "ceiling_gold", h_arr, spec, strength=3.0)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 7. Back-of-House Architectural Slate & Brushed Antique-Brass Paneling (1024px)
# ---------------------------------------------------------------------------
def gen_vault_steel(out_dir: str) -> tuple[str, str, str]:
    s = PBR_SZ
    img = Image.new("RGB", (s, s), (40, 44, 52))
    dr = ImageDraw.Draw(img)
    h_img = Image.new("L", (s, s), 160)
    hdr = ImageDraw.Draw(h_img)
    m_img = Image.new("L", (s, s), 0)  # 0=slate/gunmetal, 1=brass
    mdr = ImageDraw.Draw(m_img)

    brass = (192, 158, 82)
    brass_hi = (228, 196, 118)
    brass_dk = (118, 94, 44)
    for y in range(0, s, 256):
        for x in range(0, s, 256):
            dr.rectangle((x + 3, y + 3, x + 253, y + 253), fill=(50, 54, 64), outline=(24, 28, 36), width=4)
            dr.rectangle((x + 12, y + 12, x + 244, y + 244), outline=(70, 76, 88), width=2)
            dr.rectangle((x + 18, y + 18, x + 238, y + 238), outline=brass_dk, width=1)
            hdr.rectangle((x + 3, y + 3, x + 253, y + 253), fill=172, outline=64, width=6)
            hdr.rectangle((x + 14, y + 14, x + 242, y + 242), outline=208, width=3)
            for sy in range(y + 26, y + 232, 8):
                dr.line([(x + 24, sy), (x + 232, sy)], fill=(55, 60, 72), width=1)

    dr.rectangle((0, s - 28, s, s), fill=(28, 30, 38))
    dr.rectangle((0, s - 32, s, s - 25), fill=brass)
    dr.line([(0, s - 31), (s, s - 31)], fill=brass_hi, width=1)
    dr.rectangle((0, s - 6, s, s), fill=brass_dk)
    mdr.rectangle((0, s - 32, s, s - 25), fill=1)
    hdr.rectangle((0, s - 32, s, s - 25), fill=236)

    # Brushed metal anisotropic horizontal grain
    rng = np.random.default_rng(107)
    brush = rng.normal(0.0, 3.2, (s, 128)).astype(np.float32)
    brush = np.repeat(brush, s // 128, axis=1)
    arr = np.asarray(img, dtype=np.float32) + brush[..., None]
    diff_path = os.path.join(out_dir, "vf_cas_tex_vault_steel.png")
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").save(diff_path)

    h_arr = np.asarray(h_img, dtype=np.float32) / 255.0 + brush * 0.004
    m = np.asarray(m_img, dtype=np.uint8)
    lut = np.array([
        [96, 118, 56],   # Brushed architectural gunmetal slate
        [226, 52, 198],  # Antique bronze plinth
    ], dtype=np.float32)
    spec = lut[np.clip(m, 0, 1)]
    n_path, s_path = save_normal_and_spec(out_dir, "vault_steel", h_arr, spec, strength=3.0)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# Neutral Fallback PBR Maps (128x128) for Cards / Chips / Dice
# ---------------------------------------------------------------------------
def gen_pbr_flat_normal(out_dir: str) -> str:
    img = Image.new("RGB", (128, 128), (128, 128, 255))
    path = os.path.join(out_dir, "vf_cas_pbr_flat_normal.png")
    img.save(path)
    return path


def gen_pbr_satin_spec(out_dir: str) -> str:
    img = Image.new("RGB", (128, 128), (44, 168, 24))
    path = os.path.join(out_dir, "vf_cas_pbr_satin_spec.png")
    img.save(path)
    return path


def gen_pbr_flat_detail(out_dir: str) -> str:
    img = Image.new("RGB", (128, 128), (128, 128, 128))
    path = os.path.join(out_dir, "vf_cas_pbr_flat_detail.png")
    img.save(path)
    return path


# ---------------------------------------------------------------------------
# 8 & 9. 2048x2048 Poker Table Felt (Speed-Cloth Baize + Stitched Leather Rail + Mahogany)
# ---------------------------------------------------------------------------
def gen_felt_poker(out_dir: str, vip: bool = False) -> tuple[str, str, str]:
    # Exact normalized UV bands matching gen_meshes.py:
    #   y=0..1440 (0..0.703): Oval baize felt
    #   y=1440..1760 (0.703..0.859): Padded stitched leather bumper rail
    #   y=1760..2048 (0.859..1.0): Polished mahogany wood pedestal + gold reveal
    bg = (18, 38, 50) if vip else (11, 80, 66)
    felt_in = (24, 72, 88) if vip else (19, 118, 88)
    gold = (250, 214, 108) if vip else (244, 210, 114)
    rail = (108, 28, 40) if vip else (76, 38, 24)
    wood = (86, 46, 26)

    img = Image.new("RGB", (SZ, SZ), bg)
    dr = ImageDraw.Draw(img)
    dr.rectangle((0, 0, SZ, 1440), fill=bg)
    dr.rounded_rectangle((88, 88, SZ - 88, 1352), radius=480, fill=felt_in, outline=gold, width=16)
    dr.rounded_rectangle((148, 148, SZ - 148, 1292), radius=420, outline=(172, 142, 66), width=6)

    # Subtle casino speed-cloth micro-diamond jacquard inside felt
    jacq_col = (29, 82, 98) if vip else (24, 129, 97)
    for dy in range(180, 1260, 44):
        for dx in range(180, SZ - 180, 44):
            dr.polygon([(dx, dy - 10), (dx + 10, dy), (dx, dy + 10), (dx - 10, dy)], outline=jacq_col, width=2)

    # Top-left dealer chip-tray swatches (same normalized coords as 1024px: 2..170 -> 4..340)
    for j, colour in enumerate([(175, 33, 53), (26, 53, 96), (20, 119, 91), (238, 221, 166)]):
        dr.rectangle((4 + j * 84, 4, 84 + j * 84, 84), fill=colour)

    # Padded leather rail band (y=1440..1760)
    dr.rectangle((0, 1440, SZ, 1760), fill=rail)
    dr.line([(0, 1452), (SZ, 1452)], fill=gold, width=8)
    dr.line([(0, 1744), (SZ, 1744)], fill=(24, 10, 10), width=8)
    for sx in range(0, SZ, 48):
        dr.line([(sx, 1500), (sx + 24, 1500)], fill=(122, 76, 52), width=4)
        dr.line([(sx, 1696), (sx + 24, 1696)], fill=(122, 76, 52), width=4)

    # Grained mahogany pedestal band (y=1760..2048)
    dr.rectangle((0, 1760, SZ, SZ), fill=wood)
    for y in range(1768, SZ, 16):
        dr.line([(0, y), (SZ, y)], fill=(60, 32, 18), width=3)
    dr.rectangle((0, 1996, SZ, 2036), fill=gold)

    # Fine baize wool grain + leather pebble grain
    rng = np.random.default_rng(109 if vip else 108)
    grain = rng.normal(0.0, 4.2, (256, 256)).astype(np.float32)
    grain_full = np.tile(grain, (SZ // 256, SZ // 256))
    arr = np.asarray(img, dtype=np.float32) + grain_full[..., None]
    fname = "vf_cas_tex_felt_poker_vip.png" if vip else "vf_cas_tex_felt_poker.png"
    diff_path = os.path.join(out_dir, fname)
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").save(diff_path)

    # Shared Poker PBR normal & spec (matte baize top, satin pebbled leather rail, glossy lacquered mahogany + brass)
    h_arr = np.full((PBR_SZ, PBR_SZ), 0.50, dtype=np.float32) + grain_full[::2, ::2] * 0.012
    spec = np.zeros((PBR_SZ, PBR_SZ, 3), dtype=np.float32)
    # Baize (0..720): plush matte
    spec[:720] = (24.0, 238.0, 14.0)
    # Leather rail (720..880): supple satin leather
    spec[720:880] = (46.0, 108.0, 24.0)
    # Lacquered mahogany (880..998): glossy varnish
    spec[880:998] = (58.0, 62.0, 28.0)
    # Brass reveal (998..1024): gleaming brass
    spec[998:] = (234.0, 44.0, 210.0)
    stem = "felt_poker_vip" if vip else "felt_poker"
    n_path, s_path = save_normal_and_spec(out_dir, stem, h_arr, spec, strength=2.4)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 10. 2048x2048 4-Quadrant Table Games Felt Atlas (4x Sharpness: 1024px per game!)
# ---------------------------------------------------------------------------
def gen_felt_tables_atlas(out_dir: str) -> tuple[str, str, str]:
    img = Image.new("RGB", (SZ, SZ), (28, 142, 78))
    dr = ImageDraw.Draw(img)
    gold = (250, 214, 108)
    cream = (252, 246, 224)
    red = (218, 36, 44)
    black = (30, 30, 36)

    # --- Q1 TOP-LEFT (0..1024, 0..1024): BLACKJACK ---
    dr.rectangle((0, 0, 1024, 1024), fill=(14, 111, 72))
    dr.rounded_rectangle((32, 36, 992, 908), radius=60, outline=gold, width=6)
    dr.rounded_rectangle((56, 436, 968, 520), radius=38, fill=(12, 73, 55), outline=gold, width=6)
    dr.ellipse((480, 452, 544, 508), outline=cream, width=4)
    dr.rectangle((0, 928, 1024, 1024), fill=(84, 42, 28))
    dr.line([(0, 928), (1024, 928)], fill=gold, width=6)

    # --- Q2 TOP-RIGHT (1024..2048, 0..1024): EUROPEAN ROULETTE ---
    dr.rectangle((1024, 0, 2048, 1024), fill=(26, 142, 74))
    gx0, gy0 = 1112, 136
    cw, ch = 64, 128
    dr.rectangle((gx0 - 76, gy0, gx0, gy0 + 3 * ch), fill=(34, 172, 82), outline=gold, width=6)
    reds = {1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36}
    for col in range(12):
        for row in range(3):
            num = col * 3 + (3 - row)
            x0 = gx0 + col * cw
            y0 = gy0 + row * ch
            dr.rectangle((x0, y0, x0 + cw, y0 + ch), outline=gold, width=4)
            bgc = red if num in reds else black
            dr.ellipse((x0 + 6, y0 + 20, x0 + cw - 6, y0 + ch - 20), fill=bgc)
    oy = gy0 + 3 * ch
    for i in range(3):
        dr.rectangle((gx0 + i * 256, oy, gx0 + (i + 1) * 256, oy + 92), outline=gold, width=4)
    oy2 = oy + 92
    for i, fc in enumerate([None, None, red, black, None, None]):
        dr.rectangle((gx0 + i * 128, oy2, gx0 + (i + 1) * 128, oy2 + 104), fill=fc, outline=gold, width=4)
    dr.rectangle((1932, 792, 1988, 844), fill=cream)
    dr.rectangle((1024, 928, 2048, 1024), fill=(58, 30, 18))
    dr.line([(1024, 928), (2048, 928)], fill=gold, width=6)

    # --- Q3 BOTTOM-LEFT (0..1024, 1024..2048): CRAPS ---
    dr.rectangle((0, 1024, 1024, 2048), fill=(18, 119, 73))
    dr.rounded_rectangle((36, 1060, 988, 1912), radius=68, outline=gold, width=10)
    for i in range(6):
        x = 84 + i * 142
        dr.rectangle((x, 1116, x + 136, 1272), fill=(12, 81, 66), outline=gold, width=6)
    for x in (84, 510):
        dr.rectangle((x, 1300, x + 426, 1440), fill=(120, 25, 45), outline=gold, width=6)
    dr.rectangle((84, 1468, 936, 1608), outline=gold, width=6)
    dr.rectangle((84, 1636, 936, 1736), fill=(18, 55, 54), outline=gold, width=4)
    dr.rectangle((84, 1760, 936, 1876), fill=(18, 108, 71), outline=gold, width=8)
    dr.rectangle((0, 1952, 1024, 2048), fill=(92, 50, 30))

    # --- Q4 BOTTOM-RIGHT (1024..2048, 1024..2048): PUNTO BANCO BACCARAT ---
    dr.rectangle((1024, 1024, 2048, 2048), fill=(142, 28, 42))
    dr.ellipse((1058, 1060, 2014, 1908), fill=(130, 20, 45), outline=gold, width=12)
    dr.ellipse((1072, 1074, 2000, 1894), outline=gold, width=4)
    for x in (1382, 1702):
        dr.rounded_rectangle((x - 102, 1436, x + 102, 1586), radius=20, outline=gold, width=4)
    for x, color in [(1348, (24, 59, 99)), (1536, (16, 76, 69)), (1724, (94, 15, 29))]:
        dr.rounded_rectangle((x - 86, 1610, x + 86, 1792), radius=38, fill=color, outline=gold, width=6)
        dr.ellipse((x - 28, 1706, x + 28, 1758), outline=gold, width=4)
    dr.rectangle((1024, 1952, 2048, 2048), fill=(46, 20, 16))

    rng = np.random.default_rng(110)
    grain = rng.normal(0.0, 4.0, (256, 256)).astype(np.float32)
    grain_full = np.tile(grain, (SZ // 256, SZ // 256))
    arr = np.asarray(img, dtype=np.float32) + grain_full[..., None]
    diff_path = os.path.join(out_dir, "vf_cas_tex_felt_tables.png")
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB").save(diff_path)

    # PBR normal & spec: plush matte felt quadrants + satin mahogany/leather bottom rails!
    h_arr = np.full((PBR_SZ, PBR_SZ), 0.50, dtype=np.float32) + grain_full[::2, ::2] * 0.011
    spec = np.full((PBR_SZ, PBR_SZ, 3), (24.0, 236.0, 14.0), dtype=np.float32)
    spec[464:512, :] = (54.0, 74.0, 26.0)
    spec[976:1024, :] = (54.0, 74.0, 26.0)
    n_path, s_path = save_normal_and_spec(out_dir, "felt_tables", h_arr, spec, strength=2.2)
    return diff_path, n_path, s_path


# ---------------------------------------------------------------------------
# 11. 2048x2048 Wheel / Slot Cabinet + Reel Strip / Casino Chips / Ruby Dice Atlas
# ---------------------------------------------------------------------------
def gen_wheel_slot_chips_atlas(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (36, 30, 42))
    dr = ImageDraw.Draw(img)
    gold = (250, 214, 108)
    cream = (252, 248, 232)
    red = (224, 34, 44)
    black = (30, 30, 36)
    green = (34, 174, 82)

    # --- Q1 TOP-LEFT (0..1024, 0..1024): EUROPEAN ROULETTE WHEEL ROTOR ---
    cx, cy = 512, 512
    dr.ellipse((24, 24, 1000, 1000), fill=(126, 68, 34), outline=gold, width=12)
    reds = {1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36}
    step = 360.0 / 37.0
    for i, num in enumerate(EURO_ORDER):
        a0 = i * step - 90.0
        a1 = (i + 1) * step - 90.0
        col = green if num == 0 else (red if num in reds else black)
        dr.pieslice((72, 72, 952, 952), a0, a1, fill=col, outline=gold, width=4)
    dr.ellipse((272, 272, 752, 752), fill=(110, 62, 32), outline=gold, width=10)
    dr.ellipse((392, 392, 632, 632), fill=(228, 186, 82), outline=(255, 240, 178), width=8)
    for k in range(4):
        a = k * math.pi / 2.0
        dr.line([(cx - math.cos(a) * 116, cy - math.sin(a) * 116), (cx + math.cos(a) * 116, cy + math.sin(a) * 116)],
                fill=(252, 232, 150), width=16)
    dr.ellipse((476, 476, 548, 548), fill=(246, 218, 128), outline=(120, 88, 26), width=6)

    # --- Q2 TOP-RIGHT (1024..2048, 0..1024): SLOT MACHINE CABINET + 8-SYMBOL REEL STRIP ---
    dr.rectangle((1024, 0, 1536, 1024), fill=(26, 20, 38))
    dr.rectangle((1044, 20, 1516, 300), fill=(96, 22, 68), outline=gold, width=12)
    dr.rectangle((1044, 332, 1516, 680), fill=(36, 28, 52), outline=gold, width=8)
    dr.rectangle((1044, 704, 1516, 1008), fill=(48, 20, 32), outline=gold, width=8)
    dr.text((1280, 856), "INSERT CHIPS", fill=gold, font=load_font(48, True), anchor="mm")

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
        y0 = i * 128
        dr.rectangle((1544, y0 + 4, 2040, y0 + 124), fill=bgc, outline=(180, 158, 120), width=4)
        def polygon(points, color):
            dr.polygon([(1792 + int(x * 4.70), y0 + int(y * 2)) for x, y in points], fill=color)
        def oval(x, y, r, color):
            dr.ellipse((1792 + int(4.70 * (x - r)), y0 + int(2 * (y - r)),
                        1792 + int(4.70 * (x + r)), y0 + int(2 * (y + r))), fill=color)
        shade = (84, 29, 46)
        if i == 0:
            polygon([(-19, 38), (-4, 10), (9, 8), (19, 37), (14, 38), (3, 14), (-14, 39)], (71, 105, 28))
            polygon([(4, 13), (24, 7), (34, 9), (20, 19)], (32, 138, 70))
            for x in (-16, 16):
                oval(x, 40, 14, shade); oval(x, 38, 13, fg); oval(x - 4, 34, 4, (255, 188, 158))
        elif i == 1:
            polygon([(-8, 55), (0, 20), (5, 20), (3, 55)], (122, 70, 22))
            for side in (-1, 1):
                for dy in (-10, 4, 17):
                    polygon([(0, 23), (side*14, 13+dy), (side*25, 16+dy), (side*34, 26+dy), (side*15, 22+dy)], fg)
            polygon([(-27, 56), (0, 48), (29, 56)], fg)
        elif i == 3:
            oval(0, 50, 6, shade); oval(0, 13, 6, fg)
            polygon([(-30, 48), (-20, 38), (-17, 21), (-8, 13), (8, 13), (17, 21), (20, 38), (30, 48)], shade)
            polygon([(-26, 45), (-16, 36), (-14, 22), (-7, 14), (7, 14), (14, 22), (16, 36), (26, 45)], fg)
            polygon([(-12, 38), (-10, 23), (-4, 20), (-8, 37)], cream)
        elif i == 4:
            polygon([(-35, 25), (-21, 9), (21, 9), (35, 25), (0, 56)], (19, 57, 136))
            polygon([(-31, 24), (-18, 12), (18, 12), (31, 24), (0, 51)], fg)
            polygon([(-14, 24), (0, 11), (14, 24)], (218, 253, 255))
            polygon([(-14, 26), (14, 26), (0, 51)], (45, 108, 214))
        elif i == 5:
            polygon([(-31, 16), (-15, 31), (0, 10), (15, 31), (31, 16), (23, 50), (-23, 50)], fg)
            for x, y in [(-31, 16), (0, 10), (31, 16)]:
                oval(x, y, 4, (228, 156, 24))
            polygon([(-22, 44), (22, 44), (22, 49), (-22, 49)], gold)
        else:
            dr.text((1792, y0 + 64), txt, fill=fg, font=load_font(98 if i != 7 else 84, True),
                    stroke_width=4, stroke_fill=fg, anchor="mm")

    # --- Q3 BOTTOM-LEFT (0..1024, 1024..2048): RAZOR-SHARP CASINO CHIPS & DEALER BUTTON ---
    chips = [
        ("$5",     (194, 28, 36),   (248, 244, 232)),
        ("$25",    (24, 134, 64),   (248, 244, 232)),
        ("$100",   (24, 24, 30),    (234, 196, 86)),
        ("$500",   (118, 34, 156),  (248, 244, 232)),
        ("$10K",   (218, 174, 58),  (24, 20, 28)),
        ("$1M",    (204, 214, 228), (34, 42, 64)),
        ("$10M",   (32, 26, 46),    (246, 206, 98)),
        ("DEALER", (244, 240, 228), (22, 22, 28)),
    ]
    for idx, (lbl, col, acc) in enumerate(chips):
        gx = (idx % 4) * 256
        gy = 1024 + (idx // 4) * 512
        dr.rectangle((gx, gy, gx + 256, gy + 256), fill=col)
        dr.ellipse((gx + 12, gy + 12, gx + 244, gy + 244), fill=col, outline=acc, width=12)
        for k in range(8):
            a = k * math.pi / 4.0
            dr.line([(gx + 128 + math.cos(a) * 88, gy + 128 + math.sin(a) * 88),
                     (gx + 128 + math.cos(a) * 116, gy + 128 + math.sin(a) * 116)], fill=acc, width=12)
        inner_bg = col if lbl == "DEALER" else acc
        inner_fg = acc if lbl == "DEALER" else col
        dr.ellipse((gx + 50, gy + 50, gx + 206, gy + 206), fill=inner_bg, outline=inner_fg, width=4)
        dr.ellipse((gx + 58, gy + 58, gx + 198, gy + 198), outline=inner_fg, width=2)
        dr.text((gx + 128, gy + 128), lbl, fill=inner_fg, font=load_font(36 if lbl == "DEALER" else 42, True), anchor="mm")
        # Stacked side edge stripes
        dr.rectangle((gx, gy + 256, gx + 256, gy + 512), fill=col)
        for sy in range(gy + 256, gy + 512, 32):
            dr.line([(gx, sy), (gx + 256, sy)], fill=(18, 18, 22), width=4)
            for sx in range(gx + 16, gx + 256, 64):
                dr.rectangle((sx, sy + 4, sx + 24, sy + 28), fill=acc)

    # --- Q4 BOTTOM-RIGHT (1024..2048, 1024..2048): RUBY CASINO DIE + ON/OFF PUCK + SWATCHES ---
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
        x0 = 1032 + col_i * 336
        y0 = 1032 + row_i * 336
        dr.rectangle((x0, y0, x0 + 328, y0 + 328), fill=(174, 16, 30), outline=(238, 102, 112), width=8)
        for px, py in pip_coords[fnum]:
            cxp = x0 + int(px * 328)
            cyp = y0 + int(py * 328)
            dr.ellipse((cxp - 34, cyp - 34, cxp + 34, cyp + 34), fill=(215, 206, 198))
            dr.ellipse((cxp - 30, cyp - 30, cxp + 30, cyp + 30), fill=(254, 252, 246))

    # Bottom strip (y=1720..2048, x=1024..2048): ON/OFF Puck & Swatches
    dr.rectangle((1024, 1720, 1360, 2048), fill=(246, 244, 236))
    dr.ellipse((1044, 1736, 1340, 2032), fill=(248, 246, 238), outline=(28, 28, 34), width=12)
    dr.text((1192, 1884), "ON", fill=(20, 20, 26), font=load_font(92, True), anchor="mm")
    dr.rectangle((1360, 1720, 1696, 2048), fill=(22, 22, 28))
    dr.ellipse((1380, 1736, 1676, 2032), fill=(24, 24, 30), outline=(238, 234, 224), width=12)
    dr.text((1528, 1884), "OFF", fill=(248, 246, 238), font=load_font(84, True), anchor="mm")

    dr.rectangle((1696, 1720, 1864, 2048), fill=(248, 244, 232))
    dr.rectangle((1868, 1720, 1956, 1880), fill=(255, 212, 68), outline=(255, 244, 178), width=8)
    dr.rectangle((1960, 1720, 2048, 1880), fill=(224, 28, 44), outline=(255, 140, 118), width=8)
    dr.rectangle((1868, 1884, 1956, 2048), fill=(214, 220, 228), outline=(245, 248, 252), width=6)
    dr.rectangle((1960, 1884, 2048, 2048), fill=(52, 232, 142), outline=(186, 255, 216), width=8)

    path = os.path.join(out_dir, "vf_cas_tex_wheel_slot_chips.png")
    add_subtle_grain(img, 2.2, 111).save(path)
    return path


# ---------------------------------------------------------------------------
# 12. 2048x2048 Ultra-Crisp 52-Card + Ornate Gold-Foil Card Back Atlas (256x292 per card!)
# ---------------------------------------------------------------------------
def gen_cards_atlas(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (248, 244, 236))
    dr = ImageDraw.Draw(img)
    cw, ch = 256, 292  # 8*256=2048, 7*292=2044 (identical normalized UV grid to 128x146 @ 1024!)
    ranks = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
    suits = [
        ("S", (18, 20, 26)),
        ("H", (196, 20, 32)),
        ("D", (196, 20, 32)),
        ("C", (18, 20, 26)),
    ]
    f_corner = load_font(58, True)
    f_big = load_font(114, True)
    f_court = load_font(76, True)
    f_back = load_font(44, True)

    def draw_suit_icon(cx: float, cy: float, s_code: str, r: float, col):
        if s_code == "D":
            dr.polygon([(cx, cy - r * 1.08), (cx + r * 0.78, cy), (cx, cy + r * 1.08), (cx - r * 0.78, cy)], fill=col)
        elif s_code == "H":
            dr.ellipse((cx - r * 0.88, cy - r * 0.80, cx + r * 0.08, cy + r * 0.14), fill=col)
            dr.ellipse((cx - r * 0.08, cy - r * 0.80, cx + r * 0.88, cy + r * 0.14), fill=col)
            dr.polygon([(cx - r * 0.84, cy - r * 0.12), (cx + r * 0.84, cy - r * 0.12), (cx, cy + r * 0.98)], fill=col)
        elif s_code == "S":
            dr.polygon([(cx, cy - r * 1.00), (cx + r * 0.84, cy + r * 0.16), (cx - r * 0.84, cy + r * 0.16)], fill=col)
            dr.ellipse((cx - r * 0.84, cy - r * 0.10, cx + r * 0.06, cy + r * 0.68), fill=col)
            dr.ellipse((cx - r * 0.06, cy - r * 0.10, cx + r * 0.84, cy + r * 0.68), fill=col)
            dr.polygon([(cx, cy + r * 0.24), (cx + r * 0.36, cy + r * 0.98), (cx - r * 0.36, cy + r * 0.98)], fill=col)
        else:  # Clubs
            dr.ellipse((cx - r * 0.44, cy - r * 0.94, cx + r * 0.44, cy - r * 0.04), fill=col)
            dr.ellipse((cx - r * 0.90, cy - r * 0.20, cx - r * 0.02, cy + r * 0.66), fill=col)
            dr.ellipse((cx + r * 0.02, cy - r * 0.20, cx + r * 0.90, cy + r * 0.66), fill=col)
            dr.polygon([(cx, cy + r * 0.12), (cx + r * 0.36, cy + r * 0.98), (cx - r * 0.36, cy + r * 0.98)], fill=col)

    for idx in range(52):
        s_i = idx // 13
        r_i = idx % 13
        sc, col = suits[s_i]
        rk = ranks[r_i]
        gx = (idx % 8) * cw
        gy = (idx // 8) * ch
        dr.rounded_rectangle((gx + 6, gy + 6, gx + cw - 8, gy + ch - 8), radius=16,
                             fill=(252, 249, 242), outline=(182, 174, 158), width=4)
        # Subtle fine linen card stock inner border
        dr.rounded_rectangle((gx + 14, gy + 14, gx + cw - 16, gy + ch - 16), radius=10,
                             outline=(236, 230, 218), width=2)
        dr.text((gx + 48, gy + 48), rk, fill=col, font=f_corner, anchor="mm")
        draw_suit_icon(gx + 48, gy + 100, sc, 21, col)
        dr.text((gx + cw - 48, gy + ch - 48), rk, fill=col, font=f_corner, anchor="mm")
        draw_suit_icon(gx + cw - 48, gy + ch - 100, sc, 18, col)

        if rk in ("J", "Q", "K"):
            dr.rounded_rectangle((gx + 68, gy + 56, gx + cw - 68, gy + ch - 56), radius=8,
                                 fill=(244, 234, 208), outline=(206, 168, 70), width=6)
            dr.rounded_rectangle((gx + 78, gy + 66, gx + cw - 78, gy + ch - 66), radius=4,
                                 outline=(168, 132, 48), width=2)
            dr.text((gx + cw // 2, gy + ch // 2 - 26), rk, fill=col, font=f_court, anchor="mm")
            draw_suit_icon(gx + cw // 2, gy + ch // 2 + 44, sc, 32, col)
        elif rk == "A":
            # Ornate Ace emblem with subtle gold ring
            dr.ellipse((gx + cw // 2 - 68, gy + ch // 2 - 68, gx + cw // 2 + 68, gy + ch // 2 + 68),
                       outline=(226, 204, 148), width=3)
            draw_suit_icon(gx + cw // 2, gy + ch // 2, sc, 56, col)
        else:
            dr.text((gx + cw // 2 + 6, gy + ch // 2 - 28), rk, fill=col, font=f_big, anchor="mm")
            draw_suit_icon(gx + cw // 2 + 6, gy + ch // 2 + 58, sc, 34, col)

    # Cell 52 (col 4, row 6): Ornate Crimson & Gold-Foil Vice City Casino Card Back
    bx = (52 % 8) * cw
    by = (52 // 8) * ch
    dr.rounded_rectangle((bx + 6, by + 6, bx + cw - 8, by + ch - 8), radius=16,
                         fill=(250, 246, 238), outline=(190, 180, 160), width=4)
    dr.rounded_rectangle((bx + 20, by + 20, bx + cw - 22, by + ch - 22), radius=10,
                         fill=(122, 16, 30), outline=(232, 194, 92), width=6)
    dr.rounded_rectangle((bx + 36, by + 36, bx + cw - 38, by + ch - 38), radius=6,
                         outline=(196, 156, 64), width=3)
    for dy in range(by + 48, by + ch - 48, 28):
        for dx in range(bx + 48, bx + cw - 48, 28):
            dr.polygon([(dx, dy - 9), (dx + 9, dy), (dx, dy + 9), (dx - 9, dy)], fill=(162, 34, 48))
    dr.ellipse((bx + 80, by + 96, bx + 176, by + 196), fill=(26, 16, 32), outline=(242, 206, 102), width=6)
    dr.text((bx + 128, by + 146), "VC", fill=(248, 218, 118), font=f_back, anchor="mm")

    path = os.path.join(out_dir, "vf_cas_tex_cards_atlas.png")
    add_subtle_grain(img, 1.8, 112).save(path)
    return path


# ---------------------------------------------------------------------------
# 13. 2048x2048 American 38-Pocket Roulette (0/00) + Leonida Gold & Diamond Vault Slots
# ---------------------------------------------------------------------------
def gen_roulette_us_and_slots(out_dir: str) -> str:
    img = Image.new("RGB", (SZ, SZ), (28, 24, 36))
    dr = ImageDraw.Draw(img)
    gold = (250, 214, 108)
    cream = (252, 248, 232)
    red = (224, 34, 44)
    black = (30, 30, 36)
    green = (34, 174, 82)

    # --- Q1 TOP-LEFT (0..1024, 0..1024): AMERICAN 38-POCKET ROULETTE ROTOR ---
    cx, cy = 512, 512
    dr.ellipse((24, 24, 1000, 1000), fill=(126, 68, 34), outline=gold, width=12)
    reds = {1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36}
    step = 360.0 / 38.0
    for i, num in enumerate(AMER_ORDER):
        a0 = i * step - 90.0
        a1 = (i + 1) * step - 90.0
        col = green if (num == 0 or num == 37) else (red if num in reds else black)
        dr.pieslice((72, 72, 952, 952), a0, a1, fill=col, outline=gold, width=4)
    dr.ellipse((272, 272, 752, 752), fill=(110, 62, 32), outline=gold, width=10)
    dr.ellipse((392, 392, 632, 632), fill=(228, 186, 82), outline=(255, 240, 178), width=8)
    for k in range(4):
        a = k * math.pi / 2.0
        dr.line([(cx - math.cos(a) * 116, cy - math.sin(a) * 116), (cx + math.cos(a) * 116, cy + math.sin(a) * 116)],
                fill=(252, 232, 150), width=16)
    dr.ellipse((476, 476, 548, 548), fill=(246, 218, 128), outline=(120, 88, 26), width=6)

    # --- Q2 TOP-RIGHT (1024..2048, 0..1024): AMERICAN ROULETTE FELT (0 & 00) ---
    dr.rectangle((1024, 0, 2048, 1024), fill=(26, 142, 74))
    gx0, gy0 = 1116, 136
    cw, ch = 64, 128
    dr.rectangle((gx0 - 80, gy0, gx0, gy0 + 192), fill=green, outline=gold, width=6)
    dr.rectangle((gx0 - 80, gy0 + 192, gx0, gy0 + 384), fill=green, outline=gold, width=6)
    for col in range(12):
        for row in range(3):
            num = col * 3 + (3 - row)
            x0 = gx0 + col * cw
            y0 = gy0 + row * ch
            dr.rectangle((x0, y0, x0 + cw, y0 + ch), outline=gold, width=4)
            bgc = red if num in reds else black
            dr.ellipse((x0 + 6, y0 + 20, x0 + cw - 6, y0 + ch - 20), fill=bgc)
    oy = gy0 + 3 * ch
    for i in range(3):
        dr.rectangle((gx0 + i * 256, oy, gx0 + (i + 1) * 256, oy + 92), outline=gold, width=4)
    oy2 = oy + 92
    for i, fc in enumerate([None, None, red, black, None, None]):
        dr.rectangle((gx0 + i * 128, oy2, gx0 + (i + 1) * 128, oy2 + 104), fill=fc, outline=gold, width=4)
    dr.rectangle((1932, 792, 1988, 844), fill=cream)
    dr.rectangle((1024, 928, 2048, 1024), fill=(58, 30, 18))
    dr.line([(1024, 928), (2048, 928)], fill=gold, width=6)

    # --- Q3 BOTTOM-LEFT (0..1024, 1024..2048): LEONIDA GOLD 5-REEL SLOT CABINET ---
    dr.rectangle((0, 1024, 1024, 2048), fill=(38, 26, 12))
    dr.rectangle((28, 1044, 996, 1324), fill=(116, 74, 14), outline=gold, width=12)
    dr.rectangle((28, 1356, 996, 1704), fill=(48, 34, 16), outline=gold, width=8)
    dr.rectangle((28, 1728, 996, 2028), fill=(66, 44, 14), outline=gold, width=8)
    dr.text((512, 1876), "5-REEL PROGRESSIVE", fill=gold, font=load_font(56, True), anchor="mm")

    # --- Q4 BOTTOM-RIGHT (1024..2048, 1024..2048): DIAMOND VAULT VIP SLOT CABINET ---
    dr.rectangle((1024, 1024, 2048, 2048), fill=(12, 22, 42))
    dr.rectangle((1052, 1044, 2020, 1324), fill=(16, 48, 92), outline=(146, 226, 255), width=12)
    dr.rectangle((1052, 1356, 2020, 1704), fill=(18, 32, 58), outline=gold, width=8)
    dr.rectangle((1052, 1728, 2020, 2028), fill=(22, 40, 74), outline=(146, 226, 255), width=8)
    dr.text((1536, 1876), "VIP SOVEREIGN CLUB", fill=(186, 242, 255), font=load_font(52, True), anchor="mm")

    dr.rectangle((998, 1408, 1048, 1880), fill=(235, 181, 84))
    path = os.path.join(out_dir, "vf_cas_tex_roulette_us.png")
    add_subtle_grain(img, 2.2, 113).save(path)
    return path


def generate_all_textures(out_dir: str) -> dict[str, str]:
    os.makedirs(out_dir, exist_ok=True)
    out: dict[str, str] = {}

    for stem, fn in [
        ("marble_foyer",    gen_marble_foyer),
        ("foyer_medallion", gen_foyer_medallion),
        ("carpet_main",     gen_carpet_main),
        ("carpet_vip",      gen_carpet_vip),
        ("wall_luxury",     gen_wall_luxury),
        ("wall_vip",        gen_wall_vip),
        ("ceiling_gold",    gen_ceiling_gold),
        ("vault_steel",     gen_vault_steel),
        ("felt_tables",     gen_felt_tables_atlas),
    ]:
        d_p, n_p, s_p = fn(out_dir)
        out[f"vf_cas_tex_{stem}"] = d_p
        out[f"vf_cas_norm_{stem}"] = n_p
        out[f"vf_cas_spec_{stem}"] = s_p

    for stem, vip in [("felt_poker", False), ("felt_poker_vip", True)]:
        d_p, n_p, s_p = gen_felt_poker(out_dir, vip=vip)
        out[f"vf_cas_tex_{stem}"] = d_p
        out[f"vf_cas_norm_{stem}"] = n_p
        out[f"vf_cas_spec_{stem}"] = s_p

    out["vf_cas_tex_wheel_slot_chips"] = gen_wheel_slot_chips_atlas(out_dir)
    out["vf_cas_tex_cards_atlas"]      = gen_cards_atlas(out_dir)
    out["vf_cas_tex_roulette_us"]      = gen_roulette_us_and_slots(out_dir)
    out["vf_cas_pbr_flat_normal"]      = gen_pbr_flat_normal(out_dir)
    out["vf_cas_pbr_satin_spec"]       = gen_pbr_satin_spec(out_dir)
    out["vf_cas_pbr_flat_detail"]      = gen_pbr_flat_detail(out_dir)
    return out


if __name__ == "__main__":
    import sys
    out = sys.argv[1] if len(sys.argv) > 1 else "textures_out"
    res = generate_all_textures(out)
    print(f"Generated {len(res)} 2048px/1024px luxury Vice City Casino PBR textures in {out}")
