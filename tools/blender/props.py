"""World props -> assets/models/{palms,rocks,bloom,lifeguard}.glb (wrecks: wrecks.py)

Each file holds a few variants as top-level objects named <Kind>_<n>, origin
on the ground at the base, facing -Z in Godot. level_builder.gd / props.gd
pick a variant by name and add simple box/cylinder collision themselves.
All of it is generated here (no downloaded meshes), so it's free to use.
"""
import bpy, bmesh, math, os, random
from mathutils import Vector, Matrix, noise
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

rnd = random.Random(7)


def displace(ob, strength, size, seed=0):
    tex = bpy.data.textures.new(ob.name + "_n", "CLOUDS")
    tex.noise_scale = size
    tex.noise_depth = 3
    mod = ob.modifiers.new("Disp", "DISPLACE")
    mod.texture = tex
    mod.strength = strength
    mod.texture_coords = "LOCAL"


# ---------------------------------------------------------------- palms
def build_palms():
    col = fresh_collection("Palms")
    bark = material("PalmBark", (0.36, 0.29, 0.2), 0.9)
    leaf = material("PalmLeaf", (0.16, 0.3, 0.1), 0.75)
    dead = material("PalmDead", (0.45, 0.36, 0.2), 0.9)
    for v, (height, lean) in enumerate(((8.5, 0.12), (11.5, 0.2), (6.5, 0.06))):
        bm = bmesh.new()
        rings = []
        segs = 14
        for i in range(segs + 1):
            t = i / segs
            # Trunk curves with lean (a gentle quadratic bow) and has ring bulges.
            x = lean * height * t * t
            y = height * t
            r = (0.26 - 0.1 * t) * (1.0 + 0.08 * math.sin(i * 2.6))
            ring = []
            for k in range(10):
                a = math.tau * k / 10
                ring.append(bm.verts.new(G(x + math.cos(a) * r, y, math.sin(a) * r)))
            rings.append(ring)
        for a, b in zip(rings, rings[1:]):
            for k in range(10):
                bm.faces.new((a[k], a[(k + 1) % 10], b[(k + 1) % 10], b[k]))
        trunk = mesh_object("Trunk", bm, col, bark, smooth=True)
        top = Vector((lean * height, height, 0))
        parts = [trunk]
        # Fronds: a rib arcing out and drooping, leaflets in pairs along it.
        n = 11
        for f in range(n):
            yaw = math.tau * f / n + rnd.uniform(-0.15, 0.15)
            droop = rnd.uniform(0.6, 1.1)
            length = rnd.uniform(3.0, 4.2) * (height / 9.0) ** 0.4
            fbm = bmesh.new()
            pts = []
            steps = 9
            for i in range(steps + 1):
                t = i / steps
                d = length * t
                h = 0.9 * t - droop * t * t * 1.6
                pts.append(Vector((math.cos(yaw) * d, h, math.sin(yaw) * d)))
            side = Vector((-math.sin(yaw), 0, math.cos(yaw)))
            for i in range(steps):
                t = i / steps
                w = 0.55 * math.sin(math.pi * min(1.0, t + 0.15)) # widest in the middle
                p0, p1 = pts[i], pts[i + 1]
                for sgn in (-1, 1):
                    tip = p0.lerp(p1, 0.5) + side * sgn * w + Vector((0, -0.25 * w, 0))
                    fbm.faces.new([fbm.verts.new(G(*(top + p0))), fbm.verts.new(G(*(top + p1))), fbm.verts.new(G(*(top + tip)))])
            fr = mesh_object("Frond", fbm, col, leaf if f % 5 else dead)
            sol = fr.modifiers.new("Solid", "SOLIDIFY")
            sol.thickness = 0.02
            parts.append(fr)
        # Coconut cluster.
        for k in range(4):
            a = k * math.tau / 4
            parts.append(sphere("Nut", col, (top.x + math.cos(a) * 0.22, top.y - 0.25, math.sin(a) * 0.22), 0.13, bark, segs=8))
        join(parts, "Palm_%d" % v)
    return col


# ---------------------------------------------------------------- rocks
def build_rocks():
    col = fresh_collection("Rocks")
    stone = material("Sandstone", (0.62, 0.42, 0.28), 0.9)
    dark = material("RockDark", (0.35, 0.27, 0.22), 0.95)
    for v, (sx, sy, sz, m) in enumerate(((2.2, 1.4, 1.8, stone), (3.6, 2.4, 2.6, stone), (1.2, 0.8, 1.0, dark), (5.0, 4.5, 4.0, stone))):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
        for vert in bm.verts:
            p = vert.co
            # Layered noise lumps, then flatten the base into the ground.
            n = noise.fractal(p * 1.3 + Vector((v * 3.1, 0, 0)), 0.6, 2.0, 4)
            p *= 1.0 + 0.35 * n
            # Sandstone ledges: quantise height a little.
            p.z = math.floor(p.z * 4.0) / 4.0 * 0.4 + p.z * 0.6
            vert.co = Vector((p.x * sx * 0.5, p.y * sz * 0.5, max(p.z, -0.15) * sy * 0.5 + sy * 0.075 - 0.1)) # flat base sunk 10 cm into the ground
        ob = mesh_object("Rock_%d" % v, bm, col, m)
        smooth_by_angle(ob, 40)
    return col


# ---------------------------------------------------------------- wrecked cars
def build_wrecks():
    col = fresh_collection("Wrecks")
    burnt = material("Burnt", (0.06, 0.05, 0.045), 0.95, 0.3)
    rust = material("RustPaint", (0.38, 0.18, 0.1), 0.85, 0.4)
    teal = material("FadedTeal", (0.2, 0.36, 0.36), 0.7, 0.3)
    glass = material("BrokenGlass", (0.05, 0.07, 0.08), 0.2, 0.0)
    tire = material("TireW", (0.03, 0.03, 0.03), 0.9)
    metal = material("BareMetal", (0.3, 0.29, 0.28), 0.5, 0.8)
    for v, (paint, kind) in enumerate(((burnt, "sedan"), (rust, "pickup"), (teal, "sedan"))):
        parts = []
        L, W = (4.5, 1.85) if kind == "sedan" else (5.2, 2.0)
        body = loft("Body", col, [
            (-L / 2, W / 2 - 0.1, 0.35, 0.8),
            (-L / 2 + 0.3, W / 2, 0.3, 0.95),
            (L / 2 - 0.3, W / 2, 0.3, 0.95),
            (L / 2, W / 2 - 0.1, 0.35, 0.85),
        ], paint, ring=16, power=4.0)
        parts.append(body)
        if kind == "sedan":
            cab = loft("Cabin", col, [
                (-0.9, W / 2 - 0.1, 0.9, 0.95), (-0.45, W / 2 - 0.15, 0.9, 1.45),
                (0.75, W / 2 - 0.15, 0.9, 1.45), (1.35, W / 2 - 0.1, 0.9, 0.95)], paint, ring=12, power=5.0)
            parts.append(cab)
            parts.append(box("Glass", col, (0, 1.2, 0.15), (W - 0.32, 0.36, 1.5), glass))
        else:
            cab = loft("Cabin", col, [
                (-1.6, W / 2 - 0.1, 0.9, 0.95), (-1.3, W / 2 - 0.15, 0.9, 1.6),
                (-0.1, W / 2 - 0.15, 0.9, 1.6), (0.1, W / 2 - 0.1, 0.9, 1.0)], paint, ring=12, power=5.0)
            parts.append(cab)
            parts.append(box("Glass", col, (0, 1.3, -0.75), (W - 0.32, 0.4, 1.0), glass))
            parts.append(box("BedFloor", col, (0, 0.85, 1.4), (W - 0.2, 0.06, 2.0), metal))
        # Crumple: push a corner in.
        displace(body, 0.12, 0.6)
        # Wheels: all four, some of them flat (squashed tyre, the car sagging).
        for i, (x, z) in enumerate(((-1, -1), (1, -1), (-1, 1), (1, 1))):
            zz = z * (L / 2 - 0.85)
            flat = (v + i) % 3 == 0
            r = 0.27 if flat else 0.34
            parts.append(cylinder("Tire", col, (x * (W / 2 - 0.25), r, zz), (x * (W / 2 + 0.05), r, zz), r, r, tire, verts=14))
            parts.append(cylinder("Hub", col, (x * (W / 2 + 0.04), r, zz), (x * (W / 2 + 0.07), r, zz), r * 0.55, r * 0.55, metal, verts=10))
        parts.append(box("Bumper", col, (0, 0.45, -L / 2 - 0.04), (W, 0.18, 0.12), metal))
        ob = join(parts, "Wreck_%d" % v)
        ob.rotation_euler = (0, math.radians(rnd.uniform(-2, 2)), 0)
    return col


# ---------------------------------------------------------------- Bloom growths
def build_bloom():
    col = fresh_collection("Bloom")
    flesh = material("BloomFlesh", (0.2, 0.26, 0.22), 0.45, 0.0)
    glow = material("BloomGlow", (0.2, 0.9, 0.7), 0.3, 0.0, emit=(0.25, 1.0, 0.8), emit_strength=4.0)
    for v in range(3):
        mb = bpy.data.metaballs.new("BloomMeta%d" % v)
        mb.resolution = 0.12
        mob = bpy.data.objects.new("BloomMeta%d" % v, mb)
        col.objects.link(mob)
        r = random.Random(30 + v)
        stalks = 3 + v * 2
        for s in range(stalks):
            a = r.uniform(0, math.tau)
            d = r.uniform(0, 0.6 + v * 0.3)
            h = r.uniform(0.8, 1.6 + v * 0.8)
            for k in range(10):
                t = k / 9
                e = mb.elements.new()
                bend = math.sin(t * 2.0 + s) * 0.15 # tendrils wander as they rise
                e.co = (math.cos(a) * d * (1 + t * 0.5) + bend, math.sin(a) * d * (1 + t * 0.5), h * t)
                e.radius = 0.6 * (1.25 - t * 0.75)
        bpy.context.view_layer.objects.active = mob
        bpy.ops.object.select_all(action="DESELECT")
        mob.select_set(True)
        bpy.ops.object.convert(target="MESH")
        body = bpy.context.object
        body.data.materials.append(flesh)
        parts = [body]
        # Glowing pods and caps.
        # Glowing pods half-sunk into the stalks (Blender coords -> Godot).
        els = [(Vector(e.co), e.radius) for e in mb.elements]
        for s in range(6 + v * 4):
            co, rad = els[r.randrange(len(els))]
            a = r.uniform(0, math.tau)
            out = Vector((math.cos(a), math.sin(a), r.uniform(-0.2, 0.5))).normalized() * rad * 0.95
            p = co + out
            parts.append(sphere("Pod", col, (p.x, p.z, -p.y), r.uniform(0.07, 0.16), glow, scale=(1, 1.3, 1), segs=10))
        ob = join(parts, "Bloom_%d" % v)
        smooth_by_angle(ob, 60)
    return col


# ---------------------------------------------------------------- lifeguard tower
def build_lifeguard():
    col = fresh_collection("Lifeguard")
    wood = material("BleachedWood", (0.62, 0.56, 0.46), 0.85)
    red = material("LifeRed", (0.62, 0.1, 0.07), 0.7)
    yellow = material("LifeYellow", (0.85, 0.65, 0.15), 0.7)
    parts = []
    for x in (-1.1, 1.1):
        for z in (-1.1, 1.1):
            parts.append(box("Leg", col, (x, 1.1, z), (0.16, 2.2, 0.16), wood))
    parts.append(box("Deck", col, (0, 2.25, 0.2), (2.8, 0.12, 3.0), wood))
    parts.append(box("Hut", col, (0, 3.35, 0.0), (2.3, 2.0, 2.0), yellow))
    parts.append(box("Window", col, (0, 3.55, -1.01), (1.9, 0.8, 0.04), material("HutGlass", (0.05, 0.08, 0.1), 0.15)))
    parts.append(box("Roof", col, (0, 4.45, 0.0), (2.7, 0.14, 2.5), red, rot=(0.12, 0, 0)))
    parts.append(box("Stripe", col, (0, 2.6, -1.01), (2.3, 0.25, 0.03), red))
    ramp = box("Ramp", col, (0, 1.1, 2.75), (1.0, 0.08, 3.0), wood, rot=(0.78, 0, 0))
    parts.append(ramp)
    for x in (-1.45, 1.45):
        parts.append(box("Rail", col, (x, 2.75, 0.2), (0.06, 0.9, 3.0), wood))
    parts.append(cylinder("Pole", col, (1.4, 2.2, -1.3), (1.4, 6.0, -1.3), 0.04, 0.04, wood, verts=8))
    flag = box("Flag", col, (1.85, 5.6, -1.3), (0.9, 0.55, 0.02), red)
    parts.append(flag)
    join(parts, "Lifeguard_0")
    return col


# wrecks.glb now comes from tools/blender/wrecks.py (cut wheel arches, tyres
# that show); build_wrecks above is the old version, kept for reference only.
for build, name in ((build_palms, "palms.glb"), (build_rocks, "rocks.glb"),
        (build_bloom, "bloom.glb"), (build_lifeguard, "lifeguard.glb")):
    c = build()
    for ob in list(c.objects):
        if ob.type == "MESH" and not ob.hide_render and not ob.name.startswith(("Rock", "Bloom", "Wreck")):
            smooth_by_angle(ob, 45)
    if os.environ.get("HARROW_EXPORT", "1") == "1":
        export_glb(c, name)
# Show them side by side for a look.
x = -12.0
for cname in ("Palms", "Rocks", "Bloom", "Lifeguard"):
    c = bpy.data.collections[cname]
    c.hide_viewport = False
    lc = bpy.context.view_layer.layer_collection.children.get(cname)
    if lc:
        lc.exclude = False
    for i, ob in enumerate(o for o in c.objects if not o.hide_render):
        ob.location.x = x
        ob.location.y = -40 + i * 7.0
    x += 8.0
print("props done")
