#!/usr/bin/env python3
"""ViceFix — Complete Vice City Casino RAGE9 Asset, Texture & Doorway Compiler.

Compiles:
  1. 13 bespoke 1024x1024 luxury Art Deco BC7_UNORM_SRGB .dgtex textures (`vise-textures.asi`)
  2. Bespoke 3D visual .zdr drawables (enclosed multi-room Casino shell, tables, European &
     American 00 rotating roulette wheels & ball, 3D dice & Craps ON/OFF puck, 3-theme 3-reel
     & 5-reel slot cabinets & rotating reel drums, all 53 double-sided 3D playing cards,
     8 3D chip stacks & dealer button) packed into ONE `vf_cas_vis_types.ztyp`
  3. Compact centered invisible box-collision .zdr slabs (`fit_box_collision`) covering ALL
     floors, exterior/interior walls, columns/pillars, bars, tables & slots packed into ONE
     `vf_cas_col_types.ztyp`
  4. Surgical doorway portal cutouts in `nm_38_casino.zdr` + doorway `.zbn` files so players
     walk naturally through the real West Porte-Cochere `↓ CASINO ↓` & Grand Entrance doors
     directly into the enclosed luxury Casino (ZERO teleports!).

Zero proprietary game files are stored in the repository: stock donors and `nm_38_casino`
are extracted on-demand from the user's local GTA VI installation (`--game`) or Workbench
(`%LOCALAPPDATA%\\ViceFix-Workbench`).
"""
from __future__ import annotations

import argparse
import concurrent.futures
import glob
import json
import math
import os
import pathlib
import shutil
import struct
import subprocess
import sys
import time
import numpy as np

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import gen_meshes  # noqa: E402
import gen_textures  # noqa: E402

# Locate VISE stream-prop / stream-texture / stream-map Python helpers & extracted donors via
# `%LOCALAPPDATA%\ViceFix-Workbench` (canonical workbench) with env / repo `build/` fallbacks.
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
    # Probe local runner config (`lmb.toml`) if present (zero hardcoded workstation paths!)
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
    # Probe standard Rockstar Games install folders across drive letters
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
DEFAULT_CASINO_SHELL_DIR = _pick_dir("VICEFIX_CASINO_SHELL_DIR", "casino_shell", "casino_shell")
DEFAULT_GAME_DIR = _discover_game_dir()
DEFAULT_RUNNER_DIR = pathlib.Path(
    os.environ.get("VICEFIX_RUNNER_DIR", str(_LOCALAPPDATA / "larp-more-better" / "bin"))
)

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
import zmap_inspect  # noqa: E402
from rhash import joaat, mm3_64  # noqa: E402

# Crisp 2048x2048 mips=10 mode=0 BC7_UNORM_SRGB template in ttdb_props_3_3.ttpf
# (streamed to full mip-0 via `vicefix_hd_textures.hpp` tier-3 residency!)
TPL_2048_KEY = 0x2FFB26EDA9932FF7
# Crisp 1024x1024 mips=9 mode=0 BC7_UNORM_SRGB template in ttdb_props_3_3.ttpf
TPL_1024_KEY = 0x003F0BA287560DB3
# Crisp 1024x1024 mips=9 mode=0 BC7_UNORM (linear!) template in ttdb_props_3_3.ttpf
# for per-material BumpTex normal maps (normal_map=True) and SpecularTex PBR masks!
TPL_1024_BC7_UNORM_KEY = 0x00312C778DE54BEB
# Compact 128x128 BC1_UNORM (fmt=71) template in ttdb_props_3_3.ttpf for neutral flat PBR maps
# (SpecularTex / BumpTex / 0x739E3D0D — eliminates donor `prop_am_sign_no_smoking_01a` ghosting!)
TPL_128_BC1_KEY = 0x014227B07AADADD7
# Donor `prop_am_sign_no_smoking_01a` keys that MUST NEVER remain on any compiled `.zdr`!
DONOR_FORBIDDEN_KEYS = {0x59932052CC65CBEE, 0x4AF118C98F0816F5, 0x984614F3CA6C6FD5}
# Exact Vice City Casino building local basis (-19.523 deg)
EX, EY = 0.942506, -0.334191
SX, SY = -0.334191, -0.942506
OX, OY = -152.0, 3112.0
OX_M, OY_M, OZ_M = -120.49318, 3106.91, 12.828234
AXIS_MAP = {0: (2, 1, 0), 1: (1, 2, 0), 2: (0, 1, 2)}


# ---------------------------------------------------------------------------
# 1. Safe Drawable Transplant + Bounds + Solid Box Collision Helpers
# ---------------------------------------------------------------------------
def safe_transplant(data: bytes, sys_flags: int, gfx_flags: int, lod_meshes, shader: int, lod_dist) -> bytes:
    """Transplant custom mesh into donor .zdr without overwriting g0.desc on 1-geom donors."""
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


def strip_bound_ptr(zdr_bytes: bytes) -> bytes:
    out = bytearray(zdr_bytes)
    struct.pack_into("<Q", out, rsc8.HEADER_SIZE + 0xC8, 0)
    return bytes(out)


def fit_box_collision(zdr_bytes: bytes, lo, hi) -> bytes:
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
    """Pack ALL custom archetypes (`entries = [(name, lo, hi, lod_dist), ...]`) into ONE
    clean consolidated `.ztyp` resource (minimizing MapTypesStore slots!)."""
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

    # Clone `len(entries)` copies into item_block in one batch grow!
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
        for fname, val in (
            ("bsRadius", max(rad, 0.25)),
            ("lodDist", lod_dist),
            ("hdTextureDist", max(lod_dist, 160.0)),
        ):
            fh = map_types.meta_hash(fname)
            if fh in fields:
                struct.pack_into("<f", m.s, at + fields[fh][0], val)
        # Clear tiny-prop sign flags (0x01100000) in favor of standard static architecture flag (0x80)
        # matching stock `nm_38_strm_0.ztyp` so RAGE9's streamer prioritizes HD mips normally!
        fh_flags = map_types.meta_hash("flags")
        if fh_flags in fields:
            struct.pack_into("<I", m.s, at + fields[fh_flags][0], 0x00000080)
        new_ptrs.append(p_packed)

    # Grow pointer list block to hold ONLY our `len(new_ptrs)` pointers!
    list_off = map_types._grow_block(m, list_block, 8, struct.pack(f"<{len(new_ptrs)}Q", *new_ptrs))
    struct.pack_into("<Q", m.s, arr, list_block | (list_off << 20))
    struct.pack_into("<HH", m.s, arr + 8, len(new_ptrs), len(new_ptrs))
    return map_types.resource(bytes(m.s), typ_sys_flags, typ_gfx_flags)


# ---------------------------------------------------------------------------
# 2. Parallel BC7_UNORM_SRGB .dgtex Encoder Worker
# ---------------------------------------------------------------------------
def _encode_one_dgtex(args_tuple):
    tex_key_name, png_path, pool_path_str, tpl_key, out_tex_dir, is_normal = args_tuple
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
        normal_map=is_normal,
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


# ---------------------------------------------------------------------------
# 3. Surgical West Entrance Doorway Cutouts (nm_38_casino.zdr + .zbn)
# ---------------------------------------------------------------------------
def _decode_geom_world(r, g):
    vb = r.gfx[g.vb.data : g.vb.data + g.vb.count * 4]
    lo = struct.unpack_from("<3f", vb, 96)
    order = struct.unpack_from("<I", vb, 108)[0]
    sc = struct.unpack_from("<3f", vb, 112)
    ax = AXIS_MAP[order]
    pos_off = next(off for s, off, sz, enc in g.slots if s == 0)
    raw_q = np.frombuffer(vb, dtype=np.uint64, count=g.vertices, offset=pos_off)
    f0 = ((raw_q >> np.uint64(8)) & np.uint64(0xFFFFFF)).astype(np.float64) * sc[0] + lo[0]
    f1 = ((raw_q & np.uint64(0xFF)) | (((raw_q >> np.uint64(32)) & np.uint64(0xFFFF)) << np.uint64(8))).astype(np.float64) * sc[1] + lo[1]
    f2 = (raw_q >> np.uint64(48)).astype(np.float64) * sc[2] + lo[2]
    fs = (f0, f1, f2)
    return np.column_stack([OX_M + fs[ax[0]], OY_M + fs[ax[1]], OZ_M + fs[ax[2]]])


def patch_casino_doorways(shell_dir: pathlib.Path, out_stream_cas: pathlib.Path) -> None:
    """Open BOTH real West Entrance Doorways (↓ CASINO ↓ purple double doors AND
    Grand Entry Archway beside it) in nm_38_casino.zdr + blocking .zbn files."""
    # Two exact doorway cutout boxes in Casino local (u, v, z) space:
    #   Portal 1 (↓ CASINO ↓ purple double doors): u=[-0.15..+0.55], v=[+3.06..+4.98], z=[1.84..4.12]
    #   Portal 2 (Grand West Entrance Archway):    u=[+1.95..+2.35], v=[-2.72..+2.12], z=[1.84..4.82]
    # Keep header sign (z>4.12) and purple side columns 100% untouched!
    PORTALS = [
        (-0.15, 0.55, 3.06, 4.98, 1.84, 4.12),
        (1.95, 2.35, -2.72, 2.12, 1.84, 4.82),
    ]

    raw_cas = (shell_dir / "nm38" / "models" / "nm_38_casino.zdr").read_bytes()
    r_cas = zdr.Resource(raw_cas, 553632)
    dr_cas = zdr.Drawable(r_cas)
    collapsed = 0
    for lod in dr_cas.lods:
        if not lod:
            continue
        for model in lod:
            for g in model.geometries:
                pts = _decode_geom_world(r_cas, g)
                if pts[:, 0].max() < -158 or pts[:, 0].min() > -144 or pts[:, 1].max() < 3102 or pts[:, 1].min() > 3120:
                    continue
                u = (pts[:, 0] - OX) * EX + (pts[:, 1] - OY) * EY
                v = (pts[:, 0] - OX) * SX + (pts[:, 1] - OY) * SY
                z = pts[:, 2]
                ib_base = g.ib.data
                flags, all_tris, all_refs = struct.unpack_from("<3I", r_cas.gfx, ib_base)
                if not (flags & 0x80000000):
                    continue
                nc = flags & 0xFFFF if (flags & 0x40000000) else (flags & 0x7FFFFFFF)
                tab_off = ib_base + 12
                tri_off = tab_off + nc * 16
                ref_off = tri_off + all_tris * 4
                for ci in range(nc):
                    counts, starts, _, _ = struct.unpack_from("<4I", r_cas.gfx, tab_off + ci * 16)
                    n_r = (counts & 0x7F) + 1
                    n_t = ((counts >> 7) & 0x7F) + 1
                    f_r = starts & 0xFFFF
                    f_t = (starts >> 16) & 0xFFFF
                    for ti in range(n_t):
                        w_at = tri_off + (f_t + ti) * 4
                        w = struct.unpack_from("<I", r_cas.gfx, w_at)[0]
                        a = w & 0x7F; b_i = (w >> 7) & 0x7F; c_i = (w >> 14) & 0x7F
                        if a >= n_r or b_i >= n_r or c_i >= n_r:
                            continue
                        va = struct.unpack_from("<H", r_cas.gfx, ref_off + (f_r + a) * 2)[0]
                        vb = struct.unpack_from("<H", r_cas.gfx, ref_off + (f_r + b_i) * 2)[0]
                        vc = struct.unpack_from("<H", r_cas.gfx, ref_off + (f_r + c_i) * 2)[0]
                        if va >= len(pts) or vb >= len(pts) or vc >= len(pts):
                            continue
                        cu = (u[va] + u[vb] + u[vc]) / 3.0
                        cv = (v[va] + v[vb] + v[vc]) / 3.0
                        cz = (z[va] + z[vb] + z[vc]) / 3.0
                        if any(u0 <= cu <= u1 and v0 <= cv <= v1 and z0 <= cz <= z1 for u0, u1, v0, v1, z0, z1 in PORTALS):
                            struct.pack_into("<I", r_cas.gfx, w_at, a | (a << 7) | (a << 14) | (ci << 21))
                            collapsed += 1

    cas_out = out_stream_cas / "nm_38_casino.zdr"
    cas_out.write_bytes(rsc8.resource(r_cas.sys, r_cas.gfx, 0xB, 0x1))
    print(f"  [Doorway Visual] Collapsed {collapsed} door-pane triangles in nm_38_casino.zdr")

    # Patch ONLY the exact raycast-verified blocking .zbn surfaces across BOTH doorway portals!
    zbn_cuts = {
        # Part 2 also contains the centre stile (2) and both complete
        # handles (3..8). The panes alone leave a solid post mid-opening.
        "hi@nm_38_1.zbn": {2: {*range(15), 16, 17, 36}},
        "nm_38_16.zbn":   {1: {1, 2, 3, 5}},
        "nm_38_6.zbn":    {4: {0, 8}},
    }
    zbn_dir = shell_dir / "nm38_zbn"
    for fn, cuts in zbn_cuts.items():
        b = bytearray((zbn_dir / fn).read_bytes())
        def u16(o): return struct.unpack_from("<H", b, o)[0]
        def u32(o): return struct.unpack_from("<I", b, o)[0]
        def ptr(o):
            v = u32(o); hi = u32(o + 4)
            return (v & 0x0FFFFFFF) if (v >> 28) == 5 and hi == 0 else None
        parts = [0] if b[0x10] == 5 else [ptr(ptr(0x70) + 8 * i) for i in range(u16(0x98))]
        flags_ptr = None if b[0x10] == 5 else ptr(0x88)
        for pi, remove_set in cuts.items():
            po = parts[pi]
            ns = u32(po + 0xD4); sp = ptr(po + 0x88); mp = ptr(po + 0x118)
            stays = [i for i in range(ns) if i not in remove_set]
            if not stays:
                b[flags_ptr + 16 * pi : flags_ptr + 16 * pi + 16] = bytes(16)
                continue
            for i in stays:
                at = sp + 16 * i
                if b[at + 3] != 0:
                    continue
                for k in range(3):
                    nb = u16(at + 10 + 2 * k)
                    if nb != 0xFFFF and nb in remove_set:
                        struct.pack_into("<H", b, at + 10 + 2 * k, 0xFFFF)
            for i in remove_set:
                like = min(stays, key=lambda s: abs(s - i))
                b[sp + 16 * i : sp + 16 * i + 16] = b[sp + 16 * like : sp + 16 * like + 16]
                if mp is not None and mp + ns <= len(b):
                    b[mp + i] = b[mp + like]
        res = rsc8.resource(bytes(b), b"", 0x2, 0xF)
        dst = out_stream_cas / fn
        dst.write_bytes(res)
        rep = zmap_inspect.inspect_path(dst)
        print(f"  [Doorway Coll]   OK {fn} ({len(res)}B, hash={rep['hash64']}, nibble=0x{rep['version_nibble']:02X})")


# ---------------------------------------------------------------------------
# 4. Deterministic RPF9 .zmap / .zbn Static World Overrides (`CA-01`, `LW-19`)
#    * Removes baked Casino foyer fake-int reception booth & hotel diorama from
#      `nm_38_hd_6_45_63.zmap` without touching any other Leonida entity.
#    * Removes Starlet Motel's boarded plywood windows, yellow police tape &
#      broken-glass debris (`lo_int1_01_lo_int1_01_boarded_windows*.zmap` +
#      `_0.zbn`) so all 4 Starlet rooms are authentically open & unboarded!
#    Zero proprietary assets in git: extracted on-demand from the user's game
#    files via `vicerpf cat`, patched in-place (<3f z -> -250.0 / zero flags),
#    re-wrapped as RSC8 (nibble 0x2F), and verified with `zmap_inspect`.
# ---------------------------------------------------------------------------
def _find_vicerpf() -> pathlib.Path | None:
    cand = WORKBENCH_DIR / "bin" / "vicerpf.exe"
    if cand.is_file():
        return cand
    found = shutil.which("vicerpf")
    return pathlib.Path(found) if found else None


def _shift_zmap_entities_z(raw: bytes, targets: list[tuple[str, float, float, float]], new_z: float = -250.0) -> tuple[bytes, int]:
    buf = bytearray(raw)
    patched = 0
    for label, tx, ty, tz in targets:
        hits: list[int] = []
        for off in range(0, len(buf) - 12, 4):
            x, y, z = struct.unpack_from("<3f", buf, off)
            if abs(x - tx) < 1e-3 and abs(y - ty) < 1e-3 and abs(z - tz) < 1e-3:
                hits.append(off)
        if not hits:
            raise RuntimeError(f"Expected entity {label} at ({tx:.4f}, {ty:.4f}, {tz:.4f}) not found in .zmap")
        for off in hits:
            struct.pack_into("<f", buf, off + 8, new_z)
            patched += 1
    return bytes(buf), patched


def clear_signed_door_interaction(raw: bytes) -> bytes:
    """Retire the paired locked-door actions left by the removed glass leaves.

    The casino archetype's interaction rectangles are model-relative. A
    clear collision probe cannot detect them. Preserve the array indices,
    widths, handles and all other entries, moving just these two below grade.
    """
    if len(raw) != 196608:
        raise ValueError("Unexpected nm_38_strm_0 size")
    result = bytearray(raw)
    edges = [
        (-32.290154, 2.215703, -32.652960, 1.219843),
        (-32.652977, 1.219610, -33.015785, .223750),
    ]
    for i, (x0, y0, x1, y1) in enumerate(edges):
        off = 157392 + i * 64
        bounds = struct.unpack_from("<8f", raw, off)
        expected = (x0, y0, -10.887855, x0, x1, y1, -8.627885, x1)
        if (not all(abs(a-b) < 1e-4 for a, b in zip(bounds, expected))
                or struct.unpack_from("<II", raw, off+48) != (4, 1)):
            raise ValueError("Casino door interaction layout changed")
        for j in (2, 6):
            struct.pack_into("<f", result, off+4*j, bounds[j] - 32.)
    return bytes(result)


def open_casino_sightlines(raw: bytes) -> bytes:
    """Retain the roofs while clearing the occupied floors in nm1_occl.

    The three oriented boxes begin at the hall, south wing and north
    side of the foyer. The neighbouring boxes and all 454 occlusion
    meshes are shared with the rest of the district and must stay intact.
    """
    meta = map_types.Meta(raw)
    matches = {
        (1142.8502, -2888.6389, -0.58356, 1197.1381, -2863.8684, 18.31706): 9.2,
        (1143.1475, -2866.1394,  5.10908, 1204.1353, -2846.6687, 13.30978): 9.2,
        (1199.8058, -2909.9905, -0.96462, 1204.8939, -2870.2205, 18.33599): 9.2,
    }
    data = bytearray(raw)
    seen = set()
    for kind, size, offset in meta.blocks:
        if kind != 0x3A282E1D or size % 80:
            continue
        for addr in range(offset, offset + size, 80):
            corners = struct.unpack_from("<3f4x3f", raw, addr)
            for target, roof in matches.items():
                if not all(abs(a-b) < .002 for a, b in zip(corners, target)):
                    continue
                if target in seen or struct.unpack_from("<f", raw, addr + 72)[0] != 1.0:
                    raise ValueError("Unexpected casino occluder orientation or duplicate")
                struct.pack_into("<f", data, addr + 8, roof)
                seen.add(target)
    if seen != set(matches):
        raise ValueError("Casino occlusion map differs from the supported game build")
    return bytes(data)


def patch_world_zmap_overrides(game_dir: pathlib.Path, out_stream_cas: pathlib.Path) -> None:
    """Compile surgical `.zmap` / `.zbn` overrides for Casino Foyer & Starlet Motel."""
    vicerpf = _find_vicerpf()
    if vicerpf is None or not (game_dir / "levels.rpf").is_file():
        print("  [World ZMAP]     SKIPPED (vicerpf.exe or levels.rpf not found)")
        return

    # Tuple: (rpf_relative_path, expected_virtual_sys_bytes_or_0_for_all_sys, [(label, x, y, z), ...])
    zmap_jobs: list[tuple[str, int, list[tuple[str, float, float, float]]]] = [
        (
            "levels.rpf/levels/americas/map/environment/island_01/city/nm1/nm1_metadata.rpf/nm_38_hd_6_45_63.zmap",
            0,
            [
                ("prefab_am_fakeint_hotel_high_10m", -157.07271, 3104.31030, 1.93858),
                ("prefab_am_fakeint_reception_5m",   -153.52637, 3107.06670, 1.91477),
                ("prop_am_bench_11a",                -154.64575, 3105.56710, 1.94675),
            ],
        ),
        (
            "levels.rpf/levels/americas/map/environment/island_01/lo_lowlands/lo_int1/lo_int1_metadata.rpf/lo_int1_01_lo_int1_01_boarded_windows.zmap",
            0,
            [
                ("prop_am_rub_glass_01a",           -5343.55370, 3449.11820, 65.76825),
                ("prop_am_rub_litter_22a",          -5342.31250, 3447.02120, 65.80254),
                ("prop_am_rub_litter_event_01d",    -5340.62800, 3443.43550, 65.80469),
                ("prop_am_rub_litter_strip_2m_01a", -5341.29250, 3444.76170, 65.80730),
                ("prop_am_tool_drill_01a",          -5355.61130, 3498.60720, 65.97572),
                ("lo_int1_01_boarded_windows",      -5346.63770, 3477.94340, 66.87814),
                ("prefab_am_policetape_end_left2",  -5331.50240, 3505.67160, 66.88694),
                ("prefab_am_policetape_end_left4",  -5365.59470, 3491.89140, 66.66984),
                ("prefab_am_policetape_end_right2a",-5342.26000, 3449.89450, 66.92394),
                ("prefab_am_policetape_end_right2b",-5352.77540, 3468.86670, 66.86520),
                ("prefab_am_policetape_end_right3a",-5365.57960, 3492.10380, 66.63728),
                ("prefab_am_policetape_end_right3b",-5357.98400, 3478.19820, 66.89286),
                ("prop_am_toolbox_02a",             -5355.78470, 3499.15260, 65.93467),
            ],
        ),
        (
            "levels.rpf/levels/americas/map/environment/island_01/lo_lowlands/lo_int1/lo_int1_metadata.rpf/lo_int1_01_lo_int1_01_boarded_windows_lod.zmap",
            8576,  # Exact stock RPF9 split: virtual=8576 (0x2180), gfx=448 (0x1C0)
            [
                ("boarded_windows_lod",                  -5346.08060, 3477.89300, 66.94431),
                ("prefab_am_policetape_end_left2_lod",   -5331.50240, 3505.67160, 66.88694),
                ("prefab_am_policetape_end_left4_lod",   -5365.59470, 3491.89140, 66.66984),
                ("prefab_am_policetape_end_right2_lod",  -5347.51760, 3459.38060, 66.89456),
                ("prefab_am_policetape_end_right3_lod",  -5361.78170, 3485.15100, 66.76508),
                ("prop_am_toolbox_02a_batchlod",         -5355.78470, 3499.15260, 65.93467),
            ],
        ),
        (
            "levels.rpf/levels/americas/map/environment/island_01/lo_lowlands/lo_int1/lo_int1_metadata.rpf/lo_int1_01_lo_int1_01_boarded_windows_slod.zmap",
            0,
            [
                ("lo_int1_01_boarded_windows_slod", -5346.08060, 3477.89300, 66.94431),
            ],
        ),
        (
            "levels.rpf/levels/americas/map/environment/island_01/lo_lowlands/lo_int1/lo_int1_metadata.rpf/lo_int1_01_lo_int1_01_boarded_windows_instances_0.zmap",
            7712,  # Exact stock RPF9 split: virtual=7712 (0x1E20), gfx=96 (0x60)
            [
                ("prop_am_rub_glass_03a",            -5339.84570, 3442.20120, 65.80273),
                ("veg_debris_cypress_needle_01_pm",  -5339.21440, 3444.87620, 65.79996),
                ("veg_debris_litter_edge_01",        -5340.13900, 3444.42070, 65.79955),
            ],
        ),
    ]

    door_types = "levels.rpf/levels/americas/map/environment/island_01/city/nm1/nm1_metadata.rpf/nm_38_strm_0.ztyp"
    stock = subprocess.check_output([str(vicerpf), "cat", str(game_dir / door_types)])
    adjusted = clear_signed_door_interaction(stock)
    (out_stream_cas / "nm_38_strm_0.ztyp").write_bytes(rsc8.resource(adjusted, b"", 0x0, 0x3))

    occlusion = "levels.rpf/levels/americas/map/environment/island_01/city/nm1/nm1_occl_metadata.rpf/nm1_occl.zmap"
    stock = subprocess.check_output([str(vicerpf), "cat", str(game_dir / occlusion)])
    if len(stock) != 584272:
        raise ValueError("Unexpected nm1_occl virtual size")
    adjusted = open_casino_sightlines(stock)
    (out_stream_cas / "nm1_occl.zmap").write_bytes(rsc8.resource(adjusted, b"", 0x0, 0x3))

    for rel, virt_sz, targets in zmap_jobs:
        fn = rel.rsplit("/", 1)[-1]
        full = str(game_dir / rel.replace("/", os.sep))
        raw = subprocess.check_output([str(vicerpf), "cat", full])
        patched_raw, cnt = _shift_zmap_entities_z(raw, targets, new_z=-250.0)
        if 0 < virt_sz < len(patched_raw):
            sys_part, gfx_part = patched_raw[:virt_sz], patched_raw[virt_sz:]
        else:
            sys_part, gfx_part = patched_raw, b""
        # Stock CMapDataStore (.zmap, type 0x49) uses RSC8 version nibble 0x03 (sys_low=0x0, gfx_low=0x3)!
        res = rsc8.resource(sys_part, gfx_part, 0x0, 0x3)
        dst = out_stream_cas / fn
        dst.write_bytes(res)
        magic, ver, sf, gf = struct.unpack_from("<4I", res, 0)
        nib = ((sf & 0xF) << 4) | (gf & 0xF)
        assert magic == 0x38435352 and nib == 0x03, f"bad .zmap header for {fn}: nib=0x{nib:02X}"
        print(f"  [World ZMAP]     OK {fn} ({cnt} entities buried, sys={len(sys_part)}B gfx={len(gfx_part)}B, hash=0x{mm3_64(dst.stem):016X}, nibble=0x{nib:02X})")

    # Disable Starlet Motel boarded-window static collision composite (`lo_int1_01_lo_int1_01_boarded_windows_0.zbn`)
    zbn_rel = "levels.rpf/levels/americas/map/environment/island_01/lo_lowlands/lo_int1/lo_int1_merged.rpf/lo_int1_01_lo_int1_01_boarded_windows_0.zbn"
    zbn_fn = zbn_rel.rsplit("/", 1)[-1]
    zbn_buf = bytearray(subprocess.check_output([str(vicerpf), "cat", str(game_dir / zbn_rel.replace("/", os.sep))]))
    if zbn_buf[0x10] != 5:
        n_parts = struct.unpack_from("<H", zbn_buf, 0x98)[0]
        flags_ptr = struct.unpack_from("<I", zbn_buf, 0x88)[0] & 0x0FFFFFFF
        if flags_ptr + 16 * n_parts <= len(zbn_buf):
            zbn_buf[flags_ptr : flags_ptr + 16 * n_parts] = bytes(16 * n_parts)
    zbn_res = rsc8.resource(bytes(zbn_buf), b"", 0x2, 0xF)
    zbn_dst = out_stream_cas / zbn_fn
    zbn_dst.write_bytes(zbn_res)
    zbn_rep = zmap_inspect.inspect_path(zbn_dst)
    print(f"  [World ZBN]      OK {zbn_fn} (collision disabled, {len(zbn_res)}B, hash={zbn_rep['hash64']}, nibble=0x{zbn_rep['version_nibble']:02X})")


# ---------------------------------------------------------------------------
# Main Build Entrypoint
# ---------------------------------------------------------------------------
def main() -> int:
    ap = argparse.ArgumentParser(description="Build all ViceFix 3D Vice City Casino assets.")
    ap.add_argument("--game", type=pathlib.Path, default=DEFAULT_GAME_DIR)
    ap.add_argument("--donors", type=pathlib.Path, default=DEFAULT_DONORS_DIR)
    ap.add_argument("--shell", type=pathlib.Path, default=DEFAULT_CASINO_SHELL_DIR)
    ap.add_argument("--out", type=pathlib.Path, default=HERE.parents[1] / "build" / "casino_stream")
    ap.add_argument("--deploy-runner", type=pathlib.Path, default=DEFAULT_RUNNER_DIR)
    ap.add_argument("--skip-textures", action="store_true", help="Reuse cached .dgtex textures if unchanged")
    ap.add_argument("--pier", action="store_true", help="Build only original add-ons for the standalone Ocean Beach preview")
    args = ap.parse_args()
    if args.pier and (str(args.deploy_runner).lower() != "none" or args.out.resolve() == (HERE.parents[1] / "build" / "casino_stream").resolve()):
        ap.error("Use a dedicated --out directory and --deploy-runner none for --pier")

    t0 = time.time()
    work_dir = args.out / "_work"
    tex_png_dir = work_dir / "png"
    obj_dir = work_dir / "obj"
    out_addon = args.out / "stream" / "addon"
    out_cas = args.out / "stream" / "vicefix_casino"
    out_tex = args.out / "textures" / "vicefix_casino"
    for d in (tex_png_dir, obj_dir, out_addon, out_cas, out_tex):
        d.mkdir(parents=True, exist_ok=True)

    # 1. Generate all 2048x2048 PBR diffuse textures + per-material 1024x1024 normal & specular maps
    print("=== [1/5] Generating procedural 2048x2048 luxury Art Deco PBR textures & normal/spec maps ===")
    tex_pngs = gen_textures.generate_all_textures(str(tex_png_dir))
    print(f"  Generated {len(tex_pngs)} PNGs in {time.time() - t0:.1f}s")

    # 2. Encode all PNGs -> 2048/1024 BC7 .dgtex in parallel (reuse cache if present!)
    print("=== [2/5] Encoding 2048/1024 BC7 PBR .dgtex files (parallel) ===")
    tex_manifest_path = work_dir / "tex_manifest.json"
    tex_map: dict[str, dict] = {}
    if args.skip_textures and tex_manifest_path.is_file():
        tex_map = json.loads(tex_manifest_path.read_text(encoding="utf-8"))
        print(f"  Reused {len(tex_map)} cached .dgtex textures from {tex_manifest_path}")
    else:
        # Clear stale .dgtex outputs
        for old in out_tex.glob("*.dgtex"):
            old.unlink()
        pool_path = args.game / "data" / "ttdb" / "props" / "ttdb_props_3_3.ttpf"

        def _pick_tpl_and_norm(tex_key: str) -> tuple[int, bool]:
            if tex_key.startswith("vf_cas_pbr_"):
                return TPL_128_BC1_KEY, False
            if tex_key.startswith("vf_cas_norm_"):
                return TPL_1024_BC7_UNORM_KEY, True
            if tex_key.startswith("vf_cas_spec_"):
                return TPL_1024_BC7_UNORM_KEY, False
            if tex_key == "vf_cas_tex_vault_steel":
                return TPL_1024_KEY, False
            # All hero Casino architectural, felt, cards, chips & roulette atlases -> full 2048x2048 BC7!
            return TPL_2048_KEY, False

        jobs = []
        for k, p in sorted(tex_pngs.items()):
            tpl, is_n = _pick_tpl_and_norm(k)
            jobs.append((k, p, str(pool_path), tpl, str(out_tex), is_n))
        t_enc = time.time()
        with concurrent.futures.ProcessPoolExecutor(max_workers=min(8, os.cpu_count() or 4)) as ex:
            for k, alloc_name, key64, nh, fpath, dsz in ex.map(_encode_one_dgtex, jobs):
                tex_map[k] = {"name": alloc_name, "key64": key64, "name_hash": nh, "file": fpath, "bytes": dsz}
                print(f"  OK {k:34s} -> {alloc_name} (key=0x{key64:016X}, {dsz//1024}KB)")
        # Verify ZERO key collisions across all allocated keys!
        keys_seen = set()
        for k, v in tex_map.items():
            if v["key64"] in keys_seen:
                raise RuntimeError(f"Duplicate texture key allocated for {k}")
            keys_seen.add(v["key64"])
        tex_manifest_path.write_text(json.dumps(tex_map, indent=2), encoding="utf-8")
        print(f"  Encoded all {len(tex_map)} BC7 PBR .dgtex files in {time.time() - t_enc:.1f}s")

    # 3. Generate all 3D OBJ meshes + collision slab definitions
    print("=== [3/5] Generating 3D architectural & interactive game meshes ===")
    mesh_info = gen_meshes.generate_all_meshes(str(obj_dir), pier=args.pier)
    visuals = mesh_info["visuals"]
    collisions = mesh_info["collisions"]
    print(f"  Generated {len(visuals)} visual 3D OBJs + {len(collisions)} solid box collision slabs")

    # 4. Compile all visual .zdr + consolidated vf_cas_vis_types.ztyp, AND all col .zdr + vf_cas_col_types.ztyp!
    print("=== [4/5] Compiling native RAGE9 .zdr drawables & 2 consolidated .ztyp files ===")
    for old in out_addon.glob("vf_cas_*"):
        old.unlink()

    donor_vis = (args.donors / "prop_am_sign_no_smoking_01a.zdr").read_bytes()
    donor_vis_typ = (args.donors / "am_signs_general.ztyp").read_bytes()
    donor_col = (args.donors / "prefab_am_concrete_base_01.zdr").read_bytes()
    donor_col_typ = (args.donors / "am_utilities.ztyp").read_bytes()

    vis_entries = []
    manifest_models = {}
    pbr_norm = tex_map["vf_cas_pbr_flat_normal"]
    pbr_spec = tex_map["vf_cas_pbr_satin_spec"]
    pbr_det = tex_map["vf_cas_pbr_flat_detail"]
    for name, meta in sorted(visuals.items()):
        m = mesh_mod.read_obj(meta["obj"])
        lo, hi = m.bounds()
        zdr_b = safe_transplant(donor_vis, 3392 | 0xB, 256 | 0x1, [[(0, m)]], 0, [meta["lod_dist"]])
        zdr_b = strip_bound_ptr(zdr_b)
        tinfo = tex_map[meta["tex"]]
        stem = meta["tex"][len("vf_cas_tex_"):] if meta["tex"].startswith("vf_cas_tex_") else ""
        ninfo = tex_map.get(f"vf_cas_norm_{stem}", pbr_norm)
        sinfo = tex_map.get(f"vf_cas_spec_{stem}", pbr_spec)
        # Patch ALL 4 shader-0 texture slots with per-material PBR Normal + Specular maps!
        zdr_b = zdr_slots.patch_slots(zdr_b, {
            0xC8E8C282: (tinfo["key64"], tinfo["name_hash"]),
            0xC6F46E79: (sinfo["key64"], sinfo["name_hash"]),
            0x1E77BF4C: (ninfo["key64"], ninfo["name_hash"]),
            0x739E3D0D: (pbr_det["key64"], pbr_det["name_hash"]),
        })
        for sl in zdr_slots.read_slots(zdr_b):
            if sl["key"] in DONOR_FORBIDDEN_KEYS:
                raise RuntimeError(f"Donor texture key leaked in {name}: {sl}")
        (out_addon / f"{name}.zdr").write_bytes(zdr_b)
        vis_entries.append((name, lo, hi, meta["lod_dist"]))
        manifest_models[name] = {
            "hash64": f"0x{mm3_64(name):016X}",
            "joaat": f"0x{joaat(name):08X}",
            "kind": "visual",
            "bytes": len(zdr_b),
            "lo": [round(x, 4) for x in lo],
            "hi": [round(x, 4) for x in hi],
        }

    vis_ztyp = make_consolidated_ztyp(donor_vis_typ, "prop_am_sign_no_smoking_01a", vis_entries, 117616 | 0x0, 0x3)
    (out_addon / "vf_cas_vis_types.ztyp").write_bytes(vis_ztyp)
    print(f"  Compiled {len(vis_entries)} visual .zdr files + vf_cas_vis_types.ztyp ({len(vis_ztyp)//1024}KB)")

    col_entries = []
    for name, (center, half) in sorted(collisions.items()):
        lo = (-half[0], -half[1], -half[2])
        hi = ( half[0],  half[1],  half[2])
        # Tiny valid non-degenerate 1cm triangle centered at (0,0,0) — ZERO degenerate zero-area RT BLAS tris!
        cobj = obj_dir / f"{name}.obj"
        cobj.write_text(
            "o col\nusemtl mat0\n"
            "v -0.005 -0.005 0.000\n"
            "v  0.005 -0.005 0.000\n"
            "v  0.000  0.005 0.000\n"
            "vt 0.0 0.0\nvt 0.1 0.0\nvt 0.05 0.1\n"
            "vn 0 0 1\n"
            "f 1/1/1 2/2/1 3/3/1\n",
            encoding="utf-8",
        )
        m = mesh_mod.read_obj(str(cobj))
        zdr_b = safe_transplant(donor_col, 4016 | 0xB, 1504 | 0x1, [[(0, m)]], 0, [220.0])
        zdr_b = fit_box_collision(zdr_b, lo, hi)
        (out_addon / f"{name}.zdr").write_bytes(zdr_b)
        col_entries.append((name, lo, hi, 220.0))
        manifest_models[name] = {
            "hash64": f"0x{mm3_64(name):016X}",
            "joaat": f"0x{joaat(name):08X}",
            "kind": "collision",
            "bytes": len(zdr_b),
            "center": [round(x, 4) for x in center],
            "half": [round(x, 4) for x in half],
            "lo": [round(x, 4) for x in lo],
            "hi": [round(x, 4) for x in hi],
        }

    col_ztyp = make_consolidated_ztyp(donor_col_typ, "prefab_am_concrete_base_01", col_entries, 1179648 | 0x0, 0x3)
    (out_addon / "vf_cas_col_types.ztyp").write_bytes(col_ztyp)
    print(f"  Compiled {len(col_entries)} solid box collision .zdr files + vf_cas_col_types.ztyp ({len(col_ztyp)//1024}KB)")

    # 5. Patch nm_38_casino.zdr + doorway .zbn collision overrides + Casino Foyer & Starlet Motel .zmap/.zbn overrides
    print("=== [5/5] Patching Vice City Casino Doorways & Static World .zmap/.zbn Overrides ===")
    if not args.pier:
        patch_casino_doorways(args.shell, out_cas)
        patch_world_zmap_overrides(args.game, out_cas)

    manifest = {
        "schema": "vicefix.casino_assets.v1",
        "pier": args.pier,
        "textures": len(tex_map),
        "visuals": len(vis_entries),
        "collisions": len(col_entries),
        "models": manifest_models,
    }
    (args.out / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    # Stage cleanly into runner mods/ directory only if explicitly pointed to an existing directory
    if args.deploy_runner and str(args.deploy_runner) not in ("", "none", "NONE") and args.deploy_runner.is_dir():
        dst_addon = args.deploy_runner / "mods" / "stream" / "addon"
        dst_cas = args.deploy_runner / "mods" / "stream" / "vicefix_casino"
        dst_tex = args.deploy_runner / "mods" / "textures" / "vicefix_casino"
        for d in (dst_addon, dst_cas, dst_tex):
            d.mkdir(parents=True, exist_ok=True)
        # Clean previous vf_cas_* files first
        for f in dst_addon.glob("vf_cas_*"):
            f.unlink()
        for f in dst_cas.glob("*"):
            f.unlink()
        for f in dst_tex.glob("*.dgtex"):
            f.unlink()
        for f in out_addon.glob("vf_cas_*"):
            shutil.copy2(f, dst_addon / f.name)
        for f in out_cas.glob("*"):
            shutil.copy2(f, dst_cas / f.name)
        for f in out_tex.glob("*.dgtex"):
            shutil.copy2(f, dst_tex / f.name)
        print(f"  Deployed all {len(vis_entries)+len(col_entries)} .zdr, 2 .ztyp, 4 doorway overrides & {len(tex_map)} .dgtex to {args.deploy_runner / 'mods'}")

    print(f"\nSUCCESS! Total Vice City Casino 3D asset build time: {time.time() - t0:.1f}s")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
