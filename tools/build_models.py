"""Build Energy Slice's stylized prop set (model set B) as binary glTF 2.0.

Pure Python standard library: json, math, struct. Regenerate with
`python tools/build_models.py`; verify the files with
`python tools/build_models.py --check`. Output is deterministic (fixed seeds,
no clock input), so a rebuild is byte-identical.

Each prop is low-poly and flat-shaded: every triangle owns its three vertices
and carries its face normal. Materials are plain PBR factors, with no textures
and no vertex colours.

Conventions the game code relies on:
- The largest side of the whole model, after node transforms, is 1.0, and the
  bounding-box centre sits at the origin. That centre is the spin pivot.
- +Y is up and the front faces +Z, toward the camera.
- The scene root node is named after the kind. On wind, the blades and hub are
  the child node `Rotor`, whose origin is the hub centre; the game spins it
  with `rotation.z`. No node carries rotation or scale, only translation.
"""
from pathlib import Path
import json
import math
import struct
import sys

ROOT = Path(__file__).resolve().parents[1] / "assets/models/stylized"
KINDS = ["oil", "gas", "coal", "water", "wind", "solar"]
TRI_BUDGET = 2500
TAU = 2.0 * math.pi


# Vector helpers ------------------------------------------------------------

def add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def mul(a, k):
    return (a[0] * k, a[1] * k, a[2] * k)


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def length(a):
    return math.sqrt(dot(a, a))


def centroid(points):
    n = float(len(points))
    return (sum(p[0] for p in points) / n, sum(p[1] for p in points) / n, sum(p[2] for p in points) / n)


def face_normal(tri):
    return cross(sub(tri[1], tri[0]), sub(tri[2], tri[0]))


def area(tri):
    return 0.5 * length(face_normal(tri))


def outward(tri, ref):
    """Wind `tri` so its normal points away from `ref`."""
    if dot(face_normal(tri), sub(centroid(tri), ref)) < 0.0:
        return (tri[0], tri[2], tri[1])
    return tri


def signed_volume(part):
    return sum(dot(t[0], cross(t[1], t[2])) for _, t in part) / 6.0


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_linear(code):
    return tuple(srgb_to_linear(int(code[i:i + 2], 16) / 255.0) for i in (0, 2, 4))


def hash01(seed, *values):
    """Deterministic FNV-1a hash of rounded floats, mapped to [0, 1)."""
    h = 2166136261
    for v in (seed,) + values:
        for byte in struct.pack("<i", int(round(v * 10000.0))):
            h = ((h ^ byte) * 16777619) & 0xFFFFFFFF
    return h / 4294967296.0


# Transforms ----------------------------------------------------------------

def rotation(rx, ry, rz):
    """Rz * Ry * Rx for angles in degrees, so X applies first."""
    cx, sx = math.cos(math.radians(rx)), math.sin(math.radians(rx))
    cy, sy = math.cos(math.radians(ry)), math.sin(math.radians(ry))
    cz, sz = math.cos(math.radians(rz)), math.sin(math.radians(rz))
    mx = [[1, 0, 0], [0, cx, -sx], [0, sx, cx]]
    my = [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]
    mz = [[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]

    def mm(a, b):
        return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]

    return mm(mz, mm(my, mx))


def xf(part, s=(1.0, 1.0, 1.0), r=(0.0, 0.0, 0.0), t=(0.0, 0.0, 0.0)):
    """Scale, then rotate (degrees), then translate every triangle of a part."""
    if not isinstance(s, tuple):
        s = (s, s, s)
    m = rotation(*r)
    flip = s[0] * s[1] * s[2] < 0.0

    def apply(p):
        q = (p[0] * s[0], p[1] * s[1], p[2] * s[2])
        return (
            m[0][0] * q[0] + m[0][1] * q[1] + m[0][2] * q[2] + t[0],
            m[1][0] * q[0] + m[1][1] * q[1] + m[1][2] * q[2] + t[1],
            m[2][0] * q[0] + m[2][1] * q[1] + m[2][2] * q[2] + t[2],
        )

    out = []
    for mat, tri in part:
        a, b, c = apply(tri[0]), apply(tri[1]), apply(tri[2])
        out.append((mat, (a, c, b) if flip else (a, b, c)))
    return out


def paint(tris, mat):
    return [(mat, tri) for tri in tris]


# Primitives ----------------------------------------------------------------
# Each returns a part: a list of (material name, triangle), wound
# counter-clockwise seen from outside, as glTF expects.

def lathe(profile, segments, phase=None):
    """Surface of revolution around +Y.

    `profile` is a list of (radius, y, material), traced counter-clockwise in
    the (radius, y) plane so the outside lies to the right of travel. Segment
    i to i+1 takes the material of point i. A radius of 0 makes a pole.
    The default phase puts a flat face, not an edge, at the front (+Z).
    """
    if phase is None:
        phase = math.pi / segments
    rings = []
    for r, y, _ in profile:
        rings.append([
            (r * math.sin(phase + TAU * j / segments), y, r * math.cos(phase + TAU * j / segments))
            for j in range(segments)
        ])
    out = []
    for i in range(len(profile) - 1):
        mat = profile[i][2]
        for j in range(segments):
            k = (j + 1) % segments
            a, b = rings[i][j], rings[i][k]
            c, d = rings[i + 1][k], rings[i + 1][j]
            for tri in ((a, b, c), (a, c, d)):
                if area(tri) > 1e-9:
                    out.append((mat, tri))
    return out


def cylinder(radius, height, segments, mat, top_radius=None):
    rt = radius if top_radius is None else top_radius
    h = height / 2.0
    return lathe([(0.0, -h, mat), (radius, -h, mat), (rt, h, mat), (0.0, h, mat)], segments)


def ring(outer, inner, height, segments, mat):
    h = height / 2.0
    return lathe([(inner, -h, mat), (outer, -h, mat), (outer, h, mat), (inner, h, mat), (inner, -h, mat)], segments)


def polygon_fan(points, ref):
    c = centroid(points)
    out = []
    for j in range(len(points)):
        tri = (c, points[j], points[(j + 1) % len(points)])
        if area(tri) > 1e-9:
            out.append(outward(tri, ref))
    return out


def beveled_box(sx, sy, sz, bevel, mat):
    """Box centred at the origin with chamfered edges. A bevel of 0 is a plain box."""
    h = (sx / 2.0, sy / 2.0, sz / 2.0)

    def corner(signs, axis):
        return tuple(signs[i] * (h[i] if i == axis else h[i] - bevel) for i in range(3))

    polys = []
    for axis in range(3):
        u, w = [i for i in range(3) if i != axis]
        for s in (-1, 1):
            quad = []
            for su, sw in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                signs = [0, 0, 0]
                signs[axis], signs[u], signs[w] = s, su, sw
                quad.append(corner(signs, axis))
            polys.append(quad)
    for e in range(3):
        p, q = [i for i in range(3) if i != e]
        for sp in (-1, 1):
            for sq in (-1, 1):
                lo, hi = [0, 0, 0], [0, 0, 0]
                lo[e], lo[p], lo[q] = -1, sp, sq
                hi[e], hi[p], hi[q] = 1, sp, sq
                polys.append([corner(lo, p), corner(lo, q), corner(hi, q), corner(hi, p)])
    for sx_ in (-1, 1):
        for sy_ in (-1, 1):
            for sz_ in (-1, 1):
                signs = (sx_, sy_, sz_)
                polys.append([corner(signs, 0), corner(signs, 1), corner(signs, 2)])
    out = []
    for poly in polys:
        for j in range(1, len(poly) - 1):
            tri = (poly[0], poly[j], poly[j + 1])
            if area(tri) > 1e-9:
                out.append((mat, outward(tri, (0.0, 0.0, 0.0))))
    return out


def box(sx, sy, sz, mat):
    return beveled_box(sx, sy, sz, 0.0, mat)


def icosphere(subdivisions, noise, seed):
    """Unit icosphere with each shared vertex pushed in or out by a hashed amount.

    Returns bare triangles; the caller paints them. The noise is keyed on the
    vertex, so neighbouring faces stay joined.
    """
    g = (1.0 + math.sqrt(5.0)) / 2.0
    verts = [(-1, g, 0), (1, g, 0), (-1, -g, 0), (1, -g, 0), (0, -1, g), (0, 1, g),
             (0, -1, -g), (0, 1, -g), (g, 0, -1), (g, 0, 1), (-g, 0, -1), (-g, 0, 1)]
    verts = [mul(v, 1.0 / length(v)) for v in verts]
    faces = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4),
             (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8),
             (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    for _ in range(subdivisions):
        cache = {}

        def midpoint(i, j):
            key = (min(i, j), max(i, j))
            if key not in cache:
                m = mul(add(verts[i], verts[j]), 0.5)
                verts.append(mul(m, 1.0 / length(m)))
                cache[key] = len(verts) - 1
            return cache[key]

        new_faces = []
        for a, b, c in faces:
            ab, bc, ca = midpoint(a, b), midpoint(b, c), midpoint(c, a)
            new_faces += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        faces = new_faces
    pushed = [mul(v, 1.0 + noise * (2.0 * hash01(seed, *v) - 1.0)) for v in verts]
    return [outward((pushed[a], pushed[b], pushed[c]), (0.0, 0.0, 0.0)) for a, b, c in faces]


def loft(rings, mat):
    """Skin a run of convex cross-section rings, capping both ends."""
    cents = [centroid(r) for r in rings]
    n = len(rings[0])
    out = []
    for i in range(len(rings) - 1):
        ref = mul(add(cents[i], cents[i + 1]), 0.5)
        a_ring, b_ring = rings[i], rings[i + 1]
        for j in range(n):
            k = (j + 1) % n
            for tri in ((a_ring[j], a_ring[k], b_ring[k]), (a_ring[j], b_ring[k], b_ring[j])):
                if area(tri) > 1e-9:
                    out.append((mat, outward(tri, ref)))
    out += paint(polygon_fan(rings[0], cents[1]), mat)
    out += paint(polygon_fan(rings[-1], cents[-2]), mat)
    return out


def blade(span, stations, mat):
    """Tapered, twisted blade along +Y from y=0 to y=span, chord along X.

    `stations` holds (fraction of span, chord, thickness, pitch in degrees).
    The leading edge stays straight; the chord grows toward the trailing edge.
    """
    max_chord = max(s[1] for s in stations)
    rings = []
    for f, chord, thick, pitch in stations:
        shift = (chord - max_chord) / 2.0
        section = [(-chord / 2, 0.0), (-chord / 6, thick / 2), (chord / 3, thick / 2),
                   (chord / 2, 0.0), (chord / 3, -thick / 2), (-chord / 6, -thick / 2)]
        c, s = math.cos(math.radians(pitch)), math.sin(math.radians(pitch))
        rings.append([(x * c + z * s + shift, f * span, -x * s + z * c) for x, z in section])
    return loft(rings, mat)


def extrude(outline, depth, mat):
    """Prism from a star-shaped 2D outline in the XY plane, from z=0 to z=depth."""
    signed = sum(outline[i][0] * outline[(i + 1) % len(outline)][1]
                 - outline[(i + 1) % len(outline)][0] * outline[i][1] for i in range(len(outline)))
    pts = outline if signed > 0 else list(reversed(outline))
    back = [(x, y, 0.0) for x, y in pts]
    front = [(x, y, depth) for x, y in pts]
    out = []
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        for tri in ((back[i], back[j], front[j]), (back[i], front[j], front[i])):
            if area(tri) > 1e-9:
                out.append((mat, tri))
    cx = sum(p[0] for p in pts) / n
    cy = sum(p[1] for p in pts) / n
    for i in range(n):
        j = (i + 1) % n
        tri_front = ((cx, cy, depth), front[i], front[j])
        assert face_normal(tri_front)[2] > -1e-12, "outline is not star-shaped about its centroid"
        if area(tri_front) > 1e-9:
            out.append((mat, tri_front))
            out.append((mat, ((cx, cy, 0.0), back[j], back[i])))
    return out


def teardrop(points, sharpness=1.0, lean=0.0):
    """Outline with a point at (0, 1) and a round base at (0, -1).

    Sharpness 1 gives a water drop with a 90 degree tip; higher values pinch
    the tip into a flame. `lean` bends the upper part sideways.
    """
    out = []
    for i in range(points):
        t = TAU * i / points
        x = math.sin(t) * math.sin(t / 2.0) ** sharpness
        y = math.cos(t)
        out.append((x + lean * ((y + 1.0) / 2.0) ** 2, y))
    return out


# Curved primitives for smooth-shaded sets ----------------------------------
# These add to the helpers above and leave their output unchanged.

def round_profile(profile, radius, steps=3):
    """Round every interior corner of a lathe profile with a short curve.

    A point may carry a fourth value to override `radius` for that corner;
    0 keeps it sharp. The first half of each curve keeps the incoming
    segment's material, the second half the outgoing one.
    """
    out = [profile[0][:3]]
    for i in range(1, len(profile) - 1):
        p = profile[i]
        rad = p[3] if len(p) > 3 else radius
        prev, nxt = profile[i - 1], profile[i + 1]
        d1 = math.hypot(p[0] - prev[0], p[1] - prev[1])
        d2 = math.hypot(nxt[0] - p[0], nxt[1] - p[1])
        rr = min(rad, d1 * 0.5, d2 * 0.5)
        if rr <= 1e-6:
            out.append(p[:3])
            continue
        a = (p[0] - (p[0] - prev[0]) / d1 * rr, p[1] - (p[1] - prev[1]) / d1 * rr)
        b = (p[0] + (nxt[0] - p[0]) / d2 * rr, p[1] + (nxt[1] - p[1]) / d2 * rr)
        for k in range(steps + 1):
            t = k / float(steps)
            x = (1 - t) ** 2 * a[0] + 2 * (1 - t) * t * p[0] + t * t * b[0]
            y = (1 - t) ** 2 * a[1] + 2 * (1 - t) * t * p[1] + t * t * b[1]
            out.append((x, y, prev[2] if t < 0.5 else p[2]))
    out.append(profile[-1][:3])
    return out


def lathe_mod(profile, segments, radial=None, a0=None, a1=None):
    """Like lathe, with an optional radius factor radial(theta, y) and an optional arc.

    Theta 0 faces +Z and grows toward +X. With a0 and a1 the sweep covers only
    that arc and leaves its two ends open.
    """
    if a0 is None:
        phase = math.pi / segments
        angles = [phase + TAU * j / segments for j in range(segments)]
        closed = True
    else:
        angles = [a0 + (a1 - a0) * j / segments for j in range(segments + 1)]
        closed = False
    rings = []
    for r, y, _ in profile:
        row = []
        for t in angles:
            rr = r * (radial(t, y) if radial else 1.0)
            row.append((rr * math.sin(t), y, rr * math.cos(t)))
        rings.append(row)
    out = []
    count = len(angles) if closed else len(angles) - 1
    for i in range(len(profile) - 1):
        mat = profile[i][2]
        for j in range(count):
            k = (j + 1) % len(angles)
            a, b = rings[i][j], rings[i][k]
            c, d = rings[i + 1][k], rings[i + 1][j]
            for tri in ((a, b, c), (a, c, d)):
                if area(tri) > 1e-9:
                    out.append((mat, tri))
    return out


def rounded_box(sx, sy, sz, radius, steps, mat, cuts=1):
    """Box with round edges and corners; `cuts` splits each flat face for later warps."""
    h = (sx / 2.0, sy / 2.0, sz / 2.0)
    r = min(radius, *h)

    def coords(half):
        inner = half - r
        ts = [math.tan(math.radians(45.0 * k / steps)) for k in range(steps + 1)]
        lo = [-(inner + r * t) for t in reversed(ts)]
        mid = [-inner + 2.0 * inner * k / cuts for k in range(1, cuts)]
        return lo + mid + [inner + r * t for t in ts]

    def place(p):
        c = tuple(max(-(h[i] - r), min(h[i] - r, p[i])) for i in range(3))
        d = sub(p, c)
        n = length(d)
        return add(c, mul(d, r / n)) if n > 1e-12 else c

    out = []
    for axis in range(3):
        u, w = [i for i in range(3) if i != axis]
        cu, cw = coords(h[u]), coords(h[w])
        for s in (-1, 1):
            grid = []
            for a in cu:
                row = []
                for b in cw:
                    p = [0.0, 0.0, 0.0]
                    p[axis], p[u], p[w] = s * h[axis], a, b
                    row.append(place(p))
                grid.append(row)
            for i in range(len(cu) - 1):
                for j in range(len(cw) - 1):
                    q = (grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])
                    for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])):
                        if area(tri) > 1e-9:
                            out.append((mat, outward(tri, (0.0, 0.0, 0.0))))
    return out


def warp(part, fn):
    """Move every vertex through fn(point); winding is kept as is."""
    return [(m, (fn(t[0]), fn(t[1]), fn(t[2]))) for m, t in part]


def tube(path, radius, sides, mat, closed=False):
    """Round tube along a polyline, capped at both ends unless the path is a closed loop.

    `radius` is a number or one value per path point.
    """
    n = len(path)
    radii = radius if isinstance(radius, (list, tuple)) else [radius] * n

    def tangent(i):
        if closed:
            d = sub(path[(i + 1) % n], path[(i - 1) % n])
        else:
            d = sub(path[min(i + 1, n - 1)], path[max(i - 1, 0)])
        return mul(d, 1.0 / length(d))

    t0 = tangent(0)
    seed = (0.0, 1.0, 0.0) if abs(t0[1]) < 0.9 else (1.0, 0.0, 0.0)
    normal = cross(t0, seed)
    normal = mul(normal, 1.0 / length(normal))
    rings = []
    for i in range(n):
        t = tangent(i)
        normal = sub(normal, mul(t, dot(normal, t)))
        normal = mul(normal, 1.0 / length(normal))
        binormal = cross(t, normal)
        rings.append([
            add(path[i], add(mul(normal, radii[i] * math.cos(TAU * k / sides)),
                             mul(binormal, radii[i] * math.sin(TAU * k / sides))))
            for k in range(sides)
        ])
    out = []
    spans = n if closed else n - 1
    for i in range(spans):
        a_ring, b_ring = rings[i], rings[(i + 1) % n]
        for k in range(sides):
            m = (k + 1) % sides
            for tri in ((a_ring[k], a_ring[m], b_ring[m]), (a_ring[k], b_ring[m], b_ring[k])):
                if area(tri) > 1e-9:
                    out.append((mat, outward(tri, mul(add(path[i], path[(i + 1) % n]), 0.5))))
    if not closed:
        out += paint(polygon_fan(rings[0], path[1]), mat)
        out += paint(polygon_fan(rings[-1], path[-2]), mat)
    return out


def thick_sheet(fn, nu, nv, thickness, mat, back_mat=None, edge_mat=None, wrap_u=False):
    """Give a parametric surface fn(u, v) -> point, u and v in [0, 1], a thickness.

    The front side faces cross(dP/du, dP/dv). `mat` and `back_mat` may be names
    or callables of (u, v). With wrap_u the u = 0 and u = 1 edges join.
    """
    back_mat = mat if back_mat is None else back_mat
    edge_mat = edge_mat if edge_mat is not None else (mat if isinstance(mat, str) else None)
    eps = 1e-4

    def normal(u, v):
        du = sub(fn(min(u + eps, 1.0) if not wrap_u else u + eps, v), fn(max(u - eps, 0.0) if not wrap_u else u - eps, v))
        dv = sub(fn(u, min(v + eps, 1.0)), fn(u, max(v - eps, 0.0)))
        nrm = cross(du, dv)
        ln = length(nrm)
        return mul(nrm, 1.0 / ln) if ln > 1e-14 else (0.0, 0.0, 1.0)

    def pick(m, u, v):
        return m(u, v) if callable(m) else m

    cols = nu if wrap_u else nu + 1
    us = [i / float(nu) for i in range(cols)]
    vs = [j / float(nv) for j in range(nv + 1)]
    mid = [[fn(u, v) for v in vs] for u in us]
    nrm = [[normal(u, v) for v in vs] for u in us]

    def thick(u, v):
        return thickness(u, v) if callable(thickness) else thickness

    front = [[add(mid[i][j], mul(nrm[i][j], thick(us[i], vs[j]) / 2.0)) for j in range(nv + 1)] for i in range(cols)]
    back = [[sub(mid[i][j], mul(nrm[i][j], thick(us[i], vs[j]) / 2.0)) for j in range(nv + 1)] for i in range(cols)]
    out = []
    spans = nu
    for i in range(spans):
        i2 = (i + 1) % cols
        for j in range(nv):
            uc = (i + 0.5) / nu
            vc = (j + 0.5) / nv
            ref = nrm[i][j]
            for grid, sign, m in ((front, 1.0, mat), (back, -1.0, back_mat)):
                q = (grid[i][j], grid[i2][j], grid[i2][j + 1], grid[i][j + 1])
                for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])):
                    if area(tri) <= 1e-10:
                        continue
                    if dot(face_normal(tri), ref) * sign < 0.0:
                        tri = (tri[0], tri[2], tri[1])
                    out.append((pick(m, uc, vc), tri))

    def wall(pa, pb, inner, m):
        q = (front[pa[0]][pa[1]], front[pb[0]][pb[1]], back[pb[0]][pb[1]], back[pa[0]][pa[1]])
        for tri in ((q[0], q[1], q[2]), (q[0], q[2], q[3])):
            if area(tri) > 1e-10:
                out.append((m, outward(tri, inner)))

    for i in range(spans):
        i2 = (i + 1) % cols
        for j, jin in ((0, 1), (nv, nv - 1)):
            inner = mul(add(mid[i][jin], mid[i2][jin]), 0.5)
            m = edge_mat or pick(mat, (i + 0.5) / nu, vs[j])
            wall((i, j), (i2, j), inner, m)
    if not wrap_u:
        for j in range(nv):
            for i, iin in ((0, 1), (nu, nu - 1)):
                inner = mul(add(mid[iin][j], mid[iin][j + 1]), 0.5)
                m = edge_mat or pick(mat, us[i], (j + 0.5) / nv)
                wall((i, j), (i, j + 1), inner, m)
    return out


# Scene graph ---------------------------------------------------------------

class Node:
    def __init__(self, name, translation=(0.0, 0.0, 0.0)):
        self.name = name
        self.translation = translation
        self.part = []
        self.children = []

    def child(self, name, translation=(0.0, 0.0, 0.0)):
        node = Node(name, translation)
        self.children.append(node)
        return node

    def add(self, part):
        assert part and signed_volume(part) > 0.0, "inside-out or empty part on %s" % self.name
        self.part.extend(part)
        return self


def walk_world(node, offset=(0.0, 0.0, 0.0)):
    origin = add(offset, node.translation)
    for _, tri in node.part:
        for p in tri:
            yield add(origin, p)
    for c in node.children:
        yield from walk_world(c, origin)


def normalize(root):
    """Scale to a largest side of 1 and centre the bounding box on the origin.

    The fit is baked into vertices and child translations so the root keeps
    an identity transform the game is free to overwrite.
    """
    points = list(walk_world(root))
    lo = [min(p[i] for p in points) for i in range(3)]
    hi = [max(p[i] for p in points) for i in range(3)]
    centre = tuple((lo[i] + hi[i]) / 2.0 for i in range(3))
    scale = 1.0 / max(hi[i] - lo[i] for i in range(3))
    root.part = [(m, tuple(mul(sub(p, centre), scale) for p in tri)) for m, tri in root.part]

    def apply(node, depth):
        if depth == 1:
            node.translation = mul(sub(node.translation, centre), scale)
        elif depth > 1:
            node.translation = mul(node.translation, scale)
        if depth > 0:
            node.part = [(m, tuple(mul(p, scale) for p in tri)) for m, tri in node.part]
        for c in node.children:
            apply(c, depth + 1)

    apply(root, 0)
    return root


# Materials -----------------------------------------------------------------
# name: (base colour sRGB hex, metallic, roughness, emissive sRGB hex, strength)

MATERIALS = {
    "oil_body": ("141210", 0.55, 0.22, None, 0.0),
    "oil_band": ("F29A18", 0.2, 0.4, "F29A18", 0.12),
    "oil_emblem": ("F7F4EA", 0.0, 0.5, "F7F4EA", 0.25),
    "oil_bung": ("3A332C", 0.6, 0.35, None, 0.0),
    "gas_body": ("E2471B", 0.15, 0.32, None, 0.0),
    "gas_band": ("FFE7C2", 0.0, 0.5, None, 0.0),
    "gas_metal": ("9C9894", 0.8, 0.35, None, 0.0),
    "gas_brass": ("D9A443", 0.85, 0.3, None, 0.0),
    "gas_wheel": ("2A2420", 0.1, 0.5, None, 0.0),
    "gas_flame": ("2F7BFF", 0.0, 0.4, "2F7BFF", 0.35),
    "gas_flame_core": ("BFE8FF", 0.0, 0.4, "BFE8FF", 0.5),
    "coal": ("3A3430", 0.15, 0.42, None, 0.0),
    "coal_dark": ("1E1A18", 0.1, 0.55, None, 0.0),
    "coal_ember": ("B8481A", 0.0, 0.6, "FF6A1A", 0.7),
    "water": ("1E8CFF", 0.0, 0.08, "1E8CFF", 0.16),
    "water_shine": ("FFFFFF", 0.0, 0.2, "E8F6FF", 0.9),
    "wind_white": ("F4F7FA", 0.05, 0.38, None, 0.0),
    "wind_grey": ("BCC6CF", 0.3, 0.4, None, 0.0),
    "wind_accent": ("4FC3F7", 0.1, 0.3, "4FC3F7", 0.2),
    "solar_cell": ("1F3F9A", 0.35, 0.22, "1F3F9A", 0.12),
    "solar_grid": ("D9E8F5", 0.0, 0.5, "D9E8F5", 0.12),
    "solar_frame": ("D5D9DF", 0.9, 0.28, None, 0.0),
    "solar_post": ("9AA3AD", 0.7, 0.4, None, 0.0),
}


## Materials shaded with welded, averaged normals instead of one normal per
## face: curved glossy shapes read as smooth, not faceted.
SMOOTH = {"water", "water_shine"}


def material_json(name):
    base, metallic, roughness, emissive, strength = MATERIALS[name]
    out = {
        "name": name,
        "pbrMetallicRoughness": {
            "baseColorFactor": [round(c, 6) for c in hex_linear(base)] + [1.0],
            "metallicFactor": metallic,
            "roughnessFactor": roughness,
        },
    }
    if emissive:
        out["emissiveFactor"] = [round(c * strength, 6) for c in hex_linear(emissive)]
    return out


# Props ---------------------------------------------------------------------

def build_oil():
    """A ribbed oil drum: near-black, an amber band, a white drop on the front."""
    root = Node("oil")
    body, band = "oil_body", "oil_band"
    profile = [
        (0.0, -0.60, body), (0.47, -0.60, body), (0.47, -0.65, body), (0.51, -0.65, body),
        (0.51, -0.60, body), (0.50, -0.57, body),
        (0.50, -0.26, body), (0.535, -0.24, body), (0.535, -0.20, body), (0.50, -0.18, body),
        (0.50, 0.18, body), (0.535, 0.20, body), (0.535, 0.24, body), (0.50, 0.26, body),
        (0.50, 0.32, body), (0.51, 0.33, band), (0.51, 0.51, body), (0.50, 0.52, body),
        (0.50, 0.57, body), (0.51, 0.60, body), (0.51, 0.65, body), (0.47, 0.65, body),
        (0.47, 0.60, body), (0.0, 0.60, body),
    ]
    segments = 24
    drum = root.child("Drum")
    drum.add(lathe(profile, segments))
    drum.add(xf(cylinder(0.075, 0.05, 12, "oil_bung"), t=(0.25, 0.62, -0.12)))
    drum.add(xf(cylinder(0.045, 0.05, 10, "oil_bung"), t=(-0.27, 0.62, -0.08)))
    face_z = 0.50 * math.cos(math.pi / segments)
    drop = xf(extrude(teardrop(28), 0.045, "oil_emblem"), s=(0.145, 0.17, 1.0), t=(0.0, -0.005, face_z - 0.02))
    root.child("Emblem").add(drop)
    return root


def build_gas():
    """An LPG bottle: rounded red-orange body, cream band, blue flame, collar and valve."""
    root = Node("gas")
    body, band = "gas_body", "gas_band"
    radius = 0.40
    profile = [(0.0, -0.66, body)]
    for k in range(1, 5):
        a = math.radians(-90.0 + 90.0 * k / 4.0)
        profile.append((radius * math.cos(a), -0.46 + 0.20 * math.sin(a), body))
    profile += [(radius, -0.20, band), (radius, 0.14, body)]
    for k in range(0, 6):
        a = math.radians(90.0 * k / 6.0)
        profile.append((radius * math.cos(a), 0.22 + 0.24 * math.sin(a), body))
    profile.append((0.0, 0.46, body))
    segments = 24
    bottle = root.child("Bottle")
    bottle.add(lathe(profile, segments))
    bottle.add(xf(ring(0.36, 0.30, 0.12, segments, body), t=(0.0, -0.70, 0.0)))

    collar = root.child("Collar")
    collar.add(xf(ring(0.27, 0.23, 0.10, segments, body), t=(0.0, 0.42, 0.0)))
    collar.add(xf(ring(0.27, 0.23, 0.08, segments, body), t=(0.0, 0.64, 0.0)))
    for angle in (45.0, 135.0, 225.0, 315.0):
        a = math.radians(angle)
        collar.add(xf(box(0.08, 0.16, 0.04, body), r=(0.0, angle, 0.0),
                      t=(0.25 * math.sin(a), 0.53, 0.25 * math.cos(a))))

    valve = root.child("Valve")
    valve.add(xf(cylinder(0.10, 0.10, 12, "gas_metal"), t=(0.0, 0.47, 0.0)))
    valve.add(xf(cylinder(0.045, 0.22, 10, "gas_brass"), t=(0.0, 0.62, 0.0)))
    valve.add(xf(ring(0.12, 0.075, 0.035, 16, "gas_wheel"), t=(0.0, 0.73, 0.0)))

    face_z = radius * math.cos(math.pi / segments)
    flame = teardrop(32, sharpness=2.0, lean=0.18)
    emblem = root.child("Emblem")
    emblem.add(xf(extrude(flame, 0.04, "gas_flame"), s=(0.16, 0.15, 1.0), t=(-0.01, -0.03, face_z - 0.015)))
    emblem.add(xf(extrude(flame, 0.03, "gas_flame_core"), s=(0.08, 0.075, 1.0), t=(-0.005, -0.085, face_z + 0.01)))
    return root


def build_coal():
    """Four faceted coal lumps with a few faces glowing ember orange."""
    root = Node("coal")
    lumps = [
        ((0.0, -0.02, 0.02), (0.55, 0.45, 0.50), (10.0, 20.0, 5.0), 1),
        ((-0.46, -0.14, 0.10), (0.36, 0.31, 0.34), (-15.0, 40.0, 20.0), 2),
        ((0.44, -0.12, -0.02), (0.38, 0.30, 0.36), (25.0, -30.0, -10.0), 3),
        ((0.12, 0.33, -0.08), (0.29, 0.24, 0.27), (5.0, 60.0, 35.0), 4),
    ]
    node = root.child("Lumps")
    for position, scale, rot, seed in lumps:
        tris = icosphere(1, 0.22, seed)
        part = xf(paint(tris, "coal"), s=scale, r=rot, t=position)
        painted = []
        for _, tri in part:
            n = face_normal(tri)
            n = mul(n, 1.0 / length(n))
            h = hash01(seed * 7, *centroid(tri))
            if n[2] > 0.35 and h < 0.07:
                mat = "coal_ember"
            elif h > 0.6:
                mat = "coal_dark"
            else:
                mat = "coal"
            painted.append((mat, tri))
        node.add(painted)
    return root


def drop_outline(arc_steps=18, taper_steps=14, tip=1.95):
    """(radius, y) from the bottom pole to the tip: a unit circle for the
    bulb, then a cubic that leaves it on its tangent and arrives at the tip
    nearly vertical, so the sides curve in like a cartoon drop."""
    beta = math.acos(1.0 / tip)
    out = []
    for k in range(arc_steps + 1):
        theta = math.pi - (math.pi - beta) * k / arc_steps
        out.append((math.sin(theta), math.cos(theta)))
    p0 = out[-1]
    p1 = (p0[0] - 0.34 * math.cos(beta), p0[1] + 0.34 * math.sin(beta))
    p2 = (0.07, tip - 0.42)
    p3 = (0.0, tip)
    for k in range(1, taper_steps + 1):
        t = k / taper_steps
        u = 1.0 - t
        out.append((u ** 3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t ** 3 * p3[0],
                    u ** 3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t ** 3 * p3[1]))
    out[-1] = (0.0, tip)
    return out


def drop_point(outline, s, phi, lift=0.0):
    """Point on the drop at outline parameter `s` (a fractional index) and
    azimuth `phi`, raised `lift` along the surface normal."""
    i = max(0, min(len(outline) - 2, int(math.floor(s))))
    f = s - i
    (r0, y0), (r1, y1) = outline[i], outline[i + 1]
    r, y = r0 + (r1 - r0) * f, y0 + (y1 - y0) * f
    dr, dy = r1 - r0, y1 - y0
    norm = math.hypot(dr, dy) or 1.0
    nr, ny = dy / norm, -dr / norm
    r, y = r + nr * lift, y + ny * lift
    return (r * math.sin(phi), y, r * math.cos(phi)), (nr * math.sin(phi), ny, nr * math.cos(phi))


def drop_patch(outline, rows, cols, place, mat, lift):
    """A strip lying on the drop. `place(u, v)` maps the strip's own 0..1
    coordinates to (s, phi) on the drop."""
    grid = [[drop_point(outline, *place(u / rows, v / cols), lift) for v in range(cols + 1)]
            for u in range(rows + 1)]
    out = []
    for u in range(rows):
        for v in range(cols):
            a, b = grid[u][v], grid[u][v + 1]
            c, d = grid[u + 1][v + 1], grid[u + 1][v]
            for corners in ((a, b, c), (a, c, d)):
                tri = tuple(p for p, _ in corners)
                if area(tri) < 1e-9:
                    continue
                n = add(add(corners[0][1], corners[1][1]), corners[2][1])
                if dot(face_normal(tri), n) < 0.0:
                    tri = (tri[0], tri[2], tri[1])
                out.append((mat, tri))
    return out


def build_water():
    """A glossy, smooth water drop: a round bulb tapering to a curved tip,
    a long highlight down its upper left and a small glint below it."""
    root = Node("water")
    outline = drop_outline()
    drop = root.child("Drop")
    drop.add(lathe([(r, y, "water") for r, y in outline], 36))

    shine = root.child("Shine")
    centre = math.radians(-46.0)
    shine.add(drop_patch(outline, 14, 4,
        lambda u, v: (9.0 + 11.5 * u, centre + math.radians(11.0) * math.sin(math.pi * u) ** 0.7 * (2.0 * v - 1.0)),
        "water_shine", 0.018))
    shine.add(drop_patch(outline, 5, 5,
        lambda u, v: (6.2 + 1.5 * u, centre + math.radians(-3.0) + math.radians(8.5) * math.sin(math.pi * u) ** 0.8 * (2.0 * v - 1.0)),
        "water_shine", 0.018))
    return root


def build_wind():
    """A white three-blade turbine; the blades and hub spin as the `Rotor` node."""
    root = Node("wind")
    tower = root.child("Tower")
    tower.add(xf(lathe([(0.0, -1.15, "wind_white"), (0.075, -1.15, "wind_white"),
                        (0.04, -0.06, "wind_white"), (0.0, -0.06, "wind_white")], 14),
                 t=(0.0, 0.0, -0.20)))
    tower.add(xf(cylinder(0.14, 0.04, 16, "wind_grey"), t=(0.0, -1.15, -0.20)))
    tower.add(xf(beveled_box(0.15, 0.15, 0.34, 0.035, "wind_white"), t=(0.0, 0.0, -0.22)))

    rotor = root.child("Rotor", (0.0, 0.0, 0.0))
    spinner = [(0.0, -0.06, "wind_grey"), (0.08, -0.06, "wind_grey"), (0.08, 0.0, "wind_grey"),
               (0.065, 0.06, "wind_accent"), (0.035, 0.10, "wind_accent"), (0.0, 0.125, "wind_accent")]
    rotor.add(xf(lathe(spinner, 16), r=(90.0, 0.0, 0.0)))
    stations = [(0.0, 0.08, 0.05, 0.0), (0.12, 0.22, 0.036, 16.0), (0.25, 0.21, 0.03, 13.0),
                (0.5, 0.16, 0.022, 9.0), (0.75, 0.11, 0.016, 6.0), (1.0, 0.05, 0.01, 4.0)]
    for angle in (0.0, 120.0, 240.0):
        rotor.add(xf(blade(0.78, stations, "wind_white"), r=(0.0, 0.0, angle)))
    return root


def build_solar():
    """A tilted solar panel: blue cells, light grid lines, silver frame, short post."""
    root = Node("solar")
    width, depth, frame_w, gap = 1.0, 0.64, 0.045, 0.025
    cols, rows = 5, 3
    panel = []
    panel += box(width - 0.04, 0.03, depth - 0.04, "solar_grid")
    for z in (-1.0, 1.0):
        panel += xf(beveled_box(width, 0.06, frame_w, 0.012, "solar_frame"),
                    t=(0.0, 0.005, z * (depth - frame_w) / 2.0))
    for x in (-1.0, 1.0):
        panel += xf(beveled_box(frame_w, 0.06, depth - 2 * frame_w, 0.012, "solar_frame"),
                    t=(x * (width - frame_w) / 2.0, 0.005, 0.0))
    inner_w, inner_d = width - 2 * frame_w, depth - 2 * frame_w
    cell_w = (inner_w - (cols + 1) * gap) / cols
    cell_d = (inner_d - (rows + 1) * gap) / rows
    for i in range(cols):
        for j in range(rows):
            x = -inner_w / 2 + gap + cell_w / 2 + i * (cell_w + gap)
            z = -inner_d / 2 + gap + cell_d / 2 + j * (cell_d + gap)
            panel += xf(box(cell_w, 0.012, cell_d, "solar_cell"), t=(x, 0.019, z))
    tilt = 52.0
    root.child("Panel").add(xf(panel, r=(tilt, 0.0, 0.0)))

    stand = root.child("Stand")
    stand.add(xf(beveled_box(0.18, 0.05, 0.08, 0.012, "solar_post"), r=(tilt, 0.0, 0.0), t=(0.0, -0.035, -0.035)))
    stand.add(xf(cylinder(0.035, 0.42, 10, "solar_post"), t=(0.0, -0.25, -0.04)))
    stand.add(xf(cylinder(0.12, 0.035, 16, "solar_post"), t=(0.0, -0.46, -0.04)))
    return root


BUILDERS = {
    "oil": build_oil,
    "gas": build_gas,
    "coal": build_coal,
    "water": build_water,
    "wind": build_wind,
    "solar": build_solar,
}


# GLB writer ----------------------------------------------------------------

def pad4(data, fill):
    while len(data) % 4:
        data += fill
    return data


def f32(v):
    return struct.unpack("<f", struct.pack("<f", v))[0]


def weld_key(p):
    return tuple(round(c, 5) for c in p)


def smooth_normals(part):
    """Area-weighted normal per welded position, over the node's SMOOTH triangles."""
    sums = {}
    for mat, tri in part:
        if mat not in SMOOTH:
            continue
        n = face_normal(tri)
        for p in tri:
            key = weld_key(p)
            sums[key] = add(sums.get(key, (0.0, 0.0, 0.0)), n)
    return {k: mul(v, 1.0 / length(v)) if length(v) > 0.0 else (0.0, 1.0, 0.0) for k, v in sums.items()}


def to_glb(root):
    gltf = {
        "asset": {"version": "2.0", "generator": "Energy Slice tools/build_models.py"},
        "scene": 0,
        "scenes": [{"name": root.name, "nodes": [0]}],
        "nodes": [], "meshes": [], "materials": [], "accessors": [], "bufferViews": [],
        "buffers": [],
    }
    blob = bytearray()
    mat_index = {}

    def view(data, target):
        pad4(blob, b"\x00")
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data), "target": target})
        blob.extend(data)
        return len(gltf["bufferViews"]) - 1

    def accessor(view_index, component, count, kind, lo=None, hi=None):
        acc = {"bufferView": view_index, "componentType": component, "count": count, "type": kind}
        if lo is not None:
            acc["min"], acc["max"] = lo, hi
        gltf["accessors"].append(acc)
        return len(gltf["accessors"]) - 1

    def primitive(mat, tris, welded):
        positions, normals = [], []
        for tri in tris:
            n = face_normal(tri)
            n = mul(n, 1.0 / length(n))
            for p in tri:
                positions.append(tuple(f32(c) for c in p))
                normals.append(welded[weld_key(p)] if mat in SMOOTH else n)
        count = len(positions)
        pos = accessor(view(b"".join(struct.pack("<3f", *p) for p in positions), 34962), 5126, count, "VEC3",
                       [min(p[i] for p in positions) for i in range(3)],
                       [max(p[i] for p in positions) for i in range(3)])
        nrm = accessor(view(b"".join(struct.pack("<3f", *n) for n in normals), 34962), 5126, count, "VEC3")
        fmt, component = ("<H", 5123) if count <= 65535 else ("<I", 5125)
        idx = accessor(view(b"".join(struct.pack(fmt, i) for i in range(count)), 34963), component, count, "SCALAR")
        if mat not in mat_index:
            mat_index[mat] = len(gltf["materials"])
            gltf["materials"].append(material_json(mat))
        return {"attributes": {"POSITION": pos, "NORMAL": nrm}, "indices": idx, "material": mat_index[mat], "mode": 4}

    def emit(node):
        index = len(gltf["nodes"])
        entry = {"name": node.name}
        gltf["nodes"].append(entry)
        if any(abs(c) > 0.0 for c in node.translation):
            entry["translation"] = [f32(c) for c in node.translation]
        if node.part:
            groups = {}
            for mat, tri in node.part:
                groups.setdefault(mat, []).append(tri)
            welded = smooth_normals(node.part)
            gltf["meshes"].append({"name": node.name, "primitives": [primitive(m, t, welded) for m, t in groups.items()]})
            entry["mesh"] = len(gltf["meshes"]) - 1
        if node.children:
            entry["children"] = [emit(c) for c in node.children]
        return index

    emit(root)
    pad4(blob, b"\x00")
    gltf["buffers"].append({"byteLength": len(blob)})
    text = pad4(bytearray(json.dumps(gltf, separators=(",", ":")).encode("utf-8")), b" ")
    total = 12 + 8 + len(text) + 8 + len(blob)
    out = bytearray(struct.pack("<III", 0x46546C67, 2, total))
    out += struct.pack("<II", len(text), 0x4E4F534A) + text
    out += struct.pack("<II", len(blob), 0x004E4942) + blob
    return bytes(out)


def build():
    ROOT.mkdir(parents=True, exist_ok=True)
    for kind in KINDS:
        root = normalize(BUILDERS[kind]())
        path = ROOT / (kind + ".glb")
        path.write_bytes(to_glb(root))
        print("wrote %s (%d triangles)" % (path.relative_to(ROOT.parents[2]), sum(1 for _ in root_tris(root))))


def root_tris(node):
    yield from node.part
    for c in node.children:
        yield from root_tris(c)


# Checker -------------------------------------------------------------------

COMPONENTS = {5126: ("f", 4), 5125: ("I", 4), 5123: ("H", 2)}
WIDTHS = {"SCALAR": 1, "VEC3": 3}


def quat_matrix(q):
    x, y, z, w = q
    return [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
            [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
            [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]


def node_matrix(node):
    """Column-major 4x4 from a glTF node, as a row-major nested list."""
    if "matrix" in node:
        m = node["matrix"]
        return [[m[c * 4 + r] for c in range(4)] for r in range(4)]
    t = node.get("translation", [0, 0, 0])
    s = node.get("scale", [1, 1, 1])
    r = quat_matrix(node.get("rotation", [0, 0, 0, 1]))
    return [[r[i][0] * s[0], r[i][1] * s[1], r[i][2] * s[2], t[i]] for i in range(3)] + [[0, 0, 0, 1]]


def mat4_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def check_file(kind):
    path = ROOT / (kind + ".glb")
    data = path.read_bytes()
    problems = []

    def need(ok, message):
        if not ok:
            problems.append(message)
        return ok

    magic, version, total = struct.unpack_from("<III", data, 0)
    need(magic == 0x46546C67, "bad magic")
    need(version == 2, "version %d" % version)
    need(total == len(data), "header length %d, file %d" % (total, len(data)))
    json_len, json_type = struct.unpack_from("<II", data, 12)
    need(json_type == 0x4E4F534A, "first chunk is not JSON")
    need(json_len % 4 == 0, "JSON chunk not 4-byte aligned")
    gltf = json.loads(data[20:20 + json_len].decode("utf-8"))
    bin_off = 20 + json_len
    bin_len, bin_type = struct.unpack_from("<II", data, bin_off)
    need(bin_type == 0x004E4942, "second chunk is not BIN")
    need(bin_off + 8 + bin_len == len(data), "BIN chunk does not end the file")
    blob = data[bin_off + 8:bin_off + 8 + bin_len]
    need(gltf["asset"]["version"] == "2.0", "asset version")
    need(len(gltf["buffers"]) == 1 and gltf["buffers"][0]["byteLength"] <= bin_len, "buffer larger than BIN chunk")

    for i, v in enumerate(gltf["bufferViews"]):
        need(v["byteOffset"] + v["byteLength"] <= gltf["buffers"][0]["byteLength"], "bufferView %d out of bounds" % i)

    def read(index):
        acc = gltf["accessors"][index]
        v = gltf["bufferViews"][acc["bufferView"]]
        code, size = COMPONENTS[acc["componentType"]]
        width = WIDTHS[acc["type"]]
        start = v["byteOffset"] + acc.get("byteOffset", 0)
        need(acc.get("byteOffset", 0) + acc["count"] * width * size <= v["byteLength"],
             "accessor %d overruns its bufferView" % index)
        flat = struct.unpack_from("<%d%s" % (acc["count"] * width, code), blob, start)
        if width == 1:
            return acc, list(flat)
        return acc, [tuple(flat[k:k + width]) for k in range(0, len(flat), width)]

    nodes = gltf["nodes"]
    root_index = gltf["scenes"][gltf["scene"]]["nodes"][0]
    need(nodes[root_index]["name"] == kind, "root node is %r" % nodes[root_index]["name"])
    names = [n["name"] for n in nodes]
    if kind == "wind":
        need("Rotor" in names, "no Rotor node")
        if "Rotor" in names:
            rotor = nodes[names.index("Rotor")]
            need(not any(k in rotor for k in ("rotation", "scale", "matrix")), "Rotor carries rotation or scale")

    lo, hi = [math.inf] * 3, [-math.inf] * 3
    triangles = 0
    rotor_local = None

    def visit(index, parent):
        nonlocal triangles, rotor_local
        node = nodes[index]
        world = mat4_mul(parent, node_matrix(node))
        if "mesh" in node:
            local_lo, local_hi = [math.inf] * 3, [-math.inf] * 3
            for prim in gltf["meshes"][node["mesh"]]["primitives"]:
                need(prim.get("mode", 4) == 4, "non-triangle primitive")
                pos_acc, positions = read(prim["attributes"]["POSITION"])
                nrm_acc, normals = read(prim["attributes"]["NORMAL"])
                need(nrm_acc["count"] == pos_acc["count"], "normal count differs from position count")
                for axis in range(3):
                    need(abs(min(p[axis] for p in positions) - pos_acc["min"][axis]) < 1e-6
                         and abs(max(p[axis] for p in positions) - pos_acc["max"][axis]) < 1e-6,
                         "POSITION min/max wrong on %s" % node["name"])
                for n in normals:
                    if not need(abs(length(n) - 1.0) < 1e-4, "normal not unit length on %s" % node["name"]):
                        break
                _, indices = read(prim["indices"])
                need(len(indices) % 3 == 0, "index count not a multiple of 3")
                need(max(indices) < len(positions), "index out of range")
                triangles += len(indices) // 3
                smooth = gltf["materials"][prim["material"]]["name"] in SMOOTH
                for k in range(0, len(indices), 3):
                    tri = [positions[indices[k + j]] for j in range(3)]
                    fn = face_normal(tri)
                    if length(fn) > 0.0:
                        fn = mul(fn, 1.0 / length(fn))
                        agree = min(dot(fn, normals[indices[k + j]]) for j in range(3))
                        if not need(agree > (0.0 if smooth else 0.999), "normal disagrees with winding on %s" % node["name"]):
                            break
                for p in positions:
                    for axis in range(3):
                        local_lo[axis] = min(local_lo[axis], p[axis])
                        local_hi[axis] = max(local_hi[axis], p[axis])
                    w = [sum(world[r][c] * (list(p) + [1.0])[c] for c in range(4)) for r in range(3)]
                    for axis in range(3):
                        lo[axis] = min(lo[axis], w[axis])
                        hi[axis] = max(hi[axis], w[axis])
            if node["name"] == "Rotor":
                rotor_local = (local_lo, local_hi)
        for c in node.get("children", []):
            visit(c, world)

    identity = [[1.0 if r == c else 0.0 for c in range(4)] for r in range(4)]
    visit(root_index, identity)
    centre = [(lo[i] + hi[i]) / 2.0 for i in range(3)]
    span = max(hi[i] - lo[i] for i in range(3))
    need(all(abs(c) < 0.01 for c in centre), "AABB centre %s" % centre)
    need(abs(span - 1.0) < 0.01, "max span %.4f" % span)
    need(triangles <= TRI_BUDGET, "%d triangles over budget" % triangles)
    if kind == "wind" and rotor_local:
        need(rotor_local[0][2] < 0.0 < rotor_local[1][2] and abs(rotor_local[0][0] + rotor_local[1][0]) < 0.05,
             "Rotor origin is not at the hub centre")
    return {
        "kind": kind, "triangles": triangles, "min": lo, "max": hi, "centre": centre, "span": span,
        "nodes": names, "materials": len(gltf["materials"]), "bytes": len(data), "problems": problems,
    }


def check():
    failed = False
    for kind in KINDS:
        r = check_file(kind)
        print("%-5s %4d tris  min (%+.3f %+.3f %+.3f)  max (%+.3f %+.3f %+.3f)  span %.4f  %d mats  %d bytes" % (
            kind, r["triangles"], *r["min"], *r["max"], r["span"], r["materials"], r["bytes"]))
        print("      nodes: %s" % ", ".join(r["nodes"]))
        for p in r["problems"]:
            print("      FAIL: %s" % p)
            failed = True
    print("all checks passed" if not failed else "checks FAILED")
    return 1 if failed else 0


if __name__ == "__main__":
    if "--check" in sys.argv[1:]:
        sys.exit(check())
    build()
