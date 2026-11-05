"""Measure the Kenney buildings Plant the city uses and write their sizes and roofs.

Regenerate with `python3 tools/build_plant_city_catalog.py`; verify with
`python3 tools/build_plant_city_catalog.py --check`. Pure standard library.

A headless Godot run has no mesh arrays, so the game cannot find a roof by
itself. This script reads each GLB's triangles and lists the upward-facing
planes large enough to carry a solar panel. The output is
minigames/plant_city/plant_city_catalog.gd.
"""
from pathlib import Path
import json
import math
import struct
import sys

sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "assets/models"
OUT = ROOT / "minigames/plant_city/plant_city_catalog.gd"

# Buildings whose roofs already show panels or skylights are left out, because
# they would read as already solved. Size is the roof's panel output: 1 to 3.
ZONES = {
    "SUBURBS": {
        "folder": "suburban",
        1: ["building-type-a", "building-type-g", "building-type-i", "building-type-k", "building-type-m",
            "building-type-p", "building-type-s"],
        2: ["building-type-c", "building-type-d", "building-type-e", "building-type-f", "building-type-l",
            "building-type-o", "building-type-r", "building-type-t"],
    },
    "DOWNTOWN": {
        "folder": "commercial",
        2: ["building-a", "building-b", "building-c", "building-d", "building-e", "building-h", "building-k"],
        3: ["building-f", "building-i", "building-j", "building-l", "building-n", "building-skyscraper-a"],
    },
    "INDUSTRY": {
        "folder": "industrial",
        2: ["building-g", "building-h", "building-j", "building-k", "building-n", "building-o"],
        3: ["building-a", "building-b", "building-c", "building-m", "building-s"],
    },
}

MIN_PATCH_AREA = 0.05
MAX_PATCHES = 6
# A plane below this share of the model's height is a porch or an awning, not the roof.
MIN_ROOF_HEIGHT = 0.45


def mat_mul(a, b):
    return [[sum(a[r][k] * b[k][c] for k in range(4)) for c in range(4)] for r in range(4)]


def node_matrix(node):
    if "matrix" in node:
        m = node["matrix"]
        return [[m[c * 4 + r] for c in range(4)] for r in range(4)]
    x, y, z, w = node.get("rotation", [0, 0, 0, 1])
    sx, sy, sz = node.get("scale", [1, 1, 1])
    tx, ty, tz = node.get("translation", [0, 0, 0])
    return [
        [(1 - 2 * (y * y + z * z)) * sx, (2 * (x * y - z * w)) * sy, (2 * (x * z + y * w)) * sz, tx],
        [(2 * (x * y + z * w)) * sx, (1 - 2 * (x * x + z * z)) * sy, (2 * (y * z - x * w)) * sz, ty],
        [(2 * (x * z - y * w)) * sx, (2 * (y * z + x * w)) * sy, (1 - 2 * (x * x + y * y)) * sz, tz],
        [0, 0, 0, 1],
    ]


def apply(m, p):
    return [sum(m[r][c] * p[c] for c in range(3)) + m[r][3] for r in range(3)]


def read_triangles(path):
    data = path.read_bytes()
    json_len = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + json_len])
    bin_start = 20 + json_len + 8

    def accessor(index):
        acc = doc["accessors"][index]
        view = doc["bufferViews"][acc["bufferView"]]
        start = bin_start + view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        parts = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        code = {5126: "f", 5125: "I", 5123: "H", 5121: "B"}[acc["componentType"]]
        step = view.get("byteStride") or struct.calcsize("<" + code * parts)
        return [struct.unpack_from("<" + code * parts, data, start + i * step) for i in range(acc["count"])]

    triangles = []

    def walk(index, parent):
        node = doc["nodes"][index]
        here = mat_mul(parent, node_matrix(node))
        if "mesh" in node:
            for prim in doc["meshes"][node["mesh"]]["primitives"]:
                points = [apply(here, p) for p in accessor(prim["attributes"]["POSITION"])]
                order = [i[0] for i in accessor(prim["indices"])] if "indices" in prim else list(range(len(points)))
                for k in range(0, len(order) - 2, 3):
                    triangles.append((points[order[k]], points[order[k + 1]], points[order[k + 2]]))
        for child in node.get("children", []):
            walk(child, here)

    identity = [[1 if r == c else 0 for c in range(4)] for r in range(4)]
    for root in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        walk(root, identity)
    return triangles


def measure(path):
    triangles = read_triangles(path)
    low = [min(p[i] for t in triangles for p in t) for i in range(3)]
    high = [max(p[i] for t in triangles for p in t) for i in range(3)]
    height = high[1] - low[1]
    planes = {}
    for a, b, c in triangles:
        ab = [b[i] - a[i] for i in range(3)]
        ac = [c[i] - a[i] for i in range(3)]
        cross = [ab[1] * ac[2] - ab[2] * ac[1], ab[2] * ac[0] - ab[0] * ac[2], ab[0] * ac[1] - ab[1] * ac[0]]
        length = math.sqrt(sum(v * v for v in cross))
        if length < 1e-7:
            continue
        normal = [v / length for v in cross]
        if normal[1] < 0.45:
            continue
        area = length * 0.5
        centre = [(a[i] + b[i] + c[i]) / 3.0 for i in range(3)]
        offset = sum(normal[i] * centre[i] for i in range(3))
        key = (round(normal[0] * 20), round(normal[1] * 20), round(normal[2] * 20), round(offset * 40))
        planes.setdefault(key, []).append((normal, area, centre, (a, b, c)))
    patches = []
    for group in planes.values():
        area = sum(item[1] for item in group)
        centre = [sum(item[1] * item[2][i] for item in group) / area for i in range(3)]
        if area < MIN_PATCH_AREA or centre[1] < low[1] + height * MIN_ROOF_HEIGHT:
            continue
        normal = group[0][0]
        across = [normal[2], 0.0, -normal[0]]
        length = math.hypot(across[0], across[2])
        across = [1.0, 0.0, 0.0] if length < 0.05 else [v / length for v in across]
        down = [
            normal[1] * across[2] - normal[2] * across[1],
            normal[2] * across[0] - normal[0] * across[2],
            normal[0] * across[1] - normal[1] * across[0],
        ]
        spans = []
        for axis in (across, down):
            values = [sum(axis[i] * p[i] for i in range(3)) for item in group for p in item[3]]
            spans.append(max(values) - min(values))
        patches.append([round(v, 3) for v in centre + normal] + [round(area, 3), round(spans[0], 3), round(spans[1], 3)])
    patches.sort(key=lambda patch: -patch[6])
    return {
        "size": [round(high[i] - low[i], 3) for i in range(3)],
        "low": [round(low[i], 3) for i in range(3)],
        "roofs": patches[:MAX_PATCHES],
    }


def gd_value(value):
    if isinstance(value, dict):
        return "{" + ", ".join('"%s": %s' % (k, gd_value(v)) for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "[" + ", ".join(gd_value(v) for v in value) + "]"
    return repr(value)


def build():
    lines = [
        "## Generated by tools/build_plant_city_catalog.py. Do not edit by hand.",
        "## Model key -> size and low corner in the model's own units, and its roof planes,",
        "## largest first: [x, y, z, normal x, normal y, normal z, area, span across, span down].",
        "extends RefCounted",
        "",
        "const MODELS := {",
    ]
    tables = []
    for zone, entry in ZONES.items():
        sizes = {}
        for size, names in entry.items():
            if size == "folder":
                continue
            keys = []
            for name in names:
                key = "%s/%s" % (entry["folder"], name)
                keys.append(key)
                lines.append('\t"%s": %s,' % (key, gd_value(measure(MODELS / entry["folder"] / (name + ".glb")))))
            sizes[size] = keys
        tables.append((zone, sizes))
    lines.append("}")
    lines.append("")
    lines.append("## Zone name -> roof size -> model keys.")
    lines.append("const BUILDINGS := {")
    for zone, sizes in tables:
        cells = ", ".join('%d: %s' % (size, json.dumps(keys)) for size, keys in sizes.items())
        lines.append('\t"%s": {%s},' % (zone, cells))
    lines.append("}")
    return "\n".join(lines) + "\n"


def main():
    text = build()
    if "--check" in sys.argv:
        current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
        if current != text:
            print("plant_city_catalog.gd is out of date; rerun this script.")
            return 1
        print("plant_city_catalog.gd is up to date.")
        return 0
    OUT.write_text(text, encoding="utf-8", newline="\n")
    print("wrote", OUT)
    return 0


if __name__ == "__main__":
    sys.exit(main())
