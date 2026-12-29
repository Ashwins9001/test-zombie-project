"""Survivor heads, hairstyles and face markings -> assets/models/heads.glb

Head pivot space (same as humanoid.gd): skull centre at (0, 0.1, 0), face
toward -z, neck joint at the origin. Every head is one high-resolution mesh
deformed from an ellipsoid by a sculpt function: a flatter face, eye sockets,
brow ridge, cheekbones, a real nose with nostrils, lips, a chin and jaw angle
that narrow toward the neck, and ears. Eyes (whites + irises), brows and
lashes are separate parts in the same object.

  M_Head_0..2  male faces: Rugged (square jaw, heavy brow), Lean (long face,
               sharp cheekbones), Broad (wide jaw, flat nose)
  F_Head_0..2  female faces: Classic (soft oval), Sharp (high cheekbones,
               pointed chin), Round (soft round cheeks, big eyes)
  <head>_Mark_<k>  face markings that sit just above that head's skin:
               Scar (across the left eye), Paint (a war-paint band over the
               eyes), Cyber (glowing lines on the cheeks), Freckles
  H_*          hairstyles built as a shell that fits the skull plus swept
               strand clumps: see HAIR below. All end above the collar line
               (y > -0.03) so they never poke through armour.

Materials swapped in game: Skin, Lip, Iris (eye colour), Brow and Hair (hair
colour), Mark (marking colour; Cyber glows). Eye, Lash, Dark are kept.
All geometry is generated here, so it's free to use.
"""
import bpy, bmesh, math, os
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

SKIN = material("Skin", (0.75, 0.55, 0.45), 0.55, 0.0)
LIP = material("Lip", (0.6, 0.3, 0.3), 0.45, 0.0)
EYE = material("Eye", (0.9, 0.88, 0.85), 0.25, 0.0)
IRIS = material("Iris", (0.25, 0.4, 0.55), 0.2, 0.0)
BROW = material("Brow", (0.1, 0.07, 0.05), 0.8, 0.0)
LASH = material("Lash", (0.02, 0.02, 0.02), 0.8, 0.0)
HAIR = material("Hair", (0.12, 0.08, 0.05), 0.5, 0.0)
DARK = material("Dark", (0.05, 0.05, 0.055), 0.6, 0.0)
MARK = material("Mark", (0.08, 0.08, 0.1), 0.6, 0.0)

def cone(name, col, a, b, r, mat, verts=10):
    return cylinder(name, col, a, b, r, 0.0005, mat, verts=verts)


CY = 0.1  # skull centre height
RX, RY, RZ = 0.098, 0.124, 0.112


def ss(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def gauss(dx, dy, sx, sy):
    return math.exp(-(dx * dx) / (2 * sx * sx) - (dy * dy) / (2 * sy * sy))


# Face parameters per variant.
FACES = {
    "M_Head_0": dict(fem=0, jaw=0.9, chin=0.012, chin_w=0.024, brow=0.011, cheek=0.006, nose=1.0, nose_w=1.1, lips=0.8, eye=1.0, long=1.0),
    "M_Head_1": dict(fem=0, jaw=0.8, chin=0.01, chin_w=0.018, brow=0.008, cheek=0.011, nose=1.15, nose_w=0.9, lips=0.75, eye=0.95, long=1.07),
    "M_Head_2": dict(fem=0, jaw=0.96, chin=0.008, chin_w=0.03, brow=0.01, cheek=0.007, nose=0.85, nose_w=1.35, lips=0.95, eye=1.0, long=0.97),
    "F_Head_0": dict(fem=1, jaw=0.74, chin=0.007, chin_w=0.017, brow=0.003, cheek=0.009, nose=0.8, nose_w=0.8, lips=1.25, eye=1.1, long=0.98),
    "F_Head_1": dict(fem=1, jaw=0.68, chin=0.01, chin_w=0.012, brow=0.003, cheek=0.013, nose=0.85, nose_w=0.75, lips=1.15, eye=1.08, long=1.02),
    "F_Head_2": dict(fem=1, jaw=0.8, chin=0.005, chin_w=0.02, brow=0.002, cheek=0.008, nose=0.72, nose_w=0.85, lips=1.3, eye=1.18, long=0.95),
}


def sculpt(u, f):
    """u: unit direction from the skull centre (Godot axes). Returns the
    surface point relative to the skull centre."""
    x, y, z = u.x * RX, u.y * RY * f["long"], u.z * RZ
    # Back of the skull a bit fuller, top a bit flatter.
    if z > 0:
        z *= 1.06
    if y > 0.06:
        y = 0.06 + (y - 0.06) * 0.92
    # Jaw: narrow toward the chin, pull the back of the lower skull into the neck.
    low = ss(0.0, -0.11, y)
    x *= 1.0 - (1.0 - f["jaw"]) * low - 0.12 * ss(-0.06, -0.13, y)
    if z > 0:
        z *= 1.0 - 0.38 * ss(-0.02, -0.12, y)
    front = ss(0.0, -0.06, z)
    # Flatter face plane: the sides of the face pull back.
    z *= 1.0 - 0.22 * front * ss(0.03, 0.085, abs(x))
    off = 0.0
    ax = abs(x)
    e = f["eye"]
    # Eye sockets, brow ridge, cheekbones, temples.
    off -= 0.013 * e * gauss(ax - 0.037, y - 0.016, 0.019 * e, 0.014 * e)
    off += f["brow"] * gauss(ax - 0.035, y - 0.041, 0.03, 0.009)
    off += f["cheek"] * gauss(ax - 0.056, y + 0.012, 0.018, 0.016)
    off -= 0.004 * gauss(ax - 0.08, y - 0.045, 0.012, 0.025)
    # Nose: a ridge from the brow to a rounded tip, flaring nostrils.
    n, nw = f["nose"], f["nose_w"]
    t = ss(0.03, -0.03, y)  # 0 at the bridge, 1 at the tip
    ridge_w = (0.007 + 0.006 * t) * nw
    if -0.042 < y < 0.035:
        off += n * (0.005 + 0.015 * t * t) * gauss(x, 0.0, ridge_w * (1.0 + 0.5 * t), 1.0) * ss(-0.042, -0.028, y)
    off += n * 0.008 * gauss(ax - 0.014 * nw, y + 0.03, 0.007 * nw, 0.006)  # nostril wings
    off -= 0.004 * gauss(x, y + 0.045, 0.006, 0.004)  # philtrum
    # Mouth: upper and lower lip with a line between, corners tucked in.
    lp = f["lips"]
    lip_w = 0.022 if f["fem"] else 0.024
    off += 0.006 * lp * gauss(x, y + 0.054, lip_w, 0.0045)
    off += 0.007 * lp * gauss(x, y + 0.064, lip_w * 0.9, 0.005)
    off -= 0.004 * gauss(x, y + 0.059, lip_w * 1.1, 0.0016)
    off -= 0.003 * gauss(ax - lip_w * 1.15, y + 0.059, 0.005, 0.005)
    # Chin and the hollow above it.
    off -= 0.003 * gauss(x, y + 0.074, 0.016, 0.004)
    off += f["chin"] * gauss(x, y + 0.088, f["chin_w"], 0.012)
    z -= off * front
    # Male jaw corners.
    if not f["fem"]:
        x += math.copysign(0.006, x) * gauss(0, y + 0.065, 1, 0.015) * ss(0.02, -0.02, z) * (1 if z < 0.03 else 0)
    return Vector((x, y, z))


def is_lip(p):
    return (p.x / 0.023) ** 2 + ((p.y + 0.059) / 0.0105) ** 2 < 1.0 and p.z < -0.07


def build_head(name, col, f):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=72, v_segments=54, radius=1.0)
    for v in bm.verts:
        g = Vector((v.co.x, v.co.z, -v.co.y))  # blender -> godot direction
        p = sculpt(g.normalized(), f)
        v.co = G(p.x, p.y + CY, p.z)
    bm.normal_update()
    lip_faces = []
    for face in bm.faces:
        c = face.calc_center_median()
        gp = Vector((c.x, c.z - CY, -c.y))
        if is_lip(gp):
            face.material_index = 1
    ob = mesh_object(name, bm, col, SKIN, smooth=True)
    ob.data.materials.append(LIP)
    parts = [ob]
    # Ears: a rim and a bowl, set flat against the side of the head.
    for sx in (-1, 1):
        parts.append(sphere("Ear", col, (sx * (RX * 0.98), CY - 0.005, 0.012), 1.0, SKIN, scale=(0.012, 0.03, 0.019), segs=16))
        parts.append(sphere("Lobe", col, (sx * (RX * 0.96), CY - 0.03, 0.006), 1.0, SKIN, scale=(0.009, 0.011, 0.01), segs=10))
    # Eyes: whites sunk into the sockets, irises and pupils.
    e = f["eye"]
    for sx in (-1, 1):
        ex = sx * 0.036
        sp = sculpt(Vector((ex / RX, 0.016 / RY, -1.0)).normalized(), f)
        ez = sp.z
        r = 0.0125 * e
        c = ez + r * 0.55  # the eyeball bulges just out of the socket
        parts.append(sphere("Eye", col, (ex, CY + 0.016, c), r, EYE, scale=(1.15, 0.85, 1.0), segs=20))
        parts.append(sphere("Iris", col, (ex, CY + 0.016, c - r * 0.86), r * 0.5, IRIS, scale=(1, 1, 0.45), segs=16))
        parts.append(sphere("Pupil", col, (ex, CY + 0.016, c - r * 1.0), r * 0.22, DARK, scale=(1, 1, 0.4), segs=10))
        # Eyelids: a thin skin arc over the top of each eye.
        parts.append(sphere("Lid", col, (ex, CY + 0.016 + r * 0.62, c - 0.0012), r * 1.05, SKIN, scale=(1.15, 0.45, 1.0), segs=16))
        # Brows follow the brow ridge.
        bp = sculpt(Vector((ex / RX, 0.04 / RY, -1.0)).normalized(), f)
        thick = 0.0042 if f["fem"] else 0.0068
        parts.append(box("Brow", col, (ex + sx * 0.003, CY + 0.039 + (0.003 if f["fem"] else 0), bp.z - 0.002), (0.032, thick, 0.006), BROW, bevel=0.002, rot=(0, sx * 0.25, sx * (0.16 if f["fem"] else 0.05))))
        if f["fem"]:
            parts.append(box("Lash", col, (ex + sx * 0.004, CY + 0.024, ez - 0.002), (0.026, 0.0025, 0.004), LASH, rot=(0.3, 0, sx * 0.14)))
            parts.append(box("Wing", col, (ex + sx * 0.017, CY + 0.026, ez + 0.002), (0.008, 0.002, 0.003), LASH, rot=(0, sx * 0.4, sx * 0.5)))
    return join(parts, name)


def shell_region(name, head_name, f, pred, lift, mat, col):
    """A decal shell: the head surface inside a region, lifted along its
    normal so it sits on the skin (face markings)."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=72, v_segments=54, radius=1.0)
    keep = set()
    for v in bm.verts:
        g = Vector((v.co.x, v.co.z, -v.co.y)).normalized()
        p = sculpt(g, f)
        v.co = G(p.x, p.y + CY, p.z)
        v.tag = pred(p)
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * lift
    dead = [fc for fc in bm.faces if not all(v.tag for v in fc.verts)]
    bmesh.ops.delete(bm, geom=dead, context="FACES_ONLY")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    smooth_edge(bm, 4)
    return mesh_object(name, bm, col, mat, smooth=True)


MARKS = {
    "Scar": lambda p: p.z < -0.04 and abs((p.x - 0.036) * 0.9 + (p.y - 0.016) * 0.43) < 0.0035 and abs(p.y - 0.016) < 0.045,
    "Paint": lambda p: p.z < -0.03 and -0.002 < p.y < 0.03 and abs(p.x) < 0.085,
    "Cyber": lambda p: p.z < -0.02 and ((abs(abs(p.x) - 0.06 - (p.y + 0.01) * 0.3) < 0.0022 and -0.05 < p.y < 0.0) or (abs(p.y + 0.002) < 0.0022 and 0.055 < abs(p.x) < 0.085)),
    "Freckles": lambda p: p.z < -0.05 and -0.025 < p.y < 0.008 and 0.012 < abs(p.x) < 0.07 and (math.sin(p.x * 900) * math.sin(p.y * 1100) > 0.82),
}


# ---------------------------------------------------------------- hair
def smooth_edge(bm, iters=6):
    """Relax the open boundary of a trimmed shell so the hairline is a clean
    curve instead of a staircase of whole faces."""
    for _ in range(iters):
        bnd = [v for v in bm.verts if v.is_boundary]
        new = {}
        for v in bnd:
            nb = [e.other_vert(v) for e in v.link_edges if e.is_boundary]
            if len(nb) == 2:
                new[v] = v.co * 0.4 + (nb[0].co + nb[1].co) * 0.3
        for v, co in new.items():
            v.co = co


def scalp(name, col, pred, thick, mat=HAIR):
    """A hair shell over the skull, inside pred (scalp coverage)."""
    f = FACES["M_Head_0"]
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=112, v_segments=80, radius=1.0)
    for v in bm.verts:
        g = Vector((v.co.x, v.co.z, -v.co.y)).normalized()
        p = Vector((g.x * RX, g.y * RY, g.z * RZ * (1.06 if g.z > 0 else 1.0)))
        v.tag = pred(p)
        v.co = G(p.x, p.y + CY, p.z)
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * thick
    dead = [fc for fc in bm.faces if not all(v.tag for v in fc.verts)]
    bmesh.ops.delete(bm, geom=dead, context="FACES_ONLY")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    smooth_edge(bm, 8)
    # Give the shell thickness so its edge reads as hair, not paper.
    ob = mesh_object(name, bm, col, mat, smooth=True)
    m = ob.modifiers.new("thick", "SOLIDIFY")
    m.thickness = thick * 0.8
    m.offset = -1
    return ob


def strand(name, col, pts, r0, r1, flat=0.55, mat=HAIR, ring=8, twist=0.0):
    """A tapered, flattened clump along points (Godot coords): one lock of hair."""
    pts = [Vector(p) for p in pts]
    # Catmull-Rom resample for a smooth curve.
    dense = []
    ext = [pts[0] * 2 - pts[1]] + pts + [pts[-1] * 2 - pts[-2]]
    for i in range(1, len(ext) - 2):
        p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
        for k in range(4):
            t = k / 4
            dense.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    dense.append(pts[-1])
    bm = bmesh.new()
    rings = []
    n = len(dense)
    for i, p in enumerate(dense):
        tan = (dense[min(i + 1, n - 1)] - dense[max(i - 1, 0)]).normalized()
        side = tan.cross(Vector((0, 0, 1)) if abs(tan.z) < 0.9 else Vector((1, 0, 0))).normalized()
        up = side.cross(tan).normalized()
        t = i / (n - 1)
        r = r0 + (r1 - r0) * t
        a0 = twist * t
        ring_v = []
        for k in range(ring):
            a = k / ring * math.tau + a0
            q = p + side * math.cos(a) * r + up * math.sin(a) * r * flat
            ring_v.append(bm.verts.new(G(q.x, q.y, q.z)))
        rings.append(ring_v)
    for i in range(n - 1):
        for k in range(ring):
            a, b = rings[i][k], rings[i][(k + 1) % ring]
            c, d = rings[i + 1][(k + 1) % ring], rings[i + 1][k]
            bm.faces.new((a, b, c, d))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    return mesh_object(name, bm, col, mat, smooth=True)


def on_skull(x, y, z, lift=0.008):
    """Point on the hair shell near direction (x, y, z) from the skull centre."""
    d = Vector((x / RX, y / RY, z / RZ)).normalized()
    p = Vector((d.x * RX, d.y * RY, d.z * RZ * (1.06 if d.z > 0 else 1.0)))
    return (p + p.normalized() * lift) + Vector((0, CY, 0))


def hairline(p, front=0.07, side=0.0, nape=-0.05):
    """Scalp coverage: above the forehead hairline, around the ears, down to the nape."""
    front -= 0.014  # a natural forehead, not receding
    if p.z < 0:
        # Arched at the temples, dropping to sideburns in front of the ears.
        ax = abs(p.x) / RX
        line = front + 0.012 * ax * ax - 0.09 * ss(0.78, 0.96, ax)
        return p.y > line
    return p.y > nape + side


def build_hair(col):
    H = {}
    base = lambda p: hairline(p, 0.072, 0.0, -0.06)
    # ---- Female ----
    # Long Layers: side part, face-framing layers to the jaw, volume at the back.
    p = [scalp("Shell", col, base, 0.009)]
    for k in range(9):
        a = -1.2 + k * 0.3
        sx = math.sin(a)
        top = on_skull(sx * 0.06, 0.1, -0.02 + math.cos(a) * 0.09)
        p.append(strand("L", col, [top, top + Vector((sx * 0.03, -0.06, 0.03)), top + Vector((sx * 0.045, -0.14, 0.04)), top + Vector((sx * 0.04, -0.19, 0.03))], 0.024, 0.006, 0.45))
    for sx in (-1, 1):
        p.append(strand("Frame", col, [on_skull(sx * 0.05, 0.1, -0.08), Vector((sx * 0.085, 0.13, -0.09)), Vector((sx * 0.095, 0.04, -0.07)), Vector((sx * 0.085, -0.01, -0.055))], 0.016, 0.004, 0.5))
    p.append(strand("Sweep", col, [on_skull(0.03, 0.11, -0.06), Vector((-0.02, 0.21, -0.105)), Vector((-0.075, 0.18, -0.095)), Vector((-0.1, 0.12, -0.07))], 0.026, 0.008, 0.4))
    H["H_Long"] = join(p, "H_Long")
    # Bob: a sleek chin-length bob with a blunt fringe.
    p = [scalp("Shell", col, base, 0.012)]
    for k in range(12):
        a = k / 12 * math.tau
        if math.cos(a) < -0.75:
            continue
        sx, sz = math.sin(a), math.cos(a)
        top = on_skull(sx * 0.07, 0.1, sz * 0.08, 0.012)
        bot = Vector((sx * 0.112, 0.03, sz * 0.1 + 0.01))
        p.append(strand("B", col, [top, (top + bot) * 0.5 + Vector((sx * 0.02, 0, sz * 0.01)), bot, bot + Vector((-sx * 0.012, -0.012, 0))], 0.03, 0.02, 0.5))
    p.append(box("Fringe", col, (0, 0.188, -0.106), (0.15, 0.04, 0.03), HAIR, bevel=0.012, rot=(-0.15, 0, 0)))
    H["H_Bob"] = join(p, "H_Bob")
    # High Ponytail with a wrapped tie and wisps at the temples.
    p = [scalp("Shell", col, base, 0.007), cylinder("Tie", col, (0, 0.225, 0.092), (0, 0.245, 0.11), 0.022, 0.022, DARK, verts=12)]
    p.append(strand("Tail", col, [(0, 0.24, 0.105), (0, 0.27, 0.16), (0, 0.2, 0.19), (0, 0.1, 0.17), (0.01, 0.02, 0.15)], 0.03, 0.006, 0.7, ring=10, twist=1.2))
    for sx in (-1, 1):
        p.append(strand("Wisp", col, [on_skull(sx * 0.07, 0.07, -0.06), Vector((sx * 0.085, 0.07, -0.07)), Vector((sx * 0.08, 0.02, -0.065))], 0.006, 0.002, 0.6))
    H["H_Ponytail"] = join(p, "H_Ponytail")
    # Twin Tails: two high tails that swing out and down past the ears.
    p = [scalp("Shell", col, base, 0.008)]
    for sx in (-1, 1):
        p.append(cylinder("Tie", col, (sx * 0.085, 0.2, 0.03), (sx * 0.1, 0.205, 0.035), 0.018, 0.018, DARK, verts=10))
        for k, (dx, dz) in enumerate(((0, 0), (0.008, 0.012), (-0.006, -0.01))):
            p.append(strand("Tail", col, [(sx * 0.1, 0.2, 0.035), (sx * (0.128 + dx), 0.17, 0.05 + dz), (sx * (0.14 + dx), 0.09, 0.06 + dz), (sx * (0.133 + dx), 0.01, 0.05 + dz), (sx * (0.12 + dx), -0.025, 0.04 + dz)], 0.017, 0.004, 0.7, ring=10, twist=0.8))
    for k in range(6):
        x = -0.05 + k * 0.02
        p.append(strand("Bangs", col, [on_skull(x, 0.1, -0.045, 0.01), on_skull(x * 1.05, 0.06, -0.1, 0.014), Vector((x * 1.05, 0.155 - abs(x) * 0.3, -0.112 - (0.05 - abs(x)) * 0.05))], 0.015, 0.004, 0.4))
    H["H_TwinTails"] = join(p, "H_TwinTails")
    # Pixie: short, textured, swept to one side.
    p = [scalp("Shell", col, lambda q: hairline(q, 0.075, 0.03, -0.02), 0.008)]
    for k in range(10):
        a = -1.3 + k * 0.29
        top = on_skull(math.sin(a) * 0.05, 0.12, math.cos(a) * 0.05 - 0.01, 0.01)
        p.append(strand("P", col, [top, top + Vector((-0.03, 0.02, -0.015)), top + Vector((-0.06, 0.0, -0.02))], 0.016, 0.003, 0.4))
    H["H_Pixie"] = join(p, "H_Pixie")
    # Space Buns: two buns high on the crown, short loose strands.
    p = [scalp("Shell", col, base, 0.007)]
    for sx in (-1, 1):
        p.append(sphere("Bun", col, (sx * 0.06, 0.22, 0.03), 0.038, HAIR, scale=(1, 0.9, 1), segs=16))
        p.append(strand("Loose", col, [on_skull(sx * 0.07, 0.06, -0.07), Vector((sx * 0.088, 0.04, -0.07)), Vector((sx * 0.085, -0.01, -0.06))], 0.007, 0.002, 0.6))
    H["H_Buns"] = join(p, "H_Buns")
    # Braided Crown: a braid wrapped around the head like a circlet.
    p = [scalp("Shell", col, base, 0.007)]
    for k in range(18):
        a = k / 18 * math.tau
        c = on_skull(math.sin(a) * 0.09, 0.07 + 0.02 * math.cos(a), math.cos(a) * 0.1, 0.012)
        p.append(sphere("Plait", col, tuple(c), 0.016, HAIR, scale=(1.2, 0.8, 1.0), segs=10))
    H["H_Crown"] = join(p, "H_Crown")
    # ---- Male ----
    # Textured Crop.
    p = [scalp("Shell", col, lambda q: hairline(q, 0.078, 0.02, -0.04), 0.008)]
    for k in range(8):
        a = -1.0 + k * 0.28
        top = on_skull(math.sin(a) * 0.04, 0.12, -0.04 + math.cos(a) * 0.04, 0.01)
        p.append(strand("C", col, [top, top + Vector((0, 0.012, -0.02)), top + Vector((0, 0.005, -0.035))], 0.014, 0.003, 0.45))
    H["H_Crop"] = join(p, "H_Crop")
    # Undercut: long swept top, skin-faded sides.
    p = [scalp("Fade", col, lambda q: hairline(q, 0.078, 0.0, -0.05), 0.002, DARK), scalp("Top", col, lambda q: q.y > 0.075 and abs(q.x) < 0.07, 0.014)]
    for k in range(7):
        x = -0.045 + k * 0.015
        p.append(strand("U", col, [on_skull(x, 0.11, -0.06, 0.012), Vector((x * 1.1, 0.232, -0.04)), Vector((x * 1.2 + 0.02, 0.228, 0.03)), Vector((x * 1.1 + 0.03, 0.2, 0.08))], 0.02, 0.008, 0.3))
    H["H_Undercut"] = join(p, "H_Undercut")
    # Man Bun: hair pulled back into a knot.
    p = [scalp("Shell", col, base, 0.009), sphere("Bun", col, (0, 0.2, 0.11), 0.034, HAIR, scale=(1, 0.85, 1), segs=16)]
    for k in range(6):
        x = -0.04 + k * 0.016
        p.append(strand("Back", col, [on_skull(x, 0.1, -0.07, 0.011), on_skull(x * 0.8, 0.13, 0.03, 0.013), Vector((x * 0.3, 0.2, 0.1))], 0.016, 0.008, 0.4))
    H["H_ManBun"] = join(p, "H_ManBun")
    # Spiked: sharp spikes sticking up and back.
    p = [scalp("Shell", col, lambda q: hairline(q, 0.078, 0.02, -0.04), 0.008)]
    for k in range(11):
        a = k / 11 * math.tau
        r = 0.035 if k % 2 else 0.06
        base_p = on_skull(math.sin(a) * r, 0.12, math.cos(a) * r, 0.006)
        tip = base_p + Vector((math.sin(a) * 0.02, 0.06 - r * 0.3, math.cos(a) * 0.02 + 0.015))
        p.append(cone("Spike", col, tuple(base_p), tuple(tip), 0.022, HAIR, verts=8))
    H["H_Spiked"] = join(p, "H_Spiked")
    # Slick Back: combed straight back with shine.
    p = [scalp("Shell", col, lambda q: hairline(q, 0.08, 0.0, -0.05), 0.013)]
    for k in range(7):
        x = -0.054 + k * 0.018
        p.append(strand("S", col, [on_skull(x, 0.1, -0.07, 0.014), on_skull(x, 0.13, 0.0, 0.018), on_skull(x, 0.06, 0.1, 0.014)], 0.014, 0.01, 0.4))
    H["H_Slick"] = join(p, "H_Slick")
    # Mohawk.
    p = [scalp("Fade", col, lambda q: hairline(q, 0.078, 0.0, -0.05), 0.002, DARK)]
    for k in range(7):
        z = -0.09 + k * 0.033
        b = on_skull(0, 0.12, z, 0.004)
        h = 0.075 - abs(k - 3) * 0.01
        p.append(strand("M", col, [b, b + Vector((0, h * 0.6, 0.012)), b + Vector((0, h, 0.03))], 0.024, 0.003, 0.25))
    H["H_Mohawk"] = join(p, "H_Mohawk")
    # Shoulder-length hair behind the ears (male "Long").
    p = [scalp("Shell", col, base, 0.01)]
    for k in range(9):
        a = -1.25 + k * 0.31
        sx, sz = math.sin(a), math.cos(a)
        top = on_skull(sx * 0.06, 0.1, 0.02 + sz * 0.06, 0.012)
        p.append(strand("L", col, [top, top + Vector((sx * 0.035, -0.06, 0.02)), top + Vector((sx * 0.04, -0.13, 0.025)), top + Vector((sx * 0.035, -0.16, 0.02))], 0.022, 0.008, 0.45))
    H["H_LongM"] = join(p, "H_LongM")
    # ---- v2.2 styles ----
    # Long Waves (female): long hair in loose S-waves past the shoulders.
    p = [scalp("Shell", col, base, 0.01)]
    for k in range(11):
        a = -1.35 + k * 0.27
        sx, sz = math.sin(a), math.cos(a)
        top = on_skull(sx * 0.065, 0.1, -0.01 + sz * 0.08, 0.012)
        pts = [top]
        for j in range(1, 6):
            w = 0.012 * math.sin(j * 1.6 + k)
            pts.append(top + Vector((sx * (0.03 + 0.006 * j) + w, -0.05 * j, 0.015 + 0.004 * j)))
        p.append(strand("W", col, pts, 0.022, 0.006, 0.5, twist=0.4))
    H["H_Waves"] = join(p, "H_Waves")
    # Side Braid (female): hair gathered over one shoulder in a thick plait.
    p = [scalp("Shell", col, base, 0.009)]
    for k in range(10):
        c = Vector((0.07 + 0.012 * k, 0.04 - 0.034 * k, -0.02 - 0.006 * k))
        p.append(sphere("Plait", col, tuple(c), 0.024 - 0.0012 * k, HAIR, scale=(1.0, 1.25, 0.9), segs=10))
    p.append(cylinder("Tie", col, (0.19, -0.3, -0.08), (0.195, -0.315, -0.082), 0.012, 0.012, DARK, verts=10))
    p.append(strand("Sweep", col, [on_skull(-0.04, 0.11, -0.06), Vector((0.03, 0.2, -0.1)), Vector((0.08, 0.14, -0.08)), Vector((0.09, 0.06, -0.04))], 0.024, 0.01, 0.4))
    H["H_SideBraid"] = join(p, "H_SideBraid")
    # Buzz Fade (male): a very short, even buzz with a hard line-up.
    p = [scalp("Buzz", col, lambda q: hairline(q, 0.08, 0.02, -0.04), 0.004)]
    H["H_Buzz"] = join(p, "H_Buzz")
    # Curls (male or female): a crown of tight curls, short at the sides.
    p = [scalp("Shell", col, lambda q: hairline(q, 0.076, 0.02, -0.04), 0.01)]
    for k in range(34):
        a = k * 2.399 # golden angle: an even spread over the crown
        r = 0.085 * math.sqrt((k + 0.5) / 34)
        c = on_skull(math.cos(a) * r, 0.13, math.sin(a) * r, 0.018)
        p.append(sphere("Curl", col, tuple(c), 0.019, HAIR, scale=(1.0, 0.8, 1.0), segs=8))
    H["H_Curls"] = join(p, "H_Curls")
    # ---- Facial hair (male) ----
    def jaw_pred(lo, hi, wide=1.0):
        return lambda q: q.y < hi and q.y > lo and (q.z < 0.03) and not (abs(q.x) < 0.026 and -0.07 < q.y < -0.048 and q.z < -0.07)
    f = FACES["M_Head_0"]
    for hn in ("M_Head_0", "M_Head_1", "M_Head_2"):
        fv = FACES[hn]
        shell_region(hn + "_Beard", hn, fv, lambda q: q.y < -0.01 and q.z < 0.035 and abs(q.x) > 0.0 and not (abs(q.x) < 0.024 and -0.069 < q.y < -0.05), 0.007, HAIR, col)
        shell_region(hn + "_Goatee", hn, fv, lambda q: q.z < -0.05 and abs(q.x) < 0.03 and -0.11 < q.y < -0.042 and not (abs(q.x) < 0.024 and -0.069 < q.y < -0.05), 0.005, HAIR, col)
        shell_region(hn + "_Stubble", hn, fv, lambda q: q.y < -0.015 and q.z < 0.035 and not (abs(q.x) < 0.024 and -0.069 < q.y < -0.05), 0.0012, DARK, col)
        # Boxed beard: a short, squared-off full beard with a crisp cheek line.
        shell_region(hn + "_Boxed", hn, fv, lambda q: q.y < -0.025 and q.z < 0.02 and not (abs(q.x) < 0.024 and -0.069 < q.y < -0.05), 0.0045, HAIR, col)
        # Chin strap: a narrow band along the jawline only.
        shell_region(hn + "_Strap", hn, fv, lambda q: q.y < -0.03 and q.z < 0.03 and (q.y < -0.085 or abs(q.x) > 0.055), 0.004, HAIR, col)
        # Long beard: the full beard plus a heavy fall below the chin.
        lb = shell_region(hn + "_LongBeard", hn, fv, lambda q: q.y < -0.01 and q.z < 0.035 and not (abs(q.x) < 0.024 and -0.069 < q.y < -0.05), 0.009, HAIR, col)
        fall = sphere("Fall", col, (0, -0.15, -0.075), 1.0, HAIR, scale=(0.055, 0.07, 0.04), segs=14)
        join([lb, fall] if lb else [fall], hn + "_LongBeard")
    return H


col = fresh_collection("Heads")
for name, f in FACES.items():
    build_head(name, col, f)
    for mk, pred in MARKS.items():
        mat = MARK
        shell_region("%s_Mark_%s" % (name, mk), name, f, pred, 0.0009, mat, col)
build_hair(col)
for ob in list(col.objects):
    if ob.modifiers:
        bpy.context.view_layer.objects.active = ob
        for m in list(ob.modifiers):
            bpy.ops.object.modifier_apply(modifier=m.name)
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "heads.glb")
names = sorted(o.name for o in col.objects)
for i, ob in enumerate(o for o in col.objects):
    ob.location = ((i % 10) * 0.35 - 1.6, 80.0 + (i // 10) * 0.4, 1.2)
print("heads done", len(names))
