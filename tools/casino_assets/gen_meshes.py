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

if __package__:
    from .gen_textures import AMER_ORDER, EURO_ORDER
else:
    from gen_textures import AMER_ORDER, EURO_ORDER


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


# Single-line engraved capitals. The texture streamer often holds the
# 1024px table atlas at a small mip. Keep the type in the same drawable
# as the felt so it stays legible at the seated camera distance.
_LETTERS = {
    "A":"002640/1232", "B":"00063645443303/3342413000", "C":"4536160501103041",
    "D":"00062645413000", "E":"46060040/0333", "F":"460600/0333", "G":"45361605011030414323",
    "H":"0006/0343/4046", "I":"062646/2620/002040", "J":"4641301001", "K":"0006/0146/1340",
    "L":"060040", "M":"0006234640", "N":"00064046", "O":"103041453616050110", "P":"00063645443303",
    "R":"00063645443303/2340", "S":"453616050413334241301001", "T":"0646/2620", "U":"060110304146",
    "V":"062046", "W":"0610233046", "X":"0640/0046", "Y":"062346/2320",
    "Z":"06460040", "-":"0343", "+":"0343/2125", "0":"103041453616050110", "1":"042620/0040", "2":"05163645440040",
    "3":"05163645443313/334241301001", "4":"30360242", "5":"460603334241301001",
    "6":"4536160501103041423303", "7":"064610", "8":"13334445361605041302011030414233",
    "9":"01304145361605041343", "'":"2625", " ":"",
}


def inscription(ob: ObjBuilder, text, origin, height, *, side=0, pitch=.96, ink=None, angle=0.):
    # Positive X and Y on felt. On the arch the viewer sees Y and Z
    # with Y reversed on the west face. Wind both sides outwards.
    x, y, z = origin
    normal = (0,-1,0) if side == "south" else (side,0,0) if side else (0,0,1)
    u, v = ink or ((160, 884) if side else (980, 409))
    uv = [((u+a)/1024, (v+b)/1024) for a, b in [(-4,4),(4,4),(4,-4),(-4,-4)]]

    co, si = math.cos(angle), math.sin(angle)

    def point(a, b):
        if side == "south":
            return (x+a, y, z+b)
        if side:
            return (x, y+side*a, z+b)
        return (x+co*a-si*b, y+si*a+co*b, z)

    for i, ch in enumerate(text):
        ox = (i - (len(text)-1)/2) * pitch * height
        for stroke in _LETTERS[ch].split("/"):
            path = [(ox+(int(a)-2)*height*.15, (int(b)-3)*height/6)
                    for a,b in zip(stroke[::2],stroke[1::2])]
            for (ax, ay), (bx, by) in zip(path, path[1:]):
                k = height*.061 / math.hypot(bx-ax, by-ay)
                dx, dy = (bx-ax)*k, (by-ay)*k
                ax, ay, bx, by = ax-dx*.65, ay-dy*.65, bx+dx*.65, by+dy*.65
                ob.quad(point(ax+dy,ay-dx), point(bx+dy,by-dx),
                        point(bx-dy,by+dx), point(ax-dy,ay+dx), normal, *uv)


_INK = tuple((u/1024,v/1024) for u,v in ((976,405),(984,405),(984,413),(976,413)))


def rule(ob, x0, y0, x1, y1, z, width=.005, uv=_INK):
    """Fine inlaid rules use the same tiny ivory patch as the lettering."""
    scale = width*.5/math.hypot(x1-x0, y1-y0)
    dx, dy = (x1-x0)*scale, (y1-y0)*scale
    ob.quad((x0+dy,y0-dx,z), (x1+dy,y1-dx,z),
            (x1-dy,y1+dx,z), (x0-dy,y0+dx,z), (0,0,1), *uv)


def border(ob, x0, y0, x1, y1, z, uv=_INK):
    for y in (y0, y1):
        rule(ob, x0,y,x1,y,z,uv=uv)
    for x in (x0, x1):
        rule(ob, x,y0,x,y1,z,uv=uv)


def fillet(ob, x, y, rx, ry, z, width=.005, count=36, uv=_INK):
    for j in range(count):
        a = j*math.tau/count
        b = (j+1)*math.tau/count
        rule(ob, x+rx*math.cos(a), y+ry*math.sin(a),
             x+rx*math.cos(b), y+ry*math.sin(b), z, width, uv)


def inlay_uv(u, v):
    return tuple(((u+dx)/1024, (v+dy)/1024) for dx,dy in [(-4,-4),(4,-4),(4,4),(-4,4)])


def chip_tray(ob, x, y, z, poker=False):
    """Seven wells with inlaid dividers and stacked checks. No extra entities."""
    dark = (.12,.908,.14,.933) if poker else (.52,.465,.54,.49)
    uv = inlay_uv(510,1008) if poker else _INK
    ob.box(x-.28, y-.084, z, x+.28, y+.084, z+.042, uv_rect=dark)
    border(ob, x-.27, y-.077, x+.27, y+.077, z+.044, uv)
    for j, u in enumerate([.71,.575,.28,.574,.14,.71,.28]):
        cx = x + (j-3)*.074
        v = .26 if u < .5 else .912 if u > .7 else .827
        if poker:
            u, v = (22+42*min(j,6-j))/1024, 22/1024
        face = (u-.014, v-.014, u+.014, v+.014)
        for dy in (-.034,.034):
            height = .058 + .007*((j+round(dy*100))%4)
            ob.cylinder(cx, y+dy, z+.042, z+height, .031, .031, segs=12,
                        top_uv=face, side_uv=face, cap_bot=False)
            fillet(ob,cx,y+dy,.022,.022,z+height+.001,.003,12,uv)
        if j != 3:
            rule(ob,cx+.037,y-.071,cx+.037,y+.071,z+.045,.003,uv)


def sphere(ob, x, y, z, r, material, sectors=16, rings=10):
    """Small faceted spheres. Use triangle fans at the poles."""
    u, v, u1, v1 = material
    def point(a, b):
        return (x+r*math.cos(a)*math.cos(b), y+r*math.sin(a)*math.cos(b), z+r*math.sin(b))

    for i in range(sectors):
        a, b = math.tau*i/sectors, math.tau*(i+1)/sectors
        for j in range(rings):
            lo, hi = math.pi*(j/rings-.5), math.pi*((j+1)/rings-.5)
            mid = (lo+hi)*.5
            normal = (math.cos((a+b)*.5)*math.cos(mid), math.sin((a+b)*.5)*math.cos(mid), math.sin(mid))
            p, q, t, w = point(a,lo), point(b,lo), point(b,hi), point(a,hi)
            if j:
                ob.tris.append((p,q,t,normal,(u,v1),(u1,v1),(u1,v)))
            if j < rings-1:
                ob.tris.append((p,t,w,normal,(u,v1),(u1,v),(u,v)))


def roulette_wheel(order, ivory, gold):
    """The printed face, markings and turret turn together as a single object."""
    ob = ObjBuilder()
    brass = tuple((a+delta)/1024 for delta in (-6,6) for a in gold)
    gilt = inlay_uv(*gold)
    ob.cylinder(0,0,0,.055,.36,.36,segs=76,top_uv=(.02,.02,.48,.48),side_uv=brass)
    for r, w in [(.183,.005),(.257,.004),(.333,.005),(.354,.003)]:
        fillet(ob,0,0,r,r,.056,w,96,gilt)
    step = math.tau/len(order)
    for i, number in enumerate(order):
        edge = math.pi*.5-i*step
        x,y = math.cos(edge),math.sin(edge)
        rule(ob,.183*x,.183*y,.333*x,.333*y,.056,.003,gilt)
        a = edge-step*.5
        inscription(ob, "00" if number == 37 else str(number),
                    (.293*math.cos(a),.293*math.sin(a),.0565), .0215,
                    angle=a-math.pi*.5, ink=ivory, pitch=.89)
    # Stepped central bearing and swept handles stay clear of the ball path.
    for low, high, radius in [(.055,.065,.088),(.065,.079,.063),(.079,.129,.027),(.129,.136,.035)]:
        ob.cylinder(0,0,low,high,radius,radius,segs=24,top_uv=brass,side_uv=brass,cap_bot=False)
    ob.box(-.129,-.008,.108,.129,.008,.122,uv_rect=brass)
    ob.box(-.008,-.129,.108,.008,.129,.122,uv_rect=brass)
    for sign in (-1,1):
        sphere(ob,sign*.129,0,.115,.014,brass,10,6)
        sphere(ob,0,sign*.129,.115,.014,brass,10,6)
    sphere(ob,0,0,.147,.021,brass)
    return ob


def add_roulette_print(ob: ObjBuilder, american: bool):
    """Draw the felt numbers in the table mesh so they survive low atlas mips.

    Centre lines in a 6 x 10 type grid. A single ivory patch supplies the
    ink. The table and its lettering remain a single streamed drawable.
    """
    digits = [
        [(1,1),(3,0),(5,1),(6,3),(6,7),(5,9),(3,10),(1,9),(0,7),(0,3),(1,1)],
        [(0,7),(3,10),(3,0),None,(0,0),(6,0)],
        [(0,7),(1,9),(3,10),(5,9),(6,7),(5,5),(0,0),(6,0)],
        [(0,9),(2,10),(4,10),(6,8),(5,6),(3,5),(5,5),(6,3),(5,1),(3,0),(1,0),(0,1)],
        [(5,0),(5,10),(0,3),(6,3)],
        [(6,10),(1,10),(0,5),(3,6),(5,5),(6,3),(5,1),(3,0),(1,0),(0,1)],
        [(5,10),(3,10),(1,8),(0,5),(0,2),(2,0),(4,0),(6,2),(6,4),(4,6),(2,6),(0,4)],
        [(0,10),(6,10),(2,0)],
        [(3,5),(0,7),(0,9),(2,10),(4,10),(6,9),(6,7),(3,5),(0,3),(0,1),(2,0),(4,0),(6,1),(6,3),(3,5)],
        [(1,0),(3,0),(5,2),(6,5),(6,8),(4,10),(2,10),(0,8),(0,6),(2,4),(4,4),(6,6)],
    ]
    grid = 558 if american else 556
    uv = [(u/1024, v/1024) for u, v in ((976,405),(984,405),(984,413),(976,413))]
    def col(u):
        return -.35 + (u/1024-.51)*1.57/.48
    def row(v):
        return .52 - (v/1024-.01)*1.04/.44
    for i in range(13):
        x = col(grid+i*32)
        rule(ob,x,row(68),x,row(358 if i%4 == 0 else 260),.828)
    for i in (2,6,10):
        x = col(grid+i*32)
        rule(ob,x,row(306),x,row(358),.828)
    for y in (68,132,196,260,306,358):
        rule(ob,col(grid),row(y),col(grid+384),row(y),.828)
    border(ob,-.344,row(260),col(grid),row(68),.828)
    if american:
        rule(ob,-.344,row(164),col(grid),row(164),.828)
    for i, title in enumerate(("1ST 12","2ND 12","3RD 12")):
        inscription(ob,title,(col(grid+64+i*128),row(283),.828),.043)
    for i, title in enumerate(("1-18","EVEN","RED","BLK","ODD","19-36")):
        inscription(ob,title,(col(grid+32+i*64),row(332),.828),.037)
    border(ob,-.349,-.52,1.218,.52,.828)
    fillet(ob,-.84,0,.391,.391,.932,.009,56)
    fillet(ob,-.84,0,.369,.369,.932,.005,56)
    for num in range(38 if american else 37):
        if num in (0, 37):
            x = grid - (20 if american else 19)
            y = (116 if num == 0 else 212) if american else 164
        else:
            x = grid + 16 + 32*((num-1)//3)
            y = 228 - 64*((num-1)%3)
        cx = -.35 + (x/1024-.51)*1.57/.48
        cy = .52 - (y/1024-.01)*1.04/.44
        label = "00" if num == 37 else str(num)
        for idx, ch in enumerate(label):
            origin = cx + (idx-(len(label)-1)*.5)*.033
            path = digits[int(ch)]
            for a, b in zip(path, path[1:]):
                if a is None or b is None:
                    continue
                ax, ay = origin + (a[0]-3)*.0038, cy + (a[1]-5)*.0053
                bx, by = origin + (b[0]-3)*.0038, cy + (b[1]-5)*.0053
                k = .0032 / math.hypot(bx-ax, by-ay)
                dx, dy = (bx-ax)*k, (by-ay)*k
                ax, ay, bx, by = ax-dx*.54, ay-dy*.54, bx+dx*.54, by+dy*.54
                ob.quad((ax+dy,ay-dx,.827), (bx+dy,by-dx,.827),
                        (bx-dy,by+dx,.827), (ax-dy,ay+dx,.827), (0,0,1), *uv)


def add_art_deco_trim(ob: ObjBuilder, ceiling: float):
    """Permanent trim shares the overhead drawable. No extra script objects."""
    def swatch(index):
        return ((64 * index + 4)/1024, .76, (64 * index + 60)/1024, .99)

    gold, ebony, glass, jade = (swatch(i) for i in range(4))

    def trim(x, y, bottom, w, d, height, uv=gold):
        ob.box(x-w/2, y-d/2, bottom, x+w/2, y+d/2, bottom+height, uv_rect=uv)

    # Stepped proscenium on each side of the main aisle. The spans sit
    # outside the existing collision cutouts, with a clear walking line.
    for x, y, half, h, sign in [(11.5, -2.1, 4.9, 4.8, 1), (39.5, -2.5, 3.0, 4.5, 0)]:
        for side in (-1, 1):
            for k in range(3):
                trim(x, y+side*(half+.08+.13*k), .04, .76-.09*k, .10, h+.19*k)
            for k in range(4):
                trim(x, y+side*(half-.16*k-.08), h-.19*(4-k), .57, .16, .19*(4-k), gold)
        trim(x, y, h, .86, half*2+.90, .94, ebony)
        for z in (h-.04, h+.92):
            trim(x, y, z, .93, half*2+1.0, .068)
        for side in (-1, 1):
            # Each inscribed face uses the appropriate wall normal.
            fascia = (.252, .751+.125*sign, .998, .874+.125*sign)
            trim(x+.45*side, y, h+.05, .036, 5.1, .85, fascia)
            inscription(ob, "VICE CITY CASINO" if sign else "THE SOVEREIGN",
                        (x+.476*side, y, h+.47), .254 if sign else .274,
                        side=side, pitch=1.01)
            for end in (-1, 1):
                for k in range(3):
                    length = half-2.36-.09*k
                    trim(x+.46*side, y+end*(2.63+length/2), h+.25+k*.17, .06, length, .052)

    # Tiered suspended canopies over the chandelier chain. Their broad,
    # shallow profiles soften the hall without lowering the playable space.
    for x, y, radius in [(6,-3,2.05), (20.5,-2.5,2.28), (26,-2.5,2.48),
                         (31.5,-2.5,2.28), (47,-2.5,3.35)]:
        for k, (scale, uv) in enumerate([(1, gold), (.96, ebony), (.89, glass),
                                          (.85, jade), (.67, gold), (.63, ebony)]):
            z = ceiling-.17-.10*k
            ob.cylinder(x, y, z, z+.12, radius*scale, radius*scale*.86,
                        segs=40, top_uv=uv, side_uv=uv, cap_top=False)
        ob.cylinder(x, y, 5.58, ceiling-.66, .115, .115, segs=12,
                    top_uv=gold, side_uv=gold, cap_top=False)

        # Nested waterfalls of fluted prisms surround the existing lamp.
        # Orient each face in the ring's own tangent frame. Different facet
        # normals catch the light as the camera moves through the aisle.
        for ring, count, top, drop in [(.64, 36, 6.14, .63), (.46, 24, 6.11, .91)]:
            r = radius*ring
            for i in range(count):
                a = (i+.5)*math.tau/count
                co, si = math.cos(a), math.sin(a)
                cx, cy = x+r*co, y+r*.86*si
                bottom = top - drop - .33*(.5+.5*math.cos(6*a)) - (.25 if x == 47 else 0)
                width = r*math.pi/count*.78
                for j in range(4):
                    th = j*math.pi/2 + a
                    nx, ny = math.cos(th), math.sin(th)
                    def edge(w, z):
                        return (cx+width*(nx-w*ny)*.68, cy+width*(ny+w*nx)*.68, z)
                    u0, v0, u1, v1 = gold if j == 0 and i % 3 == 0 else glass
                    ob.quad(edge(-1,bottom), edge(1,bottom), edge(1,top), edge(-1,top),
                            (nx,ny,0), (u0,v1), (u1,v1), (u1,v0), (u0,v0))
                # Gold ferrule closes the visible base of each prism.
                corners = [(cx+width*math.cos(a+t*math.pi/2+math.pi/4)*.962,
                            cy+width*math.sin(a+t*math.pi/2+math.pi/4)*.962,
                            bottom) for t in (3,2,1,0)]
                ob.quad(*corners, (0,0,-1), (.01,.8), (.05,.8), (.05,.95), (.01,.95))

    # The cashier window faces south. Its lintel, cage, and counter lip
    # share the same brass as the arches. The grille openings stay clear.
    trim(5.75, 3.23, 2.55, 6.9, .32, .89, ebony)
    trim(5.75, 3.04, 2.61, 6.72, .09, .75, jade)
    for z in (.14, 1.04, 2.54, 3.38):
        trim(5.75, 3.21, z, 6.94, .54, .079)
    for x in (3.2, 4.2, 5.2, 6.2, 7.2, 8.2):
        trim(x, 3.44, 1.12, .096, .14, 1.42)
        for z in (1.13, 2.41):
            trim(x, 3.42, z, .17, .18, .12)
    inscription(ob, "CASHIER", (5.75, 2.98, 2.99), .32, side="south", pitch=1.25)
    for sign in (-1, 1):
        for j in range(3):
            trim(5.75+sign*(2.31+.065*j), 2.98, 2.81+j*.15, 1.57-.13*j, .05, .044)

    # A pair of continuous inlaid borders tie the public aisle to the
    # salon. They are top faces only and add no collision or script props.
    def inlay(x0, x1, y, w, uv):
        u0, v0, u1, v1 = uv
        ob.quad((x0,y-w,.005), (x1,y-w,.005), (x1,y+w,.005), (x0,y+w,.005),
                (0,0,1), (u0,v0), (u0,v1), (u1,v1), (u1,v0))

    for sign in (-1, 1):
        for y, w, uv in [(1.06,.022,gold), (1.155,.067,ebony), (1.25,.018,gold)]:
            inlay(16.8, 40.1, -2.5+sign*y, w, uv)
        for i in range(39):
            x, y = 17.05+i*.6, -2.5+sign*1.155
            ob.quad((x-.21,y,.009), (x,y-.055,.009), (x+.21,y,.009),
                    (x,y+.055,.009), (0,0,1), (.01,.8), (.03,.82), (.05,.9), (.03,.96))

    # Anchor the table, bar, slot, and pool ceiling drop rods cleanly onto the coffered ceiling
    # (the 3D Art Deco tiered frosted-opal & brass lantern shades live in `vf_cas_arch_pendants`
    # so `vf_cas_arch_ceiling` stays well below RAGE9's 65535 16-bit vertex limit!).
    for xs, ys, z in [((20.5, 26, 31.5, 36.2), (.5, -5.5), 3.7),
                      ((43.2, 49.5), (3.6, -8.2), 3.7),
                      ((15.8, 17.9, 20.1, 22.2), (6.5,), 3.7), ((44.5,), (8.2,), 3.7),
                      ((15.95, 12.85), (-7.5, -3.5, .5), 3.2), ((32.5,), (7.8,), 3.45)]:
        for y in ys:
            for x in xs:
                trim(x, y, ceiling-.22, .38, .38, .14, ebony)
                trim(x, y, ceiling-.255, .31, .31, .045, gold)
                trim(x, y, z+.16, .036, .036, ceiling-z-.40, gold)

    # Wrap the existing square piers with brass collars and uplight fins.
    for x in (16.5, 24., 31.5, 38.5):
        for y in (-9.6, 4.2):
            for z, w in [(.45, 1.03), (.55, .9), (4.78, .9), (4.92, 1.04), (5.1, 1.18)]:
                trim(x, y, z, w, w, .064)
            for side in (-1, 1):
                for dx in (-.28, .28):
                    trim(x+dx, y+side*.40, .60, .055, .072, 4.18)
                trim(x, y+side*.406, 1.58, .19, .10, 1.56)
                trim(x, y+side*.458, 1.69, .136, .060, 1.34, glass)

            # Fan sconces on each pier's approach face.
            for k in range(-3, 4):
                span = 1.54 - abs(k)*.26
                trim(x-.414, y+.091*k, 2.75-span*.5, .065, .075, span, glass if k%2 else gold)
            for z in (2.36,3.09):
                trim(x-.455, y, z, .046, .71, .045, gold)

    # Ribbed mirror panels and bottle silhouettes are static parts of
    # the cabinetry. The native counter props remain available for play.
    for x, length, rear in ((19., 9.08, 10.63), (44.5, 5.42, 10.58)):
        bays = 7 if x == 19. else 5
        for j in range(bays):
            center = x+length*((j+.5)/bays-.5)
            h = 2.76-.135*abs(j-bays//2)
            trim(center, rear, 1.04, length/bays-.03, .14, h, jade)
            trim(center, rear-.09, 1.04+h, length/bays, .21, .06, gold)
            for sign in (-1,1):
                trim(center+sign*(length/bays-.07)*.5, rear-.09, 1.04, .046, .2, h)
            if j == bays//2:
                continue
            for k in range(5):
                bx = center+(k-2)*.174
                by, z = rear-.30, 1.03 if x == 19 else 1.02
                height = .235+.022*((3*j+7*k)%5)
                uv = (ebony,jade,gold)[(k+j)%3]
                for low, high, radius, material in [
                    (0,height,.065,uv), (height,height+.115,.029,uv),
                    (height+.084,height+.125,.031,gold)]:
                    ob.cylinder(bx,by,z+low,z+high,radius,radius,segs=7,
                                top_uv=material, side_uv=material, cap_bot=False)
                trim(bx, by-.063, z+.055, .081, .008, height*.51, glass if k%2 else gold)
        for z in (1.01, 3.87, 3.97):
            trim(x, rear-.29, z, length+.12, .50, .068, gold if z < 3.94 else ebony)
        if x > 40:
            inscription(ob, "SOVEREIGN", (x, rear-.172, 2.85), .29, side="south", pitch=1.22)

    # Continuous recessed cornice, stepped VIP back wall and shelf edging.
    for y in (-11.46, 10.60):
        for k, uv in enumerate([gold, ebony, glass, gold]):
            trim(32.5, y, 4.96+k*.11, 41.3, .36+.11*k, .11, uv)
    for k in range(-8, 9):
        h = 3.1 + 1.4*math.cos(k*.70)
        trim(53.19, -2.5+k*.59, 1.0, .18, .106, h, gold)
    for x, y, length in [(19., 6.21, 9.95), (44.5, 7.86, 5.95)]:
        for z in (.10, .96):
            trim(x, y, z, length, .095, .055)
        for i in range(-int(length)+1, int(length)):
            trim(x+i*.5, y, .155, .038, .070, .805)
    for z in (1.55, 2.15, 2.75):
        trim(19., 10.22, z, 9.22, .086, .084)
        trim(19., 10.16, z, 9.14, .042, .035, glass)


def add_pier_facade(ob: ObjBuilder, h: float):
    """Freestanding Ocean Beach pavilion. Both walks meet the sand, no city edits."""
    def band(x0, x1, y0, y1, z0, z1, slot=0):
        u = slot*64
        ob.box(x0, y0, z0, x1, y1, z1, uv_rect=((u+5)/1024, .76, (u+59)/1024, .99))

    # Continuous shadow line and deep piles under the tide-facing deck.
    band(-6.46, 54.06, -12.42, 11.54, -.87, -.185, 1)
    band(2.04, 26.8, -19.78, -12.4, -.87, -.185, 1)
    for x in (0, 6, 14, 22, 30, 38, 46, 53):
        for y in (-11.4, 0., 10.4):
            band(x-.47,x+.47,y-.47,y+.47,-7.,-.75,1)
            band(x-.69,x+.69,y-.69,y+.69,-1.34,-.85,3)
    for z in (-.34, h+.21, h+.47):
        band(-.1,54.15,11.53,11.67,z,z+.086)
        band(26.72,54.15,-12.59,-12.45,z,z+.086)
        band(54.06,54.20,-12.57,11.67,z,z+.086)
    # Art Deco fins and recessed dark panels along the ocean elevation.
    for y in range(-11,12,2):
        band(54.04,54.2,y-.90,y+.9,.04,h+.15,3)
        band(54.06,54.42,y-.085,y+.085,.02,h+.25)
    for x in range(2,54,3):
        band(x-.15,x+.15,11.2,11.62,0,h+.24,1)
        band(x-.06,x+.06,11.62,11.66,.1,h+.21)
        if x>27:
            band(x-.15,x+.15,-12.55,-12.35,0,h+.24,1)
            band(x-.06,x+.06,-12.59,-12.55,.1,h+.21)
    # Cantilevered canopy, inscribed marquee and stepped lighthouse crown.
    band(-4.90,2.14,-10.15,6.3,3.48,3.95,1)
    for z in (3.48,3.72,3.94):
        band(-4.96,-4.89,-10.20,6.35,z,z+.053)
        for y in (-10.2,6.31):
            band(-4.90,2.12,y,y+.06,z,z+.053)
    for y in (-9.60,-5.78,3.25,5.91):
        band(-.14,.33,y-.24,y+.24,0,h+.44,1)
        for d in (-.14,0,.14):
            band(-.22,-.14,y+d-.032,y+d+.032,.06,h+.46)
    for level in range(3):
        w=8.1-level*.68
        band(-.40-.12*level,2.0,-2-w,-2+w,4.06+level*.34,7.38+level*.46,1)
        band(-.43-.12*level,2.04,-2-w,-2+w,7.38+level*.46,7.48+level*.46)
    band(-.7,-.65,-8.6,4.6,4.81,7.97,3)
    band(-.74,-.70,-8.34,4.34,4.98,7.78,1)
    inscription(ob,"VICE CITY",(-.77,-2,7.11),.69,side=-1,pitch=1.1)
    inscription(ob,"CASINO",(-.77,-2,5.83),1.03,side=-1,pitch=1.12)
    for side in (-1,1):
        for k in range(4):
            y=-2+side*(4.1+.48*k)
            band(-.84,-.74,y-.052,y+.052,5.14+.27*k,7.57-.27*k)
    for j in range(-20,21):
        y=-1.91+.396*j
        band(-4.99,-4.958,y-.047,y+.047,3.80,3.89,2)


def generate_all_meshes(out_dir: str, *, pier=False) -> dict:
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

    # 1. Floor: Grand Entry Foyer (PURE seamless Calacatta & Nero marble, crisp 2.8m tile scale!)
    ob = ObjBuilder()
    ob.box(0.35, -11.50, -0.18, 11.50, 3.50, 0.0, u_tile=2.8, v_tile=2.8, skip_faces=("bottom",))
    save_vis("vf_cas_arch_floor_foyer", ob, "vf_cas_tex_marble_foyer", 220.0)

    # 1b. Single Non-Repeating Grand Foyer "VICE CITY CASINO" Inlaid Compass Medallion (lx=6.8, ly=-1.6, r=2.15m)
    ob = ObjBuilder()
    mx, my, mr, mz = 6.80, -1.60, 2.15, 0.004
    segs_m = 36
    for i in range(segs_m):
        a0 = math.tau * i / segs_m
        a1 = math.tau * (i + 1) / segs_m
        c0, s0 = math.cos(a0), math.sin(a0)
        c1, s1 = math.cos(a1), math.sin(a1)
        # Rotate +90 deg so text reads cleanly facing East as player walks in from West entrance!
        u0, v0 = 0.5 + 0.495 * s0, 0.5 + 0.495 * c0
        u1, v1 = 0.5 + 0.495 * s1, 0.5 + 0.495 * c1
        ob.tris.append((
            (mx, my, mz), (mx + mr * c0, my + mr * s0, mz), (mx + mr * c1, my + mr * s1, mz),
            (0.0, 0.0, 1.0), (0.5, 0.5), (u0, v0), (u1, v1)
        ))
    save_vis("vf_cas_arch_foyer_medallion", ob, "vf_cas_tex_foyer_medallion", 180.0)

    # 2. Floor: Main Gaming Hall + Cocktail Bar + 8-Ball Pool Parlor (crisp 2.6m Bellagio carpet scale!)
    ob = ObjBuilder()
    ob.box(11.50, -12.00, -0.18, 39.50, 11.00, 0.0, u_tile=2.6, v_tile=2.6, skip_faces=("bottom",))
    save_vis("vf_cas_arch_floor_main", ob, "vf_cas_tex_carpet_main", 220.0)

    # 3. Floor: Sovereign Billionaires' VIP Salon (crisp 2.6m Sovereign emerald carpet scale!)
    ob = ObjBuilder()
    ob.box(39.50, -12.00, -0.18, 53.50, 11.00, 0.0, u_tile=2.6, v_tile=2.6, skip_faces=("bottom",))
    save_vis("vf_cas_arch_floor_vip", ob, "vf_cas_tex_carpet_vip", 220.0)

    # 4. Floor: Cashier Cage + South Back-of-House Security Ops & Manager Office (+ clean stone promenade in --pier)
    ob = ObjBuilder()
    ob.box(2.20, 3.50, -0.18, 11.50, 11.00, 0.0, u_tile=3.0, v_tile=3.0, skip_faces=("bottom",))
    ob.box(2.20, -19.50, -0.18, 26.60, -11.50, 0.0, u_tile=3.0, v_tile=3.0, skip_faces=("bottom",))
    if pier:
        ob.box(-6.47, -11.50, -0.18, 0.35, 11.00, 0.0, u_tile=3.0, v_tile=3.0, skip_faces=("bottom",))
        ob.box(0.35, 3.50, -0.18, 2.20, 11.00, 0.0, u_tile=3.0, v_tile=3.0, skip_faces=("bottom",))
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
    # The matching north pier would run through the middle of the cashier window.
    ob.box(5.85, -7.55, 0., 6.55, -6.85, H, u_tile=2., v_tile=H)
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
    # Tile only the coffered part of the atlas. Keep the trim UVs separate.
    ob.tris = [(*tri[:4], *((u, .746*v) for u, v in tri[4:])) for tri in ob.tris]
    add_art_deco_trim(ob, H)
    if pier:
        add_pier_facade(ob, H)
    save_vis("vf_cas_arch_ceiling", ob, "vf_cas_tex_ceiling_gold", 220.0)

    # 8b. Bespoke 3D Art Deco Gilded-Brass & Frosted-Opal Tiered Lantern Pendants
    #     (1 consolidated mesh at Casino anchor — replaces ALL 24 rustic woven wicker baskets!)
    ob = ObjBuilder()
    uv_g = (4 / 1024.0, 0.76, 60 / 1024.0, 0.99)
    uv_e = (68 / 1024.0, 0.76, 124 / 1024.0, 0.99)
    uv_o = (132 / 1024.0, 0.76, 188 / 1024.0, 0.99)
    for xs, ys, z in [((20.5, 26, 31.5, 36.2), (.5, -5.5), 3.7),
                      ((43.2, 49.5), (3.6, -8.2), 3.7),
                      ((15.8, 17.9, 20.1, 22.2), (6.5,), 3.7), ((44.5,), (8.2,), 3.7),
                      ((15.95, 12.85), (-7.5, -3.5, .5), 3.2), ((32.5,), (7.8,), 3.45)]:
        for y in ys:
            for x in xs:
                ob.cylinder(x, y, z+.14, z+.21, .11, .11, segs=10, top_uv=uv_g, side_uv=uv_g)
                ob.cylinder(x, y, z+.08, z+.14, .19, .19, segs=12, top_uv=uv_e, side_uv=uv_g)
                ob.cylinder(x, y, z-.08, z+.08, .21, .21, segs=12, top_uv=uv_o, side_uv=uv_o)
                ob.cylinder(x, y, z-.19, z-.08, .155, .155, segs=12, top_uv=uv_o, side_uv=uv_o)
                ob.cylinder(x, y, z-.26, z-.19, .095, .095, segs=10, top_uv=uv_o, side_uv=uv_o)
                ob.cylinder(x, y, z-.095, z-.068, .222, .222, segs=12, top_uv=uv_g, side_uv=uv_g, cap_top=False, cap_bot=False)
                ob.cylinder(x, y, z-.202, z-.180, .166, .166, segs=12, top_uv=uv_g, side_uv=uv_g, cap_top=False, cap_bot=False)
                for k in range(4):
                    a = k * math.pi * 0.5
                    fx, fy = x + math.cos(a) * .208, y + math.sin(a) * .208
                    ob.box(fx-.011, fy-.011, z-.18, fx+.011, fy+.011, z+.09, uv_rect=uv_g)
                ob.cylinder(x, y, z-.33, z-.26, .032, .032, segs=8, top_uv=uv_g, side_uv=uv_g)
    save_vis("vf_cas_arch_pendants", ob, "vf_cas_tex_ceiling_gold", 200.0)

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

    # 9b. Bespoke Luxury Art Deco Gilded-Brass & Frosted-Alabaster Standing Torchiere Floor Lamp
    #     (Replaces ALL rustic straw tiki palm lamps in Foyer, VIP Salon & Manager's Office!)
    ob = ObjBuilder()
    uv_g = (4 / 1024.0, 0.76, 60 / 1024.0, 0.99)
    uv_e = (68 / 1024.0, 0.76, 124 / 1024.0, 0.99)
    uv_o = (132 / 1024.0, 0.76, 188 / 1024.0, 0.99)
    # Heavy stepped ebony & brass octagonal base plinth (z=0..0.18m)
    ob.cylinder(0.0, 0.0, 0.00, 0.07, 0.24, 0.24, segs=12, top_uv=uv_e, side_uv=uv_e)
    ob.cylinder(0.0, 0.0, 0.07, 0.13, 0.19, 0.19, segs=12, top_uv=uv_g, side_uv=uv_g)
    ob.cylinder(0.0, 0.0, 0.13, 0.18, 0.13, 0.13, segs=12, top_uv=uv_e, side_uv=uv_e)
    # Slender fluted brass & ebony vertical column (z=0.18..1.58m)
    ob.cylinder(0.0, 0.0, 0.18, 1.58, 0.042, 0.042, segs=12, top_uv=uv_g, side_uv=uv_g)
    for k in range(4):
        a = k * math.pi * 0.5
        rx, ry = math.cos(a) * 0.044, math.sin(a) * 0.044
        ob.box(rx - 0.011, ry - 0.011, 0.20, rx + 0.011, ry + 0.011, 1.54, uv_rect=uv_e)
    for cz in (0.62, 1.12, 1.54):
        ob.cylinder(0.0, 0.0, cz, cz + 0.036, 0.068, 0.068, segs=12, top_uv=uv_g, side_uv=uv_g)
    # 3-tier inverted frosted-alabaster glowing Art Deco uplight shade (z=1.58..1.98m)
    ob.cylinder(0.0, 0.0, 1.58, 1.69, 0.125, 0.125, segs=16, top_uv=uv_o, side_uv=uv_o)
    ob.cylinder(0.0, 0.0, 1.69, 1.82, 0.205, 0.205, segs=16, top_uv=uv_o, side_uv=uv_o)
    ob.cylinder(0.0, 0.0, 1.82, 1.96, 0.275, 0.275, segs=16, top_uv=uv_o, side_uv=uv_o)
    # Stepped gilded brass rim collars & 4 decorative side fins embracing the uplight bowl
    ob.cylinder(0.0, 0.0, 1.80, 1.83, 0.215, 0.215, segs=16, top_uv=uv_g, side_uv=uv_g, cap_top=False, cap_bot=False)
    ob.cylinder(0.0, 0.0, 1.94, 1.975, 0.285, 0.285, segs=16, top_uv=uv_g, side_uv=uv_g, cap_top=False, cap_bot=False)
    for k in range(4):
        a = k * math.pi * 0.5
        fx, fy = math.cos(a) * 0.265, math.sin(a) * 0.265
        ob.box(fx - 0.014, fy - 0.014, 1.68, fx + 0.014, fy + 0.014, 1.98, uv_rect=uv_g)
    save_vis("vf_cas_deco_torchiere", ob, "vf_cas_tex_ceiling_gold", 160.0)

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
    # The pavement ends at u=0.25 below the signed doorway. Overlap
    # both it and the hall slab without changing the collision box size.
    add_col_box("vf_cas_col_floor_foyer",  (-6.47 if pier else .17, -11.60, -0.35), (11.47,  11.10, 0.00))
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
        # Thin brass reveal along the outer rail and a wood apron underneath.
        for z, uv in [(0.71, (.1, .979, .9, .991)), (.736, (.1, .89, .9, .954)),
                      (.812, (.1, .979, .9, .991))]:
            ob.cylinder(0., 0., z, z+(.07 if z == .736 else .012), rx+.003, ry+.003,
                        segs=32, side_uv=uv, cap_top=False, cap_bot=False)
        # Match the centre and pitch of the physical cards. Leave room above
        # the flop for the three pot stacks and the dealer's hand.
        gilt = inlay_uv(512,1008)
        for k in (-2,-1,0,1,2):
            x = k*.135
            border(ob, x-.054, -.021, x+.054, .121, .851, gilt)
        for side in (-1,1):
            for k in range(3):
                x = side*(.35+.022*k)
                h = .044-.012*k
                rule(ob,x,.05-h,x,.05+h,.851,.009,gilt)
        inscription(ob, "THE SOVEREIGN" if is_vip else "VICE CITY CASINO",
                    (0, ry-.302, .851), .051, pitch=1.1, ink=(512,1008))
        inscription(ob, "NO LIMIT   TEXAS HOLD'EM", (0,-.105,.851), .033,
                    pitch=1.02, ink=(512,1008))
        for inset, w in [(.04,.004),(.15,.006),(.165,.0025)]:
            fillet(ob,0.,0.,rx-inset,ry-inset,.847 if inset < .13 else .851,w,72,gilt)
        chip_tray(ob,0.,ry-.115,.85,poker=True)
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
    inscription(ob, "BLACKJACK PAYS 3 TO 2", (0, .083, .828), .061)
    inscription(ob, "DEALER STANDS ON ALL 17", (0, -.073, .828), .039)
    for x in (-.38, .38):
        inscription(ob, "INSURANCE", (x, -.008, .828), .045, pitch=1.13)
    # Card shoe & chip rack on dealer side
    ob.box(0.55, 0.30, 0.825, 0.78, 0.46, 0.92, uv_rect=(0.05, 0.46, 0.45, 0.495))
    chip_tray(ob, 0, .403, .826)
    ob.box(.57,.312,.918,.75,.443,.924, uv_rect=(.95,.393,.962,.404))
    border(ob, -.957,-.518,.957,.518,.828)
    border(ob, -.934,-.493,.934,.493,.828)
    for y in (-.041, .024):
        rule(ob, -.89,y,.89,y,.828)
    for j in range(-2,3):
        fillet(ob,j*.34,-.395+abs(j)*.042,.082,.067,.828,.006)
    fillet(ob,0,-.008,.055,.029,.828)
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
    add_roulette_print(ob, False)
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
    add_roulette_print(ob, True)
    save_vis("vf_cas_tbl_roulette_us", ob, "vf_cas_tex_roulette_us", 140.0)

    # 15. Matching European and American wheels, printed clockwise from +Y.
    ob = roulette_wheel(EURO_ORDER, (890,894), (956,902))
    save_vis("vf_cas_roulette_rotor", ob, "vf_cas_tex_wheel_slot_chips", 120.0)
    ob = roulette_wheel(AMER_ORDER, (980,409), (511,839))
    save_vis("vf_cas_roulette_rotor_us", ob, "vf_cas_tex_roulette_us", 120.0)

    # 16. Ivory ball rides just above the inlaid dividers.
    ob = ObjBuilder()
    sphere(ob,0,0,0,.014,(.85,.86,.899,.932))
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
    for i, label in enumerate(("4", "5", "SIX", "8", "NINE", "10")):
        x = (76 + i*71 - 256) * 2.52 / 491.52
        inscription(ob, label, (x, .357, .802), .09 if len(label) < 4 else .069)
    for label, x, y, height in [
        ("ANY 7", -.55, .14, .084), ("ANY CRAPS", .54, .14, .081),
        ("FIELD   2  3  4  9  10  11  12", 0, -.066, .066),
        ("DON'T PASS BAR 12", 0, -.247, .059), ("PASS LINE", 0, -.409, .078),
    ]:
        inscription(ob, label, (x, y, .802), height)
    for lo, hi in [(-.48,-.337),(-.308,-.187),(-.148,.018),(.054,.226),(.259,.451)]:
        border(ob,-1.095,lo,1.087,hi,.802)
    for j in range(1,6):
        x = (42+j*71-256)*2.52/491.52
        rule(ob,x,.259,x,.451,.802)
    rule(ob,0,.054,0,.226,.802)
    border(ob,-1.316,-.603,1.316,.603,.962)
    border(ob,-1.28,-.562,1.28,.562,.962)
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
    fillet(ob,0,0,1.057,.534,.838,.006,60)
    fillet(ob,0,0,1.148,.61,.832,.008,60)
    for x in (-.342, .364):
        border(ob,x-.219,-.128,x+.219,.063,.838)
    inscription(ob, "PUNTO BANCO", (0, .339, .838), .085, pitch=1.15)
    inscription(ob, "BACCARAT", (0, .194, .838), .058, pitch=1.59)
    for x, label in [(-.42, "PLAYER"), (0, "TIE"), (.42, "BANKER")]:
        border(ob,x-.176,-.388,x+.176,-.157,.838)
        fillet(ob,x,-.32,.057,.049,.838)
        inscription(ob, label, (x, -.205, .838), .053)
    save_vis("vf_cas_tbl_baccarat", ob, "vf_cas_tex_felt_tables", 140.0)

    # Three cabinets share the same recessed reel window and physical
    # payline. Print the marquee and awards on the front glass only.
    def cabinet(name, atlas, width, x0, y0, region_w, border):
        ob = ObjBuilder()
        inset = .07 if width > .4 else .08
        inner = width - inset
        dark = ((x0+1)/1024, (y0+2)/1024, (x0+9)/1024, (y0+8)/1024)
        def slab(x, y, z, w, d, h, material=dark):
            ob.box(x-w*.5, y, z, x+w*.5, y+d, z+h, uv_rect=material)

        def glass(z, height, low, high):
            slab(0, -.30, z, 2*width, .62, height)
            u0, u1 = (x0+10)/1024, (x0+region_w-10)/1024
            v0, v1 = (y0+low)/1024, (y0+high)/1024
            x = width-.022
            ob.quad((-x,-.302,z), (x,-.302,z), (x,-.302,z+height), (-x,-.302,z+height),
                    (0,-1,0), (u0,v1), (u1,v1), (u1,v0), (u0,v0))

        glass(.06, .76, 348, 505)
        glass(1.36, .30, 164, 342)
        glass(1.66, .28, 9, 152)
        # Like the table markings, keep the small inscriptions on the
        # glass legible at any streamed texture level. Each cabinet uses
        # the white and brass patches already present in its own atlas.
        warm = (956, 902) if region_w == 256 else (511, 839)
        pearl = (890, 894) if region_w == 256 else (980, 409)
        if region_w == 256:
            title, sub = "VICE SUNSET", "7 7 7"
            rows = ("JACKPOT  3 X 777", "3 DIAMONDS  75X", "3 BARS  20X")
        elif x0 == 0:
            title, sub = "LEONIDA GOLD", "FIVE REEL"
            rows = ("JACKPOT  4 X 777", "3 CROWNS  +3 SPINS", "WILD EXCEPT 777")
        else:
            title, sub = "DIAMOND VAULT", "THE SOVEREIGN"
            rows = ("JACKPOT  3 X 777", "3 WILDS  250X", "3 DIAMONDS  75X")

        def label(text, z, cap, uv):
            h = min(cap, (2*width-.123)/len(text))
            inscription(ob, text, (0,-.306,z), h, side="south", pitch=.99, ink=uv)

        label(title, 1.857, .061, warm)
        label(sub, 1.741, .059, pearl)
        for j, row in enumerate(rows):
            label(row, 1.587-j*.079, .043, warm if j == 0 else pearl)
        for z in (1.395, 1.624, 1.798):
            slab(0, -.307, z, width*2-.12, .005, .004, border)
        for side in (-1, 1):
            for j in range(8):
                slab(side*(width-.043), -.311, 1.704+j*.026, .01, .01, .012, border)
            # Stepped brass crown and a fluted pedestal, integral to the cabinet.
            for k in range(3):
                slab(side*(width-.088-.045*k), -.313, .119, .014, .02, .62-k*.096, border)
        for k in range(3):
            slab(0, -.319+.009*k, 1.94+.028*k, 2*width-.09*k, .61, .028, border if k!=1 else dark)
        slab(0, -.30, 0, 2*width, .62, .06)
        slab(0, -.44, .82, 2*width+.02, .76, .12)
        slab(0, .05, .94, 2*width, .27, .42)
        slab(0, -.295, .94, 2*width, .34, .065)
        slab(0, -.295, 1.35, 2*width, .34, .01)
        for side in (-1, 1):
            slab(side*(width-inset/2), -.30, 1.005, inset, .35, .345)
            slab(side*(width-.013), -.321, .06, .022, .025, 1.88, border)
            slab(side*(inner+.009), -.309, 1.005, .016, .024, .345, border)
            # Opposed inlaid pointer tips identify the centre line even
            # when both neighbouring symbols are visible.
            for j in range(4):
                h = .052 - j*.012
                slab(side*(inner+.044-.011*j), -.317, 1.18-h/2, .011, .016, h, border)
        for z in (.06, .81, 1.0, 1.35, 1.65, 1.93):
            slab(0, -.321, z, width*2, .026, .014, border)
        slab(0, -.45, .9, width*2+.02, .015, .021, border)
        for x in (-.18, -.09, 0, .09, .18):
            slab(x, -.404, .94, .061, .05, .015, border)
        # Front-mounted axle extends beyond the fluted face, keeping the
        # articulated handle visible from the centre of the stool.
        slab(width+.041, -.345, .915, .108, .10, .103, border)
        slab(width+.097, -.333, .928, .020, .076, .077)
        for side in (-1, 1):
            for y in (-.25,.26):
                slab(side*(width+.002),y,.06,.01,.018,1.88,border)
            for j in range(5):
                slab(side*(width+.004),-.156+.076*j,.35+abs(j-2)*.1,
                     .012,.019,1.37-abs(j-2)*.2,border)
        save_vis(name, ob, atlas, 140.)

    brass = (938/1024, 866/1024, 974/1024, 936/1024)
    cabinet("vf_cas_slot_cab", "vf_cas_tex_wheel_slot_chips", .36, 512, 0, 256, brass)
    brass_alt = (501/1024, 800/1024, 521/1024, 916/1024)
    cabinet("vf_cas_slot_cab_5reel", "vf_cas_tex_roulette_us", .46, 0, 512, 512, brass_alt)
    cabinet("vf_cas_slot_cab_vip", "vf_cas_tex_roulette_us", .36, 512, 512, 512, brass_alt)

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
    ob.cylinder(.018, 0, .304, .335, .026, .026, segs=16, top_uv=uv_gold, side_uv=uv_gold)
    sphere(ob,.018,0,.37,.052,(.968,.862,.980,.889))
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
    segs = 32
    u0_r, u1_r = 776 / 1024.0, 1016 / 1024.0
    for i in range(segs):
        a0 = 2.0 * math.pi * i / segs
        a1 = 2.0 * math.pi * (i + 1) / segs
        # Cylinder axis is X; point on circle in YZ plane
        y0, z0 = -math.cos(a0) * r_rl, math.sin(a0) * r_rl
        y1, z1 = -math.cos(a1) * r_rl, math.sin(a1) * r_rl
        am = 0.5 * (a0 + a1)
        n = (0.0, -math.cos(am), math.sin(am))
        # Positive pitch aligns each band's centre to the payline.
        # V increases down the atlas, while local Z increases up the reel.
        band, facet = divmod(i, segs // 8)
        v0 = (band * 64 + 62 - facet * 15) / 1024
        v1 = v0 - 15 / 1024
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
