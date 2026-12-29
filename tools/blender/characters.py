"""Body-part kits for the procedural rig -> assets/models/{zombie_kit,armor_kit}.glb

humanoid.gd keeps its joint hierarchy and code animation; these meshes are
attached to the joints instead of (or on top of) the capsule placeholders.
Every part is modelled in its JOINT'S LOCAL SPACE (Godot coordinates, origin
on the pivot), using the pivot offsets from humanoid.gd:
  head  (neck + 0.1)     skull centre at (0, 0.1, 0), face towards -z
  jaw   (head + (0, 0.05, -0.02))
  spine (hips + 0.08)    chest from y 0 to 0.6, half-width 0.22, half-depth 0.14
  shoulder -> elbow 0.30 below, elbow -> hand 0.29 below
Material names matter: "Skin" is replaced by each zombie's own skin material
(so colour variety stays), "Armor" by the survivor's armour tint, "Visor" by
their visor colour. Everything else (Bone, Gore, Claw, Glow, Dark) is kept.

zombie_kit.glb: Head_0..2 (gaunt skulls), Jaw_0, Ribs_0, SpineRidge_0,
  UpperArm_0, Forearm_0, Claw_0
armor_kit.glb:  Helmet_0, Visor_0, Chest_0, Pauldron_0 (right; mirrored for
  the left), Gauntlet_0, KneePad_0, Pack_0
"""
import bpy, bmesh, math, os, random
from mathutils import Vector
exec(open(r"C:\Users\ashwi\OneDrive\Documents\test-zombie-project\tools\blender\common.py").read())

SKIN = material("Skin", (0.42, 0.45, 0.38), 0.6)
BONE = material("Bone", (0.7, 0.64, 0.5), 0.55)
GORE = material("Gore", (0.22, 0.02, 0.02), 0.3)
CLAW = material("Claw", (0.08, 0.06, 0.05), 0.35)
GLOW = material("Glow", (0.2, 0.9, 0.7), 0.3, 0.0, emit=(0.25, 1.0, 0.8), emit_strength=4.0)
ARMOR = material("Armor", (0.45, 0.48, 0.5), 0.45, 0.6)
DARK = material("Dark", (0.06, 0.065, 0.07), 0.5, 0.4)
VISOR = material("Visor", (0.3, 0.9, 1.0), 0.2, 0.0, emit=(0.3, 0.9, 1.0), emit_strength=3.0)


def sculpt(ob, fn):
    """Move every vertex: fn(godot_point) -> new godot_point."""
    me = ob.data
    for v in me.vertices:
        w = ob.matrix_world @ v.co
        g = Vector((w.x, w.z, -w.y))
        n = fn(g)
        v.co = ob.matrix_world.inverted() @ G(n.x, n.y, n.z)


def tube(name, col, pts, radii, mat, ring=8):
    """A tapering tube through Godot points (sinew, fingers, ribs)."""
    bm = bmesh.new()
    rings = []
    for i, p in enumerate(pts):
        p = Vector(p)
        d = (Vector(pts[min(i + 1, len(pts) - 1)]) - Vector(pts[max(i - 1, 0)])).normalized()
        a = d.orthogonal().normalized()
        b = d.cross(a)
        r = radii[i]
        rings.append([bm.verts.new(G(*(p + (a * math.cos(t) + b * math.sin(t)) * r))) for t in (k * math.tau / ring for k in range(ring))])
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(ring):
            bm.faces.new((r0[k], r0[(k + 1) % ring], r1[(k + 1) % ring], r1[k]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_object(name, bm, col, mat, smooth=True)


# ---------------------------------------------------------------- zombie kit
def build_zombie_kit():
    col = fresh_collection("ZombieKit")
    for v in range(3):
        r = random.Random(100 + v)
        skull = sphere("Skull", col, (0, 0.1, 0.005), 0.118, SKIN, scale=(0.84, 1.18 + v * 0.06, 1.02), segs=24)
        bpy.context.view_layer.objects.active = skull
        apply_scale = skull.scale.copy()
        bpy.ops.object.select_all(action="DESELECT")
        skull.select_set(True)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

        def shape(p, v=v):
            q = p.copy()
            front = max(0.0, -(p.z - 0.005) / 0.12) # 0 at the sides, 1 at the face
            # Sunken cheeks: pull in the sides below the eyes.
            if 0.0 < p.y < 0.085:
                q.x *= 1.0 - 0.28 * front * (1.0 - abs(p.y - 0.045) / 0.045)
            # Eye sockets: dents where the glowing pupils sit.
            for sx in (-0.04, 0.04):
                d = math.hypot(p.x - sx, p.y - 0.112)
                if d < 0.034 and p.z < -0.05:
                    q.z += (0.034 - d) * 0.9
            # Heavy brow ridge and a long, gaunt chin.
            if 0.13 < p.y < 0.16 and p.z < -0.05:
                q.z -= 0.012
            if p.y < 0.03:
                q.y -= 0.02 + v * 0.01
            # Back of the skull swollen where the Bloom is pushing through.
            if p.z > 0.05 and p.y > 0.12:
                q *= 1.0 + 0.06 * v
            return q
        sculpt(skull, shape)
        parts = [skull]
        parts.append(sphere("Mouth", col, (0, 0.03, -0.085), 0.04, GORE, scale=(1.3, 1.2, 0.6), segs=12))
        for sx in (-0.04, 0.04):
            parts.append(sphere("Socket", col, (sx, 0.112, -0.078), 0.027, GORE, scale=(1.2, 1.0, 0.6), segs=10))
        for i in range(7): # upper teeth: long and uneven
            x = -0.033 + i * 0.011
            parts.append(box("Tooth", col, (x, 0.042, -0.106), (0.007, 0.02 + r.random() * 0.014, 0.007), BONE))
        # Exposed cheekbone on one side, and Bloom pods breaking through the scalp.
        side = -1 if v % 2 else 1
        parts.append(sphere("Cheek", col, (side * 0.06, 0.075, -0.07), 0.025, BONE, scale=(1.4, 0.7, 1.0), segs=10))
        for k in range(2 + v):
            a = r.uniform(-1.0, 1.0)
            parts.append(sphere("Pod", col, (math.sin(a) * 0.08, 0.2 + r.uniform(-0.02, 0.03), 0.03 + math.cos(a) * 0.05), r.uniform(0.015, 0.03), GLOW, segs=8))
        h = join(parts, "Head_%d" % v)
        smooth_by_angle(h, 50)

    # Lower jaw (on the jaw pivot): a narrow, hanging mandible full of fangs.
    jaw = sphere("Mandible", col, (0, -0.042, -0.048), 0.055, SKIN, scale=(0.95, 0.5, 1.15), segs=16)
    parts = [jaw]
    for i in range(6):
        x = -0.028 + i * 0.011
        parts.append(cylinder("Fang", col, (x, -0.025, -0.095), (x, 0.002 + (i % 2) * 0.01, -0.097), 0.005, 0.0, BONE, verts=6))
    parts.append(cylinder("Drool", col, (0.012, -0.06, -0.092), (0.016, -0.11, -0.088), 0.005, 0.0015, GORE, verts=6))
    join(parts, "Jaw_0")

    # Rib cage pushing out of the chest (spine pivot).
    parts = [sphere("Cavity", col, (0, 0.3, -0.1), 0.12, GORE, scale=(1.4, 1.3, 0.45), segs=14)]
    for i in range(5):
        y = 0.2 + i * 0.055
        a_rib, b_rib = 0.205 - i * 0.004, 0.155
        for sgn in (-1, 1):
            pts = []
            for k in range(7):
                t = math.radians(15 + k * 13) # from the side round to the sternum
                pts.append((sgn * a_rib * math.cos(t), y - 0.02 * k / 6, -b_rib * math.sin(t)))
            parts.append(tube("Rib", col, pts, [0.009] * 7, BONE, ring=6))
    parts.append(box("Sternum", col, (0, 0.31, -0.155), (0.025, 0.24, 0.015), BONE))
    join(parts, "Ribs_0")

    # Vertebrae standing out along the back.
    parts = []
    for i in range(9):
        y = 0.04 + i * 0.062
        parts.append(sphere("Vert", col, (0, y, 0.135 + 0.01 * math.sin(i)), 0.026, BONE, scale=(1.0, 0.7, 1.3), segs=8))
        if i % 3 == 1:
            parts.append(sphere("BackPod", col, (0.05 * (1 if i % 2 else -1), y, 0.13), 0.022, GLOW, segs=8))
    join(parts, "SpineRidge_0")

    # Sinewy limbs: a bone with muscle strands wound round it.
    def limb(name, length, r_bone, r_muscle):
        parts = [tube("Bone", col, [(0, 0, 0), (0, -length * 0.5, 0.0), (0, -length, 0)], [r_bone * 1.3, r_bone, r_bone * 1.2], BONE)]
        for s in range(3):
            pts, rad = [], []
            for k in range(8):
                t = k / 7
                a = s * math.tau / 3 + t * 1.6
                bulge = math.sin(math.pi * t)
                pts.append((math.cos(a) * r_muscle * 0.6 * (0.6 + bulge), -length * t, math.sin(a) * r_muscle * 0.6 * (0.6 + bulge)))
                rad.append(r_muscle * (0.35 + 0.65 * bulge))
            parts.append(tube("Sinew", col, pts, rad, SKIN, ring=7))
        parts.append(sphere("Gash", col, (0.0, -length * 0.45, -r_muscle * 0.9), r_muscle * 0.6, GORE, scale=(0.8, 1.6, 0.4), segs=8))
        return join(parts, name)
    limb("UpperArm_0", 0.31, 0.017, 0.05)
    limb("Forearm_0", 0.29, 0.014, 0.042)

    # Clawed hand: bony palm, four long curled fingers ending in black hooks.
    parts = [sphere("Palm", col, (0, -0.03, 0), 0.045, SKIN, scale=(0.8, 1.15, 0.5), segs=12)]
    for i in range(4):
        x = -0.027 + i * 0.018
        spread = (i - 1.5) * 0.12
        pts = [(x, -0.07, -0.005), (x + spread * 0.08, -0.12, -0.02), (x + spread * 0.12, -0.16, -0.05)]
        parts.append(tube("Finger", col, pts, [0.009, 0.008, 0.006], SKIN, ring=6))
        tip = Vector(pts[-1])
        parts.append(cylinder("Hook", col, tuple(tip), tuple(tip + Vector((spread * 0.04, -0.03, -0.055))), 0.007, 0.0, CLAW, verts=6))
    parts.append(tube("Thumb", col, [(0.035, -0.04, -0.01), (0.05, -0.08, -0.04)], [0.009, 0.007], SKIN, ring=6))
    join(parts, "Claw_0")
    return col


# ---------------------------------------------------------------- survivor armour kit
def build_armor_kit():
    col = fresh_collection("ArmorKit")
    # Helmet (head pivot): a shell with a cheek guard line, crest and brow.
    shell = sphere("Shell", col, (0, 0.125, 0.012), 0.142, ARMOR, scale=(0.98, 1.0, 1.1), segs=24)
    bpy.ops.object.select_all(action="DESELECT")
    shell.select_set(True)
    bpy.context.view_layer.objects.active = shell
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    # Open the face and the neck (mesh coords are Blender: +y = Godot front,
    # z = height relative to the shell's centre).
    bm = bmesh.new()
    bm.from_mesh(shell.data)
    kill = [v for v in bm.verts if v.co.z < -0.1 or (v.co.y > 0.03 and -0.09 < v.co.z < 0.045 and abs(v.co.x) < 0.1)]
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    bm.to_mesh(shell.data)
    bm.free()
    sol = shell.modifiers.new("Solid", "SOLIDIFY")
    sol.thickness = 0.012
    parts = [shell]
    parts.append(box("Crest", col, (0, 0.27, 0.02), (0.03, 0.025, 0.24), ARMOR, bevel=0.005))
    parts.append(box("Brow", col, (0, 0.175, -0.118), (0.2, 0.03, 0.04), ARMOR, bevel=0.006))
    for sx in (-1, 1):
        parts.append(box("Cheek", col, (sx * 0.12, 0.05, -0.04), (0.035, 0.1, 0.12), ARMOR, bevel=0.008, rot=(0, sx * 0.25, 0)))
        parts.append(cylinder("Earpiece", col, (sx * 0.135, 0.11, 0.0), (sx * 0.16, 0.11, 0.0), 0.035, 0.03, DARK, verts=12))
    parts.append(box("Rebreather", col, (0, 0.0, -0.1), (0.1, 0.06, 0.06), DARK, bevel=0.01))
    for sx in (-1, 1):
        parts.append(cylinder("Filter", col, (sx * 0.045, -0.005, -0.12), (sx * 0.075, -0.02, -0.14), 0.02, 0.02, DARK, verts=10))
    join(parts, "Helmet_0")
    # Visor band (separate so it takes the survivor's visor colour).
    vis = sphere("VisorBand", col, (0, 0.11, 0.0), 0.128, VISOR, scale=(0.95, 0.32, 1.02), segs=24)
    bm = bmesh.new()
    bm.from_mesh(vis.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y < 0.03], context="VERTS") # keep the front (Blender +y)
    bm.to_mesh(vis.data)
    bm.free()
    vis.name = "Visor_0"
    # Chest (spine pivot): segmented cuirass over the torso, collar ring.
    parts = []
    for i, (y, w, d) in enumerate(((0.44, 0.38, 0.08), (0.31, 0.36, 0.075), (0.2, 0.32, 0.07), (0.1, 0.3, 0.065))):
        parts.append(box("Plate", col, (0, y, -0.135 - 0.01 * (i == 0)), (w, 0.11 if i else 0.16, d), ARMOR, bevel=0.012, rot=(0.12 if i == 0 else 0.0, 0, 0)))
    parts.append(box("Spine", col, (0, 0.32, 0.12), (0.28, 0.4, 0.06), ARMOR, bevel=0.01))
    for sx in (-1, 1):
        parts.append(box("Side", col, (sx * 0.2, 0.3, 0.0), (0.05, 0.3, 0.2), ARMOR, bevel=0.01))
    parts.append(cylinder("Collar", col, (0, 0.55, 0), (0, 0.62, 0), 0.13, 0.11, DARK, verts=16))
    parts.append(box("Light", col, (0.1, 0.44, -0.18), (0.05, 0.015, 0.012), VISOR))
    join(parts, "Chest_0")
    # Pauldron (right shoulder pivot): three stacked curved plates.
    parts = []
    for i in range(3):
        p = sphere("Lame", col, (0.02, 0.02 - i * 0.045, 0), 0.09 - i * 0.008, ARMOR, scale=(1.25, 0.45, 1.2), segs=14)
        parts.append(p)
    parts.append(box("Rim", col, (0.07, 0.0, 0), (0.03, 0.1, 0.2), DARK, bevel=0.005))
    join(parts, "Pauldron_0")
    # Gauntlet (elbow pivot): forearm guard with ridges.
    parts = [cylinder("Guard", col, (0, -0.06, 0), (0, -0.26, 0), 0.055, 0.048, ARMOR, verts=14)]
    for k in range(3):
        parts.append(cylinder("Ridge", col, (0, -0.09 - k * 0.06, 0), (0, -0.1 - k * 0.06, 0), 0.06, 0.06, DARK, verts=14))
    parts.append(box("Wristpad", col, (0, -0.17, -0.06), (0.05, 0.08, 0.02), VISOR))
    join(parts, "Gauntlet_0")
    # Knee pad (knee pivot).
    parts = [sphere("Cap", col, (0, 0.0, -0.06), 0.07, ARMOR, scale=(1.0, 1.15, 0.55), segs=14),
        box("Shin", col, (0, -0.2, -0.065), (0.1, 0.26, 0.04), ARMOR, bevel=0.01)]
    join(parts, "KneePad_0")
    # Back pack (spine pivot): frame, two tanks, antenna, status light.
    parts = [box("Frame", col, (0, 0.34, 0.2), (0.3, 0.38, 0.13), DARK, bevel=0.015)]
    for sx in (-1, 1):
        parts.append(cylinder("Tank", col, (sx * 0.08, 0.17, 0.29), (sx * 0.08, 0.5, 0.29), 0.045, 0.045, ARMOR, verts=12))
    parts.append(cylinder("Antenna", col, (0.12, 0.5, 0.22), (0.14, 0.85, 0.24), 0.006, 0.003, DARK, verts=6))
    parts.append(box("Status", col, (0, 0.46, 0.27), (0.2, 0.04, 0.02), VISOR))
    join(parts, "Pack_0")
    return col


zc = build_zombie_kit()
ac = build_armor_kit()
if os.environ.get("HARROW_EXPORT", "1") == "1":
    export_glb(zc, "zombie_kit.glb")
    export_glb(ac, "armor_kit.glb")
# Lay the parts out in a row to look at them.
for c, y0 in ((zc, 0.0), (ac, 0.8)):
    c.hide_viewport = False
    bpy.context.view_layer.layer_collection.children[c.name].exclude = False
    for i, ob in enumerate(o for o in c.objects if not o.hide_render):
        ob.location = (i * 0.45 - 2.0, y0 + 60.0, 1.2)
print("characters done")
