"""Generates cohesive circular 256x256 GTA VI phone app icons matching the native Sunshine garage icon grammar.

Design grammar matched 1:1 against GTA VI's built-in `sunshine/icon.png`:
  - Full circular silhouette with crisp transparent exterior (matches every native circular phone tile)
  - Thick midnight-navy `#1D1B36` outer circular border (outer radius 0.492, inner circle radius 0.348)
  - Inner circular Vice sunset / coastal gradient disc with iconic horizontal synthwave stripes along the lower third
  - Crisp, centered, high-contrast ivory-white emblem silhouette (House, Sports Coupe, Sailboat/Yacht, Aircraft)
"""
import math
import os
from PIL import Image, ImageDraw

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPS_ROOT = os.path.join(REPO_ROOT, "src", "phone", "apps")
ASSETS_DIR = os.path.join(REPO_ROOT, "src", "assets", "icons")

NAVY = (29, 27, 54)       # Exact #1D1B36 midnight navy ring from sunshine/icon.png
IVORY = (252, 250, 246)


def lerp_rgb(a, b, t):
    return (
        int(round(a[0] + (b[0] - a[0]) * t)),
        int(round(a[1] + (b[1] - a[1]) * t)),
        int(round(a[2] + (b[2] - a[2]) * t)),
    )


def make_sunshine_base(size, grad_top, grad_mid, grad_bot, stripe_bands=True):
    """Creates the exact Sunshine circular badge base (midnight-navy ring + vibrant striped inner circle)."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    cx = cy = size / 2.0
    r_outer = size * 0.492
    r_inner = size * 0.352
    aa = 2.0

    y_min = cy - r_inner
    y_max = cy + r_inner

    # Exact Sunshine-inspired horizontal navy stripe cutouts in the lower third of the inner circle
    stripes = []
    if stripe_bands:
        stripes = [
            (cy + r_inner * 0.20, cy + r_inner * 0.31),
            (cy + r_inner * 0.47, cy + r_inner * 0.59),
            (cy + r_inner * 0.74, cy + r_inner * 0.87),
        ]

    for y in range(size):
        t = max(0.0, min(1.0, (y - y_min) / max(1.0, y_max - y_min)))
        if t < 0.52:
            col = lerp_rgb(grad_top, grad_mid, t / 0.52)
        else:
            col = lerp_rgb(grad_mid, grad_bot, (t - 0.52) / 0.48)
        in_stripe = any(s0 <= y <= s1 for (s0, s1) in stripes)
        for x in range(size):
            d = math.hypot(x - cx, y - cy)
            if d > r_outer:
                continue
            alpha = 255
            if d > r_outer - aa:
                alpha = max(0, min(255, int(round((r_outer - d) / aa * 255))))
            if d <= r_inner - aa:
                rgb = NAVY if in_stripe else col
                px[x, y] = (*rgb, alpha)
            elif d <= r_inner:
                blend = (d - (r_inner - aa)) / aa
                base_c = NAVY if in_stripe else col
                rgb = lerp_rgb(base_c, NAVY, blend)
                px[x, y] = (*rgb, alpha)
            else:
                px[x, y] = (*NAVY, alpha)
    return img, cx, cy, r_inner


def clip_to_inner_circle(base, fg, cx, cy, r_inner):
    S = base.size[0]
    mask = Image.new("L", (S, S), 0)
    md = ImageDraw.Draw(mask)
    r = r_inner - 1.5
    md.ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
    out = base.copy()
    out.paste(fg, (0, 0), mask)
    return out


def save_icon(img_hi, app_folder, legacy_asset_name=None):
    out = img_hi.resize((256, 256), Image.Resampling.LANCZOS)
    dst = os.path.join(APPS_ROOT, app_folder, "icon.png")
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    out.save(dst, "PNG")
    if legacy_asset_name:
        os.makedirs(ASSETS_DIR, exist_ok=True)
        out.save(os.path.join(ASSETS_DIR, legacy_asset_name), "PNG")
    print(f"Generated circular icon: {dst}")


def build_realty_icon():
    S = 1024
    # Warm Vice golden-peach -> sunset coral -> rose pink (harmonized with Sunshine!)
    base, cx, cy, r_in = make_sunshine_base(
        S,
        grad_top=(255, 206, 86),
        grad_mid=(248, 132, 66),
        grad_bot=(232, 74, 122),
        stripe_bands=True,
    )
    fg = base.copy()
    d = ImageDraw.Draw(fg)

    # Bold modern Vice Villa silhouette sitting cleanly above the striped horizon
    # Subtle navy outline halo so the white silhouette pops razor-sharp against the golden sun
    def draw_house(pad, col):
        # Pitched roof chevron
        d.polygon(
            [
                (278 - pad, 492 + pad * 0.5),
                (512, 314 - pad),
                (746 + pad, 492 + pad * 0.5),
                (694 + pad, 492 + pad * 0.5),
                (512, 356 - pad * 0.5),
                (330 - pad, 492 + pad * 0.5),
            ],
            fill=col,
        )
        # Main villa facade
        d.rounded_rectangle([344 - pad, 474, 680 + pad, 658 + pad], radius=16, fill=col)

    draw_house(12, (*NAVY, 255))
    draw_house(0, (*IVORY, 255))

    # Crisp architectural navy door & twin windows
    d.rounded_rectangle([476, 548, 548, 658], radius=10, fill=(*NAVY, 255))
    d.rounded_rectangle([380, 526, 446, 584], radius=8, fill=(*NAVY, 255))
    d.rounded_rectangle([578, 526, 644, 584], radius=8, fill=(*NAVY, 255))

    img = clip_to_inner_circle(base, fg, cx, cy, r_in)
    save_icon(img, "leonida-realty", "phone_realty.png")


def build_motors_icon():
    S = 1024
    # Electric Vice sunset coral -> magenta -> deep twilight violet
    base, cx, cy, r_in = make_sunshine_base(
        S,
        grad_top=(255, 118, 134),
        grad_mid=(224, 68, 138),
        grad_bot=(132, 54, 152),
        stripe_bands=True,
    )
    fg = base.copy()
    d = ImageDraw.Draw(fg)

    def draw_car(pad, col):
        # Sleek coupe roofline
        d.polygon(
            [(326 - pad, 486), (404 - pad * 0.4, 386 - pad), (620 + pad * 0.4, 386 - pad), (698 + pad, 486)],
            fill=col,
        )
        # Wide sculpted front body
        d.rounded_rectangle([264 - pad, 476 - pad * 0.4, 760 + pad, 606 + pad * 0.6], radius=38, fill=col)
        # Wide stance tires
        d.rounded_rectangle([294 - pad * 0.5, 584, 376 + pad * 0.5, 654 + pad], radius=18, fill=col)
        d.rounded_rectangle([648 - pad * 0.5, 584, 730 + pad * 0.5, 654 + pad], radius=18, fill=col)

    draw_car(12, (*NAVY, 255))
    draw_car(0, (*IVORY, 255))

    # Windshield cutout, aggressive front intake & crisp amber headlights
    d.polygon([(362, 476), (422, 406), (602, 406), (662, 476)], fill=(*NAVY, 255))
    d.rounded_rectangle([380, 536, 644, 584], radius=14, fill=(*NAVY, 255))
    d.rounded_rectangle([294, 514, 366, 544], radius=10, fill=(255, 206, 86, 255))
    d.rounded_rectangle([658, 514, 730, 544], radius=10, fill=(255, 206, 86, 255))

    img = clip_to_inner_circle(base, fg, cx, cy, r_in)
    save_icon(img, "leonida-motors", "phone_motors.png")


def build_marine_icon():
    S = 1024
    # Tropical Leonida Keys turquoise -> ocean teal -> deep marine blue
    base, cx, cy, r_in = make_sunshine_base(
        S,
        grad_top=(72, 224, 214),
        grad_mid=(28, 168, 198),
        grad_bot=(24, 98, 158),
        stripe_bands=True,
    )
    fg = base.copy()
    d = ImageDraw.Draw(fg)

    def draw_boat(pad, col):
        # Main jib + tall mainsail
        d.polygon([(520 - pad * 0.5, 294 - pad), (520 - pad * 0.5, 548 + pad), (702 + pad, 548 + pad)], fill=col)
        d.polygon([(488 + pad * 0.5, 362 - pad), (488 + pad * 0.5, 548 + pad), (324 - pad, 548 + pad)], fill=col)
        # Sleek hull
        d.polygon(
            [(276 - pad, 574 - pad * 0.4), (748 + pad, 574 - pad * 0.4), (694 + pad, 654 + pad), (330 - pad, 654 + pad)],
            fill=col,
        )

    draw_boat(12, (*NAVY, 255))
    draw_boat(0, (*IVORY, 255))
    # Subtle soft ice-blue tint on smaller foresail for depth
    d.polygon([(486, 370), (486, 544), (334, 544)], fill=(224, 246, 252, 255))

    img = clip_to_inner_circle(base, fg, cx, cy, r_in)
    save_icon(img, "leonida-marine")


def build_aviation_icon():
    S = 1024
    # Twilight Vice Sky: warm golden horizon -> vivid sunset orange -> royal dusk indigo
    base, cx, cy, r_in = make_sunshine_base(
        S,
        grad_top=(96, 154, 246),
        grad_mid=(166, 102, 216),
        grad_bot=(242, 126, 98),
        stripe_bands=True,
    )
    fg = base.copy()
    d = ImageDraw.Draw(fg)

    def draw_plane(pad, col):
        # Fuselage
        d.rounded_rectangle([476 - pad, 290 - pad, 548 + pad, 668 + pad], radius=36 + int(pad), fill=col)
        # Swept main wings
        d.polygon(
            [
                (512, 396 - pad),
                (758 + pad, 526 + pad * 0.5),
                (758 + pad, 578 + pad),
                (512, 492 + pad),
                (266 - pad, 578 + pad),
                (266 - pad, 526 + pad * 0.5),
            ],
            fill=col,
        )
        # Tail stabilizer
        d.polygon(
            [
                (512, 594 - pad * 0.5),
                (614 + pad, 646 + pad * 0.5),
                (614 + pad, 682 + pad),
                (512, 652 + pad),
                (410 - pad, 682 + pad),
                (410 - pad, 646 + pad * 0.5),
            ],
            fill=col,
        )

    draw_plane(12, (*NAVY, 255))
    draw_plane(0, (*IVORY, 255))

    img = clip_to_inner_circle(base, fg, cx, cy, r_in)
    save_icon(img, "leonida-aviation")


if __name__ == "__main__":
    build_realty_icon()
    build_motors_icon()
    build_marine_icon()
    build_aviation_icon()
    print("All 4 circular Sunshine-matched phone icons generated cleanly.")
