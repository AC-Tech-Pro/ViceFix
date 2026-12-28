import os
import math
from PIL import Image, ImageDraw

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src", "assets", "icons")

def make_gradient_circle(size, c_top, c_bot, ring_top, ring_bot):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    cx = cy = size / 2.0
    r_outer = size * 0.485
    r_inner = size * 0.422
    for y in range(size):
        t = y / float(size - 1)
        bg = (
            int(c_top[0] + (c_bot[0] - c_top[0]) * t),
            int(c_top[1] + (c_bot[1] - c_top[1]) * t),
            int(c_top[2] + (c_bot[2] - c_top[2]) * t),
        )
        rg = (
            int(ring_top[0] + (ring_bot[0] - ring_top[0]) * t),
            int(ring_top[1] + (ring_bot[1] - ring_top[1]) * t),
            int(ring_top[2] + (ring_bot[2] - ring_top[2]) * t),
        )
        for x in range(size):
            d = math.hypot(x - cx, y - cy)
            if d <= r_inner:
                px[x, y] = (*bg, 255)
            elif d <= r_outer:
                # smooth AA edge
                a = 255
                if d > r_outer - 2.0:
                    a = max(0, min(255, int((r_outer - d) / 2.0 * 255)))
                px[x, y] = (*rg, a)
    return img

def build_realty_icon():
    S = 1024
    # Deep Vice Navy sky -> Sunset Plum with warm golden-coral ring
    img = make_gradient_circle(S, (24, 22, 56), (62, 28, 72), (255, 198, 70), (240, 74, 126))
    d = ImageDraw.Draw(img)

    # Warm Vice sun glow behind villa
    sun_cx, sun_cy, sun_r = 512, 418, 200
    d.ellipse([sun_cx - sun_r, sun_cy - sun_r, sun_cx + sun_r, sun_cy + sun_r], fill=(255, 192, 68, 255))
    # Subtle retro sunset stripes cutting bottom of sun
    for y0 in (470, 505, 536):
        d.rectangle([sun_cx - sun_r, y0, sun_cx + sun_r, y0 + 13], fill=(42, 24, 64, 255))

    # Crisp modern Vice Waterfront Villa silhouette in bright ivory + teal accent
    # Main roof line
    d.polygon([(230, 530), (512, 318), (794, 530), (748, 530), (512, 356), (276, 530)], fill=(252, 250, 246, 255))
    # Villa body
    d.rounded_rectangle([296, 514, 728, 738], radius=16, fill=(250, 248, 244, 255))
    # Modern cantilevered upper deck bar
    d.rectangle([264, 512, 760, 540], fill=(38, 208, 174, 255))
    # Deep navy architectural glass windows & grand doorway
    d.rounded_rectangle([342, 570, 444, 650], radius=8, fill=(28, 25, 62, 255))
    d.rounded_rectangle([580, 570, 682, 650], radius=8, fill=(28, 25, 62, 255))
    d.rounded_rectangle([474, 592, 550, 738], radius=10, fill=(28, 25, 62, 255))
    # Warm golden window glow + doorknob
    d.rectangle([354, 582, 432, 638], fill=(255, 196, 84, 220))
    d.rectangle([592, 582, 670, 638], fill=(255, 196, 84, 220))
    d.ellipse([528, 666, 542, 680], fill=(255, 196, 84, 255))

    # Waterfront teal wave reflection bar underneath
    d.rounded_rectangle([254, 738, 770, 768], radius=14, fill=(38, 208, 174, 255))
    d.rounded_rectangle([340, 784, 684, 804], radius=10, fill=(38, 208, 174, 185))

    # Re-apply circular inner mask so nothing spills over the ring
    mask = Image.new("L", (S, S), 0)
    md = ImageDraw.Draw(mask)
    r_in = int(S * 0.422)
    md.ellipse([S//2 - r_in, S//2 - r_in, S//2 + r_in, S//2 + r_in], fill=255)
    base = make_gradient_circle(S, (24, 22, 56), (62, 28, 72), (255, 198, 70), (240, 74, 126))
    base.paste(img, (0, 0), mask)
    out = base.resize((256, 256), Image.Resampling.LANCZOS)
    out.save(f"{OUT_DIR}\\phone_realty.png")

def build_motors_icon():
    S = 1024
    # Sleek Vice Obsidian -> Midnight Cobalt with hot coral-to-amber motorsport ring
    img = make_gradient_circle(S, (18, 20, 36), (38, 18, 52), (255, 84, 134), (255, 186, 60))
    d = ImageDraw.Draw(img)

    # Subtle speed arc glow behind emblem
    d.arc([196, 196, 828, 828], start=195, end=345, fill=(255, 182, 58, 230), width=18)
    d.arc([234, 234, 790, 790], start=205, end=335, fill=(40, 212, 220, 200), width=10)

    # Bold sleek GT Supercar / Front-3/4 Motorsport Silhouette
    # Roof & cabin curve
    d.polygon([
        (296, 496), (390, 382), (634, 382), (728, 496)
    ], fill=(252, 252, 255, 255))
    # Tinted dark windshield cutout
    d.polygon([
        (338, 488), (412, 404), (612, 404), (686, 488)
    ], fill=(26, 28, 48, 255))
    # Lower muscular sculpted body
    d.rounded_rectangle([206, 488, 818, 636], radius=44, fill=(252, 252, 255, 255))
    # Lower aerodynamic splitter & intake grille
    d.rounded_rectangle([332, 562, 692, 616], radius=16, fill=(24, 24, 42, 255))
    # Glowing Vice coral-amber LED headlights
    d.polygon([(234, 522), (344, 540), (326, 566), (226, 548)], fill=(255, 188, 60, 255))
    d.polygon([(790, 522), (680, 540), (698, 566), (798, 548)], fill=(255, 188, 60, 255))
    # Glowing cyan grille accent bar
    d.rounded_rectangle([380, 582, 644, 598], radius=8, fill=(40, 214, 224, 255))
    # Wide rear tires underneath fenders
    d.rounded_rectangle([238, 616, 336, 686], radius=20, fill=(22, 22, 34, 255))
    d.rounded_rectangle([688, 616, 786, 686], radius=20, fill=(22, 22, 34, 255))

    # Dynamic coral speed underline (also evokes sea + sky wings for multi-class fleet!)
    d.polygon([(236, 728), (788, 728), (750, 756), (274, 756)], fill=(255, 78, 128, 255))
    d.polygon([(322, 774), (702, 774), (674, 796), (350, 796)], fill=(40, 214, 224, 220))

    # Re-apply circular inner mask
    mask = Image.new("L", (S, S), 0)
    md = ImageDraw.Draw(mask)
    r_in = int(S * 0.422)
    md.ellipse([S//2 - r_in, S//2 - r_in, S//2 + r_in, S//2 + r_in], fill=255)
    base = make_gradient_circle(S, (18, 20, 36), (38, 18, 52), (255, 84, 134), (255, 186, 60))
    base.paste(img, (0, 0), mask)
    out = base.resize((256, 256), Image.Resampling.LANCZOS)
    out.save(f"{OUT_DIR}\\phone_motors.png")

build_realty_icon()
build_motors_icon()
print("Generated phone_realty.png and phone_motors.png successfully.")
