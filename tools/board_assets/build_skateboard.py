#!/usr/bin/env python3
"""ViceFix — Wheeled Single-Deck Skateboard RAGE9 Asset & Texture Compiler.

Compiles 3 distinct centered single-deck skateboards (concave 7-ply maple deck with
upturned nose & tail kicks, textured grip tape top, bespoke graphic underside, 2 metal
trucks + baseplates + hangers + axles, and 4 beveled urethane wheels with bearing hubs)
into native GTA VI 1.0.2.1 RAGE9 stream files:

  1. 3 bespoke 1024x1024 BC7_UNORM_SRGB .dgtex deck/truck/wheel texture atlases
     + 3 compact 128x128 BC1 neutral PBR maps (ZERO donor textures remain!).
  2. 3 native .zdr drawables (`vf_board_skate_cruiser`, `vf_board_skate_street`,
     `vf_board_skate_pro`) with centered symmetric `phBoundBox` physics bounds
     (`fit_box_collision`) packed into ONE consolidated `vf_boards_types.ztyp`.

Zero proprietary game files are stored in the repository: stock donors and the
`ttdb_props_3_3.ttpf` texture template pool are discovered on-demand from the user's
local GTA VI installation (`--game`) or Workbench (`%LOCALAPPDATA%\\ViceFix-Workbench`).
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import math
import os
import pathlib
import random
import struct
import sys
import time
from typing import Any

from PIL import Image, ImageDraw

HERE = pathlib.Path(__file__).resolve().parent
_LOCALAPPDATA = pathlib.Path(os.environ.get("LOCALAPPDATA") or (pathlib.Path.home() / "AppData" / "Local"))
WORKBENCH_DIR = pathlib.Path(os.environ.get("VICEFIX_WORKBENCH") or (_LOCALAPPDATA / "ViceFix-Workbench"))


def _pick_dir(env_key: str, wb_rel: str, build_rel: str) -> pathlib.Path:
    if os.environ.get(env_key):
        return pathlib.Path(os.environ[env_key])
    wb = WORKBENCH_DIR / wb_rel
    if wb.is_dir():
        return wb
    return HERE.parent.parent / "build" / build_rel


def _discover_game_dir() -> pathlib.Path:
    for key in ("VISE_GAME_DIR", "VICEFIX_GAME_DIR"):
        val = os.environ.get(key)
        if val and pathlib.Path(val).is_dir():
            return pathlib.Path(val)
    lmb = _LOCALAPPDATA / "larp-more-better" / "bin" / "lmb.toml"
    if lmb.is_file():
        try:
            for line in lmb.read_text(encoding="utf-8", errors="ignore").splitlines():
                if "game_dir" in line or "game_exe" in line:
                    q = line.split("=", 1)[-1].strip().strip('"').strip("'")
                    p = pathlib.Path(q)
                    if p.is_file():
                        return p.parent
                    if p.is_dir():
                        return p
        except OSError:
            pass
    for drv in ("C:", "D:", "E:", "A:"):
        cand = pathlib.Path(f"{drv}/Games/Rockstar Games/Grand Theft Auto VI/Game")
        if (cand / "game_scarlett_master.exe").is_file():
            return cand
        cand2 = pathlib.Path(f"{drv}/Program Files/Rockstar Games/Grand Theft Auto VI/Game")
        if (cand2 / "game_scarlett_master.exe").is_file():
            return cand2
    return pathlib.Path(".")


DEFAULT_VISE_SCRIPTS = _pick_dir("VISE_SCRIPTS_DIR", "vise-upstream/scripts", "vise-scripts")
DEFAULT_DONORS_DIR = _pick_dir("VICEFIX_DONORS_DIR", "donors", "casino_donors")
DEFAULT_GAME_DIR = _discover_game_dir()

for sub in ("stream-prop", "stream-texture", "stream-map"):
    p = str(DEFAULT_VISE_SCRIPTS / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

import dgtex  # noqa: E402
import drawable_write as dw  # noqa: E402
import map_types  # noqa: E402
import mesh as mesh_mod  # noqa: E402
import rsc8  # noqa: E402
import ttpf  # noqa: E402
import zdr  # noqa: E402
import zdr_slots  # noqa: E402
from rhash import joaat, mm3_64  # noqa: E402

# Texture pool templates from ttdb_props_3_3.ttpf (same verified keys as casino_assets)
TPL_1024_KEY = 0x003F0BA287560DB3
TPL_128_BC1_KEY = 0x014227B07AADADD7

# Donor forbidden keys (BOTH prop_am_sign_no_smoking_01a AND prefab_am_concrete_base_01!)
DONOR_FORBIDDEN_KEYS = {
    0x59932052CC65CBEE, 0x4AF118C98F0816F5, 0x984614F3CA6C6FD5,
    0x9C25AF604F809B2B, 0x05BF16FB949D52F7, 0xCCBFEF1BE73CF2F5,
    0x62039B28B567C7A9, 0x5F49AE9F7C5D6DF2, 0xCC7F22C084E04361,
}

# 3 distinct skateboard specs matching `leonida_boards_catalog.luau`
BOARDS = [
    {
        "name": "vf_board_skate_cruiser",
        "tex": "vf_brd_skate_cruiser",
        "length": 0.80,
        "width": 0.220,
        "deck_thick": 0.013,
        "wheel_r": 0.030,
        "wheel_w": 0.038,
        "truck_h": 0.044,
        "kick_rise": 0.022,
        "concave": 0.007,
        "fishtail": True,
        "theme": "cruiser",
    },
    {
        "name": "vf_board_skate_street",
        "tex": "vf_brd_skate_street",
        "length": 0.81,
        "width": 0.204,
        "deck_thick": 0.012,
        "wheel_r": 0.027,
        "wheel_w": 0.032,
        "truck_h": 0.046,
        "kick_rise": 0.030,
        "concave": 0.009,
        "fishtail": False,
        "theme": "street",
    },
    {
        "name": "vf_board_skate_pro",
        "tex": "vf_brd_skate_pro",
        "length": 0.80,
        "width": 0.197,
        "deck_thick": 0.011,
        "wheel_r": 0.026,
        "wheel_w": 0.030,
        "truck_h": 0.047,
        "kick_rise": 0.033,
        "concave": 0.010,
        "fishtail": False,
        "theme": "pro",
    },
]


# ---------------------------------------------------------------------------
# 1. Procedural 1024x1024 Skateboard Texture Atlases + Neutral 128x128 PBR Maps
# ---------------------------------------------------------------------------
# Atlas layout (PIL top-down y in [0..1024], OBJ v = 1.0 - y/1024):
#   Top Region (PIL y: 0..768 -> OBJ v: 0.25..1.00):
#     Left  (x:   0..512 -> u: 0.00..0.50): Top Grip Tape (deck width X -> u, deck length Y -> v)
#     Right (x: 512..1024-> u: 0.50..1.00): Underside Deck Graphic
#   Bottom Region (PIL y: 768..1024 -> OBJ v: 0.00..0.25):
#     Maple Ply Edge (x:   0..256 -> u: 0.00..0.25)
#     Metal Trucks   (x: 256..512 -> u: 0.25..0.50)
#     Wheel Tread    (x: 512..768 -> u: 0.50..0.75)
#     Wheel Hub/Face (x: 768..1024-> u: 0.75..1.00)
def generate_board_atlas(theme: str, out_path: pathlib.Path) -> None:
    rng = random.Random(joaat(theme))
    img = Image.new("RGBA", (1024, 1024), (24, 24, 28, 255))
    dr = ImageDraw.Draw(img)

    # ---- A. Top Grip Tape (x: 0..512, y: 0..768) ----
    dr.rectangle([0, 0, 512, 768], fill=(22, 22, 26, 255))
    px = img.load()
    for y in range(0, 768, 2):
        for x in range(0, 512, 2):
            v = rng.randint(18, 42)
            px[x, y] = (v, v, v + 3, 255)
            px[x + 1, y] = (v + 4, v + 4, v + 6, 255)
            px[x, y + 1] = (max(12, v - 3), max(12, v - 3), v, 255)
            px[x + 1, y + 1] = (v + 2, v + 2, v + 4, 255)

    # Distinct top grip-tape nose cut / stripe so rider orientation is crystal clear
    if theme == "cruiser":
        # Retro surf-cruiser dual turquoise & warm sand grip stripe
        dr.rectangle([20, 170, 492, 198], fill=(42, 190, 186, 255))
        dr.rectangle([20, 204, 492, 218], fill=(244, 186, 98, 255))
        bolt_col = (195, 205, 210, 255)
    elif theme == "street":
        # Classic Vice street nose cut revealing maple ply + sunset stripe
        dr.rectangle([20, 162, 492, 184], fill=(216, 178, 126, 255))
        dr.rectangle([20, 186, 492, 196], fill=(244, 108, 72, 255))
        bolt_col = (210, 210, 215, 255)
    else:
        # Pro gold competition nose line + subtle tail pinstripe
        dr.rectangle([24, 158, 488, 174], fill=(228, 182, 68, 255))
        dr.rectangle([24, 594, 488, 604], fill=(190, 44, 54, 255))
        bolt_col = (232, 188, 74, 255)

    # 8 recessed truck mounting bolt heads on grip tape
    for by in (208, 244, 524, 560):
        for bx in (204, 308):
            dr.ellipse([bx - 7, by - 7, bx + 7, by + 7], fill=bolt_col, outline=(10, 10, 12, 255))

    # ---- B. Underside Deck Graphic (x: 512..1024, y: 0..768) ----
    if theme == "cruiser":
        # Warm sunset gradient -> turquoise ocean waves -> golden palm silhouettes
        for y in range(768):
            t = y / 767.0
            if t < 0.48:
                u = t / 0.48
                r = int(248 * (1 - u) + 236 * u)
                g = int(198 * (1 - u) + 102 * u)
                b = int(96 * (1 - u) + 118 * u)
            else:
                u = (t - 0.48) / 0.52
                r = int(34 * (1 - u) + 18 * u)
                g = int(186 * (1 - u) + 96 * u)
                b = int(182 * (1 - u) + 132 * u)
            dr.line([(512, y), (1023, y)], fill=(r, g, b, 255))
        # Retro sun disc & horizon bars
        dr.ellipse([668, 170, 868, 370], fill=(255, 224, 118, 255))
        for sy in (290, 314, 336, 354):
            dr.rectangle([650, sy, 886, sy + 7], fill=(238, 116, 108, 255))
        # Stylized surf stripes
        dr.polygon([(512, 410), (1024, 340), (1024, 392), (512, 462)], fill=(252, 244, 224, 255))
        dr.polygon([(512, 480), (1024, 410), (1024, 444), (512, 514)], fill=(244, 146, 74, 255))
    elif theme == "street":
        # Deep indigo-violet Vice street graphic with neon magenta/cyan diagonal cuts & checks
        for y in range(768):
            t = y / 767.0
            r = int(26 + 38 * t)
            g = int(22 + 18 * (1 - t))
            b = int(58 + 44 * (1 - t))
            dr.line([(512, y), (1023, y)], fill=(r, g, b, 255))
        # Bold diagonal neon ribbons
        dr.polygon([(512, 130), (1024, 40), (1024, 140), (512, 230)], fill=(244, 68, 148, 255))
        dr.polygon([(512, 242), (1024, 152), (1024, 206), (512, 296)], fill=(48, 218, 232, 255))
        dr.polygon([(512, 510), (1024, 420), (1024, 488), (512, 578)], fill=(250, 178, 56, 255))
        # Center street diamond & checkerboard strip
        dr.polygon([(768, 260), (880, 384), (768, 508), (656, 384)], fill=(248, 244, 236, 255), outline=(244, 68, 148, 255))
        dr.polygon([(768, 296), (842, 384), (768, 472), (694, 384)], fill=(30, 26, 56, 255))
        for cy in range(600, 720, 24):
            for cx in range(544, 992, 24):
                if ((cx // 24) + (cy // 24)) % 2 == 0:
                    dr.rectangle([cx, cy, cx + 23, cy + 23], fill=(242, 240, 234, 255))
    else:
        # Midtown Pro: matte carbon weave + crimson/gold championship chevron crest
        dr.rectangle([512, 0, 1024, 768], fill=(20, 21, 26, 255))
        for y in range(0, 768, 8):
            for x in range(512, 1024, 8):
                c = 30 if ((x // 8) + (y // 8)) % 2 == 0 else 20
                dr.rectangle([x, y, x + 7, y + 7], fill=(c, c + 1, c + 4, 255))
        # Gold & crimson racing chevrons
        for cy, col in ((180, (226, 176, 58, 255)), (240, (196, 38, 48, 255)), (490, (196, 38, 48, 255)), (550, (226, 176, 58, 255))):
            dr.polygon([(560, cy + 48), (768, cy), (976, cy + 48), (976, cy + 78), (768, cy + 30), (560, cy + 78)], fill=col)
        # Center gold emblem medallion
        dr.ellipse([678, 304, 858, 484], fill=(228, 180, 62, 255), outline=(252, 236, 176, 255))
        dr.ellipse([706, 332, 830, 456], fill=(22, 22, 28, 255))
        dr.polygon([(768, 344), (812, 394), (768, 444), (724, 394)], fill=(204, 42, 52, 255))

    # ---- C. Maple 7-Ply Wood Rail Edge (x: 0..256, y: 768..1024) ----
    ply_colors = [
        (216, 178, 128, 255),
        (188, 144, 94, 255),
        (224, 188, 138, 255),
        (174, 118, 76, 255),
        (222, 184, 132, 255),
        (190, 148, 98, 255),
        (214, 174, 124, 255),
    ]
    stripe_h = 256 // len(ply_colors)
    for i, col in enumerate(ply_colors):
        y0 = 768 + i * stripe_h
        dr.rectangle([0, y0, 255, min(1023, y0 + stripe_h)], fill=col)

    # ---- D. Metal Trucks (x: 256..512, y: 768..1024) ----
    if theme == "pro":
        base_m = (212, 172, 74)
    elif theme == "cruiser":
        base_m = (188, 194, 200)
    else:
        base_m = (176, 182, 190)
    for y in range(768, 1024):
        sh = int(16 * math.sin((y - 768) * 0.08))
        c = tuple(max(0, min(255, v + sh)) for v in base_m) + (255,)
        dr.line([(256, y), (511, y)], fill=c)

    # ---- E. Urethane Wheel Tread (x: 512..768, y: 768..1024) ----
    if theme == "cruiser":
        w_tread = (46, 194, 188, 255)
        w_rim = (242, 240, 232, 255)
        w_core = (232, 114, 68, 255)
    elif theme == "street":
        w_tread = (242, 236, 220, 255)
        w_rim = (224, 214, 196, 255)
        w_core = (232, 68, 134, 255)
    else:
        w_tread = (198, 42, 52, 255)
        w_rim = (226, 178, 62, 255)
        w_core = (32, 32, 38, 255)
    dr.rectangle([512, 768, 767, 1023], fill=w_tread)
    for y in range(768, 1024, 12):
        dr.line([(512, y), (767, y)], fill=(max(0, w_tread[0] - 18), max(0, w_tread[1] - 18), max(0, w_tread[2] - 18), 255), width=2)

    # ---- F. Wheel Outer Face + Bearing Hub (x: 768..1024, y: 768..1024) ----
    dr.rectangle([768, 768, 1023, 1023], fill=w_tread)
    dr.ellipse([782, 782, 1010, 1010], fill=w_tread, outline=w_rim, width=10)
    dr.ellipse([834, 834, 958, 958], fill=w_core, outline=(28, 28, 32, 255), width=6)
    dr.ellipse([876, 876, 916, 916], fill=(185, 190, 196, 255), outline=(42, 42, 48, 255), width=4)

    img.save(out_path)


def generate_neutral_pbr_maps(out_dir: pathlib.Path) -> dict[str, pathlib.Path]:
    maps = {
        "vf_brd_pbr_flat_normal": (128, 128, 255, 255),
        "vf_brd_pbr_satin_spec": (86, 152, 8, 255),
        "vf_brd_pbr_flat_detail": (128, 128, 128, 255),
    }
    res: dict[str, pathlib.Path] = {}
    for name, rgba in maps.items():
        p = out_dir / f"{name}.png"
        Image.new("RGBA", (128, 128), rgba).save(p)
        res[name] = p
    return res


# ---------------------------------------------------------------------------
# 2. Detailed Single-Deck Skateboard 3D OBJ Builder (Centered at 0,0,0!)
# ---------------------------------------------------------------------------
class ObjBuilder:
    def __init__(self) -> None:
        self.v: list[tuple[float, float, float]] = []
        self.vt: list[tuple[float, float]] = []
        self.vn: list[tuple[float, float, float]] = []
        self.f: list[tuple[tuple[int, int, int], tuple[int, int, int], tuple[int, int, int]]] = []

    def add_v(self, x: float, y: float, z: float) -> int:
        self.v.append((x, y, z))
        return len(self.v)

    def add_vt(self, u: float, v: float) -> int:
        self.vt.append((u, v))
        return len(self.vt)

    def add_vn(self, nx: float, ny: float, nz: float) -> int:
        ln = math.sqrt(nx * nx + ny * ny + nz * nz)
        if ln < 1e-8:
            nx, ny, nz = 0.0, 0.0, 1.0
        else:
            nx, ny, nz = nx / ln, ny / ln, nz / ln
        self.vn.append((nx, ny, nz))
        return len(self.vn)

    def add_tri(self, a: tuple[int, int, int], b: tuple[int, int, int], c: tuple[int, int, int]) -> None:
        # Guard against zero-area degenerate triangles
        pa, pb, pc = self.v[a[0] - 1], self.v[b[0] - 1], self.v[c[0] - 1]
        ux, uy, uz = pb[0] - pa[0], pb[1] - pa[1], pb[2] - pa[2]
        vx, vy, vz = pc[0] - pa[0], pc[1] - pa[1], pc[2] - pa[2]
        cx, cy, cz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
        if (cx * cx + cy * cy + cz * cz) < 1e-12:
            return
        self.f.append((a, b, c))

    def add_quad(self, a, b, c, d) -> None:
        self.add_tri(a, b, c)
        self.add_tri(a, c, d)

    def add_box(self, cx: float, cy: float, cz: float, hx: float, hy: float, hz: float,
                u0: float, u1: float, v0: float, v1: float) -> None:
        xs = (cx - hx, cx + hx)
        ys = (cy - hy, cy + hy)
        zs = (cz - hz, cz + hz)
        t00 = self.add_vt(u0, v0)
        t10 = self.add_vt(u1, v0)
        t11 = self.add_vt(u1, v1)
        t01 = self.add_vt(u0, v1)
        faces = [
            ((0, 0, 1), [(xs[0], ys[0], zs[1]), (xs[1], ys[0], zs[1]), (xs[1], ys[1], zs[1]), (xs[0], ys[1], zs[1])]),
            ((0, 0, -1), [(xs[0], ys[1], zs[0]), (xs[1], ys[1], zs[0]), (xs[1], ys[0], zs[0]), (xs[0], ys[0], zs[0])]),
            ((0, 1, 0), [(xs[1], ys[1], zs[0]), (xs[0], ys[1], zs[0]), (xs[0], ys[1], zs[1]), (xs[1], ys[1], zs[1])]),
            ((0, -1, 0), [(xs[0], ys[0], zs[0]), (xs[1], ys[0], zs[0]), (xs[1], ys[0], zs[1]), (xs[0], ys[0], zs[1])]),
            ((1, 0, 0), [(xs[1], ys[0], zs[0]), (xs[1], ys[1], zs[0]), (xs[1], ys[1], zs[1]), (xs[1], ys[0], zs[1])]),
            ((-1, 0, 0), [(xs[0], ys[1], zs[0]), (xs[0], ys[0], zs[0]), (xs[0], ys[0], zs[1]), (xs[0], ys[1], zs[1])]),
        ]
        for n, pts in faces:
            ni = self.add_vn(*n)
            vi = [self.add_v(*p) for p in pts]
            self.add_quad((vi[0], t00, ni), (vi[1], t10, ni), (vi[2], t11, ni), (vi[3], t01, ni))

    def add_cylinder_x(self, cx: float, cy: float, cz: float, half_len: float, radius: float, segs: int,
                       tread_uv: tuple[float, float, float, float],
                       cap_uv: tuple[float, float, float, float],
                       bevel: float = 0.0) -> None:
        """Cylinder aligned along X axis (used for truck axles and beveled urethane wheels)."""
        u0, u1, v0, v1 = tread_uv
        cu0, cu1, cv0, cv1 = cap_uv
        cuc, cvc = 0.5 * (cu0 + cu1), 0.5 * (cv0 + cv1)
        cur, cvr = 0.48 * (cu1 - cu0), 0.48 * (cv1 - cv0)

        # Profile rings along X: optional chamfered lips for realistic rounded skateboard wheels
        if bevel > 0.0 and bevel < half_len * 0.4:
            rings = [
                (cx - half_len, radius * 0.84, v0),
                (cx - half_len + bevel, radius, v0 + 0.18 * (v1 - v0)),
                (cx + half_len - bevel, radius, v1 - 0.18 * (v1 - v0)),
                (cx + half_len, radius * 0.84, v1),
            ]
        else:
            rings = [
                (cx - half_len, radius, v0),
                (cx + half_len, radius, v1),
            ]

        ring_verts = []
        for rx, rr, rv in rings:
            rv_list = []
            for s in range(segs + 1):
                ang = (2.0 * math.pi * s) / segs
                ny, nz = math.cos(ang), math.sin(ang)
                vi = self.add_v(rx, cy + rr * ny, cz + rr * nz)
                ti = self.add_vt(u0 + (u1 - u0) * (s / segs), rv)
                ni = self.add_vn(0.0, ny, nz)
                rv_list.append((vi, ti, ni))
            ring_verts.append(rv_list)

        for r_idx in range(len(ring_verts) - 1):
            rA, rB = ring_verts[r_idx], ring_verts[r_idx + 1]
            for s in range(segs):
                self.add_quad(rA[s], rB[s], rB[s + 1], rA[s + 1])

        # Left (-X) and Right (+X) caps mapped onto wheel hub/bearing artwork
        for side, rx, rr in ((-1, rings[0][0], rings[0][1]), (1, rings[-1][0], rings[-1][1])):
            ni = self.add_vn(float(side), 0.0, 0.0)
            vc = self.add_v(rx, cy, cz)
            tc = self.add_vt(cuc, cvc)
            rim = []
            for s in range(segs):
                ang = (2.0 * math.pi * s) / segs
                ny, nz = math.cos(ang), math.sin(ang)
                vi = self.add_v(rx, cy + rr * ny, cz + rr * nz)
                ti = self.add_vt(cuc + cur * ny, cvc + cvr * nz)
                rim.append((vi, ti, ni))
            for s in range(segs):
                a = rim[s]
                b = rim[(s + 1) % segs]
                if side > 0:
                    self.add_tri((vc, tc, ni), a, b)
                else:
                    self.add_tri((vc, tc, ni), b, a)

    def write(self, path: pathlib.Path) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
        xs = [p[0] for p in self.v]
        ys = [p[1] for p in self.v]
        zs = [p[2] for p in self.v]
        lo = (min(xs), min(ys), min(zs))
        hi = (max(xs), max(ys), max(zs))
        # Center strictly at (0, 0, 0) so phBoundBox is 100% symmetric around origin!
        cx = 0.5 * (lo[0] + hi[0])
        cy = 0.5 * (lo[1] + hi[1])
        cz = 0.5 * (lo[2] + hi[2])
        lines = ["o skateboard", "usemtl mat0"]
        for x, y, z in self.v:
            lines.append(f"v {x - cx:.6f} {y - cy:.6f} {z - cz:.6f}")
        for u, v in self.vt:
            lines.append(f"vt {u:.5f} {v:.5f}")
        for nx, ny, nz in self.vn:
            lines.append(f"vn {nx:.5f} {ny:.5f} {nz:.5f}")
        for (a, b, c) in self.f:
            lines.append(f"f {a[0]}/{a[1]}/{a[2]} {b[0]}/{b[1]}/{b[2]} {c[0]}/{c[1]}/{c[2]}")
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        c_lo = (lo[0] - cx, lo[1] - cy, lo[2] - cz)
        c_hi = (hi[0] - cx, hi[1] - cy, hi[2] - cz)
        return c_lo, c_hi


def build_skateboard_obj(spec: dict[str, Any], out_obj: pathlib.Path) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
    b = ObjBuilder()
    half_l = spec["length"] * 0.5
    half_w = spec["width"] * 0.5
    thick = spec["deck_thick"]
    wr = spec["wheel_r"]
    ww = spec["wheel_w"]
    th = spec["truck_h"]
    kick = spec["kick_rise"]
    conc = spec["concave"]
    fishtail = spec["fishtail"]

    # Ground plane is z = 0; wheels rest on z = 0 (wheel center z = wr),
    # deck bottom sits at z = wr + th * 0.55 (~0.055..0.060m above ground).
    deck_bot_z = wr + th * 0.62

    # ---- 1. Concave 7-Ply Maple Deck with Upturned Nose & Tail Kicks ----
    # Longitudinal stations t in [-1.0 .. +1.0] (tail to nose)
    t_stations = [-1.0, -0.94, -0.84, -0.70, -0.54, -0.32, 0.0, 0.32, 0.54, 0.70, 0.84, 0.94, 1.0]
    # Transverse stations s in [-1.0 .. +1.0] (left rail -> concave center -> right rail)
    s_stations = [-1.0, -0.62, 0.0, 0.62, 1.0]

    def width_scale(t: float) -> float:
        at = abs(t)
        if at <= 0.60:
            # Slight cruiser taper toward tail
            return 1.0 - (0.04 if (fishtail and t < 0.0) else 0.0) * (at / 0.60)
        u = (at - 0.60) / 0.40  # 0..1 into nose/tail curve
        if fishtail and t < 0.0:
            # Retro cruiser squared-off swallow/kick tail
            return max(0.32, 0.96 * math.sqrt(max(0.0, 1.0 - 0.84 * (u ** 2.2))))
        return max(0.22, math.sqrt(max(0.0, 1.0 - 0.95 * (u ** 2.0))))

    def kick_z(t: float) -> float:
        at = abs(t)
        if at <= 0.56:
            return 0.0
        u = (at - 0.56) / 0.44
        return kick * (u ** 1.65)

    top_grid: list[list[tuple[int, int, int]]] = []
    bot_grid: list[list[tuple[int, int, int]]] = []
    nt = b.add_vn(0.0, 0.0, 1.0)
    nb = b.add_vn(0.0, 0.0, -1.0)

    for t in t_stations:
        y = t * half_l
        ws = width_scale(t)
        kz = kick_z(t)
        # Concave fades cleanly into flat kicks at nose/tail
        conc_fade = max(0.0, 1.0 - max(0.0, abs(t) - 0.50) / 0.35)
        # Map t in [-1..1] -> PIL y in [750..18] -> OBJ v in [0.26..0.98]
        v_coord = 0.265 + 0.715 * (0.5 * (t + 1.0))

        t_row = []
        b_row = []
        for s in s_stations:
            x = s * half_w * ws
            cz = conc * conc_fade * (s * s)
            zb = deck_bot_z + kz + cz
            zt = zb + thick
            # Top UV: u in [0.02..0.48]
            u_top = 0.25 + 0.23 * (s * ws)
            # Bottom UV: u in [0.52..0.98]
            u_bot = 0.75 + 0.23 * (s * ws)

            vt_i = b.add_v(x, y, zt)
            vb_i = b.add_v(x, y, zb)
            tt_i = b.add_vt(u_top, v_coord)
            tb_i = b.add_vt(u_bot, v_coord)
            t_row.append((vt_i, tt_i, nt))
            b_row.append((vb_i, tb_i, nb))
        top_grid.append(t_row)
        bot_grid.append(b_row)

    # Top & Bottom surfaces
    for i in range(len(t_stations) - 1):
        for j in range(len(s_stations) - 1):
            # Top (CCW looking from +Z)
            b.add_quad(top_grid[i][j], top_grid[i][j + 1], top_grid[i + 1][j + 1], top_grid[i + 1][j])
            # Bottom (CCW looking from -Z)
            b.add_quad(bot_grid[i][j + 1], bot_grid[i][j], bot_grid[i + 1][j], bot_grid[i + 1][j + 1])

    # 7-ply maple perimeter rail skirt around entire deck
    ring_top_pts = []
    ring_bot_pts = []
    # Right edge (tail -> nose), nose edge (right -> left), left edge (nose -> tail), tail edge (left -> right)
    for i in range(len(t_stations)):
        ring_top_pts.append(top_grid[i][-1][0])
        ring_bot_pts.append(bot_grid[i][-1][0])
    for j in range(len(s_stations) - 2, -1, -1):
        ring_top_pts.append(top_grid[-1][j][0])
        ring_bot_pts.append(bot_grid[-1][j][0])
    for i in range(len(t_stations) - 2, -1, -1):
        ring_top_pts.append(top_grid[i][0][0])
        ring_bot_pts.append(bot_grid[i][0][0])
    for j in range(1, len(s_stations)):
        ring_top_pts.append(top_grid[0][j][0])
        ring_bot_pts.append(bot_grid[0][j][0])

    # Map perimeter skirt to Maple 7-Ply region (u: 0.01..0.24, v: 0.01..0.24)
    n_ring = len(ring_top_pts)
    for k in range(n_ring - 1):
        p0t, p1t = b.v[ring_top_pts[k] - 1], b.v[ring_top_pts[k + 1] - 1]
        dx, dy = p1t[0] - p0t[0], p1t[1] - p0t[1]
        # Outward normal in XY
        ni = b.add_vn(dy, -dx, 0.0)
        uA = 0.02 + 0.21 * (k / max(1, n_ring - 1))
        uB = 0.02 + 0.21 * ((k + 1) / max(1, n_ring - 1))
        t0b = b.add_vt(uA, 0.02)
        t1b = b.add_vt(uB, 0.02)
        t1t = b.add_vt(uB, 0.23)
        t0t = b.add_vt(uA, 0.23)
        b.add_quad(
            (ring_bot_pts[k], t0b, ni),
            (ring_bot_pts[k + 1], t1b, ni),
            (ring_top_pts[k + 1], t1t, ni),
            (ring_top_pts[k], t0t, ni),
        )

    # ---- 2. Two Metal Trucks (Baseplate, Kingpin/Bushing, Hanger, Axle) + 4 Wheels ----
    metal_uv = (0.27, 0.48, 0.02, 0.23)
    tread_uv = (0.52, 0.73, 0.02, 0.23)
    hub_uv = (0.77, 0.98, 0.02, 0.23)

    wheelbase_half = half_l * 0.53
    axle_half_w = half_w * 0.86
    wheel_x = half_w * 0.74

    for ty in (-wheelbase_half, wheelbase_half):
        # Baseplate bolted directly beneath deck
        b.add_box(0.0, ty, deck_bot_z - 0.004, 0.032, 0.040, 0.005, *metal_uv)
        # Pivot cup / kingpin bushing housing
        b.add_box(0.0, ty, deck_bot_z - 0.017, 0.018, 0.020, 0.013, *metal_uv)
        # Cast aluminum hanger body
        b.add_box(0.0, ty, wr + 0.003, axle_half_w * 0.76, 0.011, 0.010, *metal_uv)
        # Steel axle shaft running wheel-to-wheel
        b.add_cylinder_x(0.0, ty, wr, axle_half_w, 0.006, 8, metal_uv, metal_uv, bevel=0.0)
        # Left & Right beveled urethane wheels
        for sx in (-1.0, 1.0):
            b.add_cylinder_x(sx * wheel_x, ty, wr, ww * 0.5, wr, 14, tread_uv, hub_uv, bevel=ww * 0.18)

    return b.write(out_obj)


# ---------------------------------------------------------------------------
# 3. RAGE9 Drawable Transplant + Centered phBoundBox + Consolidated .ztyp
# ---------------------------------------------------------------------------
def safe_transplant(data: bytes, sys_flags: int, gfx_flags: int, lod_meshes, shader: int, lod_dist) -> bytes:
    sys_size = sys_flags & rsc8.SYSTEM_SIZE_MASK
    r = zdr.Resource(data, sys_size)
    gfx_size = gfx_flags & rsc8.GRAPHICS_SIZE_MASK
    if len(r.gfx) != gfx_size:
        raise RuntimeError(f"donor gfx mismatch: {len(r.gfx)} vs {gfx_size}")
    dr = zdr.Drawable(r)
    sys_ = r.sys
    new_blob = {}
    for li, lod in enumerate(dr.lods):
        if not lod:
            continue
        parts = dw.parts_of(lod_meshes[min(li, len(lod_meshes) - 1)], shader)
        for mi, model in enumerate(lod):
            placed = dw.place(parts, model.shaders, dr.shader_names) if mi == 0 else {}
            boxes = []
            for gi, g in enumerate(model.geometries):
                part_shader, m = placed.get(gi, (None, None))
                if m is None:
                    m = dw.nothing_at(parts[0][1])
                old_vb = r.gfx[g.vb.data : g.vb.data + 128]
                colours = {}
                for s, off, size, enc in g.slots:
                    if (enc == 28 and size == 4) or s == 29:
                        colours[s] = bytes(r.gfx[g.vb.data + off : g.vb.data + off + size])
                vb, offsets, vwords = dw.vertex_buffer(old_vb, g.slots, m, colours)
                ib, nc, tris, refs = dw.index_buffer(m)
                fmt = g.format
                for s, off in offsets.items():
                    struct.pack_into("<I", sys_, fmt + s * 4, off)
                old_flags = zdr.u32(sys_, fmt + 0x138)
                struct.pack_into("<I", sys_, fmt + 0x138, len(m.pos) << 10 | vwords << 4 | (old_flags & 0xF))
                struct.pack_into("<I", sys_, g.vb_at + 8, len(vb) // 4)
                struct.pack_into("<I", sys_, g.ib_at + 8, len(ib) // 4)
                struct.pack_into("<II", sys_, g.desc + 8, nc | tris << 16, refs << 8)
                struct.pack_into("<Q", sys_, g.at + 48, dw.fnv64(vb + ib) & ~0xFF)
                new_blob[g.vb.data] = vb
                new_blob[g.ib.data] = ib
                boxes.append(m.bounds())
                if part_shader is not None:
                    struct.pack_into("<H", sys_, r.sp(model.at + 32) + gi * 2, part_shader)
            ball = r.sp(model.at + 24)
            if ball is not None:
                lo = tuple(min(b[0][k] for b in boxes) for k in range(3))
                hi = tuple(max(b[1][k] for b in boxes) for k in range(3))
                dw.write_box(sys_, ball, lo, hi)
                if len(model.geometries) > 1:
                    for gi, (blo, bhi) in enumerate(boxes):
                        dw.write_box(sys_, ball + 32 * (gi + 1), blo, bhi)
    points = [p for _, m in dw.parts_of(lod_meshes[0], shader) for p in m.pos]
    lo = tuple(min(p[k] for p in points) for k in range(3))
    hi = tuple(max(p[k] for p in points) for k in range(3))
    centre = tuple((lo[k] + hi[k]) / 2.0 for k in range(3))
    radius = max(math.dist(p, centre) for p in points)
    struct.pack_into("<3ff3f", sys_, 32, *centre, radius, *lo)
    struct.pack_into("<3f", sys_, 64, *hi)
    if lod_dist:
        for k, dist in enumerate(lod_dist):
            if zdr.u32(sys_, 112 + 4 * k) != 0:
                struct.pack_into("<f", sys_, 112 + 4 * k, dist)
    ptrs = [o for o in range(0, len(sys_) - 7, 8) if zdr.GFX <= zdr.u64(sys_, o) < zdr.GFX + len(r.gfx)]
    targets = sorted({zdr.u64(sys_, o) - zdr.GFX for o in ptrs})
    gfx, placed = bytearray(), {}
    for k, t in enumerate(targets):
        gfx += bytes(-len(gfx) % 256)
        placed[t] = len(gfx)
        gfx += new_blob[t] if t in new_blob else r.gfx[t : targets[k + 1] if k + 1 < len(targets) else len(r.gfx)]
    for o in ptrs:
        struct.pack_into("<Q", sys_, o, zdr.GFX + placed[zdr.u64(sys_, o) - zdr.GFX])
    return rsc8.resource(sys_, gfx, sys_flags, gfx_flags)


def fit_box_collision(zdr_bytes: bytes, lo, hi) -> bytes:
    """Fit symmetric centered phBoundBox around (lo, hi) on prefab_am_concrete_base_01 donor."""
    magic, ver, sys_flags, gfx_flags = struct.unpack_from("<4I", zdr_bytes, 0)
    virt = sys_flags & rsc8.SYSTEM_SIZE_MASK
    d = bytearray(zdr_bytes[rsc8.HEADER_SIZE : rsc8.HEADER_SIZE + virt])
    rest = zdr_bytes[rsc8.HEADER_SIZE + virt :]

    def ptr(o):
        p = struct.unpack_from("<Q", d, o)[0]
        at = p & 0x0FFFFFFF
        assert (p >> 28) == 5 and at + 0x20 <= virt
        return at

    def put(o, vals):
        for k, v in enumerate(vals):
            struct.pack_into("<f", d, o + 4 * k, float(v))

    b = ptr(0xC8)
    k = ptr(ptr(b + 0x70))
    tree = ptr(ptr(ptr(b + 0x90) + 0x28) + 0x18)
    edges = ptr(k + 0xB0)
    transforms = [ptr(b + 0x78), ptr(b + 0x80)]
    c = [(lo[i] + hi[i]) * 0.5 for i in range(3)]
    h = [max((hi[i] - lo[i]) * 0.5, 0.05) for i in range(3)]
    radius = math.sqrt(h[0] ** 2 + h[1] ** 2 + h[2] ** 2)
    sq = [v * v for v in h]
    mass = [(sq[1] + sq[2]) / 3.0, (sq[0] + sq[2]) / 3.0, (sq[0] + sq[1]) / 3.0, 8.0 * h[0] * h[1] * h[2]]
    nlo = [c[i] - h[i] for i in range(3)]
    nhi = [c[i] + h[i] for i in range(3)]
    put(k + 0x14, [radius]); put(k + 0x20, h); put(k + 0x30, [-v for v in h]); put(k + 0x60, mass)
    put(b + 0x14, [radius]); put(b + 0x20, nhi); put(b + 0x30, nlo); put(b + 0x40, c); put(b + 0x50, c); put(b + 0x60, mass)
    for t in transforms:
        put(t + 48, c)
    put(edges, [v - 5e-4 for v in nlo]); put(edges + 0x10, [v + 5e-4 for v in nhi])
    down = [math.floor(v * 512.0) / 512.0 for v in nlo]
    up = [math.ceil(v * 512.0) / 512.0 for v in nhi]
    put(tree, [down[0], down[1], down[2], down[0]])
    put(tree + 0x10, [up[0], up[1], up[2], up[0]])
    return zdr_bytes[: rsc8.HEADER_SIZE] + bytes(d) + rest


def make_consolidated_ztyp(
    donor_typ: bytes,
    donor_model: str,
    entries: list[tuple[str, tuple[float, float, float], tuple[float, float, float], float]],
    typ_sys_flags: int,
    typ_gfx_flags: int,
) -> bytes:
    m = map_types.Meta(donor_typ)
    arr, ptrs = map_types._archetypes(m)
    donor_p = map_types._find(m, ptrs, donor_model)
    if donor_p is None:
        raise RuntimeError(f"donor archetype {donor_model} not found")
    item_block = donor_p & map_types.BLOCK_MASK
    list_block = m.u64(arr) & map_types.BLOCK_MASK
    if item_block == list_block:
        raise RuntimeError("archetype & pointer list share block")
    size = m.structs[m.blocks[item_block - 1][0]][0]
    item_at = m.where(donor_p, size)
    template_item = bytes(m.s[item_at : item_at + size])

    batch_items = template_item * len(entries)
    base_off = map_types._grow_block(m, item_block, size, batch_items)
    _, fields = m.structs[map_types.meta_hash("CBaseArchetypeDef")]

    new_ptrs: list[int] = []
    for idx, (name, lo, hi, lod_dist) in enumerate(entries):
        item_off = base_off + idx * size
        p_packed = item_block | (item_off << 20)
        at = m.where(p_packed, size)
        map_types._rename(m, at, donor_model, name)
        cx = 0.5 * (lo[0] + hi[0]); cy = 0.5 * (lo[1] + hi[1]); cz = 0.5 * (lo[2] + hi[2])
        rad = math.sqrt((hi[0] - cx) ** 2 + (hi[1] - cy) ** 2 + (hi[2] - cz) ** 2)
        for fname, vals in (("bbMin", lo), ("bbMax", hi), ("bsCentre", (cx, cy, cz))):
            fh = map_types.meta_hash(fname)
            if fh in fields:
                struct.pack_into("<3f", m.s, at + fields[fh][0], *vals)
        for fname, val in (("bsRadius", max(rad, 0.25)), ("lodDist", lod_dist)):
            fh = map_types.meta_hash(fname)
            if fh in fields:
                struct.pack_into("<f", m.s, at + fields[fh][0], val)
        new_ptrs.append(p_packed)

    list_off = map_types._grow_block(m, list_block, 8, struct.pack(f"<{len(new_ptrs)}Q", *new_ptrs))
    struct.pack_into("<Q", m.s, arr, list_block | (list_off << 20))
    struct.pack_into("<HH", m.s, arr + 8, len(new_ptrs), len(new_ptrs))
    return map_types.resource(bytes(m.s), typ_sys_flags, typ_gfx_flags)


def _encode_one_dgtex(args_tuple):
    tex_key_name, png_path, pool_path_str, tpl_key, out_tex_dir = args_tuple
    pool_path = pathlib.Path(pool_path_str)
    pool = ttpf.read_pool_directory(pool_path)
    record = pool["records"][pool["index_of"][tpl_key]]
    info = ttpf.descriptor_fields(record)
    tile = ttpf.tile_for_mode(info["mode"])
    w, h, used_mips, used_fmt, raw_tex, layout = ttpf.encode_png(
        pathlib.Path(png_path),
        info["format"],
        info["mips"],
        tile,
        size=(info["width"], info["height"]),
        normal_map=False,
    )
    pieces = ttpf.template_pieces(pool, record, len(raw_tex)) or ttpf.level_pieces(layout)
    pool_rel = dgtex.pool_rel_from_path(pool_path)
    alloc_name, key64, name_hash = dgtex.allocate_add_name(tex_key_name, pool, pool_rel)
    out_file = pathlib.Path(out_tex_dir) / f"{alloc_name}.dgtex"
    dgtex.write_dgtex(
        out_file, action=dgtex.ADD, key=key64, record=record, align=tile,
        pool_rel=pool_rel, data=raw_tex, pieces=pieces,
    )
    return (tex_key_name, alloc_name, key64, name_hash, str(out_file), len(raw_tex))


def main() -> int:
    ap = argparse.ArgumentParser(description="Compile ViceFix wheeled single-deck skateboard RAGE9 assets.")
    ap.add_argument("--game", type=pathlib.Path, default=DEFAULT_GAME_DIR)
    ap.add_argument("--donors", type=pathlib.Path, default=DEFAULT_DONORS_DIR)
    ap.add_argument("--out", type=pathlib.Path, default=HERE.parents[1] / "build" / "board_stream")
    args = ap.parse_args()

    t0 = time.time()
    work_dir = args.out / "_work"
    png_dir = work_dir / "png"
    obj_dir = work_dir / "obj"
    out_addon = args.out / "stream" / "addon"
    out_tex = args.out / "textures" / "vicefix_boards"
    for d in (png_dir, obj_dir, out_addon, out_tex):
        d.mkdir(parents=True, exist_ok=True)

    # 1. Generate 3 bespoke 1024x1024 skateboard texture atlases + 3 neutral 128x128 PBR maps
    print("=== [1/3] Generating 3 skateboard texture atlases + 3 neutral PBR maps ===")
    tex_pngs: dict[str, pathlib.Path] = {}
    for spec in BOARDS:
        p = png_dir / f"{spec['tex']}.png"
        generate_board_atlas(spec["theme"], p)
        tex_pngs[spec["tex"]] = p
    tex_pngs.update(generate_neutral_pbr_maps(png_dir))

    # 2. Encode all 6 PNGs into BC7_UNORM_SRGB / BC1_UNORM .dgtex files in parallel
    print("=== [2/3] Encoding 6 .dgtex textures ===")
    for old in out_tex.glob("*.dgtex"):
        old.unlink()
    pool_path = args.game / "data" / "ttdb" / "props" / "ttdb_props_3_3.ttpf"
    if not pool_path.is_file():
        raise FileNotFoundError(f"Game texture pool not found: {pool_path}")

    jobs = [
        (k, str(p), str(pool_path), TPL_128_BC1_KEY if k.startswith("vf_brd_pbr_") else TPL_1024_KEY, str(out_tex))
        for k, p in sorted(tex_pngs.items())
    ]
    tex_map: dict[str, dict[str, Any]] = {}
    with concurrent.futures.ProcessPoolExecutor(max_workers=min(6, os.cpu_count() or 4)) as ex:
        for k, alloc_name, key64, nh, fpath, dsz in ex.map(_encode_one_dgtex, jobs):
            tex_map[k] = {"name": alloc_name, "key64": key64, "name_hash": nh, "file": fpath, "bytes": dsz}
            print(f"  OK {k:28s} -> {alloc_name} (key=0x{key64:016X}, {dsz // 1024}KB)")

    keys_seen = set()
    for k, v in tex_map.items():
        if v["key64"] in keys_seen:
            raise RuntimeError(f"Duplicate texture key allocated for {k}")
        keys_seen.add(v["key64"])

    # 3. Build 3 centered single-deck wheeled OBJs + compile .zdr (with centered phBoundBox) + vf_boards_types.ztyp
    print("=== [3/3] Building 3D single-deck skateboards & compiling .zdr + vf_boards_types.ztyp ===")
    for old in out_addon.glob("vf_board*"):
        old.unlink()

    donor_col = (args.donors / "prefab_am_concrete_base_01.zdr").read_bytes()
    donor_col_typ = (args.donors / "am_utilities.ztyp").read_bytes()

    pbr_norm = tex_map["vf_brd_pbr_flat_normal"]
    pbr_spec = tex_map["vf_brd_pbr_satin_spec"]
    pbr_det = tex_map["vf_brd_pbr_flat_detail"]

    entries = []
    manifest_models: dict[str, Any] = {}
    for spec in BOARDS:
        name = spec["name"]
        obj_path = obj_dir / f"{name}.obj"
        lo, hi = build_skateboard_obj(spec, obj_path)
        m = mesh_mod.read_obj(str(obj_path))
        zdr_b = safe_transplant(donor_col, 4016 | 0xB, 1504 | 0x1, [[(0, m)]], 0, [140.0])
        zdr_b = fit_box_collision(zdr_b, lo, hi)

        tinfo = tex_map[spec["tex"]]
        # Patch ALL 6 shader-0 texture slots of prefab_am_concrete_base_01 so ZERO donor keys remain!
        zdr_b = zdr_slots.patch_slots(zdr_b, {
            0xC8E8C282: (tinfo["key64"], tinfo["name_hash"]),       # DiffuseTex
            0xC6F46E79: (pbr_spec["key64"], pbr_spec["name_hash"]), # SpecularTex
            0x1E77BF4C: (pbr_norm["key64"], pbr_norm["name_hash"]), # BumpTex
            0x739E3D0D: (pbr_det["key64"], pbr_det["name_hash"]),   # Detail 1
            0x2C8D7182: (pbr_det["key64"], pbr_det["name_hash"]),   # Detail 2
            0x0DF47048: (pbr_det["key64"], pbr_det["name_hash"]),   # Detail 3
        })
        for sl in zdr_slots.read_slots(zdr_b):
            if sl["key"] in DONOR_FORBIDDEN_KEYS:
                raise RuntimeError(f"Donor texture key leaked in {name}: {sl}")

        out_zdr = out_addon / f"{name}.zdr"
        out_zdr.write_bytes(zdr_b)
        entries.append((name, lo, hi, 140.0))
        h64 = f"0x{mm3_64(name):016X}"
        manifest_models[name] = {
            "hash64": h64,
            "joaat": f"0x{joaat(name):08X}",
            "bytes": len(zdr_b),
            "verts": len(m.pos),
            "tris": len(m.tris),
            "lo": [round(x, 4) for x in lo],
            "hi": [round(x, 4) for x in hi],
        }
        print(f"  OK {name:26s} hash64={h64} ({len(m.pos)}v/{len(m.tris)}t, {len(zdr_b)//1024}KB, lo={manifest_models[name]['lo']}, hi={manifest_models[name]['hi']})")

    ztyp_b = make_consolidated_ztyp(donor_col_typ, "prefab_am_concrete_base_01", entries, 1179648 | 0x0, 0x3)
    out_ztyp = out_addon / "vf_boards_types.ztyp"
    out_ztyp.write_bytes(ztyp_b)
    print(f"  OK vf_boards_types.ztyp ({len(ztyp_b)//1024}KB, {len(entries)} archetypes)")

    manifest = {
        "schema": "vicefix.board_assets.v1",
        "textures": len(tex_map),
        "models": manifest_models,
        "stream_addon": str(out_addon),
        "textures_dir": str(out_tex),
    }
    (args.out / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"\nSUCCESS! Compiled 3 custom single-deck skateboards in {time.time() - t0:.1f}s -> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
