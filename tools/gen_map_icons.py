# Generates crisp, anti-aliased 128x128 GTA VI art-direction map & minimap PNG icons
# Supersampled at 512x512 -> Lanczos downsampled to 128x128 for razor-sharp edges.
import math
import os
from PIL import Image, ImageDraw

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src", "assets", "icons")
os.makedirs(OUT_DIR, exist_ok=True)

S = 512  # 4x supersample


def make_badge(bg_rgb, ring_rgb, draw_glyph_fn):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Soft outer shadow
    d.ellipse((18, 22, S - 18, S - 14), fill=(0, 0, 0, 125))
    # Main dark obsidian disc with subtle rim
    d.ellipse((24, 24, S - 24, S - 24), fill=(*bg_rgb, 255), outline=(*ring_rgb, 255), width=22)
    # Subtle inner hairline
    d.ellipse((50, 50, S - 50, S - 50), outline=(255, 255, 255, 45), width=6)
    draw_glyph_fn(d)
    return img.resize((128, 128), Image.Resampling.LANCZOS)


W = (248, 250, 255, 255)
DARK = (16, 20, 30, 255)


def glyph_luxury_car(d):
    # Sleek low-slung supercar silhouette + crown diamond above
    d.polygon([(115, 290), (145, 232), (225, 212), (318, 214), (378, 252), (402, 290), (392, 316), (122, 316)], fill=W)
    # Cabin glass cutout
    d.polygon([(182, 244), (235, 226), (308, 228), (344, 252), (186, 252)], fill=DARK)
    # Wheels
    for cx in (176, 336):
        d.ellipse((cx - 34, 286, cx + 34, 354), fill=DARK, outline=W, width=10)
        d.ellipse((cx - 12, 308, cx + 12, 332), fill=W)
    # Luxury diamond star on top
    d.polygon([(256, 132), (274, 162), (304, 174), (274, 186), (256, 208), (238, 186), (208, 174), (238, 162)], fill=(255, 214, 102, 255))


def glyph_street_car(d):
    # Classic boxy muscle coupe silhouette
    d.polygon([(110, 296), (122, 248), (185, 244), (218, 198), (314, 198), (350, 244), (400, 252), (402, 302), (112, 302)], fill=W)
    d.polygon([(224, 212), (306, 212), (332, 244), (198, 244)], fill=DARK)
    for cx in (178, 338):
        d.ellipse((cx - 34, 272, cx + 34, 340), fill=DARK, outline=W, width=10)
        d.ellipse((cx - 11, 295, cx + 11, 317), fill=W)


def glyph_moto(d):
    # Sport motorcycle silhouette
    for cx in (162, 354):
        d.ellipse((cx - 46, 268, cx + 46, 360), fill=DARK, outline=W, width=14)
        d.ellipse((cx - 12, 302, cx + 12, 326), fill=W)
    # Frame, fairing & tail
    d.polygon([(148, 254), (222, 232), (294, 204), (346, 196), (366, 230), (318, 278), (234, 296), (192, 270)], fill=W)
    d.line([(296, 202), (324, 174), (352, 182)], fill=W, width=14)
    d.line([(326, 224), (354, 314)], fill=W, width=14)


def glyph_yacht(d):
    # Multi-deck superyacht profile + calm wave line
    d.polygon([(96, 286), (416, 286), (378, 338), (126, 338)], fill=W)
    d.polygon([(148, 286), (176, 232), (340, 232), (374, 286)], fill=W)
    d.polygon([(192, 232), (218, 188), (304, 188), (322, 232)], fill=W)
    # Dark panoramic windows
    d.rectangle((184, 248, 328, 268), fill=DARK)
    d.rectangle((222, 202, 292, 218), fill=DARK)
    # Radar mast
    d.line([(256, 188), (256, 146)], fill=W, width=10)
    d.line([(236, 160), (276, 160)], fill=W, width=8)
    # Wave ribbon
    d.arc((110, 344, 210, 386), 195, 345, fill=(140, 235, 255, 255), width=12)
    d.arc((206, 344, 306, 386), 195, 345, fill=(140, 235, 255, 255), width=12)
    d.arc((302, 344, 402, 386), 195, 345, fill=(140, 235, 255, 255), width=12)


def glyph_boat(d):
    # Clean nautical anchor emblem for small craft & marinas
    d.ellipse((232, 130, 280, 178), outline=W, width=14)
    d.line([(256, 176), (256, 366)], fill=W, width=20)
    d.line([(186, 216), (326, 216)], fill=W, width=18)
    d.arc((140, 238, 372, 376), 12, 168, fill=W, width=22)
    d.polygon([(130, 310), (168, 288), (156, 336)], fill=W)
    d.polygon([(382, 310), (344, 288), (356, 336)], fill=W)


def glyph_plane(d):
    # Sleek top-down executive jet silhouette
    d.polygon([(256, 114), (276, 160), (276, 338), (256, 372), (236, 338), (236, 160)], fill=W)
    d.polygon([(256, 210), (402, 278), (402, 306), (272, 266), (240, 266), (110, 306), (110, 278)], fill=W)
    d.polygon([(256, 326), (326, 364), (326, 384), (256, 360), (186, 384), (186, 364)], fill=W)


def glyph_airfield(d):
    # Helicopter / bush aviation emblem
    d.line([(114, 174), (398, 174)], fill=W, width=16)
    d.line([(256, 174), (256, 218)], fill=W, width=16)
    d.rounded_rectangle((176, 214, 336, 304), radius=38, fill=W)
    d.rounded_rectangle((196, 232, 272, 272), radius=14, fill=DARK)
    d.line([(330, 248), (404, 238)], fill=W, width=16)
    d.line([(402, 212), (402, 264)], fill=W, width=12)
    d.line([(164, 340), (348, 340)], fill=W, width=14)
    d.line([(212, 302), (204, 340)], fill=W, width=12)
    d.line([(300, 302), (308, 340)], fill=W, width=12)


def glyph_realty_lux(d):
    # Modern luxury villa roof + diamond accent
    d.polygon([(112, 244), (256, 134), (400, 244), (372, 244), (256, 158), (140, 244)], fill=W)
    d.rectangle((146, 244, 366, 362), fill=W)
    d.rectangle((226, 286, 286, 362), fill=DARK)
    d.rectangle((168, 264, 210, 302), fill=DARK)
    d.rectangle((302, 264, 344, 302), fill=DARK)
    d.polygon([(256, 182), (274, 206), (256, 230), (238, 206)], fill=(255, 214, 102, 255))


def glyph_realty(d):
    # Clean safehouse / starter home emblem
    d.polygon([(118, 256), (256, 146), (394, 256)], fill=W)
    d.rectangle((156, 248, 356, 362), fill=W)
    d.rectangle((230, 286, 282, 362), fill=DARK)


def glyph_hotel(d):
    # Crisp bed + headboard emblem (universally readable hotel/sleep icon!)
    d.rectangle((114, 194, 140, 354), fill=W)
    d.rectangle((372, 256, 398, 354), fill=W)
    d.rectangle((114, 286, 398, 326), fill=W)
    d.rounded_rectangle((152, 232, 224, 276), radius=18, fill=W)
    d.rounded_rectangle((236, 236, 364, 278), radius=20, fill=W)
    # Moon & star accent
    d.ellipse((306, 136, 362, 192), fill=(255, 214, 102, 255))
    d.ellipse((324, 128, 376, 180), fill=(24, 30, 48, 255))


def glyph_pet(d):
    # Clean animal paw print
    d.ellipse((194, 244, 318, 352), fill=W)
    toes = [(164, 216, 34), (222, 174, 34), (290, 174, 34), (348, 216, 34)]
    for cx, cy, r in toes:
        d.ellipse((cx - r, cy - r * 1.15, cx + r, cy + r * 1.15), fill=W)


def glyph_garage(d):
    # Clean garage arch + shutter lines
    d.polygon([(116, 226), (256, 136), (396, 226), (396, 358), (356, 358), (356, 244), (156, 244), (156, 358), (116, 358)], fill=W)
    for y in (264, 294, 324, 350):
        d.rectangle((176, y, 336, y + 14), fill=W)


def glyph_exotic(d):
    # Stylized panther/paw with amber claw ring for Exotic Sanctuary
    d.ellipse((194, 250, 318, 354), fill=(255, 214, 102, 255))
    toes = [(164, 218, 32), (222, 176, 32), (290, 176, 32), (348, 218, 32)]
    for cx, cy, r in toes:
        d.ellipse((cx - r, cy - r * 1.15, cx + r, cy + r * 1.15), fill=W)


ICONS = {
    "luxury_car": ((24, 18, 32), (255, 92, 138), glyph_luxury_car),
    "street_car": ((28, 22, 20), (232, 122, 93), glyph_street_car),
    "moto":       ((26, 18, 30), (255, 92, 138), glyph_moto),
    "yacht":      ((14, 28, 40), (46, 204, 232), glyph_yacht),
    "boat":       ((14, 30, 38), (46, 204, 232), glyph_boat),
    "plane":      ((32, 26, 14), (245, 182, 66), glyph_plane),
    "airfield":   ((30, 26, 16), (245, 182, 66), glyph_airfield),
    "realty_lux": ((14, 32, 26), (56, 214, 154), glyph_realty_lux),
    "realty":     ((16, 30, 24), (56, 214, 154), glyph_realty),
    "hotel":      ((24, 30, 48), (156, 136, 255), glyph_hotel),
    "pet_shop":   ((28, 22, 18), (245, 182, 66), glyph_pet),
    "pet_exotic": ((34, 18, 18), (236, 98, 72), glyph_exotic),
    "garage":     ((20, 24, 34), (168, 186, 214), glyph_garage),
    "pet_active": ((18, 34, 28), (56, 214, 154), glyph_pet),
}

for name, (bg, ring, fn) in ICONS.items():
    out = os.path.join(OUT_DIR, f"{name}.png")
    make_badge(bg, ring, fn).save(out, "PNG")
    print(f"Generated {name}.png")

print(f"Done: {len(ICONS)} custom 128x128 GTA VI map icons generated.")
