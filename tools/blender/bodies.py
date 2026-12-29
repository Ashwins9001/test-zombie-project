"""Sculpted body shells for the procedural rig -> assets/models/body_kit.glb

humanoid.gd used to build torsos, pelvises and legs out of lathed tubes and
the feet out of boxes. These parts replace them (zombies get the whole set,
survivors get the boots). Same rules as characters.py: every part is modelled
in its JOINT'S LOCAL SPACE in Godot coordinates (x right, y up, -z forward),
origin on the pivot:

  Z_Torso_0/1/2  spine pivot   (hips + 0.08)  chest from y 0 to 0.68
  Z_Pelvis_0     hips pivot    (0.95 above the feet)  y -0.17 .. 0.1
  Z_Thigh_0      hip pivot     (hips + (+-0.1, -0.03, 0))  y 0.04 .. -0.45
  Z_Shin_0/1     knee pivot    (hip - 0.45)  y 0 .. -0.4 (trouser leg + calf)
  Boot_0         knee pivot    the foot, sole at y -0.49, toe towards -z

Materials are swapped in game by name: "Skin", "Shirt", "Pants", "Shoes" take
each body's own colours (so variety stays); "Gore", "Bone", "Dark" are kept.
Godot's zombie materials are triplanar, so no UVs are needed.

Run in Blender (live via MCP or: blender --background --python bodies.py).
"""
import bpy, bmesh, math, os, random
from mathutils import Vector, noise
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

SKIN = material("Skin", (0.42, 0.45, 0.38), 0.6)
SHIRT = material("Shirt", (0.25, 0.27, 0.22), 0.9)
PANTS = material("Pants", (0.15, 0.16, 0.2), 0.9)
SHOES = material("Shoes", (0.07, 0.06, 0.05), 0.8)
GORE = material("Gore", (0.22, 0.02, 0.02), 0.3)
BONE = material("Bone", (0.7, 0.64, 0.5), 0.55)
DARK = material("Dark", (0.05, 0.045, 0.04), 0.6, 0.3)


def superring(a, b, t, p):
    c, s = math.cos(t), math.sin(t)
    return a * math.copysign(abs(c) ** (2.0 / p), c), b * math.copysign(abs(s) ** (2.0 / p), s)


def body_shell(name, col, profile, mats, ring=36, power=2.3, shape=None, paint=None,
               close_bottom=True, close_top=True, steps=3):
    """A smooth shell around the y axis. profile: [(y, half_width, half_depth[, z_offset])]
    (bottom to top), resampled `steps` times between keys with Catmull-Rom so
    the silhouette is soft. shape(p, t, u) -> displaced Godot point (t = angle,
    u = 0..1 up the profile). paint(face_centre_godot, normal) -> material index."""
    # Resample the profile smoothly.
    keys = [list(k) + [0.0] * (4 - len(k)) for k in profile]
    rows = []
    for i in range(len(keys) - 1):
        p0, p1, p2, p3 = keys[max(i - 1, 0)], keys[i], keys[i + 1], keys[min(i + 2, len(keys) - 1)]
        for s in range(steps):
            f = s / steps
            row = []
            for j in range(4):
                a0, a1, a2, a3 = p0[j], p1[j], p2[j], p3[j]
                row.append(0.5 * ((2 * a1) + (-a0 + a2) * f + (2 * a0 - 5 * a1 + 4 * a2 - a3) * f * f + (-a0 + 3 * a1 - 3 * a2 + a3) * f ** 3))
            rows.append(row)
    rows.append(keys[-1])
    y0, y1 = rows[0][0], rows[-1][0]
    bm = bmesh.new()
    rings = []
    for row in rows:
        y, hw, hd, zo = row
        u = (y - y0) / max(y1 - y0, 1e-5)
        vs = []
        for k in range(ring):
            t = math.tau * k / ring
            x, z = superring(hw, hd, t, power)
            p = Vector((x, y, z + zo))
            if shape:
                p = shape(p, t, u)
            vs.append(bm.verts.new(G(p.x, p.y, p.z)))
        rings.append(vs)
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(ring):
            bm.faces.new((r0[k], r0[(k + 1) % ring], r1[(k + 1) % ring], r1[k]))
    for close, rr, top in ((close_bottom, rings[0], False), (close_top, rings[-1], True)):
        if close:
            c = sum((v.co for v in rr), Vector()) / len(rr)
            cv = bm.verts.new(c)
            for k in range(ring):
                f = (rr[k], rr[(k + 1) % ring], cv) if top else (rr[(k + 1) % ring], rr[k], cv)
                bm.faces.new(f)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = mesh_object(name, bm, col, None, smooth=True)
    for m in mats:
        ob.data.materials.append(m)
    if paint:
        for poly in ob.data.polygons:
            c = poly.center
            n = poly.normal
            poly.material_index = paint(Vector((c.x, c.z, -c.y)), Vector((n.x, n.z, -n.y)))
    return ob


def strip(name, col, top, length, width, mat, sway, seed):
    """A hanging cloth tatter: a narrow ribbon from `top` down, curling out."""
    r = random.Random(seed)
    bm = bmesh.new()
    prev = None
    segs = 5
    out = Vector((top.x, 0, top.z)).normalized()
    for i in range(segs + 1):
        f = i / segs
        c = top + Vector((0, -length * f, 0)) + out * (0.012 * f * f + 0.004) + Vector((sway * f * f, 0, 0))
        w = width * (1.0 - 0.7 * f) * (0.8 + 0.4 * r.random())
        side = Vector((-out.z, 0, out.x))
        a = bm.verts.new(G(*(c - side * w)))
        b = bm.verts.new(G(*(c + side * w)))
        if prev:
            bm.faces.new((prev[0], prev[1], b, a))
        prev = (a, b)
    ob = mesh_object(name, bm, col, mat, smooth=True)
    sol = ob.modifiers.new("Solid", "SOLIDIFY")
    sol.thickness = 0.004
    return ob


# ---------------------------------------------------------------- torsos
def build_torso(col, v):
    r = random.Random(500 + v)
    bx = 1.0
    # (y, half width, half depth, z offset): hips seam -> waist -> ribcage -> chest -> shoulders -> collar
    prof = [(0.0, 0.165, 0.115), (0.08, 0.168, 0.113), (0.18, 0.185, 0.12), (0.3, 0.215, 0.132),
            (0.42, 0.24, 0.14, -0.005), (0.5, 0.245, 0.135), (0.56, 0.225, 0.12), (0.61, 0.16, 0.09),
            (0.65, 0.085, 0.066), (0.68, 0.062, 0.057)]
    # Where the shirt is torn open (Godot point on the chest), per variant.
    tears = [[(0.09, 0.32, 0.08)], [(-0.1, 0.22, 0.09), (0.12, 0.45, 0.06)], [(0.0, 0.3, 0.12)]][v]
    seed = 17 + v * 31

    def shape(p, t, u):
        q = p.copy()
        front = max(0.0, -math.sin(t)) # 1 at the chest (-z), 0 at the back
        back = max(0.0, math.sin(t))
        y = p.y
        # Pecs: two soft mounds on the chest.
        for sx in (-1, 1):
            d = math.hypot((p.x - sx * 0.085) / 0.1, (y - 0.44) / 0.07)
            if d < 1.0 and front > 0.3:
                q.z -= 0.02 * (1 - d * d) * front
        # Shoulder blades and a groove down the spine.
        for sx in (-1, 1):
            d = math.hypot((p.x - sx * 0.1) / 0.09, (y - 0.46) / 0.09)
            if d < 1.0:
                q.z += 0.015 * (1 - d * d) * back
        if back > 0.9:
            q.z -= 0.008 * back
        # Trapezius slope into the neck.
        if y > 0.56:
            q.y += 0.02 * (1 - abs(p.x) / 0.25) * min(1.0, (y - 0.56) / 0.06)
        # Hunched: the upper chest leans forward a touch.
        q.z -= 0.03 * max(0.0, y - 0.3)
        # Cloth wrinkles: diagonal folds + noise, stronger low on the shirt.
        if y < 0.58:
            fold = math.sin(t * 7 + y * 30 + v) * 0.004 + noise.noise(Vector((p.x * 18, y * 18, p.z * 18 + seed))) * 0.006
            n = Vector((p.x, 0, p.z)).normalized()
            q += n * fold * (1.3 - u)
        # Torn holes: the skin underneath sits a little deeper.
        for c in tears:
            if math.hypot(p.x - c[0], y - c[1]) < c[2] and front > 0.2:
                q += Vector((-p.x, 0, -p.z)).normalized() * 0.008
        # Ragged hem: the bottom ring hangs unevenly.
        if u < 0.04:
            q.y -= 0.03 * (0.5 + 0.5 * noise.noise(Vector((t * 3, seed, 0))))
        return q

    def paint(c, n):
        front = -n.z
        for (tx, ty, tr) in tears:
            d = math.hypot(c.x - tx, c.y - ty) + noise.noise(Vector((c.x * 40, c.y * 40, seed))) * tr * 0.35
            if d < tr * 0.3 and front > 0.3:
                return 2 # raw wound in the middle of the tear
            if d < tr and front > 0.15:
                return 1 # skin through the torn shirt
        if c.y > 0.62:
            return 1 # neck line
        return 0

    torso = body_shell("Torso", col, prof, [SHIRT, SKIN, GORE], ring=56, power=2.25, shape=shape, paint=paint, steps=5)
    parts = [torso]
    # Tatters hanging off the hem and a ripped flap on the chest.
    for k in range(5 + v):
        a = r.uniform(0, math.tau)
        x, z = superring(0.168, 0.115, a, 2.25)
        parts.append(strip("Tatter", col, Vector((x * 1.02, 0.02, z * 1.02)), r.uniform(0.06, 0.14), r.uniform(0.012, 0.022), SHIRT, r.uniform(-0.02, 0.02), seed + k))
    tx, ty, tr = tears[0]
    parts.append(strip("Flap", col, Vector((tx, ty + tr * 0.9, -0.15)), tr * 1.3, tr * 0.5, SHIRT, 0.01, seed + 99))
    # Exposed ribs in the wound.
    if v != 1:
        for i in range(3):
            y = ty - 0.03 + i * 0.03
            parts.append(cylinder("Rib", col, (tx - 0.04, y, -0.15), (tx + 0.04, y - 0.01, -0.152), 0.006, 0.006, BONE, verts=6))
    # Collar / neckline seam.
    parts.append(body_shell("Collar", col, [(0.585, 0.15, 0.1), (0.6, 0.15, 0.1)], [SHIRT], ring=24, close_bottom=False, close_top=False, steps=1))
    t = join(parts, "Z_Torso_%d" % v)
    return t


# ---------------------------------------------------------------- pelvis
def build_pelvis(col):
    prof = [(-0.17, 0.12, 0.1), (-0.12, 0.155, 0.118), (-0.06, 0.168, 0.12), (0.0, 0.17, 0.12), (0.06, 0.167, 0.117), (0.1, 0.166, 0.116)]

    def shape(p, t, u):
        q = p.copy()
        back = max(0.0, math.sin(t))
        # Seat and a crotch crease.
        q.z += 0.012 * back * math.sin(math.pi * min(1.0, u * 1.4))
        if u < 0.25 and abs(p.x) < 0.04:
            q.y += 0.015 * (1 - abs(p.x) / 0.04)
        q += Vector((p.x, 0, p.z)).normalized() * noise.noise(Vector((p.x * 20, p.y * 20, p.z * 20))) * 0.004
        return q

    pel = body_shell("Pelvis", col, prof, [PANTS], ring=36, shape=shape, steps=3)
    parts = [pel]
    # Belt with a buckle and loops.
    parts.append(body_shell("Belt", col, [(0.05, 0.172, 0.122), (0.09, 0.171, 0.121)], [DARK], ring=36, close_bottom=False, close_top=False, steps=1))
    parts.append(box("Buckle", col, (0, 0.07, -0.125), (0.05, 0.04, 0.01), BONE, bevel=0.003))
    for sx in (-1, 1):
        parts.append(box("Pocket", col, (sx * 0.12, -0.02, -0.085), (0.06, 0.07, 0.01), PANTS, rot=(0, sx * 0.6, 0)))
    return join(parts, "Z_Pelvis_0")


# ---------------------------------------------------------------- legs
def build_thigh(col):
    prof = [(0.05, 0.08, 0.08), (0.0, 0.088, 0.09), (-0.08, 0.092, 0.095), (-0.25, 0.08, 0.082), (-0.4, 0.064, 0.066), (-0.47, 0.058, 0.06)]

    def shape(p, t, u):
        q = p.copy()
        n = Vector((p.x, 0, p.z)).normalized()
        # Loose trouser folds that bunch up above the knee.
        bunch = max(0.0, 1.0 - abs(p.y + 0.38) / 0.1)
        q += n * (math.sin(t * 5 + p.y * 40) * 0.003 * (1 + bunch * 2) + noise.noise(Vector((p.x * 25, p.y * 25, p.z * 25))) * 0.004)
        # Quad muscle at the front.
        q.z -= 0.008 * max(0.0, -math.sin(t)) * math.sin(math.pi * min(1.0, max(0.0, (0.0 - p.y) / 0.4)))
        return q

    th = body_shell("Thigh", col, prof, [PANTS], ring=24, shape=shape, steps=3)
    parts = [th]
    # Side cargo pocket.
    parts.append(box("Cargo", col, (0.085, -0.2, 0.0), (0.02, 0.1, 0.08), PANTS, bevel=0.004))
    return join(parts, "Z_Thigh_0")


def build_shin(col, v):
    """Trouser leg down to a ragged cuff (variant 1 is torn off at mid-calf,
    showing the leg), then the calf into the boot top."""
    cut = -0.42 if v == 0 else -0.2
    prof = [(0.03, 0.06, 0.062), (0.0, 0.062, 0.066), (-0.1, 0.064, 0.072, 0.004), (-0.22, 0.056, 0.06), (-0.34, 0.048, 0.05), (-0.42, 0.045, 0.047)]
    seed = 40 + v

    def shape(p, t, u):
        q = p.copy()
        n = Vector((p.x, 0, p.z)).normalized()
        if p.y > cut:
            q += n * (0.004 + noise.noise(Vector((p.x * 25, p.y * 25, p.z * 25 + seed))) * 0.004) # cloth sits off the leg
            if p.y < cut + 0.03:
                q.y -= 0.025 * (0.5 + 0.5 * noise.noise(Vector((t * 4, seed, 1)))) # frayed edge
        else:
            q -= n * 0.004 # bare calf, thinner
            q.z += 0.008 * max(0.0, math.sin(t)) * math.sin(math.pi * min(1.0, max(0.0, (-p.y - 0.05) / 0.3))) # calf muscle
        return q

    def paint(c, n):
        if c.y > cut - 0.005:
            return 0
        return 1

    sh = body_shell("Shin", col, prof, [PANTS, SKIN, GORE], ring=24, shape=shape, paint=paint, steps=3)
    return join([sh], "Z_Shin_%d" % v)


def build_boot(col):
    # Upper: lofted along z, heel (z 0.08) to toe (z -0.19). Sections are
    # (z, half_width, y_bottom, y_top). The shaft rises at the back.
    up = loft("Upper", col, [
        (0.085, 0.045, -0.475, -0.33), (0.06, 0.052, -0.48, -0.32), (0.0, 0.055, -0.48, -0.36),
        (-0.06, 0.056, -0.48, -0.415), (-0.12, 0.055, -0.48, -0.43), (-0.17, 0.048, -0.48, -0.445), (-0.195, 0.032, -0.475, -0.455)],
        SHOES, ring=24, power=2.6)
    sole = loft("Sole", col, [
        (0.09, 0.05, -0.495, -0.475), (0.0, 0.06, -0.495, -0.475), (-0.13, 0.06, -0.495, -0.475), (-0.2, 0.04, -0.493, -0.473)],
        DARK, ring=16, power=4.0)
    shaft = cylinder("Shaft", col, (0, -0.42, 0.01), (0, -0.33, 0.02), 0.05, 0.048, SHOES, verts=20)
    cuff = cylinder("Cuff", col, (0, -0.345, 0.02), (0, -0.325, 0.02), 0.052, 0.052, DARK, verts=20)
    parts = [up, sole, shaft, cuff]
    for i in range(4): # laces
        y = -0.43 + i * 0.022
        parts.append(box("Lace", col, (0, y + 0.01, -0.05 + i * 0.022), (0.05, 0.006, 0.008), DARK))
    parts.append(box("ToeCap", col, (0, -0.462, -0.175), (0.07, 0.03, 0.03), DARK, bevel=0.008))
    b = join(parts, "Boot_0")
    smooth_by_angle(b, 40)
    return b


col = fresh_collection("BodyKit")
for v in range(3):
    build_torso(col, v)
build_pelvis(col)
build_thigh(col)
for v in range(2):
    build_shin(col, v)
build_boot(col)
for ob in col.objects:
    if not ob.hide_render and ob.name.startswith(("Z_", "Boot")):
        smooth_by_angle(ob, 60) if not ob.name.startswith("Boot") else None
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(col, "body_kit.glb")
for i, ob in enumerate(o for o in col.objects if not o.hide_render):
    ob.location = (i * 0.6 - 2.0, 60.0, 1.0)
print("bodies done", [o.name for o in col.objects])
