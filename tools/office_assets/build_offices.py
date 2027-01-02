#!/usr/bin/env python3
"""VicePlus — Photorealistic 2048px PBR Walk-In 3D Architectural Offices Pack Compiler.

Replaces every outdoor folding-chair / patio-umbrella / bare-parking-lot desk across
Leonida with genuine walk-in 3D architectural offices & showroom pavilions using the
exact proven RAGE9 2048x2048 BC7_UNORM_SRGB + 1024x1024 BumpTex + 1024x1024 SpecularTex
+ Tier-3 HD Mip-0 streaming + solid box collision pipeline:

  1. `vf_off_luxury_glass`  (5.4m x 4.4m x 3.40m, 2.2m entry) — Calacatta travertine, fluted walnut & bronze glass showroom/brokerage
  2. `vf_off_coastal_cedar` (5.2m x 4.0m x 3.25m, 2.1m entry) — Warm cedar siding, white trim & bronze glass marina/airfield office
  3. `vf_off_ranch_cabin`   (5.2m x 4.0m x 3.30m, 2.1m entry) — River stone wainscot, oiled ranch timber & iron equestrian office
  4. `vf_off_surf_shop`     (4.8m x 3.8m x 3.15m, 2.1m entry) — Pastel-teal boardwalk clapboard & driftwood surf/skate shop cabin
  5. `vf_off_pet_boutique`  (3.8m x 3.2m x 3.05m, 1.7m entry) — Compact cream stucco & seafoam-teal vet pet care boutique
  6. `vf_off_motel_office`  (3.8m x 3.2m x 3.05m, 1.7m entry) — Compact Vice City Art Deco coral-cream motel front office

Plus 6 compact shared invisible solid box collisions (`vf_off_col_*`) for full & compact
footprints (back wall, side walls, front doorway piers — zero blocked doorways, zero wall-clipping!).

Outputs:
  build/office_stream/
    stream/addon/vf_off_*.zdr + vf_off_vis_types.ztyp + vf_off_col_types.ztyp
    textures/vicefix_offices/vf_off_*.dgtex
    manifest.json (with exact MM3-64 model hashes for Luau!)
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import math
import os
import pathlib
import shutil
import sys
import time
import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = pathlib.Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[1]
CASINO_TOOLS = REPO_ROOT / "tools" / "casino_assets"
sys.path.insert(0, str(CASINO_TOOLS))

import build_all as cas_build  # noqa: E402
import gen_meshes as gm        # noqa: E402
import gen_textures as gt      # noqa: E402

import drawable_write as dw    # noqa: E402
import mesh as mesh_mod        # noqa: E402
import rsc8                    # noqa: E402
import zdr_slots               # noqa: E402
from rhash import mm3_64       # noqa: E402

SZ = 2048
PBR_SZ = 1024
HALF = SZ // 2


# ---------------------------------------------------------------------------
# 1. Procedural 2048x2048 PBR Atlas Generators (4 x 1024x1024 Quadrants)
#    Q0 (0.0..0.5, 0.0..0.5): Exterior Facade Cladding
#    Q1 (0.5..1.0, 0.0..0.5): Interior Feature Wall & Floor Slab
#    Q2 (0.0..0.5, 0.5..1.0): Roof Canopy, Trim, Bronze/Timber Mullions & Warm Ceiling Lights
#    Q3 (0.5..1.0, 0.5..1.0): Architectural Storefront Glass & Engraved Fascia Sign Band
# ---------------------------------------------------------------------------
def _make_plank_tile(size: int, base_rgb: tuple[float, float, float], grain_amp: float,
                     n_planks: int, seam_dark: float, seed: int, vertical: bool = False) -> tuple[np.ndarray, np.ndarray]:
    f1 = gt.tileable_fbm(size, base_grid=8, octaves=5, seed=seed)
    f2 = gt.tileable_fbm(size, base_grid=32, octaves=4, seed=seed + 19)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    along = yy if vertical else xx
    across = xx if vertical else yy
    plank_w = float(size) / float(n_planks)
    pid = np.floor(across / plank_w).astype(np.int32) % n_planks
    ploc = (across % plank_w) / plank_w

    rng = np.random.default_rng(seed + 71)
    # Cohesive warm wood luminance variation (1D brightness shift — zero pastel RGB cast!)
    p_lum = rng.uniform(-14.0, 14.0, n_planks).astype(np.float32)
    p_shift = np.stack([p_lum * 1.0, p_lum * 0.92, p_lum * 0.82], axis=-1)
    p_phase = rng.uniform(0.0, 6.28, n_planks).astype(np.float32)

    # Organic stretched wood grain along plank axis
    wood_wave = np.sin(across * 0.14 + f1 * 9.0 + p_phase[pid]) * 0.5 + 0.5
    grain = (wood_wave * 0.65 + f2 * 0.35 - 0.5) * grain_amp
    seam = ((ploc < 0.045) | (ploc > 0.955)).astype(np.float32)
    bevel = np.clip(np.minimum(ploc, 1.0 - ploc) * 14.0, 0.0, 1.0)

    rgb = np.zeros((size, size, 3), dtype=np.float32)
    for c in range(3):
        rgb[..., c] = base_rgb[c] + p_shift[pid, c] + grain - seam * seam_dark
    h = np.clip(0.55 + bevel * 0.32 + (wood_wave - 0.5) * 0.08 + (f2 - 0.5) * 0.05 - seam * 0.45, 0.0, 1.0)
    return np.clip(rgb, 0.0, 255.0), h


def _make_stone_slab_tile(size: int, base_rgb: tuple[float, float, float], vein_rgb: tuple[float, float, float],
                          cols: int, rows: int, seed: int) -> tuple[np.ndarray, np.ndarray]:
    veins, cloud = gt._marble_vein_field(size, seed=seed, freq=4.0, warp=2.2)
    yy, xx = np.mgrid[0:size, 0:size]
    cw, rh = size // cols, size // rows
    # Running-bond ashlar stagger on odd rows
    stagger = ((yy // rh) % 2) * (cw // 2)
    sx = (xx + stagger) % size
    tx = sx // cw
    ty = yy // rh
    lx = sx % cw
    ly = yy % rh
    rng = np.random.default_rng(seed + 53)
    # Cohesive warm quarry-stone luminance variation per slab (zero artificial pink/green cast!)
    s_lum = rng.uniform(-8.5, 8.5, (rows + 1, cols + 1)).astype(np.float32)
    tint = np.stack([s_lum * 1.0, s_lum * 0.95, s_lum * 0.88], axis=-1)
    t_px = tint[ty % rows, tx % cols]
    grout = ((lx < 4) | (lx >= cw - 3) | (ly < 4) | (ly >= rh - 3)).astype(np.float32)

    rgb = np.zeros((size, size, 3), dtype=np.float32)
    for c in range(3):
        val = base_rgb[c] - cloud * 16.0 + (vein_rgb[c] - base_rgb[c]) * veins * 0.75 + t_px[..., c]
        rgb[..., c] = val * (1.0 - grout * 0.38) + 72.0 * (grout * 0.38)
    h = np.clip(0.84 - grout * 0.58 - veins * 0.06, 0.0, 1.0)
    return np.clip(rgb, 0.0, 255.0), h


def _make_stucco_tile(size: int, base_rgb: tuple[float, float, float], accent_rgb: tuple[float, float, float],
                      seed: int) -> tuple[np.ndarray, np.ndarray]:
    f1 = gt.tileable_fbm(size, base_grid=10, octaves=5, seed=seed)
    f2 = gt.tileable_fbm(size, base_grid=48, octaves=3, seed=seed + 31)
    yy = np.mgrid[0:size, 0:size][0].astype(np.float32) / float(size)
    rgb = np.zeros((size, size, 3), dtype=np.float32)
    for c in range(3):
        rgb[..., c] = base_rgb[c] + (f1 - 0.5) * 18.0 + (f2 - 0.5) * 14.0
    # Crisp Art Deco architectural dado stripe along lower quarter + recessed reveal lines
    band = ((yy > 0.78) & (yy < 0.85)) | ((yy > 0.05) & (yy < 0.09))
    for c in range(3):
        rgb[..., c] = np.where(band, accent_rgb[c] + (f2 - 0.5) * 8.0, rgb[..., c])
    groove = ((np.abs(yy - 0.78) < 0.006) | (np.abs(yy - 0.85) < 0.006) | (np.abs(yy - 0.09) < 0.006)).astype(np.float32)
    rgb *= (1.0 - groove * 0.35)[:, :, None]
    h = np.clip(0.65 + (f2 - 0.5) * 0.18 - groove * 0.45, 0.0, 1.0)
    return np.clip(rgb, 0.0, 255.0), h


def _make_q2_trim_and_lights(size: int, trim_rgb: tuple[int, int, int], canopy_rgb: tuple[int, int, int],
                             accent_rgb: tuple[int, int, int], seed: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Q2 layout (1024x1024):
      Top half    (v 0.00..0.50 within Q2): Dark architectural metal/timber trim & roof fascia
      Bottom-left (u 0.00..0.50, v 0.50..1.00): Canopy / soffit / roof panels
      Bottom-right(u 0.50..1.00, v 0.50..1.00): Warm luminous recessed LED ceiling light diffuser!
    """
    half = size // 2
    f1 = gt.tileable_fbm(size, base_grid=16, octaves=4, seed=seed)
    rgb = np.zeros((size, size, 3), dtype=np.float32)
    h = np.full((size, size), 0.72, dtype=np.float32)
    # Specular: R=spec, G=roughness, B=metal
    spec = np.zeros((size, size, 3), dtype=np.float32)

    # Top half: brushed dark bronze / architectural fascia metal
    for c in range(3):
        rgb[:half, :, c] = trim_rgb[c] + (f1[:half, :] - 0.5) * 14.0
    # Accent pinstripe across middle of fascia
    rgb[half - 34:half - 18, :, 0] = accent_rgb[0]
    rgb[half - 34:half - 18, :, 1] = accent_rgb[1]
    rgb[half - 34:half - 18, :, 2] = accent_rgb[2]
    spec[:half, :, 0] = 210.0; spec[:half, :, 1] = 68.0; spec[:half, :, 2] = 215.0

    # Bottom-left: canopy / ceiling soffit panels
    for c in range(3):
        rgb[half:, :half, c] = canopy_rgb[c] + (f1[half:, :half] - 0.5) * 16.0
    # Subtle coffered ceiling panel grooves
    for g in range(half, size, 128):
        rgb[g:g + 4, :half, :] *= 0.72
        h[g:g + 4, :half] = 0.25
    for g in range(0, half, 128):
        rgb[half:, g:g + 4, :] *= 0.72
        h[half:, g:g + 4] = 0.25
    spec[half:, :half, 0] = 95.0; spec[half:, :half, 1] = 175.0; spec[half:, :half, 2] = 30.0

    # Bottom-right: warm frosted architectural ceiling glow panel
    yy, xx = np.mgrid[0:half, 0:half].astype(np.float32) / float(half)
    dist = np.hypot((xx - 0.5) * 1.4, (yy - 0.5) * 1.4)
    glow = np.clip(1.0 - dist * 0.35, 0.72, 1.0)
    rgb[half:, half:, 0] = 255.0 * glow
    rgb[half:, half:, 1] = 238.0 * glow
    rgb[half:, half:, 2] = 196.0 * glow
    h[half:, half:] = 0.85
    spec[half:, half:, 0] = 160.0; spec[half:, half:, 1] = 50.0; spec[half:, half:, 2] = 40.0
    return np.clip(rgb, 0.0, 255.0), h, spec


def _make_q3_glass_and_sign(size: int, glass_top: tuple[int, int, int], glass_bot: tuple[int, int, int],
                            sign_bg: tuple[int, int, int], sign_fg: tuple[int, int, int],
                            sign_text: str, sub_text: str, seed: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Q3 layout (1024x1024):
      Top half    (v 0.00..0.55): Mirror-tinted architectural storefront glass with sky/interior reflection gradient & mullions
      Bottom half (v 0.55..1.00): Crisp engraved architectural fascia sign band (`VICE PREMIER REALTY`, etc.)!
    """
    split = int(size * 0.55)
    f1 = gt.tileable_fbm(size, base_grid=8, octaves=4, seed=seed)
    rgb = np.zeros((size, size, 3), dtype=np.float32)
    h = np.full((size, size), 0.78, dtype=np.float32)
    spec = np.zeros((size, size, 3), dtype=np.float32)

    # Top: deep tinted architectural storefront glass with diagonal sunlight reflection sheen
    yy, xx = np.mgrid[0:split, 0:size].astype(np.float32)
    ty = yy / float(split)
    tx = xx / float(size)
    sheen = np.exp(-np.square((tx * 0.9 + ty * 0.65) - 0.62) * 28.0) * 58.0
    sheen += np.exp(-np.square((tx * 0.9 + ty * 0.65) - 0.84) * 55.0) * 32.0
    for c in range(3):
        base = glass_top[c] * (1.0 - ty) + glass_bot[c] * ty
        rgb[:split, :, c] = base + sheen + (f1[:split, :] - 0.5) * 8.0
    # Crisp perimeter glazing gasket frame
    rgb[:14, :, :] = 34; rgb[split - 14:split, :, :] = 34
    rgb[:split, :14, :] = 34; rgb[:split, size - 14:, :] = 34
    h[:14, :] = 0.95; h[split - 14:split, :] = 0.95
    h[:split, :14] = 0.95; h[:split, size - 14:] = 0.95
    # Ultra-low roughness mirror-reflective storefront glass!
    spec[:split, :, 0] = 248.0; spec[:split, :, 1] = 18.0; spec[:split, :, 2] = 220.0

    # Bottom: architectural engraved signboard band rendered with crisp supersampled typography
    sign_h = size - split
    simg = Image.new("RGB", (size, sign_h), sign_bg)
    dr = ImageDraw.Draw(simg)
    # Brushed border frame
    dr.rectangle((14, 14, size - 14, sign_h - 14), outline=sign_fg, width=5)
    dr.rectangle((26, 26, size - 26, sign_h - 26), outline=tuple(max(0, c - 45) for c in sign_fg), width=2)
    f_main = gt.load_font(82, bold=True)
    f_sub = gt.load_font(38, bold=False)
    bb1 = dr.textbbox((0, 0), sign_text, font=f_main)
    tw1 = bb1[2] - bb1[0]
    dr.text(((size - tw1) // 2, int(sign_h * 0.20)), sign_text, fill=sign_fg, font=f_main)
    bb2 = dr.textbbox((0, 0), sub_text, font=f_sub)
    tw2 = bb2[2] - bb2[0]
    sub_col = tuple(min(255, int(sign_fg[k] * 0.88 + 24)) for k in range(3))
    dr.text(((size - tw2) // 2, int(sign_h * 0.62)), sub_text, fill=sub_col, font=f_sub)
    sarr = np.asarray(simg, dtype=np.float32)
    rgb[split:, :, :] = sarr + (f1[split:, :] - 0.5)[:, :, None] * 6.0
    spec[split:, :, 0] = 195.0; spec[split:, :, 1] = 75.0; spec[split:, :, 2] = 180.0
    return np.clip(rgb, 0.0, 255.0), h, spec


def generate_office_atlas(out_dir: pathlib.Path, spec: dict) -> tuple[pathlib.Path, pathlib.Path, pathlib.Path]:
    """Build 2048x2048 Diffuse + 1024x1024 Normal + 1024x1024 Specular PBR atlas for one office style."""
    style = spec["id"]
    seed = spec["seed"]
    diff = np.zeros((SZ, SZ, 3), dtype=np.float32)
    height = np.full((SZ, SZ), 0.7, dtype=np.float32)
    spec_map = np.zeros((SZ, SZ, 3), dtype=np.float32)

    # Q0: Exterior Cladding
    ext_kind = spec["ext_kind"]
    if ext_kind == "stone":
        q0_d, q0_h = _make_stone_slab_tile(HALF, spec["ext_rgb"], spec["ext_vein"], 4, 6, seed)
        q0_s = (165.0, 58.0, 45.0)  # honed travertine / limestone sheen
    elif ext_kind == "cedar":
        q0_d, q0_h = _make_plank_tile(HALF, spec["ext_rgb"], 28.0, 14, 48.0, seed, vertical=False)
        q0_s = (110.0, 142.0, 20.0)
    elif ext_kind == "ranch":
        # Lower half stacked river stone, upper half rich oiled timber planks
        st_d, st_h = _make_stone_slab_tile(HALF, (132, 122, 110), (74, 66, 58), 5, 10, seed)
        wd_d, wd_h = _make_plank_tile(HALF, spec["ext_rgb"], 32.0, 12, 54.0, seed + 5, vertical=False)
        q0_d = np.vstack([wd_d[:HALF // 2], st_d[HALF // 2:]])
        q0_h = np.vstack([wd_h[:HALF // 2], st_h[HALF // 2:]])
        q0_s = (95.0, 168.0, 18.0)
    else:  # stucco
        q0_d, q0_h = _make_stucco_tile(HALF, spec["ext_rgb"], spec["accent_rgb"], seed)
        q0_s = (82.0, 186.0, 14.0)

    diff[:HALF, :HALF] = q0_d
    height[:HALF, :HALF] = q0_h
    spec_map[:HALF, :HALF, 0] = q0_s[0]; spec_map[:HALF, :HALF, 1] = q0_s[1]; spec_map[:HALF, :HALF, 2] = q0_s[2]

    # Q1: Interior Feature Wall (top half) & Floor Slab (bottom half)
    if spec["int_wall_kind"] == "walnut":
        iw_d, iw_h = _make_plank_tile(HALF, spec["int_wall_rgb"], 26.0, 26, 46.0, seed + 101, vertical=True)
        iw_s = (145.0, 92.0, 35.0)
    else:
        iw_d, iw_h = _make_plank_tile(HALF, spec["int_wall_rgb"], 22.0, 16, 36.0, seed + 101, vertical=False)
        iw_s = (115.0, 138.0, 22.0)
    if spec["floor_kind"] == "marble":
        fl_d, fl_h = _make_stone_slab_tile(HALF, spec["floor_rgb"], (155, 138, 114), 4, 4, seed + 202)
        fl_s = (215.0, 34.0, 75.0)  # mirror-polished stone floor!
    else:
        fl_d, fl_h = _make_plank_tile(HALF, spec["floor_rgb"], 26.0, 12, 44.0, seed + 202, vertical=True)
        fl_s = (128.0, 118.0, 25.0)

    diff[:HALF // 2, HALF:] = iw_d[:HALF // 2]
    height[:HALF // 2, HALF:] = iw_h[:HALF // 2]
    spec_map[:HALF // 2, HALF:, 0] = iw_s[0]; spec_map[:HALF // 2, HALF:, 1] = iw_s[1]; spec_map[:HALF // 2, HALF:, 2] = iw_s[2]

    diff[HALF // 2:HALF, HALF:] = fl_d[HALF // 2:]
    height[HALF // 2:HALF, HALF:] = fl_h[HALF // 2:]
    spec_map[HALF // 2:HALF, HALF:, 0] = fl_s[0]; spec_map[HALF // 2:HALF, HALF:, 1] = fl_s[1]; spec_map[HALF // 2:HALF, HALF:, 2] = fl_s[2]

    # Q2: Trim / Canopy / Warm Ceiling Light Diffusers
    q2_d, q2_h, q2_s = _make_q2_trim_and_lights(HALF, spec["trim_rgb"], spec["canopy_rgb"], spec["accent_rgb"], seed + 303)
    diff[HALF:, :HALF] = q2_d
    height[HALF:, :HALF] = q2_h
    spec_map[HALF:, :HALF] = q2_s

    # Q3: Storefront Glass & Engraved Fascia Sign
    q3_d, q3_h, q3_s = _make_q3_glass_and_sign(
        HALF, spec["glass_top"], spec["glass_bot"],
        spec["sign_bg"], spec["sign_fg"], spec["sign_title"], spec["sign_sub"], seed + 404,
    )
    diff[HALF:, HALF:] = q3_d
    height[HALF:, HALF:] = q3_h
    spec_map[HALF:, HALF:] = q3_s

    out_dir.mkdir(parents=True, exist_ok=True)
    d_img = gt.add_subtle_grain(Image.fromarray(np.clip(diff, 0, 255).astype(np.uint8), "RGB"), amp=2.2, seed=seed)
    d_path = out_dir / f"vf_off_tex_{style}.png"
    d_img.save(d_path)

    n_img = gt.height_to_normal(height, strength=3.0).resize((PBR_SZ, PBR_SZ), Image.Resampling.LANCZOS)
    s_img = Image.fromarray(np.clip(spec_map, 0, 255).astype(np.uint8), "RGB").resize((PBR_SZ, PBR_SZ), Image.Resampling.LANCZOS)
    n_path = out_dir / f"vf_off_norm_{style}.png"
    s_path = out_dir / f"vf_off_spec_{style}.png"
    n_img.save(n_path)
    s_img.save(s_path)
    return d_path, n_path, s_path


# ---------------------------------------------------------------------------
# 2. Walk-In 3D Architectural Pavilion Geometry Generator
#    Local basis matches GTA VI entity heading (NPC at (0,0,0) facing +Y):
#      +Y = Forward (toward walk-in front doorway & customer)
#      +X = Right
#      +Z = Up (z=0.0 = ground grade; foundation sinks to -0.35m for slope safety!)
# ---------------------------------------------------------------------------
UV_EXT   = (0.015, 0.015, 0.485, 0.485)
UV_IWALL = (0.515, 0.015, 0.985, 0.235)
UV_FLOOR = (0.515, 0.265, 0.985, 0.485)
UV_TRIM  = (0.015, 0.515, 0.485, 0.735)
UV_SOFF  = (0.015, 0.765, 0.235, 0.985)
UV_LIGHT = (0.265, 0.765, 0.485, 0.985)
UV_GLASS = (0.515, 0.515, 0.985, 0.760)
UV_SIGN  = (0.508, 0.785, 0.992, 0.992)


def build_office_mesh(obj_path: pathlib.Path, width: float, depth: float, height: float,
                      door_w: float, pitched: bool = False) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
    ob = gm.ObjBuilder()
    hw = width * 0.5
    y_back = -depth * 0.44
    y_front = depth * 0.56
    t = 0.20  # crisp 20cm architectural walls
    fl_z = 0.04
    hd_w = door_w * 0.5
    door_h = min(2.48, height - 0.55)

    # 1. Flush Grade Floor Slab (`z0 = 0.0` so RAGE9 CREATE_OBJECT keeps bbMin.z=0 and NEVER lifts the office 35cm!)
    ob.box(-hw - 0.08, y_back - 0.08, 0.00, hw + 0.08, y_front + 0.24, fl_z, uv_rect=UV_TRIM, skip_faces=("top", "bottom"))
    ob.box(-hw - 0.08, y_back - 0.08, 0.00, hw + 0.08, y_front + 0.24, fl_z, uv_rect=UV_FLOOR, skip_faces=("east", "west", "north", "south", "bottom"))

    # 2. Back Solid Structural Wall (exterior stone/cedar/stucco + bright sunlit interior paneling)
    ob.box(-hw, y_back - t, fl_z, hw, y_back, height, uv_rect=UV_EXT, skip_faces=("north", "bottom"))
    ob.box(-hw + t, y_back, fl_z, hw - t, y_back + 0.05, height - 0.06, uv_rect=UV_IWALL, skip_faces=("south", "bottom"))
    # Sleek built-in architectural credenza along back interior wall
    ob.box(-hw + 0.45, y_back + 0.05, fl_z, hw - 0.45, y_back + 0.42, fl_z + 0.78, uv_rect=UV_TRIM, skip_faces=("bottom",))

    # 3. Left & Right Side Walls with REAL OPEN-AIR DAYLIGHT ARCHITECTURAL WINDOWS
    #    (Lets real GTA VI raytraced sunlight & sky GI pour straight onto the broker and interior desk!)
    win_y0 = y_back + 0.65
    win_y1 = y_front - 0.45
    sill_z = 0.88
    lintel_z = door_h
    for sx_sign in (-1.0, 1.0):
        x0 = -hw if sx_sign < 0 else hw - t
        x1 = -hw + t if sx_sign < 0 else hw
        # Rear corner pier & front corner pier
        ob.box(x0, y_back, fl_z, x1, win_y0, height, uv_rect=UV_EXT, skip_faces=("bottom",))
        ob.box(x0, win_y1, fl_z, x1, y_front, height, uv_rect=UV_EXT, skip_faces=("bottom",))
        # Lower sill wall & upper header lintel
        ob.box(x0, win_y0, fl_z, x1, win_y1, sill_z, uv_rect=UV_EXT, skip_faces=("bottom",))
        ob.box(x0, win_y0, lintel_z, x1, win_y1, height, uv_rect=UV_EXT, skip_faces=("bottom",))
        # Crisp perimeter architectural frame + slender center mullion (open daylight panes!)
        gx = (x0 + x1) * 0.5
        ob.box(gx - 0.055, win_y0, sill_z, gx + 0.055, win_y1, sill_z + 0.06, uv_rect=UV_TRIM)
        ob.box(gx - 0.055, win_y0, lintel_z - 0.06, gx + 0.055, win_y1, lintel_z, uv_rect=UV_TRIM)
        ob.box(gx - 0.055, win_y0, sill_z, gx + 0.055, win_y0 + 0.06, lintel_z, uv_rect=UV_TRIM)
        ob.box(gx - 0.055, win_y1 - 0.06, sill_z, gx + 0.055, win_y1, lintel_z, uv_rect=UV_TRIM)
        mid_y = 0.5 * (win_y0 + win_y1)
        ob.box(gx - 0.035, mid_y - 0.03, sill_z, gx + 0.035, mid_y + 0.03, lintel_z, uv_rect=UV_TRIM)

    # 4. Front Storefront Wall with WIDE OPEN Walk-In Central Doorway + Flanking Glass Showcase Bays!
    # Left pier (-hw .. -hd_w) and Right pier (+hd_w .. +hw)
    for sx0, sx1 in ((-hw, -hd_w), (hd_w, hw)):
        # Outer solid column + inner door jamb post
        if sx0 < 0:
            c0, c1, g0, g1 = sx0, sx0 + 0.34, sx0 + 0.34, sx1 - 0.12
            j0, j1 = sx1 - 0.12, sx1
        else:
            j0, j1, g0, g1 = sx0, sx0 + 0.12, sx0 + 0.12, sx1 - 0.34
            c0, c1 = sx1 - 0.34, sx1
        ob.box(c0, y_front - t, fl_z, c1, y_front, height, uv_rect=UV_EXT, skip_faces=("bottom",))
        ob.box(j0, y_front - t, fl_z, j1, y_front, height, uv_rect=UV_TRIM, skip_faces=("bottom",))
        if g1 - g0 > 0.20:
            ob.box(g0, y_front - t, fl_z, g1, y_front, 0.72, uv_rect=UV_EXT, skip_faces=("bottom",))
            ob.box(g0, y_front - t, door_h, g1, y_front, height, uv_rect=UV_EXT, skip_faces=("bottom",))
            ob.box(g0, y_front - t * 0.5 - 0.02, 0.72, g1, y_front - t * 0.5 + 0.02, door_h, uv_rect=UV_GLASS)

    # Doorway Header Transom & Crisp Door Frame Trim
    ob.box(-hd_w, y_front - t, door_h, hd_w, y_front, height, uv_rect=UV_EXT)
    ob.box(-hd_w - 0.04, y_front - t - 0.02, door_h - 0.06, hd_w + 0.04, y_front + 0.03, door_h + 0.04, uv_rect=UV_TRIM)

    # 5. Architectural Roof Slab + Cantilevered Entry Canopy + Parapet Fascia + Signboard!
    roof_ov_side = 0.28
    roof_ov_front = 0.85
    roof_ov_back = 0.24
    ob.box(-hw - roof_ov_side, y_back - t - roof_ov_back, height,
           hw + roof_ov_side, y_front + roof_ov_front, height + 0.24, uv_rect=UV_TRIM, skip_faces=("bottom",))
    # Interior coffered ceiling soffit underneath roof
    ob.box(-hw - roof_ov_side + 0.04, y_back - t - roof_ov_back + 0.04, height - 0.03,
           hw + roof_ov_side - 0.04, y_front + roof_ov_front - 0.04, height + 0.01, uv_rect=UV_SOFF, skip_faces=("top",))

    # Recessed Warm Luminous Ceiling Light Panels (2 inside + 1 canopy entry downlight!)
    for ly in (y_back + depth * 0.34, y_back + depth * 0.72, y_front + 0.42):
        lw = min(1.5, width * 0.34)
        ob.box(-lw, ly - 0.24, height - 0.055, lw, ly + 0.24, height - 0.01, uv_rect=UV_LIGHT, skip_faces=("top",))

    if pitched:
        # Clean architectural hipped/stepped coastal/ranch roof cap
        ob.box(-hw - 0.14, y_back - t - 0.10, height + 0.24,
               hw + 0.14, y_front + 0.62, height + 0.42, uv_rect=UV_SOFF, skip_faces=("bottom",))
        ob.box(-hw + 0.45, y_back + 0.25, height + 0.42,
               hw - 0.45, y_front + 0.18, height + 0.56, uv_rect=UV_TRIM, skip_faces=("bottom",))
    else:
        # Clean modern Vice City parapet cornice
        ob.box(-hw - roof_ov_side + 0.06, y_back - t - roof_ov_back + 0.06, height + 0.24,
               hw + roof_ov_side - 0.06, y_front + roof_ov_front - 0.06, height + 0.38, uv_rect=UV_EXT, skip_faces=("bottom",))

    # Front Architectural Engraved Fascia Signboard centered right above entry canopy (faces +Y outward!)
    sign_w = min(width * 0.86, 3.60)
    sign_h = 0.52
    sy = y_front + roof_ov_front + 0.02
    sz0 = height - 0.06
    sz1 = sz0 + sign_h
    # Dark backing box + front-facing UV_SIGN quad oriented +Y outward so text reads left-to-right!
    ob.box(-sign_w * 0.5 - 0.05, sy - 0.08, sz0 - 0.04, sign_w * 0.5 + 0.05, sy, sz1 + 0.04, uv_rect=UV_TRIM)
    su0, sv0, su1, sv1 = UV_SIGN
    # Facing +Y: viewer looking in -Y sees left = +X? WAIT: check right-hand rule!
    # Standing outside at y > sy looking toward -Y (into office):
    #   World +Z is Up, Forward is -Y, so Viewer's Right is -X and Viewer's Left is +X!
    #   Wait: cross(right=-X, up=+Z) = (-1,0,0) x (0,0,1) = (0,+1,0) = +Y outward normal!
    #   So left edge of text is at +sign_w/2, right edge of text is at -sign_w/2!
    ob.quad(
        ( sign_w * 0.5, sy + 0.006, sz0),
        (-sign_w * 0.5, sy + 0.006, sz0),
        (-sign_w * 0.5, sy + 0.006, sz1),
        ( sign_w * 0.5, sy + 0.006, sz1),
        (0.0, 1.0, 0.0),
        (su0, sv1), (su1, sv1), (su1, sv0), (su0, sv0),
    )

    # Interior Architectural Baseboards & Entry Canopy Columns (sleek dark bronze posts clear of doorway!)
    for cx in (-hw + 0.14, hw - 0.14):
        ob.box(cx - 0.07, y_front + roof_ov_front - 0.22, fl_z,
               cx + 0.07, y_front + roof_ov_front - 0.08, height, uv_rect=UV_TRIM)

    return ob.write(str(obj_path))


# ---------------------------------------------------------------------------
# 3. Office Catalog Specifications (6 Bespoke Styles + Shared Box Collisions)
# ---------------------------------------------------------------------------
OFFICE_SPECS = [
    {
        "id": "luxury_glass",
        "width": 5.4, "depth": 4.4, "height": 3.35, "door_w": 2.2, "pitched": False,
        "seed": 501,
        "ext_kind": "stone", "ext_rgb": (226, 218, 204), "ext_vein": (166, 152, 134),
        "int_wall_kind": "walnut", "int_wall_rgb": (176, 138, 98),
        "floor_kind": "marble", "floor_rgb": (234, 228, 218),
        "trim_rgb": (42, 38, 36), "canopy_rgb": (212, 206, 198), "accent_rgb": (214, 174, 92),
        "glass_top": (42, 64, 82), "glass_bot": (18, 26, 36),
        "sign_bg": (28, 26, 32), "sign_fg": (228, 192, 114),
        "sign_title": "LEONIDA PREMIER", "sign_sub": "LUXURY REALTY & SHOWROOM",
    },
    {
        "id": "coastal_cedar",
        "width": 5.2, "depth": 4.0, "height": 3.20, "door_w": 2.1, "pitched": True,
        "seed": 602,
        "ext_kind": "cedar", "ext_rgb": (152, 106, 68), "ext_vein": (110, 74, 44),
        "int_wall_kind": "plank", "int_wall_rgb": (224, 220, 210),
        "floor_kind": "plank", "floor_rgb": (132, 98, 68),
        "trim_rgb": (236, 234, 228), "canopy_rgb": (64, 78, 92), "accent_rgb": (48, 148, 162),
        "glass_top": (54, 96, 116), "glass_bot": (22, 42, 54),
        "sign_bg": (26, 46, 62), "sign_fg": (244, 236, 214),
        "sign_title": "HARBOR & CHARTER", "sign_sub": "LEONIDA MARINE & AVIATION",
    },
    {
        "id": "ranch_cabin",
        "width": 5.2, "depth": 4.0, "height": 3.25, "door_w": 2.1, "pitched": True,
        "seed": 703,
        "ext_kind": "ranch", "ext_rgb": (136, 94, 58), "ext_vein": (90, 62, 38),
        "int_wall_kind": "plank", "int_wall_rgb": (148, 108, 72),
        "floor_kind": "plank", "floor_rgb": (112, 82, 54),
        "trim_rgb": (54, 40, 30), "canopy_rgb": (78, 66, 54), "accent_rgb": (184, 134, 68),
        "glass_top": (58, 74, 66), "glass_bot": (28, 34, 28),
        "sign_bg": (46, 34, 24), "sign_fg": (236, 206, 148),
        "sign_title": "LEONIDA STABLES", "sign_sub": "EQUESTRIAN STEWARD OFFICE",
    },
    {
        "id": "surf_shop",
        "width": 4.8, "depth": 3.8, "height": 3.10, "door_w": 2.1, "pitched": True,
        "seed": 804,
        "ext_kind": "cedar", "ext_rgb": (112, 186, 182), "ext_vein": (84, 148, 146),
        "int_wall_kind": "plank", "int_wall_rgb": (232, 224, 206),
        "floor_kind": "plank", "floor_rgb": (184, 162, 132),
        "trim_rgb": (244, 242, 236), "canopy_rgb": (236, 118, 92), "accent_rgb": (250, 194, 72),
        "glass_top": (78, 148, 162), "glass_bot": (32, 68, 78),
        "sign_bg": (34, 108, 116), "sign_fg": (254, 242, 212),
        "sign_title": "VICE BOARDWALK", "sign_sub": "SURF & SKATE OUTFITTERS",
    },
    {
        "id": "pet_boutique",
        "width": 3.8, "depth": 3.2, "height": 3.00, "door_w": 1.7, "pitched": False,
        "seed": 905,
        "ext_kind": "stucco", "ext_rgb": (238, 232, 218), "ext_vein": (210, 202, 188),
        "int_wall_kind": "plank", "int_wall_rgb": (228, 238, 234),
        "floor_kind": "marble", "floor_rgb": (224, 222, 214),
        "trim_rgb": (42, 132, 126), "canopy_rgb": (240, 234, 222), "accent_rgb": (64, 178, 162),
        "glass_top": (72, 124, 126), "glass_bot": (34, 58, 62),
        "sign_bg": (32, 102, 98), "sign_fg": (250, 246, 234),
        "sign_title": "PET CARE CLINIC", "sign_sub": "ADOPTION & SUPPLIES",
    },
    {
        "id": "motel_office",
        "width": 3.8, "depth": 3.2, "height": 3.00, "door_w": 1.7, "pitched": False,
        "seed": 1006,
        "ext_kind": "stucco", "ext_rgb": (238, 218, 200), "ext_vein": (208, 188, 172),
        "int_wall_kind": "walnut", "int_wall_rgb": (182, 144, 108),
        "floor_kind": "marble", "floor_rgb": (226, 220, 208),
        "trim_rgb": (54, 148, 156), "canopy_rgb": (226, 114, 104), "accent_rgb": (232, 118, 108),
        "glass_top": (64, 108, 118), "glass_bot": (28, 48, 56),
        "sign_bg": (38, 44, 58), "sign_fg": (252, 184, 148),
        "sign_title": "FRONT OFFICE", "sign_sub": "CHECK-IN & VACANCY",
    },
]

# Shared reusable solid box collision slabs (so every wall blocks cleanly while doorway stays 100% open!)
COLLISION_BOXES: dict[str, tuple[float, float, float]] = {
    "vf_off_col_back_lg": (5.40, 0.24, 3.35),
    "vf_off_col_side_lg": (0.24, 4.40, 3.35),
    "vf_off_col_pier_lg": (1.55, 0.24, 3.35),
    "vf_off_col_back_sm": (3.80, 0.24, 3.00),
    "vf_off_col_side_sm": (0.24, 3.20, 3.00),
    "vf_off_col_pier_sm": (1.02, 0.24, 3.00),
}


def main() -> None:
    t0 = time.time()
    ap = argparse.ArgumentParser(description="Compile VicePlus Walk-In 3D Architectural Offices Pack")
    ap.add_argument("--out", default=str(REPO_ROOT / "build" / "office_stream"))
    ap.add_argument("--donors", default=str(cas_build.DEFAULT_DONORS_DIR))
    ap.add_argument("--game", default=str(cas_build.DEFAULT_GAME_DIR))
    args = ap.parse_args()

    out_root = pathlib.Path(args.out)
    donors_dir = pathlib.Path(args.donors)
    game_dir = pathlib.Path(args.game)
    pool_path = game_dir / "data" / "ttdb" / "props" / "ttdb_props_3_3.ttpf"
    if not pool_path.is_file():
        raise FileNotFoundError(f"Texture pool not found: {pool_path}")

    png_dir = out_root / "_work_png"
    obj_dir = out_root / "_work_obj"
    out_addon = out_root / "stream" / "addon"
    out_tex = out_root / "textures" / "vicefix_offices"
    for d in (png_dir, obj_dir, out_addon, out_tex):
        if d.exists():
            shutil.rmtree(d)
        d.mkdir(parents=True, exist_ok=True)

    # 1. Generate all 6 2048x2048 Diffuse + 1024x1024 Normal + 1024x1024 Specular PBR atlases + neutral 128px detail
    print("=== [1/4] Generating 6 x 2048px PBR Office Texture Atlases (19 textures) ===")
    encode_jobs = []
    det_png = png_dir / "vf_off_pbr_flat_detail.png"
    Image.new("RGB", (128, 128), (128, 128, 128)).save(det_png)
    encode_jobs.append(("vf_off_pbr_flat_detail", str(det_png), str(pool_path), cas_build.TPL_128_BC1_KEY, str(out_tex), False))
    for sp in OFFICE_SPECS:
        d_png, n_png, s_png = generate_office_atlas(png_dir, sp)
        st = sp["id"]
        encode_jobs.append((f"vf_off_tex_{st}",  str(d_png), str(pool_path), cas_build.TPL_2048_KEY, str(out_tex), False))
        encode_jobs.append((f"vf_off_norm_{st}", str(n_png), str(pool_path), cas_build.TPL_1024_BC7_UNORM_KEY, str(out_tex), True))
        encode_jobs.append((f"vf_off_spec_{st}", str(s_png), str(pool_path), cas_build.TPL_1024_BC7_UNORM_KEY, str(out_tex), False))

    print("=== [2/4] Parallel BC7 Encoding (.dgtex) ===")
    tex_info: dict[str, tuple[int, int]] = {}
    with concurrent.futures.ProcessPoolExecutor(max_workers=min(8, os.cpu_count() or 4)) as ex:
        for tname, alloc_name, key64, nh, _of, nbytes in ex.map(cas_build._encode_one_dgtex, encode_jobs):
            tex_info[tname] = (key64, nh)
            print(f"  [Tex] {tname:24s} -> {alloc_name}.dgtex (0x{key64:016X}, {nbytes // 1024}KB)")

    # 2. Build all 6 walk-in 3D office drawables (.zdr) with full Diffuse + Bump + Specular + Detail slots!
    print("=== [3/4] Compiling 6 Visual Office .zdr + 6 Box Collision .zdr ===")
    vis_donor_zdr = (donors_dir / "prop_am_sign_no_smoking_01a.zdr").read_bytes()
    vis_donor_typ = (donors_dir / "am_signs_general.ztyp").read_bytes()
    col_donor_zdr = (donors_dir / "prefab_am_concrete_base_01.zdr").read_bytes()
    col_donor_typ = (donors_dir / "am_utilities.ztyp").read_bytes()

    manifest_models: dict[str, dict] = {}
    vis_typ_entries = []
    col_typ_entries = []
    pbr_det = tex_info["vf_off_pbr_flat_detail"]

    for sp in OFFICE_SPECS:
        st = sp["id"]
        name = f"vf_off_{st}"
        obj_path = obj_dir / f"{name}.obj"
        lo, hi = build_office_mesh(obj_path, sp["width"], sp["depth"], sp["height"], sp["door_w"], sp["pitched"])
        m = mesh_mod.read_obj(str(obj_path))
        if len(m.pos) > 65000:
            raise RuntimeError(f"{name} exceeds 16-bit vertex limit ({len(m.pos)})")
        raw = cas_build.safe_transplant(vis_donor_zdr, 3392 | 0xB, 256 | 0x1, [[(0, m)]], 0, [180.0])
        raw = cas_build.strip_bound_ptr(raw)
        # Wire ALL 4 PBR channels cleanly (zero donor `no_smoking` sign bleed!)
        raw = zdr_slots.patch_slots(raw, {
            0xC8E8C282: tex_info[f"vf_off_tex_{st}"],   # DiffuseTex (2048x2048 BC7_UNORM_SRGB)
            0x1E77BF4C: tex_info[f"vf_off_norm_{st}"],  # BumpTex (1024x1024 BC7_UNORM tangent normal)
            0xC6F46E79: tex_info[f"vf_off_spec_{st}"],  # SpecularTex (1024x1024 BC7_UNORM PBR mask)
            0x739E3D0D: pbr_det,                        # DetailTex (neutral 128px BC1)
        })
        for sl in zdr_slots.read_slots(raw):
            if sl["key"] in cas_build.DONOR_FORBIDDEN_KEYS:
                raise RuntimeError(f"Donor texture key leaked in {name}: {sl}")
        zdr_out = out_addon / f"{name}.zdr"
        zdr_out.write_bytes(raw)
        h64 = mm3_64(name)
        vis_typ_entries.append((name, lo, hi, 180.0))
        manifest_models[name] = {
            "hash64": f"0x{h64:016X}",
            "bytes": len(raw),
            "kind": "visual",
            "verts": len(m.pos),
            "width": sp["width"], "depth": sp["depth"], "height": sp["height"], "door_w": sp["door_w"],
        }
        print(f"  [Vis] {name:24s} hash=0x{h64:016X} verts={len(m.pos):5d} ({len(raw) // 1024}KB)")

    # 3. Build 6 invisible solid box collision slabs (non-degenerate 1cm triangle for RT BLAS safety!)
    tiny_obj = obj_dir / "_tiny.obj"
    tiny_obj.write_text(
        "o col\nusemtl mat0\n"
        "v -0.005 -0.005 0.000\n"
        "v  0.005 -0.005 0.000\n"
        "v  0.000  0.005 0.000\n"
        "vt 0.0 0.0\nvt 0.1 0.0\nvt 0.05 0.1\n"
        "vn 0 0 1\n"
        "f 1/1/1 2/2/1 3/3/1\n",
        encoding="utf-8",
    )
    tiny_m = mesh_mod.read_obj(str(tiny_obj))
    for cname, (sx, sy, sz) in COLLISION_BOXES.items():
        lo = (-sx * 0.5, -sy * 0.5, 0.0)
        hi = ( sx * 0.5,  sy * 0.5, sz)
        raw = cas_build.safe_transplant(col_donor_zdr, 4016 | 0xB, 1504 | 0x1, [[(0, tiny_m)]], 0, [140.0])
        raw = cas_build.fit_box_collision(raw, lo, hi)
        zdr_out = out_addon / f"{cname}.zdr"
        zdr_out.write_bytes(raw)
        h64 = mm3_64(cname)
        col_typ_entries.append((cname, lo, hi, 140.0))
        manifest_models[cname] = {
            "hash64": f"0x{h64:016X}",
            "bytes": len(raw),
            "kind": "collision",
            "size": [sx, sy, sz],
        }
        print(f"  [Col] {cname:24s} hash=0x{h64:016X} box=({sx}x{sy}x{sz}m)")

    # 4. Pack consolidated .ztyp files & manifest
    print("=== [4/4] Packing Consolidated .ztyp Archetypes & Manifest ===")
    vis_ztyp = cas_build.make_consolidated_ztyp(
        vis_donor_typ, "prop_am_sign_no_smoking_01a", vis_typ_entries, 117616 | 0x0, 0x3
    )
    col_ztyp = cas_build.make_consolidated_ztyp(
        col_donor_typ, "prefab_am_concrete_base_01", col_typ_entries, 1179648 | 0x0, 0x3
    )
    (out_addon / "vf_off_vis_types.ztyp").write_bytes(vis_ztyp)
    (out_addon / "vf_off_col_types.ztyp").write_bytes(col_ztyp)

    manifest = {
        "textures": len(encode_jobs),
        "models": manifest_models,
    }
    (out_root / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Done in {time.time() - t0:.1f}s -> {len(manifest_models)} office models + {len(encode_jobs)} PBR .dgtex!")


if __name__ == "__main__":
    main()
