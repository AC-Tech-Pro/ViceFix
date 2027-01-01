#!/usr/bin/env python3
"""ViceFix — Procedural 3D Architectural & Interactive Game Mesh Suite (.obj).

Generates millimeter-exact enclosed multi-room Vice City Casino architecture
fitting 100% cleanly inside Rockstar's real `nm_38_casino` shell (`u=0.35..54.5m`,
`v=-11.2..+20.5m`, `z=1.94..9.14m`), PLUS bespoke 3D gaming tables, rotating
roulette wheel & ivory ball, 3D casino dice, 3D slot cabinets & rotating 3D
reel drums, ALL 53 double-sided 3D playing cards, 7 3D chip stacks, and exact
solid box collision slab specifications!

Coordinate convention (local to Casino origin at `u=0, v=0, z=1.94m`, heading `-19.523 deg`):
  +X = +u (East, deeper into the Casino building)
  +Y = -v (North-East, left when entering through West doors; so `y = -v`!)
  +Z = Up above Casino floor (`z = 0.0` = world `z = 1.94m`)

Note: Remember RAGE9 UVs are stored as `i16 / 8192` (range ±4.0)! So every
architecture surface uses tiled triangles keeping UVs strictly within `[-3.0, +3.0]`.
"""
from __future__ import annotations

import math
import os


class ObjBuilder:
    def __init__(self):
        self.tris: list[tuple] = []  # (p0, p1, p2, n, uv0, uv1, uv2)

    def quad(self, p0, p1, p2, p3, n, uv0, uv1, uv2, uv3):
        self.tris.append((p0, p1, p2, n, uv0, uv1, uv2))
        self.tris.append((p0, p2, p3, n, uv0, uv2, uv3))

    def box(self, x0, y0, z0, x1, y1, z1, u_tile=4.0, v_tile=4.0, uv_rect=None, skip_faces=()):
        """Solid box with outward normals. If `uv_rect=(u0,v0,u1,v1)` is given, maps
        every face into that atlas sub-rectangle; otherwise subdivides faces into
        tiles of size `u_tile x v_tile` so UVs stay in [0, 1] (zero i16 UV overflow!)."""
        def emit_face(origin, ax_u, ax_v, len_u, len_v, n, face_name):
            if face_name in skip_faces:
                return
            if uv_rect is not None:
                ru0, rv0, ru1, rv1 = uv_rect
                p0 = origin
                p1 = tuple(origin[k] + ax_u[k] * len_u for k in range(3))
                p2 = tuple(p1[k] + ax_v[k] * len_v for k in range(3))
                p3 = tuple(origin[k] + ax_v[k] * len_v for k in range(3))
                self.quad(p0, p1, p2, p3, n, (ru0, rv1), (ru1, rv1), (ru1, rv0), (ru0, rv0))
                return
            nu = max(1, int(math.ceil(abs(len_u) / u_tile)))
            nv = max(1, int(math.ceil(abs(len_v) / v_tile)))
            du = len_u / nu
            dv = len_v / nv
            for iu in range(nu):
                for iv in range(nv):
                    s0, s1 = iu * du, (iu + 1) * du
                    t0, t1 = iv * dv, (iv + 1) * dv
                    p0 = tuple(origin[k] + ax_u[k] * s0 + ax_v[k] * t0 for k in range(3))
                    p1 = tuple(origin[k] + ax_u[k] * s1 + ax_v[k] * t0 for k in range(3))
                    p2 = tuple(origin[k] + ax_u[k] * s1 + ax_v[k] * t1 for k in range(3))
                    p3 = tuple(origin[k] + ax_u[k] * s0 + ax_v[k] * t1 for k in range(3))
                    uu = abs(du) / u_tile
                    vv = abs(dv) / v_tile
                    self.quad(p0, p1, p2, p3, n, (0.0, 1.0), (uu, 1.0), (uu, 1.0 - vv), (0.0, 1.0 - vv))

        dx, dy, dz = x1 - x0, y1 - y0, z1 - z0
        emit_face((x0, y0, z1), (1, 0, 0), (0, 1, 0), dx, dy, (0, 0, 1), "top")
        emit_face((x0, y1, z0), (1, 0, 0), (0, -1, 0), dx, dy, (0, 0, -1), "bottom")
        emit_face((x1, y0, z0), (0, 1, 0), (0, 0, 1), dy, dz, (1, 0, 0), "east")
        emit_face((x0, y1, z0), (0, -1, 0), (0, 0, 1), dy, dz, (-1, 0, 0), "west")
        emit_face((x1, y1, z0), (-1, 0, 0), (0, 0, 1), dx, dz, (0, 1, 0), "north")
        emit_face((x0, y0, z0), (1, 0, 0), (0, 0, 1), dx, dz, (0, -1, 0), "south")

    def cylinder(self, cx, cy, z0, z1, rx, ry, segs=24, top_uv=None, side_uv=None, cap_top=True, cap_bot=True):
        """Elliptical cylinder (great for oval poker tables, chips, roulette rotors, pillars!)."""
        tu0, tv0, tu1, tv1 = top_uv or (0.0, 0.0, 1.0, 1.0)
        su0, sv0, su1, sv1 = side_uv or (0.0, 0.0, 1.0, 1.0)
        tuc, tvc = 0.5 * (tu0 + tu1), 0.5 * (tv0 + tv1)
        tur, tvr = 0.5 * (tu1 - tu0), 0.5 * (tv1 - tv0)
        for i in range(segs):
            a0 = 2.0 * math.pi * i / segs
            a1 = 2.0 * math.pi * (i + 1) / segs
            c0, s0 = math.cos(a0), math.sin(a0)
            c1, s1 = math.cos(a1), math.sin(a1)
            x0, y0 = cx + rx * c0, cy + ry * s0
            x1, y1 = cx + rx * c1, cy + ry * s1
            # Side quad
            am = 0.5 * (a0 + a1)
            nx, ny = math.cos(am) / max(rx, 1e-4), math.sin(am) / max(ry, 1e-4)
            nl = math.hypot(nx, ny) or 1.0
            n = (nx / nl, ny / nl, 0.0)
            u0 = su0 + (su1 - su0) * (i / segs)
            u1 = su0 + (su1 - su0) * ((i + 1) / segs)
            self.quad((x0, y0, z0), (x1, y1, z0), (x1, y1, z1), (x0, y0, z1), n,
                      (u0, sv1), (u1, sv1), (u1, sv0), (u0, sv0))
            if cap_top:
                self.tris.append((
                    (cx, cy, z1), (x0, y0, z1), (x1, y1, z1), (0, 0, 1),
                    (tuc, tvc), (tuc + c0 * tur, tvc - s0 * tvr), (tuc + c1 * tur, tvc - s1 * tvr)
                ))
            if cap_bot:
                self.tris.append((
                    (cx, cy, z0), (x1, y1, z0), (x0, y0, z0), (0, 0, -1),
                    (tuc, tvc), (tuc + c1 * tur, tvc - s1 * tvr), (tuc + c0 * tur, tvc - s0 * tvr)
                ))

    def write(self, path: str) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        xs, ys, zs = [], [], []
        with open(path, "w") as f:
            f.write("o mesh\nusemtl mat0\n")
            vi = 1
            for p0, p1, p2, n, uv0, uv1, uv2 in self.tris:
                for p in (p0, p1, p2):
                    xs.append(p[0]); ys.append(p[1]); zs.append(p[2])
                    f.write(f"v {p[0]:.5f} {p[1]:.5f} {p[2]:.5f}\n")
                for u in (uv0, uv1, uv2):
                    # OBJ V is bottom-up, Pillow Y is top-down -> flip V cleanly (1 - v)
                    f.write(f"vt {u[0]:.5f} {1.0 - u[1]:.5f}\n")
                f.write(f"vn {n[0]:.5f} {n[1]:.5f} {n[2]:.5f}\n")
                ni = (vi - 1) // 3 + 1
                f.write(f"f {vi}/{vi}/{ni} {vi+1}/{vi+1}/{ni} {vi+2}/{vi+2}/{ni}\n")
                vi += 3
        return (min(xs), min(ys), min(zs)), (max(xs), max(ys), max(zs))


def _wall_with_opening(ob: ObjBuilder, axis: str, fixed_c: float, thick: float,
                       s0: float, s1: float, h_total: float,
                       openings: list[tuple[float, float, float]], u_tile=4.0):
    """Build a solid wall along X or Y with clean framed doorway openings [(o0, o1, o_h)]."""
    openings = sorted(openings)
    cur = s0
    def emit_seg(a, b, za, zb):
        if b - a < 0.05 or zb - za < 0.05:
            return
        if axis == "x":  # runs along X at y=fixed_c
            ob.box(a, fixed_c - thick * 0.5, za, b, fixed_c + thick * 0.5, zb, u_tile=u_tile, v_tile=h_total)
        else:            # runs along Y at x=fixed_c
            ob.box(fixed_c - thick * 0.5, a, za, fixed_c + thick * 0.5, b, zb, u_tile=u_tile, v_tile=h_total)

    for o0, o1, oh in openings:
        emit_seg(cur, o0, 0.0, h_total)
        emit_seg(o0, o1, oh, h_total)  # header lintel above doorway!
        cur = o1
    emit_seg(cur, s1, 0.0, h_total)


def generate_all_meshes(out_dir: str) -> dict:
    """Generates ALL Casino architectural visual OBJs, 3D game prop OBJs, and solid box
    collision specs. Returns manifest dict mapping model_name -> metadata."""
    os.makedirs(out_dir, exist_ok=True)
    visuals: dict[str, dict] = {}
    collisions: dict[str, tuple[tuple[float, float, float], tuple[float, float, float]]] = {}

    def save_vis(name: str, ob: ObjBuilder, tex_key: str, lod_dist: float = 180.0):
        p = os.path.join(out_dir, f"{name}.obj")
        lo, hi = ob.write(p)
        visuals[name] = {"obj": p, "tex": tex_key, "lo": lo, "hi": hi, "lod_dist": lod_dist}

    # =========================================================================
    # A. ENCLOSED MULTI-ROOM ARCHITECTURAL SHELL (anchored at u=27, y=-3.5 (v=+3.5))
    #    Let's keep ALL architecture meshes centered cleanly at LOCAL ORIGIN (0, 0, 0)
    #    representing world `(u=0, v=0, z=1.94m)` so spawning every piece at the EXACT
    #    same world anchor `(OX, OY, OZ)` aligns them to 0.000mm tolerance!!
    #    Recall: X = +u, Y = -v, Z = z_world - 1.94!
    #
    #    Full Enclosed Footprint inside nm_38_casino:
    #      u in [0.40, 53.50]   (X: +0.40 .. +53.50)  -> 53.1m LONG!
    #      v in [-11.00, +19.50] (Y: -19.50 .. +11.00) -> 30.5m WIDE!
    #      Height H = 6.80m (Z: 0.00 .. +6.80 -> world Z 1.94..8.74, safely below 14m roof!)
    #
    #    Doorway portals matching Rockstar's real exterior West doors:
    #      Portal 1 (↓ CASINO ↓ real purple double doors): u=0.40, v=[+3.08..+4.98] -> Y=[-4.98..-3.08], Z=[0..2.22]
    #      Portal 2 (Grand West Archway right beside it):  u=2.15, v=[-2.70..+2.10] -> Y=[-2.10..+2.70], Z=[0..2.85]
    # =========================================================================
    H = 6.80
    H_LOW = 4.60

    # 1. Floor: Grand Entry Foyer (u=0.35..11.5, v=-3.5..+11.5 -> Y=-11.5..+3.5)
    ob = ObjBuilder()
    ob.box(0.35, -11.50, -0.18, 11.50, 3.50, 0.0, u_tile=5.5, v_tile=5.5, skip_faces=("bottom",))
    save_vis("vf_cas_arch_floor_foyer", ob, "vf_cas_tex_marble_foyer", 220.0)

    # 2. Floor: Main Gaming Hall + Cocktail Bar + 8-Ball Pool Parlor (u=11.5..39.5, v=-11.0..+12.0 -> Y=-12.0..+11.0)
    ob = ObjBuilder()
    ob.box(11.50, -12.00, -0.18, 39.50, 11.00, 0.0, u_tile=4.0, v_tile=4.0, skip_faces=("bottom",))
    save_vis("vf_cas_arch_floor_main", ob, "vf_cas_tex_carpet_main", 220.0)

    # 3. Floor: Sovereign Billionaires' VIP Salon (u=39.5..53.5, v=-11.0..+12.0 -> Y=-12.0..+11.0)
    ob = ObjBuilder()
    ob.box(39.50, -12.00, -0.18, 53.50, 11.00, 0.0, u_tile=4.0, v_tile=4.0, skip_faces=("bottom",))
    save_vis("vf_cas_arch_floor_vip", ob, "vf_cas_tex_carpet_vip", 220.0)

    # 4. Floor: Cashier Cage (u=2.2..11.5, Y=+3.5..+11.0) + South Back-of-House Security Ops & Manager Office (u=2.2..26.6, Y=-19.5..-12.0)
    #    (Honors EX-12: unintegrated Vault Chamber cleanly removed; Back-of-House seals solidly at u=26.50!)
    ob = ObjBuilder()
    ob.box(2.20, 3.50, -0.18, 11.50, 11.00, 0.0, u_tile=4.0, v_tile=4.0, skip_faces=("bottom",))
    ob.box(2.20, -19.50, -0.18, 26.60, -11.50, 0.0, u_tile=4.0, v_tile=4.0, skip_faces=("bottom",))
    save_vis("vf_cas_arch_floor_vault", ob, "vf_cas_tex_vault_steel", 220.0)

    # 5. Main Luxury Perimeter & Interior Partition Walls + Grand Columns (Fluted Walnut + Cream Plaster + Brass)
    ob = ObjBuilder()
    # West Front Wall around Portal 1 (↓ CASINO ↓ at u=0.45, Y=-4.98..-3.08) & connecting back to Portal 2 (u=2.25, Y=-2.10..+2.70)
    # South half of West wall at u=0.45 (Y=-11.5..-2.6) with ↓ CASINO ↓ doorway open at Y=[-4.98, -3.08], h=2.22
    _wall_with_opening(ob, "y", 0.55, 0.28, -11.50, -2.55, H, [(-4.98, -3.08, 2.22)], u_tile=4.0)
    # Short return wall connecting u=0.45 to u=2.25 at Y=-2.55 (right beside the purple pillar!)
    ob.box(0.45, -2.75, 0.0, 2.35, -2.45, H, u_tile=3.0, v_tile=H)
    # North half of West wall at u=2.25 (Y=-2.55..+11.00) with Grand Portal 2 open at Y=[-2.10, +2.65], h=2.90
    _wall_with_opening(ob, "y", 2.25, 0.32, -2.55, 11.00, H, [(-2.10, 2.65, 2.90)], u_tile=4.0)
    # Seal North-West entrance jamb cleanly (X=-0.30..2.35 at Y=+2.68) so zero exterior sky peeks beside Portal 2!
    ob.box(-0.30, 2.58, 0.0, 2.38, 2.90, H, u_tile=3.0, v_tile=H)
    # West wall of South Back-of-House wing (u=2.25, Y=-19.50..-11.50) — solid!
    ob.box(2.10, -19.50, 0.0, 2.40, -11.35, H, u_tile=4.0, v_tile=H)
    # North outer wall (Y=+11.00, u=2.25..39.50) — solid luxury wall behind Bar & Pool Parlor!
    ob.box(2.25, 10.85, 0.0, 39.50, 11.20, H, u_tile=4.5, v_tile=H)
    # South divider wall separating Main Hall from Back-of-House Security/Office Wing (Y=-11.85, u=2.25..39.50)
    # Two Staff Security Doorways framed flush at 2.22m height for real GTA VI 2.20m swinging double doors (u=6..8, u=20..22)!
    _wall_with_opening(ob, "x", -11.85, 0.34, 2.25, 39.50, H, [(6.0, 8.0, 2.22), (20.0, 22.0, 2.22)], u_tile=4.5)
    # Grand Archway Divider between Entry Foyer and Main Gaming Floor (u=11.50, Y=-11.85..+11.00)
    # Wide grand central portal (Y=-7.0..+2.8, h=4.80) + North passage to Cocktail Bar (Y=+5.0..+8.5, h=3.60)
    _wall_with_opening(ob, "y", 11.50, 0.42, -11.85, 11.00, H, [(-7.0, 2.8, 4.80), (5.0, 8.5, 3.60)], u_tile=4.0)
    # Grand Fluted Architectural Columns lining Main Gaming Hall (North & South colonnade)
    for col_u in (16.5, 24.0, 31.5, 38.5):
        for col_y in (-9.6, 4.2):
            ob.box(col_u - 0.38, col_y - 0.38, 0.0, col_u + 0.38, col_y + 0.38, H, u_tile=2.0, v_tile=H)
            # Column plinth & capital
            ob.box(col_u - 0.50, col_y - 0.50, 0.0, col_u + 0.50, col_y + 0.50, 0.45, u_tile=2.0, v_tile=2.0)
            ob.box(col_u - 0.50, col_y - 0.50, H - 0.45, col_u + 0.50, col_y + 0.50, H, u_tile=2.0, v_tile=2.0)
    # Grand Entry Foyer Columns
    for col_y in (-7.2, 3.0):
        ob.box(6.2 - 0.35, col_y - 0.35, 0.0, 6.2 + 0.35, col_y + 0.35, H, u_tile=2.0, v_tile=H)
    # Full-span solid East, North-VIP & South-VIP light-tight architectural backing walls inside `vf_cas_arch_walls_main`:
    # placed 15cm OUTSIDE `vf_cas_arch_walls_vip` (zero Z-fighting inside VIP!) so viewing East from the Entry Foyer
    # ALWAYS has 100% solid architectural enclosure with ZERO exterior night-sky/horizon slit past the colonnade!
    ob.box(53.68, -12.35, 0.0, 54.02, 11.40, H, u_tile=4.5, v_tile=H)
    ob.box(39.40, 11.12, 0.0, 54.02, 11.40, H, u_tile=4.5, v_tile=H)
    ob.box(39.40, -12.35, 0.0, 54.02, -12.08, H, u_tile=4.5, v_tile=H)
    save_vis("vf_cas_arch_walls_main", ob, "vf_cas_tex_wall_luxury", 260.0)

    # 6. VIP Sovereign Billionaires' Salon Walls & Grand Gold Archway (u=39.50..53.50, Y=-12.0..+11.0)
    ob = ObjBuilder()
    # West VIP Salon Divider with Grand Velvet-Roped Double Archway (Y=-5.5..+0.5, h=4.50)
    _wall_with_opening(ob, "y", 39.50, 0.46, -12.00, 11.00, H, [(-5.5, 0.5, 4.50)], u_tile=4.0)
    # East outer wall (u=53.50, Y=-12.0..+11.0) — solid nero-marquina gold wall!
    ob.box(53.30, -12.00, 0.0, 53.64, 11.00, H, u_tile=4.5, v_tile=H)
    # North outer VIP wall (Y=+11.00, u=39.50..53.50)
    ob.box(39.50, 10.80, 0.0, 53.50, 11.08, H, u_tile=4.5, v_tile=H)
    # South VIP wall (Y=-12.00, u=39.50..53.50)
    ob.box(39.50, -12.04, 0.0, 53.50, -11.78, H, u_tile=4.5, v_tile=H)
    # 4 Sovereign Gold Corner Pillars inside VIP Salon
    for px in (42.5, 51.0):
        for py in (-9.0, 7.5):
            ob.box(px - 0.42, py - 0.42, 0.0, px + 0.42, py + 0.42, H, u_tile=2.0, v_tile=H)
    save_vis("vf_cas_arch_walls_vip", ob, "vf_cas_tex_wall_vip", 260.0)

    # 7. Armored Cashier Cage + Back-of-House Security Ops (Room 6A) + Manager Executive Office (Room 6B)
    #    (Honors EX-12: Room 6B seals solidly at u=26.50 with zero unintegrated Vault Chamber!)
    ob = ObjBuilder()
    # Cashier Cage Front Counter Wall (Y=+3.50, u=2.3..11.5): solid counter bottom (0..1.12m), open service window (1.12..2.55m),
    # upper bulkhead (2.55..H), plus framed 1.60m x 2.22m Staff Security Doorway at u=9.20..10.80!
    ob.box(2.30, 3.35, 0.0, 9.20, 3.68, 1.12, u_tile=3.0, v_tile=2.0)   # teller counter
    ob.box(2.30, 3.35, 2.55, 9.20, 3.68, H, u_tile=3.0, v_tile=4.0)     # upper bulkhead over service window
    ob.box(9.20, 3.35, 2.22, 11.50, 3.68, H, u_tile=3.0, v_tile=4.0)    # tight 2.22m lintel above staff security door
    ob.box(10.80, 3.35, 0.0, 11.50, 3.68, 2.22, u_tile=1.5, v_tile=2.2) # solid east jamb beside staff door
    # Vertical steel security bars across Cashier Window (u=3.0..8.8, z=1.12..2.55)
    for bu in (3.2, 4.2, 5.2, 6.2, 7.2, 8.2):
        ob.box(bu - 0.04, 3.48, 1.12, bu + 0.04, 3.56, 2.55, u_tile=1.0, v_tile=2.0)
    # South Perimeter Armored Wall (Y=-19.50, u=2.2..26.6)
    ob.box(2.20, -19.70, 0.0, 26.65, -19.35, H_LOW, u_tile=4.5, v_tile=H_LOW)
    # Internal Partition 1: Security Ops Room (u=2.3..15.0) <-> Manager's Office (u=15.0..26.5) with 2.00m x 2.22m security doorway at Y=-14.90..-12.90
    _wall_with_opening(ob, "y", 15.00, 0.30, -19.50, -11.85, H_LOW, [(-14.90, -12.90, 2.22)], u_tile=4.0)
    # Solid Armored East Back Wall of Manager's Executive Office (u=26.50, Y=-19.50..-11.85) — ZERO doorway!
    ob.box(26.32, -19.55, 0.0, 26.68, -11.85, H_LOW, u_tile=4.0, v_tile=H_LOW)
    save_vis("vf_cas_arch_walls_vault", ob, "vf_cas_tex_vault_steel", 220.0)

    # 8. Light-Tight Gilded Coffered Ceiling spanning the ENTIRE Enclosed Casino (overlaps walls by 8cm, ALL 6 solid faces!)
    ob = ObjBuilder()
    ob.box(0.00, -12.15, H - 0.08, 54.00, 11.50, H + 0.55, u_tile=5.5, v_tile=5.5)
    # Lower solid ceiling over Back-of-House wing (Room 6A Security Ops + Room 6B Manager Office, u=2.00..26.80)
    ob.box(2.00, -19.75, H_LOW - 0.06, 26.80, -11.70, H_LOW + 0.35, u_tile=4.5, v_tile=4.5)
    save_vis("vf_cas_arch_ceiling", ob, "vf_cas_tex_ceiling_gold", 220.0)

    # 9. Luxury Built-In Casino Cocktail Bar Counter & Backlit Bottle Shelving (u=13.5..24.5, Y=+6.2..+10.5)
    ob = ObjBuilder()
    # Front bar counter (u=14.0..24.0, Y=+6.2..+7.0, z=0..1.12) + overhanging bar top
    ob.box(14.0, 6.25, 0.0, 24.0, 6.95, 1.06, u_tile=3.0, v_tile=2.0)
    ob.box(13.85, 6.10, 1.06, 24.15, 7.05, 1.14, u_tile=3.0, v_tile=2.0)
    # Side bar returns
    ob.box(14.0, 6.95, 0.0, 14.65, 9.20, 1.06, u_tile=2.0, v_tile=2.0)
    ob.box(23.35, 6.95, 0.0, 24.0, 9.20, 1.06, u_tile=2.0, v_tile=2.0)
    # Back-bar tiered liquor display credenza against North wall (Y=+9.8..+10.8)
    ob.box(14.2, 9.85, 0.0, 23.8, 10.75, 1.02, u_tile=3.0, v_tile=2.0)
    for sz in (1.55, 2.15, 2.75):
        ob.box(14.4, 10.25, sz, 23.6, 10.78, sz + 0.08, u_tile=3.0, v_tile=1.0)
    # VIP Salon Private Mini-Bar + side returns & back-bar credenza (u=41.5..47.5, Y=+7.9..+10.8)
    ob.box(41.5, 7.90, 0.0, 47.5, 8.60, 1.12, u_tile=3.0, v_tile=2.0)
    ob.box(41.5, 8.60, 0.0, 42.1, 10.10, 1.06, u_tile=2.0, v_tile=2.0)
    ob.box(46.9, 8.60, 0.0, 47.5, 10.10, 1.06, u_tile=2.0, v_tile=2.0)
    ob.box(41.7, 10.10, 0.0, 47.3, 10.80, 1.02, u_tile=3.0, v_tile=2.0)
    save_vis("vf_cas_arch_bar_back", ob, "vf_cas_tex_wall_luxury", 180.0)

    # 10. Solid Box Collision Slabs — EVERY slab centered at its own (0,0,0) origin with compact
    #     dimensions (max <= 18m) so phBoundBox & DX12 BLAS stay 100% within stock RAGE9 tolerances!
    #     Format: name -> (center_xyz, half_extents_xyz)
    def add_col_box(cname: str, lo, hi):
        cx = 0.5 * (lo[0] + hi[0]); cy = 0.5 * (lo[1] + hi[1]); cz = 0.5 * (lo[2] + hi[2])
        hx = max(0.08, 0.5 * (hi[0] - lo[0]))
        hy = max(0.08, 0.5 * (hi[1] - lo[1]))
        hz = max(0.08, 0.5 * (hi[2] - lo[2]))
        collisions[cname] = ((cx, cy, cz), (hx, hy, hz))

    # 5 Compact Floor Slabs covering the entire enclosed footprint cleanly at z=0.00!
    add_col_box("vf_cas_col_floor_foyer",  (0.30,  -11.60, -0.35), (11.60,  11.10, 0.00))
    add_col_box("vf_cas_col_floor_main1",  (11.40, -12.00, -0.35), (25.60,  11.10, 0.00))
    add_col_box("vf_cas_col_floor_main2",  (25.40, -12.00, -0.35), (39.60,  11.10, 0.00))
    add_col_box("vf_cas_col_floor_vip",    (39.40, -12.00, -0.35), (53.70,  11.10, 0.00))
    add_col_box("vf_cas_col_floor_boh1",   (2.10,  -19.60, -0.35), (26.75, -11.50, 0.00))
    # Perimeter & Interior Partition Walls (compact <= 28m segments, ZERO doorway blocks, ZERO walk-throughs!)
    add_col_box("vf_cas_col_wall_n1",      (2.10,   10.80,  0.00), (28.00,  11.30, H))
    add_col_box("vf_cas_col_wall_n2",      (27.80,  10.80,  0.00), (53.70,  11.30, H))
    add_col_box("vf_cas_col_wall_s1",      (2.10,  -19.80,  0.00), (26.75, -19.30, H_LOW))
    add_col_box("vf_cas_col_wall_e",       (53.25, -12.15,  0.00), (53.80,  11.20, H))
    # West wall segments leaving BOTH doorways (Portal 1: Y=-4.98..-3.08, Portal 2: Y=-2.10..+2.65) wide open!
    add_col_box("vf_cas_col_wall_w_s",     (0.35,  -11.60,  0.00), (0.75,   -5.05, H))
    add_col_box("vf_cas_col_wall_w_ret",   (0.42,   -2.80,  0.00), (2.38,   -2.40, H))
    add_col_box("vf_cas_col_wall_w_nw",    (-0.30,   2.58,  0.00), (2.38,    2.92, H))
    add_col_box("vf_cas_col_wall_w_n",     (2.05,    2.75,  0.00), (2.45,   11.20, H))
    add_col_box("vf_cas_col_wall_w_boh",   (2.05,  -19.60,  0.00), (2.45,  -11.40, H))
    # Entry Foyer <-> Main Gaming Hall divider (u=11.50) leaving BOTH grand portals (Y=-7.0..+2.8, Y=+5.0..+8.5) open!
    add_col_box("vf_cas_col_foyer_s",      (11.25, -11.90,  0.00), (11.75,  -7.05, H))
    add_col_box("vf_cas_col_foyer_m",      (11.25,   2.85,  0.00), (11.75,   4.95, H))
    add_col_box("vf_cas_col_foyer_n",      (11.25,   8.55,  0.00), (11.75,  11.10, H))
    # VIP Salon divider leaving grand archway (Y=-5.5..+0.5) wide open!
    add_col_box("vf_cas_col_vip_n",        (39.25,   0.60,  0.00), (39.75,  11.10, H))
    add_col_box("vf_cas_col_vip_s",        (39.25, -12.00,  0.00), (39.75,  -5.60, H))
    # Back-of-House south divider leaving staff doors (u=6..8, u=20..22) wide open!
    add_col_box("vf_cas_col_boh_w",        (2.20,  -12.05,  0.00), (5.90,  -11.65, H))
    add_col_box("vf_cas_col_boh_m",        (8.10,  -12.05,  0.00), (19.90, -11.65, H))
    add_col_box("vf_cas_col_boh_e",        (22.10, -12.05,  0.00), (53.60, -11.65, H))
    # Back-of-House internal partition 1 (Security Ops <-> Manager Office at u=15.00, doorway Y=-14.90..-12.90)
    add_col_box("vf_cas_col_boh_p1_s",     (14.80, -19.55,  0.00), (15.20, -14.95, H_LOW))
    add_col_box("vf_cas_col_boh_p1_n",     (14.80, -12.85,  0.00), (15.20, -11.80, H_LOW))
    # Solid Armored East Back Wall of Manager's Office (u=26.50, seals Room 6B cleanly per EX-12!)
    add_col_box("vf_cas_col_boh_east",     (26.25, -19.60,  0.00), (26.75, -11.80, H_LOW))
    # Cashier Cage counter + east door jamb, Main Bar counter + side returns + back-bar credenza, & VIP Mini-Bar + back credenza!
    add_col_box("vf_cas_col_cage",         (2.30,    3.32,  0.00), (9.20,    3.72, 2.55))
    add_col_box("vf_cas_col_cage_jamb",    (10.80,   3.32,  0.00), (11.50,   3.72, 2.55))
    add_col_box("vf_cas_col_bar",          (13.90,   6.15,  0.00), (24.10,   7.05, 1.14))
    add_col_box("vf_cas_col_bar_ret_w",    (13.95,   6.95,  0.00), (14.70,   9.25, 1.08))
    add_col_box("vf_cas_col_bar_ret_e",    (23.30,   6.95,  0.00), (24.05,   9.25, 1.08))
    add_col_box("vf_cas_col_bar_back",     (14.15,   9.80,  0.00), (23.85,  10.82, 2.85))
    add_col_box("vf_cas_col_vip_bar",      (41.45,   7.85,  0.00), (47.55,   8.65, 1.14))
    add_col_box("vf_cas_col_vip_bar_back", (41.55,  10.05,  0.00), (47.45,  10.85, 1.12))
    # Reusable centered column, table & slot machine collision boxes (placed at each prop's pos/heading!)
    add_col_box("vf_cas_col_pillar",       (-0.44,  -0.44,  0.00), (0.44,    0.44, H))
    add_col_box("vf_cas_col_tbl_poker",    (-1.30,  -0.72,  0.00), (1.30,    0.72, 0.84))
    add_col_box("vf_cas_col_tbl_poker_vip",(-1.55,  -0.88,  0.00), (1.55,    0.88, 0.84))
    add_col_box("vf_cas_col_tbl_game",     (-1.10,  -0.60,  0.00), (1.10,    0.60, 0.84))
    add_col_box("vf_cas_col_slot",         (-0.40,  -0.35,  0.00), (0.40,    0.35, 1.92))
    add_col_box("vf_cas_col_slot_5reel",   (-0.48,  -0.35,  0.00), (0.48,    0.35, 1.92))

    # =========================================================================
    # B. BESPOKE 3D CASINO GAMING TABLES & MOVING 3D INTERACTIVE PROPS
    # =========================================================================

    # 11 & 12. 3D Oval Poker Table (Main Floor & Oversized Sovereign Billionaires' Table)
    for is_vip in (False, True):
        ob = ObjBuilder()
        rx, ry, h_top = (1.55, 0.88, 0.80) if is_vip else (1.30, 0.72, 0.80)
        # Dual mahogany pedestal columns + footplate
        ob.box(-rx * 0.55, -0.30, 0.0, rx * 0.55, 0.30, 0.08, uv_rect=(0.05, 0.90, 0.95, 0.98))
        ob.cylinder(-rx * 0.40, 0.0, 0.08, h_top - 0.10, 0.16, 0.22, segs=14,
                    top_uv=(0.05, 0.90, 0.95, 0.98), side_uv=(0.05, 0.89, 0.95, 0.99))
        ob.cylinder(rx * 0.40, 0.0, 0.08, h_top - 0.10, 0.16, 0.22, segs=14,
                    top_uv=(0.05, 0.90, 0.95, 0.98), side_uv=(0.05, 0.89, 0.95, 0.99))
        # Outer padded leather bumper rail (elliptical ring slightly higher than felt!)
        ob.cylinder(0.0, 0.0, h_top - 0.10, h_top + 0.045, rx, ry, segs=32,
                    top_uv=(0.05, 0.74, 0.95, 0.86), side_uv=(0.05, 0.73, 0.95, 0.87))
        # Inner recessed felt playing surface (z = h_top + 0.048 so felt sits crisp & flush inside rail!)
        # Actually put felt flat quad/oval at z = h_top + 0.049 (inner rx-0.14, ry-0.14)
        ob.cylinder(0.0, 0.0, h_top - 0.02, h_top + 0.050, rx - 0.13, ry - 0.13, segs=32,
                    top_uv=(0.02, 0.02, 0.98, 0.69), side_uv=(0.05, 0.74, 0.95, 0.86), cap_bot=False)
        # Dealer chip tray recessed box at back edge (+Y)
        ob.box(-0.24, ry - 0.24, h_top + 0.045, 0.24, ry - 0.12, h_top + 0.085, uv_rect=(0.1, 0.90, 0.9, 0.97))
        name = "vf_cas_tbl_poker_vip" if is_vip else "vf_cas_tbl_poker"
        tex = "vf_cas_tex_felt_poker_vip" if is_vip else "vf_cas_tex_felt_poker"
        save_vis(name, ob, tex, 140.0)

    # 13. 3D Blackjack Table (uses Q1 of vf_cas_tex_felt_tables)
    ob = ObjBuilder()
    ob.box(-0.70, -0.35, 0.0, 0.70, 0.35, 0.07, uv_rect=(0.05, 0.46, 0.45, 0.495))
    ob.cylinder(-0.45, 0.0, 0.07, 0.72, 0.12, 0.12, segs=12, side_uv=(0.05, 0.46, 0.45, 0.495))
    ob.cylinder(0.45, 0.0, 0.07, 0.72, 0.12, 0.12, segs=12, side_uv=(0.05, 0.46, 0.45, 0.495))
    # Rail + crisp printed Blackjack top felt (2.1m x 1.2m)
    ob.box(-1.05, -0.60, 0.72, 1.05, 0.60, 0.82, uv_rect=(0.02, 0.46, 0.48, 0.498))
    ob.box(-0.96, -0.52, 0.818, 0.96, 0.52, 0.826, uv_rect=(0.01, 0.01, 0.49, 0.45), skip_faces=("bottom",))
    # Card shoe & chip rack on dealer side
    ob.box(0.55, 0.30, 0.825, 0.78, 0.46, 0.92, uv_rect=(0.05, 0.46, 0.45, 0.495))
    ob.box(-0.26, 0.32, 0.825, 0.26, 0.48, 0.875, uv_rect=(0.05, 0.46, 0.45, 0.495))
    save_vis("vf_cas_tbl_blackjack", ob, "vf_cas_tex_felt_tables", 140.0)

    # 14. 3D Roulette Table (uses Q2 of vf_cas_tex_felt_tables) with mahogany wheel well at X = -0.88!
    ob = ObjBuilder()
    ob.box(-1.05, -0.40, 0.0, 1.05, 0.40, 0.07, uv_rect=(0.55, 0.46, 0.95, 0.495))
    for px in (-0.80, 0.80):
        ob.cylinder(px, 0.0, 0.07, 0.72, 0.14, 0.24, segs=14, side_uv=(0.55, 0.46, 0.95, 0.495))
    # Mahogany table frame
    ob.box(-1.32, -0.62, 0.72, 1.32, 0.62, 0.82, uv_rect=(0.52, 0.46, 0.98, 0.498))
    # Printed Roulette betting felt on East half (X = -0.35 .. +1.22)
    ob.box(-0.35, -0.52, 0.818, 1.22, 0.52, 0.826, uv_rect=(0.51, 0.01, 0.99, 0.45), skip_faces=("bottom",))
    # Mahogany outer roulette bowl rim at X = -0.84, Y = 0.0 (rotor sits inside at z = 0.84!)
    ob.cylinder(-0.84, 0.0, 0.81, 0.93, 0.42, 0.42, segs=28,
                top_uv=(0.55, 0.46, 0.95, 0.495), side_uv=(0.55, 0.46, 0.95, 0.495))
    save_vis("vf_cas_tbl_roulette", ob, "vf_cas_tex_felt_tables", 140.0)

    # 14b. 3D American Roulette Table (split 0 & 00 felt from vf_cas_tex_roulette_us Q2!)
    ob = ObjBuilder()
    ob.box(-1.05, -0.40, 0.0, 1.05, 0.40, 0.07, uv_rect=(0.55, 0.46, 0.95, 0.495))
    for px in (-0.80, 0.80):
        ob.cylinder(px, 0.0, 0.07, 0.72, 0.14, 0.24, segs=14, side_uv=(0.55, 0.46, 0.95, 0.495))
    ob.box(-1.32, -0.62, 0.72, 1.32, 0.62, 0.82, uv_rect=(0.52, 0.46, 0.98, 0.498))
    ob.box(-0.35, -0.52, 0.818, 1.22, 0.52, 0.826, uv_rect=(0.51, 0.01, 0.99, 0.45), skip_faces=("bottom",))
    ob.cylinder(-0.84, 0.0, 0.81, 0.93, 0.42, 0.42, segs=28,
                top_uv=(0.55, 0.46, 0.95, 0.495), side_uv=(0.55, 0.46, 0.95, 0.495))
    save_vis("vf_cas_tbl_roulette_us", ob, "vf_cas_tex_roulette_us", 140.0)

    # 15. Separate Physical Spinning 3D European Roulette Wheel Rotor (37 pockets!)
    ob = ObjBuilder()
    ob.cylinder(0.0, 0.0, 0.0, 0.055, 0.36, 0.36, segs=37,
                top_uv=(0.02, 0.02, 0.48, 0.48), side_uv=(0.02, 0.02, 0.48, 0.05))
    ob.cylinder(0.0, 0.0, 0.055, 0.14, 0.05, 0.05, segs=12,
                top_uv=(0.23, 0.23, 0.27, 0.27), side_uv=(0.22, 0.22, 0.28, 0.28))
    save_vis("vf_cas_roulette_rotor", ob, "vf_cas_tex_wheel_slot_chips", 120.0)

    # 15b. Separate Physical Spinning 3D American Roulette Wheel Rotor (38 pockets: 0 & 00!)
    ob = ObjBuilder()
    ob.cylinder(0.0, 0.0, 0.0, 0.055, 0.36, 0.36, segs=38,
                top_uv=(0.02, 0.02, 0.48, 0.48), side_uv=(0.02, 0.02, 0.48, 0.05))
    ob.cylinder(0.0, 0.0, 0.055, 0.14, 0.05, 0.05, segs=12,
                top_uv=(0.23, 0.23, 0.27, 0.27), side_uv=(0.22, 0.22, 0.28, 0.28))
    save_vis("vf_cas_roulette_rotor_us", ob, "vf_cas_tex_roulette_us", 120.0)

    # 16. Separate Physical Orbiting 3D Ivory Roulette Ball (uses pearl ivory swatch x=848..932, y=860..1024)
    ob = ObjBuilder()
    r_b = 0.014
    ob.cylinder(0.0, 0.0, -r_b, r_b, r_b, r_b, segs=10,
                top_uv=(0.835, 0.855, 0.905, 0.985), side_uv=(0.835, 0.855, 0.905, 0.985))
    save_vis("vf_cas_roulette_ball", ob, "vf_cas_tex_wheel_slot_chips", 80.0)

    # 16b. Physical 3D Craps ON/OFF Point Puck (Top +Z = White ON, Bottom -Z = Black OFF — flip pitch pi!)
    ob = ObjBuilder()
    pr, ph = 0.046, 0.016
    on_uv = (520 / 1024.0, 866 / 1024.0, 672 / 1024.0, 1018 / 1024.0)
    off_uv = (688 / 1024.0, 866 / 1024.0, 840 / 1024.0, 1018 / 1024.0)
    ob.cylinder(0.0, 0.0, -ph * 0.5, ph * 0.5, pr, pr, segs=20,
                top_uv=on_uv, side_uv=(0.85, 0.87, 0.97, 0.97), cap_top=True, cap_bot=False)
    # Bottom face (-Z) mapped to OFF black disc
    tuc = 0.5 * (off_uv[0] + off_uv[2]); tvc = 0.5 * (off_uv[1] + off_uv[3])
    tur = 0.5 * (off_uv[2] - off_uv[0]); tvr = 0.5 * (off_uv[3] - off_uv[1])
    for i in range(20):
        a0 = 2.0 * math.pi * i / 20
        a1 = 2.0 * math.pi * (i + 1) / 20
        c0, s0 = math.cos(a0), math.sin(a0)
        c1, s1 = math.cos(a1), math.sin(a1)
        ob.tris.append((
            (0.0, 0.0, -ph * 0.5), (pr * c1, pr * s1, -ph * 0.5), (pr * c0, pr * s0, -ph * 0.5), (0, 0, -1),
            (tuc, tvc), (tuc + c1 * tur, tvc - s1 * tvr), (tuc + c0 * tur, tvc - s0 * tvr)
        ))
    save_vis("vf_cas_craps_puck", ob, "vf_cas_tex_wheel_slot_chips", 80.0)

    # 17. 3D Walled Craps Table (uses Q3 of vf_cas_tex_felt_tables)
    ob = ObjBuilder()
    ob.box(-1.10, -0.42, 0.0, 1.10, 0.42, 0.08, uv_rect=(0.05, 0.96, 0.45, 0.995))
    for px in (-0.82, 0.82):
        ob.cylinder(px, 0.0, 0.08, 0.74, 0.16, 0.26, segs=14, side_uv=(0.05, 0.96, 0.45, 0.995))
    # Lower deck + recessed Craps felt (z = 0.78) + deep mahogany bouncing walls (z = 0.78..0.96)!
    ob.box(-1.38, -0.66, 0.72, 1.38, 0.66, 0.79, uv_rect=(0.05, 0.96, 0.45, 0.995))
    ob.box(-1.26, -0.54, 0.79, 1.26, 0.54, 0.80, uv_rect=(0.01, 0.51, 0.49, 0.94), skip_faces=("bottom",))
    # 4 perimeter bouncing rail walls
    ob.box(-1.38, -0.66, 0.79, 1.38, -0.54, 0.96, uv_rect=(0.05, 0.96, 0.45, 0.995))
    ob.box(-1.38, 0.54, 0.79, 1.38, 0.66, 0.96, uv_rect=(0.05, 0.96, 0.45, 0.995))
    ob.box(-1.38, -0.54, 0.79, -1.26, 0.54, 0.96, uv_rect=(0.05, 0.96, 0.45, 0.995))
    ob.box(1.26, -0.54, 0.79, 1.38, 0.54, 0.96, uv_rect=(0.05, 0.96, 0.45, 0.995))
    save_vis("vf_cas_tbl_craps", ob, "vf_cas_tex_felt_tables", 140.0)

    # 18. Physical 3D Ruby Casino Die (exact opposing faces: 1 top/+Z, 6 bot/-Z, 2 +Y, 5 -Y, 3 +X, 4 -X!)
    ob = ObjBuilder()
    d = 0.016  # 3.2cm crisp visible casino die
    def die_uv(fnum: int):
        c = (fnum - 1) % 3
        r = (fnum - 1) // 3
        return ((518 + c * 168) / 1024.0, (518 + r * 168) / 1024.0,
                (518 + c * 168 + 160) / 1024.0, (518 + r * 168 + 160) / 1024.0)
    # Emit each of 6 faces with exact pip value UV!
    faces_die = [
        (1, ((-d,-d, d),( d,-d, d),( d, d, d),(-d, d, d)), (0,0,1)),
        (6, ((-d, d,-d),( d, d,-d),( d,-d,-d),(-d,-d,-d)), (0,0,-1)),
        (3, (( d,-d,-d),( d, d,-d),( d, d, d),( d,-d, d)), (1,0,0)),
        (4, ((-d, d,-d),(-d,-d,-d),(-d,-d, d),(-d, d, d)), (-1,0,0)),
        (2, (( d, d,-d),(-d, d,-d),(-d, d, d),( d, d, d)), (0,1,0)),
        (5, ((-d,-d,-d),( d,-d,-d),( d,-d, d),(-d,-d, d)), (0,-1,0)),
    ]
    for fnum, (p0, p1, p2, p3), n in faces_die:
        u0, v0, u1, v1 = die_uv(fnum)
        ob.quad(p0, p1, p2, p3, n, (u0, v1), (u1, v1), (u1, v0), (u0, v0))
    save_vis("vf_cas_die", ob, "vf_cas_tex_wheel_slot_chips", 80.0)

    # 19. 3D Punto Banco Baccarat Table (uses Q4 of vf_cas_tex_felt_tables)
    ob = ObjBuilder()
    ob.box(-0.90, -0.38, 0.0, 0.90, 0.38, 0.07, uv_rect=(0.55, 0.96, 0.95, 0.995))
    ob.cylinder(-0.55, 0.0, 0.07, 0.72, 0.14, 0.22, segs=14, side_uv=(0.55, 0.96, 0.95, 0.995))
    ob.cylinder(0.55, 0.0, 0.07, 0.72, 0.14, 0.22, segs=14, side_uv=(0.55, 0.96, 0.95, 0.995))
    ob.cylinder(0.0, 0.0, 0.72, 0.83, 1.22, 0.68, segs=28,
                top_uv=(0.55, 0.96, 0.95, 0.995), side_uv=(0.55, 0.96, 0.95, 0.995))
    ob.cylinder(0.0, 0.0, 0.78, 0.836, 1.10, 0.56, segs=28,
                top_uv=(0.51, 0.51, 0.99, 0.94), side_uv=(0.55, 0.96, 0.95, 0.995), cap_bot=False)
    save_vis("vf_cas_tbl_baccarat", ob, "vf_cas_tex_felt_tables", 140.0)

    # 20. 3D Luxury Illuminated Slot Machine Cabinet (with recessed open reel bay at z=1.02..1.38!)
    # Front of cabinet faces -Y (player stands at Y = -0.8m looking +Y!)
    ob = ObjBuilder()
    # Lower pedestal / belly glass (z=0.0..0.82)
    ob.box(-0.36, -0.32, 0.0, 0.36, 0.32, 0.82, uv_rect=(0.51, 0.35, 0.74, 0.49))
    # Angled control button deck sticking slightly toward -Y (z=0.82..0.94)
    ob.box(-0.37, -0.44, 0.82, 0.37, 0.32, 0.94, uv_rect=(0.51, 0.16, 0.74, 0.33))
    # Back cabinet body behind the 3 physical spinning reels (Y=+0.05..+0.32, z=0.94..1.42)
    ob.box(-0.36, 0.05, 0.94, 0.36, 0.32, 1.42, uv_rect=(0.51, 0.16, 0.74, 0.33))
    # Left & Right side cheek walls framing the open reel window (Y=-0.26..+0.05, z=0.94..1.42)
    ob.box(-0.36, -0.26, 0.94, -0.28, 0.05, 1.42, uv_rect=(0.51, 0.16, 0.74, 0.33))
    ob.box(0.28, -0.26, 0.94, 0.36, 0.05, 1.42, uv_rect=(0.51, 0.16, 0.74, 0.33))
    # Upper Paytable Box + Glowing Vice Sunset 777 Marquee Topper (z=1.42..1.90)
    ob.box(-0.37, -0.30, 1.42, 0.37, 0.32, 1.66, uv_rect=(0.51, 0.16, 0.74, 0.33))
    ob.box(-0.38, -0.28, 1.66, 0.38, 0.30, 1.94, uv_rect=(0.51, 0.01, 0.74, 0.15))
    # Chrome pivot boss on right side (+X = 0.36..0.40, z=0.92..1.00) — houses separate animated `vf_cas_slot_lever`!
    ob.box(0.35, -0.04, 0.92, 0.40, 0.04, 1.00, uv_rect=(0.918, 0.928, 0.950, 0.992))
    save_vis("vf_cas_slot_cab", ob, "vf_cas_tex_wheel_slot_chips", 140.0)

    # 20b. 3D Wider 5-Reel `Leonida Gold Megaways` Slot Machine Cabinet (fits 5 physical spinning reel drums!)
    ob = ObjBuilder()
    # Uses Q3 of vf_cas_tex_roulette_us (x=0..0.50, y=0.50..1.00)
    ob.box(-0.46, -0.32, 0.0, 0.46, 0.32, 0.82, uv_rect=(0.02, 0.84, 0.48, 0.99))
    ob.box(-0.47, -0.44, 0.82, 0.47, 0.32, 0.94, uv_rect=(0.02, 0.66, 0.48, 0.83))
    ob.box(-0.46, 0.05, 0.94, 0.46, 0.32, 1.42, uv_rect=(0.02, 0.66, 0.48, 0.83))
    # Wide open reel bay (X=-0.39..+0.39) cleanly housing 5 drums at -0.30,-0.15,0,+0.15,+0.30!
    ob.box(-0.46, -0.26, 0.94, -0.39, 0.05, 1.42, uv_rect=(0.02, 0.66, 0.48, 0.83))
    ob.box(0.39, -0.26, 0.94, 0.46, 0.05, 1.42, uv_rect=(0.02, 0.66, 0.48, 0.83))
    ob.box(-0.47, -0.30, 1.42, 0.47, 0.32, 1.66, uv_rect=(0.02, 0.66, 0.48, 0.83))
    ob.box(-0.48, -0.28, 1.66, 0.48, 0.30, 1.94, uv_rect=(0.02, 0.51, 0.48, 0.65))
    ob.box(0.45, -0.04, 0.92, 0.50, 0.04, 1.00, uv_rect=(0.04, 0.52, 0.12, 0.58))
    save_vis("vf_cas_slot_cab_5reel", ob, "vf_cas_tex_roulette_us", 140.0)

    # 20c. 3D `Billionaire Diamond Vault` High-Limit VIP Slot Cabinet (Q4 of vf_cas_tex_roulette_us!)
    ob = ObjBuilder()
    ob.box(-0.36, -0.32, 0.0, 0.36, 0.32, 0.82, uv_rect=(0.52, 0.84, 0.98, 0.99))
    ob.box(-0.37, -0.44, 0.82, 0.37, 0.32, 0.94, uv_rect=(0.52, 0.66, 0.98, 0.83))
    ob.box(-0.36, 0.05, 0.94, 0.36, 0.32, 1.42, uv_rect=(0.52, 0.66, 0.98, 0.83))
    ob.box(-0.36, -0.26, 0.94, -0.28, 0.05, 1.42, uv_rect=(0.52, 0.66, 0.98, 0.83))
    ob.box(0.28, -0.26, 0.94, 0.36, 0.05, 1.42, uv_rect=(0.52, 0.66, 0.98, 0.83))
    ob.box(-0.37, -0.30, 1.42, 0.37, 0.32, 1.66, uv_rect=(0.52, 0.66, 0.98, 0.83))
    ob.box(-0.38, -0.28, 1.66, 0.38, 0.30, 1.94, uv_rect=(0.52, 0.51, 0.98, 0.65))
    ob.box(0.35, -0.04, 0.92, 0.40, 0.04, 1.00, uv_rect=(0.54, 0.52, 0.62, 0.58))
    save_vis("vf_cas_slot_cab_vip", ob, "vf_cas_tex_roulette_us", 140.0)

    # 20d. Separate Animated 3D Slot Machine Lever Arm (pivoted cleanly at hinge origin (0,0,0)!)
    #      Rotates smoothly forward along -Y via `sc.lever` when player pulls the machine (`CA-06`)!
    ob = ObjBuilder()
    uv_chrome = (938 / 1024.0, 948 / 1024.0, 974 / 1024.0, 1018 / 1024.0)
    uv_ruby   = (984 / 1024.0, 866 / 1024.0, 1018 / 1024.0, 936 / 1024.0)
    uv_gold   = (938 / 1024.0, 866 / 1024.0, 974 / 1024.0, 936 / 1024.0)
    uv_emr    = (984 / 1024.0, 948 / 1024.0, 1018 / 1024.0, 1018 / 1024.0)
    # Axle collar + vertical chrome shaft rising to z=+0.34m + glossy ruby ball handle at z=+0.37m
    ob.box(-0.025, -0.025, -0.025, 0.035, 0.025, 0.025, uv_rect=uv_chrome)
    ob.cylinder(0.018, 0.0, 0.0, 0.34, 0.015, 0.015, segs=10, top_uv=uv_chrome, side_uv=uv_chrome)
    ob.cylinder(0.018, 0.0, 0.33, 0.415, 0.044, 0.044, segs=14, top_uv=uv_ruby, side_uv=uv_ruby)
    save_vis("vf_cas_slot_lever", ob, "vf_cas_tex_wheel_slot_chips", 120.0)

    # 20e. Diegetic 3D Roulette & Craps Felt Hover Marker Ring (glowing gold & ruby open ring — ZERO HUD!)
    ob = ObjBuilder()
    ring_segs = 16
    r_in, r_out, rh = 0.040, 0.058, 0.010
    for i in range(ring_segs):
        a0 = 2.0 * math.pi * i / ring_segs
        a1 = 2.0 * math.pi * (i + 1) / ring_segs
        c0, s0 = math.cos(a0), math.sin(a0)
        c1, s1 = math.cos(a1), math.sin(a1)
        uv_seg = uv_gold if (i % 2 == 0) else uv_ruby
        # Top cap ring segment
        ob.quad((r_in * c0, r_in * s0, rh), (r_out * c0, r_out * s0, rh),
                (r_out * c1, r_out * s1, rh), (r_in * c1, r_in * s1, rh),
                (0, 0, 1), (uv_seg[0], uv_seg[1]), (uv_seg[2], uv_seg[1]), (uv_seg[2], uv_seg[3]), (uv_seg[0], uv_seg[3]))
        # Outer rim wall
        am = 0.5 * (a0 + a1)
        ob.quad((r_out * c0, r_out * s0, 0.0), (r_out * c1, r_out * s1, 0.0),
                (r_out * c1, r_out * s1, rh), (r_out * c0, r_out * s0, rh),
                (math.cos(am), math.sin(am), 0.0), (uv_seg[0], uv_seg[3]), (uv_seg[2], uv_seg[3]), (uv_seg[2], uv_seg[1]), (uv_seg[0], uv_seg[1]))
    # 4 subtle inner gold cardinal pips pointing at the selected spot
    for k in range(4):
        a = k * math.pi * 0.5
        px, py = math.cos(a) * 0.036, math.sin(a) * 0.036
        ob.box(px - 0.006, py - 0.006, 0.0, px + 0.006, py + 0.006, rh + 0.003, uv_rect=uv_gold)
    save_vis("vf_cas_hover_marker", ob, "vf_cas_tex_wheel_slot_chips", 70.0)

    # 20f. Diegetic 3D Pool Aim Sightline Beads, Ghost-Ball Ring & Cue Power Pips (`CA-08` — ZERO 2D HUD!)
    ob = ObjBuilder()
    ob.cylinder(0.0, 0.0, 0.0, 0.006, 0.011, 0.011, segs=10, top_uv=uv_gold, side_uv=uv_gold)
    save_vis("vf_cas_aim_dot", ob, "vf_cas_tex_wheel_slot_chips", 50.0)

    ob = ObjBuilder()
    ob.cylinder(0.0, 0.0, 0.0, 0.006, 0.011, 0.011, segs=10, top_uv=uv_emr, side_uv=uv_emr)
    save_vis("vf_cas_aim_dot_tgt", ob, "vf_cas_tex_wheel_slot_chips", 50.0)

    ob = ObjBuilder()
    gr_in, gr_out, grh = 0.024, 0.033, 0.008
    for i in range(16):
        a0 = 2.0 * math.pi * i / 16
        a1 = 2.0 * math.pi * (i + 1) / 16
        c0, s0 = math.cos(a0), math.sin(a0)
        c1, s1 = math.cos(a1), math.sin(a1)
        ob.quad((gr_in * c0, gr_in * s0, grh), (gr_out * c0, gr_out * s0, grh),
                (gr_out * c1, gr_out * s1, grh), (gr_in * c1, gr_in * s1, grh),
                (0, 0, 1), (uv_gold[0], uv_gold[1]), (uv_gold[2], uv_gold[1]), (uv_gold[2], uv_gold[3]), (uv_gold[0], uv_gold[3]))
    save_vis("vf_cas_aim_ghost", ob, "vf_cas_tex_wheel_slot_chips", 50.0)

    ob = ObjBuilder()
    ob.box(-0.016, -0.007, 0.0, 0.016, 0.007, 0.007, uv_rect=uv_ruby)
    save_vis("vf_cas_power_pip", ob, "vf_cas_tex_wheel_slot_chips", 50.0)

    # 21. Separate Physical Rotating 3D Slot Reel Drum (spins around local X axis via SET_ENTITY_ROTATION!)
    # Compact horizontal cylinder aligned along X (width 0.128m, radius 0.115m) nesting flush in both 3-reel & 5-reel bays!
    ob = ObjBuilder()
    r_rl = 0.115
    hw = 0.064
    segs = 16
    u0_r, u1_r = 776 / 1024.0, 1016 / 1024.0
    for i in range(segs):
        a0 = 2.0 * math.pi * i / segs
        a1 = 2.0 * math.pi * (i + 1) / segs
        # Cylinder axis is X; point on circle in YZ plane
        y0, z0 = -math.cos(a0) * r_rl, math.sin(a0) * r_rl
        y1, z1 = -math.cos(a1) * r_rl, math.sin(a1) * r_rl
        am = 0.5 * (a0 + a1)
        n = (0.0, -math.cos(am), math.sin(am))
        v0 = (i / segs) * 0.50  # Top-right half of atlas (y=0..512 -> v=0.0..0.50)
        v1 = ((i + 1) / segs) * 0.50
        ob.quad((-hw, y0, z0), (hw, y0, z0), (hw, y1, z1), (-hw, y1, z1), n,
                (u0_r, v0), (u1_r, v0), (u1_r, v1), (u0_r, v1))
    save_vis("vf_cas_slot_reel", ob, "vf_cas_tex_wheel_slot_chips", 100.0)

    # 22. ALL 53 Double-Sided 3D Playing Cards (vf_cas_card_back + 52 faces!)
    # Top face (+Z) = crisp card face (or back for card_back); Bottom face (-Z) = ornate Vice City Casino back!
    ranks_s = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "j", "q", "k", "a"]
    suits_s = ["s", "h", "d", "c"]
    cw_u, ch_v = 128.0 / 1024.0, 146.0 / 1024.0
    pad_u, pad_v = 4.0 / 1024.0, 4.0 / 1024.0
    # Card back UV (cell 52: col 4, row 6)
    bu0 = 4 * cw_u + pad_u; bu1 = 5 * cw_u - pad_u
    bv0 = 6 * ch_v + pad_v; bv1 = 7 * ch_v - pad_v
    # Crisp readable table size: 8.6cm x 12.0cm x 0.25cm (slightly oversized like RDR2 so readable from seat camera!)
    chw, chh, cht = 0.043, 0.060, 0.0025

    def build_card(name: str, cell_idx: int):
        ob = ObjBuilder()
        c = cell_idx % 8
        r = cell_idx // 8
        fu0 = c * cw_u + pad_u; fu1 = (c + 1) * cw_u - pad_u
        fv0 = r * ch_v + pad_v; fv1 = (r + 1) * ch_v - pad_v
        # Top face (+Z): card face (oriented upright facing -Y player!)
        ob.quad((-chw, -chh, cht), (chw, -chh, cht), (chw, chh, cht), (-chw, chh, cht),
                (0, 0, 1), (fu0, fv1), (fu1, fv1), (fu1, fv0), (fu0, fv0))
        # Bottom face (-Z): ornate Vice City Casino card back!
        ob.quad((-chw, chh, 0.0), (chw, chh, 0.0), (chw, -chh, 0.0), (-chw, -chh, 0.0),
                (0, 0, -1), (bu0, bv1), (bu1, bv1), (bu1, bv0), (bu0, bv0))
        save_vis(name, ob, "vf_cas_tex_cards_atlas", 60.0)

    build_card("vf_cas_card_back", 52)
    for idx in range(52):
        s_i = idx // 13
        r_i = idx % 13
        build_card(f"vf_cas_card_{ranks_s[r_i]}{suits_s[s_i]}", idx)

    # 23. 7 Physical 3D Casino Chip Stacks + Dealer Button (from Q3 of vf_cas_tex_wheel_slot_chips)
    chip_specs = [
        ("vf_cas_chip_red",       0, 0.028, 0.045),
        ("vf_cas_chip_green",     1, 0.028, 0.055),
        ("vf_cas_chip_black",     2, 0.028, 0.065),
        ("vf_cas_chip_purple",    3, 0.028, 0.075),
        ("vf_cas_chip_gold",      4, 0.030, 0.085),
        ("vf_cas_chip_platinum",  5, 0.032, 0.095),
        ("vf_cas_chip_sovereign", 6, 0.044, 0.024),  # Luxury rectangular billionaire $10M plaque!
        ("vf_cas_dealer_btn",     7, 0.040, 0.014),  # White DEALER puck!
    ]
    for cname, cidx, cr, ch_st in chip_specs:
        ob = ObjBuilder()
        gx = (cidx % 4) * 128
        gy = 512 + (cidx // 4) * 256
        top_uv = ((gx + 6) / 1024.0, (gy + 6) / 1024.0, (gx + 122) / 1024.0, (gy + 122) / 1024.0)
        side_uv = ((gx + 4) / 1024.0, (gy + 132) / 1024.0, (gx + 124) / 1024.0, (gy + 252) / 1024.0)
        if cname == "vf_cas_chip_sovereign":
            # Rectangular sovereign high-roller casino plaque stack (3 plaques stacked slightly fanned!)
            ob.box(-0.058, -0.036, 0.0, 0.058, 0.036, ch_st, uv_rect=top_uv)
        else:
            ob.cylinder(0.0, 0.0, 0.0, ch_st, cr, cr, segs=18, top_uv=top_uv, side_uv=side_uv)
        save_vis(cname, ob, "vf_cas_tex_wheel_slot_chips", 60.0)

    return {"visuals": visuals, "collisions": collisions}


if __name__ == "__main__":
    import sys
    out = sys.argv[1] if len(sys.argv) > 1 else "meshes_out"
    m = generate_all_meshes(out)
    print(f"Generated {len(m['visuals'])} visual 3D OBJs + {len(m['collisions'])} solid box collision specs in {out}")
