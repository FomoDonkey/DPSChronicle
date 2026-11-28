"""DPS Chronicle logo, painted version: the chronicle that writes the fight. Original artwork, no game assets.

    blender -b --python art/logo/dpschronicle_tome.py -- OUT.png [size] [samples]

An open tome whose ink is a damage meter: glowing bars (damage red, amber, gold, healing green) rise from the right
page while a golden quill writes the longest one; a red wax seal with the addon's gold star hangs from the bookmark.
Same method as SafeLoot's logo: no renderer lighting, every material is a small "painter" that mixes a hand-picked
palette from the light direction, hollows, worn edges and brush noise. art/logo/paint.py then repaints it.
"""
import math
import random
import sys

import json

import bmesh
import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector, noise

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "tome_raw.png"
SIZE = int(argv[1]) if len(argv) > 1 else 1024
SAMPLES = int(argv[2]) if len(argv) > 2 else 32
random.seed(7)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
KEY = Vector((-0.55, -0.5, 0.85)).normalized()
RIM = Vector((0.8, 0.45, 0.35)).normalized()
FILL = Vector((0.9, -0.4, 0.15)).normalized()
GLOW_W = Vector((0.75, 0.0, 0.75))   # the bars: their light falls on pages, quill and cover


def lin(hexa):
    out = []
    for i in (0, 2, 4):
        c = int(hexa[i:i + 2], 16) / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (*out, 1)


# A tiny node language (from SafeLoot's logo) ---------------------------------------------------------------------------
class P:
    def __init__(self, name):
        self.m = bpy.data.materials.new(name)
        self.m.use_nodes = True
        self.nt = self.m.node_tree
        self.nt.nodes.clear()

    def node(self, kind, **props):
        n = self.nt.nodes.new(kind)
        for k, v in props.items():
            setattr(n, k, v)
        return n

    def put(self, sock, v):
        if isinstance(v, (int, float)):
            sock.default_value = v
        elif isinstance(v, (tuple, list, Vector)):
            sock.default_value = v if len(sock.default_value) == len(v) else (*v, 1)
        else:
            self.nt.links.new(v, sock)

    def math(self, op, a, b=None, clamp=False):
        n = self.node("ShaderNodeMath", operation=op, use_clamp=clamp)
        self.put(n.inputs[0], a)
        if b is not None:
            self.put(n.inputs[1], b)
        return n.outputs[0]

    def add(self, a, b):
        return self.math("ADD", a, b)

    def mul(self, a, b):
        return self.math("MULTIPLY", a, b)

    def vec(self, op, a, b=None):
        n = self.node("ShaderNodeVectorMath", operation=op)
        self.put(n.inputs[0], a)
        if b is not None:
            self.put(n.inputs[3 if op == "SCALE" else 1], b)
        return n.outputs["Value"] if op in ("DOT_PRODUCT", "LENGTH", "DISTANCE") else n.outputs["Vector"]

    def remap(self, v, a, b, c=0.0, d=1.0, smooth=False):
        n = self.node("ShaderNodeMapRange", clamp=True, interpolation_type="SMOOTHSTEP" if smooth else "LINEAR")
        self.put(n.inputs["Value"], v)
        for key, val in (("From Min", a), ("From Max", b), ("To Min", c), ("To Max", d)):
            n.inputs[key].default_value = val
        return n.outputs["Result"]

    def noise(self, vector, scale, detail=3.0, rough=0.55):
        n = self.node("ShaderNodeTexNoise")
        self.put(n.inputs["Vector"], vector)
        n.inputs["Scale"].default_value, n.inputs["Detail"].default_value, n.inputs["Roughness"].default_value = scale, detail, rough
        return n.outputs[0], n.outputs[1]

    def ramp(self, fac, stops):
        n = self.node("ShaderNodeValToRGB")
        cr = n.color_ramp
        cr.interpolation = "EASE"
        while len(cr.elements) > 1:
            cr.elements.remove(cr.elements[0])
        cr.elements[0].position, cr.elements[0].color = stops[0][0], lin(stops[0][1])
        for pos, col in stops[1:]:
            cr.elements.new(pos).color = lin(col)
        self.put(n.inputs["Fac"], fac)
        return n.outputs["Color"]

    def mix(self, fac, a, b, mode="MIX"):
        n = self.node("ShaderNodeMix", data_type="RGBA", blend_type=mode)
        self.put(n.inputs[0], fac)
        self.put(n.inputs[6], a)
        self.put(n.inputs[7], b)
        return n.outputs[2]

    def out(self, color, strength=1.0):
        e = self.node("ShaderNodeEmission")
        self.put(e.inputs["Color"], color)
        self.put(e.inputs["Strength"], strength)
        o = self.node("ShaderNodeOutputMaterial")
        self.nt.links.new(e.outputs[0], o.inputs[0])
        return self.m


def painted(name, palette, edge, lines=None, metal=0.0, brush=0.2, brush_scale=3.2, edge_width=0.06, ao_dist=0.7, rim=0.3,
            bevel=0.03, glow=0.7, scratch=0.0, hollow="140a08", rim_colour="d0602a"):
    """palette: five colours from the darkest shadow to the painted light; edge: colour of the worn edges."""
    p = P(name)
    geo = p.node("ShaderNodeNewGeometry")
    coord = p.node("ShaderNodeTexCoord").outputs["Object"]
    bev = p.node("ShaderNodeBevel", samples=8)
    bev.inputs["Radius"].default_value = bevel
    n0 = bev.outputs["Normal"]
    _, wob = p.noise(coord, brush_scale, 2.5)
    n = p.vec("NORMALIZE", p.vec("ADD", n0, p.vec("SCALE", p.vec("SUBTRACT", wob, (0.5, 0.5, 0.5)), 0.5 if metal else 0.4)))
    key = p.add(p.mul(p.vec("DOT_PRODUCT", n, KEY), 0.5), 0.5)
    key = p.add(key, p.mul(p.math("MAXIMUM", p.vec("DOT_PRODUCT", n, FILL), 0.0), 0.3))
    ao = p.node("ShaderNodeAmbientOcclusion", samples=8)
    ao.inputs["Distance"].default_value = ao_dist
    occ = ao.outputs["AO"]
    conv = p.node("ShaderNodeAmbientOcclusion", samples=8, inside=True, only_local=True)
    conv.inputs["Distance"].default_value = edge_width
    convex = p.math("SUBTRACT", 1.0, conv.outputs["AO"])
    streak, _ = p.noise(p.vec("MULTIPLY", coord, (1.0, 2.6, 1.0)), brush_scale * 0.9, 4, 0.6)
    fine, _ = p.noise(coord, brush_scale * 5.5, 4, 0.65)
    fac = p.mul(key, p.remap(occ, 0.2, 1.0, 0.18, 1.0))
    fac = p.add(fac, p.mul(p.math("SUBTRACT", streak, 0.5), brush * 1.5))
    fac = p.add(fac, p.mul(p.math("SUBTRACT", fine, 0.5), brush * 0.7))
    if lines:  # page edges, leather grain...: stripes along one axis
        sx, sy, sz, depth = lines
        grain, _ = p.noise(p.vec("MULTIPLY", coord, (sx, sy, sz)), 1.0, 4, 0.55)
        st = p.remap(p.math("ABSOLUTE", p.math("SUBTRACT", p.math("FRACT", p.mul(grain, 6.0)), 0.5)), 0.0, 0.22, 0.0, 1.0, True)
        fac = p.mul(fac, p.add(1.0 - depth, p.mul(st, depth)))
    if scratch:
        sc, _ = p.noise(p.vec("MULTIPLY", coord, (2.2, 2.2, 14.0)), 2.4, 2, 0.5)
        fac = p.add(fac, p.mul(p.remap(sc, 0.63, 0.7), scratch))
        pit, _ = p.noise(coord, 7.0, 3, 0.7)
        fac = p.math("SUBTRACT", fac, p.mul(p.remap(pit, 0.62, 0.74), scratch * 0.9))
    col = p.ramp(fac, list(zip((0.09, 0.3, 0.49, 0.67, 0.89), palette)))
    if metal:
        refl = p.vec("REFLECT", p.vec("SCALE", KEY, -1.0), n)
        hit = p.math("MAXIMUM", p.vec("DOT_PRODUCT", refl, geo.outputs["Incoming"]), 0.0)
        glint = p.remap(p.add(p.math("POWER", hit, 7.0), p.mul(p.math("SUBTRACT", fine, 0.5), 0.5)), 0.34, 0.62, 0.0, metal, True)
        col = p.mix(glint, col, lin(edge))
    worn = p.mul(p.remap(convex, 0.22, 0.5, 0, 1, True), p.remap(streak, 0.34, 0.6, 0.15, 1))
    worn = p.mul(worn, p.remap(key, 0.3, 0.8, 0.12, 1.0))
    col = p.mix(p.mul(worn, p.remap(occ, 0.2, 0.7, 0.2, 1.0)), col, lin(edge))
    col = p.mix(p.mul(p.remap(occ, 0.62, 0.1, 0, 0.82, True), 1.0), col, lin(hollow))
    # ember light from behind
    facing = p.math("SUBTRACT", 1.0, p.math("ABSOLUTE", p.vec("DOT_PRODUCT", n0, geo.outputs["Incoming"])))
    back = p.mul(p.mul(p.math("POWER", facing, 2.2), p.remap(convex, 0.12, 0.4, 0.06, 1.0, True)),
                 p.math("MAXIMUM", p.vec("DOT_PRODUCT", n, RIM), 0.0))
    col = p.mix(p.mul(p.remap(back, 0.1, 0.45, 0, rim * 2.2, True), p.remap(fine, 0.3, 0.6, 0.6, 1)), col, lin(rim_colour))
    if glow:  # the light of the glowing bars on what surrounds them
        d = p.vec("SUBTRACT", GLOW_W, geo.outputs["Position"])
        dist = p.vec("LENGTH", d)
        lam = p.remap(p.vec("DOT_PRODUCT", n, p.vec("NORMALIZE", d)), -0.25, 0.8)
        amt = p.mul(p.mul(lam, p.remap(dist, 1.5, 0.2, 0, 1, True)), glow)
        col = p.mix(p.math("MINIMUM", amt, 0.9), col, lin("f0703a"), "SCREEN")
    return p.out(col)


def flat(name, colour, strength=1.0):
    return P(name).out(lin(colour), strength)


def glowing(name, core, mid, outer):
    """A glowing ink bar: white-hot core along its middle, the colour toward the edges (object coords: y across)."""
    p = P(name)
    coord = p.node("ShaderNodeTexCoord").outputs["Object"]
    sep = p.node("ShaderNodeSeparateXYZ")
    p.put(sep.inputs[0], coord)
    across = p.math("ABSOLUTE", sep.outputs["Y"])
    wob, _ = p.noise(coord, 9.0, 3)
    t = p.add(p.mul(across, 7.5), p.mul(p.math("SUBTRACT", wob, 0.5), 0.35))
    col = p.ramp(t, ((0.05, core), (0.45, mid), (0.95, outer)))
    return p.out(col, 1.0)


LEATHER = painted("leather", ("0c0405", "250a0b", "4a1413", "6e2219", "93402a"), "d08a54", lines=(1.0, 1.0, 1.0, 0.0),
                  brush=0.3, scratch=0.25, edge_width=0.05, rim=0.35)
GOLD = painted("gold", ("1d0c05", "4a2509", "8a5414", "c58e2a", "f0c85a"), "fff2b0", metal=0.85, brush=0.24, scratch=0.2,
               edge_width=0.05, glow=0.4)
PAGE = painted("page", ("2e1b10", "6b4a2c", "a9875a", "d6bb88", "f3e3bd"), "fff6dc", brush=0.18, brush_scale=2.6,
               edge_width=0.04, rim=0.2, glow=0.9, hollow="2a160c")
PAGE_EDGE = painted("page edge", ("2a1405", "6a400e", "a8741f", "d6a63c", "f5d57c"), "fff2c0", lines=(0.6, 0.6, 70.0, 0.4),
                    brush=0.14, edge_width=0.03, rim=0.25, glow=0.5)
INK = flat("ink", "1e0f0c")
FEATHER = painted("feather", ("1c0d05", "543008", "9a6a1e", "d8ac58", "f8e4ac"), "fff4d2", lines=(2.5, 1.0, 12.0, 0.4),
                  brush=0.22, edge_width=0.04, rim=0.45, glow=0.5)
WAX = painted("wax", ("120102", "3a0306", "6c0b0c", "9a1a15", "c83a28"), "f07a5a", brush=0.2, edge_width=0.05, rim=0.3, glow=0.3,
              bevel=0.05)
RIBBON = painted("ribbon", ("0e0102", "2a0406", "520a0b", "7c1512", "a8301f"), "d8604a", lines=(1.0, 30.0, 1.0, 0.3),
                 brush=0.2, edge_width=0.04, rim=0.3)
BAR_COLOURS = {
    "red": ("fff1df", "ff5a3a", "b3140f"),
    "amber": ("fff4dc", "ff9a2e", "b84a0a"),
    "gold": ("fffbe6", "ffd457", "b98410"),
    "green": ("f2ffe8", "5df07c", "128a30"),
}
no_ink = bpy.data.collections.new("no ink")


# Geometry -----------------------------------------------------------------------------------------------------------
def finish(ob, mat, angle=38):
    me = ob.data
    me.materials.append(mat)
    for poly in me.polygons:
        poly.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(angle))
    scene.collection.objects.link(ob)
    return ob


def rough(bm, amount, freq=1.7, seed=0.0):
    for v in bm.verts:
        q = v.co * freq + Vector((seed, seed * 1.7, -seed))
        v.co += Vector(noise.noise_vector(q)) * amount


def mesh(verts, faces, mat, angle=38, jitter=0.0, freq=1.7, matrix=None):
    bm = bmesh.new()
    vs = [bm.verts.new(v) for v in verts]
    for f in faces:
        try:
            bm.faces.new([vs[i] for i in f])
        except ValueError:
            pass
    if jitter:
        rough(bm, jitter, freq, random.uniform(0, 50))
    if matrix is not None:
        for v in bm.verts:
            v.co = matrix @ v.co
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("mesh")
    bm.to_mesh(me)
    bm.free()
    return finish(bpy.data.objects.new("mesh", me), mat, angle)


def box(size, loc, mat, rot=(0, 0, 0), jitter=0.012, cuts=4, bev=0.03):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bev, segments=1, affect="EDGES", profile=0.5)
    bmesh.ops.subdivide_edges(bm, edges=list(bm.edges), cuts=cuts, use_grid_fill=True)
    rough(bm, jitter, 1.6, random.uniform(0, 50))
    m = Matrix.Translation(loc) @ Matrix.Rotation(rot[2], 4, "Z") @ Matrix.Rotation(rot[1], 4, "Y") @ Matrix.Rotation(rot[0], 4, "X")
    for v in bm.verts:
        v.co = m @ v.co
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("box")
    bm.to_mesh(me)
    bm.free()
    return finish(bpy.data.objects.new("box", me), mat)


def grid_solid(top, bottom_z, mat, angle=40, jitter=0.0):
    """A solid from a grid of top points top[i][j] = (x, y, z), walls down to bottom_z."""
    ni, nj = len(top), len(top[0])
    v, f = [], []
    for i in range(ni):
        for j in range(nj):
            v.append(top[i][j])
    base = len(v)
    for i in range(ni):
        for j in range(nj):
            x, y, _ = top[i][j]
            v.append((x, y, bottom_z))
    for i in range(ni - 1):
        for j in range(nj - 1):
            a, b, c, d = i * nj + j, (i + 1) * nj + j, (i + 1) * nj + j + 1, i * nj + j + 1
            f.append((a, b, c, d))
            f.append((base + d, base + c, base + b, base + a))
    ring = [(i, 0) for i in range(ni)] + [(ni - 1, j) for j in range(1, nj)] + \
           [(i, nj - 1) for i in range(ni - 2, -1, -1)] + [(0, j) for j in range(nj - 2, 0, -1)]
    for k in range(len(ring)):
        i0, j0 = ring[k]
        i1, j1 = ring[(k + 1) % len(ring)]
        a, b = i0 * nj + j0, i1 * nj + j1
        f.append((a, b, base + b, base + a))
    return mesh(v, f, mat, angle, jitter, 2.0)


# The tome -------------------------------------------------------------------------------------------------------------
PW, PD = 1.72, 2.3          # page width (from the spine) and depth
COVER_Z = 0.0


def page_z(u, side):
    """Height of the page surface at u (0 = spine, 1 = outer edge): pages rise from the gutter, curl a little."""
    rise = 1 - (1 - min(1.0, u * 1.25)) ** 2.4
    return 0.09 + 0.34 * rise - 0.07 * u ** 5 + 0.015 * math.sin(u * 9 + side)


def page_point(u, y, side, lift=0.0):
    return (side * (0.04 + u * PW), y, page_z(u, side) + lift)


NI, NJ = 26, 14
for side in (-1, 1):
    # cover board, a little bigger than the pages, a shallow V
    box((PW + 0.22, PD + 0.26, 0.13), (side * (PW / 2 + 0.08), 0, COVER_Z), LEATHER, (0, side * -0.05, 0), 0.01, 5, 0.04)
    box((0.035, PD + 0.12, 0.02), (side * (PW + 0.135), 0, 0.122), GOLD, (0, side * -0.05, 0), 0.003, 3, 0.008)
    for sy in (-1, 1):
        box((PW - 0.05, 0.035, 0.02), (side * (PW / 2 + 0.1), sy * (PD / 2 + 0.085), 0.078), GOLD, (0, side * -0.05, 0), 0.003, 3, 0.008)
    # gold corner guards on the outer corners
    for sy in (-1, 1):
        cx, cy = side * (PW + 0.12), sy * (PD / 2 + 0.06)
        tri = [(cx, cy, 0.075), (cx - side * 0.42, cy, 0.075), (cx, cy - sy * 0.42, 0.075),
               (cx, cy, -0.07), (cx - side * 0.42, cy, -0.07), (cx, cy - sy * 0.42, -0.07)]
        mesh(tri, [(0, 1, 2), (5, 4, 3), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)], GOLD, 30, 0.006, 4)
    # page block (edges striped like stacked pages) and the top sheet
    top = [[page_point(i / (NI - 1), -PD / 2 + PD * j / (NJ - 1), side) for j in range(NJ)] for i in range(NI)]
    grid_solid(top, 0.05, PAGE_EDGE, 50)
    sheet = [[page_point(i / (NI - 1), -PD / 2 + 0.01 + (PD - 0.02) * j / (NJ - 1), side, 0.006) for j in range(NJ)] for i in range(NI)]
    grid_solid(sheet, 0.0, PAGE, 60)

# spine under the gutter
v, f = [], []
for k in range(13):
    a = math.pi * k / 12
    for y in (-PD / 2 - 0.13, PD / 2 + 0.13):
        v.append((0.16 * math.cos(a), y, -0.06 - 0.12 * math.sin(a)))
for k in range(12):
    f.append((2 * k, 2 * k + 2, 2 * k + 3, 2 * k + 1))
mesh(v, f, LEATHER, 40, 0.004)


# Ink on the left page: lines of writing (and a drawn initial) ---------------------------------------------------------
def ink_stroke(u0, u1, y, side, width=0.02):
    n = 10
    pts = [page_point(u0 + (u1 - u0) * k / (n - 1), y + 0.022 * math.sin(k * 2.3 + y * 9 + u0 * 30), side, 0.014) for k in range(n)]
    vv, ff = [], []
    for k, q in enumerate(pts):
        vv += [(q[0], q[1] - width / 2, q[2]), (q[0], q[1] + width / 2, q[2])]
    for k in range(n - 1):
        ff.append((2 * k, 2 * k + 2, 2 * k + 3, 2 * k + 1))
    return mesh(vv, ff, INK, 60)


rng = random.Random(11)
for row in range(10):
    y = 0.88 - row * 0.185
    u = 0.12
    while u < 0.86:
        w = rng.uniform(0.05, 0.15)
        ink_stroke(u, min(0.88, u + w), y, -1)
        u += w + rng.uniform(0.03, 0.06)

# Glowing bars on the right page: the meter written as ink --------------------------------------------------------------
BAR_OBJS = []
BARS = (("red", 0.98), ("amber", 0.78), ("gold", 0.6), ("green", 0.44))
BAR_W, BAR_H = 0.25, 0.012


def taper(t):
    return 1.0 if t < 0.86 else max(0.8, 1 - (t - 0.86) / 0.14 * 0.2)

for k, (colour, length) in enumerate(BARS):
    y = 0.68 - k * 0.43
    u0, u1 = 0.1, 0.1 + 0.78 * length
    n = 24
    vv, ff = [], []
    for i in range(n):
        u = u0 + (u1 - u0) * i / (n - 1)
        x, yy, z = page_point(u, y, 1, 0.012)
        w = BAR_W / 2 * taper(i / (n - 1)) * (1 + 0.05 * math.sin(i * 1.9 + k))
        for sy, sz in ((-1, 0), (-1, 1), (1, 1), (1, 0)):
            vv.append((x, yy + sy * w, z + sz * BAR_H))
    for i in range(n - 1):
        for s in range(4):
            b = (s + 1) % 4
            ff.append((i * 4 + s, i * 4 + b, (i + 1) * 4 + b, (i + 1) * 4 + s))
    ff += [(0, 1, 2, 3), ((n - 1) * 4 + 3, (n - 1) * 4 + 2, (n - 1) * 4 + 1, (n - 1) * 4)]
    # object coords centred on the bar's axis, so the material can make a hot core
    ob = mesh([(a - 0.0, b - y, c) for a, b, c in vv], ff, glowing("bar " + colour, *BAR_COLOURS[colour]), 60, 0.0, 2,
              Matrix.Translation((0, y, 0)))
    BAR_OBJS.append(ob)

TIP = Vector(page_point(0.1 + 0.78 * 0.98, 0.68, 1, 0.1))


# The quill: a golden feather writing the longest bar -------------------------------------------------------------------
def catmull(pts, per):
    out, n = [], len(pts)
    for i in range(n - 1):
        p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, n - 1)]
        for k in range(per):
            t = k / per
            out.append(Vector([0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3)
                               for a, b, c, d in zip(p0, p1, p2, p3)]))
    out.append(Vector(pts[-1]))
    return out


AX = Vector((0.22, 0.5, 1.0)).normalized()     # from the nib up to the feather's end
SIDE = AX.cross(Vector((0, -1, 0.25))).normalized()   # across the vane, facing the camera
LIFT = AX.cross(SIDE).normalized()
FRAME = Matrix(((SIDE.x, LIFT.x, AX.x, TIP.x), (SIDE.y, LIFT.y, AX.y, TIP.y), (SIDE.z, LIFT.z, AX.z, TIP.z), (0, 0, 0, 1)))
L = 2.15
# nib (gold)
nib = []
for i, t in enumerate((0.0, 0.42)):
    c = TIP + AX * t
    r = 0.012 + 0.05 * t / 0.42
    for k in range(10):
        a = 2 * math.pi * k / 10
        off = SIDE * math.cos(a) * r + SIDE.cross(AX) * math.sin(a) * r * 0.7
        nib.append(tuple(c + off))
nf = [(k, (k + 1) % 10, 10 + (k + 1) % 10, 10 + k) for k in range(10)] + [tuple(range(10, 20))]
mesh(nib, nf, GOLD, 40, 0.002)


def bend(t):
    """The rachis bows gently to one side."""
    return 0.16 * t * t


def split(t, at, depth):
    """A narrow V where the barbs part."""
    return depth * max(0.0, 1 - abs(t - at) / 0.028)


# vane, built in the feather's own frame (x across, z along the rachis) so its barbs run across it
N = 64
vv, ff = [], []
for i in range(N):
    t = i / (N - 1)
    z = 0.3 + t * (L - 0.3)
    sh = math.sin(math.pi * t) ** 0.62 * (1 - 0.3 * t)
    wl = max(0.0, 0.34 * sh - split(t, 0.44, 0.12) - split(t, 0.66, 0.08) - split(t, 0.82, 0.05))
    wr = max(0.0, 0.21 * sh - split(t, 0.57, 0.06) - split(t, 0.76, 0.045))
    xc = bend(z / L)
    vv += [(xc - wl, 0.04 * wl, z + 0.16 * wl), (xc, 0.025, z), (xc + wr, 0.03 * wr, z + 0.12 * wr)]
for i in range(N - 1):
    ff += [(i * 3, (i + 1) * 3, (i + 1) * 3 + 1, i * 3 + 1), (i * 3 + 1, (i + 1) * 3 + 1, (i + 1) * 3 + 2, i * 3 + 2)]
vane = mesh(vv, ff, FEATHER, 75, 0.0)
vane.matrix_world = FRAME
vane.modifiers.new("thick", "SOLIDIFY").thickness = 0.03
# rachis: a gold shaft that thins to the tip
sv, sf = [], []
M_ = 40
for i in range(M_):
    t = i / (M_ - 1)
    z = t * L
    r = 0.04 * (1 - t) + 0.008
    for k in range(8):
        a = 2 * math.pi * k / 8
        sv.append((bend(z / L) + math.cos(a) * r, 0.045 + math.sin(a) * r, z))
for i in range(M_ - 1):
    for k in range(8):
        b = (k + 1) % 8
        sf.append((i * 8 + k, i * 8 + b, (i + 1) * 8 + b, (i + 1) * 8 + k))
shaft = mesh(sv, sf, GOLD, 40, 0.0)
shaft.matrix_world = FRAME

# Bookmark ribbon from the gutter, hanging over the front edge, ending in a wax seal -----------------------------------
rib = catmull([(0.05, -0.2, 0.12), (0.12, -0.9, 0.16), (0.2, -1.28, 0.12), (0.26, -1.42, -0.12), (0.3, -1.46, -0.36)], 10)
rv, rf = [], []
for i, q in enumerate(rib):
    tw = 0.075 + 0.015 * math.sin(i * 0.7)
    rv += [tuple(q + Vector((-tw, 0, 0))), tuple(q + Vector((tw, 0, 0)))]
for i in range(len(rib) - 1):
    rf.append((2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1))
r = mesh(rv, rf, RIBBON, 60, 0.004)
r.modifiers.new("thick", "SOLIDIFY").thickness = 0.02
SEAL_C = Vector((0.32, -1.52, -0.46))
SEAL_N = Vector((0.12, -1.0, 0.35)).normalized()
q = SEAL_N.to_track_quat("Z", "Y").to_matrix().to_4x4()
M = Matrix.Translation(SEAL_C) @ q @ Matrix.Scale(0.62, 4)
v, f, K = [], [], 28
for ring, (rad, z) in enumerate(((0.46, -0.06), (0.5, 0.0), (0.47, 0.07), (0.36, 0.1), (0.0, 0.1))):
    for k in range(K):
        a = 2 * math.pi * k / K
        wob = 1 + 0.08 * math.sin(a * 5 + 1) + 0.05 * math.sin(a * 11)
        v.append((rad * wob * math.cos(a), rad * wob * math.sin(a), z))
for ring in range(4):
    for k in range(K):
        b = (k + 1) % K
        f.append((ring * K + k, ring * K + b, (ring + 1) * K + b, (ring + 1) * K + k))
f.append(tuple(range(K - 1, -1, -1)))
mesh(v, f, WAX, 35, 0.008, 3, M)
# the gold star pressed into the wax
sv, sf = [], []
for k in range(10):
    a = math.pi / 2 + math.pi * k / 5
    rad = 0.27 if k % 2 == 0 else 0.11
    sv.append((rad * math.cos(a), rad * math.sin(a), 0.115))
    sv.append((rad * math.cos(a) * 0.9, rad * math.sin(a) * 0.9, 0.16))
sv += [(0, 0, 0.115), (0, 0, 0.19)]
for k in range(10):
    b = (k + 1) % 10
    sf.append((2 * k, 2 * b, 2 * b + 1, 2 * k + 1))
    sf.append((2 * k + 1, 2 * b + 1, 21))
mesh(sv, sf, GOLD, 25, 0.0, 2, M)

# Camera -------------------------------------------------------------------------------------------------------------
cam_data = bpy.data.cameras.new("cam")
cam_data.lens = 70
cam = bpy.data.objects.new("cam", cam_data)
cam.location = (0.3, -7.4, 6.4)
cam.rotation_euler = (Vector((0.15, 0.25, 0.35)) - Vector(cam.location)).to_track_quat("-Z", "Y").to_euler()
scene.collection.objects.link(cam)
scene.camera = cam

scene.render.engine = "CYCLES"
scene.cycles.samples = SAMPLES
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 0
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = SIZE
scene.view_settings.view_transform = "Standard"
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.render.filepath = OUT
scene.render.use_freestyle = True
scene.render.line_thickness_mode = "ABSOLUTE"
scene.render.line_thickness = 2.4 * SIZE / 1024
fs = scene.view_layers[0].freestyle_settings
fs.crease_angle = math.radians(128)
ls = fs.linesets[0] if fs.linesets else fs.linesets.new("ink")
ls.select_by_collection = True
ls.collection = no_ink
ls.collection_negation = "EXCLUSIVE"
ls.select_silhouette = ls.select_border = ls.select_crease = True
style = ls.linestyle or bpy.data.linestyles.new("ink")
ls.linestyle = style
style.color = lin("0d0605")[:3]
style.alpha = 0.85
style.thickness = 2.4 * SIZE / 1024
bpy.ops.render.render(write_still=True)
print("rendered", OUT)
tip = world_to_camera_view(scene, cam, TIP)
with open(OUT[:-4] + "_meta.json", "w") as fh:
    json.dump({"tip": [tip.x, tip.y]}, fh)

# A second pass: only the bars, white, everything else a holdout (so the finish knows exactly where the light is,
# and what hides it)
hold = bpy.data.materials.new("hold")
hold.use_nodes = True
hold.node_tree.nodes.clear()
hn = hold.node_tree.nodes.new("ShaderNodeHoldout")
ho = hold.node_tree.nodes.new("ShaderNodeOutputMaterial")
hold.node_tree.links.new(hn.outputs[0], ho.inputs[0])
white = flat("white", "ffffff")
for ob in scene.objects:
    if ob.type == "MESH":
        ob.data.materials.clear()
        ob.data.materials.append(white if ob in BAR_OBJS else hold)
scene.render.use_freestyle = False
scene.cycles.samples = max(4, SAMPLES // 4)
scene.render.filepath = OUT[:-4] + "_bars.png"
bpy.ops.render.render(write_still=True)
print("rendered", scene.render.filepath)
