"""Build the Sort it models that Kenney's Food Kit has no match for, in the kit's style.

Regenerate with `python3 tools/build_sort_it_models.py`; verify the files with
`python3 tools/build_sort_it_models.py --check`. Pure standard library, and the
output is deterministic.

The kit's look comes from three things, and this set copies all of them. Models
stand upright and use chunky 6-sided or 8-sided shapes with chamfers. Every
triangle shares one matte `colormap` material, and colour comes from UVs into
Kenney's atlas: each vertex samples a swatch by its height, so a body runs down
that swatch's gradient. Faces under SMOOTH_DEGREES apart share a normal, so
curves read soft while caps and chamfer edges stay crisp.

The geometry helpers and normalizer come from tools/build_models.py, which this
script only imports. Largest side 1.0, bounding-box centre at the origin, +Y up,
front +Z, the root node named after the item.

Bin colours follow CONAMA Resolution 275/2001: paper blue, plastic red, glass
green, metal yellow, organic brown. Easy's recyclable bin is white with the
recycling arrows and the four recyclable colours.
"""
from pathlib import Path
import json
import math
import struct
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_models as bm  # noqa: E402
from build_models import (  # noqa: E402
    Node, add, beveled_box, box, extrude, face_normal, length, lathe, lathe_mod, mul, normalize,
    teardrop, tube, xf,
)

ROOT = Path(__file__).resolve().parents[1] / "assets/models/sort_it"
ITEMS = [
    "newspaper", "cardboard_box", "egg_carton", "crumpled_paper", "notebook", "toilet_roll",
    "pet_bottle", "yogurt_cup", "shampoo_bottle", "plastic_bag", "detergent_bottle", "margarine_tub", "plastic_cap",
    "beer_bottle", "pickle_jar", "perfume_bottle",
    "foil_tray", "foil_ball", "crown_cap",
    "banana_peel", "apple_core", "tea_bag",
]
BINS = ["paper", "plastic", "glass", "metal", "organic", "recyclable"]
TRI_BUDGET = 1200
TAU = 2.0 * math.pi
SMOOTH_DEGREES = 50.0

ATLAS_SIZE = 512.0
SWATCH_WIDTH = 32.0
SWATCH_HEIGHT = 128.0
ROW_TOP = {"a": 128.0, "b": 256.0, "c": 384.0}

# name: (column, row) of a swatch in Kenney's colormap. Odd columns hold the gradients.
SWATCHES = {
    "paper": (15, "c"),
    "paper_side": (13, "c"),
    "ink": (6, "c"),
    "text": (9, "c"),
    "photo": (1, "a"),
    "kraft": (5, "b"),
    "kraft_dark": (3, "b"),
    "kraft_light": (7, "b"),
    "pulp": (13, "c"),
    "pulp_dark": (9, "c"),
    "pet": (3, "a"),
    "pet_cap": (1, "a"),
    "label_white": (14, "c"),
    "label_red": (15, "b"),
    "cup": (15, "c"),
    "cup_band": (1, "c"),
    "yogurt": (0, "c"),
    "foil": (13, "c"),
    "shampoo": (5, "a"),
    "drop": (0, "a"),
    "bag": (15, "c"),
    "bag_print": (9, "b"),
    "crumple": (14, "c"),
    "crumple_shade": (15, "c"),
    "crumple_print": (9, "c"),
    "foil_crumple": (13, "c"),
    "foil_crumple_dark": (9, "c"),
    "cover": (15, "b"),
    "detergent": (11, "b"),
    "butter": (10, "b"),
    "amber": (3, "b"),
    "gold": (11, "b"),
    "pickle": (9, "b"),
    "jar_glass": (3, "a"),
    "perfume": (1, "c"),
    "peel": (11, "b"),
    "dark_tip": (2, "c"),
    "apple": (15, "b"),
    "flesh": (7, "b"),
    "stem": (3, "b"),
    "bin_paper": (1, "a"),
    "bin_plastic": (15, "b"),
    "bin_glass": (9, "b"),
    "bin_metal": (11, "b"),
    "bin_organic": (3, "b"),
    "bin_recyclable": (15, "c"),
    "bin_paper_flat": (0, "a"),
    "bin_plastic_flat": (14, "b"),
    "bin_glass_flat": (8, "b"),
    "bin_metal_flat": (10, "b"),
    "bin_organic_flat": (2, "b"),
    "bin_recyclable_flat": (12, "c"),
    "bin_plate": (14, "c"),
}

# These read as crushed, so every face keeps its own normal.
FACETED = {"crumple", "crumple_shade", "crumple_print", "foil_crumple", "foil_crumple_dark"}


def extruded(outline, mat, depth=0.02):
    """A raised flat shape in the XY plane, from z = 0 to z = depth."""
    return extrude(outline, depth, mat)


def polygon(radius, sides=8, cx=0.0, cy=0.0):
    return [(cx + radius * math.cos(TAU * k / sides), cy + radius * math.sin(TAU * k / sides)) for k in range(sides)]


def rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


# Paper ---------------------------------------------------------------------

def build_newspaper():
    """A paper folded in half and lying flat, the top half lifted a little at its open edge."""
    root = Node("newspaper")
    width, depth, thick = 0.66, 0.86, 0.035
    part = xf(beveled_box(width, thick, depth, 0.008, "paper_side"), t=(0.0, 0.0, depth / 2.0))

    top = beveled_box(width - 0.012, thick, depth - 0.012, 0.008, "paper")
    surface = thick / 2.0 + 0.003
    top += xf(box(0.56, 0.008, 0.085, "ink"), t=(0.0, surface, -0.3))
    top += xf(box(0.56, 0.006, 0.012, "ink"), t=(0.0, surface, -0.235))
    top += xf(box(0.25, 0.006, 0.2, "photo"), t=(-0.155, surface, -0.09))
    for k in range(5):
        top += xf(box(0.25, 0.006, 0.018, "text"), t=(0.155, surface, -0.175 + 0.041 * k))
    for k in range(5):
        for x in (-0.155, 0.155):
            top += xf(box(0.25, 0.006, 0.018, "text"), t=(x, surface, 0.06 + 0.075 * k))
    part += xf(xf(top, t=(0.0, 0.0, depth / 2.0)), r=(-5.0, 0.0, 0.0), t=(0.0, thick, 0.0))

    spine = xf(lathe([(0.0, -width / 2.0, "paper"), (thick, -width / 2.0, "paper"),
                      (thick, width / 2.0, "paper"), (0.0, width / 2.0, "paper")], 6),
               r=(0.0, 0.0, 90.0), t=(0.0, thick / 2.0, 0.0))
    part += spine
    root.add(part)
    return root


def build_cardboard_box():
    """An open box with its four flaps folded out and a strip of tape down the front."""
    root = Node("cardboard_box")
    sx, sy, sz = 0.72, 0.46, 0.58
    top = sy / 2.0
    part = beveled_box(sx, sy, sz, 0.018, "kraft")
    part += xf(box(sx - 0.05, 0.01, sz - 0.05, "kraft_dark"), t=(0.0, top + 0.001, 0.0))

    flap = 0.17
    part += xf(xf(beveled_box(sx - 0.03, 0.022, flap, 0.006, "kraft"), t=(0.0, 0.0, flap / 2.0)),
               r=(-28.0, 0.0, 0.0), t=(0.0, top, sz / 2.0 - 0.012))
    part += xf(xf(beveled_box(sx - 0.03, 0.022, flap, 0.006, "kraft"), t=(0.0, 0.0, -flap / 2.0)),
               r=(38.0, 0.0, 0.0), t=(0.0, top, -sz / 2.0 + 0.012))
    part += xf(xf(beveled_box(flap, 0.022, sz - 0.03, 0.006, "kraft"), t=(flap / 2.0, 0.0, 0.0)),
               r=(0.0, 0.0, 34.0), t=(sx / 2.0 - 0.012, top, 0.0))
    part += xf(xf(beveled_box(flap, 0.022, sz - 0.03, 0.006, "kraft"), t=(-flap / 2.0, 0.0, 0.0)),
               r=(0.0, 0.0, -34.0), t=(-sx / 2.0 + 0.012, top, 0.0))

    part += xf(box(0.13, 0.26, 0.006, "kraft_light"), t=(0.0, top - 0.13, sz / 2.0 + 0.002))
    part += xf(box(0.18, 0.11, 0.006, "label_white"), t=(0.2, -0.1, sz / 2.0 + 0.002))
    root.add(part)
    return root


def build_egg_carton():
    """An empty six-egg carton with its lid standing open behind the cups."""
    root = Node("egg_carton")
    tray_x, tray_z = 0.92, 0.6
    part = beveled_box(tray_x, 0.11, tray_z, 0.02, "pulp")
    y0 = 0.055
    for row in (-0.135, 0.135):
        for col in (-0.27, 0.0, 0.27):
            cup = lathe([(0.125, y0, "pulp"), (0.115, y0 + 0.055, "pulp"), (0.098, y0 + 0.055, "pulp_dark"),
                         (0.07, y0 + 0.012, "pulp_dark"), (0.0, y0 + 0.012, "pulp_dark")], 6)
            part += xf(cup, t=(col, 0.0, row))

    lid = beveled_box(tray_x, 0.04, tray_z, 0.012, "pulp")
    for row in (-0.135, 0.135):
        for col in (-0.27, 0.0, 0.27):
            dome = lathe([(0.115, 0.02, "pulp"), (0.09, 0.055, "pulp_dark"), (0.0, 0.06, "pulp_dark")], 6)
            lid += xf(dome, t=(col, 0.0, row))
    part += xf(xf(lid, t=(0.0, 0.0, tray_z / 2.0)), r=(-72.0, 0.0, 0.0), t=(0.0, 0.055, -tray_z / 2.0))
    root.add(part)
    return root


# Plastic -------------------------------------------------------------------

def build_pet_bottle():
    root = Node("pet_bottle")
    m = "pet"
    body = [(0.0, -0.5, m), (0.13, -0.5, m), (0.19, -0.45, m), (0.19, -0.22, m), (0.17, -0.19, m),
            (0.195, -0.16, "label_red"), (0.195, -0.09, "label_white"), (0.195, 0.02, m), (0.17, 0.08, m),
            (0.075, 0.3, m), (0.07, 0.38, m), (0.0, 0.38, m)]
    part = lathe(body, 8)
    cap = "pet_cap"
    part += lathe([(0.0, 0.38, cap), (0.09, 0.38, cap), (0.09, 0.5, cap), (0.0, 0.5, cap)], 8)
    root.add(part)
    return root


def build_yogurt_cup():
    """A tapered pot with a coloured band and its foil lid peeled back."""
    root = Node("yogurt_cup")
    cup, band = "cup", "cup_band"
    part = lathe([(0.0, -0.36, cup), (0.25, -0.36, cup), (0.28, -0.32, band), (0.33, -0.04, cup),
                  (0.36, 0.18, cup), (0.4, 0.2, cup), (0.4, 0.235, cup), (0.33, 0.235, "yogurt"),
                  (0.0, 0.235, "yogurt")], 8)
    foil = lathe([(0.0, 0.0, "foil"), (0.38, 0.0, "foil"), (0.38, 0.018, "foil"), (0.0, 0.018, "foil")], 8)
    tab = xf(beveled_box(0.14, 0.018, 0.14, 0.004, "foil"), t=(0.0, 0.009, 0.42))
    part += xf(xf(foil + tab, t=(0.0, 0.0, 0.34)), r=(-58.0, 0.0, 0.0), t=(0.0, 0.245, -0.34))
    root.add(part)
    return root


def build_shampoo_bottle():
    """An oval bottle with a flip cap and a white label showing a water drop."""
    root = Node("shampoo_bottle")
    m = "shampoo"
    body = lathe([(0.0, -0.5, m), (0.25, -0.5, m), (0.3, -0.45, m), (0.3, 0.12, m), (0.23, 0.27, m),
                  (0.11, 0.3, m), (0.0, 0.3, m)], 8)
    squash = 0.62
    part = xf(body, s=(1.0, 1.0, squash))
    cap = "label_white"
    part += xf(lathe([(0.0, 0.3, cap), (0.13, 0.3, cap), (0.14, 0.42, cap), (0.11, 0.5, cap), (0.0, 0.5, cap)], 8),
               s=(1.0, 1.0, 0.8))
    front = 0.3 * math.cos(math.pi / 8.0) * squash
    part += xf(box(0.32, 0.38, 0.012, "label_white"), t=(0.0, -0.14, front))
    part += xf(xf(extruded(teardrop(10, 1.3), "drop", 0.01), s=(0.075, 0.1, 1.0)), t=(0.0, -0.16, front + 0.006))
    root.add(part)
    return root


def build_plastic_bag():
    """A puffed carrier bag: a crumpled body, two handle ears with a dip between them, a printed disc."""
    root = Node("plastic_bag")
    m = "bag"

    def rings_for(levels, seed, sides):
        rings = []
        for li, (cx, y, rx, rz) in enumerate(levels):
            row = []
            for k in range(sides):
                a = TAU * (k + 0.5) / sides
                bump = 1.0 + 0.14 * (bm.hash01(seed, li, k) - 0.5)
                row.append((cx + rx * bump * math.cos(a), y + 0.025 * (bm.hash01(seed + 1, li, k) - 0.5),
                            rz * bump * math.sin(a)))
            rings.append(row)
        return rings

    part = bm.loft(rings_for([(0.0, -0.5, 0.33, 0.09), (0.0, -0.42, 0.42, 0.17), (0.0, -0.1, 0.44, 0.19),
                              (0.0, 0.1, 0.4, 0.13)], 7, 8), m)
    for side, seed in ((-1.0, 21), (1.0, 31)):
        part += bm.loft(rings_for([(side * 0.27, 0.06, 0.12, 0.06), (side * 0.29, 0.28, 0.08, 0.035),
                                   (side * 0.27, 0.46, 0.055, 0.025), (side * 0.24, 0.5, 0.03, 0.015)], seed, 6), m)
    part += xf(extruded(polygon(0.13, 8), "bag_print", 0.012), t=(0.0, -0.16, 0.17))
    root.add(part)
    return root


def build_detergent_bottle():
    """A tall squeeze bottle with a pointed cap and a green band."""
    root = Node("detergent_bottle")
    m, band = "detergent", "pickle"
    body = lathe([(0.0, -0.5, m), (0.2, -0.5, m), (0.25, -0.45, m), (0.25, -0.24, band), (0.25, -0.05, m),
                  (0.25, 0.12, m), (0.19, 0.24, m), (0.09, 0.28, m), (0.0, 0.28, m)], 8)
    part = xf(body, s=(1.0, 1.0, 0.66))
    cap = "label_white"
    part += lathe([(0.0, 0.28, cap), (0.11, 0.28, cap), (0.11, 0.36, cap), (0.05, 0.42, cap), (0.035, 0.5, cap), (0.0, 0.5, cap)], 6)
    root.add(part)
    return root


def build_margarine_tub():
    """A wide tub with a yellow lid and a white oval printed on it."""
    root = Node("margarine_tub")
    w, y = "cup", "butter"
    part = lathe([(0.0, -0.2, w), (0.38, -0.2, w), (0.43, -0.16, y), (0.46, -0.04, w), (0.48, 0.06, w), (0.0, 0.06, w)], 8)
    part += lathe([(0.0, 0.06, y), (0.5, 0.06, y), (0.5, 0.12, y), (0.42, 0.16, y), (0.0, 0.16, y)], 8)
    part += xf(lathe([(0.0, 0.0, "label_white"), (0.26, 0.0, "label_white"), (0.26, 0.012, "label_white"), (0.0, 0.012, "label_white")], 8),
               s=(1.0, 1.0, 0.7), t=(0.0, 0.158, 0.0))
    root.add(xf(part, s=(1.0, 1.0, 0.8)))
    return root


def flutes(count, depth, below):
    """A radius factor that crimps a lathe into `count` flutes, only under height `below`."""
    def radial(theta, y):
        if y > below:
            return 1.0
        return 1.0 + depth * (1.0 if int(round((theta - math.pi / (2 * count)) * count * 2.0 / TAU)) % 2 else -1.0)
    return radial


def build_plastic_cap():
    """A ribbed screw cap sitting on its rim."""
    root = Node("plastic_cap")
    m = "pet_cap"
    profile = [(0.0, -0.2, m), (0.46, -0.2, m), (0.5, -0.17, m), (0.5, 0.12, m), (0.46, 0.17, m), (0.36, 0.17, "label_white"),
               (0.0, 0.17, "label_white")]
    root.add(lathe_mod(profile, 24, radial=flutes(12, 0.025, 0.13)))
    return root


# Paper extras --------------------------------------------------------------

def build_crumpled_paper():
    """A ball of waste paper, lumpy and faceted, with shaded creases and some print still showing."""
    root = Node("crumpled_paper")
    faces = bm.icosphere(1, 0.3, 4.0)
    shades = ["crumple", "crumple", "crumple_shade", "crumple", "crumple_print", "crumple", "crumple_shade"]
    part = [(shades[i % len(shades)], tri) for i, tri in enumerate(faces)]
    root.add(xf(part, s=(1.0, 0.9, 0.95)))
    return root


def build_notebook():
    """A spiral-bound notebook lying flat, with a label on its red cover."""
    root = Node("notebook")
    sx, sz = 0.68, 0.9
    part = beveled_box(sx, 0.05, sz, 0.008, "cover")
    part += xf(beveled_box(sx - 0.02, 0.05, sz - 0.03, 0.002, "paper_side"), t=(0.0, 0.045, 0.0))
    part += xf(beveled_box(sx, 0.022, sz, 0.006, "cover"), t=(0.0, 0.08, 0.0))
    part += xf(box(0.34, 0.006, 0.2, "label_white"), t=(0.04, 0.094, -0.18))
    for k in range(3):
        part += xf(box(0.26, 0.004, 0.018, "text"), t=(0.04, 0.098, -0.23 + 0.05 * k))
    for k in range(6):
        z = -0.36 + 0.144 * k
        ring_path = [(-sx / 2.0 + 0.05 + 0.055 * math.cos(TAU * j / 6.0), 0.04 + 0.075 * math.sin(TAU * j / 6.0), z) for j in range(6)]
        part += tube(ring_path, 0.01, 4, "text", closed=True)
    root.add(part)
    return root


def build_toilet_roll():
    """An empty cardboard tube, open at both ends."""
    root = Node("toilet_roll")
    k, d = "kraft", "kraft_dark"
    root.add(lathe([(0.3, -0.5, k), (0.42, -0.5, k), (0.42, 0.5, d), (0.3, 0.5, d), (0.3, -0.5, d)], 8))
    return root


# Glass extras --------------------------------------------------------------

def build_beer_bottle():
    root = Node("beer_bottle")
    m = "amber"
    body = [(0.0, -0.5, m), (0.15, -0.5, m), (0.18, -0.46, m), (0.18, -0.24, "label_white"), (0.185, 0.0, m), (0.18, 0.08, m),
            (0.08, 0.24, m), (0.065, 0.42, m), (0.082, 0.43, m), (0.082, 0.46, m), (0.0, 0.46, m)]
    part = lathe(body, 8)
    part += lathe([(0.0, 0.46, "gold"), (0.088, 0.46, "gold"), (0.088, 0.5, "gold"), (0.0, 0.5, "gold")], 8)
    root.add(part)
    return root


def build_pickle_jar():
    """A straight jar: pickles show through pale glass under a white label and a metal lid."""
    root = Node("pickle_jar")
    g, p = "jar_glass", "pickle"
    body = [(0.0, -0.5, g), (0.27, -0.5, g), (0.31, -0.45, p), (0.32, -0.05, "label_white"), (0.325, 0.12, p), (0.32, 0.2, g),
            (0.28, 0.3, g), (0.22, 0.34, g), (0.0, 0.34, g)]
    part = lathe(body, 8)
    lid = "foil"
    part += lathe([(0.0, 0.34, lid), (0.27, 0.34, lid), (0.27, 0.46, lid), (0.23, 0.5, lid), (0.0, 0.5, lid)], 8)
    root.add(part)
    return root


def build_perfume_bottle():
    """A chunky square bottle with a gold collar and an atomizer."""
    root = Node("perfume_bottle")
    part = xf(beveled_box(0.66, 0.6, 0.3, 0.05, "perfume"), t=(0.0, -0.2, 0.0))
    part += xf(box(0.3, 0.2, 0.012, "label_white"), t=(0.0, -0.22, 0.152))
    g = "gold"
    part += lathe([(0.0, 0.1, g), (0.14, 0.1, g), (0.14, 0.2, g), (0.0, 0.2, g)], 8)
    part += lathe([(0.0, 0.2, g), (0.1, 0.2, g), (0.1, 0.38, g), (0.075, 0.42, "label_white"), (0.07, 0.5, "label_white"), (0.0, 0.5, "label_white")], 8)
    root.add(part)
    return root


# Metal extras --------------------------------------------------------------

def build_foil_tray():
    """A takeaway foil tray with a flared rim."""
    root = Node("foil_tray")
    m, d = "foil", "pulp_dark"
    profile = [(0.0, -0.12, m), (0.36, -0.12, m), (0.46, 0.08, m), (0.52, 0.09, m), (0.52, 0.12, m), (0.44, 0.12, d),
               (0.34, -0.08, d), (0.0, -0.08, d)]
    root.add(xf(lathe_mod(profile, 16, radial=squircle), s=(1.0, 1.0, 0.72)))
    return root


def build_foil_ball():
    """Scrunched aluminium foil, greyer than a paper ball and shaded face by face."""
    root = Node("foil_ball")
    shades = ["foil_crumple", "foil_crumple", "foil_crumple_dark"]
    part = [(shades[i % len(shades)], tri) for i, tri in enumerate(bm.icosphere(1, 0.22, 9.0))]
    root.add(xf(part, s=(1.0, 0.92, 1.0)))
    return root


def build_crown_cap():
    """A crimped metal bottle cap with a red top."""
    root = Node("crown_cap")
    m = "gold"
    profile = [(0.0, -0.18, m), (0.5, -0.18, m), (0.43, 0.08, m), (0.38, 0.14, "apple"), (0.0, 0.16, "apple")]
    root.add(lathe_mod(profile, 24, radial=flutes(12, 0.06, 0.0)))
    return root


# Organic extras ------------------------------------------------------------

def build_banana_peel():
    """A peel on the ground: a stem and hub with four broad strips, pale inside, spreading out and down."""
    root = Node("banana_peel")
    m = "peel"
    part = lathe([(0.0, -0.02, m), (0.13, -0.02, m), (0.1, 0.16, m), (0.05, 0.28, "dark_tip"), (0.055, 0.36, "dark_tip"), (0.0, 0.36, "dark_tip")], 6)
    for turn, reach in ((35.0, 0.46), (125.0, 0.4), (215.0, 0.46), (305.0, 0.42)):
        path, inner, radii = [], [], []
        for j in range(6):
            t = j / 5.0
            x = 0.06 + reach * math.sin(t * 1.5)
            y = 0.08 + 0.06 * math.sin(t * math.pi) - 0.34 * t * t
            path.append((x, y, 0.0))
            inner.append((x, y + 0.014, 0.0))
            radii.append(0.08 * (1.0 - 0.72 * t) + 0.012)
        strip = tube(path, radii, 5, m) + tube(inner, [r * 0.72 for r in radii], 5, "flesh")
        part += xf(xf(strip, s=(1.0, 0.55, 2.4)), r=(0.0, turn, 0.0))
    root.add(part)
    return root


def build_apple_core():
    """An eaten apple: red skin at both ends, a pale waist, seeds and a stem."""
    root = Node("apple_core")
    r, f = "apple", "flesh"
    profile = [(0.0, -0.42, r), (0.14, -0.42, r), (0.27, -0.36, r), (0.3, -0.26, f), (0.17, -0.14, f), (0.12, 0.0, f),
               (0.17, 0.14, r), (0.3, 0.26, r), (0.27, 0.36, r), (0.13, 0.4, r), (0.0, 0.38, r)]
    part = lathe(profile, 8)
    part += tube([(0.0, 0.36, 0.0), (0.01, 0.44, 0.0), (0.04, 0.5, 0.0)], 0.018, 5, "stem")
    for x, tilt_z in ((-0.045, -14.0), (0.045, 14.0)):
        seed = xf(extruded(polygon(0.03, 6), "dark_tip", 0.012), s=(0.75, 1.3, 1.0))
        part += xf(seed, r=(0.0, 0.0, tilt_z), t=(x, 0.0, 0.105))
    root.add(part)
    return root


def build_tea_bag():
    """A used tea bag, a stained pillow on a string with a paper tag."""
    root = Node("tea_bag")
    part = beveled_box(0.5, 0.56, 0.12, 0.05, "flesh")
    part += xf(box(0.4, 0.2, 0.01, "kraft"), t=(0.0, -0.1, 0.058))
    part += tube([(0.0, 0.26, 0.0), (0.05, 0.34, 0.0), (0.18, 0.38, 0.0), (0.28, 0.32, 0.0)], 0.009, 3, "text")
    part += xf(beveled_box(0.2, 0.16, 0.012, 0.002, "label_white"), r=(0.0, 0.0, -12.0), t=(0.34, 0.26, 0.0))
    part += xf(box(0.13, 0.05, 0.004, "apple"), r=(0.0, 0.0, -12.0), t=(0.34, 0.26, 0.007))
    root.add(part)
    return root


# Bins ----------------------------------------------------------------------

def squircle(t, y):
    n = 5.0
    return (abs(math.cos(t)) ** n + abs(math.sin(t)) ** n) ** (-1.0 / n)


def pictogram(kind, body):
    """The raised white symbol on a bin's front, in the XY plane, facing +Z."""
    w = "bin_plate"
    out = []
    if kind == "paper":
        out += extruded([(-0.13, -0.17), (0.13, -0.17), (0.13, 0.1), (0.06, 0.17), (-0.13, 0.17)], w)
        out += xf(extruded([(0.06, 0.17), (0.06, 0.1), (0.13, 0.1)], body, 0.008), t=(0.0, 0.0, 0.02))
        for k in range(4):
            width = 0.18 if k else 0.11
            out += xf(box(width, 0.026, 0.008, body), t=(-0.09 + width / 2.0, 0.07 - 0.07 * k, 0.022))
    elif kind == "plastic":
        out += extruded(rect(-0.1, -0.19, 0.1, 0.05), w)
        out += extruded([(-0.1, 0.04), (0.1, 0.04), (0.04, 0.12), (-0.04, 0.12)], w)
        out += extruded(rect(-0.035, 0.11, 0.035, 0.15), w)
        out += extruded(rect(-0.05, 0.15, 0.05, 0.2), w)
        for y in (-0.12, -0.02):
            out += xf(box(0.2, 0.02, 0.008, body), t=(0.0, y, 0.022))
    elif kind == "glass":
        out += extruded(rect(-0.08, -0.2, 0.08, 0.0), w)
        out += extruded([(-0.08, -0.01), (0.08, -0.01), (0.06, 0.05), (0.024, 0.08), (-0.024, 0.08), (-0.06, 0.05)], w)
        out += extruded(rect(-0.024, 0.07, 0.024, 0.19), w)
        out += extruded(rect(-0.03, 0.19, 0.03, 0.21), w)
        out += xf(box(0.16, 0.06, 0.008, body), t=(0.0, -0.1, 0.022))
    elif kind == "metal":
        out += extruded(rect(-0.12, -0.18, 0.12, 0.16), w)
        out += extruded(rect(-0.1, 0.15, 0.1, 0.19), w)
        for y in (0.12, -0.14):
            out += xf(box(0.24, 0.016, 0.008, body), t=(0.0, y, 0.022))
        out += xf(box(0.14, 0.1, 0.008, body), t=(0.0, -0.01, 0.022))
    elif kind == "organic":
        out += extruded(polygon(0.12, 8, -0.06, -0.04), w)
        out += extruded(polygon(0.12, 8, 0.06, -0.04), w)
        out += extruded(polygon(0.1, 8, 0.0, -0.1), w)
        out += extruded(rect(-0.013, 0.05, 0.013, 0.15), w)
        leaf = xf(extruded(teardrop(8, 1.3), w), s=(0.035, 0.07, 1.0))
        out += xf(leaf, r=(0.0, 0.0, -55.0), t=(0.07, 0.14, 0.0))
    elif kind == "recyclable":
        g = "bin_glass_flat"
        corners = [(0.17 * math.cos(math.radians(90 + 120 * k)), 0.17 * math.sin(math.radians(90 + 120 * k)) - 0.02)
                   for k in range(3)]
        for k in range(3):
            p, q = corners[k], corners[(k + 1) % 3]
            dx, dy = q[0] - p[0], q[1] - p[1]
            ln = math.hypot(dx, dy)
            ang = math.degrees(math.atan2(dy, dx))
            mid = (p[0] + dx * 0.42, p[1] + dy * 0.42)
            out += xf(extruded(rect(-ln * 0.3, -0.025, ln * 0.3, 0.025), g), r=(0.0, 0.0, ang), t=(mid[0], mid[1], 0.0))
            head = extruded([(0.0, -0.06), (0.08, 0.0), (0.0, 0.06)], g)
            out += xf(head, r=(0.0, 0.0, ang), t=(p[0] + dx * 0.72, p[1] + dy * 0.72, 0.0))
        for k, mat in enumerate(("bin_paper", "bin_plastic", "bin_glass", "bin_metal")):
            out += extruded(rect(-0.16 + 0.08 * k + 0.005, -0.3, -0.08 + 0.08 * k - 0.005, -0.24), mat + "_flat")
    return out


def build_bin(kind):
    """A chunky rounded-square bin with a lidded rim and a raised front pictogram, tilted to show the lid."""
    root = Node("bin_" + kind)
    m = "bin_" + kind
    r_lo, r_hi, y_lo, y_hi = 0.37, 0.43, -0.44, 0.14
    body = [(0.0, -0.5, m), (0.33, -0.5, m), (r_lo, y_lo, m), (r_hi, y_hi, m), (0.45, 0.17, m),
            (0.45, 0.24, m), (0.0, 0.24, m)]
    part = lathe_mod(body, 20, radial=squircle)
    lid = [(0.0, 0.24, m), (0.48, 0.24, m), (0.5, 0.27, m), (0.5, 0.31, m), (0.44, 0.35, m), (0.0, 0.36, m)]
    part += lathe_mod(lid, 20, radial=squircle)
    part += xf(beveled_box(0.26, 0.05, 0.06, 0.012, m), t=(0.0, 0.3, 0.5))
    y = -0.12
    slope = math.atan((r_hi - r_lo) / (y_hi - y_lo))
    face_z = r_lo + (r_hi - r_lo) * (y - y_lo) / (y_hi - y_lo)
    part += xf(pictogram(kind, m + "_flat"), r=(math.degrees(slope), 0.0, 0.0), t=(0.0, y, face_z - 0.006))
    root.add(xf(part, r=(10.0, 0.0, 0.0)))
    return root


BUILDERS = {name: globals()["build_" + name] for name in ITEMS}
for _kind in BINS:
    BUILDERS["bin_" + _kind] = (lambda k: lambda: build_bin(k))(_kind)
NAMES = ITEMS + ["bin_" + k for k in BINS]


# GLB writer ----------------------------------------------------------------

def smooth_normals(part):
    """One normal per triangle corner: the area-weighted mean of same-swatch faces within SMOOTH_DEGREES."""
    limit = math.cos(math.radians(SMOOTH_DEGREES))
    around = {}
    faces = []
    for mat, tri in part:
        n = face_normal(tri)
        unit = mul(n, 1.0 / length(n))
        faces.append((unit, n))
        for p in tri:
            around.setdefault((mat, bm.weld_key(p)), []).append((unit, n))
    out = []
    for (mat, tri), (unit, _) in zip(part, faces):
        if mat in FACETED:
            out.append([unit, unit, unit])
            continue
        corners = []
        for p in tri:
            total = (0.0, 0.0, 0.0)
            for other_unit, other in around[(mat, bm.weld_key(p))]:
                if bm.dot(unit, other_unit) >= limit:
                    total = add(total, other)
            corners.append(mul(total, 1.0 / length(total)))
        out.append(corners)
    return out


def swatch_uv(mat, share):
    """Atlas UV for a material; share 0 is the top of its swatch, 1 the bottom."""
    column, row = SWATCHES[mat]
    u = (column + 0.5) * SWATCH_WIDTH / ATLAS_SIZE
    v = (ROW_TOP[row] + 2.0 + share * (SWATCH_HEIGHT - 4.0)) / ATLAS_SIZE
    return (u, v)


def to_glb(root):
    gltf = {
        "asset": {"version": "2.0", "generator": "tools/build_sort_it_models.py"},
        "scene": 0,
        "scenes": [{"name": root.name, "nodes": [0]}],
        "nodes": [], "meshes": [], "accessors": [], "bufferViews": [], "buffers": [],
        "materials": [{
            "name": "colormap",
            "doubleSided": True,
            "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0},
        }],
        "textures": [{"sampler": 0, "source": 0, "name": "colormap"}],
        "images": [{"uri": "Textures/colormap.png", "name": "colormap"}],
        "samplers": [{"magFilter": 9728, "minFilter": 9984}],
    }
    blob = bytearray()

    def view(data, target):
        bm.pad4(blob, b"\x00")
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data), "target": target})
        blob.extend(data)
        return len(gltf["bufferViews"]) - 1

    def accessor(view_index, component, count, kind, lo=None, hi=None):
        acc = {"bufferView": view_index, "componentType": component, "count": count, "type": kind}
        if lo is not None:
            acc["min"], acc["max"] = lo, hi
        gltf["accessors"].append(acc)
        return len(gltf["accessors"]) - 1

    def primitive(part):
        extent = {}
        for mat, tri in part:
            ys = [p[1] for p in tri]
            lo, hi = extent.get(mat, (math.inf, -math.inf))
            extent[mat] = (min(lo, *ys), max(hi, *ys))
        positions, normals, uvs = [], [], []
        for (mat, tri), corners in zip(part, smooth_normals(part)):
            lo, hi = extent[mat]
            for p, n in zip(tri, corners):
                positions.append(tuple(bm.f32(c) for c in p))
                normals.append(n)
                uvs.append(swatch_uv(mat, (hi - p[1]) / (hi - lo) if hi > lo else 0.5))
        count = len(positions)
        pos = accessor(view(b"".join(struct.pack("<3f", *p) for p in positions), 34962), 5126, count, "VEC3",
                       [min(p[i] for p in positions) for i in range(3)],
                       [max(p[i] for p in positions) for i in range(3)])
        nrm = accessor(view(b"".join(struct.pack("<3f", *n) for n in normals), 34962), 5126, count, "VEC3")
        tex = accessor(view(b"".join(struct.pack("<2f", *uv) for uv in uvs), 34962), 5126, count, "VEC2")
        fmt, component = ("<H", 5123) if count <= 65535 else ("<I", 5125)
        idx = accessor(view(b"".join(struct.pack(fmt, i) for i in range(count)), 34963), component, count, "SCALAR")
        return {"attributes": {"POSITION": pos, "NORMAL": nrm, "TEXCOORD_0": tex}, "indices": idx, "material": 0, "mode": 4}

    def emit(node):
        index = len(gltf["nodes"])
        entry = {"name": node.name}
        gltf["nodes"].append(entry)
        if any(abs(c) > 0.0 for c in node.translation):
            entry["translation"] = [bm.f32(c) for c in node.translation]
        if node.part:
            gltf["meshes"].append({"name": node.name, "primitives": [primitive(node.part)]})
            entry["mesh"] = len(gltf["meshes"]) - 1
        if node.children:
            entry["children"] = [emit(c) for c in node.children]
        return index

    emit(root)
    bm.pad4(blob, b"\x00")
    gltf["buffers"].append({"byteLength": len(blob)})
    text = bm.pad4(bytearray(json.dumps(gltf, separators=(",", ":")).encode("utf-8")), b" ")
    total = 12 + 8 + len(text) + 8 + len(blob)
    out = bytearray(struct.pack("<III", 0x46546C67, 2, total))
    out += struct.pack("<II", len(text), 0x4E4F534A) + text
    out += struct.pack("<II", len(blob), 0x004E4942) + blob
    return bytes(out)


# Build and check -----------------------------------------------------------

def build():
    ROOT.mkdir(parents=True, exist_ok=True)
    for name in NAMES:
        root = normalize(BUILDERS[name]())
        path = ROOT / (name + ".glb")
        path.write_bytes(to_glb(root))
        print("wrote %s (%d triangles)" % (path.relative_to(ROOT.parents[2]), sum(1 for _ in bm.root_tris(root))))


def check():
    failed = False
    if not (ROOT / "Textures/colormap.png").exists():
        print("FAIL: Textures/colormap.png is missing")
        failed = True
    for name in NAMES:
        root = normalize(BUILDERS[name]())
        path = ROOT / (name + ".glb")
        problems = []
        if not path.exists():
            problems.append("missing")
        elif path.read_bytes() != to_glb(root):
            problems.append("differs from a fresh build")
        triangles = sum(1 for _ in bm.root_tris(root))
        if triangles > TRI_BUDGET:
            problems.append("%d triangles, budget %d" % (triangles, TRI_BUDGET))
        points = list(bm.walk_world(root))
        lo = [min(p[i] for p in points) for i in range(3)]
        hi = [max(p[i] for p in points) for i in range(3)]
        span = max(hi[i] - lo[i] for i in range(3))
        if abs(span - 1.0) > 1e-3 or max(abs(lo[i] + hi[i]) for i in range(3)) > 2e-3:
            problems.append("not fitted: span %.4f" % span)
        print("%-17s %4d tris  span %.4f" % (name, triangles, span))
        for p in problems:
            print("      FAIL: %s" % p)
            failed = True
    print("all checks passed" if not failed else "checks FAILED")
    return 1 if failed else 0


if __name__ == "__main__":
    if "--check" in sys.argv[1:]:
        sys.exit(check())
    build()
